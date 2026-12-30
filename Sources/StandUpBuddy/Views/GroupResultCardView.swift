import SwiftUI
import StandUpCore

/// 多人并列报告卡（2 人按左位/右位，3 人左/中/右位，4~6 人按从左到右 1号、2号…）：
/// 节奏：0.28s 起每个人的段位「咚、咚、咚」依次砸下 -> 0.44s 第 1 波礼花立刻放
/// -> 1.25s 起分数依次滚出 -> 按综合段位放满礼花波数 -> 2.2s 集体恭喜横幅 -> 留够时间丝滑关闭
struct GroupResultCardView: View {
    @EnvironmentObject var vm: StandUpViewModel
    let report: GroupReport
    var instant: Bool = false

    private var t: Double { instant ? 10.5 : vm.ui.finishedElapsed }
    private var count: Int { report.members.count }
    private var stageCongrats: Bool { t >= 2.2 }
    private var stageCopy: Bool { t >= 1.65 }

    private var springPop: Animation {
        .spring(response: 0.38, dampingFraction: 0.56)
    }

    var body: some View {
        VStack(spacing: 8) {
            // 顶部状态栏
            HStack {
                Text(vm.isDemoResult ? "🎉 多人报告预览" : "🎉 摄像头已关 · 大家太棒了")
                    .font(.system(size: 12, weight: .heavy))
                    .foregroundStyle(.white.opacity(0.9))
                Spacer()
                closeCountdownBadge
            }

            // 庆祝大标题
            VStack(spacing: 3) {
                Text("🎉 Congratulations!")
                    .font(.system(size: 30, weight: .black, design: .rounded))
                    .foregroundStyle(LinearGradient(colors: [Theme.yellow, Theme.pink, Theme.purple], startPoint: .leading, endPoint: .trailing))
                    .shadow(color: Theme.pink.opacity(0.45), radius: 14)
                    .scaleEffect(t >= 0.12 ? 1 : 0.6)
                    .opacity(t >= 0.12 ? 1 : 0)
                    .animation(.spring(response: 0.42, dampingFraction: 0.58), value: t >= 0.12)
                Text(groupSubtitle)
                    .font(.system(size: 11.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.72))
            }

            Spacer(minLength: 2)
            // 每人独立成绩报告
            memberGrid
            Spacer(minLength: 4)
            // 团队数据小胶囊
            HStack(spacing: 8) {
                teamPill("🏆 综合 \(String(format: "%.1f", report.overallScore.total))")
                teamPill("⚡ 最快起身 \(String(format: "%.1f", report.members.map { $0.score.responseSeconds }.min() ?? 0))s")
                teamPill("🔥 同站 \(Int(report.togetherSeconds.rounded()))s")
            }
            .opacity(t >= 1.4 ? 1 : 0.3)

            // 团体夸夸 + 恭喜横幅
            VStack(spacing: 7) {
                Text(groupHeadline)
                    .font(.system(size: count == 2 ? 19 : 16, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                HStack(spacing: 8) {
                    Text("🎊")
                        .font(.system(size: 18))
                    Text("恭喜 \(report.members.map { $0.label }.joined(separator: "、")) 一起通关！")
                        .font(.system(size: count == 2 ? 14 : 12, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.yellow)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 9)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(stageCongrats ? Color(hex: "#FACC15").opacity(0.18) : .white.opacity(0.05))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(stageCongrats ? Theme.yellow.opacity(0.65) : .clear, lineWidth: 1.2)
                )
            }
            .opacity(stageCopy ? 1 : 0)
            .offset(y: stageCopy ? 0 : 14)
            .animation(springPop, value: stageCopy)
            .animation(springPop, value: stageCongrats)

            // 底部行
            HStack {
                if vm.isDemoResult {
                    Button("结束预览") { vm.endSessionEarly(scheduleNext: false) }
                        .font(.system(size: 11, weight: .bold))
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.purple)
                } else {
                    HStack(spacing: 5) {
                        Image(systemName: "camera.slash.fill").foregroundStyle(Theme.green)
                        Text("下次 \(Int(vm.settings.intervalMinutes)) 分钟后见")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.65))
                    }
                }
                Spacer()
                Button("现在收起") { vm.endSessionEarly() }
                    .font(.system(size: 11, weight: .bold))
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(0.7))
            }
        }
        .padding(16)
        .frame(width: 460, height: 668)
        .background(
            ZStack {
                Color(hex: "#121229").opacity(0.97)
                RadialGradient(
                    colors: [Theme.pink.opacity(0.26), Theme.purple.opacity(0.18), Theme.cyan.opacity(0.12), Color.clear],
                    center: .top, startRadius: 10, endRadius: 460
                )
            }
        )
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(Theme.gradeGradient(report.overallScore.grade), lineWidth: 2.5)
        )
    }

    private var groupSubtitle: String {
        switch count {
        case 2: return "左位 · 右位 双搭子同站 \(Int(report.togetherSeconds.rounded())) 秒达成！"
        case 3: return "左中右三位搭子同站 \(Int(report.togetherSeconds.rounded())) 秒达成！"
        default: return "\(count) 人天团一起站立成功 · 同站 \(Int(report.togetherSeconds.rounded())) 秒！"
        }
    }

    private var groupHeadline: String {
        let allHigh = report.members.allSatisfy { $0.score.grade.isConfettiTier || $0.score.grade == .a }
        if allHigh { return "全员高能！椅子已经配不上你们了" }
        let best = report.members.max { $0.score.total < $1.score.total }
        if let best { return "\(best.label)带队起飞，下次一起冲 3S！" }
        return "一起离开椅子的感觉，太爽了！"
    }

    // MARK: - 成员卡片网格

    @ViewBuilder
    private var memberGrid: some View {
        if count == 2 {
            HStack(spacing: 12) {
                ForEach(Array(report.members.enumerated()), id: \.element.id) { idx, m in
                    wideMemberCard(m, index: idx)
                }
            }
        } else if count == 3 {
            HStack(spacing: 9) {
                ForEach(Array(report.members.enumerated()), id: \.element.id) { idx, m in
                    mediumMemberCard(m, index: idx)
                }
            }
        } else if count == 4 {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 2), spacing: 12) {
                ForEach(Array(report.members.enumerated()), id: \.element.id) { idx, m in
                    compactMemberCard(m, index: idx, cardHeight: 168)
                        .frame(width: 204)
                }
            }
        } else if count == 5 {
            VStack(spacing: 9) {
                HStack(spacing: 8) {
                    ForEach(Array(report.members.prefix(3).enumerated()), id: \.element.id) { idx, m in
                        compactMemberCard(m, index: idx, cardHeight: 160).frame(width: 134)
                    }
                }
                HStack(spacing: 8) {
                    ForEach(Array(report.members.dropFirst(3).enumerated()), id: \.element.id) { idx, m in
                        compactMemberCard(m, index: idx + 3, cardHeight: 160).frame(width: 134)
                    }
                }
            }
        } else {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 3), spacing: 8) {
                ForEach(Array(report.members.enumerated()), id: \.element.id) { idx, m in
                    compactMemberCard(m, index: idx, cardHeight: 160)
                }
            }
        }
    }

    private func wideMemberCard(_ m: GroupMemberScore, index: Int) -> some View {
        let gAt = 0.28 + Double(index) * 0.14
        let sAt = 1.25 + Double(index) * 0.18
        let gShow = t >= gAt
        let sShow = t >= sAt
        let c = Color(hex: m.colorHex)
        return VStack(spacing: 6) {
            labelPill(m.label, color: c)
            Text(m.score.grade.rankLetters)
                .font(.system(size: m.score.grade.rankLetters.count >= 3 ? 44 : 50, weight: .black, design: .rounded))
                .foregroundStyle(Theme.gradeGradient(m.score.grade))
                .shadow(color: m.score.grade.isConfettiTier ? Theme.yellow.opacity(0.4) : c.opacity(0.35), radius: 12)
                .scaleEffect(gShow ? 1 : 2.1)
                .opacity(gShow ? 1 : 0)
                .animation(springPop.delay(0), value: gShow)
                .frame(height: 58)

            Text(String(format: "%.1f", m.score.total * rollProgress(sAt)))
                .font(.system(size: 34, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .opacity(sShow ? 1 : 0)
                .scaleEffect(sShow ? 1 : 1.6)
                .animation(springPop, value: sShow)
                .frame(height: 40)

            VStack(spacing: 4) {
                ForEach(m.score.dimensions) { d in
                    HStack(spacing: 4) {
                        Text(d.emoji).font(.system(size: 11))
                        Text(d.title).font(.system(size: 11, weight: .medium)).foregroundStyle(.white.opacity(0.75))
                        Spacer(minLength: 2)
                        Text("\(Int(d.score.rounded()))")
                            .font(.system(size: 12, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(hex: d.colorHex))
                    }
                }
            }
            .padding(.horizontal, 4)
            .padding(.top, 2)
            .opacity(sShow ? 1 : 0.25)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.top, 12)
        .padding(.bottom, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 312)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(c.opacity(0.11))
                .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(c.opacity(0.45), lineWidth: 1.5))
        )
    }

    private func mediumMemberCard(_ m: GroupMemberScore, index: Int) -> some View {
        let gAt = 0.28 + Double(index) * 0.14
        let sAt = 1.25 + Double(index) * 0.18
        let gShow = t >= gAt
        let sShow = t >= sAt
        let c = Color(hex: m.colorHex)
        return VStack(spacing: 4) {
            labelPill(m.label, color: c)
            Text(m.score.grade.rankLetters)
                .font(.system(size: 34, weight: .black, design: .rounded))
                .foregroundStyle(Theme.gradeGradient(m.score.grade))
                .scaleEffect(gShow ? 1 : 2)
                .opacity(gShow ? 1 : 0)
                .animation(springPop, value: gShow)
                .frame(height: 42)
            Text(String(format: "%.1f", m.score.total * rollProgress(sAt)))
                .font(.system(size: 25, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .opacity(sShow ? 1 : 0)
                .frame(height: 30)
            VStack(spacing: 3) {
                ForEach(m.score.dimensions) { d in
                    HStack(spacing: 2) {
                        Text(d.emoji).font(.system(size: 10))
                        Text(d.title).font(.system(size: 9.5, weight: .medium)).foregroundStyle(.white.opacity(0.7))
                        Spacer(minLength: 0)
                        Text("\(Int(d.score.rounded()))").font(.system(size: 10.5, weight: .heavy, design: .rounded)).foregroundStyle(Color(hex: d.colorHex))
                    }
                }
            }
            .padding(.top, 2)
            .opacity(sShow ? 1 : 0.25)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .frame(height: 292)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(c.opacity(0.11))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(c.opacity(0.45), lineWidth: 1.4))
        )
    }

    private func compactMemberCard(_ m: GroupMemberScore, index: Int, cardHeight: CGFloat = 160) -> some View {
        let gAt = 0.28 + Double(index) * 0.12
        let sAt = 1.2 + Double(index) * 0.14
        let gShow = t >= gAt
        let sShow = t >= sAt
        let c = Color(hex: m.colorHex)
        return VStack(spacing: 3) {
            HStack(spacing: 4) {
                Circle().fill(c).frame(width: 6, height: 6)
                Text(m.label).font(.system(size: 10.5, weight: .heavy)).foregroundStyle(.white)
            }
            Text(m.score.grade.rankLetters)
                .font(.system(size: m.score.grade.rankLetters.count >= 3 ? 25 : 28, weight: .black, design: .rounded))
                .foregroundStyle(Theme.gradeGradient(m.score.grade))
                .scaleEffect(gShow ? 1 : 1.8)
                .opacity(gShow ? 1 : 0)
                .animation(springPop, value: gShow)
                .frame(height: 31)
            Text(String(format: "%.1f", m.score.total * rollProgress(sAt)))
                .font(.system(size: 19, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .opacity(sShow ? 1 : 0)
                .frame(height: 23)
            VStack(spacing: 2) {
                ForEach(m.score.dimensions) { d in
                    HStack(spacing: 2) {
                        Text(d.emoji).font(.system(size: 9))
                        Text(d.title).font(.system(size: 9, weight: .medium)).foregroundStyle(.white.opacity(0.68))
                        Spacer(minLength: 0)
                        Text("\(Int(d.score.rounded()))")
                            .font(.system(size: 9.5, weight: .heavy, design: .rounded))
                            .foregroundStyle(Color(hex: d.colorHex))
                    }
                }
            }
            .padding(.horizontal, 2)
            .opacity(sShow ? 1 : 0.25)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity)
        .frame(height: cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(c.opacity(0.11))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(c.opacity(0.42), lineWidth: 1.2))
        )
    }

    private func teamPill(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10.5, weight: .bold, design: .rounded))
            .foregroundStyle(.white.opacity(0.9))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(0.08)))
    }

    private func labelPill(_ text: String, color: Color) -> some View {
        Text(text)
            .font(.system(size: 12, weight: .heavy, design: .rounded))
            .foregroundStyle(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 3)
            .background(Capsule().fill(color.opacity(0.32)).overlay(Capsule().strokeBorder(color.opacity(0.7), lineWidth: 1)))
    }

    private func rollProgress(_ startAt: Double) -> Double {
        let p = max(0, min(1, (t - startAt) / 0.85))
        return 1 - pow(1 - p, 3)
    }

    private var closeCountdownBadge: some View {
        let hold = max(1, vm.ui.resultHoldSeconds)
        let reveal = report.overallScore.grade.celebrationRevealSeconds
        let afterReveal = max(0, t - reveal)
        let remain = max(0, hold - afterReveal)
        return HStack(spacing: 6) {
            if t < reveal {
                Text(report.overallScore.grade.fireworksWaveCount >= 4 ? "🎆 礼花狂欢中" : "✨ 为大家喝彩")
                    .font(.system(size: 10.5, weight: .heavy))
                    .foregroundStyle(Theme.yellow)
            } else {
                ZStack {
                    Circle().stroke(.white.opacity(0.18), lineWidth: 3)
                    Circle().trim(from: 0, to: remain / hold)
                        .stroke(Theme.cyan, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                .frame(width: 18, height: 18)
                Text("\(Int(remain.rounded()))s 后收起")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Capsule().fill(.white.opacity(0.09)))
    }
}
