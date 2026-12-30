import SwiftUI
import AppKit
import StandUpCore

@main
struct StandUpBuddyApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    var body: some Scene {
        MenuBarExtraScene(
            vm: appDelegate.viewModel,
            openSettings: { appDelegate.openSettings() },
            quit: { appDelegate.immediateQuit() }
        )
    }
}

/// 菜单栏专用的低频状态：与 ViewModel 的 30fps 刷新完全隔离，且菜单打开期间冻结更新
final class MenuBarModel: ObservableObject {
    @Published private(set) var countdownText = "🧍"
    @Published private(set) var countdownDetail = ""
    @Published private(set) var isSessionRunning = false
    @Published private(set) var quietHoursEnabled = true

    private weak var vm: StandUpViewModel?
    private var timer: Timer?
    private var isMenuTracking = false
    private var resumeAfter: Date = .distantPast

    init(vm: StandUpViewModel) {
        self.vm = vm
        syncNow()
        // 每秒最多同步一次（显示的是分钟级倒计时），值没变绝不触发刷新
        let t = Timer(timeInterval: 1.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        timer = t
        let nc = NotificationCenter.default
        nc.addObserver(self, selector: #selector(menuDidBegin), name: NSMenu.didBeginTrackingNotification, object: nil)
        nc.addObserver(self, selector: #selector(menuDidEnd), name: NSMenu.didEndTrackingNotification, object: nil)
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        timer?.invalidate()
    }

    @objc private func menuDidBegin() {
        isMenuTracking = true
    }

    @objc private func menuDidEnd() {
        isMenuTracking = false
        // 关闭动画结束后再恢复刷新，避免菜单快关时闪烁
        resumeAfter = Date().addingTimeInterval(0.5)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in self?.syncNow() }
    }

    @objc private func tick() {
        syncNow()
    }

    func syncNow() {
        guard !isMenuTracking, Date() >= resumeAfter, let vm else { return }
        // 菜单栏图标旁只保留分钟级或图标显示，避免每秒跳字导致菜单栏重绘
        let label = vm.isSessionRunning ? "🧍" : vm.countdownText
        if countdownText != label { countdownText = label }
        if countdownDetail != vm.countdownDetail { countdownDetail = vm.countdownDetail }
        if isSessionRunning != vm.isSessionRunning { isSessionRunning = vm.isSessionRunning }
        if quietHoursEnabled != vm.settings.quietHoursEnabled { quietHoursEnabled = vm.settings.quietHoursEnabled }
    }

    func setQuietHours(_ value: Bool) {
        quietHoursEnabled = value
    }
}

struct MenuBarExtraScene: Scene {
    let vm: StandUpViewModel
    let openSettings: () -> Void
    let quit: () -> Void
    @StateObject private var menu: MenuBarModel

    init(vm: StandUpViewModel, openSettings: @escaping () -> Void, quit: @escaping () -> Void) {
        self.vm = vm
        self.openSettings = openSettings
        self.quit = quit
        _menu = StateObject(wrappedValue: MenuBarModel(vm: vm))
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarMenuContent(vm: vm, menu: menu, openSettings: openSettings, quit: quit)
        } label: {
            Text(menu.countdownText)
                .font(.system(size: 12, weight: .medium, design: .rounded))
        }
        .menuBarExtraStyle(.menu)
    }
}

struct MenuBarMenuContent: View {
    // 普通 let 引用（不订阅 vm 的 objectWillChange），菜单内容只观察低频 menu
    let vm: StandUpViewModel
    @ObservedObject var menu: MenuBarModel
    let openSettings: () -> Void
    let quit: () -> Void

