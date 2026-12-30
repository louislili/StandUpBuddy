import SwiftUI

struct PenaltyBubbleView: View {
    @EnvironmentObject var vm: StandUpViewModel

    private var taunts: [String] {
        [
            "小气泡先打个招呼：该站起来啦",
            "你不起，我不缩 · 越坐我越大",
            "挡住屏幕不是目的，站起来才是！",
            "全体注意！这位同学坐得太久啦",
            "巨无霸气泡上线 · 现在、立刻、站起来",
            "还不站？我继续吃屏幕啦！",
            "你的腰椎正在报警，我在帮你放大招",
            "半屏都是我的地盘了，就差你站起来",
            "拒绝坐下装死 · 气泡永不停歇",
            "快要铺满整块屏幕了，还不服？",
            "屏幕全占满！现在就给我站起来",
            "终极巨型警告 · 立刻起身，马上变绿"
        ]
    }

    var body: some View {
        GeometryReader { geo in
            let neckH: CGFloat = 34
            let availW = max(120, geo.size.width - 16)
            let availH = max(60, geo.size.height - neckH - 16)
            let intensity = vm.bubbleDisplayIntensity
            let crowd = vm.bubbleCrowd

            ZStack(alignment: .top) {
                // 刘海衔接颈：气泡始终挂在刘海正下方往下长
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color(hex: "#151517"))
                    .frame(width: min(availW * 0.5, 180), height: neckH + 4)
                    .position(x: geo.size.width / 2, y: neckH / 2)

                VStack(spacing: 0) {
                    Spacer().frame(height: neckH)
                    bubbleFrameBody(availW: availW, availH: availH, intensity: intensity, crowd: crowd)
                        .frame(width: availW, height: availH)
                        .shadow(color: Color.red.opacity(0.5), radius: 22)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
    }

    private func bubbleFrameBody(availW: CGFloat, availH: CGFloat, intensity: Double, crowd: Double) -> some View {
        let levelIndex = max(0, Int((intensity * 4.5).rounded(.down)))
        let stage = max(1, levelIndex + 1)
        let taunt = taunts[min(taunts.count - 1, levelIndex)]
        let compact = availH < 105

        return ZStack {
            RoundedRectangle(cornerRadius: compact ? 22 : 34, style: .continuous)
                .fill(LinearGradient(
                    colors: intensity > 0.65 ? [Color(hex: "#FFF3CD"), Color(hex: "#FFD9DF")] : [Color(hex: "#FFFDF5"), Color(hex: "#FFEEF1")],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))

            RoundedRectangle(cornerRadius: compact ? 22 : 34, style: .continuous)
                .strokeBorder(Color(hex: "#FF1E2D"), lineWidth: compact ? 3 : min(12, 4 + intensity * 1.5))

            if compact {
                HStack(spacing: 10) {
                    Text("⚠️ WARNING")
                        .font(.system(size: min(32, availH * 0.36), weight: .black, design: .rounded))
                        .italic()
                        .foregroundStyle(Color(hex: "#FF1E2D"))
                        .lineLimit(1).minimumScaleFactor(0.5)
                    Text("站起来！")
                        .font(.system(size: min(24, availH * 0.28), weight: .heavy))
                        .foregroundStyle(Color(hex: "#8A0010"))
                        .lineLimit(1).minimumScaleFactor(0.6)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if crowd <= 0.001 {
                // 未满屏：之前的正常变大效果（整块等比放大居中，外框与字一起长）
                VStack(spacing: 0) {
                    HazardStripeBar(t: 0)
                        .frame(height: max(8, min(18, availH * 0.022)))
                    Spacer()
                    HazardStripeBar(t: 0)
                        .frame(height: max(8, min(18, availH * 0.022)))
                }
                .padding(.vertical, 2)

                let designW: CGFloat = 720
                let designH: CGFloat = 350
                let scale = min((availW - 28) / designW, (availH - 28) / designH)
                designCanvas(stage: stage, taunt: taunt, intensity: intensity)
                    .frame(width: designW, height: designH)
                    .scaleEffect(scale, anchor: .center)
                    .frame(width: availW - 24, height: availH - 24, alignment: .center)
            } else {
                // 已满屏：外框边完全不动了，里面的内容继续变大、撞墙向内挤、互相重叠挤压
                crowdedContent(stage: stage, taunt: taunt, crowd: crowd, availW: availW, availH: availH)
                    .frame(width: availW, height: availH)
                    .clipped()
            }
        }
    }

    /// 满屏后的盒内挤压：外框尺寸恒定；字号继续长大、间距变负互相叠压、横向撞墙压扁纵向涨开
    private func crowdedContent(stage: Int, taunt: String, crowd: CGFloat, availW: CGFloat, availH: CGFloat) -> some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            // 被挤住的果冻一鼓一鼓试图胀开（作用在内部内容上，不动外框）
            let pulse = sin(t * 6.2) * 0.6 + sin(t * 9.8 + 0.7) * 0.4
            let breathe = 0.028 + min(0.035, Double(crowd) * 0.012)
            let sxPulse = 1 + breathe * pulse
            let syPulse = 1 - breathe * pulse * 0.85

            let c = crowd
            let baseScale = min((availW - 28) / 720, (availH - 28) / 350)

            // WARNING 拆成 7 个独立字母：基准 = 刚满屏时的视觉尺寸（无缝衔接），随后字号继续涨、间距变负笔画互挤
            let letters = Array("WARNING")
            let fontGrow = 1 + min(Double(c), 6) * 0.34 + Double(c) * 0.08
            let fontSize = 118 * baseScale * fontGrow
            let letterSpacing = -fontSize * 0.02 - min(fontSize * 0.15, CGFloat(c) * 16)
            let estW = CGFloat(fontSize * 4.35) + CGFloat(letters.count - 1) * CGFloat(letterSpacing)
            let xFit = min(1.2, (availW - 56) / max(1, estW))
            let yGrow = min(2.5, 1 + c * 0.24) * (1 + 0.04 * pulse)

            VStack(spacing: 0) {
                HStack {
                    Text("惩罚等级 Lv.\(stage)")
                        .font(.system(size: CGFloat(22 * baseScale * min(1.8, 1 + c * 0.16)), weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14).padding(.vertical, 4)
                        .background(Capsule().fill(Color(hex: "#FF1E2D")))
                    Spacer(minLength: 0)
                    Text("站起来才会消失 · 不站一直挤")
                        .font(.system(size: CGFloat(20 * baseScale * min(1.7, 1 + c * 0.14)), weight: .heavy))
                        .foregroundStyle(Color(hex: "#991B1B"))
                        .lineLimit(1)
                }
                .padding(.horizontal, 30)
                .scaleEffect(x: min(1.22, 1 + c * 0.04), y: 1, anchor: .center)
                .frame(height: CGFloat(40 * baseScale * 0.62))

                ZStack {
                    HStack(spacing: CGFloat(letterSpacing)) {
                        ForEach(0..<letters.count, id: \.self) { i in
                            let wobble = sin(t * 7.5 + Double(i) * 0.9)
                            let tilt = sin(t * 5.1 + Double(i) * 1.3) * Double(min(7, c * 2.0))
                            Text(String(letters[i]))
                                .font(.system(size: CGFloat(fontSize), weight: .black, design: .rounded))
                                .italic()
                                .foregroundStyle(Color(hex: "#FF1E2D"))
                                .fixedSize()
                                .rotationEffect(.degrees(tilt))
                                .offset(y: CGFloat(wobble) * CGFloat(min(20, c * 8)))
                        }
                    }
                    .scaleEffect(x: CGFloat(xFit), y: CGFloat(yGrow), anchor: .center)
                    .frame(width: availW - 32, height: min(availH * 0.58, 126 * baseScale * CGFloat(yGrow)), alignment: .center)

                    VStack(spacing: -CGFloat(min(18, c * 8))) {
                        Text(taunt)
                            .font(.system(size: CGFloat(28 * baseScale * min(2.2, 1 + c * 0.2)), weight: .heavy))
                            .foregroundStyle(Color(hex: "#7F1D1D"))
                            .lineLimit(1)
                            .scaleEffect(x: max(0.56, 1 - min(0.4, c * 0.05)), y: 1, anchor: .center)
                        HStack(spacing: CGFloat(max(-14, 12 - c * 9))) {
                            tagPill("🪑 久坐超标", Color(hex: "#F97316"), scaleBoost: CGFloat(baseScale * min(1.5, 1 + c * 0.1)))
                            tagPill("🫀 腰椎求救", Color(hex: "#EC4899"), scaleBoost: CGFloat(baseScale * min(1.5, 1 + c * 0.1)))
                            tagPill("⚡ 立刻起身", Color(hex: "#8B5CF6"), scaleBoost: CGFloat(baseScale * min(1.5, 1 + c * 0.1)))
                            if vm.penaltyPreviewActive {
                                Button("结束预览") { vm.stopPenaltyPreview() }
                                    .font(.system(size: 16, weight: .bold))
                                    .buttonStyle(.borderedProminent)
                                    .tint(Color(hex: "#FF1E2D"))
                            }
                        }
                        .scaleEffect(x: min(1.15, 1 + c * 0.03), y: 1, anchor: .center)
                    }
                    .offset(y: CGFloat(min(availH * 0.26, 58 * baseScale + c * 20)) + CGFloat(pulse * 3))
                }
                .frame(width: availW - 32, height: max(80, availH - 90), alignment: .center)
            }
            .frame(width: availW, height: availH, alignment: .center)
            .scaleEffect(x: sxPulse, y: syPulse, anchor: .center)
        }
    }

    private func tagPill(_ text: String, _ bg: Color, scaleBoost: CGFloat = 1) -> some View {
        Text(text)
            .font(.system(size: 20 * scaleBoost, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 6)
            .background(Capsule().fill(bg))
    }

    private func designCanvas(stage: Int, taunt: String, intensity: Double) -> some View {
        VStack(spacing: 8) {
            HStack {
                Text("惩罚等级 Lv.\(stage)")
                    .font(.system(size: 22, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color(hex: "#FF1E2D")))
                Spacer()
                HStack(spacing: 6) {
                    Circle().fill(Theme.red).frame(width: 10, height: 10)
                    Text(vm.penaltyPreviewActive ? "效果预览 · 一会自动结束" : "AI 摄像头监督中")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundStyle(Color(hex: "#991B1B"))
                }
            }

            Text("WARNING")
                .font(.system(size: 118, weight: .black, design: .rounded))
                .italic()
                .foregroundStyle(Color(hex: "#FF1E2D"))
                .shadow(color: Color.red.opacity(0.25), radius: 10)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(height: 126)

            MarqueeWarningText(height: 32)

            Text(taunt)
                .font(.system(size: 28, weight: .heavy))
                .foregroundStyle(Color(hex: "#7F1D1D"))
                .lineLimit(1)
                .minimumScaleFactor(0.7)

            HStack(spacing: 12) {
                tagPill("🪑 久坐超标", Color(hex: "#F97316"))
                tagPill("🫀 腰椎求救", Color(hex: "#EC4899"))
                tagPill("⚡ 立刻起身", Color(hex: "#8B5CF6"))
                Spacer()
            }

            HStack {
                Text(vm.penaltyPreviewActive ? "预览演示中（真实模式站起来自动消泡）" : "站起来才会消失 · 不站就一直长")
                    .font(.system(size: 20, weight: .heavy))
                    .foregroundStyle(Color(hex: "#7F1D1D"))
                Spacer()
                if vm.penaltyPreviewActive {
                    Button("结束预览") { vm.stopPenaltyPreview() }
                        .font(.system(size: 16, weight: .bold))
                        .buttonStyle(.borderedProminent)
                        .tint(Color(hex: "#FF1E2D"))
                } else {
                    Text("AI 置信 \(Int(vm.ui.evidence * 100))%")
                        .font(.system(size: 17, weight: .heavy, design: .rounded))
                        .foregroundStyle(Theme.green)
                }
            }
        }
        .padding(.horizontal, 28)
        .padding(.vertical, 8)
    }

    private func tagPill(_ text: String, _ bg: Color) -> some View {
        Text(text)
            .font(.system(size: 20, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 14)
            .padding(.vertical, 6)
            .background(Capsule().fill(bg))
    }
}

private struct HazardStripeBar: View {
    let t: TimeInterval
    var body: some View {
        GeometryReader { geo in
            let stripeW: CGFloat = 22
            Canvas { ctx, size in
                ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Color(hex: "#FFD60A")))
                let offset = CGFloat(t.truncatingRemainder(dividingBy: Double(stripeW * 2))) - stripeW * 2
                var x = offset - stripeW * 4
                while x < size.width + stripeW * 4 {
                    var p = Path()
                    p.move(to: CGPoint(x: x, y: 0))
                    p.addLine(to: CGPoint(x: x + stripeW, y: 0))
                    p.addLine(to: CGPoint(x: x + stripeW - 14, y: size.height))
                    p.addLine(to: CGPoint(x: x - 14, y: size.height))
                    p.closeSubpath()
                    ctx.fill(p, with: .color(Color(hex: "#FF1E2D")))
                    x += stripeW * 2
                }
            }
        }
        .allowsHitTesting(false)
    }
}

private struct MarqueeWarningText: View {
    let height: CGFloat
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            GeometryReader { geo in
                let text = "WARNING  ·  WARNING  ·  WARNING  ·  "
                let unitWidth: CGFloat = 620
                let shift = CGFloat((t * 110).truncatingRemainder(dividingBy: Double(unitWidth)))
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: 7).fill(Color(hex: "#FF1E2D"))
                    HStack(spacing: 0) {
                        ForEach(0..<16, id: \.self) { _ in
                            Text(text)
                                .font(.system(size: 23, weight: .black, design: .rounded))
                                .foregroundStyle(.white)
                                .fixedSize()
                        }
                    }
                    .offset(x: -shift)
                }
                .frame(width: geo.size.width, height: height)
                .clipped()
            }
        }
        .frame(height: height)
        .allowsHitTesting(false)
    }
}


