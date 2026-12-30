import Foundation
import AppKit
import Combine
import StandUpCore

enum PhaseKind {
    case awaitingStand, standing, finished
    var debugCode: Int {
        switch self {
        case .awaitingStand: return 1
        case .standing: return 2
        case .finished: return 3
        }
    }
}

struct SessionUIState {
    var phaseKind: PhaseKind = .awaitingStand
    var score: StandScore? = nil
    var standConfirmProgress: Double = 0
    var evidence: Double = 0
    var evidenceLabel: String = "等待画面"
    var riseWidths: Double = 0
    var totalStandSeconds: Double = 0
    var targetStandSeconds: Double = 60
    var minimumStandSeconds: Double = 15
    var responseSeconds: Double = 0
    var interruptions: Int = 0
    var remainingGraceSeconds: Double = 60
    var graceSeconds: Double = 60
    var penaltyIntensity: Double = 0
    var isPoseVisible: Bool = false
    var isAwayFromDesk: Bool = false
    var isStandingPaused: Bool = false
    var notice: String = "AI 正在看你的肩膀，站起来就能识别"
    var targetReached: Bool = false
    var finishedElapsed: Double = 0
    var resultHoldSeconds: Double = 12
    var points: [JointKey: CGPoint] = [:]
    var penaltyActive: Bool = false
    var groupReport: GroupReport? = nil
    var peopleBadges: [PersonBadge] = []
    /// 里程碑特效：每次 20s、40s、40s 后每秒触发时 +1，视图监听它播放从下往上全卡刷新
    var milestoneToken: Int = 0
    var milestoneKind: Int = 0   // 1=20s, 2=40s, 3=41s后普通每秒, 4=5/10/15s节点, 5=45/50/55s超燃冲刺
    var milestoneSeconds: Int = 0
    /// 每站着一秒的节拍波纹触发器（轻量持续正反馈）
    var secondBeatToken: Int = 0
    var secondBeatIndex: Int = 0
}

struct PersonBadge: Equatable, Identifiable {
    let id: Int
    let label: String
    let colorHex: String
    let isStanding: Bool
    let standSeconds: Double
    let visible: Bool
}

final class StandUpViewModel: ObservableObject {
    let settings: AppSettings
    let camera = CameraPoseService()
    let sound = SoundPlayer()

    @Published var cardVisible = false
    @Published var bubbleVisible = false
    @Published var bubbleWindowSize = NSSize(width: 290, height: 74)

    @Published private(set) var bubbleDisplayIntensity: Double = 0
    /// 满屏后外框尺寸已封顶、内部内容继续膨胀互挤的拥挤度（0=尚未满屏）
    @Published private(set) var bubbleCrowd: Double = 0
    @Published var confettiVisible = false
    /// 礼花第几波（0 无，1/2/3 三波），驱动全屏礼花按波次发射
    @Published var confettiVolley: Int = 0

    @Published var ui = SessionUIState()
    @Published private(set) var nextSessionDate: Date
    @Published private(set) var countdownText = "30m"
    @Published private(set) var countdownDetail = "30 分钟后提醒"
    /// 到点后先静默检测有没有人：没人就完全不弹，直接等下一轮
    @Published private(set) var isProbingPresence = false
    private var probeStartedAt: Date?
    private let presenceProbeSeconds: TimeInterval = 6.0
    private var lastHandledHumanSignalCounter = 0
    @Published private(set) var penaltyPreviewActive = false
    @Published private(set) var isDemoResult = false
    @Published private(set) var isSessionRunning = false
    @Published private(set) var isSuspendedForLock = false

    var onRequestOpenSettings: (() -> Void)?
    var onRequestImmediateQuit: (() -> Void)?
    var onShakeCard: ((CGFloat, Double) -> Void)?

    private var tracker: StandSessionTracker?
    private var groupCoordinator: GroupStandCoordinator?
    private var multiConfirmSeconds: Double = 0
    private var lastMilestoneFiredSec: Int = 0
    private var lastBeatWholeSec: Int = -1
    private var isDemoGroupSession = false
    private var timer: Timer?
    private var resultStartedUptime: TimeInterval?
    private var firedCelebrationBits: Int = 0
    private var previewStartedUptime: TimeInterval = 0
    private var displayedBubbleIntensity: Double = 0
    /// 本轮会话气泡曾达到的最大强度：中途站起来消泡后，再坐下触发警告时直接接着这个大小继续长
    private var peakBubbleIntensity: Double = 0
    private var lastBubbleSoundAt: TimeInterval = -100
    private var dismissing = false
    private var sessionGeneration: Int = 0
    private var nextTickUIRefresh: TimeInterval = 0
    var snapshotMode = false
    private var debugLogPath: String? = {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--debug-log"), i + 1 < args.count { return args[i + 1] }
        return ProcessInfo.processInfo.environment["STANDUP_DEBUG_LOG"]
    }()
    private var lastDebugLogAt: TimeInterval = 0
    private var cancellables = Set<AnyCancellable>()

