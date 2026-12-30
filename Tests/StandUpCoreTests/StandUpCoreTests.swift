import XCTest
import CoreGraphics
@testable import StandUpCore

final class StandUpCoreTests: XCTestCase {
    /// 2D 样本：不用 3D 腿部推断，只看画面里的肩膀位置
    func make2DSample(t: TimeInterval, shoulderY: Double, tilt: Double = 0.003) -> PoseSample {
        let sw = 0.24
        return PoseSample(timestamp: t, points: [
            .leftShoulder: CGPoint(x: 0.5 - sw/2, y: shoulderY - tilt),
            .rightShoulder: CGPoint(x: 0.5 + sw/2, y: shoulderY + tilt),
            .nose: CGPoint(x: 0.5, y: shoulderY + 0.16),
            .neck: CGPoint(x: 0.5, y: shoulderY)
        ])
    }

    func testGradeThresholdsAndRankLetters() {
        XCTAssertEqual(StandGrade.from(score: 96), .s3)
        XCTAssertEqual(StandGrade.s3.rankLetters, "SSS")
        XCTAssertTrue(StandGrade.s3.isConfettiTier)
        XCTAssertEqual(StandGrade.from(score: 90), .s2)
        XCTAssertEqual(StandGrade.s2.rankLetters, "SS")
        XCTAssertEqual(StandGrade.from(score: 80), .s1)
        XCTAssertEqual(StandGrade.s1.rankLetters, "S")
        XCTAssertTrue(StandGrade.s1.isConfettiTier)
        XCTAssertEqual(StandGrade.from(score: 79.9), .a)
        XCTAssertFalse(StandGrade.a.isConfettiTier)
        XCTAssertEqual(StandGrade.from(score: 60), .b)
        XCTAssertEqual(StandGrade.from(score: 30), .c)
    }

    func testNoCalibrationNeededAndAutoFinishAtTargetWithoutSitting() {
        var cfg = SessionConfig()
        cfg.graceSeconds = 60
        cfg.minimumStandSeconds = 8
        cfg.targetStandSeconds = 15
        var tracker = StandSessionTracker(config: cfg, now: 0)
        var t: TimeInterval = 0

        // 打开就坐着（没有任何校准阶段），肩膀在画面下方 y=0.15
        for _ in 0..<40 {
            tracker.ingest(make2DSample(t: t, shoulderY: 0.15))
            t += 0.1
        }
        if case .awaitingStand = tracker.phase {} else { XCTFail("未站起时应保持等待站立，当前 \(tracker.phase)") }
        XCTAssertLessThan(tracker.smoothedEvidence, 0.05)
        XCTAssertFalse(tracker.penaltyActive)

        // 站起来：肩膀升到 y=0.46。持续站着，绝不发送坐下画面
        var finishedStandSeconds: Double = -1
        for _ in 0..<400 {
            if case .finished(let s) = tracker.phase {
                finishedStandSeconds = s.standSeconds
                break
            }
            tracker.ingest(make2DSample(t: t, shoulderY: 0.46))
            t += 0.1
        }
        guard case .finished(let score) = tracker.phase else {
            XCTFail("站满目标时长应当自动结算出分")
            return
        }
        XCTAssertGreaterThanOrEqual(finishedStandSeconds, cfg.targetStandSeconds - 0.1)
        XCTAssertLessThan(finishedStandSeconds, cfg.targetStandSeconds + 1.0)
        XCTAssertTrue(score.grade.isConfettiTier, "反应快、姿态正应得 S 级，实际 \(score.total)")
        XCTAssertEqual(score.dimensions.count, 5)
        for d in score.dimensions { XCTAssertTrue((0...100).contains(d.score)) }
        XCTAssertFalse(tracker.penaltyActive)
    }

