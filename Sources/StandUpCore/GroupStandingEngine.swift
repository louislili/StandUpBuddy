import Foundation
import CoreGraphics

/// 一位成员的分段位成绩（按画面从左到右排列）
public struct GroupMemberScore: Equatable, Identifiable {
    public var id: Int { trackID }
    public let trackID: Int
    public let label: String
    public let colorHex: String
    public let score: StandScore

    public init(trackID: Int, label: String, colorHex: String, score: StandScore) {
        self.trackID = trackID
        self.label = label
        self.colorHex = colorHex
        self.score = score
    }
}

public struct GroupReport: Equatable {
    public let members: [GroupMemberScore]
    public let overallScore: StandScore
    public let togetherSeconds: Double

    public init(members: [GroupMemberScore], overallScore: StandScore, togetherSeconds: Double) {
        self.members = members
        self.overallScore = overallScore
        self.togetherSeconds = togetherSeconds
    }
}

/// 自适应 1~6 人站立协调器（识别到几个人就是几个人）：
/// - 画面里出现新的人并稳定约 0.7s 立即加入编制（1 人 -> 2 人 -> 5 人自动变）
/// - 某成员离开画面超过 4.0s 才移出编制（避免短暂遮挡把人踢掉）
/// - 圆环 togetherSeconds 只在「当前所有在编成员都在站」时增长；有人坐下只暂停不清零
/// - 每个人的低位肩锚点只下不上、判站带迟滞，满目标秒数给在编每个人各出一份独立五维成绩
public final class GroupStandCoordinator {
    public struct SlotState {
        public var anchorY: Double? = nil
        public var smoothedEvidence: Double = 0
        public var evidenceLabel: String = "等待画面"
        public var isStanding: Bool = false
        public var isPoseFresh: Bool = false
        public var standSeconds: Double = 0
        public var responseSeconds: Double = 0
        public var interruptions: Int = 0
        public var visibleNow: Bool = false
        public var lastX: Double = 0.5
        var hasStoodOnce = false
        var lastSeenAt: TimeInterval = -100
        var highTime: Double = 0
        var sitTime: Double = 0
        var tiltSum: Double = 0
        var tiltCount: Int = 0
        var standEvidenceTimeSum: Double = 0
        var standEvidenceCount: Double = 0

        public init() {}
    }

    public static let palette = ["#06B6D4", "#EC4899", "#8B5CF6", "#F59E0B", "#10B981", "#3B82F6"]
    public static let maxMembers = 6

    public let config: SessionConfig
    public let startedAt: TimeInterval
    public private(set) var slots: [Int: SlotState] = [:]
    public private(set) var togetherSeconds: Double = 0
    public private(set) var idleGraceSeconds: Double = 0
    public private(set) var isFinished = false
    public private(set) var report: GroupReport?

    private var lastUpdateAt: TimeInterval
    private var candidateFirstSeen: [Int: TimeInterval] = [:]
    private let confirmSeconds: Double = 0.75
    private let confirmEvidence: Double = 0.50
    private let releaseSeconds: Double = 1.5

    public init(config: SessionConfig, initialTracks: [Int: PoseSample], now: TimeInterval, inheritedTogetherSeconds: Double = 0) {
        self.config = config
        self.startedAt = now
        self.lastUpdateAt = now
        self.togetherSeconds = min(max(0, inheritedTogetherSeconds), max(0, config.targetStandSeconds - 0.5))
        for (tid, sample) in initialTracks.prefix(Self.maxMembers) {
            var st = SlotState()
            updateSlot(&st, sample: sample)
            slots[tid] = st
        }
    }

    public func resetReference() {
        for k in slots.keys {
            slots[k]?.anchorY = nil
            slots[k]?.smoothedEvidence = 0
            slots[k]?.highTime = 0
        }
    }

    /// 当前在编 trackID，按画面从左到右（shoulderMid.x 升序）排序
    public var sortedMemberIDs: [Int] {
        slots.keys.sorted { (slots[$0]?.lastX ?? 0.5) < (slots[$1]?.lastX ?? 0.5) }
    }

    public static func label(for index: Int, count: Int) -> String {
        switch count {
        case 1: return "你"
        case 2: return index == 0 ? "左位" : "右位"
        case 3: return ["左位", "中位", "右位"][index]
        default: return "\(index + 1)号"
        }
    }

    public var labelsByTrackID: [Int: String] {
        let ids = sortedMemberIDs
        var out: [Int: String] = [:]
        for (i, id) in ids.enumerated() { out[id] = Self.label(for: i, count: ids.count) }
        return out
    }

    public var memberCount: Int { slots.count }

