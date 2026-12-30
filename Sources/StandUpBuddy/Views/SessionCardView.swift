import SwiftUI
import StandUpCore

struct SessionCardView: View {
    @EnvironmentObject var vm: StandUpViewModel

    // 里程碑能量刷新特效状态
    @State private var sweepPos: CGFloat = 1.0       // 0 = 光幕中心在卡片底边外，1 = 已冲出顶边外
    @State private var sweepOpacity: Double = 0
    @State private var ringPulseScale: CGFloat = 1.0
    @State private var borderFlash: Double = 0
    @State private var bannerText: String = ""
    @State private var bannerOpacity: Double = 0
    @State private var bannerColor: Color = Theme.cyan
    @State private var bannerGeneration: Int = 0
    @State private var rippleScale: CGFloat = 1.0
    @State private var rippleOpacity: Double = 0
    @State private var burstProgress: CGFloat = 1.0
    @State private var burstOpacity: Double = 0
    @State private var shockScale: CGFloat = 1.0
    @State private var shockOpacity: Double = 0

    private let sweepPalette: [Color] = [Theme.cyan, Theme.pink, Theme.yellow, Theme.green, Theme.purple]

    private var accentGradient: LinearGradient {
        switch vm.ui.phaseKind {
        case .awaitingStand: return LinearGradient(colors: [Theme.yellow, Theme.pink], startPoint: .leading, endPoint: .trailing)
        case .standing: return Theme.greenGradient
        case .finished: return Theme.heroGradient
        }
    }

    private var ringProgress: Double {
        min(1.0, max(0.0, vm.ui.totalStandSeconds / max(1, vm.ui.targetStandSeconds)))
    }

    private var remainingSeconds: Int {
        Int(ceil(max(0, vm.ui.targetStandSeconds - vm.ui.totalStandSeconds)))
    }