    func testEarlySitDoesNotFinishAndCanResumeAccumulation() {
        var cfg = SessionConfig()
        cfg.graceSeconds = 60
        cfg.targetStandSeconds = 30
        var tracker = StandSessionTracker(config: cfg, now: 0)
        var t: TimeInterval = 0

        // 先坐 3 秒建立低肩位参考
        for _ in 0..<30 { tracker.ingest(make2DSample(t: t, shoulderY: 0.15)); t += 0.1 }
        // 只站 8 秒（不够 30 秒）
        for _ in 0..<110 { tracker.ingest(make2DSample(t: t, shoulderY: 0.46)); t += 0.1 }
        if case .standing = tracker.phase {} else { XCTFail("此时应处于站立中") }
        // 坐下 3 秒：不能出分，应回到等待站立并保留已站累计
        for _ in 0..<40 { tracker.ingest(make2DSample(t: t, shoulderY: 0.15)); t += 0.1 }
        if case .finished = tracker.phase {
            XCTFail("未满目标时长坐下绝不能结算放礼花")
        }
        if case .awaitingStand = tracker.phase {} else { XCTFail("中途坐下应回到等待站立") }
        XCTAssertEqual(tracker.interruptions, 1)
        XCTAssertGreaterThan(tracker.totalStandSeconds, 6)
        XCTAssertLessThan(tracker.totalStandSeconds, 30)

        // 再站起来补足剩余时长 -> 自动结算
        var loopGuard = 0
        while loopGuard < 800 {
            if case .finished = tracker.phase { break }
            tracker.ingest(make2DSample(t: t, shoulderY: 0.46))
            t += 0.1
            loopGuard += 1
        }
        if case .finished = tracker.phase {} else { XCTFail("补足累计时长期望自动结算") }
    }

    func testPunishmentBubbleActivatesAfterGraceAndClearsOnStand() {
        var cfg = SessionConfig()
        cfg.graceSeconds = 5
        var tracker = StandSessionTracker(config: cfg, now: 0)
        var t: TimeInterval = 0
        // 从第 0 秒开始坐着，无需 2.5s 校准，5s 宽限后即触发惩罚
        for _ in 0..<75 { tracker.ingest(make2DSample(t: t, shoulderY: 0.15)); t += 0.1 }
        XCTAssertTrue(tracker.penaltyActive)
        XCTAssertGreaterThan(tracker.penaltyIntensity, 0)

        for _ in 0..<40 { tracker.ingest(make2DSample(t: t, shoulderY: 0.47)); t += 0.1 }
        XCTAssertFalse(tracker.penaltyActive, "站起来后惩罚应立即解除")
    }

    /// 用户真实坐姿肩位约 0.39：正常坐姿前后晃、耸肩放松 60 秒绝不能误判成站立
    func testRealisticSittingAround039NeverFalsePositive() {
        var cfg = SessionConfig()
        cfg.graceSeconds = 120
        cfg.targetStandSeconds = 45
        var tracker = StandSessionTracker(config: cfg, now: 0)
        var t: TimeInterval = 0
        var maxSmooth = 0.0
        for i in 0..<600 {
            // 坐姿 0.36 ~ 0.43 之间缓慢来回晃动（肩宽 0.26）
            let sy = 0.39 + 0.035 * sin(Double(i) * 0.13)
            tracker.ingest(make2DSample(t: t, shoulderY: sy))
            maxSmooth = max(maxSmooth, tracker.smoothedEvidence)
            t += 0.1
        }
        if case .standing = tracker.phase {
            XCTFail("坐姿肩位 0.39 晃动绝不能判成站立，maxSmooth=\(maxSmooth)")
        }
        XCTAssertLessThan(maxSmooth, 0.18, "坐姿最大置信度应远低于确认线，实际 \(maxSmooth)")

        // 真站起来：肩位抬升到 0.66（上升 0.27 ≈ 1 个肩宽），应当识别并站满自动结算
        var finished = false
        for _ in 0..<700 {
            if case .finished = tracker.phase { finished = true; break }
            tracker.ingest(make2DSample(t: t, shoulderY: 0.66))
            t += 0.1
        }
        XCTAssertTrue(finished, "从 0.39 真站起到 0.66 应当识别并自动站满结算")
    }

    func testHumanSignalWithoutSkeletonStillTriggersWarning() {
        var cfg = SessionConfig()
        cfg.graceSeconds = 10
        var tracker = StandSessionTracker(config: cfg, now: 0)
        var t: TimeInterval = 0
        // 骨架一次都不给（模拟肩膀出画/低头），但人脸/上半身通道持续报告人在
        while t < 14 {
            tracker.noteHumanSignal(at: t)
            tracker.advance(to: t)
            t += 0.1
        }
        XCTAssertFalse(tracker.isAwayFromDesk, "有人体信号就不算离开工位")
        XCTAssertTrue(tracker.penaltyActive, "人在不愿意站、坐满免罚时间，即使骨架没锁定也必须触发警告")
    }

