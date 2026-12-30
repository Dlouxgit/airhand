import { Channel, invoke } from "@tauri-apps/api/core";
import type { ShortcutStatus } from "./keyboard-lock.ts";
import type { RemoteSession } from "./session";

type Shortcut = "space" | "tab" | "backTab" | "shiftD" | "disabled";

function capture(label: string | null, receive: (key: Shortcut) => void) {
  const channel = new Channel<Shortcut>(receive);
  const ready = invoke<void>("capture_mac_shortcuts", { label, channel });
  // 等安装完成再卸载。原生端按通道 ID 区分窗口，过期的卸载不会影响新画面。
  const release = () => void ready.then(() => invoke("release_mac_shortcuts", { id: channel.id })).catch(() => {});
  return { ready, release };
}

export function bindMacShortcuts(s: RemoteSession, screen: HTMLElement, report: (status: ShortcutStatus) => void, start = capture) {
  const target = s.shortcutInput(screen);
  if (!target) return;
  const { input, label } = target;
  const doc = screen.ownerDocument;
  const win = doc.defaultView!;
  const abort = new AbortController();
  const { signal } = abort;
  let current: ReturnType<typeof capture> | undefined;
  const focused = () => !signal.aborted && !doc.hidden && doc.hasFocus() && screen.contains(doc.activeElement)
    && s.canCaptureKeyboard && s.shortcutMode === "focus";
  const blur = () => {
    current?.release();
    current = undefined;
    report("off");
  };
  const sync = () => {
    if (!focused()) return blur();
    if (current) return;
    const fail = () => {
      if (current !== binding) return;
      blur();
      report("failed");
    };
    const binding = start(label, key => {
      if (binding !== current || !focused()) return;
      if (key === "disabled") return fail();
      input.macShortcut(key === "space" ? "Space" : key === "shiftD" ? "KeyD" : "Tab", key === "shiftD" || key === "backTab");
    });
    current = binding;
    void binding.ready.then(() => {
      if (binding !== current) return;
      if (!focused()) return blur();
      report("locked");
    }, fail);
  };
  screen.addEventListener("focusin", sync, { signal });
  screen.addEventListener("focusout", blur, { signal });
  win.addEventListener("focus", sync, { signal });
  win.addEventListener("blur", blur, { signal });
  win.addEventListener("pagehide", blur, { signal });
  doc.addEventListener("visibilitychange", sync, { signal });
  sync();
  return () => {
    abort.abort();
    blur();
  };
}
