// A workspace borrows one existing standard window for the duration of an extension session.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <unistd.h>

static id attr(id element, CFStringRef name) {
    CFTypeRef value = NULL;
    if (!element || AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, name, &value)
                    != kAXErrorSuccess) return nil;
    return CFBridgingRelease(value);
}

static BOOL frameOf(id window, CGRect *rect) {
    id position = attr(window, kAXPositionAttribute), size = attr(window, kAXSizeAttribute);
    return position && size &&
        AXValueGetValue((__bridge AXValueRef)position, kAXValueCGPointType, &rect->origin) &&
        AXValueGetValue((__bridge AXValueRef)size, kAXValueCGSizeType, &rect->size);
}

static void place(id window, CGRect rect) {
    AXUIElementRef element = (__bridge AXUIElementRef)window;
    AXValueRef size = AXValueCreate(kAXValueCGSizeType, &rect.size);
    AXValueRef position = AXValueCreate(kAXValueCGPointType, &rect.origin);
    // macOS may constrain the size to the old display until the window has moved.
    AXUIElementSetAttributeValue(element, kAXSizeAttribute, size);
    AXUIElementSetAttributeValue(element, kAXPositionAttribute, position);
    AXUIElementSetAttributeValue(element, kAXSizeAttribute, size);
    CFRelease(size);
    CFRelease(position);
}

// Only act on an explicit, state-specific Codex control in the window header. Do not
// toggle blindly, send global shortcuts or search Chrome page content.
static BOOL sidebar(id window, BOOL hide) {
    CGRect frame;
    if (!frameOf(window, &frame)) return NO;
    NSArray *labels = hide ? @[@"hide sidebar", @"collapse sidebar", @"隐藏侧边栏", @"收起侧边栏"]
                           : @[@"show sidebar", @"expand sidebar", @"显示侧边栏", @"展开侧边栏"];
    NSMutableArray *queue = [NSMutableArray arrayWithObject:window];
    for (NSUInteger i = 0; i < queue.count; i++) {
        id node = queue[i];
        NSString *role = attr(node, kAXRoleAttribute);
        if ([role isEqual:@"AXButton"]) {
            CGRect b;
            if (!frameOf(node, &b) || CGRectGetMidY(b) > frame.origin.y + 56 ||
                CGRectGetMidX(b) > frame.origin.x + 340) continue;
            for (NSString *key in @[@"AXDescription", @"AXTitle", @"AXHelp"]) {
                id name = attr(node, (__bridge CFStringRef)key);
                if ([name isKindOfClass:NSString.class] && [labels containsObject:[name lowercaseString]]) {
                    return AXUIElementPerformAction((__bridge AXUIElementRef)node, kAXPressAction) == kAXErrorSuccess;
                }
            }
        } else if (queue.count < 80 && [@[@"AXWindow", @"AXGroup", @"AXToolbar", @"AXWebArea",
                                          @"AXSplitGroup", @"AXScrollArea"] containsObject:role]) {
            for (id child in attr(node, kAXChildrenAttribute)) {
                [queue addObject:child];
                if (queue.count >= 80) break;
            }
        }
    }
    return NO;
}

@interface AHWorkspace : NSObject
@property(strong) id window;
@property CGRect original;
@property BOOL hidSidebar;
@end

@implementation AHWorkspace
- (void)dealloc {
    place(_window, _original);
    if (_hidSidebar) sidebar(_window, NO);
}
@end

// AppKit's visibleFrame excludes menu bar and Dock, and uses bottom-left coordinates.
// The display worker must not block forever if the main thread is shutting down.
static CGRect visibleArea(CGDirectDisplayID display) {
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    __block CGRect area = CGRectZero;
    dispatch_async(dispatch_get_main_queue(), ^{
        for (NSScreen *screen in NSScreen.screens) {
            if ([screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue] != display) continue;
            NSRect full = screen.frame, visible = screen.visibleFrame;
            CGRect bounds = CGDisplayBounds(display);
            area = CGRectMake(bounds.origin.x + NSMinX(visible) - NSMinX(full),
                              bounds.origin.y + NSMaxY(full) - NSMaxY(visible),
                              visible.size.width, visible.size.height);
            break;
        }
        dispatch_semaphore_signal(done);
    });
    if (dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC))) return CGRectZero;
    return area;
}

// On failure ARC restores any changes. An app's minimum size can require a larger
// HiDPI display; report the required logical display size to the worker for one retry.
void *ah_workspace_present(uint32_t display, int codex, uint32_t *minWidth, uint32_t *minHeight) {
    @autoreleasepool {
        if (!AXIsProcessTrusted() || CGDisplayIsMain(display) || CGDisplayIsInMirrorSet(display)) return NULL;
        CGRect target = visibleArea(display);
        if (CGRectIsEmpty(target)) return NULL;
        NSString *bundle = codex ? @"com.openai.codex" : @"com.google.Chrome";
        NSRunningApplication *app = [NSRunningApplication runningApplicationsWithBundleIdentifier:bundle].firstObject;
        if (!app || app.hidden || app.terminated) return NULL;
        id application = CFBridgingRelease(AXUIElementCreateApplication(app.processIdentifier));
        AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)application, 0.4);
        id window = attr(application, kAXFocusedWindowAttribute) ?: attr(application, kAXMainWindowAttribute);
        CGRect original;
        if (![attr(window, kAXSubroleAttribute) isEqual:@"AXStandardWindow"] ||
            [attr(window, CFSTR("AXFullScreen")) boolValue] || [attr(window, kAXMinimizedAttribute) boolValue] ||
            !frameOf(window, &original)) return NULL;

        AHWorkspace *state = [AHWorkspace new];
        state.window = window;
        state.original = original;
        state.hidSidebar = codex && sidebar(window, YES);
        CGRect actual = CGRectZero;
        for (int attempt = 0; attempt < 3; attempt++) {
            place(window, target);
            usleep(100000);
            if (!frameOf(window, &actual)) return NULL;
            if (fabs(actual.origin.x - target.origin.x) <= 2 && fabs(actual.origin.y - target.origin.y) <= 2 &&
                fabs(actual.size.width - target.size.width) <= 2 && fabs(actual.size.height - target.size.height) <= 2) {
                AXUIElementPerformAction((__bridge AXUIElementRef)window, kAXRaiseAction);
                return (__bridge_retained void *)state;
            }
        }
        CGSize screen = CGDisplayBounds(display).size;
        *minWidth = ceil(screen.width + MAX(0, actual.size.width - target.size.width));
        *minHeight = ceil(screen.height + MAX(0, actual.size.height - target.size.height));
        return NULL;
    }
}

void ah_workspace_restore(void *state) {
    @autoreleasepool {
        (void)CFBridgingRelease(state);
    }
}
