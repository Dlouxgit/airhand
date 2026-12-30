#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include <string.h>

// Take one snapshot per request. Only local regular GUI applications can be selected.
static NSString *thumbnail(NSRunningApplication *app) {
    NSImage *image = app.icon;
    if (!image) return nil;
    NSRect rect = NSMakeRect(0, 0, 32, 32);
    CGImageRef src = [image CGImageForProposedRect:&rect context:nil hints:nil];
    if (!src) return nil;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:32 pixelsHigh:32 bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    NSGraphicsContext *ctx = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    if (!ctx) return nil;
    CGContextSetInterpolationQuality(ctx.CGContext, kCGInterpolationHigh);
    CGContextDrawImage(ctx.CGContext, rect, src);
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return [png base64EncodedStringWithOptions:0];
}

void *ah_apps_snapshot(char **json) {
    @autoreleasepool {
        NSMutableArray *apps = [NSMutableArray array], *rows = [NSMutableArray array];
        NSUInteger budget = 56 * 1024;
        for (NSRunningApplication *app in NSWorkspace.sharedWorkspace.runningApplications) {
            if (app.activationPolicy != NSApplicationActivationPolicyRegular || app.terminated ||
                !app.bundleIdentifier.length || !app.localizedName.length) continue;
            NSString *title = [app.bundleIdentifier isEqual:@"com.openai.codex"] ? @"Codex" : app.localizedName;
            NSUInteger cost = 48 + [title lengthOfBytesUsingEncoding:NSUTF8StringEncoding]
                + [app.bundleIdentifier lengthOfBytesUsingEncoding:NSUTF8StringEncoding];
            if (cost > 512 || cost > budget) continue;
            budget -= cost;
            [apps addObject:app];
            [rows addObject:[@{@"title": title, @"bundle": app.bundleIdentifier, @"active": @(app.active)} mutableCopy]];
            if (rows.count == 128) break;
        }
        for (NSUInteger i = 0; i < rows.count && budget > 512; i++) {
            @autoreleasepool {
                NSString *icon = thumbnail(apps[i]);
                if (icon && icon.length <= budget) {
                    rows[i][@"icon"] = icon;
                    budget -= icon.length;
                }
            }
        }
        NSData *data = [NSJSONSerialization dataWithJSONObject:rows options:0 error:nil];
        if (!data) return NULL;
        *json = strndup(data.bytes, data.length);
        return *json ? (__bridge_retained void *)[apps copy] : NULL;
    }
}

void ah_apps_release(void *snapshot) {
    @autoreleasepool { (void)CFBridgingRelease(snapshot); }
}

int ah_apps_activate(void *snapshot, uint32_t index) {
    @autoreleasepool {
        NSArray *apps = (__bridge NSArray *)snapshot;
        if (index >= apps.count) return 0;
        NSRunningApplication *app = apps[index];
        if (app.terminated || app.activationPolicy != NSApplicationActivationPolicyRegular) return 0;
        if (app.hidden) [app unhide];
        BOOL ok = [app activateWithOptions:0];
        if (!AXIsProcessTrusted() || app.terminated) return ok;
        AXUIElementRef target = AXUIElementCreateApplication(app.processIdentifier);
        if (!target) return ok;
        AXUIElementSetMessagingTimeout(target, 0.25);
        AXError front = AXUIElementSetAttributeValue(target, kAXFrontmostAttribute, kCFBooleanTrue);
        CFTypeRef win = NULL;
        if (AXUIElementCopyAttributeValue(target, kAXMainWindowAttribute, &win) == kAXErrorSuccess && win) {
            AXUIElementSetAttributeValue((AXUIElementRef)win, kAXMinimizedAttribute, kCFBooleanFalse);
            AXUIElementPerformAction((AXUIElementRef)win, kAXRaiseAction);
            CFRelease(win);
        }
        CFRelease(target);
        return ok || front == kAXErrorSuccess;
    }
}
