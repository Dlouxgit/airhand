import UIKit

/// Controls shown immediately when an iPhone is controlling a desktop.
/// The canvas remains a trackpad; these buttons provide explicit mouse clicks,
/// scrolling, keyboard access and the existing session menu.
final class MobileControlsView: UIView {
    var mouseButton: (String, Bool) -> Void = { _, _ in }
    var wheel: (Int) -> Void = { _ in }
    var keyboard: () -> Void = {}
    var menu: () -> Void = {}

    private let left = MouseControlButton(button: "left", title: L.t("game_mouse_left"))
    private let right = MouseControlButton(button: "right", title: L.t("game_mouse_right"))
    private let keyboardButton = UIButton(type: .system)
    private let menuButton = UIButton(type: .system)
    private let scrollControl = ScrollControlView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.black.withAlphaComponent(0.82)

        for control in [left, right] {
            control.onPress = { [weak self] button, down in self?.mouseButton(button, down) }
            addSubview(control)
        }
        scrollControl.onWheel = { [weak self] dy in self?.wheel(dy) }
        addSubview(scrollControl)

        configure(keyboardButton, icon: "keyboard", title: L.t("menu_keyboard"))
        keyboardButton.addTarget(self, action: #selector(showKeyboard), for: .touchUpInside)
        addSubview(keyboardButton)

        configure(menuButton, icon: "slider.horizontal.3", title: L.t("mobile_actions"))
        menuButton.addTarget(self, action: #selector(showMenu), for: .touchUpInside)
        addSubview(menuButton)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func configure(_ button: UIButton, icon: String, title: String) {
        var style = UIButton.Configuration.filled()
        style.image = UIImage(systemName: icon)
        style.title = title
        style.imagePadding = 7
        style.baseForegroundColor = .white
        style.baseBackgroundColor = UIColor(white: 0.18, alpha: 1)
        style.cornerStyle = .medium
        button.configuration = style
        button.accessibilityLabel = title
    }

    @objc private func showKeyboard() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        keyboard()
    }

    @objc private func showMenu() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        menu()
    }

    /// Portrait gets two rows; landscape keeps all controls in one compact row.
    func layoutIn(_ area: CGRect, safeBottom: CGFloat, compact: Bool) {
        let height: CGFloat = compact ? 68 : 158
        frame = CGRect(x: area.minX, y: area.maxY - height - safeBottom,
                       width: area.width, height: height + safeBottom)
        let pad: CGFloat = 12
        if compact {
            let gap: CGFloat = 8
            let width = max(44, (bounds.width - pad * 2 - gap * 4) / 5)
            for (i, control) in [left, right, scrollControl, keyboardButton, menuButton].enumerated() {
                control.frame = CGRect(x: pad + CGFloat(i) * (width + gap), y: 6, width: width, height: 56)
            }
        } else {
            let gap: CGFloat = 12
            let scrollWidth: CGFloat = 64
            let mouseWidth = min(94, (bounds.width - pad * 2 - scrollWidth - gap * 3) / 2)
            let startX = max(pad, (bounds.width - scrollWidth - gap * 3 - mouseWidth * 2) / 2)
            left.frame = CGRect(x: startX, y: 16, width: mouseWidth, height: 72)
            right.frame = CGRect(x: left.frame.maxX + gap, y: 16, width: mouseWidth, height: 72)
            scrollControl.frame = CGRect(x: bounds.width - pad - scrollWidth, y: 8, width: scrollWidth, height: 88)
            let actionWidth = (bounds.width - pad * 2 - gap) / 2
            keyboardButton.frame = CGRect(x: pad, y: 100, width: actionWidth, height: 48)
            menuButton.frame = CGRect(x: keyboardButton.frame.maxX + gap, y: 100, width: actionWidth, height: 48)
        }
    }

    func releaseMouseButtons() {
        left.release()
        right.release()
    }
}