    func testGroupHumanPresentKeepsGraceAccumulatingEvenWithoutSkeletons() {
        var cfg = SessionConfig()
        cfg.graceSeconds = 10
        cfg.targetStandSeconds = 60
        let g = GroupStandCoordinator(config: cfg, initialTracks: [:], now: 0)
        var t: TimeInterval = 0
        while t < 14 {
            g.advance(to: t, tracks: [:], humanPresent: true)
            t += 0.1
        }
        XCTAssertTrue(g.penaltyActive, "有人体信号但骨架暂时缺失，多人宽限期也不能停走")
    }

    func testStandTwoSecondsThenSitTriggersWarningAgainAfterGrace() {
        var cfg = SessionConfig()
        cfg.graceSeconds = 15
        var tracker = StandSessionTracker(config: cfg, now: 0)
        var t: TimeInterval = 0
        // 先坐 15 秒触发第一次警告
        while t < 16 {
            tracker.ingest(make2DSample(t: t, shoulderY: 0.39))
            t += 0.1
        }
        XCTAssertTrue(tracker.penaltyActive, "首次坐满免罚期应触发警告")

        // 站起来满 2.5 秒（确认站立，警告消失）
        let standStart = t
        while t < standStart + 2.5 {
            tracker.ingest(make2DSample(t: t, shoulderY: 0.66))
            t += 0.1
        }
        XCTAssertFalse(tracker.penaltyActive, "站起来后警告必须消失")

        // 坐下：允许退回待站（2 秒）+ 15 秒免罚期，窗口内必须再次触发警告
        let sitStart = t
        var firedAgain = false
        while t < sitStart + 20 {
            tracker.ingest(make2DSample(t: t, shoulderY: 0.39))
            if tracker.penaltyActive { firedAgain = true; break }
            t += 0.1
        }
        XCTAssertTrue(firedAgain, "站 2 秒再坐下、再过约 15 秒不站，必须继续出 warning")
    }

    func testLeavingDeskPausesPunishment() {
        var cfg = SessionConfig()
        cfg.graceSeconds = 10
        var tracker = StandSessionTracker(config: cfg, now: 0)
        var t: TimeInterval = 0
        while t < 42 {
            tracker.ingest(PoseSample(timestamp: t, points: [:], threeD: nil))
            t += 0.1
        }
        XCTAssertTrue(tracker.isAwayFromDesk)
        XCTAssertFalse(tracker.penaltyActive, "一直不在镜头前不能冤枉用户罚他")
    }


    private func sampleAtX(t: TimeInterval, x: Double, shoulderY: Double) -> PoseSample {
        let sw = 0.16
        return PoseSample(timestamp: t, points: [
            .leftShoulder: CGPoint(x: x - sw/2, y: shoulderY),
            .rightShoulder: CGPoint(x: x + sw/2, y: shoulderY),
            .nose: CGPoint(x: x, y: shoulderY + 0.15),
            .neck: CGPoint(x: x, y: shoulderY)
        ])
    }

