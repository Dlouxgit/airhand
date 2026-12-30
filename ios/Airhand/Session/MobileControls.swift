import UIKit

enum WorkspaceZoomAction {
    case enlarge, reduce, fit

    func scale(from current: Int) -> Int {
        switch self {
        case .enlarge: min(1500, (current / 100 + 1) * 100)
        case .reduce: max(1000, (current - 1) / 100 * 100)
        case .fit: 1000
        }
    }
}

/// Only the controls intercept touches. The rest of the overlay is still a trackpad.
final class MobileControlsView: UIView {
    var mouseButton: (String, Bool) -> Void = { _, _ in }
    var dragLeft: (CGFloat, CGFloat, Double) -> Void = { _, _, _ in }
    var wheel: (Int) -> Void = { _ in }
    var keyboard: () -> Void = {}
    var menu: () -> Void = {}
    var applications: () -> Void = {}
    var zoomWorkspace: (WorkspaceZoomAction) -> Void = { _ in }

    private let left = MouseControlButton("left")
    private let right = MouseControlButton("right")
    private let middle = MouseControlButton("middle")
    private let scrollControl = ScrollControlView()
    private let keyboardButton = UIButton(type: .system)
    private let menuButton = UIButton(type: .system)
    private let appsButton = UIButton(type: .system)
    private let zoomButton = UIButton(type: .system)

    override init(frame: CGRect) {
        super.init(frame: frame)
        for control in [left, right, middle] {
            control.onPress = { [weak self] button, down in self?.mouseButton(button, down) }
            addSubview(control)
        }
        left.onDrag = { [weak self] dx, dy, dt in self?.dragLeft(dx, dy, dt) }
        scrollControl.onWheel = { [weak self] dy in self?.wheel(dy) }
        addSubview(scrollControl)
        configure(keyboardButton, icon: "keyboard", title: L.t("menu_keyboard"))
        configure(menuButton, icon: "switch.2", title: L.t("mobile_actions"))
        configure(appsButton, icon: "square.grid.2x2", title: L.t("running_apps"))
        configure(zoomButton, icon: "plus.magnifyingglass", title: L.t("workspace_zoom"))
        appsButton.addAction(UIAction { [weak self] _ in self?.applications() }, for: .touchUpInside)
        zoomButton.showsMenuAsPrimaryAction = true
        let actions: [(String, String, WorkspaceZoomAction)] = [
            ("zoom_in", "plus.magnifyingglass", .enlarge),
            ("zoom_out", "minus.magnifyingglass", .reduce),
            ("zoom_reset", "arrow.counterclockwise", .fit)
        ]
        zoomButton.menu = UIMenu(title: L.t("workspace_zoom_hint"), children: actions.map { item in
            UIAction(title: L.t(item.0), image: UIImage(systemName: item.1),
                     attributes: .keepsMenuPresented) { [weak self] _ in
                self?.zoomWorkspace(item.2)
            }
        })
        keyboardButton.addTarget(self, action: #selector(showKeyboard), for: .touchUpInside)
        menuButton.addTarget(self, action: #selector(showMenu), for: .touchUpInside)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let target = super.hitTest(point, with: event)
        return target === self ? nil : target
    }

    private func configure(_ button: UIButton, icon: String, title: String) {
        var style = UIButton.Configuration.plain()
        style.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        style.imagePlacement = .top
        style.imagePadding = 5
        style.attributedTitle = AttributedString(title, attributes: AttributeContainer([.font: UIFont.systemFont(ofSize: 11, weight: .medium)]))
        style.contentInsets = .zero
        style.baseForegroundColor = UIColor(white: 0.88, alpha: 1)
        style.background.backgroundColor = UIColor.black.withAlphaComponent(0.55)
        style.background.cornerRadius = 14
        button.configuration = style
        button.accessibilityLabel = title
        addSubview(button)
    }

    @objc private func showKeyboard() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        keyboard()
    }

    @objc private func showMenu() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        menu()
    }

    func layoutIn(_ area: CGRect, insets: UIEdgeInsets, workspace: Bool = false,
                  apps: Bool = false, reflow: Bool = false) {
        frame = area
        let safe = bounds.inset(by: insets)
        let landscape = safe.width > safe.height
        let bottom = safe.maxY - 6
        let keyY = bottom - (landscape ? 26 : 94)
        let pairCenter = landscape ? safe.minX + 74 : safe.midX
        let spread: CGFloat = landscape ? 31 : 44
        let wheelX = safe.maxX - 34
        let wheelY = landscape ? safe.midY : bottom - min(225, safe.height * 0.42)
        func place(_ control: UIView, _ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            control.bounds.size = CGSize(width: w, height: h)
            control.center = CGPoint(x: x, y: y)
        }
        place(left, pairCenter - spread, keyY, 52, 52)
        place(right, pairCenter + spread, keyY, 52, 52)
        place(middle, wheelX - 50, wheelY, 52, 52)
        place(scrollControl, wheelX, wheelY, 48, 106)
        appsButton.isHidden = !apps
        zoomButton.isHidden = !workspace || !reflow
        let buttons = [appsButton, zoomButton, keyboardButton, menuButton].filter { !$0.isHidden }
        let full = workspace && left.isHidden
        let n = CGFloat(buttons.count)
        let stride = landscape && !full ? min(70, (safe.width - 150) / n) : safe.width / n
        let width = full ? stride : min(64, stride - 4)
        for (index, button) in buttons.enumerated() {
            let x = safe.maxX - stride * (n - CGFloat(index) - 0.5)
            let h: CGFloat = full ? WorkspaceApp.controlsHeight : 52
            place(button, x, (full ? safe.maxY : bottom) - h / 2, width, h)
        }
    }

