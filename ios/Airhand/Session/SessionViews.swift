import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass
import Observation

/// 画面还没来、断线重连、对方离线、会话结束时盖在画面上的那一层
struct SessionOverlay: View {
    let session: RemoteSession
    let ui: SessionUIState
    let close: () -> Void

    var body: some View {
        let frozen = ui.frameState == .frozen && session.phase.isActive
        let dim = session.phase == .live ? 0.35 : 0.8
        ZStack {
            Color.black.opacity(frozen ? 0.12 : dim).ignoresSafeArea()
            VStack(spacing: 18) {
                switch session.phase {
                case .connecting:
                    spinner(L.t("session_connecting", session.hostName))
                    button(L.t("cancel"), close)
                case .live:
                    if session.extensionSize != nil, session.extensionState != .on {
                        switch session.extensionState {
                        case nil, .starting: spinner(L.t("extension_starting"))
                        case .privacy: Text(L.t("extension_privacy"))
                        case .unavailable: Text(L.t("problem_extension_unavailable"))
                        default: Text(L.t(session.extensionSize?.workspace == nil ? "extension_failed" : "workspace_failed"))
                        }
                        button(L.t("disconnect"), close)
                    } else {
                        spinner(L.t("session_waiting_video"))
                        if frozen { button(L.t("disconnect"), close) }
                    }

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
            .padding(frozen ? 20 : 32)
            .background(.black.opacity(frozen ? 0.82 : 0), in: RoundedRectangle(cornerRadius: 18))
            .padding(.horizontal, frozen ? 12 : 0)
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
        if session.viewOnly, session.phase == .live {
            out.append(("viewOnly", session.viewOnlyLabel, Theme.sub))
        }
        for (k, n) in session.notices.sorted(by: { $0.key < $1.key }) {
            if session.viewOnly && n.kind == "missingPermissions" && !n.screen { continue }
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

private enum KeyboardTheme {
    static let key = Color(red: 39 / 255, green: 40 / 255, blue: 45 / 255)
    static let accent = Color(red: 104 / 255, green: 159 / 255, blue: 246 / 255)
}

enum InputPage: String, CaseIterable {
    case input = "keyboard_ime", computer = "keyboard_computer", shortcuts = "menu_shortcuts"

    func swiping(_ translation: CGSize) -> InputPage {
        guard abs(translation.width) > 36, abs(translation.width) > abs(translation.height) * 1.5 else { return self }
        let pages = Self.allCases
        guard let index = pages.firstIndex(of: self) else { return self }
        let next = index + (translation.width > 0 ? 1 : -1)
        return pages.indices.contains(next) ? pages[next] : self
    }
}

@Observable final class InputPageState {
    var selected = InputPage.input {
        didSet { if selected != .computer { functionKeys = false } }
    }
    var functionKeys = false
    var os = OsKind.unknown

    func showFunctions(_ enabled: Bool) {
        guard selected == .computer, functionKeys != enabled else { return }
        functionKeys = enabled
        UISelectionFeedbackGenerator().selectionChanged()
    }
}

/// 在按键收到 touchDown 之前区分翻页和打字。轻点松手、静止按住或第二指加入时交还按键。
final class KeyboardPageSwipe: UIGestureRecognizer {
    private let page: InputPageState
    private var origin: CGPoint?
    private var hold: DispatchWorkItem?
    private var moved = false

    init(page: InputPageState) {
        self.page = page
        super.init(target: nil, action: nil)
        delaysTouchesBegan = true
        cancelsTouchesInView = true
        allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard touches.count == 1, let touch = touches.first, let view else {
            state = .failed
            return
        }
        begin(at: touch.location(in: view), height: view.bounds.height - view.safeAreaInsets.bottom)
    }

    func begin(at point: CGPoint, height: CGFloat) {
        // 顶部标签和底部分页条各自处理手势。
        guard origin == nil, page.selected == .computer,
              point.y >= RemoteInputPanel.tabHeight(height),
              point.y < height - RemoteInputPanel.pagerHeight(height) else {
            state = .failed
            return
        }
        origin = point
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.state == .possible, !self.moved else { return }
            self.state = .failed
        }
        hold = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + .milliseconds(160), execute: timeout)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = touches.first { track(touch.location(in: view)) }
    }

    func track(_ point: CGPoint) {
        guard let origin, !moved else { return }
        moved = hypot(point.x - origin.x, point.y - origin.y) >= 12
        if moved { hold?.cancel() }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = touches.first else { state = .failed; return }
        finish(at: touch.location(in: view))
    }

    func finish(at point: CGPoint) {
        hold?.cancel()
        track(point)
        guard let origin, moved else { state = .failed; return }
        // 大幅移动即使未达到翻页距离，也不能误触起点的按键。
        state = .recognized
        let dx = point.x - origin.x, dy = point.y - origin.y
        if abs(dx) >= 36 && abs(dx) > 1.5 * abs(dy) {
            page.showFunctions(dx < 0)
        }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        state = .failed
    }

    override func reset() {
        hold?.cancel()
        hold = nil
        origin = nil
        moved = false
        super.reset()
    }
}

private struct InputTabs: View {
    var height: CGFloat = 42
    let page: InputPageState
    let switchPage: (InputPage) -> Void
    let hide: () -> Void

    private func select(_ next: InputPage) {
        guard next != page.selected else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        switchPage(next)
    }

    var body: some View {
        HStack(spacing: 0) {
            ForEach(InputPage.allCases, id: \.self) { item in
                let active = item == page.selected
                Button { select(item) } label: {
                    Text(L.t(item.rawValue))
                        .font(.system(size: 16.5)).lineLimit(1).minimumScaleFactor(0.75)
                        .foregroundStyle(active ? KeyboardTheme.accent : .white)
                        .padding(.horizontal, 1).frame(height: 29)
                        .overlay(alignment: .bottom) {
                            if active { Rectangle().fill(KeyboardTheme.accent).frame(height: 1) }
                        }
                        .frame(maxWidth: .infinity).frame(height: height)
                        .contentShape(Rectangle())
                }
                .accessibilityAddTraits(active ? .isSelected : [])
            }
            DismissKeyboardButton(hide: hide, height: height)
        }
        .padding(.trailing, 6)
        .contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 20).onEnded { value in
            select(page.selected.swiping(value.translation))
        })
        .buttonStyle(.plain)
        .background(KeyboardTheme.key)
    }
}

private struct DismissKeyboardButton: View {
    let hide: () -> Void
    var height: CGFloat = 42

    var body: some View {
        Button(action: hide) {
            Image(systemName: "xmark.circle.fill").symbolRenderingMode(.palette)
                .foregroundStyle(KeyboardTheme.key, Color(white: 0.9))
                .font(.system(size: 20, weight: .semibold))
                .frame(width: 44, height: height).contentShape(Rectangle())
        }
        .accessibilityLabel(L.t("hide_keyboard"))
    }
}

/// 连接桌面系统时只显示标签栏。没有电脑键盘的设备仍可使用原来的辅助键。
struct KeyBar: View {
    let state: KeyboardState
    let page: InputPageState
    let switchPage: (InputPage) -> Void
    let hide: () -> Void

    static func height(for os: OsKind) -> CGFloat { ShortcutProfiles.supports(os) ? 42 : 46 }

    private static let keys = ["Escape", "Tab"] + KeyboardState.mods
        + ["ArrowLeft", "ArrowUp", "ArrowDown", "ArrowRight", "Home", "End", "PageUp", "PageDown", "Delete"]
        + (1...12).map { "F\($0)" }

    var body: some View {
        Group {
            if ShortcutProfiles.supports(page.os) {
                InputTabs(page: page, switchPage: switchPage, hide: hide)
            } else {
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
                    DismissKeyboardButton(hide: hide)
                }
                .frame(height: 46)
            }
        }
        .background(Theme.bg)
        .preferredColorScheme(.dark)
    }
}

/// 独立触点走 UIKit 的按下、抬起和取消，不等待 SwiftUI Button 的点击结束。
private struct KeySurface: UIViewRepresentable {
    let code: String
    let computer: Bool
    let state: KeyboardState
    let label: String

