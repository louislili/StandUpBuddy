import Foundation
import CoreGraphics

public enum JointKey: String, CaseIterable, Hashable, Codable {
    case nose, centerHead, topHead
    case neck, spine, root
    case leftShoulder, rightShoulder
    case leftElbow, rightElbow
    case leftWrist, rightWrist
    case leftHip, rightHip
    case leftKnee, rightKnee
    case leftAnkle, rightAnkle

    public static let skeletonEdges: [(JointKey, JointKey)] = [
        (.leftShoulder, .rightShoulder),
        (.leftShoulder, .leftElbow), (.leftElbow, .leftWrist),
        (.rightShoulder, .rightElbow), (.rightElbow, .rightWrist),
        (.leftShoulder, .leftHip), (.rightShoulder, .rightHip),
        (.leftHip, .rightHip),
        (.leftHip, .leftKnee), (.leftKnee, .leftAnkle),
        (.rightHip, .rightKnee), (.rightKnee, .rightAnkle),
        (.neck, .leftShoulder), (.neck, .rightShoulder),
        (.nose, .neck)
    ]
}

public struct Pose3DFeatures: Equatable {
    public var shoulderCameraY: Double?
    public var hipCameraY: Double?
    public var headCameraY: Double?
    public var shoulderDepth: Double?
    public var thighVerticalRatio: Double?
    public var kneeAngle: Double?
    public var torsoPitchDegrees: Double?

    public init(
        shoulderCameraY: Double? = nil,
        hipCameraY: Double? = nil,
        headCameraY: Double? = nil,
        shoulderDepth: Double? = nil,
        thighVerticalRatio: Double? = nil,
        kneeAngle: Double? = nil,
        torsoPitchDegrees: Double? = nil
    ) {
        self.shoulderCameraY = shoulderCameraY
        self.hipCameraY = hipCameraY
        self.headCameraY = headCameraY
        self.shoulderDepth = shoulderDepth
        self.thighVerticalRatio = thighVerticalRatio
        self.kneeAngle = kneeAngle
        self.torsoPitchDegrees = torsoPitchDegrees
    }
}

public struct PoseSample {
    public var timestamp: TimeInterval
    public var points: [JointKey: CGPoint]
    public var threeD: Pose3DFeatures?

    public init(timestamp: TimeInterval, points: [JointKey: CGPoint], threeD: Pose3DFeatures? = nil) {
        self.timestamp = timestamp
        self.points = points
        self.threeD = threeD
    }

    public var shoulderMid: CGPoint? {
        guard let l = points[.leftShoulder], let r = points[.rightShoulder] else { return nil }
        return CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
    }

    public var hipMid: CGPoint? {
        guard let l = points[.leftHip], let r = points[.rightHip] else { return nil }
        return CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
    }

    public var shoulderWidth: Double? {
        guard let l = points[.leftShoulder], let r = points[.rightShoulder] else { return nil }
        let w = hypot(Double(r.x - l.x), Double(r.y - l.y))
        return w > 0.05 ? w : nil
    }
}

public struct SeatedBaseline: Equatable {
    public var shoulderMidY: Double
    public var shoulderWidth: Double
    public var hipMidY: Double?
    public var shoulderCameraY: Double?
    public var hipCameraY: Double?
    public var torsoLeanDegrees2D: Double
    public var torsoPitchDegrees: Double?

