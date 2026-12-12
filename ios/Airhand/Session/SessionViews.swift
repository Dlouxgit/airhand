import SwiftUI
import UIKit
import Observation

/// 画面还没来、断线重连、对方离线、会话结束时盖在画面上的那一层
struct SessionOverlay: View {
    let session: RemoteSession
    let ui: SessionUIState
    let close: () -> Void

    var body: some View {
        ZStack {
            Color.black.opacity(session.phase == .live ? 0.35 : 0.8).ignoresSafeArea()
            VStack(spacing: 18) {
                switch session.phase {
                case .connecting:
                    spinner(L.t("session_connecting", session.hostName))
                    button(L.t("cancel"), close)
                case .live:
                    spinner(L.t("session_waiting_video"))
                case .reconnecting:
                    spinner(L.t("session_reconnecting"))
                    button(L.t("disconnect"), close)
                case .waitingHost:
                    DeviceIcon(os: session.os, size: 64).opacity(0.7)
                    Text(L.t("session_waiting_host", session.hostName)).font(.title3.weight(.semibold)).foregroundStyle(.white)
                    Text(L.t("session_waiting_host_detail")).font(.subheadline).foregroundStyle(Theme.sub)
                    HStack(spacing: 12) {
                        button(L.t("retry")) { session.retryNow() }
                        button(L.t("disconnect"), close)
                    }
                case .ended(let p), .failed(let p):
                    Image(systemName: "bolt.horizontal.circle").font(.system(size: 48)).foregroundStyle(Theme.sub)
                    Text(L.t("session_ended")).font(.title3.weight(.semibold)).foregroundStyle(.white)
                    Text(Messages.problem(p)).font(.subheadline).foregroundStyle(Theme.sub).multilineTextAlignment(.center)
                    button(L.t("close"), close)
                case .closed:
                    EmptyView()
                }
            }
            .padding(32)
            .frame(maxWidth: 460)
        }
        .preferredColorScheme(.dark)
    }

    private func spinner(_ text: String) -> some View {
        VStack(spacing: 14) {
            ProgressView().controlSize(.large).tint(.white)
            Text(text).font(.headline).foregroundStyle(.white).multilineTextAlignment(.center)
        }
    }

    private func button(_ t: String, _ f: @escaping () -> Void) -> some View {
        Button(t, action: f).buttonStyle(SecondaryButtonStyle())
    }
}

/// 画面顶上的提示：被控端的问题（缺权限、采集失败）、只能看、剪贴板来了这类短提示
struct SessionBanner: View {
    let session: RemoteSession
    let app: AppModel
    @State private var hidden: Set<String> = []

    private var lines: [(String, String, Color)] {
        var out: [(String, String, Color)] = []
        if session.viewOnly, session.phase == .live { out.append(("viewOnly", L.t("view_only_host"), Theme.sub)) }
        for (k, n) in session.notices.sorted(by: { $0.key < $1.key }) {
            if let text = Messages.notice(n, host: session.os) { out.append((k, text, Theme.warn)) }
        }
        if let e = session.audioError { out.append(("audio", L.t("audio_playback_failed", e), Theme.warn)) }
        return out.filter { !hidden.contains($0.0) }
    }

    var body: some View {
        VStack(spacing: 8) {
            if let t = app.toast {
                HStack(spacing: 10) {
                    Text(t.text).font(.footnote.weight(.medium)).foregroundStyle(.white)
                    if let a = t.action {
                        Button(a) {
                            app.toastAction?()
                            app.toast = nil
                        }.font(.footnote.weight(.bold)).foregroundStyle(Theme.c3)
                    }
                }
                .padding(.horizontal, 14).padding(.vertical, 9)
                .background(.ultraThinMaterial, in: Capsule())
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: t.id) {
                    try? await Task.sleep(for: .seconds(t.action == nil ? 2.4 : 6))
                    if app.toast?.id == t.id { withAnimation { app.toast = nil } }
                }
            }
            ForEach(lines, id: \.0) { k, text, color in
                Button {
                    withAnimation { _ = hidden.insert(k) }
                } label: {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: color == Theme.warn ? "exclamationmark.triangle.fill" : "eye").foregroundStyle(color)
                        Text(text).font(.footnote).foregroundStyle(.white).multilineTextAlignment(.leading)
                        Image(systemName: "xmark").font(.caption2).foregroundStyle(Theme.faint)
                    }
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: 560)
        .animation(.spring(duration: 0.3), value: app.toast)
        .preferredColorScheme(.dark)
    }
}