    var body: some View {
        Button("💪 立即开始一次站立监督") { vm.startSession() }
        if menu.isSessionRunning {
            Button("⏹ 结束本轮（不评分）") { vm.endSessionEarly() }
        }
        Button("😴 延后 15 分钟") { vm.snooze(minutes: 15) }
        Button("⏸️ 暂停 1 小时") { vm.pauseForOneHour() }
        Toggle(isOn: Binding(
            get: { menu.quietHoursEnabled },
            set: { vm.settings.quietHoursEnabled = $0; menu.setQuietHours($0) }
        )) {
            Text("🌙 夜间免打扰")
        }
        Divider()
        Menu("✨ 预览效果（不用真站）") {
            Button("🎉 3S 礼花结算预览") { vm.previewResult(confettiTier: true) }
            Button("🌿 A 级结算预览（也放礼花）") { vm.previewResult(confettiTier: false) }
            Menu("👯 多人站立报告预览") {
                Button("2 人搭子报告（左位 / 右位）") { vm.previewGroupResult(memberCount: 2) }
                Button("5 人天团报告（1号～5号）") { vm.previewGroupResult(memberCount: 5) }
            }
            Button("😈 刘海惩罚气泡预览") { vm.previewPenalty() }
        }
        Divider()
        Button("⚙️ 设置与摄像头权限…") { openSettings() }
        Divider()
        Button("退出「站起来」（全局 Ctrl+Q）", role: .destructive) { quit() }
            .keyboardShortcut("q", modifiers: [.control])
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    lazy var settings = AppSettings()
    lazy var viewModel = StandUpViewModel(settings: settings)

    private var windowManager: OverlayWindowManager?
    private var settingsWindow: NSWindow?
    private let quitHotkey = GlobalQuitHotkey()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        viewModel.onRequestOpenSettings = { [weak self] in self?.openSettings() }
        viewModel.onRequestImmediateQuit = { [weak self] in self?.immediateQuit() }
        quitHotkey.onTrigger = { [weak self] in self?.immediateQuit() }
        quitHotkey.register()
        windowManager = OverlayWindowManager(vm: viewModel)

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(onScreenLocked), name: NSWorkspace.sessionDidResignActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(onScreenLocked), name: NSWorkspace.screensDidSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(onScreenUnlocked), name: NSWorkspace.sessionDidBecomeActiveNotification, object: nil)
        nc.addObserver(self, selector: #selector(onScreenUnlocked), name: NSWorkspace.screensDidWakeNotification, object: nil)

        let args = CommandLine.arguments
        if args.contains("--probe-empty") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.viewModel.simulateAbsentProbeForDiagnostics() }
        }
        if args.contains("--force-probe") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.viewModel.probePresenceForDiagnostics() }
        }
        if args.contains("--force-due") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in self?.viewModel.forceDueForDiagnostics() }
        }
        if args.contains("--test-session") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.viewModel.startSession() }
        }
        if args.contains("--demo-result") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.viewModel.previewResult(confettiTier: true) }
        }
        if args.contains("--demo-result-a") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.viewModel.previewResult(confettiTier: false) }
        }
        if args.contains("--demo-group-2") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.viewModel.previewGroupResult(memberCount: 2) }
        }
        if args.contains("--demo-group-5") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.viewModel.previewGroupResult(memberCount: 5) }
        }
        if args.contains("--demo-group-session-2") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.viewModel.previewGroupSession(memberCount: 2) }
        }
        if args.contains("--demo-group-session-5") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.viewModel.previewGroupSession(memberCount: 5) }
        }
        if args.contains("--demo-penalty") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in self?.viewModel.previewPenalty() }
        }
        if let idx = args.firstIndex(of: "--snapshot"), idx + 1 < args.count {
            let dir = args[idx + 1]
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                self?.exportSnapshots(to: dir)
                NSApp.terminate(nil)
            }
        }
    }

    func immediateTeardownOnly() {
        viewModel.shutdownImmediately()
        windowManager?.closeAllImmediately()
        quitHotkey.unregister()
    }

    func immediateQuit() {
        immediateTeardownOnly()
        NSApp.terminate(nil)
    }

    func applicationWillTerminate(_ notification: Notification) {
        immediateTeardownOnly()
    }

    /// 点 Dock 图标时把设置页调出来（否则常驻后台的 App 点了没反应）
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings()
        return true
    }

    func openSettings() {
        if settingsWindow == nil {
            let win = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 540, height: 700),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            win.title = "站起来 · 设置"
            win.isReleasedWhenClosed = false
            win.contentView = NSHostingView(
                rootView: SettingsView()
                    .environmentObject(settings)
                    .environmentObject(viewModel)
            )
            win.center()
            settingsWindow = win
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc private func onScreenLocked() {
        DispatchQueue.main.async { [weak self] in self?.viewModel.handleScreenLocked() }
    }

    @objc private func onScreenUnlocked() {
        DispatchQueue.main.async { [weak self] in self?.viewModel.handleScreenUnlocked() }
    }

    // MARK: - 离屏快照验收

    private func exportSnapshots(to dir: String) {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let cardSize = NSSize(width: 476, height: 684)

        func syntheticPoints(rise: Double) -> [JointKey: CGPoint] {
            let base: Double = 0.36 + rise
            return [
                .nose: CGPoint(x: 0.50, y: base + 0.16),
                .centerHead: CGPoint(x: 0.50, y: base + 0.16),
                .neck: CGPoint(x: 0.50, y: base),
                .leftShoulder: CGPoint(x: 0.38, y: base - 0.005),
                .rightShoulder: CGPoint(x: 0.62, y: base + 0.005),
                .leftElbow: CGPoint(x: 0.33, y: base - 0.10),
                .rightElbow: CGPoint(x: 0.67, y: base - 0.10),
                .leftWrist: CGPoint(x: 0.32, y: base - 0.20),
                .rightWrist: CGPoint(x: 0.68, y: base - 0.20),
                .leftHip: CGPoint(x: 0.42, y: base - 0.24),
                .rightHip: CGPoint(x: 0.58, y: base - 0.24)
            ]
        }

        let vmAwait = StandUpViewModel(settings: AppSettings())
        vmAwait.ui.phaseKind = .awaitingStand
        vmAwait.ui.isPoseVisible = true
        vmAwait.ui.evidence = 0.18
        vmAwait.ui.evidenceLabel = "坐姿"
        vmAwait.ui.remainingGraceSeconds = 42
        vmAwait.ui.points = syntheticPoints(rise: 0)
        vmAwait.ui.notice = "肩膀抬高站稳即认 · 圆环补满 1 分钟立刻庆祝"
        renderView(SessionRootView().environmentObject(vmAwait), size: cardSize, filename: "01_session_awaiting.png", dir: dir)

        let vmStand = StandUpViewModel(settings: AppSettings())
        vmStand.ui.phaseKind = .standing
        vmStand.ui.isPoseVisible = true
        vmStand.ui.totalStandSeconds = 31.4
        vmStand.ui.targetStandSeconds = 60
        vmStand.ui.minimumStandSeconds = 15
        vmStand.ui.responseSeconds = 12.4
        vmStand.ui.evidence = 0.87
        vmStand.ui.evidenceLabel = "确认站立"
        vmStand.ui.riseWidths = 0.95
        vmStand.ui.points = syntheticPoints(rise: 0.15)
        vmStand.ui.notice = "好样的！圆环补满立刻放礼花 🔥"
        renderView(SessionRootView().environmentObject(vmStand), size: cardSize, filename: "02_session_standing.png", dir: dir)

        let vmResult = StandUpViewModel(settings: AppSettings())
        vmResult.ui.resultHoldSeconds = 12
        vmResult.ui.finishedElapsed = 6.2
        let demoDims = [
            DimensionScore(id: "duration", title: "站立时长", emoji: "⏱️", score: 100, weight: 0.25, detail: "累计站立 63 秒 / 目标 60 秒", colorHex: "#06B6D4"),
            DimensionScore(id: "response", title: "起身速度", emoji: "🚀", score: 98, weight: 0.20, detail: "提醒后 11.2 秒就被 AI 抓住站起来了", colorHex: "#F59E0B"),
            DimensionScore(id: "posture", title: "直立姿态", emoji: "📐", score: 96, weight: 0.20, detail: "肩膀水平倾斜均值 2.2°", colorHex: "#8B5CF6"),
            DimensionScore(id: "stability", title: "站姿稳定", emoji: "🧘", score: 94, weight: 0.20, detail: "重心晃动 稳如泰山", colorHex: "#10B981"),
            DimensionScore(id: "continuity", title: "一口气度", emoji: "🔗", score: 100, weight: 0.15, detail: "一气呵成，中途一次没坐下", colorHex: "#EC4899")
        ]
        let score = StandScore(total: 97.2, grade: .s3, dimensions: demoDims, standSeconds: 63, responseSeconds: 8.2, headline: "腰椎连夜给你发锦旗！", subheadline: "最亮眼的是「站立时长」· 久坐克星就是你本人")
        renderView(ResultCardView(score: score, instant: true).environmentObject(vmResult).padding(8).frame(width: cardSize.width, height: cardSize.height), size: cardSize, filename: "03_result_3s.png", dir: dir)

        for (name, intensity) in [("04_penalty_small.png", 0.06), ("05_penalty_large.png", 0.78)] {
            let vmB = StandUpViewModel(settings: AppSettings())
            vmB.snapshotMode = true
            vmB.setSnapshotBubbleIntensity(intensity)
            vmB.ui.evidence = 0.08
            let w = 286 + intensity * 420
            let bodyH = 72 + intensity * 350
            let h = bodyH + 34
            renderView(PenaltyBubbleView().environmentObject(vmB), size: NSSize(width: w, height: h), filename: name, dir: dir)
        }
        print("SNAPSHOTS_EXPORTED \(dir)")
    }

    private func renderView<V: View>(_ view: V, size: NSSize, filename: String, dir: String) {
        let host = NSHostingView(rootView: view)
        host.frame = NSRect(origin: .zero, size: size)
        host.wantsLayer = true
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.35))
        host.layoutSubtreeIfNeeded()

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else {
            window.orderOut(nil)
            return
        }
        host.cacheDisplay(in: host.bounds, to: rep)
        if let data = rep.representation(using: .png, properties: [:]) {
            try? data.write(to: URL(fileURLWithPath: "\(dir)/\(filename)"))
        }
        window.orderOut(nil)
    }
}