    public init?(samples: [PoseSample]) {
        let valid = samples.filter { $0.shoulderMid != nil && $0.shoulderWidth != nil }
        guard valid.count >= 3 else { return nil }
        shoulderMidY = Self.median(valid.compactMap { $0.shoulderMid.map { Double($0.y) } })
        shoulderWidth = Self.median(valid.compactMap { $0.shoulderWidth })
        let hipYs = valid.compactMap { $0.hipMid.map { Double($0.y) } }
        hipMidY = hipYs.count >= 3 ? Self.median(hipYs) : nil
        let camYs = valid.compactMap { $0.threeD?.shoulderCameraY }
        shoulderCameraY = camYs.count >= 3 ? Self.median(camYs) : nil
        let hipCamYs = valid.compactMap { $0.threeD?.hipCameraY }
        hipCameraY = hipCamYs.count >= 3 ? Self.median(hipCamYs) : nil
        torsoLeanDegrees2D = Self.median(valid.map { Self.lean2D($0) })
        let pitches = valid.compactMap { $0.threeD?.torsoPitchDegrees }
        torsoPitchDegrees = pitches.count >= 3 ? Self.median(pitches) : nil
    }

    public static func median(_ values: [Double]) -> Double {
        guard !values.isEmpty else { return 0 }
        let s = values.sorted()
        let mid = s.count / 2
        return s.count % 2 == 0 ? (s[mid - 1] + s[mid]) / 2 : s[mid]
    }

    public static func lean2D(_ sample: PoseSample) -> Double {
        guard let s = sample.shoulderMid, let h = sample.hipMid else { return 0 }
        let dx = Double(s.x - h.x)
        let dy = max(0.01, Double(s.y - h.y))
        return atan2(dx, dy) * 180 / .pi
    }
}

public struct StandingEvidence {
    public var score: Double
    public var shoulderTiltDegrees: Double
    public var leanOffsetDegrees: Double
    public var riseWidths: Double
    public var riseMeters: Double?
    public var label: String

    public static let empty = StandingEvidence(score: 0, shoulderTiltDegrees: 0, leanOffsetDegrees: 0, riseWidths: 0, riseMeters: nil, label: "等待画面")
}

public enum StandingAnalyzer {
    public static func clamp(_ v: Double, _ lo: Double = 0, _ hi: Double = 1) -> Double {
        min(hi, max(lo, v))
    }

    /// 免坐姿校准的直接站立判定：
    /// - lowAnchorY：用户在非站立状态下被动积累的「低肩位」参考（不要求用户先坐好配合）
    /// - 同时参考肩膀在画面里的绝对高度（y 越靠上越接近站立），哪怕一开场就站着也能认出来
    public static func evaluateDirect(sample: PoseSample, lowAnchorY: Double?) -> StandingEvidence {
        guard let ls = sample.points[.leftShoulder], let rs = sample.points[.rightShoulder], let mid = sample.shoulderMid else {
            return .empty
        }
        let sy = Double(mid.y)
        let sw = max(0.12, sample.shoulderWidth ?? 0.24)
        let anchor = lowAnchorY ?? sy
        let riseSW = (sy - anchor) / sw

        // 主信号：相对低位参考抬升了多少个肩宽。坐姿晃动一般 < 0.2 个肩宽，真站起一般 0.8~1.6 个肩宽
        let anchorScore = clamp((riseSW - 0.32) / 0.32)
        // 绝对站高兜底：坐姿肩位实测 0.36~0.425，0.44 起算坐姿绝不触发；
        // 站得离镜头稍远的人肩位约 0.50~0.60 也能拿到足够置信度，不再漏判「站着的朋友」
        let highAbsScore = clamp((sy - 0.44) / 0.105)
        let total = max(anchorScore, highAbsScore)

        let tilt = abs(atan2(Double(rs.y - ls.y), max(0.02, abs(Double(rs.x - ls.x)))) * 180 / .pi)
        let lean2D = SeatedBaseline.lean2D(sample)
        let label: String
        switch total {
        case 0.60...: label = "确认站立"
        case 0.38..<0.60: label = "快站直了"
        case 0.16..<0.38: label = "起身趋势"
        default: label = "还坐着"
        }

        return StandingEvidence(
            score: clamp(total),
            shoulderTiltDegrees: tilt,
            leanOffsetDegrees: abs(lean2D),
            riseWidths: riseSW,
            riseMeters: nil,
            label: label
        )
    }