/// 控制手机时画面下方的返回 / 主页 / 最近任务
struct NavKeysBar: View {
    let action: (SystemAction) -> Void

    var body: some View {
        HStack {
            Spacer()
            key("arrowtriangle.backward.fill", .back)
            Spacer()
            key("circle", .home)
            Spacer()
            key("square", .recents)
            Spacer()
        }
        .frame(height: 52)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(Color.black)
    }

    private func key(_ icon: String, _ a: SystemAction) -> some View {
        Button { action(a) } label: {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white.opacity(0.85))
                .frame(width: 64, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(L.t("action_\(a.rawValue)"))
    }
}

enum InputPage: String, CaseIterable {
    case input = "keyboard_ime", shortcuts = "menu_shortcuts", computer = "keyboard_computer"

    func swiping(_ translation: CGSize) -> InputPage {
        guard abs(translation.width) > 36, abs(translation.width) > abs(translation.height) * 1.5,
              let index = Self.allCases.firstIndex(of: self) else { return self }
        let next = index + (translation.width > 0 ? 1 : -1)
        return Self.allCases.indices.contains(next) ? Self.allCases[next] : self
    }
}

@Observable final class InputPageState {
    var selected = InputPage.input
    var os = OsKind.unknown
}

/// 系统键盘和自定义面板共用同一排标签。只在标签栏识别横滑，特殊键可以独立横向滚动。
private struct InputTabs: View {
    let page: InputPageState
    let switchPage: (InputPage) -> Void
    let hide: () -> Void

    private func select(_ next: InputPage) {
        guard next != page.selected else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        switchPage(next)
    }

    var body: some View {
        HStack(spacing: 4) {
            HStack(spacing: 2) {
                ForEach(InputPage.allCases, id: \.self) { item in
                    let active = item == page.selected
                    Button { select(item) } label: {
                        Text(L.t(item.rawValue))
                            .font(.system(size: 14, weight: active ? .semibold : .medium))
                            .lineLimit(1).minimumScaleFactor(0.75)
                            .foregroundStyle(.white.opacity(active ? 1 : 0.68))
                            .frame(maxWidth: .infinity, minHeight: 32)
                            .background(.white.opacity(active ? 0.14 : 0), in: RoundedRectangle(cornerRadius: 10))
                            .frame(height: 44).contentShape(Rectangle())
                    }
                    .accessibilityAddTraits(active ? .isSelected : [])
                }
            }
            .contentShape(Rectangle())
            .highPriorityGesture(DragGesture(minimumDistance: 20).onEnded { value in
                select(page.selected.swiping(value.translation))
            })
            DismissKeyboardButton(hide: hide)
        }
        .buttonStyle(.plain)
        .padding(.leading, 8)
    }
}

private struct DismissKeyboardButton: View {
    let hide: () -> Void

