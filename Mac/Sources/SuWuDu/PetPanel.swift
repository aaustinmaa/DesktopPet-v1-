import AppKit
import QuartzCore
import ImageIO

final class PetPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

@MainActor final class PetView: NSView {
    let sprite = CALayer()
    let hammer = CALayer()
    private var sleepLayers: [CALayer] = []
    // Always-visible "今天 count/target" pill under the pet's feet.
    private let progressPill = CALayer()
    private let progressText = CATextLayer()
    private let progressTrack = CALayer()
    private let progressFill = CALayer()
    private var progress: (count: Int, target: Int)?
    private var currentSkin = "suwudu"
    private var cache: [String: CGImage] = [:]
    private var generation = 0
    private var down = NSPoint.zero
    private var origin = NSPoint.zero
    private var dragged = false
    private var contextClickInProgress = false
    private var pendingClick: DispatchWorkItem?
    var onClick: ((Int) -> Void)?
    var onMove: (() -> Void)?
    var onInteractionStart: (() -> Void)?
    var onDragEnd: (() -> Void)?
    var onContextMenu: ((NSEvent) -> Void)?
    var onAnimationEnd: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.addSublayer(sprite)
        layer?.addSublayer(hammer)
        sprite.contentsGravity = .resizeAspect
        sprite.magnificationFilter = .nearest
        sprite.minificationFilter = .nearest
        hammer.magnificationFilter = .nearest
        for name in ["sleeping-z-small.png", "sleeping-z-medium.png", "sleeping-z-large.png"] {
            let z = CALayer()
            z.contents = load(name)
            z.magnificationFilter = .nearest
            z.opacity = 0
            layer?.addSublayer(z)
            sleepLayers.append(z)
        }
        let ink = NSColor(red: 40/255, green: 72/255, blue: 82/255, alpha: 1).cgColor
        let jade = NSColor(red: 136/255, green: 191/255, blue: 184/255, alpha: 1).cgColor
        progressPill.backgroundColor = NSColor(red: 240/255, green: 246/255, blue: 245/255, alpha: 0.94).cgColor
        progressPill.borderColor = jade
        progressPill.borderWidth = 1
        progressText.foregroundColor = ink
        progressText.alignmentMode = .left
        progressText.contentsScale = NSScreen.main?.backingScaleFactor ?? 2
        progressTrack.backgroundColor = NSColor(red: 136/255, green: 191/255, blue: 184/255, alpha: 0.3).cgColor
        progressFill.backgroundColor = NSColor(red: 74/255, green: 146/255, blue: 136/255, alpha: 1).cgColor
        progressTrack.addSublayer(progressFill)
        progressPill.addSublayer(progressText)
        progressPill.addSublayer(progressTrack)
        progressPill.isHidden = true
        layer?.addSublayer(progressPill)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let side = min(bounds.width, bounds.height)
        let square = CGRect(x: (bounds.width - side) / 2, y: (bounds.height - side) / 2, width: side, height: side)
        sprite.frame = square
        let scale = bounds.width / 210
        hammer.frame = CGRect(x: bounds.midX + 14 - 45 * scale, y: bounds.height - 90 * scale, width: 90 * scale, height: 90 * scale)
        let coordinates: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [(252, 72, 14, 17), (268, 49, 26, 31), (294, 4, 32, 40)]
        for (index, z) in sleepLayers.enumerated() {
            let (x, y, width, height) = coordinates[index]
            let left = currentSkin == "shenqing" ? 362 - x - width - 20 : x
            let top = currentSkin == "shenqing" ? y + 30 : y
            z.frame = CGRect(x: square.minX + left * side / 362, y: square.minY + (362 - top - height) * side / 362,
                             width: width * side / 362, height: height * side / 362)
        }
        layoutProgress()
        CATransaction.commit()
    }
    func setProgress(count: Int, target: Int) {
        guard progress?.count != count || progress?.target != target else { return }
        progress = (count, target)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutProgress()
        CATransaction.commit()
    }
    private func layoutProgress() {
        guard let progress else { progressPill.isHidden = true; return }
        progressPill.isHidden = false
        let scale = max(0.6, bounds.width / 210)
        let font = NSFont.systemFont(ofSize: 10 * scale, weight: .semibold)
        let text = progress.target > 0 ? "今天 \(progress.count)/\(progress.target)" : "今天 \(progress.count) 个"
        progressText.string = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: progressText.foregroundColor ?? NSColor.black.cgColor])
        let textSize = (text as NSString).size(withAttributes: [.font: font])
        let padding = 7 * scale, height = 16 * scale
        let barWidth: CGFloat = progress.target > 0 ? 30 * scale : 0
        let gap: CGFloat = barWidth > 0 ? 5 * scale : 0
        let width = ceil(textSize.width) + barWidth + gap + padding * 2
        progressPill.frame = CGRect(x: (bounds.width - width) / 2, y: 3 * scale, width: width, height: height)
        progressPill.cornerRadius = height / 2
        progressText.frame = CGRect(x: padding, y: (height - ceil(textSize.height)) / 2, width: ceil(textSize.width) + 1, height: ceil(textSize.height))
        progressTrack.isHidden = barWidth == 0
        let barHeight = 4 * scale
        progressTrack.frame = CGRect(x: padding + ceil(textSize.width) + gap, y: (height - barHeight) / 2, width: barWidth, height: barHeight)
        progressTrack.cornerRadius = barHeight / 2
        let fraction = progress.target > 0 ? min(1, CGFloat(progress.count) / CGFloat(progress.target)) : 0
        progressFill.frame = CGRect(x: 0, y: 0, width: barWidth * fraction, height: barHeight)
        progressFill.cornerRadius = barHeight / 2
    }
    private func load(_ name: String) -> CGImage? {
        if let existing = cache[name] { return existing }
        guard let source = CGImageSourceCreateWithURL(Resources.sprite(name) as CFURL, nil), let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        cache[name] = image
        return image
    }
    func play(_ state: PetState, skin: String) {
        generation += 1
        let current = generation
        if currentSkin != skin {
            currentSkin = skin
            needsLayout = true
            layoutSubtreeIfNeeded()
        }
        let spec = AnimationSpec.make(state, skin: skin)
        let images = spec.frames.compactMap(load)
        sprite.removeAllAnimations()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sprite.contents = images.first
        CATransaction.commit()
        if images.count > 1 {
            let animation = CAKeyframeAnimation(keyPath: "contents")
            animation.values = images
            animation.calculationMode = .discrete
            animation.duration = Double(images.count) * spec.interval
            if let keyTimes = spec.keyTimes, images.count == spec.frames.count, let last = images.last {
                animation.values = images + [last]
                animation.keyTimes = keyTimes.map { NSNumber(value: $0) }
                animation.duration = spec.duration
            }
            animation.repeatCount = spec.once ? 1 : .infinity
            sprite.add(animation, forKey: "frames")
            if spec.once {
                DispatchQueue.main.asyncAfter(deadline: .now() + animation.duration) { [weak self] in
                    guard let self, self.generation == current else { return }
                    self.onAnimationEnd?()
                }
            }
        }
        for (index, z) in sleepLayers.enumerated() {
            z.removeAllAnimations()
            z.opacity = 0
            if state == .sleeping {
                // Same ten-second choreography as SpriteAnimator.StartSleepZAnimation.
                let specs: [[Double]] = [
                    [0.36, 0.424, 0.72, 0.72, 0.8, 1, 2.29, 0, 0, 51, -56.5],
                    [0.18, 0.244, 0.54, 0.54, 0.576, 0.54, 1.23, -22, 16, 29, -40.5],
                    [0, 0.064, 0.36, 0.36, 0.396, 0.43, 1, -51, 56.5, 0, 0]
                ]
                let s = specs[index]
                let factor = Double(min(bounds.width, bounds.height)) / 362
                let horizontalDirection = skin == "shenqing" ? -1.0 : 1.0
                let fade = CAKeyframeAnimation(keyPath: "opacity")
                fade.values = s[0] > 0 ? [0, 0, 1, 1, 0, 0] : [0, 1, 1, 0, 0]
                let fadeTimes = s[0] > 0 ? [0, s[0], s[1], s[3], s[4], 1] : [0, s[1], s[3], s[4], 1]
                fade.keyTimes = fadeTimes.map { NSNumber(value: $0) }
                fade.duration = 10
                func motion(_ path: String, _ start: Double, _ end: Double) -> CAKeyframeAnimation {
                    let animation = CAKeyframeAnimation(keyPath: path)
                    animation.values = s[0] > 0 ? [start, start, end, end] : [start, end, end]
                    let times = s[0] > 0 ? [0, s[0], s[2], 1] : [0, s[2], 1]
                    animation.keyTimes = times.map { NSNumber(value: $0) }
                    animation.duration = 10
                    return animation
                }
                let group = CAAnimationGroup()
                group.animations = [fade, motion("transform.scale", s[5], s[6]),
                                    motion("transform.translation.x", s[7] * factor * horizontalDirection, s[9] * factor * horizontalDirection),
                                    motion("transform.translation.y", -s[8] * factor, -s[10] * factor)]
                group.duration = 10
                group.repeatCount = .infinity
                z.add(group, forKey: "sleep")
            }
        }
    }
    func showHammer() {
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = AnimationSpec.sequence("hammer-v2", 9).compactMap(load)
        animation.calculationMode = .discrete
        animation.duration = 0.558
        hammer.contents = nil
        hammer.add(animation, forKey: "hammer")
        let scale = Double(bounds.width / 210)
        func motion(_ target: CALayer, _ path: String, _ values: [Double], _ times: [Double], _ duration: Double) {
            let animation = CAKeyframeAnimation(keyPath: path)
            animation.values = values
            animation.keyTimes = times.map { NSNumber(value: $0 / duration) }
            animation.duration = duration
            animation.timingFunctions = Array(repeating: CAMediaTimingFunction(name: .easeInEaseOut), count: values.count - 1)
            target.add(animation, forKey: path)
        }
        motion(hammer, "transform.rotation.z", [42.0, 28, -4, -58, -43].map { $0 * Double.pi / 180 }, [0, 0.12, 0.26, 0.43, 0.62], 0.62)
        motion(hammer, "transform.translation.x", [28, 18, -4, 0].map { $0 * scale }, [0, 0.18, 0.43, 0.62], 0.62)
        motion(hammer, "transform.translation.y", [34, 26, -14, -7].map { $0 * scale }, [0, 0.18, 0.43, 0.62], 0.62)
        motion(sprite, "transform.translation.y", [0, 0, -3 * scale, 0], [0, 0.36, 0.43, 0.65], 0.65)
        motion(sprite, "transform.scale.x", [1, 1, 1.018, 1], [0, 0.36, 0.43, 0.65], 0.65)
        motion(sprite, "transform.scale.y", [1, 1, 0.975, 1], [0, 0.36, 0.43, 0.65], 0.65)
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        contextClickInProgress = event.modifierFlags.contains(.control)
        if contextClickInProgress { rightMouseDown(with: event); return }
        pendingClick?.cancel()
        onInteractionStart?()
        down = NSEvent.mouseLocation
        origin = window?.frame.origin ?? .zero
        dragged = false
    }
    override func mouseDragged(with event: NSEvent) {
        let current = NSEvent.mouseLocation
        let dx = current.x - down.x, dy = current.y - down.y
        if abs(dx) + abs(dy) > 3 { dragged = true }
        if dragged { window?.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy)); onMove?() }
    }
    override func mouseUp(with event: NSEvent) {
        if contextClickInProgress { contextClickInProgress = false; return }
        guard !dragged else { onDragEnd?(); return }
        let count = event.clickCount
        // Windows responds to the first strike immediately; only defer the double
        // click so a third click can open chat without starting/pausing focus.
        if count == 1 { onClick?(1); return }
        if count == 3 { onClick?(3); return }
        guard count == 2 else { return }
        let pending = DispatchWorkItem { [weak self] in self?.onClick?(count) }
        pendingClick = pending
        DispatchQueue.main.asyncAfter(deadline: .now() + NSEvent.doubleClickInterval + 0.075, execute: pending)
    }
    override func rightMouseDown(with event: NSEvent) {
        pendingClick?.cancel()
        onInteractionStart?()
        onContextMenu?(event)
    }
}

