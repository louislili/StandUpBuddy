import SwiftUI

/// 多波次礼花层：收到 confettiVolley = 1 / 2 / 3 时分别发射不同炮阵，绝不一次全放完
struct ConfettiView: View {
    @EnvironmentObject var vm: StandUpViewModel
    @State private var bursts: [BurstModel] = []

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0)) { _ in
            Canvas { ctx, size in
                let now = ProcessInfo.processInfo.systemUptime
                for burst in bursts {
                    drawBurst(ctx: ctx, size: size, burst: burst, now: now)
                }
            }
        }
        .allowsHitTesting(false)
        .onAppear {
            syncVolley()
        }
        .onChange(of: vm.confettiVolley) { _, v in
            if v > 0 { spawn(volley: v) }
        }
        .onChange(of: vm.confettiVisible) { _, show in
            if !show { bursts.removeAll() }
        }
    }

    private func syncVolley() {
        if vm.confettiVolley > 0 { spawn(volley: vm.confettiVolley) }
    }

    private func spawn(volley: Int) {
        let now = ProcessInfo.processInfo.systemUptime
        bursts.removeAll { now - $0.bornAt > 9.2 }
        bursts.append(BurstModel(bornAt: now, volley: volley, pieces: makePieces(volley: volley)))
    }

    private func makePieces(volley: Int) -> [ConfettiPiece] {
        let grade = vm.ui.score?.grade ?? .s3
        switch volley {
        case 1:
            // 第 1 波：段位刚砸出来立刻双底角轰出！数量按段位给足
            let n: Int = switch grade {
            case .s3: 280
            case .s2: 230
            case .s1: 190
            case .a: 145
            case .b: 80
            case .c: 50
            }
            return salvo(count: n, origins: [0.03, 0.97], spreadX: 220, outX: true, vyRange: (860, 1300), lifeRange: (3.4, 5.2), starBias: 4)
        case 2:
            // 第 2 波：四门交叉齐射（所有段位都有）
            let n: Int = switch grade {
            case .s3: 300
            case .s2: 220
            case .s1: 185
            case .a: 155
            case .b: 70
            case .c: 45
            }
            return salvo(count: n, origins: [0.10, 0.34, 0.66, 0.90], spreadX: 260, outX: false, vyRange: (960, 1420), lifeRange: (3.6, 5.4), starBias: grade == .a ? 4 : 5)
        case 3:
            // 第 3 波（1S 及以上）：五门齐发
            let n: Int = switch grade {
            case .s3: 380
            case .s2: 300
            default: 245
            }
            return salvo(count: n, origins: [0.06, 0.28, 0.50, 0.72, 0.94], spreadX: 300, outX: false, vyRange: (1000, 1520), lifeRange: (3.8, 5.6), starBias: 3)
        case 4:
            // 第 4 波（2S 及以上）：大星光交叉炮
            let n: Int = grade == .s3 ? 340 : 330
            return salvo(count: n, origins: [0.04, 0.24, 0.50, 0.76, 0.96], spreadX: 360, outX: false, vyRange: (1040, 1560), lifeRange: (4.0, 5.8), starBias: 4)
        case 5:
            // 第 5 波（3S 专属）：七门底炮超大规模齐射，场面直接拉满
            return salvo(count: 500, origins: [0.04, 0.19, 0.34, 0.50, 0.66, 0.81, 0.96], spreadX: 420, outX: false, vyRange: (1100, 1640), lifeRange: (4.2, 6.0), starBias: 3)
        case 6:
            // 第 6 波（3S 专属）：一半大炮斜轰 + 一半满天金色星星瀑布从顶上洒下
            var arr = salvo(count: 280, origins: [0.02, 0.16, 0.84, 0.98], spreadX: 300, outX: true, vyRange: (1180, 1620), lifeRange: (4.0, 6.0), starBias: 2)
            var rng = SystemRandomNumberGenerator()
            for i in 0..<320 {
                let isStar = i % 3 == 0
                let pickColor = isStar ? (i % 2 == 0 ? 2 : 8) : (i % 9)
                let pickShape = isStar ? 3 : (i % 3 == 1 ? 1 : 0)
                arr.append(ConfettiPiece(
                    originXRatio: CGFloat(Double.random(in: 0.0...1.0, using: &rng)),
                    originYRatio: -0.05,
                    vx: CGFloat(Double.random(in: -90...90, using: &rng)),
                    vy: CGFloat(Double.random(in: 40...190, using: &rng)),
                    launchAt: Double.random(in: 0...0.85, using: &rng),
                    lifetime: Double.random(in: 4.2...6.2, using: &rng),
                    width: CGFloat(Double.random(in: 9...16, using: &rng)),
                    height: CGFloat(Double.random(in: 6...11, using: &rng)),
                    colorIndex: pickColor,
                    shape: pickShape,
                    spinSpeed: Double.random(in: -9...9, using: &rng),
                    tumbleSpeed: Double.random(in: 5...13, using: &rng),
                    flutterPhase: Double.random(in: 0...(2 * Double.pi), using: &rng),
                    flutterAmp: CGFloat(Double.random(in: 22...52, using: &rng)),
                    flashOrigin: false
                ))
            }
            return arr
        default:
            // 第 7 波（3S 终极大压轴）：七门高空礼花满堂彩，全屏纸雨炸透，停留期一直飘
            return salvo(count: 520, origins: [0.03, 0.16, 0.32, 0.50, 0.68, 0.84, 0.97], spreadX: 480, outX: false, vyRange: (1180, 1780), lifeRange: (4.8, 7.0), starBias: 4, sizeScale: 1.15)
        }
    }

    private func salvo(
        count: Int,
        origins: [Double],
        spreadX: Double,
        outX: Bool,
        vyRange: (Double, Double),
        lifeRange: (Double, Double),
        starBias: Int,
        sizeScale: Double = 1.0
    ) -> [ConfettiPiece] {
        var rng = SystemRandomNumberGenerator()
        func rand(_ lo: Double, _ hi: Double) -> Double { Double.random(in: lo...hi, using: &rng) }
        var arr: [ConfettiPiece] = []
        for i in 0..<count {
            let idx = i % origins.count
            let ox = origins[idx]
            var dir: Double = ox < 0.5 ? 1 : (ox > 0.5 ? -1 : (i % 2 == 0 ? 1 : -1))
            if outX { dir = ox < 0.5 ? 1 : -1 }
            let vx = rand(spreadX * 0.35, spreadX) * dir
            let shape: Int = (starBias > 0 && i % starBias == 0) ? 3 : (i % 3 == 0 ? 1 : (i % 4 == 0 ? 2 : 0))
            let colorIndex = shape == 3 ? (i % 2 == 0 ? 8 : 2) : i % 9
            arr.append(ConfettiPiece(
                originXRatio: ox, originYRatio: 1.03,
                vx: CGFloat(vx),
                vy: CGFloat(-rand(vyRange.0, vyRange.1)),
                launchAt: rand(0, 0.24),
                lifetime: rand(lifeRange.0, lifeRange.1),
                width: CGFloat(rand(8, 15)) * sizeScale,
                height: CGFloat(rand(5, 11)) * sizeScale,
                colorIndex: colorIndex,
                shape: shape,
                spinSpeed: rand(5, 14) * (dir > 0 ? 1 : -1),
                tumbleSpeed: rand(6, 16),
                flutterPhase: rand(0, .pi * 2),
                flutterAmp: CGFloat(rand(14, 38)),
                flashOrigin: true
            ))
        }
        return arr
    }

    private func drawBurst(ctx: GraphicsContext, size: CGSize, burst: BurstModel, now: TimeInterval) {
        let bt = now - burst.bornAt
        guard bt >= 0, bt < 9.0 else { return }
        let context = ctx

        for p in burst.pieces {
            let lt = bt - p.launchAt
            guard lt >= 0 else { continue }

            // 炮口冲击闪光（前 0.2 秒）
            if p.flashOrigin && lt < 0.22 {
                let fp = lt / 0.22
                let fx = size.width * p.originXRatio
                let fy = size.height * p.originYRatio
                var ring = Path()
                ring.addEllipse(in: CGRect(x: fx - 50 * fp, y: fy - 50 * fp, width: 100 * fp, height: 100 * fp))
                context.stroke(ring, with: .color(Color.white.opacity((1 - fp) * 0.55)), lineWidth: 6 * (1 - fp))
            }

            guard lt <= p.lifetime else { continue }
            let lifeP = lt / p.lifetime
            let fade: Double = lifeP > 0.78 ? max(0, 1 - (lifeP - 0.78) / 0.22) : 1
            guard fade > 0.01 else { continue }

            let gravity: CGFloat = 480
            let drag: CGFloat = CGFloat(pow(0.72, lt))
            let travel = (1 - drag) / 0.31
            let x = size.width * p.originXRatio + p.vx * travel + CGFloat(sin(lt * 5.5 + p.flutterPhase)) * p.flutterAmp
            let y = size.height * p.originYRatio + p.vy * travel + 0.5 * gravity * CGFloat(lt * lt)

            guard x > -40, x < size.width + 40, y < size.height + 60 else { continue }

            context.drawLayer { layer in
                layer.translateBy(x: x, y: y)
                layer.rotate(by: Angle(radians: lt * p.spinSpeed))
                layer.scaleBy(x: 1, y: max(CGFloat(0.2), abs(CGFloat(cos(lt * p.tumbleSpeed)))))
                layer.opacity = fade

                let color = colors[p.colorIndex]
                let rect = CGRect(x: -p.width / 2, y: -p.height / 2, width: p.width, height: p.height)
                switch p.shape {
                case 1:
                    layer.fill(Path(ellipseIn: rect), with: .color(color))
                case 2:
                    layer.fill(Path(roundedRect: CGRect(x: -p.width * 0.35, y: -p.height * 1.7, width: p.width * 0.7, height: p.height * 3.4), cornerRadius: 2), with: .color(color))
                case 3:
                    layer.fill(starPath(center: .zero, outer: p.width * 0.85, inner: p.width * 0.38), with: .color(color))
                default:
                    layer.fill(Path(roundedRect: rect, cornerRadius: 1.5), with: .color(color))
                }
            }
        }
    }

    private var colors: [Color] {
        [
            Color(hex: "#FF2D55"), Color(hex: "#FF9500"), Color(hex: "#FFCC00"),
            Color(hex: "#34C759"), Color(hex: "#00C7BE"), Color(hex: "#32ADE6"),
            Color(hex: "#5856D6"), Color(hex: "#AF52DE"), Color(hex: "#FFE066")
        ]
    }

    private func starPath(center: CGPoint, outer: CGFloat, inner: CGFloat) -> Path {
        var path = Path()
        for i in 0..<10 {
            let r = i % 2 == 0 ? outer : inner
            let angle = Double(i) * .pi / 5 - .pi / 2
            let pt = CGPoint(x: center.x + CGFloat(cos(angle)) * r, y: center.y + CGFloat(sin(angle)) * r)
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}

private struct BurstModel: Identifiable {
    let id = UUID()
    let bornAt: TimeInterval
    let volley: Int
    let pieces: [ConfettiPiece]
}

private struct ConfettiPiece {
    var originXRatio: CGFloat
    var originYRatio: CGFloat
    var vx: CGFloat
    var vy: CGFloat
    var launchAt: Double
    var lifetime: Double
    var width: CGFloat
    var height: CGFloat
    var colorIndex: Int
    var shape: Int
    var spinSpeed: Double
    var tumbleSpeed: Double
    var flutterPhase: Double
    var flutterAmp: CGFloat
    var flashOrigin: Bool
}