    var body: some View {
        Button(action: hide) {
            Image(systemName: "keyboard.chevron.compact.down")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(.white.opacity(0.85))
                .frame(width: 46, height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(L.t("hide_keyboard"))
    }
}

/// 输入法保留 iOS 原生键盘和组字。手指横滑下面的键条可以找到方向键和 F 键。
struct KeyBar: View {
    let state: KeyboardState
    let page: InputPageState
    let switchPage: (InputPage) -> Void
    let hide: () -> Void

    private static let keys = ["Escape", "Tab"] + KeyboardState.mods
        + ["ArrowLeft", "ArrowUp", "ArrowDown", "ArrowRight", "Home", "End", "PageUp", "PageDown", "Delete"]
        + (1...12).map { "F\($0)" }

    var body: some View {
        let desktop = ShortcutProfiles.supports(page.os)
        VStack(spacing: 0) {
            if !state.composing.isEmpty {
                Text(state.composing).font(.callout).foregroundStyle(.white)
                    .lineLimit(1).padding(.horizontal, 12).padding(.vertical, 4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if desktop { InputTabs(page: page, switchPage: switchPage, hide: hide) }
            HStack(spacing: 0) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 5) {
                        ForEach(Self.keys, id: \.self) { code in
                            Group {
                                if KeyboardState.modifiers.contains(code) {
                                    RemoteKey(code: code, os: page.os, state: state)
                                } else {
                                    // 键条可以横向滚动，普通键等确认轻点后再发，防止滑动触发 Esc 等操作。
                                    FeedbackKey { state.press(code) } label: {
                                        Text(KeyMap.label(code, os: page.os)).font(.system(size: 15, weight: .medium))
                                            .lineLimit(1).minimumScaleFactor(0.7)
                                    }
                                    .buttonRepeatBehavior(code.hasPrefix("Arrow") ? .enabled : .disabled)
                                }
                            }
                            .frame(width: 45, height: 39)
                        }
                    }
                    .padding(.horizontal, 8)
                }
                if !desktop { DismissKeyboardButton(hide: hide) }
            }
            .frame(height: 46)
        }
        .background(Theme.bg)
        .preferredColorScheme(.dark)
    }
}

/// 独立触点走 UIKit 的按下、抬起和取消，不等待 SwiftUI Button 的点击结束。
private struct KeySurface: UIViewRepresentable {
    let code: String
    let shift: Bool
    let state: KeyboardState
    let label: String

    func makeUIView(context: Context) -> KeyContact { KeyContact() }
    func updateUIView(_ view: KeyContact, context: Context) {
        view.code = code
        view.shift = shift
        view.keyboard = state
        view.accessibilityLabel = label
    }

    static func dismantleUIView(_ view: KeyContact, coordinator: ()) { view.finish(tap: false) }
}

final class KeyContact: UIControl {
    weak var keyboard: KeyboardState?
    var code = ""
    var shift = false
    private var contact: UUID?
    private var start: TimeInterval = 0
    private var repeatTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isExclusiveTouch = false
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        layer.cornerRadius = 7
        layer.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        start = touch.timestamp
        return begin()
    }

    func begin() -> Bool {
        guard contact == nil, let state = keyboard else { return false }
        let id = state.beginKey(code, shift: shift)
        contact = id
        layer.removeAllAnimations()
        backgroundColor = UIColor.white.withAlphaComponent(0.26)
        UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.6)
        if code.hasPrefix("Arrow") || code == "Backspace" || code == "Delete" {
            repeatTask = Task { [weak state] in
                try? await Task.sleep(for: .milliseconds(400))
                while !Task.isCancelled, let state, state.hasContact(id) {
                    state.repeatKey(id)
                    try? await Task.sleep(for: .milliseconds(65))
                }
            }
        }
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        finish(tap: touch.map { $0.timestamp - start < 0.3 && bounds.contains($0.location(in: self)) } ?? false)
    }

    override func cancelTracking(with event: UIEvent?) { finish(tap: false) }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { finish(tap: false) }
    }

    func finish(tap: Bool) {
        guard let id = contact else { return }
        contact = nil
        repeatTask?.cancel()
        repeatTask = nil
        keyboard?.endKey(id, tap: tap)
        UIView.animate(withDuration: 0.16, delay: 0.025, options: [.allowUserInteraction, .curveEaseOut]) {
            self.backgroundColor = .clear
        }
    }

    override func accessibilityActivate() -> Bool {
        guard let state = keyboard else { return false }
        if shift { state.press(code, shift: true) } else { state.tap(code) }
        return true
    }
}

private struct RemoteKey: View {
    let code: String
    let os: OsKind
    let state: KeyboardState
    var shift = false
    var symbol: String? = nil

    private var title: String {
        if let symbol { return symbol }
        if code.hasPrefix("Key") {
            let letter = String(code.dropFirst(3))
            return state.shifted != state.caps ? letter : letter.lowercased()
        }
        if code.hasPrefix("Numpad") {
            return ["NumpadDivide": "/", "NumpadMultiply": "*", "NumpadSubtract": "−",
                    "NumpadAdd": "+", "NumpadDecimal": ".", "NumpadEnter": "↵"][code] ?? String(code.dropFirst(6))
        }
        if code == "NumLock" { return "Num" }
        if code == "ScrollLock" { return "ScrL" }
        let normal = KeyMap.label(code, os: os)
        if state.shifted, normal.count == 1,
           let shifted = "~!@#$%^&*()_+{}|:\"<>?".first(where: { KeyMap.forChar($0)?.0 == code }) {
            return String(shifted)
        }
        return normal
    }

