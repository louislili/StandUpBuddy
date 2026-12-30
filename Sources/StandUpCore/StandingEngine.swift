import Foundation
import CoreGraphics

public enum SessionPhase: Equatable {
    case awaitingStand
    case standing
    case finished(StandScore)
}

/// 免坐姿校准的站立监督状态机：
/// 1. 一启动直接判当前画面，不要求用户先坐着校准。
/// 2. 累计站立满 targetStandSeconds 的当下立即出分庆祝（不需要等坐下）。
/// 3. 未满目标就坐下只会暂停累计并记一次中断，不会结算。
public struct StandSessionTracker {
    public let config: SessionConfig
    public let startedAt: TimeInterval
    public private(set) var lastUpdateAt: TimeInterval

    public private(set) var phase: SessionPhase = .awaitingStand
    public private(set) var latestSample: PoseSample?
    public private(set) var latestEvidence: StandingEvidence = .empty
    public private(set) var smoothedEvidence: Double = 0
    public private(set) var isPoseFresh: Bool = false
    public private(set) var lastValidPoseAt: TimeInterval = -999
    public private(set) var poseAbsentDuration: Double = 0
    /// 最近一次确认人在画面里的时刻（人脸/上半身/骨架任一信号），用于区分「肩膀暂时没抓到」与「真离开工位」
    public private(set) var lastHumanSignalAt: TimeInterval
    /// 当前连续站直倾向确认进度（0...1，满 1 即确认站立）
    public private(set) var standConfirmProgress: Double = 0

    public private(set) var totalStandSeconds: Double = 0
    public private(set) var responseSeconds: Double = 0
    public private(set) var interruptions: Int = 0
    public private(set) var unpunishedIdleSeconds: Double = 0
    public private(set) var penaltyGrowthSeconds: Double = 0
    public private(set) var penaltyActive: Bool = false
    public private(set) var finishedAt: TimeInterval?
    public private(set) var notice: String = "AI 正在看你的肩膀，站起来就能识别"

    private var lowAnchorY: Double?
    private var firstStandAt: TimeInterval?
    private var highEvidenceTime: Double = 0
    private var lastIngestTimestamp: TimeInterval?
    private var sitCandidateTime: Double = 0
    private var previousStandingPoint: (point: CGPoint, time: TimeInterval)?

    private var sumTilt: Double = 0
    private var countTilt: Double = 0
    private var sumLean: Double = 0
    private var sumSpeed: Double = 0
    private var countSpeed: Double = 0

    public init(config: SessionConfig, now: TimeInterval) {
        self.config = config
        self.startedAt = now
        self.lastUpdateAt = now
        self.lastHumanSignalAt = -1000
    }

    /// 连续 15 秒完全检测不到任何人体信号（脸/上半身/骨架全无），才算真离开工位
    public var isAwayFromDesk: Bool {
        (lastUpdateAt - lastHumanSignalAt) >= 15.0
    }

    /// 外部通道（人脸/上半身检测）报告「人在画面里」，刷新在场时刻，不干扰骨架判站逻辑
    public mutating func noteHumanSignal(at time: TimeInterval) {
        lastHumanSignalAt = max(lastHumanSignalAt, min(time, lastUpdateAt + 0.5))
    }

    public var isStandingPaused: Bool {
        if case .standing = phase {
            return (lastUpdateAt - lastValidPoseAt) > 2.5
        }
        return false
    }

    public var remainingGraceSeconds: Double {
        max(0, config.graceSeconds - unpunishedIdleSeconds)
    }

    public var penaltyIntensity: Double {
        // 不封顶：持续不站就一直涨，尺寸随强度线性增长直至撑满屏幕
        max(0, penaltyGrowthSeconds / 16.0)
    }

    public var targetReached: Bool {
        totalStandSeconds >= config.targetStandSeconds
    }

    public mutating func ingest(_ sample: PoseSample?) {
        let t = sample?.timestamp ?? lastUpdateAt
        if let sample, sample.shoulderMid != nil, sample.shoulderWidth != nil {
            let sdt = min(0.3, max(0.01, sample.timestamp - (lastIngestTimestamp ?? (sample.timestamp - 0.1))))
            lastIngestTimestamp = sample.timestamp
            latestSample = sample
            lastValidPoseAt = max(lastValidPoseAt, sample.timestamp)
            lastHumanSignalAt = max(lastHumanSignalAt, sample.timestamp)
            poseAbsentDuration = 0
            isPoseFresh = true

            let sy = Double(sample.shoulderMid!.y)
            // 低肩位锚点「只下不上」：坐姿前倾后仰、换姿势只会往下跟，绝不自动上漂，杜绝坐姿越坐越像站
            if lowAnchorY == nil {
                lowAnchorY = sy
            } else if let anchor = lowAnchorY, sy < anchor {
                let drop = min(anchor - sy, 0.28 * sdt)
                lowAnchorY = max(sy, anchor - drop)
            }

            let ev = StandingAnalyzer.evaluateDirect(sample: sample, lowAnchorY: lowAnchorY)
            latestEvidence = ev
            smoothedEvidence = smoothedEvidence * 0.60 + ev.score * 0.40
        }
        advance(to: t)
    }