    /// humanPresent：外部人脸/上半身通道报告「有人可见」（10 秒容错窗口），nil 时退回仅用骨架判断
    public func advance(to now: TimeInterval, tracks: [Int: PoseSample], humanPresent: Bool? = nil) {
        guard now >= lastUpdateAt else { return }
        let dt = min(0.5, now - lastUpdateAt)
        lastUpdateAt = now

        // 更新本帧看到的 track
        for (tid, sample) in tracks {
            if slots[tid] != nil {
                var st = slots[tid]!
                updateSlot(&st, sample: sample)
                slots[tid] = st
            } else {
                if candidateFirstSeen[tid] == nil { candidateFirstSeen[tid] = now }
                // 空编制立即入编；中途新面孔稳定 0.7s 入编
                let firstSeen = candidateFirstSeen[tid] ?? now
                if (slots.isEmpty || now - firstSeen >= 0.7), slots.count < Self.maxMembers {
                    var st = SlotState()
                    updateSlot(&st, sample: sample)
                    slots[tid] = st
                    candidateFirstSeen.removeValue(forKey: tid)
                }
            }
        }
        // 清理不在画面的候选者计时
        candidateFirstSeen = candidateFirstSeen.filter { tracks[$0.key] != nil }

        // 刷新各 slot 状态
        for k in slots.keys {
            var st = slots[k]!
            refreshSlot(&st, now: now, dt: dt)
            slots[k] = st
        }

        guard !isFinished else { return }

        // 离场超 4s 的成员移出编制（满足「识别到几人就是几人」），但免罚计时不再绑死骨架是否连续锁定
        let leavers = slots.filter { now - $0.value.lastSeenAt > 4.0 }.map { $0.key }
        for id in leavers { slots.removeValue(forKey: id) }

        let bothAllStanding = allStandingNow
        let anyVisible = humanPresent ?? slots.values.contains { (now - $0.lastSeenAt) <= 6.0 }

        if bothAllStanding {
            togetherSeconds += dt
            idleGraceSeconds = 0
        } else if anyVisible {
            idleGraceSeconds += dt
        }

        if togetherSeconds >= config.targetStandSeconds {
            finish()
        }
    }

    public var allStandingNow: Bool {
        guard let latestSeen = slots.values.map({ $0.lastSeenAt }).max() else { return false }
        return !slots.isEmpty && slots.values.allSatisfy {
            // 已确认站立且最近 2 秒内仍在画面里（短暂互相遮挡骨架丢失一两秒不打断同站节奏）
            $0.isStanding && (latestSeen - $0.lastSeenAt) <= 2.0
        }
    }

    public var penaltyActive: Bool {
        !isFinished && togetherSeconds < config.targetStandSeconds && idleGraceSeconds > config.graceSeconds
    }

    public var penaltyIntensity: Double {
        guard penaltyActive else { return 0 }
        return max(0.02, (idleGraceSeconds - config.graceSeconds) / 16.0)
    }

    public func finishEarly() {
        guard !isFinished else { return }
        finish()
    }

    private func updateSlot(_ s: inout SlotState, sample: PoseSample) {
        guard let mid = sample.shoulderMid else { return }
        s.lastX = Double(mid.x)
        let sy = Double(mid.y)
        s.lastSeenAt = sample.timestamp
        if s.anchorY == nil {
            s.anchorY = sy
        } else if let anchor = s.anchorY, sy < anchor {
            // 坐下时锚点向下跟随（限制速度，抗瞬时抖动），让再次站起也有相对抬升
            s.anchorY = anchor + max(sy - anchor, -0.35 * 0.1)
        }
        let ev = StandingAnalyzer.evaluateDirect(sample: sample, lowAnchorY: s.anchorY)
        s.smoothedEvidence = s.smoothedEvidence * 0.60 + ev.score * 0.40
        s.evidenceLabel = ev.label
        if s.isStanding {
            s.tiltSum += ev.shoulderTiltDegrees
            s.tiltCount += 1
        }
    }

    private func refreshSlot(_ s: inout SlotState, now: TimeInterval, dt: Double) {
        s.isPoseFresh = s.anchorY != nil && (now - s.lastSeenAt) <= 1.2
        s.visibleNow = (now - s.lastSeenAt) <= 1.5
        guard s.isPoseFresh else { return }

        if !s.isStanding {
            if s.smoothedEvidence >= confirmEvidence {
                s.highTime += dt
            } else {
                s.highTime = max(0, s.highTime - dt * 2.5)
            }
            if s.highTime >= confirmSeconds {
                s.isStanding = true
                s.highTime = 0
                s.sitTime = 0
                if !s.hasStoodOnce {
                    s.hasStoodOnce = true
                    s.responseSeconds = max(0, now - startedAt)
                } else {
                    s.interruptions += 1
                }
            }
        } else {
            s.standSeconds += dt
            s.standEvidenceTimeSum += s.smoothedEvidence * dt
            s.standEvidenceCount += dt
            if s.smoothedEvidence <= 0.32 {
                s.sitTime += dt
            } else {
                s.sitTime = max(0, s.sitTime - dt)
            }
            if s.sitTime >= releaseSeconds {
                s.isStanding = false
                s.sitTime = 0
            }
        }
    }

