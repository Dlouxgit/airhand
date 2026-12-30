import { useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { api } from "../lib/api";
import { useT } from "../lib/i18n";
import { pageFullscreen, SHORTCUT_MODES, type ShortcutStatus } from "../lib/keyboard-lock";
import { bindMacShortcuts } from "../lib/mac-shortcuts";
import { OS } from "../lib/platform";
import type { RemoteSession } from "../lib/session";
import { IconKeyboard, IconWarn } from "./Icons";

// 只有 Windows 桌面版的 WebView2 能在保持原窗口大小的同时进入网页全屏并锁定键盘。
const WINDOWED = api.kind === "desktop" && OS === "win";
const MAC = api.kind === "desktop" && OS === "mac";

export function ShortcutPicker({ s, closeMenu }: { s: RemoteSession; closeMenu: () => void }) {
  const t = useT();
  if (s.hostPlatform === "ios") return null;
  if (MAC) return (
    <>
      <div className="dd-sep" />
      <div className="shortcut-modes">
        <label className="dd-item toggle">
          <span>{t("shortcuts.title")}</span>
          <input type="checkbox" className="switch" checked={s.shortcutMode === "focus"}
            aria-describedby="shortcut-hint" onChange={(e) => {
              s.setMacShortcuts(e.target.checked);
              closeMenu();
            }} />
        </label>
        <div id="shortcut-hint" className="dd-foot muted small">{t("shortcuts.macHint")}</div>
      </div>
    </>
  );
  if (!WINDOWED) return null;
  return (
    <>
      <div className="dd-sep" />
      <fieldset className="shortcut-modes" aria-describedby="shortcut-hint">
        <legend className="pop-title">{t("shortcuts.title")}</legend>
        {SHORTCUT_MODES.map((mode) => (
          <label key={mode} className="dd-item toggle">
            {t(`shortcuts.${mode}`)}
            <input type="radio" name="shortcuts" value={mode} checked={s.shortcutMode === mode}
              onChange={() => s.setShortcutMode(mode)} />
          </label>
        ))}
        <div id="shortcut-hint" className="dd-foot muted small">{t("shortcuts.hint")}</div>
      </fieldset>
    </>
  );
}

/** 主窗口和每个独立窗口只管自己的画面。仅观看、等首帧、重连时不占用快捷键。 */
export function SystemShortcuts({ s, screen, fullscreen }: {
  s: RemoteSession; screen: HTMLElement; fullscreen: boolean;
}) {
  const t = useT();
  const [status, setStatus] = useState<ShortcutStatus>("off");
  const mode = !s.canCaptureKeyboard ? "local" : WINDOWED || MAC ? s.shortcutMode : "fullscreen";
  useLayoutEffect(() => {
    setStatus("off");
    if (MAC) return mode === "focus" ? bindMacShortcuts(s, screen, setStatus) : undefined;
    return pageFullscreen(screen.ownerDocument).bind(screen, mode, setStatus);
  }, [s, screen, mode]);

  const badge = (!MAC && fullscreen) || mode !== "focus" || status === "off" ? null : status === "locked" ? (
    <span className="badge" role="status" title={t(MAC ? "shortcuts.macHint" : "shortcuts.hint")}><IconKeyboard size={15} />{t(MAC ? "shortcuts.macLocked" : "shortcuts.locked")}</span>
  ) : (
    <span className="badge warn" role="status"><IconWarn size={15} />{t("shortcuts.failed")}</span>
  );
  return <>
    {badge}
    {MAC && s.mode === "desktop" && s.canCaptureKeyboard &&
      <MacShortcutFeedback s={s} screen={screen} status={status} />}
  </>;
}

/** 工具栏全屏时会隐藏，把提示挂在按键所在窗口的画面上。 */
function MacShortcutFeedback({ s, screen, status }: {
  s: RemoteSession; screen: HTMLElement; status: ShortcutStatus;
}) {
  const t = useT();
  const [duration, setDuration] = useState(0);
  const [result, setResult] = useState(false);
  const previous = useRef(s.shortcutMode);
  const enabled = s.shortcutMode === "focus";
  useLayoutEffect(() => {
    const input = s.shortcutInput(screen)?.input;
    if (!input) return;
    input.onMacEscHold = ms => {
      if (ms) setResult(false);
      setDuration(ms);
    };
    return () => { input.onMacEscHold = undefined; };
  }, [s, screen]);
  useLayoutEffect(() => {
    if (previous.current === s.shortcutMode) return;
    previous.current = s.shortcutMode;
    const doc = screen.ownerDocument;
    setResult(doc.hasFocus() && screen.contains(doc.activeElement));
    const timer = window.setTimeout(() => setResult(false), 1800);
    return () => window.clearTimeout(timer);
  }, [s.shortcutMode, screen]);

  if (!duration && !result) return null;
  const stage = screen.closest(".stage");
  if (!stage) return null;
  const message = duration ? (enabled ? "shortcuts.holdOff" : "shortcuts.holdOn")
    : !enabled ? "shortcuts.macOff" : status === "locked" ? "shortcuts.macOn"
    : status === "failed" ? "shortcuts.failed" : "shortcuts.enabling";
  return createPortal(
    <div className="esc-feedback" role="status">
      <span>{t(message)}</span>
      <div className="esc-track" aria-hidden="true">
        {duration ? <div className="esc-fill" style={{ animationDuration: duration + "ms" }} />
          : <div className={enabled && status !== "locked" ? "esc-pending" : "esc-complete"} />}
      </div>
    </div>, stage);
}