    public static func evaluate(_ sample: PoseSample, baseline: SeatedBaseline) -> StandingEvidence {
        guard let ls = sample.points[.leftShoulder], let rs = sample.points[.rightShoulder], let mid = sample.shoulderMid else {
            return .empty
        }
        let scale = max(0.08, baseline.shoulderWidth)
        let riseW = (Double(mid.y) - baseline.shoulderMidY) / scale
        let score2D = clamp((riseW - 0.18) / 0.48)

        var weighted: [(Double, Double)] = [(score2D, 0.32)]
        if let hm = sample.hipMid, let baseHipY = baseline.hipMidY {
            let hipRiseW = (Double(hm.y) - baseHipY) / scale
            weighted.append((clamp((hipRiseW - 0.15) / 0.45), 0.16))
        }

        var camShoulderScore: Double? = nil
        var riseMeters: Double? = nil
        if let camY = sample.threeD?.shoulderCameraY, let baseCamY = baseline.shoulderCameraY {
            let dy = camY - baseCamY
            riseMeters = dy
            let s = clamp((dy - 0.06) / 0.17)
            camShoulderScore = s
            weighted.append((s, 0.30))
        }
        if let hipY = sample.threeD?.hipCameraY, let baseHipY = baseline.hipCameraY {
            let s = clamp((hipY - baseHipY - 0.05) / 0.17)
            weighted.append((s, 0.12))
        }

        var legScores: [Double] = []
        if let knee = sample.threeD?.kneeAngle {
            legScores.append(clamp((knee - 120) / 38))
        }
        if let thigh = sample.threeD?.thighVerticalRatio {
            legScores.append(clamp((thigh - 0.32) / 0.48))
        }
        if !legScores.isEmpty {
            weighted.append((legScores.reduce(0, +) / Double(legScores.count), 0.26))
        }

        let weightSum = weighted.reduce(0) { $0 + $1.1 }
        var total = weighted.reduce(0) { $0 + $1.0 * $1.1 } / max(0.001, weightSum)

        // 防“假站”保护：肩膀在 2D 与 3D 摄像头坐标里都没有真实抬高时，单靠腿部模型推断不能直接判站立
        let twoDRoseEnough = score2D >= 0.10
        let camRoseEnough = (camShoulderScore ?? 1) >= 0.10
        if !twoDRoseEnough && !camRoseEnough {
            total = min(total, 0.42)
        }

        let tilt = abs(atan2(Double(rs.y - ls.y), max(0.02, abs(Double(rs.x - ls.x)))) * 180 / .pi)
        let lean2D = SeatedBaseline.lean2D(sample)
        let leanOffset: Double
        if let pitch = sample.threeD?.torsoPitchDegrees, let basePitch = baseline.torsoPitchDegrees {
            leanOffset = abs(pitch - basePitch)
        } else {
            leanOffset = abs(lean2D - baseline.torsoLeanDegrees2D)
        }

        let label: String
        switch total {
        case 0.62...: label = "确认站立"
        case 0.45..<0.62: label = "快要站直了"
        case 0.28..<0.45: label = "起身趋势"
        default: label = "坐姿"
        }

        return StandingEvidence(
            score: clamp(total),
            shoulderTiltDegrees: tilt,
            leanOffsetDegrees: leanOffset,
            riseWidths: riseW,
            riseMeters: riseMeters,
            label: label
        )
    }
}

public enum StandGrade: String, CaseIterable, Codable {
    case s3 = "3S"
    case s2 = "2S"
    case s1 = "1S"
    case a = "A"
    case b = "B"
    case c = "C"

    public static func from(score: Double) -> StandGrade {
        switch score {
        case 95...: return .s3
        case 88..<95: return .s2
        case 80..<88: return .s1
        case 70..<80: return .a
        case 55..<70: return .b
        default: return .c
        }
    }