    func makeUIView(context: Context) -> KeyContact { KeyContact() }
    func updateUIView(_ view: KeyContact, context: Context) {
        view.code = code
        view.computer = computer
        view.keyboard = state
        view.accessibilityLabel = label
    }

    static func dismantleUIView(_ view: KeyContact, coordinator: ()) { view.finish(tap: false) }
}

final class KeyContact: UIControl {
    weak var keyboard: KeyboardState?
    var code = ""
    var computer = false
    private var contact: UUID?
    private var start: TimeInterval = 0
    private var repeatTask: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isExclusiveTouch = false
        isAccessibilityElement = true
        accessibilityTraits = .keyboardKey
        layer.cornerRadius = 4
        layer.cornerCurve = .continuous
    }

    required init?(coder: NSCoder) { fatalError() }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        start = touch.timestamp
        return begin()
    }

    func begin() -> Bool {
        guard contact == nil, let state = keyboard else { return false }
        let id = state.beginKey(code, computer: computer)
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
        if computer {
            state.endKey(state.beginKey(code, computer: true), tap: true)
        } else {
            state.tap(code)
        }
        return true
    }
}

private struct RemoteKey: View {
    let code: String
    let os: OsKind
    let state: KeyboardState
    var computer = false
    var compact = false

    private var title: String {
        if computer {
            switch code {
            case "ControlLeft": return os == .mac ? "Control" : "Ctrl"
            case "ShiftLeft": return "Shift"
            case "AltLeft": return os == .mac ? "Option" : "Alt"
            case "MetaLeft": return os == .mac ? "⌘" : (os == .linux ? "Super" : "Win")
            case "Space", "Enter": return code
            case "Minus": return "_\n−"
            case "Equal": return "+\n="
            case "BracketLeft": return "[  {"
            case "BracketRight": return "]  }"
            case "Backslash": return "|  \\"
            case "Semicolon": return ";  :"
            case "Quote": return "\"  '"
            case "Comma": return "<  ,"
            case "Period": return ">  ."
            case "Slash": return "?  /"
            case "Backquote": return "~  `"
            case "PrintScreen": return "PrtScr"
            case "ScrollLock": return "ScrLK"
            case "Insert": return "Ins"
            default: break
            }
            if state.shifted, code.hasPrefix("Digit"), let digit = Int(code.suffix(1)) {
                return String(Array(")!@#$%^&*(")[digit])
            }
        }
        return KeyMap.label(code, os: os)
    }