    /// 重置被动参考（比如换了座位/椅子），不需要任何坐姿校准阶段
    public mutating func resetReference(at now: TimeInterval) {
        if case .finished = phase { return }
        phase = .awaitingStand
        lowAnchorY = nil
        lastIngestTimestamp = nil
        smoothedEvidence = 0
        latestEvidence = .empty
        highEvidenceTime = 0
        sitCandidateTime = 0
        standConfirmProgress = 0
        previousStandingPoint = nil
        notice = "已重置参考位置，AI 直接看画面识别站立"
        advance(to: now)
    }

    /// 可选：站够最低时长后手动提前结算（默认不需要，站满目标会自动结算）
    public mutating func finishEarlyIfAllowed(at now: TimeInterval) -> Bool {
        guard case .standing = phase, totalStandSeconds >= config.minimumStandSeconds else { return false }
        finish(at: now)
        return true
    }

    public mutating func advance(to now: TimeInterval) {
        guard now >= lastUpdateAt else { return }
        let dt = min(0.5, now - lastUpdateAt)
        lastUpdateAt = now
        isPoseFresh = latestSample != nil && (now - lastValidPoseAt) <= 0.8

        switch phase {
        case .awaitingStand:
            if !isPoseFresh {
                poseAbsentDuration += dt
            } else {
                poseAbsentDuration = 0
            }
            // 只要没有真离开工位（15 秒内出现过人脸/人体信号），免罚倒计时持续累计，低头/肩膀出画不再打断
            if !isAwayFromDesk {
                unpunishedIdleSeconds += dt
            }

            if isPoseFresh {
                if smoothedEvidence >= 0.58 {
                    highEvidenceTime += dt
                } else {
                    highEvidenceTime = max(0, highEvidenceTime - dt * 2.5)
                }
                standConfirmProgress = min(1, highEvidenceTime / 0.85)

                if highEvidenceTime >= 0.85 {
                    phase = .standing
                    if firstStandAt == nil {
                        firstStandAt = now
                        responseSeconds = max(0, now - startedAt)
                    }
                    unpunishedIdleSeconds = 0
                    highEvidenceTime = 0
                    sitCandidateTime = 0
                    standConfirmProgress = 1
                    previousStandingPoint = nil
                    notice = "识别到站立！站满 \(Int(config.targetStandSeconds)) 秒直接放礼花 🎉"
                } else if isAwayFromDesk {
                    notice = "检测不到人 · 离开工位期间不算惩罚"
                } else {
                    notice = "AI 盯着呢：站起来、肩膀抬高一点就能认出你"
                }
            } else {
                highEvidenceTime = max(0, highEvidenceTime - dt)
                standConfirmProgress = min(1, highEvidenceTime / 0.85)
                if isAwayFromDesk {
                    notice = "离开工位中 · 离座期间暂停免罚计时"
                } else {
                    notice = "看到你了（正在锁定骨骼）～站起来就能开始计时"
                }
            }

            let wasPenalty = penaltyActive
            penaltyActive = (phase == .awaitingStand && unpunishedIdleSeconds >= config.graceSeconds)
            if penaltyActive {
                penaltyGrowthSeconds += dt
            } else if !wasPenalty {
                // 界面平滑消退
            }

        case .standing:
            penaltyActive = false
            standConfirmProgress = 1
            let recentlySeen = (now - lastValidPoseAt) <= 2.5
            if recentlySeen {
                // 明显坐回去超过 0.6 秒才暂停计时，容忍站立中短暂转身/抖动
                if smoothedEvidence < 0.48 {
                    sitCandidateTime += dt
                } else {
                    sitCandidateTime = max(0, sitCandidateTime - dt * 2.0)
                }

                if sitCandidateTime < 0.6 {
                    totalStandSeconds += dt
                    if let sample = latestSample {
                        let ev = StandingAnalyzer.evaluateDirect(sample: sample, lowAnchorY: lowAnchorY)
                        sumTilt += ev.shoulderTiltDegrees
                        countTilt += 1
                        sumLean += ev.leanOffsetDegrees
                        if let mid = sample.shoulderMid, let sw = sample.shoulderWidth {
                            if let prev = previousStandingPoint {
                                let pdt = now - prev.time
                                if pdt > 0.03 {
                                    let speed = Double(hypot(mid.x - prev.point.x, mid.y - prev.point.y)) / sw / pdt
                                    if speed < 2.5 {
                                        sumSpeed += speed
                                        countSpeed += 1
                                    }
                                }
                            }
                            previousStandingPoint = (mid, now)
                        }
                    }
                }

                let remain = max(0, config.targetStandSeconds - totalStandSeconds)
                notice = sitCandidateTime >= 0.6
                    ? "检测到坐回去了～还差 \(Int(ceil(remain))) 秒，站起来接着攒！"
                    : "好样的！再站 \(String(format: "%.0f", remain)) 秒直接放礼花 🔥"

                // 核心改动：站够时长立即结算，不等坐下！
                if totalStandSeconds >= config.targetStandSeconds {
                    finish(at: now)
                    return
                }

                // 坐下超过 2 秒：退回待站立（不结算），累计已站时间保留继续攒
                if sitCandidateTime >= 2.0 {
                    interruptions += 1
                    phase = .awaitingStand
                    unpunishedIdleSeconds = 0
                    highEvidenceTime = 0
                    sitCandidateTime = 0
                    standConfirmProgress = 0
                    previousStandingPoint = nil
                    notice = "还差 \(Int(ceil(max(0, config.targetStandSeconds - totalStandSeconds)))) 秒就满啦，随时站起来接着攒！"
                }
            } else {
                sitCandidateTime = max(0, sitCandidateTime - dt)
                notice = "看不到人啦！站立计时暂停，快回到镜头前"
            }

        case .finished:
            penaltyActive = false
        }
    }

