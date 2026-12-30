import AppKit
import SwiftUI
import Combine

final class OverlayWindowManager {
    private weak var vm: StandUpViewModel?
    private var cancellables = Set<AnyCancellable>()

    private var cardPanel: NSPanel?
    private var bubblePanel: NSPanel?
    private var confettiPanel: NSPanel?
    private var cardVisible = false
    private var bubbleVisible = false
    private var confettiVisible = false
    private var animationTimers: [ObjectIdentifier: Timer] = [:]

    private let cardSize = NSSize(width: 476, height: 684)

    init(vm: StandUpViewModel) {
        self.vm = vm

        vm.$cardVisible
            .receive(on: RunLoop.main)
            .sink { [weak self] show in self?.setCardVisible(show) }
            .store(in: &cancellables)

        vm.$bubbleVisible
            .receive(on: RunLoop.main)
            .sink { [weak self] show in self?.setBubbleVisible(show) }
            .store(in: &cancellables)

        vm.$bubbleWindowSize
            .receive(on: RunLoop.main)
            .sink { [weak self] size in self?.updateBubbleFrame(size: size) }
            .store(in: &cancellables)

        vm.$confettiVisible
            .receive(on: RunLoop.main)
            .sink { [weak self] show in self?.setConfettiVisible(show) }
            .store(in: &cancellables)

        vm.onShakeCard = { [weak self] amp, dur in
            self?.shakeCard(amplitude: amp, duration: dur)
        }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self, let vm = self.vm else { return }
            if self.cardVisible { self.positionCard(animated: false) }
            self.updateBubbleFrame(size: vm.bubbleWindowSize)
            if self.confettiVisible, let panel = self.confettiPanel { panel.setFrame(self.confettiFrame(), display: true) }
        }
    }

    private func targetScreen() -> NSScreen? {
        NSScreen.main ?? NSScreen.screens.first
    }

    private func makePanel(size: NSSize, level: NSWindow.Level, ignoresMouse: Bool) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = level
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = ignoresMouse
        panel.isMovableByWindowBackground = false
        panel.animationBehavior = .none
        panel.acceptsMouseMovedEvents = false
        return panel
    }

    // MARK: - 主卡片窗口

    private func cardFrame() -> NSRect {
        guard let screen = targetScreen() else { return NSRect(origin: .zero, size: cardSize) }
        let x = round(screen.frame.midX - cardSize.width / 2)
        let maxY = min(screen.visibleFrame.maxY - 12, screen.frame.maxY - 44)
        let y = max(screen.visibleFrame.minY + 8, maxY - cardSize.height)
        return NSRect(x: x, y: y, width: cardSize.width, height: cardSize.height)
    }

    private func setCardVisible(_ show: Bool) {
        guard show != cardVisible else {
            if show, !cardPanel!.isVisible { cardPanel?.orderFrontRegardless() }
            return
        }
        cardVisible = show
        if show {
            if cardPanel == nil, let vm {
                let panel = makePanel(size: cardSize, level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 5), ignoresMouse: false)
                let host = NSHostingView(rootView: SessionRootView().environmentObject(vm))
                host.frame = NSRect(origin: .zero, size: cardSize)
                host.autoresizingMask = [.width, .height]
                panel.contentView = host
                cardPanel = panel
            }
            guard let panel = cardPanel else { return }
            let finalFrame = cardFrame()
            let startFrame = panel.isVisible ? panel.frame : finalFrame.offsetBy(dx: 0, dy: 44)
            panel.setFrame(startFrame, display: true)
            panel.alphaValue = panel.isVisible ? panel.alphaValue : 0
            panel.orderFrontRegardless()
            animateWindow(panel, toAlpha: 1, toFrame: finalFrame, duration: 0.3, easeOut: true, completion: nil)
        } else {
            guard let panel = cardPanel else { return }
            let target = panel.frame.offsetBy(dx: 0, dy: 28)
            animateWindow(panel, toAlpha: 0, toFrame: target, duration: 0.5, easeOut: false) { [weak self] in
                guard let self, !self.cardVisible else { return }
                panel.orderOut(nil)
            }
        }
    }

    private var shakeTimer: Timer?
    private func shakeCard(amplitude: CGFloat, duration: TimeInterval) {
        guard let panel = cardPanel, cardVisible else { return }
        shakeTimer?.invalidate()
        // 不杀掉 animateWindow 的透明度/位置动画，避免卡片卡在半路透明度（半透明根因）
        let origin = cardFrame().origin
        let start = ProcessInfo.processInfo.systemUptime
        let timer = Timer(timeInterval: 1.0 / 90.0, repeats: true) { [weak self, weak panel] t in
            guard let self, let panel else { t.invalidate(); return }
            let e = ProcessInfo.processInfo.systemUptime - start
            guard e < duration, self.cardVisible else {
                if self.cardVisible { panel.setFrameOrigin(cardFrame().origin) }
                t.invalidate()
                self.shakeTimer = nil
                return
            }
            let p = e / duration
            let decay = (1 - p) * (1 - p)
            let dx = sin(e * 95) * amplitude * decay
            let dy = cos(e * 80) * amplitude * 0.55 * decay
            panel.setFrameOrigin(NSPoint(x: origin.x + dx, y: origin.y + dy))
        }
        RunLoop.main.add(timer, forMode: .common)
        shakeTimer = timer
    }

    private func animateWindow(_ panel: NSWindow, toAlpha: CGFloat, toFrame: NSRect, duration: TimeInterval, easeOut: Bool, completion: (() -> Void)?) {
        let key = ObjectIdentifier(panel)
        animationTimers[key]?.invalidate()
        let startAlpha = panel.alphaValue
        let startFrame = panel.frame
        let startTime = ProcessInfo.processInfo.systemUptime

        var timer: Timer!
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60.0, repeats: true) { [weak self, weak panel] t in
            guard let panel else {
                t.invalidate()
                self?.animationTimers.removeValue(forKey: key)
                return
            }
            let elapsed = ProcessInfo.processInfo.systemUptime - startTime
            let raw = min(1, max(0, elapsed / duration))
            let p = easeOut ? (1 - pow(1 - raw, 3)) : (raw * raw * (3 - 2 * raw))

            panel.alphaValue = startAlpha + (toAlpha - startAlpha) * p
            let nf = NSRect(
                x: startFrame.origin.x + (toFrame.origin.x - startFrame.origin.x) * p,
                y: startFrame.origin.y + (toFrame.origin.y - startFrame.origin.y) * p,
                width: startFrame.size.width,
                height: startFrame.size.height
            )
            panel.setFrame(nf, display: true, animate: false)

            if raw >= 1 {
                t.invalidate()
                self?.animationTimers.removeValue(forKey: key)
                completion?()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimers[key] = timer
    }

    func closeAllImmediately() {
        shakeTimer?.invalidate()
        shakeTimer = nil
        for t in animationTimers.values { t.invalidate() }
        animationTimers.removeAll()
        cardVisible = false
        bubbleVisible = false
        confettiVisible = false
        cardPanel?.orderOut(nil)
        bubblePanel?.orderOut(nil)
        confettiPanel?.orderOut(nil)
    }

    private func positionCard(animated: Bool, offsetY: CGFloat = 0) {
        guard let panel = cardPanel else { return }
        let f = cardFrame().offsetBy(dx: 0, dy: offsetY)
        if animated { panel.setFrame(f, display: true, animate: true) } else { panel.setFrame(f, display: true, animate: false) }
    }

    // MARK: - 刘海惩罚气泡窗口（随大小变化保持可点击遮挡区域一致）

    private func notchMidX(on screen: NSScreen) -> CGFloat {
        if let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            let nx = (left.maxX + right.minX) / 2
            if nx > screen.frame.minX + 100 && nx < screen.frame.maxX - 100 { return nx }
        }
        return screen.frame.midX
    }

    private func updateBubbleFrame(size: NSSize) {
        guard bubbleVisible, let panel = bubblePanel, let screen = targetScreen() else { return }
        let width = min(screen.frame.width - 8, max(220, size.width))
        let totalHeight = min(screen.frame.height - 8, max(90, size.height))
        let notchX = notchMidX(on: screen)
        // 固定顶边贴屏幕顶端：从刘海向下一直长、向两边扩；下半屏在没长满前始终留出干活空间
        let centerY = screen.frame.maxY - totalHeight / 2
        let centerX = notchX
        var x = round(centerX - width / 2)
        var y = round(centerY - totalHeight / 2)
        let minX = screen.frame.minX + 4
        let maxX = max(minX, screen.frame.maxX - width - 4)
        let minY = screen.frame.minY + 4
        let maxY = max(minY, screen.frame.maxY - totalHeight - 4)
        x = min(max(x, minX), maxX)
        y = min(max(y, minY), maxY)
        panel.setFrame(NSRect(x: x, y: y, width: width, height: totalHeight), display: true, animate: false)
    }

    private func setBubbleVisible(_ show: Bool) {
        guard show != bubbleVisible else {
            if show, bubblePanel?.isVisible == false { bubblePanel?.orderFrontRegardless() }
            return
        }
        bubbleVisible = show
        if show {
            if bubblePanel == nil, let vm {
                // ignoresMouse: false：惩罚气泡就是要挡住鼠标操作，逼你站起来；只保留「暂停 1 小时」与 Ctrl+Q 作为逃生口
                let panel = makePanel(size: NSSize(width: 300, height: 120), level: .popUpMenu, ignoresMouse: false)
                let host = NSHostingView(rootView: PenaltyBubbleView().environmentObject(vm))
                host.frame = panel.contentView?.bounds ?? .zero
                host.autoresizingMask = [.width, .height]
                panel.contentView = host
                bubblePanel = panel
            }
            guard let panel = bubblePanel, let vm else { return }
            updateBubbleFrame(size: vm.bubbleWindowSize)
            panel.alphaValue = 0
            panel.orderFrontRegardless()
            animateWindow(panel, toAlpha: 1, toFrame: panel.frame, duration: 0.25, easeOut: true, completion: nil)
        } else {
            guard let panel = bubblePanel else { return }
            animateWindow(panel, toAlpha: 0, toFrame: panel.frame, duration: 0.3, easeOut: false) { [weak self] in
                guard let self, !self.bubbleVisible else { return }
                panel.orderOut(nil)
            }
        }
    }

    // MARK: - 全屏点击穿透礼花窗口

    private func confettiFrame() -> NSRect {
        targetScreen()?.frame ?? NSRect(x: 0, y: 0, width: 1512, height: 982)
    }

    private func setConfettiVisible(_ show: Bool) {
        guard show != confettiVisible else { return }
        confettiVisible = show
        if show {
            if confettiPanel == nil, let vm {
                let panel = makePanel(size: confettiFrame().size, level: NSWindow.Level(rawValue: NSWindow.Level.screenSaver.rawValue), ignoresMouse: true)
                let host = NSHostingView(rootView: ConfettiView().environmentObject(vm))
                host.frame = NSRect(origin: .zero, size: confettiFrame().size)
                host.autoresizingMask = [.width, .height]
                panel.contentView = host
                confettiPanel = panel
            }
            guard let panel = confettiPanel else { return }
            panel.setFrame(confettiFrame(), display: true)
            panel.alphaValue = 1
            panel.orderFrontRegardless()
        } else {
            guard let panel = confettiPanel else { return }
            animateWindow(panel, toAlpha: 0, toFrame: panel.frame, duration: 0.55, easeOut: false) { [weak self] in
                guard let self, !self.confettiVisible else { return }
                panel.orderOut(nil)
            }
        }
    }
}