@MainActor final class DesktopController {
    let model: AppModel
    let panel: PetPanel
    let view: PetView
    let bubble: PetPanel
    private let speechView = SpeechBubbleView(frame: .zero)
    private let contextMenu = PetContextMenuController()
    private var movementGeneration = 0
    private var positionSave: DispatchWorkItem?
    private var displayedSkin: String?
    private var progressTimer: Timer?
    var onChat: (() -> Void)?
    var makeMenu: (() -> NSMenu)?

    init(model: AppModel) {
        self.model = model
        let rect = NSRect(x: 0, y: 0, width: 300, height: 300)
        panel = PetPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        view = PetView(frame: rect)
        bubble = PetPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        for window in [panel, bubble] {
            window.isOpaque = false
            window.backgroundColor = .clear
            window.hasShadow = false
            window.hidesOnDeactivate = false
            window.isReleasedWhenClosed = false
            window.isExcludedFromWindowsMenu = true
            window.animationBehavior = .none
        }
        panel.contentView = view
        bubble.ignoresMouseEvents = true
        bubble.contentView = speechView
        view.onClick = { [weak self] count in
            guard let self else { return }
            switch count {
            case 1:
                model.singleClick()
                self.view.showHammer()
            case 2: model.toggleFocus()
            default: self.onChat?()
            }
        }
        view.onMove = { [weak self] in self?.moved() }
        view.onInteractionStart = { [weak self] in self?.movementGeneration += 1 }
        view.onDragEnd = { [weak self] in self?.clamp(); self?.moved() }
        view.onContextMenu = { [weak self] event in
            guard let self, let menu = self.makeMenu?() else { return }
            let point = self.panel.convertPoint(toScreen: event.locationInWindow)
            self.contextMenu.show(menu, at: point)
        }
        view.onAnimationEnd = { [weak model] in model?.restoreAnimation() }
        model.onStateChanged = { [weak self] state in self?.playState(state) }
        model.onSettingsChanged = { [weak self] in self?.applySettings() }
        model.onAppearanceChanged = { [weak self] in self?.applyAppearance() }
        model.onBubble = { [weak self] text in self?.showBubble(text) }
        model.onWander = { [weak self] in self?.wander() }
        applySettings()
        if let x = model.data.settings.windowX, let y = model.data.settings.windowY { panel.setFrameOrigin(NSPoint(x: x, y: y)) }
        else if let screen = NSScreen.main { panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - panel.frame.width - 30, y: screen.visibleFrame.minY + 20)) }
        clamp()
        panel.orderFrontRegardless()
        refreshProgress()
        // Cheap poll: catches finished pomodoros, journal edits, phone imports and the 21:00 day rollover.
        progressTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshProgress() }
        }
    }
    private func refreshProgress() {
        let today = model.todayProgress
        view.setProgress(count: today.count, target: today.target)
    }
    func applySettings() {
        for window in [panel, bubble] {
            window.level = model.data.settings.topmost ? .floating : .normal
            window.collectionBehavior = model.data.settings.allSpaces ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.moveToActiveSpace, .fullScreenAuxiliary]
        }
        panel.ignoresMouseEvents = model.clickThrough
        applyAppearance()
    }
    private func playState(_ state: PetState) {
        displayedSkin = model.displayedSkin
        view.play(state, skin: model.displayedSkin)
    }
    private func applyAppearance() {
        movementGeneration += 1
        panel.setContentSize(NSSize(width: 210 * model.displayedScale, height: 238 * model.displayedScale))
        // Resizing must not restart the current animation on every slider event.
        if displayedSkin != model.displayedSkin { playState(model.state) }
        clamp()
        positionBubble()
    }
    func recover() {
        movementGeneration += 1
        model.clickThrough = false
        panel.ignoresMouseEvents = false
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(NSEvent.mouseLocation) }) ?? NSScreen.main {
            panel.setFrameOrigin(NSPoint(x: screen.visibleFrame.maxX - panel.frame.width - 30, y: screen.visibleFrame.minY + 20))
        }
        panel.orderFrontRegardless()
        moved()
    }
    func hide() { contextMenu.dismiss(); movementGeneration += 1; panel.orderOut(nil); bubble.orderOut(nil) }
    func toggleClickThrough() {
        model.clickThrough.toggle()
        panel.ignoresMouseEvents = model.clickThrough
        model.say(model.clickThrough ? "鼠标穿透已开启。按 ⌃⌥P 或使用菜单栏叫回。" : "鼠标穿透已关闭。")
    }
    func clamp() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let bounds = screen.visibleFrame
        panel.setFrameOrigin(NSPoint(x: min(max(panel.frame.minX, bounds.minX), bounds.maxX - panel.frame.width),
                                     y: min(max(panel.frame.minY, bounds.minY), bounds.maxY - panel.frame.height)))
    }
    private func moved() {
        movementGeneration += 1
        positionBubble()
        model.data.settings.windowX = panel.frame.minX
        model.data.settings.windowY = panel.frame.minY
        positionSave?.cancel()
        let save = DispatchWorkItem { [weak model] in model?.persist() }
        positionSave = save
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: save)
    }
    private func showBubble(_ text: String) {
        guard !text.isEmpty, panel.isVisible else { bubble.orderOut(nil); return }
        bubble.setContentSize(NSSize(width: max(184, panel.frame.width), height: 96))
        speechView.setMessage(text)
        positionBubble()
        bubble.orderFrontRegardless()
    }
    private func positionBubble() {
        guard let screen = panel.screen ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        bubble.setContentSize(NSSize(width: max(184, panel.frame.width), height: 96))
        let x = min(max(area.minX, panel.frame.midX - bubble.frame.width / 2), area.maxX - bubble.frame.width)
        speechView.tailX = panel.frame.midX - x
        let y = min(area.maxY - bubble.frame.height, panel.frame.maxY - 6)
        bubble.setFrameOrigin(NSPoint(x: x, y: max(area.minY, y)))
    }
    private func wander() {
        guard panel.isVisible, NSEvent.pressedMouseButtons == 0,
              let screen = panel.screen else { return }
        let bounds = screen.visibleFrame
        let x = min(max(bounds.minX, panel.frame.minX + CGFloat.random(in: -90...90)), bounds.maxX - panel.frame.width)
        let y = min(max(bounds.minY, panel.frame.minY + CGFloat.random(in: -25...25)), bounds.maxY - panel.frame.height)
        // Small discrete position steps avoid a permanent rendering loop when idle.
        let start = panel.frame.origin
        movementGeneration += 1
        let generation = movementGeneration
        for step in 1...20 {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(step) * 0.05) { [weak self] in
                guard let self, self.movementGeneration == generation else { return }
                guard NSEvent.pressedMouseButtons == 0, self.model.data.settings.wander, self.model.state == .idle else {
                    self.movementGeneration += 1
                    return
                }
                let t = CGFloat(step) / 20
                self.panel.setFrameOrigin(NSPoint(x: start.x + (x - start.x) * t, y: start.y + (y - start.y) * t))
                self.positionBubble()
                if step == 20 { self.moved() }
            }
        }
    }
}
