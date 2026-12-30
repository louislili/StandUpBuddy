import SwiftUI

/// 结算放礼花时的「围观群众鼓掌 + 哇哇欢呼」弹幕氛围层：
/// 从卡片两侧与底部不断冒出 👏👏、「哇哇哇！」「牛哇！」，配合真实人群欢呼鼓掌音效
struct CrowdHypeOverlay: View {
    private struct Item {
        let text: String
        let isEmoji: Bool
        let side: Int          // 0 左, 1 右, 2 中下
        let xJitter: Double
        let birth: Double      // 出现的秒数（0 ~ 7.5s 错峰冒泡）
        let life: Double
        let colorIndex: Int
    }

    private let items: [Item] = {
        let words = ["哇哇哇！", "牛哇！！", "哇塞！", "太强了！", "好耶！！", "太牛了！", "鼓掌！！", "哇哇～", "厉害炸！"]
        let emojis = ["👏", "👏👏", "🙌", "🎉", "🔥", "🤩", "😍", "🙌"]
        var arr: [Item] = []
        for i in 0..<34 {
            let isEmoji = i % 3 != 0
            let text = isEmoji ? emojis[(i * 5) % emojis.count] : words[(i * 7) % words.count]
            let side = i % 3 == 0 ? 2 : (i % 2 == 0 ? 0 : 1)
            let birth = 0.15 + Double(i) * 0.21   // 一直冒到 ~7.3 秒
            arr.append(Item(
                text: text,
                isEmoji: isEmoji,
                side: side,
                xJitter: Double(((i * 37) % 100)) / 100.0,
                birth: birth,
                life: 1.65 + Double(i % 5) * 0.12,
                colorIndex: i % 5
            ))
        }
        return arr
    }()

    private let bubbleColors: [Color] = [
        Color(hex: "#FDE047"), Color(hex: "#F9A8D4"), Color(hex: "#67E8F9"),
        Color(hex: "#86EFAC"), Color(hex: "#DDD6FE")
    ]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            GeometryReader { geo in
                // 用卡片挂载时间做相对时钟
                let t = timeline.date.timeIntervalSinceReferenceDate - mountDate
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    let local = t - item.birth
                    if local >= 0 && local <= item.life {
                        bubble(item, progress: local / item.life, size: geo.size)
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear { }
    }

    @State private var mountDate: Double = Date.timeIntervalSinceReferenceDate

    private func bubble(_ item: Item, progress: CGFloat, size: CGSize) -> some View {
        // 淡入淡出曲线
        let opacity: Double = progress < 0.15 ? Double(progress / 0.15) : max(0, Double((1.0 - progress) / 0.85))
        let popScale: CGFloat = progress < 0.12 ? CGFloat(0.4 + 0.6 * (progress / 0.12)) : (1.0 + 0.08 * sin(progress * 12))

        // 分布在卡片两侧外缘与下缘，绝不挡住正中央的段位与分数
        let xPos: CGFloat
        switch item.side {
        case 0:
            xPos = size.width * (0.03 + 0.11 * item.xJitter)
        case 1:
            xPos = size.width * (0.86 + 0.11 * item.xJitter)
        default:
            xPos = size.width * (0.24 + 0.52 * item.xJitter)
        }
        let baseY: CGFloat = item.side == 2 ? size.height * 0.92 : size.height * (0.86 - CGFloat(item.xJitter) * 0.45)
        let yPos = baseY - progress * 95

        return Group {
            if item.isEmoji {
                Text(item.text)
                    .font(.system(size: 22))
            } else {
                Text(item.text)
                    .font(.system(size: 12.5, weight: .black, design: .rounded))
                    .foregroundStyle(Color(hex: "#18152E"))
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(Capsule().fill(bubbleColors[item.colorIndex]).shadow(color: bubbleColors[item.colorIndex].opacity(0.5), radius: 8))
            }
        }
        .scaleEffect(popScale)
        .opacity(opacity)
        .rotationEffect(.degrees((item.side == 0 ? -8 : 8) * sin(Double(progress) * 6)))
        .position(x: xPos, y: yPos)
    }
}