/// Sends down on touch down and up on release, so holding a button while
/// moving the cursor with another finger can drag a remote window.
private final class MouseControlButton: UIControl {
    let button: String
    var onPress: (String, Bool) -> Void = { _, _ in }
    private var pressed = false
    private let icon = UIImageView(image: UIImage(systemName: "computermouse.fill"))
    private let label = UILabel()

    init(button: String, title: String) {
        self.button = button
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.18, alpha: 1)
        layer.cornerRadius = 16
        icon.tintColor = .white
        icon.contentMode = .scaleAspectFit
        label.text = title
        label.textColor = .white
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 12, weight: .medium)
        addSubview(icon)
        addSubview(label)
        accessibilityLabel = title
        accessibilityTraits = .button
        isAccessibilityElement = true
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let small = bounds.height < 60
        icon.frame = CGRect(x: (bounds.width - 23) / 2, y: small ? 7 : 10, width: 23, height: 26)
        label.frame = CGRect(x: 2, y: small ? 34 : 40, width: bounds.width - 4, height: 18)
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        pressed = true
        backgroundColor = UIColor(white: 0.33, alpha: 1)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onPress(button, true)
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) { release() }
    override func cancelTracking(with event: UIEvent?) { release() }

    func release() {
        guard pressed else { return }
        pressed = false
        backgroundColor = UIColor(white: 0.18, alpha: 1)
        onPress(button, false)
    }
}

private final class ScrollControlView: UIView {
    var onWheel: (Int) -> Void = { _ in }
    private let up = UIImageView(image: UIImage(systemName: "chevron.up"))
    private let down = UIImageView(image: UIImage(systemName: "chevron.down"))
    private let thumb = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor(white: 0.18, alpha: 1)
        layer.cornerRadius = 16
        for icon in [up, down] {
            icon.tintColor = .white
            icon.contentMode = .scaleAspectFit
            addSubview(icon)
        }
        thumb.backgroundColor = UIColor(white: 0.82, alpha: 1)
        thumb.layer.cornerRadius = 4
        addSubview(thumb)
        isAccessibilityElement = true
        accessibilityLabel = L.t("mobile_scroll")
        accessibilityTraits = .adjustable
        let pan = UIPanGestureRecognizer(target: self, action: #selector(scroll(_:)))
        let tap = UITapGestureRecognizer(target: self, action: #selector(tap(_:)))
        tap.require(toFail: pan)
        addGestureRecognizer(pan)
        addGestureRecognizer(tap)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if bounds.width > bounds.height {
            up.frame = CGRect(x: bounds.width / 4 - 10, y: (bounds.height - 20) / 2, width: 20, height: 20)
            down.frame = CGRect(x: bounds.width * 3 / 4 - 10, y: (bounds.height - 20) / 2, width: 20, height: 20)
            thumb.frame = CGRect(x: bounds.midX - 4, y: bounds.midY - 4, width: 8, height: 8)
        } else {
            up.frame = CGRect(x: (bounds.width - 20) / 2, y: 9, width: 20, height: 20)
            down.frame = CGRect(x: (bounds.width - 20) / 2, y: bounds.height - 29, width: 20, height: 20)
            thumb.frame = CGRect(x: bounds.midX - 4, y: bounds.midY - 4, width: 8, height: 8)
        }
    }

    override func accessibilityIncrement() { onWheel(120) }
    override func accessibilityDecrement() { onWheel(-120) }

    @objc private func tap(_ gesture: UITapGestureRecognizer) {
        let point = gesture.location(in: self)
        let upHalf = bounds.width > bounds.height ? point.x < bounds.midX : point.y < bounds.midY
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        onWheel(upHalf ? 120 : -120)
    }

    @objc private func scroll(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .ended || gesture.state == .cancelled {
            backgroundColor = UIColor(white: 0.18, alpha: 1)
            return
        }
        guard gesture.state == .began || gesture.state == .changed else { return }
        backgroundColor = UIColor(white: 0.3, alpha: 1)
        let dy = gesture.translation(in: self).y
        gesture.setTranslation(.zero, in: self)
        let units = Int(dy * 9)
        if units != 0 { onWheel(units) }
    }
}