    var body: some View {
        let sticky = state.state(code)
        let held = state.isDown(code)
        let active = held || sticky != .off || (code == "CapsLock" && state.caps)
        let text = title
        KeySurface(code: code, shift: shift, state: state, label: text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white.opacity(active ? 0.9 : (text.count > 1 || KeyboardState.modifiers.contains(code) ? 0.20 : 0.13)),
                        in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay {
                Text(text).font(.system(size: text.count > 1 ? 13 : 17, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.6).padding(.horizontal, 2)
                    .foregroundStyle(active ? Color.black : .white)
                    .allowsHitTesting(false).accessibilityHidden(true)
            }
            .overlay(alignment: .bottom) {
                if sticky == .locked { Capsule().fill(.black).frame(width: 14, height: 2).padding(.bottom, 3).allowsHitTesting(false) }
            }
            .accessibilityValue(sticky == .off ? "" : L.t(sticky == .once ? "key_once" : "key_locked"))
    }
}

/// 轻点也会在松开后亮一下，发送按键不等待动画。双击锁定的修饰键有短横线。
private struct FeedbackKey<Label: View>: View {
    let action: () -> Void
    @ViewBuilder let label: () -> Label
    @State private var pulse = 0

    var body: some View {
        Button {
            action()
            UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7)
            pulse += 1
        } label: {
            label().padding(.horizontal, 3)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .contentShape(Rectangle())
        }
        .buttonStyle(KeycapStyle(lit: pulse != 0))
        .task(id: pulse) {
            guard pulse != 0 else { return }
            do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
            pulse = 0
        }
    }
}

private struct KeycapStyle: ButtonStyle {
    let lit: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .foregroundStyle(.white)
            .background(.white.opacity(pressed ? 0.38 : (lit ? 0.28 : 0.13)),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .scaleEffect(pressed && !reduceMotion ? 0.94 : 1)
            .animation(.easeOut(duration: 0.1), value: pressed)
            .animation(.easeOut(duration: 0.1), value: lit)
    }
}

/// 竖屏保留常用的电脑键，横屏展开完整主键盘。布局键不发送到被控端。
struct ComputerKeyboard: View {
    let state: KeyboardState
    let os: OsKind
    enum Layout { case letters, functions, symbols }
    @State private var layout = Layout.letters

    private static let digits = "1234567890".map { "Digit\($0)" }
    private static let qwerty = "QWERTYUIOP".map { "Key\($0)" }
    private static let home = "ASDFGHJKL".map { "Key\($0)" }
    private static let lower = "ZXCVBNM".map { "Key\($0)" }
    private static let functionKeys = (1...12).map { "F\($0)" }
    private static let controls: [[String]] = [
        functionKeys,
        ["PrintScreen", "ScrollLock", "Pause", "NumLock", "NumpadDivide", "NumpadMultiply", "NumpadSubtract"],
        ["Insert", "Home", "PageUp", "Numpad7", "Numpad8", "Numpad9", "NumpadAdd"],
        ["Delete", "End", "PageDown", "Numpad4", "Numpad5", "Numpad6", "Backspace"],
        ["ControlLeft", "ArrowUp", "ShiftLeft", "Numpad1", "Numpad2", "Numpad3", "NumpadEnter"],
        ["ArrowLeft", "ArrowDown", "ArrowRight", "Numpad0", "NumpadDecimal", "Space", "Fn"]
    ]