    /// 1人 -> 识别到第2人自动变2人：一人坐一人站时圆环不涨，两人同站满目标出两人报告
    func testGroupAutoExpandsFromOneToTwo() {
        var cfg = SessionConfig()
        cfg.targetStandSeconds = 20
        cfg.graceSeconds = 60
        let first = [10: sampleAtX(t: 0, x: 0.3, shoulderY: 0.68)]
        let g = GroupStandCoordinator(config: cfg, initialTracks: first, now: 0, inheritedTogetherSeconds: 3)
        var t: TimeInterval = 0
        // 前 1 秒只有左位一人站着；随后右位加入进来（坐着 0.38），持续 15 秒 -> 圆环停在 3s 附近不涨
        for _ in 0..<10 {
            g.advance(to: t, tracks: [10: sampleAtX(t: t, x: 0.3, shoulderY: 0.68)])
            t += 0.1
        }
        for _ in 0..<150 {
            g.advance(to: t, tracks: [
                10: sampleAtX(t: t, x: 0.3, shoulderY: 0.68),
                20: sampleAtX(t: t, x: 0.75, shoulderY: 0.38)
            ])
            t += 0.1
        }
        XCTAssertEqual(g.memberCount, 2, "识别到第二个人后应自动变成2人编制")
        XCTAssertLessThan(g.togetherSeconds, 4.5, "只有一人站着时圆环不应上涨")

        // 右位也站起来，两人一起站满 20 秒 -> 结算出左位/右位两份成绩
        var finished = false
        for _ in 0..<450 {
            g.advance(to: t, tracks: [
                10: sampleAtX(t: t, x: 0.3, shoulderY: 0.69),
                20: sampleAtX(t: t, x: 0.75, shoulderY: 0.68)
            ])
            t += 0.1
            if g.isFinished { finished = true; break }
        }
        XCTAssertTrue(finished)
        let report = g.report!
        XCTAssertEqual(report.members.count, 2)
        XCTAssertEqual(report.members[0].label, "左位")
        XCTAssertEqual(report.members[1].label, "右位")
        XCTAssertEqual(report.overallScore.grade.isConfettiTier || report.overallScore.grade == .a, true)
    }

    /// 识别到 5 个人变成 5 人模式，出 5 份报告；有人中途离场 4s 后缩回 2 人
    func testGroupFivePeopleAndDepartureShrink() {
        var cfg = SessionConfig()
        cfg.targetStandSeconds = 30
        cfg.graceSeconds = 60
        let initial = [1: sampleAtX(t: 0, x: 0.5, shoulderY: 0.68)]
        let g = GroupStandCoordinator(config: cfg, initialTracks: initial, now: 0)
        var t: TimeInterval = 0
        let xs: [Double] = [0.15, 0.33, 0.50, 0.67, 0.85]
        // 5 个人陆续进入画面，给足 0.7s 新面孔确认窗口
        for _ in 0..<40 {
            var tracks: [Int: PoseSample] = [:]
            for (i, x) in xs.enumerated() { tracks[i + 1] = sampleAtX(t: t, x: x, shoulderY: 0.68) }
            g.advance(to: t, tracks: tracks)
            t += 0.1
        }
        XCTAssertEqual(g.memberCount, 5, "识别到5个人必须变成5人编制")

        // 让编号 4、5（最右两位）离场 4.5 秒，其余 3 人继续站着
        for _ in 0..<45 {
            var tracks: [Int: PoseSample] = [:]
            for (i, x) in xs.prefix(3).enumerated() { tracks[i + 1] = sampleAtX(t: t, x: x, shoulderY: 0.68) }
            g.advance(to: t, tracks: tracks)
            t += 0.1
        }
        XCTAssertEqual(g.memberCount, 3, "离场超 4 秒的 2 人移出后应缩回 3 人")

        // 剩下 3 人继续同站直到满 30s 出报告
        for _ in 0..<500 where !g.isFinished {
            var tracks: [Int: PoseSample] = [:]
            for (i, x) in xs.prefix(3).enumerated() { tracks[i + 1] = sampleAtX(t: t, x: x, shoulderY: 0.68) }
            g.advance(to: t, tracks: tracks)
            t += 0.1
        }
        XCTAssertTrue(g.isFinished)
        XCTAssertEqual(g.report?.members.count, 3)
        XCTAssertEqual(g.report?.members.map { $0.label }, ["左位", "中位", "右位"])
    }

    /// 直接 5 人同站满目标 -> 5 人报告且标签为 1号~5号
    func testGroupFivePersonReportLabels() {
        var cfg = SessionConfig()
        cfg.targetStandSeconds = 12
        cfg.graceSeconds = 60
        let xs: [Double] = [0.12, 0.31, 0.50, 0.69, 0.88]
        let initial = Dictionary(uniqueKeysWithValues: xs.enumerated().map { ($0.offset + 1, sampleAtX(t: 0, x: $0.element, shoulderY: 0.68)) })
        let g = GroupStandCoordinator(config: cfg, initialTracks: initial, now: 0)
        var t: TimeInterval = 0
        for _ in 0..<300 where !g.isFinished {
            let tracks = Dictionary(uniqueKeysWithValues: xs.enumerated().map { ($0.offset + 1, sampleAtX(t: t, x: $0.element, shoulderY: 0.68)) })
            g.advance(to: t, tracks: tracks)
            t += 0.1
        }
        XCTAssertTrue(g.isFinished)
        XCTAssertEqual(g.report?.members.count, 5)
        XCTAssertEqual(g.report?.members.map { $0.label }, ["1号", "2号", "3号", "4号", "5号"])
    }