    /// 1S 即 S 级起点，S 级及以上（1S/2S/3S）喷礼花
    public var isConfettiTier: Bool {
        self == .s3 || self == .s2 || self == .s1
    }

    public var subtitle: String {
        switch self {
        case .s3: return "传奇站姿 · SSS 级表现"
        case .s2: return "超神发挥 · SS 级表现"
        case .s1: return "S 级达成 · 站起来就是胜利"
        case .a: return "优秀起立 · 掌声送给你 👏"
        case .b: return "离开椅子就是胜利 · 夸夸你"
        case .c: return "动了就是好开始 · 下轮更棒"
        }
    }

    /// 结算礼花总波数：3S 七波超级烟花秀（远多于旧版三波），2S 四波、1S 三波，A 也足足有两波漂亮礼花
    public var fireworksWaveCount: Int {
        switch self {
        case .s3: return 7
        case .s2: return 4
        case .s1: return 3
        case .a: return 2
        case .b, .c: return 1
        }
    }

    /// 从出分到进入「停留倒计时」前的礼花演出时长（保证最后一波礼花放完才开始倒数关闭）
    public var celebrationRevealSeconds: Double {
        switch self {
        case .s3: return 8.4
        case .s2: return 5.8
        case .s1: return 5.0
        case .a, .b, .c: return 4.5
        }
    }

    public var emoji: String {
        switch self {
        case .s3: return "🏆"
        case .s2: return "⚡️"
        case .s1: return "✨"
        case .a: return "🌿"
        case .b: return "💪"
        case .c: return "🌱"
        }
    }

    /// 结算时砸在屏幕上的大字母（游戏段位风 SSS / SS / S）
    public var rankLetters: String {
        switch self {
        case .s3: return "SSS"
        case .s2: return "SS"
        case .s1: return "S"
        case .a: return "A"
        case .b: return "B"
        case .c: return "C"
        }
    }
}

public struct DimensionScore: Identifiable, Equatable {
    public var id: String
    public var title: String
    public var emoji: String
    public var score: Double
    public var weight: Double
    public var detail: String
    public var colorHex: String

    public init(id: String, title: String, emoji: String, score: Double, weight: Double, detail: String, colorHex: String) {
        self.id = id
        self.title = title
        self.emoji = emoji
        self.score = score
        self.weight = weight
        self.detail = detail
        self.colorHex = colorHex
    }
}

public struct StandScore: Equatable {
    public var total: Double
    public var grade: StandGrade
    public var dimensions: [DimensionScore]
    public var standSeconds: Double
    public var responseSeconds: Double
    public var headline: String
    public var subheadline: String

    public init(total: Double, grade: StandGrade, dimensions: [DimensionScore], standSeconds: Double, responseSeconds: Double, headline: String, subheadline: String) {
        self.total = total
        self.grade = grade
        self.dimensions = dimensions
        self.standSeconds = standSeconds
        self.responseSeconds = responseSeconds
        self.headline = headline
        self.subheadline = subheadline
    }
}

public struct SessionConfig: Equatable {
    public var intervalMinutes: Double = 30
    public var targetStandSeconds: Double = 60
    public var minimumStandSeconds: Double = 15
    public var graceSeconds: Double = 15
    public var calibrationSeconds: Double = 2.5
    public var resultHoldSeconds: Double = 12

    public init(
        intervalMinutes: Double = 30,
        targetStandSeconds: Double = 60,
        minimumStandSeconds: Double = 15,
        graceSeconds: Double = 15,
        calibrationSeconds: Double = 2.5,
        resultHoldSeconds: Double = 12
    ) {
        self.intervalMinutes = intervalMinutes
        self.targetStandSeconds = targetStandSeconds
        self.minimumStandSeconds = minimumStandSeconds
        self.graceSeconds = graceSeconds
        self.calibrationSeconds = calibrationSeconds
        self.resultHoldSeconds = resultHoldSeconds
    }
}