    private func rows(wide: Bool) -> [[String]] {
        let mods = os == .mac ? ["ControlLeft", "AltLeft", "MetaLeft"] : ["ControlLeft", "MetaLeft", "AltLeft"]
        let bottom = mods + ["Space", "Fn", "ArrowLeft", "ArrowRight", "Enter"]
        if layout == .functions { return Self.controls }
        if layout == .symbols {
            return [
                Array("`!@#$%^&*()").map(String.init),
                Array("~-_=+[]{}\\|").map(String.init),
                ["CapsLock", ";", ":", "'", "\"", "<", ">", "ArrowUp"],
                ["ShiftLeft", "#+=", ",", ".", "/", "?", "ArrowDown", "Backspace"],
                bottom
            ]
        }
        if wide {
            let right = os == .mac ? ["MetaRight", "AltRight", "ControlRight"] : ["AltRight", "MetaRight", "ControlRight"]
            return [
                ["Escape"] + Self.functionKeys,
                ["Backquote"] + Self.digits + ["Minus", "Equal", "Backspace"],
                ["Tab"] + Self.qwerty + ["BracketLeft", "BracketRight", "Backslash"],
                ["CapsLock"] + Self.home + ["Semicolon", "Quote", "Enter"],
                ["ShiftLeft"] + Self.lower + ["Comma", "Period", "Slash", "ShiftRight"],
                mods + ["Space"] + right + ["Fn"]
            ]
        }
        return [
            ["Escape"] + Self.digits,
            ["Tab"] + Self.qwerty,
            ["CapsLock"] + Self.home,
            ["ShiftLeft", "#+="] + Self.lower + ["Backspace"],
            bottom
        ]
    }

    private func weight(_ key: String, wide: Bool) -> CGFloat {
        switch key {
        case "Space" where layout != .functions: return wide ? 5 : 3
        case "ShiftLeft", "ShiftRight", "CapsLock", "Backspace", "Enter": return layout == .letters ? 1.55 : 1
        case "Escape", "Tab": return wide ? 1.35 : 1
        default: return 1
        }
    }

    @ViewBuilder private func key(_ name: String) -> some View {
        if name == "Fn" || name == "#+=" {
            let target: Layout = name == "Fn" ? .functions : .symbols
            FeedbackKey {
                layout = layout == target ? .letters : target
            } label: {
                Text(layout == target ? "ABC" : name).font(.system(size: 13, weight: .semibold))
                    .lineLimit(1).minimumScaleFactor(0.62)
            }
        } else if name.count == 1, let char = name.first, let (code, shift) = KeyMap.forChar(char) {
            RemoteKey(code: code, os: os, state: state, shift: shift, symbol: name)
        } else {
            RemoteKey(code: name, os: os, state: state)
        }
    }

    var body: some View {
        GeometryReader { proxy in
            let wide = proxy.size.width > 560
            let grid = rows(wide: wide)
            let gap: CGFloat = wide ? 4 : 3
            VStack(spacing: gap) {
                ForEach(grid.indices, id: \.self) { i in
                    let row = grid[i]
                    let total = row.reduce(CGFloat.zero) { $0 + weight($1, wide: wide) }
                    let unit = max(0, proxy.size.width - gap * CGFloat(row.count - 1)) / total
                    HStack(spacing: gap) {
                        ForEach(row, id: \.self) { name in
                            key(name).frame(width: unit * weight(name, wide: wide))
                        }
                    }
                    .frame(height: max(0, (proxy.size.height + gap) / CGFloat(grid.count) - gap))
                }
            }
        }
        .padding(.horizontal, 5).padding(.bottom, 5)
    }
}

/// 两个自定义页共用同一个 inputView，切换时不重建键盘。
struct RemoteInputPanel: View {
    let state: KeyboardState
    let page: InputPageState
    let switchPage: (InputPage) -> Void
    let hide: () -> Void
    let edit: (SavedShortcut) -> Void

    var body: some View {
        VStack(spacing: 0) {
            InputTabs(page: page, switchPage: switchPage, hide: hide)
            if page.selected == .computer {
                ComputerKeyboard(state: state, os: page.os)
            } else if page.selected == .shortcuts {
                ShortcutInputPanel(state: state, os: page.os, edit: edit)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Theme.bg)
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
    }
}

private struct ShortcutInputPanel: View {
    let state: KeyboardState
    let os: OsKind
    let edit: (SavedShortcut) -> Void
    @State private var editing = false