    var body: some View {
        let sticky = state.state(code)
        let active = state.isDown(code) || sticky != .off || (code == "CapsLock" && state.caps)
        let text = title
        let font: CGFloat = compact ? 13 : 16.5
        KeySurface(code: code, computer: computer, state: state, label: text)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(active ? Color(white: 0.9) : KeyboardTheme.key,
                        in: RoundedRectangle(cornerRadius: 4, style: .continuous))
            .overlay {
                Group {
                    if computer && code.hasPrefix("Arrow") {
                        let direction = code.dropFirst(5).lowercased()
                        Image(systemName: "arrowtriangle.\(direction).fill")
                            .font(.system(size: compact ? 12 : 15))
                    } else if code == "Backspace" {
                        Image(systemName: "arrowtriangle.left.fill")
                            .font(.system(size: 11)).overlay(alignment: .leading) {
                                RoundedRectangle(cornerRadius: 1).frame(width: 16, height: 4).offset(x: 3)
                            }.offset(x: -4)
                    } else if code == "Minus" {
                        VStack(spacing: compact ? 6 : 9) {
                            Rectangle().frame(width: 10, height: 1)
                            Rectangle().frame(width: 6, height: 1)
                        }
                    } else if code == "Equal" {
                        VStack(spacing: 0) {
                            Text("+").frame(height: compact ? 9 : 12)
                            Text("=").frame(height: compact ? 9 : 12)
                        }
                        .font(.system(size: compact ? 11 : 15))
                    } else {
                        Text(text).font(.system(size: text == "⌘" ? font * 1.22 : font)).lineLimit(1)
                            .minimumScaleFactor(0.60).padding(.horizontal, 2)
                    }
                }
                .foregroundStyle(active ? .black : Color.white)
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

/// 主键盘的行顺序固定。右侧两个宽键占据最后三列。
private struct ComputerKeyboard: View {
    let state: KeyboardState
    let os: OsKind
    var functions = false
    private static let modifiers = ["ControlLeft", "ShiftLeft", "AltLeft", "MetaLeft"]
    private static let main: [[String]] = [
        ["Minus", "Equal", "BracketLeft", "BracketRight", "Backslash", "Semicolon", "Quote", "Comma", "Period", "Slash"],
        "1234567890".map { "Digit\($0)" },
        "QWERTYUIOP".map { "Key\($0)" },
        "ASDFGHJKL".map { "Key\($0)" } + ["Backspace"],
        "ZXCVBNM".map { "Key\($0)" } + ["Space", "Enter"]
    ]
    private static let extra: [[String]] = [
        ["Escape", "Tab", "Backquote", "PrintScreen", "ScrollLock", "Pause"],
        ["F1", "F2", "F3", "Insert", "Home", "PageUp"],
        ["F4", "F5", "F6", "Delete", "End", "PageDown"],
        ["F7", "F8", "F9", "CapsLock", "ArrowUp"],
        ["F10", "F11", "F12", "ArrowLeft", "ArrowDown", "ArrowRight"]
    ]

    private var combination: some View {
        Button {
            state.setCombinationMode(!state.combinationMode)
            UISelectionFeedbackGenerator().selectionChanged()
        } label: {
            HStack(spacing: 11) {
                Image(systemName: state.combinationMode ? "checkmark.square.fill" : "square")
                    .foregroundStyle(state.combinationMode ? KeyboardTheme.accent : Color(white: 0.82))
                    .font(.system(size: 17))
                Text(L.t("keyboard_combination")).font(.system(size: 16.5))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(state.combinationMode ? .isSelected : [])
    }

    var body: some View {
        GeometryReader { proxy in
            let gap: CGFloat = proxy.size.height < 180 ? 2 : 4
            let width = proxy.size.width
            let height = max(0, (proxy.size.height - 5 * gap) / 6)
            let grid = functions ? Self.extra : Self.main
            VStack(spacing: gap) {
                HStack(spacing: gap) {
                    combination.frame(width: width * 0.327)
                    ForEach(Self.modifiers, id: \.self) { code in
                        RemoteKey(code: code, os: os, state: state, computer: true)
                    }
                }
                .frame(height: height)
                ForEach(grid.indices, id: \.self) { i in
                    let row = grid[i]
                    let last = !functions && i == grid.count - 1
                    let columns = functions ? 6 : 10
                    let unit = max(0, (width + gap) / CGFloat(columns) - gap)
                    HStack(spacing: gap) {
                        ForEach(row, id: \.self) { code in
                            let wide = last && (code == "Space" || code == "Enter")
                            RemoteKey(code: code, os: os, state: state, computer: true, compact: height < 30)
                                .frame(width: wide ? 1.5 * unit + gap / 2 : unit)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: height)
                }
            }
        }
        .padding(.horizontal, 8)
    }
}

/// 按键区与底部分页条共享当前电脑键盘页。
struct RemoteInputPanel: View {
    let state: KeyboardState
    let page: InputPageState
    let switchPage: (InputPage) -> Void
    let hide: () -> Void
    let edit: (SavedShortcut) -> Void

    static func tabHeight(_ height: CGFloat) -> CGFloat { height < 260 ? 32 : 42 }
    static func pagerHeight(_ height: CGFloat) -> CGFloat { height < 260 ? 22 : 28 }

    private func pager(height: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach([false, true], id: \.self) { functions in
                Button { page.showFunctions(functions) } label: {
                    Capsule().fill(.white.opacity(page.functionKeys == functions ? 1 : 0.43))
                        .frame(width: 21, height: 4)
                        .frame(width: 31, height: height).contentShape(Rectangle())
                }
                .accessibilityLabel(L.t(functions ? "keyboard_functions" : "keyboard_computer"))
                .accessibilityAddTraits(page.functionKeys == functions ? .isSelected : [])
            }
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .highPriorityGesture(DragGesture(minimumDistance: 14).onEnded { value in
            if abs(value.translation.width) > abs(value.translation.height) {
                page.showFunctions(value.translation.width < 0)
            }
        })
    }

    var body: some View {
        GeometryReader { proxy in
            panel(height: proxy.size.height)
        }
        .background(Color.black)
        .ignoresSafeArea(.container, edges: .top)
        .preferredColorScheme(.dark)
    }

    private func panel(height: CGFloat) -> some View {
        VStack(spacing: 0) {
            InputTabs(height: Self.tabHeight(height), page: page, switchPage: switchPage, hide: hide)
            if page.selected == .computer {
                ComputerKeyboard(state: state, os: page.os, functions: page.functionKeys)
                    .padding(.top, height < 260 ? 4 : 8)
                pager(height: Self.pagerHeight(height))
            } else if page.selected == .shortcuts {
                ShortcutInputPanel(state: state, os: page.os, edit: edit)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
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
            ScrollView {
                VStack(spacing: 8) {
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
                                        Color.clear.frame(width: 40, height: 44)
                                    }
                                }
                                .foregroundStyle(.white)
                                .padding(.leading, 12)
                                .padding(.trailing, 4)
                                .frame(height: 48)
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
                                .frame(height: 54)
                            }
                        }
                        managementBar
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
            }
            .id(editing)
            // 常用按键优先占用可视区域，编辑时始终能点到“完成”。
            if editing { managementBar.padding(.horizontal, 10) }
        }
    }

    private var managementBar: some View {
        HStack {
            Button { edit(SavedShortcut.custom()) } label: {
                Label(L.t("shortcut_add"), systemImage: "plus")
                    .frame(minHeight: 44).contentShape(Rectangle())
            }
            Spacer()
            Button { editing.toggle() } label: {
                Text(L.t(editing ? "done" : "shortcut_manage"))
                    .frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())
            }
        }
        .font(.subheadline.weight(.medium))
        .foregroundStyle(.white.opacity(editing ? 1 : 0.8))
        .padding(.horizontal, 4)
    }

    private func action(_ icon: String, _ label: String, disabled: Bool = false,
                        _ perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: icon).font(.system(size: 15, weight: .medium))
                .frame(width: 40, height: 44).contentShape(Rectangle())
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