    func setPointerMode(_ enabled: Bool) {
        if left.isHidden == !enabled { return }
        if !enabled { releaseMouseButtons() }
        for control in [left, right, middle, scrollControl] { control.isHidden = !enabled }
    }

    func showLeftPress(_ down: Bool) { left.reflectPress(down) }

    func releaseMouseButtons() {
        for control in [left, right, middle] { control.release() }
        scrollControl.reset()
    }
}

private let mouseAccent = UIColor(red: 0.24, green: 0.52, blue: 1, alpha: 1)

/// The hit area stays fixed when the visible disc compresses under the finger.
private final class MouseControlButton: UIControl {
    var onPress: (String, Bool) -> Void = { _, _ in }
    private let button: String
    private let ring = CAShapeLayer()
    private let disc = UIView()
    private let icon = UIImageView()
    private let feedback = UIImpactFeedbackGenerator(style: .light)
    var onDrag: ((CGFloat, CGFloat, Double) -> Void)?
    private var anchor = CGPoint.zero
    private var lastTime: TimeInterval = 0
    private var moving = false
    private var pressed = false

    init(_ button: String) {
        self.button = button
        super.init(frame: .zero)
        disc.frame = CGRect(x: 3, y: 3, width: 46, height: 46)
        disc.layer.cornerRadius = 23
        ring.frame = disc.frame
        ring.path = UIBezierPath(ovalIn: disc.bounds).cgPath
        ring.fillColor = nil
        ring.strokeColor = UIColor.white.cgColor
        ring.lineWidth = 1.5
        ring.opacity = 0
        layer.addSublayer(ring)
        disc.isUserInteractionEnabled = false
        addSubview(disc)
        icon.image = Self.glyph(button)
        icon.frame = CGRect(x: 12, y: 10, width: 22, height: 26)
        disc.addSubview(icon)
        setAppearance(false)
        accessibilityLabel = L.t("game_mouse_" + button)
        accessibilityTraits = .button
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError() }

    private static func glyph(_ button: String) -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 22, height: 26)).image { _ in
            let shell = UIBezierPath(roundedRect: CGRect(x: 2, y: 1, width: 18, height: 24), cornerRadius: 8.5)
            UIColor(white: 0.79, alpha: 1).setFill()
            shell.fill()
            UIColor(white: 0.06, alpha: 1).setStroke()
            shell.lineWidth = 1
            shell.stroke()
            shell.addClip()
            mouseAccent.setFill()
            if button == "middle" {
                UIBezierPath(roundedRect: CGRect(x: 9.6, y: 3, width: 2.8, height: 7), cornerRadius: 1.4).fill()
            } else {
                let x: CGFloat = button == "left" ? 3 : 11.5
                UIBezierPath(roundedRect: CGRect(x: x, y: 2, width: 7.5, height: 8), cornerRadius: 2).fill()
            }
        }
    }

    private func setAppearance(_ active: Bool) {
        disc.backgroundColor = active ? UIColor(white: 0.38, alpha: 0.96) : UIColor(white: 0.12, alpha: 0.86)
        disc.transform = active && !UIAccessibility.isReduceMotionEnabled ? CGAffineTransform(scaleX: 0.91, y: 0.91) : .identity
    }

    func reflectPress(_ down: Bool) {
        guard !pressed else { return }
        disc.layer.removeAllAnimations()
        setAppearance(down)
    }

    private func press() {
        guard !pressed else { return }
        pressed = true
        disc.layer.removeAllAnimations()
        ring.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.opacity = 0.65
        CATransaction.commit()
        setAppearance(true)
        onPress(button, true)
        feedback.impactOccurred()
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        anchor = touch.location(in: self)
        lastTime = touch.timestamp
        moving = false
        press()
        return true
    }

    private func drag(_ touch: UITouch) {
        guard pressed, let onDrag else { return }
        let point = touch.location(in: self)
        let dx = point.x - anchor.x, dy = point.y - anchor.y
        guard (moving || hypot(dx, dy) >= 5), point != anchor else { return }
        moving = true
        onDrag(dx, dy, (touch.timestamp - lastTime) * 1000)
        anchor = point
        lastTime = touch.timestamp
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        drag(touch)
        return pressed
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        if let touch { drag(touch) }
        release()
    }
    override func cancelTracking(with event: UIEvent?) { release() }
    override func accessibilityActivate() -> Bool {
        guard !pressed else { return false }
        press()
        release()
        return true
    }

    func release() {
        guard pressed else { return }
        onPress(button, false)
        pressed = false
        // Only animate feedback. Never delay the remote mouse-up.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        ring.opacity = 0
        CATransaction.commit()
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0.8
        fade.toValue = 0
        fade.duration = 0.22
        ring.add(fade, forKey: "fade")
        if !UIAccessibility.isReduceMotionEnabled {
            let pulse = CABasicAnimation(keyPath: "transform.scale")
            pulse.fromValue = 1
            pulse.toValue = 1.35
            pulse.duration = fade.duration
            ring.add(pulse, forKey: "pulse")
        }
        UIView.animate(withDuration: 0.16, delay: 0.035, options: [.allowUserInteraction, .curveEaseOut]) {
            self.setAppearance(false)
        }
    }
}