    private func finish() {
        isFinished = true
        let ids = sortedMemberIDs
        let count = ids.count
        let memberScores: [GroupMemberScore] = ids.enumerated().map { idx, tid in
            let st = slots[tid] ?? SlotState()
            let label = Self.label(for: idx, count: count)
            let color = Self.palette[idx % Self.palette.count]
            return GroupMemberScore(trackID: tid, label: label, colorHex: color, score: makeScore(for: st))
        }

        let avgTotal = memberScores.map { $0.score.total }.reduce(0, +) / Double(max(1, count))
        var avgDims: [DimensionScore] = []
        if let first = memberScores.first?.score.dimensions {
            avgDims = first.indices.map { i in
                let scores = memberScores.map { $0.score.dimensions[i] }
                return DimensionScore(
                    id: first[i].id, title: first[i].title, emoji: first[i].emoji,
                    score: scores.map { $0.score }.reduce(0, +) / Double(scores.count),
                    weight: first[i].weight, detail: first[i].detail, colorHex: first[i].colorHex
                )
            }
        }
        let overall = StandScore(
            total: (avgTotal * 10).rounded() / 10,
            grade: StandGrade.from(score: avgTotal),
            dimensions: avgDims,
            standSeconds: togetherSeconds,
            responseSeconds: memberScores.map { $0.score.responseSeconds }.max() ?? 0,
            headline: memberScores.first?.score.headline ?? "",
            subheadline: memberScores.first?.score.subheadline ?? ""
        )
        report = GroupReport(members: memberScores, overallScore: overall, togetherSeconds: togetherSeconds)
    }

    private func makeScore(for s: SlotState) -> StandScore {
        let target = max(5, config.targetStandSeconds)
        let durationScore = min(100, (s.standSeconds / target) * 100)
        let resp = s.responseSeconds
        let responseScore = max(50, min(100, 100 - max(0, resp - 6) * 1.5))
        let avgTilt = s.tiltCount > 0 ? s.tiltSum / Double(s.tiltCount) : 4.0
        let postureScore = max(45, min(100, 100 - avgTilt * 4.2))
        let avgEv = s.standEvidenceCount > 0 ? s.standEvidenceTimeSum / s.standEvidenceCount : 0.8
        let stabilityScore = max(50, min(100, avgEv * 100))
        let continuityScore = max(40, 100 - Double(s.interruptions) * 22)

        let dims = [
            DimensionScore(id: "duration", title: "站立时长", emoji: "⏱️", score: durationScore, weight: 0.25, detail: "个人累计站立 \(Int(s.standSeconds.rounded())) 秒", colorHex: "#06B6D4"),
            DimensionScore(id: "response", title: "起身速度", emoji: "🚀", score: responseScore, weight: 0.20, detail: "提醒后 \(String(format: "%.1f", resp)) 秒站起", colorHex: "#F59E0B"),
            DimensionScore(id: "posture", title: "直立姿态", emoji: "📐", score: postureScore, weight: 0.20, detail: String(format: "肩膀倾斜均值 %.1f°", avgTilt), colorHex: "#8B5CF6"),
            DimensionScore(id: "stability", title: "站姿稳定", emoji: "🧘", score: stabilityScore, weight: 0.20, detail: "重心稳定保持不错", colorHex: "#10B981"),
            DimensionScore(id: "continuity", title: "一口气度", emoji: "🔗", score: continuityScore, weight: 0.15, detail: s.interruptions == 0 ? "中途一次没坐下" : "中途歇了 \(s.interruptions) 次又站起", colorHex: "#EC4899")
        ]
        let total = dims.reduce(0) { $0 + $1.score * $1.weight }
        let rounded = (total * 10).rounded() / 10
        let grade = StandGrade.from(score: rounded)

        let headline: String
        switch grade {
        case .s3: headline = "神仙站姿，直接把椅子戒了！"
        case .s2: headline = "状态拉满，站出了超神水准！"
        case .s1: headline = "干净利落，S 级稳稳到手！"
        case .a: headline = "优秀起立，掌声送给你！"
        case .b: headline = "离开椅子就是赚到！"
        case .c: headline = "动了一下也是好开始！"
        }
        return StandScore(
            total: rounded,
            grade: grade,
            dimensions: dims,
            standSeconds: s.standSeconds,
            responseSeconds: s.responseSeconds,
            headline: headline,
            subheadline: dims.max(by: { $0.score < $1.score })?.title ?? "完成度"
        )
    }
}
