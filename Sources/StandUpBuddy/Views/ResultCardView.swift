import SwiftUI
import StandUpCore

/// 分拍揭晓的结算卡（时间轴以 vm.ui.finishedElapsed 为准）：
/// 0.35s 咚！段位 SSS/SS/S 砸下 -> 1.45s 咚！总分砸下 -> 2.45/3.25/4.10s 三波礼花
/// -> 4.45s 五维依次弹出 -> 5.4s 恭喜横幅 -> 再留 resultHoldSeconds 秒丝滑关闭
struct ResultCardView: View {
    @EnvironmentObject var vm: StandUpViewModel
    let score: StandScore
    var instant: Bool = false

    private var t: Double { instant ? 10.5 : vm.ui.finishedElapsed }

    private var stageGrade: Bool { t >= 0.28 }
    private var stageScore: Bool { t >= 1.25 }
    private var stageCopy: Bool { t >= 1.65 }
    private var stageCongrats: Bool { t >= 2.2 }
    private var stageLadder: Bool { t >= 2.8 }

    var body: some View {
        VStack(spacing: 8) {
            // 顶部栏
            HStack {
                HStack(spacing: 6) {
                    Text(vm.isDemoResult ? "🎉 Congratulations!（预览）" : "🎉 Congratulations! 太棒了！")
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(.white.opacity(0.92))
                }
                Spacer()
                closeCountdownBadge
            }

            // 第 1 拍：段位大字砸下 + 冲击波光环
            ZStack {
                // 冲击波扩散环
                if t >= 0.28, t < 1.28 {
                    let rp = min(1, max(0, (t - 0.28) / 0.95))
                    Circle()
                        .strokeBorder(Theme.gradeGradient(score.grade), lineWidth: 8 * (1 - rp) + 1)
                        .frame(width: 100, height: 100)
                        .scaleEffect(instant ? 2.6 : (0.6 + rp * 2.5))
                        .opacity(instant ? 0.0 : Double(1 - rp) * 0.75)
                }

                Circle()
                    .fill(Theme.gradeGradient(score.grade).opacity(stageGrade ? 0.36 : 0))
                    .frame(width: 150, height: 150)
                    .blur(radius: 26)

                VStack(spacing: 2) {
                    Text(stageGrade ? "第 \(score.grade.rawValue) 段位达成 \(score.grade.emoji)" : "正在核算站立表现…")
                        .font(.system(size: 11.5, weight: .heavy))
                        .foregroundStyle(stageGrade ? Theme.yellow : .white.opacity(0.65))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(.white.opacity(0.09)))

                    Text(score.grade.rankLetters)
                        .font(.system(size: score.grade == .s3 ? 92 : 104, weight: .black, design: .rounded))
                        .italic()
                        .foregroundStyle(Theme.gradeGradient(score.grade))
                        .shadow(color: score.grade == .a ? Theme.yellow.opacity(0.65) : (score.grade.isConfettiTier ? Theme.pink.opacity(0.65) : Theme.cyan.opacity(0.5)), radius: 18, y: 2)
                        .opacity(stageGrade ? 1 : 0)
                        .scaleEffect(stageGrade ? 1.0 : 2.9)
                        .offset(y: stageGrade ? 0 : -70)
                }
            }
            .frame(height: 146)
            .animation(springBounce, value: stageGrade)
            .animation(springBounce, value: t >= 0.02)

            // 第 2 拍：总分砸下（配快速滚动数字）
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("本次总分")
                        .font(.system(size: 11.5, weight: .bold))
                        .foregroundStyle(.white.opacity(0.62))
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text(String(format: "%.1f", score.total * scoreCountP))
                            .font(.system(size: 48, weight: .heavy, design: .rounded))
                            .foregroundStyle(Theme.gradeGradient(score.grade))
                            .monospacedDigit()
                        Text("/100")
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(.white.opacity(0.45))
                    }
                }
                .opacity(stageScore ? 1 : 0)
                .scaleEffect(stageScore ? 1 : 1.75, anchor: .leading)

                Spacer()

                VStack(alignment: .trailing, spacing: 5) {
                    Text(score.grade.subtitle)
                        .font(.system(size: 10.5, weight: .heavy))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Capsule().fill(Theme.gradeGradient(score.grade).opacity(0.45)))
                    Text("站立 \(Int(score.standSeconds.rounded()))s · 用时 \(String(format: "%.0f", score.responseSeconds))s")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                }
                .opacity(stageScore ? 1 : 0)
                .offset(y: stageScore ? 0 : 12)
            }
            .frame(height: 72)
            .padding(.horizontal, 6)
            .animation(springPop, value: stageScore)

            // 文案区 + 第 4 拍后的恭喜横幅
            VStack(alignment: .leading, spacing: 4) {
                Text(score.headline)
                    .font(.system(size: 20, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text(stageCongrats ? congratsLine : score.subheadline)
                    .font(.system(size: 11.5, weight: stageCongrats ? .heavy : .medium))
                    .foregroundStyle(stageCongrats ? Theme.yellow : .white.opacity(0.66))
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .opacity(stageCopy ? 1 : 0)
            .offset(y: stageCopy ? 0 : 14)
            .animation(springPop, value: stageCopy)
            .animation(springPop, value: stageCongrats)

            // 第 3 拍后：五维评分一条条弹出来
            VStack(spacing: 7) {
                ForEach(Array(score.dimensions.enumerated()), id: \.element.id) { index, dim in
                    dimensionRow(dim, index: index)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .background(RoundedRectangle(cornerRadius: 18).fill(.white.opacity(0.06)))

            // 段位阶梯
            HStack(spacing: 6) {
                gradeChip("3S", "95+", grade: .s3)
                gradeChip("2S", "88+", grade: .s2)
                gradeChip("1S", "80+", grade: .s1)
                gradeChip("A", "70+", grade: .a)
                gradeChip("B", "55+", grade: .b)
                gradeChip("C", "<55", grade: .c)
            }
            .opacity(stageLadder ? 1 : 0.35)
            .animation(.easeOut(duration: 0.4), value: stageLadder)

            HStack {
                if vm.isDemoResult {
                    Button("结束预览") { vm.endSessionEarly(scheduleNext: false) }
                        .font(.system(size: 11, weight: .bold))
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.purple)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "camera.slash.fill")
                            .foregroundStyle(Theme.green)
                        Text("摄像头已关闭 · 下次 \(Int(vm.settings.intervalMinutes)) 分钟后见")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
                Spacer()
                Button("现在收起") { vm.endSessionEarly() }
                    .font(.system(size: 10.5, weight: .medium))
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.5))
            }
        }
        .padding(18)
        .background(
            ZStack {
                Color(hex: "#121229").opacity(0.97)
                RadialGradient(
                    colors: score.grade.isConfettiTier ? [Theme.pink.opacity(0.32), Theme.purple.opacity(0.18), Color.clear] : (score.grade == .a ? [Theme.yellow.opacity(0.26), Theme.pink.opacity(0.16), Color.clear] : [Theme.cyan.opacity(0.22), Color.clear]),
                    center: .top, startRadius: 10, endRadius: 430
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Theme.gradeGradient(score.grade), lineWidth: 2.5)
        )
    }

    private var springBounce: Animation {
        .interpolatingSpring(mass: 0.9, stiffness: 520, damping: 18)
    }

    private var springPop: Animation {
        .interpolatingSpring(mass: 0.8, stiffness: 380, damping: 20)
    }

    private var scoreCountP: Double {
        if instant { return 1 }
        let p = min(1, max(0, (t - 1.25) / 0.62))
        return 1 - pow(1 - p, 3)
    }

    private var congratsLine: String {
        switch score.grade {
        case .s3: return "🎉 3S 传奇！满屏礼花都是为你炸的！"
        case .s2: return "🎉 2S 超神！这波大礼花你绝对值得！"
        case .s1: return "🎉 S 级达成！恭喜你今天闪闪发光！"
        case .a: return "🎉 恭喜！A 级一样棒，掌声和礼花都给你！"
        case .b, .c: return "🎉 恭喜完成站立！离开椅子就是胜利！"
        }
    }

    private func gradeChip(_ label: String, _ threshold: String, grade: StandGrade) -> some View {
        let active = score.grade == grade && stageLadder
        return VStack(spacing: 1) {
            Text(label)
                .font(.system(size: 12.5, weight: .heavy, design: .rounded))
            Text(threshold)
                .font(.system(size: 8.5, weight: .medium, design: .rounded))
        }
        .foregroundStyle(active ? .white : .white.opacity(0.45))
        .frame(maxWidth: .infinity)
        .padding(.vertical, 4)
        .background(active ? Theme.gradeGradient(grade) : LinearGradient(colors: [.white.opacity(0.05)], startPoint: .top, endPoint: .bottom))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(active ? Color.white.opacity(0.85) : Color.clear, lineWidth: 1.2)
        )
        .scaleEffect(active ? 1.06 : 1)
        .shadow(color: active ? Theme.pink.opacity(0.55) : .clear, radius: 8)
    }

    private func dimensionRow(_ dim: DimensionScore, index: Int) -> some View {
        let startAt = 2.4 + Double(index) * 0.14
        let localT = t - startAt
        let shown = instant || localT >= 0
        let rawP = instant ? 1 : min(1, max(0, localT / 0.55))
        let p = 1 - pow(1 - rawP, 3)
        let barColor = Color(hex: dim.colorHex)
        return HStack(spacing: 10) {
            Text(dim.emoji)
                .font(.system(size: 16))
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text(dim.title)
                    .font(.system(size: 12.5, weight: .bold))
                    .foregroundStyle(.white)
                Text(dim.detail)
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.58))
                    .lineLimit(1)
            }
            Spacer(minLength: 6)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.white.opacity(0.1))
                    Capsule().fill(barColor).frame(width: max(3, geo.size.width * (dim.score / 100) * p))
                }
            }
            .frame(width: 72, height: 7)
            Text("\(Int((dim.score * p).rounded()))")
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(barColor)
                .frame(width: 26, alignment: .trailing)
        }
        .opacity(shown ? 1 : 0)
        .offset(x: shown ? 0 : 28)
        .animation(.interpolatingSpring(stiffness: 360, damping: 24), value: shown)
    }

    private var closeCountdownBadge: some View {
        let hold = max(1, vm.ui.resultHoldSeconds)
        let reveal = score.grade.celebrationRevealSeconds
        let afterReveal = max(0, t - reveal)
        let remain = max(0, hold - afterReveal)
        return HStack(spacing: 6) {
            if t < reveal {
                Text(score.grade.fireworksWaveCount >= 4 ? "🎆 礼花狂欢中" : "✨ 为你喝彩中")
                    .font(.system(size: 10.5, weight: .heavy))
                    .foregroundStyle(Theme.yellow)
            } else {
                ZStack {
                    Circle().stroke(.white.opacity(0.18), lineWidth: 3)
                    Circle()
                        .trim(from: 0, to: remain / hold)
                        .stroke(score.grade.isConfettiTier ? Theme.yellow : Theme.cyan, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 16, height: 16)
                Text("\(Int(ceil(remain)))s 后丝滑关闭")
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(.white.opacity(0.08)))
    }
}
