//! WKWebView 没有 Keyboard Lock。仅在用户开启且远程画面聚焦时接管几个明确的组合键。
//! 同步命令和事件回调都在主线程。只把组合键名称发给绑定它的画面。
use std::cell::RefCell;
use std::ffi::c_void;
use std::ptr::{NonNull, null_mut};

use objc2::MainThreadMarker;
use objc2_app_kit::{NSApp, NSWindow};
use objc2_core_foundation::{
    CFMachPort, CFRetained, CFRunLoop, CFRunLoopSource, kCFRunLoopDefaultMode,
};
use objc2_core_graphics::{
    CGEvent, CGEventField, CGEventFlags as Flags, CGEventSourceStateID, CGEventTapLocation,
    CGEventTapOptions, CGEventTapPlacement, CGEventTapProxy, CGEventType,
};
use tauri::{Manager, WebviewWindow, ipc::Channel};

struct Capture {
    window: *const NSWindow, // 仅比较地址
    channel: Channel<&'static str>,
    port: CFRetained<CFMachPort>,
    source: CFRetained<CFRunLoopSource>,
    run_loop: CFRetained<CFRunLoop>,
    held: u64,
}

thread_local! {
    static ACTIVE: RefCell<Option<Capture>> = const { RefCell::new(None) };
}

impl Drop for Capture {
    fn drop(&mut self) {
        CGEvent::tap_enable(&self.port, false);
        self.run_loop
            .remove_source(Some(&self.source), unsafe { kCFRunLoopDefaultMode });
        self.port.invalidate();
    }
}

pub fn reset() {
    ACTIVE.take();
}

#[tauri::command]
pub fn release_mac_shortcuts(id: u32) {
    // 之前窗口晚到的清理不能解除新窗口的接管。
    if ACTIVE.with_borrow(|c| c.as_ref().is_some_and(|c| c.channel.id() == id)) {
        reset();
    }
}

fn focused(window: *const NSWindow) -> bool {
    let Some(mtm) = MainThreadMarker::new() else {
        return false;
    };
    let app = NSApp(mtm);
    app.isActive() && app.keyWindow().is_some_and(|w| std::ptr::eq(&*w, window))
}

#[tauri::command]
pub fn capture_mac_shortcuts(
    window: WebviewWindow,
    label: Option<String>,
    channel: Channel<&'static str>,
) -> Result<(), ()> {
    if window.label() != crate::CONSOLE || !crate::host::macos::input_allowed() {
        return Err(());
    }
    let target = match label {
        Some(label) => crate::popout::window(window.app_handle(), &label).ok_or(())?,
        None => window,
    };
    let window = target.ns_window().map_err(|_| ())?.cast::<NSWindow>();
    if !focused(window) {
        return Err(());
    }
    reset();
    let run_loop = CFRunLoop::current().ok_or(())?;
    let mask = (1 << CGEventType::KeyDown.0) | (1 << CGEventType::KeyUp.0);
    // 不保留事件指针；监听只安装在当前主线程 run loop。
    let port = unsafe {
        CGEvent::tap_create(
            CGEventTapLocation::SessionEventTap,
            CGEventTapPlacement::HeadInsertEventTap,
            CGEventTapOptions::Default,
            mask,
            Some(filter),
            null_mut(),
        )
    }
    .ok_or(())?;
    let source = CFMachPort::new_run_loop_source(None, Some(&port), 0).ok_or(())?;
    run_loop.add_source(Some(&source), unsafe { kCFRunLoopDefaultMode });
    CGEvent::tap_enable(&port, true);
    ACTIVE.set(Some(Capture {
        window,
        channel,
        port,
        source,
        run_loop,
        held: 0,
    }));
    Ok(())
}

// macOS 虚拟键码。忽略左右修饰键和大写锁定，不能误吞 ⌃、⌥ 或 Fn 组合。
fn shortcut(key: u16, flags: Flags) -> Option<&'static str> {
    let mods = flags
        & (Flags::MaskCommand
            | Flags::MaskShift
            | Flags::MaskControl
            | Flags::MaskAlternate
            | Flags::MaskSecondaryFn);
    let cmd = Flags::MaskCommand;
    match key {
        49 if mods == cmd => Some("space"),
        48 if mods == cmd => Some("tab"),
        48 if mods == cmd | Flags::MaskShift => Some("backTab"),
        2 if mods == cmd | Flags::MaskShift => Some("shiftD"),
        _ => None,
    }
}

unsafe extern "C-unwind" fn filter(
    _: CGEventTapProxy,
    kind: CGEventType,
    event: NonNull<CGEvent>,
    _: *mut c_void,
) -> *mut CGEvent {
    let pass = event.as_ptr();
    if kind == CGEventType::TapDisabledByTimeout || kind == CGEventType::TapDisabledByUserInput {
        if let Some(c) = ACTIVE.take() {
            let _ = c.channel.send("disabled");
        }
        return pass;
    }
    let e = unsafe { event.as_ref() };
    let field = |f| CGEvent::integer_value_field(Some(e), f);
    let key = field(CGEventField::KeyboardEventKeycode) as u16;
    if !matches!(key, 2 | 48 | 49)
        || field(CGEventField::EventSourceStateID) != CGEventSourceStateID::HIDSystemState.0 as i64
    {
        return pass;
    }
    ACTIVE.with_borrow_mut(|active| {
        let Some(c) = active else { return pass };
        if !focused(c.window) {
            return pass;
        }
        // 一次按下只发一次完整轻击。即使先松了 Command，也吞掉对应的抬起。
        let bit = 1u64 << key;
        if kind == CGEventType::KeyUp {
            let taken = c.held & bit != 0;
            c.held &= !bit;
            return if taken { null_mut() } else { pass };
        }
        if field(CGEventField::KeyboardEventAutorepeat) != 0 {
            return if c.held & bit != 0 { null_mut() } else { pass };
        }
        c.held &= !bit;
        let Some(name) = shortcut(key, CGEvent::flags(Some(e))) else {
            return pass;
        };
        if c.channel.send(name).is_err() {
            return pass;
        }
        c.held |= bit;
        null_mut()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_explicit_shortcuts() {
        let cmd = Flags::MaskCommand;
        let shift = Flags::MaskShift;
        assert_eq!(shortcut(49, cmd | Flags::MaskAlphaShift), Some("space"));
        assert_eq!(shortcut(48, cmd), Some("tab"));
        assert_eq!(shortcut(48, cmd | shift), Some("backTab"));
        assert_eq!(shortcut(2, cmd | shift), Some("shiftD"));
        for key in 0..128 {
            for mods in [
                Flags::empty(),
                shift,
                cmd | Flags::MaskAlternate,
                cmd | Flags::MaskControl,
                cmd | Flags::MaskSecondaryFn,
            ] {
                assert_eq!(shortcut(key, mods), None);
            }
        }
        assert_eq!(shortcut(2, cmd), None);
        assert_eq!(shortcut(49, cmd | shift), None);
        assert_eq!(shortcut(12, cmd), None);
    }
}
