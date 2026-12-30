import SwiftUI

/// 站立时卡片内部持续上升的能量火花场（只画在卡片背景层，不抢字、不吃鼠标事件）
/// 强度 intensity: 0 = 未在站（安静透明），0.3 -> 1.0 随站立秒数越来越密、越亮、越快
struct StandingEnergyFieldView: View {
    var intensity: Double
    private let palette: [Color] = [Theme.cyan, Theme.green, Theme.yellow, Theme.pink, Theme.purple]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            Canvas { ctx, size in
                let t = timeline.date.timeIntervalSince1970
                let strength = min(1.0, max(0.0, intensity))
                guard strength > 0.02 else { return }

                let count = Int(14 + strength * 22)   // 14 -> 36 颗粒子
                for i in 0..<count {
                    let seed = Double((i * 73 + 19) % 97) / 97.0
                    let speed = 0.20 + 0.30 * strength + 0.08 * Double((i * 31) % 7) / 7.0
                    let phase = (t * speed + seed * 7.13).truncatingRemainder(dividingBy: 1.0)
                    let x = size.width * (0.06 + 0.88 * ((seed * 13.7 + 0.1 * sin(t + Double(i))) .truncatingRemainder(dividingBy: 1.0) + 1).truncatingRemainder(dividingBy: 1.0))
                    let y = size.height * (1.04 - 1.08 * phase)
                    // 尾部上下轻微摆动，像火苗升腾
                    let sway = sin(t * 2.2 + Double(i) * 1.7) * (8 + 8 * strength)
                    let r = 1.6 + 2.2 * strength * (0.5 + 0.5 * sin(t * 4 + Double(i)))
                    let fade = sin(.pi * phase)   // 底部淡入、顶部淡出
                    let color = palette[i % palette.count].opacity(fade * (0.25 + 0.55 * strength))

                    let rect = CGRect(x: x + sway - r, y: y - r, width: r * 2, height: r * 2)
                    ctx.fill(Path(ellipseIn: rect), with: .color(color))

                    // 亮芯
                    let inner = CGRect(x: x + sway - r * 0.4, y: y - r * 0.4, width: r * 0.8, height: r * 0.8)
                    ctx.fill(Path(ellipseIn: inner), with: .color(Color.white.opacity(fade * 0.45 * strength)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}