    private mutating func finish(at now: TimeInterval) {
        let completion = StandingAnalyzer.clamp(totalStandSeconds / max(5, config.targetStandSeconds) * 100, 0, 100)
        let response = StandingAnalyzer.clamp(100 * exp(-max(0, responseSeconds - 8) / 150), 20, 100)
        let meanTilt = countTilt > 0 ? sumTilt / countTilt : 3
        let meanLean = countTilt > 0 ? sumLean / countTilt : 4
        let posture = StandingAnalyzer.clamp(100 - max(0, meanTilt - 3.0) * 5.0 - max(0, meanLean - 14) * 0.6, 35, 100)
        let meanSpeed = countSpeed > 0 ? sumSpeed / countSpeed : 0.1
        let stability = StandingAnalyzer.clamp(100 - max(0, meanSpeed - 0.22) * 85, 35, 100)
        let continuity = StandingAnalyzer.clamp(100 - Double(interruptions) * 16, 30, 100)

        let raw = completion * 0.25 + response * 0.20 + posture * 0.20 + stability * 0.20 + continuity * 0.15
        let total = (raw * 10).rounded() / 10
        let grade = StandGrade.from(score: total)

        let dims = [
            DimensionScore(id: "duration", title: "站立时长", emoji: "⏱️", score: completion, weight: 0.25, detail: "累计站立 \(Int(totalStandSeconds.rounded())) 秒 / 目标 \(Int(config.targetStandSeconds)) 秒", colorHex: "#06B6D4"),
            DimensionScore(id: "response", title: "起身速度", emoji: "🚀", score: response, weight: 0.20, detail: "提醒后 \(String(format: "%.1f", responseSeconds)) 秒就被 AI 抓住站起来了", colorHex: "#F59E0B"),
            DimensionScore(id: "posture", title: "直立姿态", emoji: "📐", score: posture, weight: 0.20, detail: "肩膀水平倾斜均值 \(String(format: "%.1f", meanTilt))°", colorHex: "#8B5CF6"),
            DimensionScore(id: "stability", title: "站姿稳定", emoji: "🧘", score: stability, weight: 0.20, detail: "重心晃动 \(meanSpeed < 0.55 ? "稳如泰山" : meanSpeed < 1.2 ? "基本稳定" : "稍微活泼")", colorHex: "#10B981"),
            DimensionScore(id: "continuity", title: "一口气度", emoji: "🔗", score: continuity, weight: 0.15, detail: interruptions == 0 ? "一气呵成，中途一次没坐下" : "中途坐下歇了 \(interruptions) 次", colorHex: "#EC4899")
        ]

        let best = dims.max(by: { $0.score < $1.score })
        let headlines: [String]
        switch grade {
        case .s3: headlines = ["腰椎连夜给你发锦旗！", "这一站，直接把久坐拿捏了！", "全场最靓的站立天花板！"]
        case .s2: headlines = ["丝滑起身，今天状态爆棚！", "这站立质量，腰椎都想鼓掌！"]
        case .s1: headlines = ["漂亮！成功给腰椎续命一小时！", "站得干脆利落，S 级到手！"]
        case .a: headlines = ["漂亮！你的身体在给你鼓掌！", "优秀起立，A 级一样闪闪发光！", "这一站太值了，腰椎给你点个大赞！"]
        case .b: headlines = ["离开椅子就是赚到，夸夸你！", "站了就是赚到，身体谢谢你！"]
        case .c: headlines = ["动了一下也是好开始，下轮更棒！"]
        }
        let h = headlines.randomElement() ?? "站起来就是胜利！"
        let sub = "最亮眼的是「\(best?.title ?? "完成度")」· 久坐克星就是你本人"

        phase = .finished(StandScore(
            total: total,
            grade: grade,
            dimensions: dims,
            standSeconds: totalStandSeconds,
            responseSeconds: responseSeconds,
            headline: h,
            subheadline: sub
        ))
        finishedAt = now
    }
}