/// Cap the thumb's travel, never the wheel distance. Compute from the start
/// so fractional deltas aren't lost at high touch sample rates.
struct WheelDrag {
    let startY: CGFloat
    private(set) var moved = false
    private var sent = 0

    init(startY: CGFloat) { self.startY = startY }

    mutating func delta(at y: CGFloat) -> Int {
        let distance = startY - y
        guard moved || abs(distance) >= 2 else { return 0 }
        moved = true
        let total = Int(distance * Gestures.wheelPerPx)
        defer { sent = total }
        return total - sent
    }
}

private final class ScrollControlView: UIControl {
    var onWheel: (Int) -> Void = { _ in }
    private let rail = UIView()
    private let thumb = UIView()
    private var drag: WheelDrag?
    private var startTime: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        rail.backgroundColor = UIColor(white: 0.14, alpha: 0.78)
        rail.layer.cornerRadius = 7
        rail.isUserInteractionEnabled = false
        addSubview(rail)
        thumb.bounds.size = CGSize(width: 24, height: 34)
        thumb.layer.cornerRadius = 6
        thumb.layer.borderColor = UIColor(white: 0.08, alpha: 1).cgColor
        thumb.layer.borderWidth = 1
        thumb.backgroundColor = UIColor(white: 0.76, alpha: 1)
        rail.addSubview(thumb)
        for (i, name) in ["arrowtriangle.up.fill", "circle.fill", "arrowtriangle.down.fill"].enumerated() {
            let symbol = UIImageView(image: UIImage(systemName: name))
            symbol.contentMode = .scaleAspectFit
            symbol.frame = CGRect(x: 7, y: 4 + 9 * i, width: 10, height: 8)
            symbol.tintColor = mouseAccent
            thumb.addSubview(symbol)
        }
        isAccessibilityElement = true
        accessibilityLabel = L.t("mobile_scroll")
        accessibilityTraits = .adjustable
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        rail.frame = CGRect(x: bounds.midX - 13, y: 0, width: 26, height: bounds.height)
        thumb.center = CGPoint(x: rail.bounds.midX, y: rail.bounds.midY)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        thumb.layer.removeAllAnimations()
        thumb.transform = .identity
        thumb.backgroundColor = .white
        startTime = touch.timestamp
        drag = WheelDrag(startY: touch.location(in: self).y)
        return true
    }

    private func track(_ y: CGFloat) {
        guard let units = drag?.delta(at: y), units != 0, let drag else { return }
        let travel = (bounds.height - thumb.bounds.height) / 2
        thumb.transform = CGAffineTransform(translationX: 0, y: min(travel, max(-travel, y - drag.startY)))
        onWheel(units)
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        track(touch.location(in: self).y)
        return drag != nil
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        defer { reset() }
        guard let touch else { return }
        track(touch.location(in: self).y)
        if let drag, !drag.moved, touch.timestamp - startTime < 0.35, abs(drag.startY - bounds.midY) > 5 {
            step(up: drag.startY < bounds.midY)
        }
    }

    override func cancelTracking(with event: UIEvent?) { reset() }
    override func accessibilityIncrement() { step(up: true); reset() }
    override func accessibilityDecrement() { step(up: false); reset() }

    private func step(up: Bool) {
        if !UIAccessibility.isReduceMotionEnabled {
            thumb.transform = CGAffineTransform(translationX: 0, y: up ? -12 : 12)
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onWheel(up ? 120 : -120)
    }

    func reset() {
        drag = nil
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.2,
                       delay: 0, options: [.allowUserInteraction, .curveEaseOut]) {
            self.thumb.transform = .identity
            self.thumb.backgroundColor = UIColor(white: 0.76, alpha: 1)
        }
    }
}