    var body: some View {
        let store = ShortcutStore.shared
        let items = store.list(for: os)
        VStack(spacing: 0) {
            HStack {
                Button { edit(SavedShortcut.custom()) } label: {
                    Label(L.t("shortcut_add"), systemImage: "plus")
                }
                Spacer()
                Button(editing ? L.t("done") : L.t("shortcut_manage")) {
                    editing.toggle()
                }
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .frame(height: 38)

            ScrollView {
                Group {
                    if editing {
                        LazyVStack(spacing: 6) {
                            ForEach(Array(items.indices), id: \.self) { index in
                                let item = items[index]
                                HStack(spacing: 4) {
                                    Text(item.label()).font(.subheadline).lineLimit(1)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                    action("pencil", L.t("shortcut_edit")) { edit(item) }
                                    action("arrow.up", L.t("shortcut_move_up"), disabled: index == 0) {
                                        store.move(index, by: -1, for: os)
                                    }
                                    action("arrow.down", L.t("shortcut_move_down"), disabled: index == items.count - 1) {
                                        store.move(index, by: 1, for: os)
                                    }
                                    if item.isCustom {
                                        action("trash", L.t("delete")) { store.delete(item, for: os) }
                                    } else {
                                        Color.clear.frame(width: 36, height: 40)
                                    }
                                }
                                .foregroundStyle(.white)
                                .padding(.leading, 12)
                                .padding(.trailing, 4)
                                .frame(height: 42)
                                .background(Color.white.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
                            }
                        }
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 158), spacing: 8)], spacing: 8) {
                            ForEach(items) { item in
                                FeedbackKey { state.chord(item.codes) } label: {
                                    Text(item.label()).font(.subheadline.weight(.medium))
                                        .lineLimit(2).minimumScaleFactor(0.8)
                                }
                                .frame(height: 44)
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }
        }
    }

    private func action(_ icon: String, _ label: String, disabled: Bool = false,
                        _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .frame(width: 36, height: 40).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .disabled(disabled)
    }
}

/// 手势说明（第一次进入远程画面时，菜单里也能打开）
struct GestureTips: View {
    let mode: Gestures.Mode
    let os: OsKind
    @Environment(\.dismiss) private var dismiss

    private var rows: [(String, String, String)] {
        switch mode {
        case .trackpad:
            return [("hand.point.up.left", "g_slide", "g_move_pointer"), ("hand.tap", "g_tap", "g_left_click"),
                    ("hand.point.up.braille", "g_long_press", "g_drag"), ("hand.draw", "g_tap_then_drag", "g_drag"),
                    ("hand.tap.fill", "g_two_tap", "g_right_click"), ("arrow.up.and.down", "g_two_slide", "g_scroll"),
                    ("arrow.up.left.and.arrow.down.right", "g_pinch", "g_zoom"), ("keyboard", "g_three_tap", "g_keyboard"),
                    ("computermouse", "g_mouse", "g_mouse_desc")]
        case .touch:
            return [("hand.tap", "g_tap", "g_click_there"), ("hand.point.up.braille", "g_long_press", "g_drag"),
                    ("hand.draw", "g_slide", "g_drag"), ("hand.tap.fill", "g_two_tap", "g_right_click"),
                    ("arrow.up.and.down", "g_two_slide", "g_scroll"), ("arrow.up.left.and.arrow.down.right", "g_pinch", "g_zoom_pan"),
                    ("keyboard", "g_three_tap", "g_keyboard"), ("computermouse", "g_mouse", "g_mouse_desc")]
        default:
            return [("hand.tap", "g_tap", "g_same_as_phone"), ("hand.draw", "g_slide", "g_same_as_phone"),
                    ("arrow.up.left.and.arrow.down.right", "g_pinch", "g_same_as_phone"), ("keyboard", "g_three_tap", "g_keyboard")]
        }
    }

    private var title: String {
        switch mode {
        case .trackpad: return L.t("tips_trackpad")
        case .touch: return L.t("tips_touch")
        default: return L.t("tips_phone")
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(rows, id: \.1) { icon, g, what in
                        HStack(spacing: 14) {
                            Image(systemName: icon).font(.title3).foregroundStyle(Theme.c3).frame(width: 34)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t(g)).font(.headline)
                                Text(L.t(what)).font(.subheadline).foregroundStyle(Theme.sub)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                } footer: {
                    Text(L.t("tips_menu"))
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button(L.t("done")) { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }
}