    init(settings: AppSettings) {
        self.settings = settings
        self.nextSessionDate = Date().addingTimeInterval(settings.intervalMinutes * 60)
        self.sound.enabled = settings.soundEnabled
        self.camera.debugLogPath = self.debugLogPath
        self.camera.onPoseSample = { [weak self] sample in
            guard let self, self.groupCoordinator == nil, let tracker = self.tracker else { return }
            var t = tracker
            t.ingest(sample)
            self.tracker = t
            self.syncFromTracker()
        }

        let t = Timer(timeInterval: 1.0 / 30.0, target: self, selector: #selector(tick), userInfo: nil, repeats: true)
        RunLoop.main.add(t, forMode: .common)
        self.timer = t
        sound.prewarm()
        camera.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        settings.objectWillChange
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
    }

    deinit { timer?.invalidate() }

    // MARK: - 对外操作

    /// 多梯度站立激励：
    /// - 5 / 10 / 15 秒：小火苗节点（kind 4）
    /// - 20 秒：第一关大爆发 + 观众「哇哇」尖叫欢呼（kind 1）
    /// - 40 秒：超燃觉醒全场欢呼（kind 2）
    /// - 41 秒后每一秒：持续每秒扫屏（kind 3），其中 45 / 50 / 55 秒升级为超燃冲刺（kind 5）+ 观众欢呼助燃
    private func fireMilestonesIfNeeded(currentSeconds: Double, isStandingActive: Bool) {
        guard isStandingActive else { return }
        let whole = Int(floor(max(0, currentSeconds)))
        guard whole > lastMilestoneFiredSec else { return }

        let prev = lastMilestoneFiredSec
        lastMilestoneFiredSec = max(lastMilestoneFiredSec, whole)

        var kind = 0
        if prev < 20 && whole >= 20 { kind = 1 }
        else if prev < 40 && whole >= 40 { kind = 2 }
        else if prev < 5 && whole >= 5 { kind = 4 }
        else if prev < 10 && whole >= 10 { kind = 4 }
        else if prev < 15 && whole >= 15 { kind = 4 }
        else if whole >= 45 && (whole == 45 || whole == 50 || whole == 55) { kind = 5 }
        else if whole >= 41 { kind = 3 }

        // 每秒节拍（不叠大声里程碑音效时给一个轻节拍）
        if whole > lastBeatWholeSec {
            lastBeatWholeSec = whole
            ui.secondBeatToken &+= 1
            ui.secondBeatIndex = whole
        }

        guard kind != 0 else {
            sound.play("pop", volume: 0.13, rate: Float(1.15 + Double(min(60, whole)) * 0.005))
            return
        }

        ui.milestoneKind = kind
        ui.milestoneSeconds = whole
        ui.milestoneToken &+= 1

        switch kind {
        case 4:
            let step = whole <= 5 ? 0.0 : (whole <= 10 ? 0.08 : 0.16)
            sound.play("chime", volume: 0.62, rate: Float(1.0 + step))
            sound.play("level_up", volume: 0.38, rate: Float(1.0 + step))
        case 1:
            sound.play("sweep_rise", volume: 0.85)
            sound.play("chime", volume: 0.7, rate: 1.12)
            sound.play("crowd_whoop", volume: 0.52)   // 观众「哇哇哇！」欢呼助燃
        case 2:
            sound.play("sweep_rise", volume: 0.95, rate: 1.08)
            sound.play("crowd_cheer", volume: 0.62)   // 团体欢呼+鼓掌爆场
            sound.play("level_up", volume: 0.45, rate: 1.15)
        case 5:
            let step = Double(whole - 45) * 0.012
            sound.play("sweep_rise", volume: 0.6, rate: Float(1.1 + step * 2))
            sound.play("crowd_whoop", volume: 0.36, rate: Float(1.05 + step))
            sound.play("chime", volume: 0.5, rate: Float(1.2 + step))
        default:
            let step = min(20, max(0, whole - 40))
            sound.play("pop", volume: Float(min(0.52, 0.26 + Double(step) * 0.013)), rate: Float(1.12 + Double(step) * 0.03))
        }
    }

    /// 到点了先偷偷看一眼有没有人：有人才弹卡片，没人连窗都不开
    private func beginPresenceProbe() {
        guard !isProbingPresence else { return }
        isProbingPresence = true
        probeStartedAt = Date()
        camera.presenceCount = 0
        camera.probeOnly = true
        camera.start()
        refreshCountdownText()
    }

    private func endPresenceProbe(startSessionIfPresent present: Bool) {
        isProbingPresence = false
        probeStartedAt = nil
        camera.probeOnly = false
        camera.stop()
        if present {
            startSession()
        } else {
            // 没人：本次直接作废，按正常间隔等下一轮
            nextSessionDate = Date().addingTimeInterval(settings.intervalMinutes * 60)
            refreshCountdownText()
        }
    }

    func startSession() {
        sessionGeneration += 1
        dismissing = false
        isSuspendedForLock = false
        confettiVisible = false
        confettiVolley = 0
        firedCelebrationBits = 0
        penaltyPreviewActive = false
        isDemoResult = false
        isDemoGroupSession = false

        var state = SessionUIState()
        state.targetStandSeconds = settings.targetStandSeconds
        state.minimumStandSeconds = settings.minimumStandSeconds
        state.graceSeconds = settings.graceSeconds
        state.remainingGraceSeconds = settings.graceSeconds
        state.resultHoldSeconds = settings.resultHoldSeconds
        ui = state
        lastMilestoneFiredSec = 0
        lastBeatWholeSec = -1

        let tr = StandSessionTracker(config: settings.config(), now: ProcessInfo.processInfo.systemUptime)
        tracker = tr
        groupCoordinator = nil
        multiConfirmSeconds = 0
        camera.resetTrackers()
        resultStartedUptime = nil
        displayedBubbleIntensity = 0
        peakBubbleIntensity = 0
        isSessionRunning = true
        bubbleVisible = false
        cardVisible = true
        sound.enabled = settings.soundEnabled
        sound.play("pop", volume: 0.45)
        camera.probeOnly = false
        lastHandledHumanSignalCounter = camera.humanSignalCounter
        camera.start() // 首次会触发系统摄像头授权弹窗
    }

    func endSessionEarly(scheduleNext: Bool = true) {
        dismissOverlays(scheduleNext: scheduleNext)
    }

    func finishNow() {
        if let g = groupCoordinator {
            g.finishEarly()
            syncFromGroup()
            return
        }
        guard var tr = tracker else { return }
        _ = tr.finishEarlyIfAllowed(at: ProcessInfo.processInfo.systemUptime)
        tracker = tr
        syncFromTracker()
    }

    /// 仅诊断用：把下一次触发时间直接置为「已到期」，用来验证调度与免打扰拦截是否真的生效

    /// 仅诊断用：立刻做一次在场检测（验证「有人才弹窗」）
    func probePresenceForDiagnostics() {
        beginPresenceProbe()
    }

    /// 仅诊断用：直接走「检测到没人」的分支（验证没人时完全不开窗）
    func simulateAbsentProbeForDiagnostics() {
        endPresenceProbe(startSessionIfPresent: false)
    }

    func forceDueForDiagnostics() {
        nextSessionDate = Date().addingTimeInterval(-1)
        refreshCountdownText()
    }

    func pauseForOneHour() {
        endSessionEarly(scheduleNext: false)
        nextSessionDate = Date().addingTimeInterval(3600)
    }

    func snooze(minutes: Double) {
        endSessionEarly(scheduleNext: false)
        nextSessionDate = Date().addingTimeInterval(minutes * 60)
    }

    func rescheduleInterval() {
        if !isSessionRunning {
            nextSessionDate = Date().addingTimeInterval(settings.intervalMinutes * 60)
        }
    }

    func resetReference() {
        if let g = groupCoordinator {
            g.resetReference()
            sound.play("pop", volume: 0.35)
            return
        }
        guard var tr = tracker else { return }
        tr.resetReference(at: ProcessInfo.processInfo.systemUptime)
        tracker = tr
        sound.play("pop", volume: 0.35)
        syncFromTracker()
    }

    func setSnapshotBubbleIntensity(_ value: Double) {
        bubbleDisplayIntensity = value
        let screenSize = (NSScreen.main ?? NSScreen.screens.first)?.frame.size ?? NSSize(width: 1512, height: 982)
        let maxBW = max(320, screenSize.width - 8)
        let maxBH = max(120, screenSize.height - 8)
        let fullI = max((maxBW - 286) / 300, (maxBH - 106) / 200)
        bubbleCrowd = max(0, value - fullI)
        bubbleWindowSize = NSSize(width: min(maxBW, 286 + value * 300), height: min(maxBH, 106 + value * 200))
    }

    func previewPenalty() {
        endSessionEarly(scheduleNext: false)
        penaltyPreviewActive = true
        previewStartedUptime = ProcessInfo.processInfo.systemUptime
        displayedBubbleIntensity = 0
        lastBubbleSoundAt = 0
        bubbleVisible = true
    }

    func stopPenaltyPreview() {
        guard penaltyPreviewActive else { return }
        penaltyPreviewActive = false
        bubbleVisible = false
    }

    func previewResult(confettiTier: Bool = true) {
        endSessionEarly(scheduleNext: false)
        camera.stop()
        isDemoGroupSession = false
        isDemoResult = true
        isSessionRunning = true
        let now = ProcessInfo.processInfo.systemUptime
        let dims = [
            DimensionScore(id: "duration", title: "站立时长", emoji: "⏱️", score: confettiTier ? 100 : 76, weight: 0.25, detail: confettiTier ? "累计站立 63 秒 / 目标 60 秒" : "累计站立 62 秒 / 目标 60 秒", colorHex: "#06B6D4"),
            DimensionScore(id: "response", title: "起身速度", emoji: "🚀", score: confettiTier ? 98 : 72, weight: 0.20, detail: confettiTier ? "提醒后 11.2 秒就被 AI 抓住站起来了" : "提醒后 48.0 秒被 AI 确认站起", colorHex: "#F59E0B"),
            DimensionScore(id: "posture", title: "直立姿态", emoji: "📐", score: confettiTier ? 96 : 80, weight: 0.20, detail: "肩膀水平倾斜均值 2.2°", colorHex: "#8B5CF6"),
            DimensionScore(id: "stability", title: "站姿稳定", emoji: "🧘", score: confettiTier ? 94 : 78, weight: 0.20, detail: "重心晃动 稳如泰山", colorHex: "#10B981"),
            DimensionScore(id: "continuity", title: "一口气度", emoji: "🔗", score: 100, weight: 0.15, detail: "一气呵成，中途一次没坐下", colorHex: "#EC4899")
        ]
        let score = confettiTier
            ? StandScore(total: 97.2, grade: .s3, dimensions: dims, standSeconds: 63, responseSeconds: 8.2, headline: "腰椎连夜给你发锦旗！", subheadline: "最亮眼的是「站立时长」· 久坐克星就是你本人")
            : StandScore(total: 74.5, grade: .a, dimensions: dims, standSeconds: 62, responseSeconds: 26, headline: "漂亮！你的身体在给你鼓掌！", subheadline: "最亮眼的是「一口气度」· A 级一样值得礼花")

        var s = SessionUIState()
        s.phaseKind = .finished
        s.score = score
        s.resultHoldSeconds = settings.resultHoldSeconds
        s.finishedElapsed = 0
        ui = s
        resultStartedUptime = now
        firedCelebrationBits = 0
        confettiVisible = false
        confettiVolley = 0
        cardVisible = true
        sound.enabled = settings.soundEnabled
        sound.play("pop", volume: 0.5)
    }

    /// 预览多人监督中的圆环卡（不打开摄像头）
    func previewGroupSession(memberCount: Int = 2) {
        endSessionEarly(scheduleNext: false)
        camera.stop()
        groupCoordinator = nil
        isDemoResult = false
        isDemoGroupSession = true
        isSessionRunning = true
        var s = SessionUIState()
        s.phaseKind = .standing
        s.totalStandSeconds = 24
        s.targetStandSeconds = settings.targetStandSeconds
        s.isPoseVisible = true
        s.notice = "全员同站时圆环才涨 · 有人坐下只暂停不清零"
        let demoLabels: [String] = memberCount == 2 ? ["左位", "右位"] : (0..<memberCount).map { "\($0 + 1)号" }
        s.peopleBadges = (0..<memberCount).map { i in
            PersonBadge(
                id: 200 + i,
                label: memberCount == 3 ? ["左位", "中位", "右位"][i] : demoLabels[i],
                colorHex: GroupStandCoordinator.palette[i % GroupStandCoordinator.palette.count],
                isStanding: i != 1,
                standSeconds: i == 1 ? 0 : 24,
                visible: true
            )
        }
        s.phaseKind = .awaitingStand // 有人没站：演示「快站起来」提示文案
        ui = s
        cardVisible = true
    }

    /// 预览 N 人并列报告（menu/CLI 演示用）
    func previewGroupResult(memberCount: Int = 2) {
        endSessionEarly(scheduleNext: false)
        camera.stop()
        groupCoordinator = nil
        isDemoGroupSession = false
        isDemoResult = true
        isSessionRunning = true
        let now = ProcessInfo.processInfo.systemUptime

        let presets: [(Double, StandGrade)] = memberCount == 2
            ? [(96.8, .s3), (89.6, .s2)]
            : [(97.5, .s3), (91.2, .s2), (83.4, .s1), (88.8, .s2), (74.6, .a)]
        let labels: [String] = memberCount == 2 ? ["左位", "右位"] : (0..<memberCount).map { "\($0 + 1)号" }
        let members: [GroupMemberScore] = (0..<memberCount).map { i in
            let total = presets[i % presets.count].0
            let grade = presets[i % presets.count].1
            let dims = [
                DimensionScore(id: "duration", title: "站立时长", emoji: "⏱️", score: 100, weight: 0.25, detail: "累计站立 60 秒", colorHex: "#06B6D4"),
                DimensionScore(id: "response", title: "起身速度", emoji: "🚀", score: 96 - Double(i), weight: 0.20, detail: "9.2 秒快速站起", colorHex: "#F59E0B"),
                DimensionScore(id: "posture", title: "直立姿态", emoji: "📐", score: 94, weight: 0.20, detail: "肩膀水平", colorHex: "#8B5CF6"),
                DimensionScore(id: "stability", title: "站姿稳定", emoji: "🧘", score: 92, weight: 0.20, detail: "稳如泰山", colorHex: "#10B981"),
                DimensionScore(id: "continuity", title: "一口气度", emoji: "🔗", score: 100, weight: 0.15, detail: "中途没坐下", colorHex: "#EC4899")
            ]
            let sc = StandScore(total: total, grade: grade, dimensions: dims, standSeconds: 60, responseSeconds: 8.5 + Double(i), headline: "", subheadline: "")
            let label = memberCount == 2 ? labels[i] : (memberCount == 3 ? ["左位", "中位", "右位"][i] : labels[i])
            return GroupMemberScore(trackID: 100 + i, label: label, colorHex: GroupStandCoordinator.palette[i % GroupStandCoordinator.palette.count], score: sc)
        }
        let avgTotal = members.map { $0.score.total }.reduce(0, +) / Double(members.count)
        let overall = StandScore(total: avgTotal, grade: StandGrade.from(score: avgTotal), dimensions: members[0].score.dimensions, standSeconds: 60, responseSeconds: 10, headline: "", subheadline: "")
        let report = GroupReport(members: members, overallScore: overall, togetherSeconds: 60)

        var s = SessionUIState()
        s.phaseKind = .finished
        s.score = overall
        s.groupReport = report
        s.resultHoldSeconds = settings.resultHoldSeconds
        s.finishedElapsed = 0
        ui = s
        resultStartedUptime = now
        firedCelebrationBits = 0
        confettiVisible = false
        confettiVolley = 0
        cardVisible = true
        sound.enabled = settings.soundEnabled
        sound.play("pop", volume: 0.5)
    }

    func handleScreenLocked() {
        isSuspendedForLock = true
        if isSessionRunning && !isDemoResult {
            dismissOverlays(scheduleNext: true, lockSafe: true)
        }
        if penaltyPreviewActive { stopPenaltyPreview() }
    }

    func handleScreenUnlocked() {
        isSuspendedForLock = false
    }

    // MARK: - 定时主循环

    @objc private func tick() {
        if snapshotMode { return }
        let now = ProcessInfo.processInfo.systemUptime
        sound.enabled = settings.soundEnabled

        // 1) 刘海气泡平滑尺寸
        var targetBubbleIntensity: Double = 0
        if penaltyPreviewActive {
            let elapsed = now - previewStartedUptime
            targetBubbleIntensity = elapsed / 5.5
            if elapsed > 42 { stopPenaltyPreview() }
        } else if isSessionRunning {
            targetBubbleIntensity = ui.penaltyIntensity
            if ui.phaseKind == .standing || ui.phaseKind == .finished { targetBubbleIntensity = 0 }
        }
        let willShowBubble = penaltyPreviewActive || (isSessionRunning && ui.penaltyActive && ui.phaseKind != .standing && ui.phaseKind != .finished)
        if willShowBubble && !bubbleVisible {
            // 再次弹出：直接恢复到上次长到的尺寸，不缩回小气泡重来
            displayedBubbleIntensity = max(displayedBubbleIntensity, peakBubbleIntensity)
        }
        let lerpFactor = targetBubbleIntensity > displayedBubbleIntensity ? 0.09 : 0.18
        displayedBubbleIntensity += (targetBubbleIntensity - displayedBubbleIntensity) * lerpFactor
        if targetBubbleIntensity == 0 && displayedBubbleIntensity < 0.01 { displayedBubbleIntensity = 0 }
        if willShowBubble {
            peakBubbleIntensity = max(peakBubbleIntensity, displayedBubbleIntensity)
        }

        let screenSize = (NSScreen.main ?? NSScreen.screens.first)?.frame.size ?? NSSize(width: 1512, height: 982)
        let maxBW = max(320, screenSize.width - 8)
        let maxBH = max(120, screenSize.height - 8)
        // 不封顶：每秒稳定长大（宽约 +19pt/s、高约 +12.5pt/s），直到撑满整块屏幕
        let bw = min(maxBW, 286 + displayedBubbleIntensity * 300)
        let bh = min(maxBH, 106 + displayedBubbleIntensity * 200)
        bubbleWindowSize = NSSize(width: bw, height: bh)
        bubbleDisplayIntensity = displayedBubbleIntensity
        let fullI = max((maxBW - 286) / 300, (maxBH - 106) / 200)
        bubbleCrowd = max(0, displayedBubbleIntensity - fullI)

        // 2) 气泡与卡片显隐
        let shouldShowBubble = willShowBubble
        let cardShouldBeShown: Bool = {
            guard isSessionRunning, !dismissing else { return false }
            return ui.phaseKind != .finished ? !shouldShowBubble : true
        }()
        if cardVisible != cardShouldBeShown { cardVisible = cardShouldBeShown }
        if bubbleVisible != shouldShowBubble { bubbleVisible = shouldShowBubble }

        if shouldShowBubble {
            if now - lastBubbleSoundAt > 14 {
                sound.play("warning", volume: now - lastBubbleSoundAt < -50 ? 0.6 : 0.38)
                lastBubbleSoundAt = now
            }
        }

        // 3) 真实会话推进 & 分拍结算导演
        if isSessionRunning && !isSuspendedForLock && !isDemoGroupSession {
            if camera.humanSignalCounter != lastHandledHumanSignalCounter {
                lastHandledHumanSignalCounter = camera.humanSignalCounter
                if var tr = tracker {
                    tr.noteHumanSignal(at: now)
                    tracker = tr
                }
            }
            if let g = groupCoordinator {
                g.advance(to: now, tracks: camera.latestTracks, humanPresent: camera.isHumanPresent(within: 10.0, now: now))
                syncFromGroup()
            } else if var tr = tracker {
                tr.advance(to: now)
                tracker = tr
                syncFromTracker()
                // 1 人监督时：画面里一旦持续 0.6 秒识别到 2 个及以上的人，马上扩成多人编制
                if camera.latestTracks.count >= 2, ui.phaseKind != .finished {
                    multiConfirmSeconds += 1.0 / 30.0
                    if multiConfirmSeconds >= 0.6 {
                        groupCoordinator = GroupStandCoordinator(
                            config: settings.config(),
                            initialTracks: camera.latestTracks,
                            now: now,
                            inheritedTogetherSeconds: ui.totalStandSeconds
                        )
                        sound.play("pop", volume: 0.5)
                        syncFromGroup()
                    }
                } else {
                    multiConfirmSeconds = 0
                }
            }

            if ui.phaseKind == .finished, let started = resultStartedUptime {
                let elapsed = now - started
                ui.finishedElapsed = elapsed
                driveCelebrationStages(elapsed: elapsed, score: ui.score)
                let reveal = ui.score?.grade.celebrationRevealSeconds ?? 4.5
                let totalDuration = reveal + settings.resultHoldSeconds
                if elapsed >= totalDuration && !dismissing {
                    dismissOverlays(scheduleNext: true)
                }
            }
        }

        // 4) 菜单栏倒计时文案
        if now >= nextTickUIRefresh {
            nextTickUIRefresh = now + 0.5
            refreshCountdownText()
        }

        // 5) 到点触发：先静默检测有没有人，没人就跳过本轮
        if isProbingPresence {
            let elapsed = Date().timeIntervalSince(probeStartedAt ?? Date())
            if camera.presenceCount > 0 {
                endPresenceProbe(startSessionIfPresent: true)
            } else if elapsed >= presenceProbeSeconds {
                endPresenceProbe(startSessionIfPresent: false)
            }
            return
        }

        if !isSessionRunning && !penaltyPreviewActive && !isSuspendedForLock && Date() >= nextSessionDate {
            if ScreenLockDetector.isScreenLocked() {
                // 锁屏中绝不触发、也不偷偷开摄像头，每 60 秒再探一次，解锁后自然恢复
                nextSessionDate = Date().addingTimeInterval(60)
            } else if settings.isInQuietHours() {
                // 夜间免打扰：直接顺延到免打扰结束时刻，半夜不打扰
                nextSessionDate = settings.nextQuietEnd().addingTimeInterval(settings.intervalMinutes * 60)
                refreshCountdownText()
            } else {
                beginPresenceProbe()
            }
        }
    }

    private func fireBit(_ bit: Int, _ body: () -> Void) {
        let mask = 1 << bit
        if firedCelebrationBits & mask == 0 {
            firedCelebrationBits |= mask
            body()
        }
    }

    private func driveCelebrationStages(elapsed: Double, score: StandScore?) {
        guard let score else { return }
        let grade = score.grade
        let waves = grade.fireworksWaveCount

        // 1) 咚！段位大字先砸下
        if elapsed >= 0.28 {
            fireBit(0) {
                sound.play("thud_grade", volume: 0.95)
                sound.play("crowd_whoop", volume: grade == .s3 ? 0.92 : 0.75, rate: grade == .s3 ? 1.08 : 1.0)
                onShakeCard?(9, 0.36)
            }
        }
        // 2) 段位刚出来立刻放第 1 波礼花（只隔 0.16 秒，不再等后面流程；A 级也放漂亮礼花）
        if elapsed >= 0.44 {
            fireBit(2) {
                confettiVisible = true
                confettiVolley = 1
                sound.play("bang1", volume: grade.isConfettiTier ? 0.92 : (grade == .a ? 0.80 : 0.5))
                sound.play("crowd_cheer", volume: 0.82)
                sound.play("applause", volume: 0.78)
            }
        }
        // 3) 咚！总分滚出来
        if elapsed >= 1.25 {
            fireBit(1) {
                sound.play("thud_score", volume: 0.92)
                sound.play("crowd_big", volume: grade.isConfettiTier ? 0.85 : 0.62)
            }
        }
        // 4) 后续礼花波次按等级递增：3S 七波拉满、2S 四波、1S 三波、A 两波，B/C 也有一波小彩纸
        if elapsed >= 2.10 {
            fireBit(3) {
                confettiVolley = 2
                sound.play(grade.isConfettiTier ? "bang2" : "bang1", volume: grade.isConfettiTier ? 0.9 : 0.72)
                sound.play("applause", volume: 0.72, rate: 1.05)
                if grade.isConfettiTier { sound.play("crowd_whoop", volume: 0.55, rate: 1.08) }
                if grade == .a { onShakeCard?(3, 0.18) }
            }
        }
        if waves >= 3, elapsed >= 2.95 {
            fireBit(4) {
                confettiVolley = 3
                sound.play("bang2", volume: 0.88)
                onShakeCard?(4, 0.2)
            }
        }
        if waves >= 4, elapsed >= 3.80 {
            fireBit(5) {
                confettiVolley = 4
                sound.play("bang2", volume: 0.92)
                sound.play("fanfare", volume: 0.28)
            }
        }
        if waves >= 5, elapsed >= 4.70 {
            fireBit(6) {
                confettiVolley = 5
                sound.play("bang3", volume: 0.98)
                sound.play("fanfare", volume: 0.38)
                onShakeCard?(6, 0.28)
            }
        }
        if waves >= 6, elapsed >= 5.70 {
            fireBit(7) {
                confettiVolley = 6
                sound.play("bang1", volume: 0.85)
                sound.play("bang2", volume: 0.6)
            }
        }
        if waves >= 7, elapsed >= 6.70 {
            fireBit(8) {
                confettiVolley = 7
                sound.play("bang3", volume: 1.0)
                sound.play("fanfare", volume: 0.5)
                onShakeCard?(8, 0.35)
            }
        }
        // 多人专属：每个人的段位依次「咚」一声，分数也依次「咚」一声接力
        if let group = ui.groupReport {
            for i in 1..<group.members.count {
                let gBit = 10 + i - 1
                let gTime = 0.28 + Double(i) * 0.14
                if elapsed >= gTime {
                    fireBit(gBit) {
                        sound.play("thud_grade", volume: Float(0.85 - Double(i) * 0.05))
                        onShakeCard?(CGFloat(12 + i), 0.24)
                    }
                }
                let sBit = 20 + i - 1
                let sTime = 1.25 + Double(i) * 0.18
                if elapsed >= sTime {
                    fireBit(sBit) {
                        sound.play("thud_score", volume: 0.8)
                    }
                }
            }
        }
        // 5) 恭喜横幅高亮礼音（S 和 A 都在 2.2s 早早给到）
        if elapsed >= 2.2 {
            fireBit(9) {
                sound.play("chime", volume: 0.55)
                sound.play("crowd_cheer", volume: 0.65, rate: 1.05)
                sound.play("applause", volume: 0.68, rate: 0.98)
            }
        }
        // 6) 4 秒后掌声与欢呼再续一波，整场庆祝十几秒都热热闹闹不冷场
        if elapsed >= 3.6 {
            fireBit(40) {
                sound.play("crowd_big", volume: 0.55, rate: 1.04)
                sound.play("applause", volume: 0.62)
            }
        }
        if elapsed >= 6.0 {
            fireBit(41) {
                sound.play("crowd_whoop", volume: 0.42)
                sound.play("applause", volume: 0.48)
            }
        }
    }

    private func syncFromGroup() {
        guard let g = groupCoordinator else { return }
        if g.isFinished, let report = g.report {
            if report.members.count >= 2 {
                ui.groupReport = report
                ui.score = report.overallScore
            } else if let only = report.members.first {
                ui.groupReport = nil
                ui.score = only.score
            }
            if ui.phaseKind != .finished {
                resultStartedUptime = ProcessInfo.processInfo.systemUptime
                firedCelebrationBits = 0
                ui.finishedElapsed = 0
                confettiVisible = false
                confettiVolley = 0
                camera.stop()
                sound.play("pop", volume: 0.5)
            }
            ui.phaseKind = .finished
        } else {
            ui.phaseKind = g.allStandingNow ? .standing : .awaitingStand
        }
        ui.totalStandSeconds = g.togetherSeconds
        fireMilestonesIfNeeded(currentSeconds: g.togetherSeconds, isStandingActive: g.allStandingNow && !g.isFinished)
        ui.targetStandSeconds = g.config.targetStandSeconds
        ui.penaltyActive = g.penaltyActive
        ui.penaltyIntensity = g.penaltyIntensity
        ui.remainingGraceSeconds = max(0, g.config.graceSeconds - g.idleGraceSeconds)
        ui.isPoseVisible = camera.isHumanPresent(within: 10.0) || g.slots.values.contains { $0.isPoseFresh }
        if let latest = camera.latestSample { ui.points = latest.points }
        let evs = g.slots.values.map { $0.smoothedEvidence }
        ui.evidence = evs.isEmpty ? 0 : evs.reduce(0, +) / Double(evs.count)
        ui.notice = "全员同站时圆环才涨 · 有人坐下只暂停不清零"
        let labels = g.labelsByTrackID
        ui.peopleBadges = g.sortedMemberIDs.enumerated().map { idx, tid in
            let st = g.slots[tid] ?? GroupStandCoordinator.SlotState()
            return PersonBadge(
                id: tid,
                label: labels[tid] ?? "\(idx + 1)",
                colorHex: GroupStandCoordinator.palette[idx % GroupStandCoordinator.palette.count],
                isStanding: st.isStanding && st.isPoseFresh,
                standSeconds: st.standSeconds,
                visible: st.visibleNow
            )
        }
    }

    private func syncFromTracker() {
        guard let tr = tracker else { return }
        switch tr.phase {
        case .awaitingStand: ui.phaseKind = .awaitingStand
        case .standing: ui.phaseKind = .standing
        case .finished(let score):
            if ui.phaseKind != .finished {
                ui.score = score
                resultStartedUptime = ProcessInfo.processInfo.systemUptime
                firedCelebrationBits = 0
                ui.finishedElapsed = 0
                confettiVisible = false
                confettiVolley = 0
                camera.stop() // 出分后立即关闭摄像头
                sound.play("pop", volume: 0.5)
            }
            ui.phaseKind = .finished
        }

        ui.standConfirmProgress = tr.standConfirmProgress
        ui.evidence = tr.smoothedEvidence
        ui.evidenceLabel = tr.latestEvidence.label
        ui.riseWidths = tr.latestEvidence.riseWidths
        ui.totalStandSeconds = tr.totalStandSeconds
        fireMilestonesIfNeeded(currentSeconds: tr.totalStandSeconds, isStandingActive: ui.phaseKind == .standing)
        ui.targetStandSeconds = tr.config.targetStandSeconds
        ui.minimumStandSeconds = tr.config.minimumStandSeconds
        ui.responseSeconds = tr.responseSeconds
        ui.interruptions = tr.interruptions
        ui.remainingGraceSeconds = tr.remainingGraceSeconds
        ui.graceSeconds = tr.config.graceSeconds
        ui.penaltyIntensity = tr.penaltyIntensity
        ui.isPoseVisible = !tr.isAwayFromDesk || tr.isPoseFresh
        ui.isAwayFromDesk = tr.isAwayFromDesk
        ui.isStandingPaused = tr.isStandingPaused
        ui.notice = tr.notice
        ui.targetReached = tr.targetReached
        ui.points = tr.latestSample?.points ?? [:]
        ui.resultHoldSeconds = settings.resultHoldSeconds
        ui.penaltyActive = tr.penaltyActive

        if let path = debugLogPath, tr.lastUpdateAt - lastDebugLogAt >= 0.25 {
            lastDebugLogAt = tr.lastUpdateAt
            let sy = tr.latestSample?.shoulderMid.map { Double($0.y) } ?? -1
            let line = String(format: "STATE phase=%d smooth=%.3f sy=%.3f stand=%.1f penalty=%d\n",
                ui.phaseKind.debugCode, tr.smoothedEvidence, sy, tr.totalStandSeconds, tr.penaltyActive ? 1 : 0)
            if let data = line.data(using: .utf8) {
                if !FileManager.default.fileExists(atPath: path) {
                    FileManager.default.createFile(atPath: path, contents: data)
                } else if let fh = FileHandle(forWritingAtPath: path) {
                    _ = try? fh.seekToEnd()
                    _ = try? fh.write(contentsOf: data)
                    try? fh.close()
                }
            }
        }
    }

    func shutdownImmediately() {
        sessionGeneration += 1
        dismissing = false
        cardVisible = false
        bubbleVisible = false
        confettiVisible = false
        confettiVolley = 0
        penaltyPreviewActive = false
        isSessionRunning = false
        isDemoResult = false
        isDemoGroupSession = false
        groupCoordinator = nil
        multiConfirmSeconds = 0
        camera.stop()
        tracker = nil
        resultStartedUptime = nil
        firedCelebrationBits = 0
    }

    private func dismissOverlays(scheduleNext: Bool, lockSafe: Bool = false) {
        guard !dismissing else { return }
        dismissing = true
        sessionGeneration += 1
        let gen = sessionGeneration

        cardVisible = false
        bubbleVisible = false
        confettiVisible = false
        confettiVolley = 0
        penaltyPreviewActive = false
        camera.stop()
        tracker = nil
        resultStartedUptime = nil
        firedCelebrationBits = 0
        isSessionRunning = false
        isDemoResult = false

        if scheduleNext {
            nextSessionDate = Date().addingTimeInterval(settings.intervalMinutes * 60)
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + (lockSafe ? 0.05 : 0.55)) { [weak self] in
            guard let self, self.sessionGeneration == gen else { return }
            guard !self.isSessionRunning && !self.penaltyPreviewActive else {
                self.dismissing = false
                return
            }
            self.ui = SessionUIState()
            self.groupCoordinator = nil
            self.displayedBubbleIntensity = 0
            self.dismissing = false
            self.bubbleWindowSize = NSSize(width: 286, height: 72)
            self.bubbleDisplayIntensity = 0
        }
        refreshCountdownText()
    }

    private func refreshCountdownText() {
        if penaltyPreviewActive {
            countdownText = "😈"
            countdownDetail = "正在预览刘海惩罚气泡"
        } else if isSessionRunning {
            switch ui.phaseKind {
            case .awaitingStand:
                countdownText = "起来"
                countdownDetail = "等待站立监督中（无需坐姿校准）"
            case .standing:
                countdownText = "\(Int(ui.totalStandSeconds))s"
                countdownDetail = "已站立 \(Int(ui.totalStandSeconds)) 秒，站满自动庆祝"
            case .finished:
                countdownText = "🎉"
                countdownDetail = "本轮评分已完成"
            }
        } else if isProbingPresence {
            countdownText = "🔍"
            countdownDetail = "正在静默检测有没有人（没人就不打扰你）"
        } else if settings.isInQuietHours() {
            countdownText = "🌙"
            let df = DateFormatter()
            df.dateFormat = "HH:mm"
            countdownDetail = "夜间免打扰中（\(settings.quietHoursLabel)），\(df.string(from: nextSessionDate)) 之后才会提醒"
        } else if ScreenLockDetector.isScreenLocked() {
            countdownText = "🔒"
            countdownDetail = "电脑已锁屏，解锁后才会提醒"
        } else {
            let remain = max(0, nextSessionDate.timeIntervalSince(Date()))
            let mins = Int(ceil(remain / 60))
            countdownText = "\(mins)m"
            if remain >= 60 {
                countdownDetail = "\(Int(remain / 60)) 分 \(Int(remain.truncatingRemainder(dividingBy: 60))) 秒后站立提醒"
            } else {
                countdownDetail = "\(Int(remain)) 秒后站立提醒"
            }
        }
    }
}

enum ScreenLockDetector {
    static func isScreenLocked() -> Bool {
        guard let dict = CGSessionCopyCurrentDictionary() as? [String: Any] else { return false }
        if let locked = dict["CGSSessionScreenIsLocked"] as? Bool { return locked }
        return false
    }
}
