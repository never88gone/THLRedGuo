import UIKit

public class TVTouchCapturingView: UIView, UIGestureRecognizerDelegate {
    var onPanBegan: (() -> Void)?
    var onPanChanged: ((CGFloat) -> Void)?
    var onPanEnded: (() -> Void)?
    var onLeftArrow: (() -> Void)?
    var onRightArrow: (() -> Void)?
    var onUpArrow: (() -> Void)?
    var onDownArrow: (() -> Void)?
    var onSelect: (() -> Void)?
    var onTouchTap: (() -> Void)?
    var onPlayPause: (() -> Void)?
    var onMenu: (() -> Void)?

    private var lastPhysicalPressTime: TimeInterval = 0
    private var lastSwipeTime: TimeInterval = 0

    public override var canBecomeFocused: Bool {
        return true
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = true
        backgroundColor = TVColors.uiClear
        isAccessibilityElement = true
        accessibilityTraits = [.button]
        accessibilityIdentifier = "player.wake"
        accessibilityLabel = "显示播放控制"

        let indirectTouchType = [NSNumber(value: UITouch.TouchType.indirect.rawValue)]

        // 1. Siri Remote 触控表面滑动手势（仅响应触摸滑动）
        let panGesture = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        panGesture.allowedTouchTypes = indirectTouchType
        panGesture.cancelsTouchesInView = false
        panGesture.delegate = self
        addGestureRecognizer(panGesture)

        // 2. 遥控器 Select 区域轻触手势（无需物理按下，仅响应触摸轻拍）
        let indirectTap = UITapGestureRecognizer(target: self, action: #selector(handleIndirectTouchTap))
        indirectTap.allowedTouchTypes = indirectTouchType
        indirectTap.allowedPressTypes = []
        indirectTap.cancelsTouchesInView = false
        indirectTap.require(toFail: panGesture)
        indirectTap.delegate = self
        addGestureRecognizer(indirectTap)

        // 3. 遥控器 Select 物理确认按键手势
        let selectTap = UITapGestureRecognizer(target: self, action: #selector(handleSelectPress))
        selectTap.allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        selectTap.allowedTouchTypes = []
        selectTap.cancelsTouchesInView = false
        selectTap.delegate = self
        addGestureRecognizer(selectTap)

        // 4. 遥控器触控板轻扫手势（仅响应触摸轻扫，不与物理方向键重复）
        let swipeRight = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipeRight))
        swipeRight.direction = .right
        swipeRight.allowedTouchTypes = indirectTouchType
        swipeRight.cancelsTouchesInView = false
        swipeRight.delegate = self
        addGestureRecognizer(swipeRight)

        let swipeLeft = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipeLeft))
        swipeLeft.direction = .left
        swipeLeft.allowedTouchTypes = indirectTouchType
        swipeLeft.cancelsTouchesInView = false
        swipeLeft.delegate = self
        addGestureRecognizer(swipeLeft)

        let swipeUp = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipeUp))
        swipeUp.direction = .up
        swipeUp.allowedTouchTypes = indirectTouchType
        swipeUp.cancelsTouchesInView = false
        swipeUp.delegate = self
        addGestureRecognizer(swipeUp)

        let swipeDown = UISwipeGestureRecognizer(target: self, action: #selector(handleSwipeDown))
        swipeDown.direction = .down
        swipeDown.allowedTouchTypes = indirectTouchType
        swipeDown.cancelsTouchesInView = false
        swipeDown.delegate = self
        addGestureRecognizer(swipeDown)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func handleSwipeLeft() {
        guard CACurrentMediaTime() - lastPhysicalPressTime > 0.25 else { return }
        lastSwipeTime = CACurrentMediaTime()
        onLeftArrow?()
    }

    @objc private func handleSwipeRight() {
        guard CACurrentMediaTime() - lastPhysicalPressTime > 0.25 else { return }
        lastSwipeTime = CACurrentMediaTime()
        onRightArrow?()
    }

    @objc private func handleSwipeUp() {
        guard CACurrentMediaTime() - lastPhysicalPressTime > 0.25 else { return }
        lastSwipeTime = CACurrentMediaTime()
        onUpArrow?()
    }

    @objc private func handleSwipeDown() {
        guard CACurrentMediaTime() - lastPhysicalPressTime > 0.25 else { return }
        lastSwipeTime = CACurrentMediaTime()
        onDownArrow?()
    }

    @objc func handleSelectPress() {
        lastPhysicalPressTime = CACurrentMediaTime()
        onSelect?()
    }

    @objc func handleIndirectTouchTap() {
        let now = CACurrentMediaTime()
        guard now - lastPhysicalPressTime > 0.35, now - lastSwipeTime > 0.3 else { return }
        onTouchTap?()
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            onPanBegan?()
        case .changed:
            let translation = recognizer.translation(in: self)
            onPanChanged?(translation.x)
        case .ended, .cancelled:
            lastSwipeTime = CACurrentMediaTime()
            onPanEnded?()
        default:
            break
        }
    }

    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }

    public override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        if !presses.isEmpty {
            lastPhysicalPressTime = CACurrentMediaTime()
        }
        super.pressesBegan(presses, with: event)
    }
}