    var body: some View {
        VStack(spacing: 7) {
            header
            // 上面：长方形动捕视频框（画面 + 骨骼识别）
            MotionCaptureBoxView(height: 210)
            // 中间大字口号
            heroCall
            // 下面：纯进度圆圈（圆里不放视频，远距离一眼看进度）
            pureProgressRing
            // 人员状态胶囊
            if vm.ui.peopleBadges.count > 1 {
                groupStatusGrid
            } else {
                statusBadges
            }
            footerButtons
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
        .frame(width: 460, height: 668)
        .background(cardBackground)
        .overlay(
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(accentGradient.opacity(0.9), lineWidth: 2 + borderFlash * 2)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(bannerColor.opacity(borderFlash * 0.95), lineWidth: 6)
                .blur(radius: 6)
                .allowsHitTesting(false)
        }
        .overlay(milestoneSweepLayer)
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .onChange(of: vm.ui.milestoneToken) { _, _ in
            triggerMilestoneFX()
        }
        .onChange(of: vm.ui.secondBeatToken) { _, _ in
            triggerSecondBeatFX()
        }
        .shadow(color: Theme.purple.opacity(0.35), radius: 26, y: 10)
    }

    private var cardBackground: some View {
        ZStack {
            Color(hex: "#121229").opacity(0.97)
            RadialGradient(
                colors: [vm.ui.phaseKind == .standing ? Theme.green.opacity(0.20) : Theme.pink.opacity(0.18), Color.clear],
                center: .center, startRadius: 20, endRadius: 340
            )
            StandingEnergyFieldView(intensity: vm.ui.phaseKind == .standing ? min(1.0, 0.35 + vm.ui.totalStandSeconds / 65.0) : 0)
        }
    }

    /// 燃力等级标签（正反馈可视化：越站越高级）
    private var powerBadge: (text: String, color: Color) {
        let s = vm.ui.totalStandSeconds
        if s >= 50 { return ("👑 Lv.5 狂暴充能", Theme.purple) }
        if s >= 40 { return ("🔥 Lv.4 超燃状态", Theme.pink) }
        if s >= 20 { return ("🚀 Lv.3 火力冲刺", Theme.yellow) }
        if s >= 10 { return ("⚡ Lv.2 能量加速", Theme.cyan) }
        if s >= 5  { return ("🔥 Lv.1 点燃热起来了", Theme.green) }
        return (vm.ui.peopleBadges.count > 1 ? "⚡ 同站充能" : "⚡ 站立充能", Theme.green)
    }

    private var header: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Theme.heroGradient)
                    .frame(width: 30, height: 30)
                Image(systemName: "figure.stand")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("站起来")
                    .font(.system(size: 15, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white)
                Text("每 \(Int(vm.settings.intervalMinutes)) 分钟 · 动捕看上面 · 圆环看进度")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
            }
            Spacer()
            HStack(spacing: 4) {
                Circle()
                    .fill(vm.camera.isRunning ? Theme.green : Theme.yellow)
                    .frame(width: 6, height: 6)
                Text(vm.camera.isRunning ? "AI 动捕中" : "启动中")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(.white.opacity(0.9))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(Capsule().fill(.white.opacity(0.09)))

            Button(action: { vm.endSessionEarly(scheduleNext: true) }) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .heavy))
                    .foregroundStyle(.white)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color(hex: "#FB7185").opacity(0.28)))
                    .overlay(Circle().stroke(Color(hex: "#FB7185").opacity(0.65), lineWidth: 1))
            }
            .buttonStyle(.plain)
            .help("直接关掉本轮：关摄像头、不评分，30 分钟后再见")
        }
        .frame(height: 32)
    }

    private var groupHeroSubtitle: String {
        if vm.ui.phaseKind == .standing { return "大家都在站！圆环补满一起出 \(vm.ui.peopleBadges.count) 人报告" }
        let notYet = vm.ui.peopleBadges.filter { !$0.isStanding }.map { $0.label }
        if notYet.isEmpty { return "正在确认大家站姿…" }
        return "\(notYet.joined(separator: "、")) 快站起来，全员同站圆环才涨！"
    }

    private var heroCall: some View {
        VStack(spacing: 2) {
            Text(vm.ui.peopleBadges.count > 1 ? (vm.ui.phaseKind == .standing ? "一起站着太棒了！" : "一起站起来！") : (vm.ui.phaseKind == .standing ? "太棒了，保持住！" : "站起来，站起来！"))
                .font(.system(size: 28, weight: .black, design: .rounded))
                .foregroundStyle(accentGradient)
                .shadow(color: vm.ui.phaseKind == .standing ? Theme.green.opacity(0.35) : Theme.pink.opacity(0.35), radius: 12)
                .lineLimit(1)
                .minimumScaleFactor(0.9)
            Text(vm.ui.peopleBadges.count > 1 ? groupHeroSubtitle : (vm.ui.phaseKind == .standing ? "底下圆环慢慢补满，补满立刻放礼花！" : "站到镜头前让我看见你，站起来就涨圆环"))
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(.white.opacity(0.8))
                .lineLimit(1)
                .minimumScaleFactor(0.85)
        }
        .frame(height: 48)
    }

    /// 纯进度圆圈：不放视频，圆心只放大数字与目标秒数
    private var pureProgressRing: some View {
        let size: CGFloat = 184
        let lineW: CGFloat = 15
        return ZStack {
            Circle()
                .fill(Theme.gradeGlow(standing: vm.ui.phaseKind == .standing))
                .frame(width: size + 40, height: size + 40)
                .blur(radius: 24)

            Circle()
                .fill(Color(hex: "#1A1736").opacity(0.85))
                .frame(width: size - lineW, height: size - lineW)

            Circle()
                .stroke(Color.white.opacity(0.10), lineWidth: lineW)
                .frame(width: size - lineW, height: size - lineW)

            Circle()
                .trim(from: 0, to: max(0.006, ringProgress))
                .stroke(
                    AngularGradient(
                        colors: [Theme.cyan, Theme.green, Theme.yellow, Theme.pink, Theme.cyan],
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: lineW, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .frame(width: size - lineW, height: size - lineW)
                .shadow(color: Theme.green.opacity(vm.ui.phaseKind == .standing ? 0.55 : 0.2), radius: 8)
                .animation(.linear(duration: 0.2), value: ringProgress)

            // 圆环末端流星高光球（站得越远看圆环越亮）
            Circle()
                .fill(Color.white)
                .frame(width: 11, height: 11)
                .shadow(color: bannerColor, radius: 8)
                .offset(x: (size - lineW) / 2, y: 0)
                .rotationEffect(.degrees(ringProgress * 360))
                .opacity(vm.ui.phaseKind == .standing ? 1 : 0.35)

            // 每秒节拍向外扩散的光环波纹
            Circle()
                .stroke(bannerColor.opacity(rippleOpacity), lineWidth: 5 * (2 - rippleScale))
                .frame(width: size, height: size)
                .scaleEffect(rippleScale)
                .allowsHitTesting(false)

            // 里程碑冲击波环
            Circle()
                .stroke(bannerColor.opacity(shockOpacity), lineWidth: 9 * (1.2 - min(1, shockScale - 0.8)))
                .frame(width: size, height: size)
                .scaleEffect(shockScale)
                .allowsHitTesting(false)

            // 里程碑从圆心向外飞溅的小彩带
            if burstOpacity > 0.01 {
                ZStack {
                    ForEach(0..<24, id: \.self) { i in
                        let angle = Double(i) * (360.0 / 24.0) + Double(vm.ui.milestoneSeconds) * 13.0
                        let dist = (size * 0.42) + burstProgress * (size * 0.78)
                        let rad = angle * .pi / 180
                        RoundedRectangle(cornerRadius: 2)
                            .fill(sweepPalette[i % sweepPalette.count])
                            .frame(width: 7, height: 13)
                            .rotationEffect(.degrees(angle + Double(burstProgress) * 90))
                            .offset(x: cos(rad) * dist, y: sin(rad) * dist)
                            .opacity(burstOpacity)
                    }
                }
                .allowsHitTesting(false)
            }

            VStack(spacing: 0) {
                Text(powerBadge.text)
                    .font(.system(size: 10.5, weight: .black, design: .rounded))
                    .foregroundStyle(powerBadge.color)
                    .padding(.bottom, 2)
                    .lineLimit(1)
                // 正中间大号纯数字，不跟单位左右并排
                Text("\(Int(vm.ui.totalStandSeconds.rounded(.down)))")
                    .font(.system(size: 52, weight: .black, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.7)
                    .frame(width: 130, height: 60, alignment: .center)
                    .foregroundStyle(accentGradient)
                    .scaleEffect(ringPulseScale)
                Text("目标 \(Int(vm.ui.targetStandSeconds))s")
                    .font(.system(size: 11, weight: .heavy, design: .rounded))
                    .foregroundStyle(.white.opacity(0.5))
                    .padding(.top, 1)
                Text(ringInnerStatusText)
                    .font(.system(size: 11.5, weight: .heavy))
                    .foregroundStyle(vm.ui.phaseKind == .standing ? Theme.green : Theme.yellow)
                    .padding(.top, 4)
                    .lineLimit(1)
            }
        }
        .frame(width: size, height: size)
        .frame(height: 188)
        .scaleEffect(ringPulseScale)
        .overlay(alignment: .top) {
            if bannerOpacity > 0.01 {
                Text(bannerText)
                    .font(.system(size: 12, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: "#14122B"))
                    .padding(.horizontal, 13)
                    .padding(.vertical, 6)
                    .background(
                        Capsule(style: .continuous)
                            .fill(bannerColor)
                            .shadow(color: bannerColor.opacity(0.6), radius: 10)
                    )
                    .offset(y: -12)
                    .opacity(bannerOpacity)
                    .allowsHitTesting(false)
            }
        }
    }

    /// 从下到上刷满整个卡片区域的彩色能量光幕（严格限制在软件卡片圆角内，不刷屏外）
    private var milestoneSweepLayer: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            // 光幕前锋从底边下方 -120 一路冲到顶边上方 h+120
            let frontY = (h + 140) - sweepPos * (h + 280)
            ZStack {
                // 底部向上铺开的彩色斜切光带
                LinearGradient(
                    colors: [
                        bannerColor.opacity(0.0),
                        bannerColor.opacity(0.16),
                        sweepPalette[1].opacity(0.30),
                        sweepPalette[2].opacity(0.42),
                        Color.white.opacity(0.55)
                    ],
                    startPoint: .bottom,
                    endPoint: .top
                )
                .frame(width: w * 1.5, height: 230)
                .rotationEffect(.degrees(-10))
                .position(x: w / 2, y: frontY + 110)

                // 最前锋的亮白彩色光刃
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.cyan, Theme.green, Theme.yellow, Theme.pink],
                            startPoint: .leading, endPoint: .trailing
                        )
                    )
                    .frame(width: w * 1.25, height: 6)
                    .rotationEffect(.degrees(-4))
                    .shadow(color: bannerColor, radius: 14)
                    .position(x: w / 2, y: frontY)

                // 底部余晖底色微闪
                LinearGradient(
                    colors: [Color.clear, bannerColor.opacity(0.12)],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: max(0, h - frontY))
                .frame(maxWidth: .infinity, alignment: .top)
                .position(x: w / 2, y: frontY + max(0, h - frontY) / 2)
            }
            .opacity(sweepOpacity)
        }
        .allowsHitTesting(false)
    }

    private func triggerSecondBeatFX() {
        guard vm.ui.phaseKind == .standing else { return }
        bannerColor = powerBadge.color
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            rippleScale = 0.96
            rippleOpacity = 0.75
        }
        withAnimation(.easeOut(duration: 0.7)) {
            rippleScale = 1.42
            rippleOpacity = 0
        }
    }

    private func triggerMilestoneFX() {
        let kind = vm.ui.milestoneKind
        let sec = vm.ui.milestoneSeconds
        let remaining = max(0, Int(vm.ui.targetStandSeconds.rounded()) - sec)
        let palette = [Theme.cyan, Theme.pink, Theme.yellow, Theme.green, Theme.purple]

        let dur: Double
        let scale: CGFloat
        let text: String
        let color: Color
        let burstStrength: CGFloat

        switch kind {
        case 1:   // 20s 大爆发
            dur = 0.9; scale = 1.11; burstStrength = 1.0; color = Theme.yellow
            text = "🚀 20s 第一关突破！全场为你尖叫！"
        case 2:   // 40s 觉醒
            dur = 0.9; scale = 1.13; burstStrength = 1.15; color = Theme.pink
            text = "👑 40s 超燃觉醒！全场沸腾！"
        case 4:   // 5 / 10 / 15 秒火苗节点
            dur = 0.65; scale = 1.07; burstStrength = 0.65; color = sec <= 5 ? Theme.green : (sec <= 10 ? Theme.cyan : Theme.yellow)
            if sec <= 5 { text = "🔥 5s 燃起来了！开门红！" }
            else if sec <= 10 { text = "⚡ 10s 连击达成！能量加速！" }
            else { text = "💥 15s 节奏起飞！火力拉满！" }
        case 5:   // 45 / 50 / 55 秒超燃冲刺
            dur = 0.6; scale = 1.12; burstStrength = 1.0; color = palette[abs(sec) % palette.count]
            if sec == 50 { text = "👑 50s 巅峰！最后 10 秒封神！" }
            else if sec == 55 { text = "🚀 最后 5 秒！！冲刺巅峰！" }
            else { text = "🔥 45s 狂飙！观众都为你疯了！" }
        default:  // 41s 后其余每一秒
            dur = 0.52
            color = palette[abs(sec - 41) % palette.count]
            if remaining <= 5 && remaining > 0 {
                scale = 1.1; burstStrength = 0.8
                text = "🚀 最后 \(remaining) 秒！！冲啊！"
            } else if remaining <= 10 && remaining > 5 {
                scale = 1.06; burstStrength = 0.45
                text = "🔥 最后 \(remaining) 秒！稳住别停！"
            } else {
                scale = 1.045; burstStrength = 0.35
                let phrases = ["⚡ \(sec)s 超稳！", "🔥 \(sec)s 继续燃！", "💪 \(sec)s 力量拉满！", "🌟 \(sec)s 太强了！"]
                text = phrases[abs(sec - 41) % phrases.count]
            }
        }

        bannerGeneration += 1
        let gen = bannerGeneration
        bannerColor = color
        bannerText = text

        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            sweepPos = 0
            sweepOpacity = 1
            ringPulseScale = 1.0
            borderFlash = 0.95
            bannerOpacity = 1
            burstProgress = 0
            burstOpacity = burstStrength >= 0.8 ? 1.0 : 0.85
            shockScale = 0.85
            shockOpacity = min(1.0, 0.4 + burstStrength * 0.5)
        }

        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: dur)) { sweepPos = 1 }
            withAnimation(.easeIn(duration: 0.25).delay(dur * 0.6)) { sweepOpacity = 0 }
            withAnimation(.spring(response: 0.24, dampingFraction: 0.52)) { ringPulseScale = scale }
            withAnimation(.easeOut(duration: dur)) { borderFlash = 0 }
            withAnimation(.easeOut(duration: 0.78)) { burstProgress = 1 }
            withAnimation(.easeIn(duration: 0.35).delay(0.35)) { burstOpacity = 0 }
            withAnimation(.easeOut(duration: 0.65)) {
                shockScale = 1.55 + burstStrength * 0.3
                shockOpacity = 0
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.26) {
            withAnimation(.spring(response: 0.3, dampingFraction: 0.72)) { ringPulseScale = 1.0 }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (kind == 1 || kind == 2 ? 1.15 : 0.85)) {
            guard gen == bannerGeneration else { return }
            withAnimation(.easeOut(duration: 0.28)) { bannerOpacity = 0 }
        }
    }

    private var ringInnerStatusText: String {
        if vm.ui.phaseKind == .standing { return remainingSeconds > 0 ? "还差 \(remainingSeconds)s 放礼花" : "马上庆祝！" }
        if !vm.ui.isPoseVisible { return "等你进镜头" }
        return vm.ui.peopleBadges.count > 1 ? "等人齐一起站" : "快站起来～"
    }

    private var groupStatusGrid: some View {
        let count = vm.ui.peopleBadges.count
        let cols = count <= 2 ? 2 : 3
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: cols), spacing: 5) {
            ForEach(vm.ui.peopleBadges) { b in
                HStack(spacing: 4) {
                    Circle().fill(Color(hex: b.colorHex)).frame(width: 7, height: 7)
                    Text(b.label).font(.system(size: 10.5, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    Spacer(minLength: 1)
                    Text(b.isStanding ? "站 \(Int(b.standSeconds.rounded()))s" : (b.visible ? "快站！" : "找人…"))
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(b.isStanding ? Theme.green : Theme.yellow)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(b.isStanding ? Theme.green.opacity(0.14) : .white.opacity(0.08))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .strokeBorder(Color(hex: b.colorHex).opacity(0.45), lineWidth: 1)
                )
            }
        }
    }

    private var statusBadges: some View {
        HStack(spacing: 8) {
            Label(vm.ui.isPoseVisible ? "已看到你在镜头前" : "等你进镜头", systemImage: vm.ui.isPoseVisible ? "checkmark.circle.fill" : "viewfinder")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(vm.ui.isPoseVisible ? Theme.green : Theme.yellow)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(.white.opacity(0.07)))

            Text("识别 \(Int(vm.ui.evidence * 100))%")
                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                .foregroundStyle(evidenceColor)
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(Capsule().fill(evidenceColor.opacity(0.14)))

            Spacer()

            Text(badgeRightText)
                .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                .foregroundStyle(.black)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background(Capsule().fill(badgeRightColor))
        }
        .frame(height: 26)
    }

    private var footerButtons: some View {
        HStack(spacing: 9) {
            Button(action: { vm.resetReference() }) {
                HStack(spacing: 5) {
                    Image(systemName: "arrow.clockwise")
                    Text("重置位置参考")
                }
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Capsule().fill(.white.opacity(0.11)))
            }
            .buttonStyle(.plain)

            if vm.ui.phaseKind == .standing && vm.ui.totalStandSeconds >= vm.ui.minimumStandSeconds {
                Button(action: { vm.finishNow() }) {
                    Text("提前结算")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 10)
                        .frame(height: 32)
                        .background(Capsule().fill(Theme.green))
                }
                .buttonStyle(.plain)
            }

            Button(action: { vm.onRequestOpenSettings?() }) {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.white.opacity(0.85))
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(.white.opacity(0.09)))
            }
            .buttonStyle(.plain)

            Spacer()

            Button("直接关掉本轮") { vm.endSessionEarly(scheduleNext: true) }
                .buttonStyle(.plain)
                .font(.system(size: 11.5, weight: .bold))
                .foregroundStyle(Color(hex: "#FDA4AF"))
                .padding(.horizontal, 10)
                .frame(height: 32)
                .background(Capsule().fill(Color(hex: "#FB7185").opacity(0.16)))
        }
        .frame(height: 34)
    }

    private var evidenceColor: Color {
        if vm.ui.evidence >= 0.58 { return Theme.green }
        if vm.ui.evidence >= 0.32 { return Theme.yellow }
        return Color(hex: "#FB7185")
    }

    private var badgeRightText: String {
        if vm.ui.phaseKind == .standing { return "已站 \(Int(vm.ui.totalStandSeconds))s" }
        return "免罚 \(Int(ceil(vm.ui.remainingGraceSeconds)))s"
    }

    private var badgeRightColor: Color {
        if vm.ui.phaseKind == .standing { return Theme.green }
        return vm.ui.remainingGraceSeconds < 15 ? Color(hex: "#FB7185") : Theme.yellow
    }
}

private extension Theme {
    static func gradeGlow(standing: Bool) -> RadialGradient {
        RadialGradient(
            colors: [standing ? Color(hex: "#34C759").opacity(0.28) : Color(hex: "#EC4899").opacity(0.24), .clear],
            center: .center, startRadius: 10, endRadius: 130
        )
    }
}