    /// 两个朋友一进来就已经站着：一人离镜头近 sy=0.64，另一人稍远 sy=0.51（都不重新坐一遍），必须两人很快都判站、圆环增长
    func testTwoFriendsEnterAlreadyStandingAtDifferentDepths() {
        var cfg = SessionConfig()
        cfg.targetStandSeconds = 20
        cfg.graceSeconds = 120
        let first = [1: sampleAtX(t: 0, x: 0.30, shoulderY: 0.64)]
        let g = GroupStandCoordinator(config: cfg, initialTracks: first, now: 0)
        var t: TimeInterval = 0
        for i in 0..<80 {
            let s1 = sampleAtX(t: t, x: 0.30, shoulderY: 0.64 + 0.004 * sin(Double(i)*0.3))
            let s2 = sampleAtX(t: t, x: 0.72, shoulderY: 0.51 + 0.004 * cos(Double(i)*0.3))
            g.advance(to: t, tracks: [1: s1, 2: s2])
            t += 0.1
        }
        XCTAssertEqual(g.memberCount, 2)
        XCTAssertTrue(g.slots[1]?.isStanding == true, "近处站着的人应判站")
        XCTAssertTrue(g.slots[2]?.isStanding == true, "稍远站着的朋友 sy=0.51 绝不能一直不判站")
        XCTAssertGreaterThan(g.togetherSeconds, 5.0, "两人都站着时同站进度必须稳定增长")
    }

    /// 两人坐着（sy=0.39 和 0.34）持续 40 秒绝不能误判为站立
    func testGroupTwoSittingNeverFalsePositive() {
        var cfg = SessionConfig()
        cfg.targetStandSeconds = 20
        cfg.graceSeconds = 120
        let g = GroupStandCoordinator(config: cfg, initialTracks: [1: sampleAtX(t: 0, x: 0.3, shoulderY: 0.39), 2: sampleAtX(t: 0, x: 0.7, shoulderY: 0.34)], now: 0)
        var t: TimeInterval = 0
        for i in 0..<400 {
            let s1 = sampleAtX(t: t, x: 0.3, shoulderY: 0.39 + 0.03 * sin(Double(i)*0.2))
            let s2 = sampleAtX(t: t, x: 0.7, shoulderY: 0.34 + 0.025 * cos(Double(i)*0.17))
            g.advance(to: t, tracks: [1: s1, 2: s2])
            t += 0.1
        }
        XCTAssertFalse(g.slots[1]?.isStanding ?? true)
        XCTAssertFalse(g.slots[2]?.isStanding ?? true)
        XCTAssertEqual(g.togetherSeconds, 0, accuracy: 0.01)
    }

    /// 两人站着时其中一人短暂被遮挡 1.2 秒（sample 不来但人已站确认），同站圆环继续涨不被一秒闪断卡死
    func testGroupBriefOcclusionDoesNotFreezeTogetherTimer() {
        var cfg = SessionConfig()
        cfg.targetStandSeconds = 20
        cfg.graceSeconds = 120
        let g = GroupStandCoordinator(config: cfg, initialTracks: [1: sampleAtX(t: 0, x: 0.3, shoulderY: 0.66), 2: sampleAtX(t: 0, x: 0.7, shoulderY: 0.63)], now: 0)
        var t: TimeInterval = 0
        for _ in 0..<20 { g.advance(to: t, tracks: [1: sampleAtX(t: t, x: 0.3, shoulderY: 0.66), 2: sampleAtX(t: t, x: 0.7, shoulderY: 0.63)]); t += 0.1 }
        let base = g.togetherSeconds
        for _ in 0..<11 {
            g.advance(to: t, tracks: [1: sampleAtX(t: t, x: 0.3, shoulderY: 0.66)])
            t += 0.1
        }
        XCTAssertGreaterThan(g.togetherSeconds, base + 0.8, "短暂 1 秒遮挡不应冻结同站圆环")
    }
}

