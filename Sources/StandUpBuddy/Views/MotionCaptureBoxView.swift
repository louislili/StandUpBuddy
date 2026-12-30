import SwiftUI
import StandUpCore

/// 顶部长方形动捕框：实时摄像头画面 + 每个识别到的人各自的骨骼连线、关节点与位置标签
/// 坐标映射严格对应 previewLayer.videoGravity = .resizeAspectFill 与镜像预览
struct MotionCaptureBoxView: View {
    @EnvironmentObject var vm: StandUpViewModel
    var height: CGFloat = 210

    private var accentGradient: LinearGradient {
        vm.ui.phaseKind == .standing ? Theme.greenGradient : Theme.heroGradient
    }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // 实时视频底
            CameraPreviewView(session: vm.camera.session, fill: true)
                .opacity(vm.camera.isRunning ? 1 : 0.2)
                .background(
                    LinearGradient(colors: [Color(hex: "#1E1B4B"), Color(hex: "#111827")], startPoint: .topLeading, endPoint: .bottomTrailing)
                )

            // 骨骼动捕叠加层（所有人的骨骼都画出来）
            GeometryReader { geo in
                skeletonOverlay(size: geo.size)
            }

            // 左上角标签
            HStack(spacing: 5) {
                Circle()
                    .fill(vm.camera.isRunning ? Theme.green : Theme.yellow)
                    .frame(width: 6, height: 6)
                Text(vm.camera.isRunning ? "实时动捕" : "摄像头未开")
                    .font(.system(size: 10.5, weight: .heavy))
                    .foregroundStyle(.white)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(.black.opacity(0.55)))
            .padding(10)

            // 右上角人数标签
            HStack(spacing: 4) {
                Text("👤 \(detectedCount) 人")
                    .font(.system(size: 10.5, weight: .heavy, design: .rounded))
                    .foregroundStyle(Theme.cyan)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .background(Capsule().fill(.black.opacity(0.55)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .padding(10)

            // 底部提示条
            Text(vm.camera.isRunning ? "站在画面中间～头顶标签就是你的位置" : "摄像头开启后在这里看你的骨骼动捕")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(.white.opacity(0.86))
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .background(Capsule().fill(.black.opacity(0.5)))
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity)
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .strokeBorder(accentGradient, lineWidth: 2.2)
        )
        .shadow(color: Theme.purple.opacity(0.28), radius: 12, y: 4)
    }

    private var detectedCount: Int {
        let n = max(vm.ui.peopleBadges.count, vm.camera.latestTracks.count)
        return max(1, n)
    }

    @ViewBuilder
    private func skeletonOverlay(size: CGSize) -> some View {
        let tracks = vm.camera.latestTracks
        Canvas { context, _ in
            var drawList: [(color: Color, label: String?, pts: [JointKey: CGPoint])] = []
            if !tracks.isEmpty {
                let badges = Dictionary(uniqueKeysWithValues: vm.ui.peopleBadges.map { ($0.id, $0) })
                let sortedIDs = tracks.keys.sorted { a, b in
                    (tracks[a]?.shoulderMid?.x ?? 0) < (tracks[b]?.shoulderMid?.x ?? 0)
                }
                for (idx, tid) in sortedIDs.enumerated() {
                    guard let sample = tracks[tid] else { continue }
                    let badge = badges[tid]
                    let color = badge.map { Color(hex: $0.colorHex) } ?? Color(hex: GroupStandCoordinator.palette[idx % GroupStandCoordinator.palette.count])
                    let label = badge?.label ?? (tracks.count == 1 ? nil : "\(idx + 1)")
                    drawList.append((color, label, sample.points))
                }
            } else if !vm.ui.points.isEmpty {
                drawList.append((Theme.cyan, nil, vm.ui.points))
            }

            let videoAspect = vm.camera.videoAspect > 0.1 ? vm.camera.videoAspect : (16.0 / 9.0)
            let drawW = max(size.width, size.height * videoAspect)
            let drawH = drawW / videoAspect
            let offX = (drawW - size.width) / 2
            let offY = (drawH - size.height) / 2

            func mapPt(_ p: CGPoint) -> CGPoint {
                CGPoint(x: Double(p.x) * drawW - offX, y: (1 - Double(p.y)) * drawH - offY)
            }

            for item in drawList {
                let pts = item.pts
                // 骨架线：外圈深色描边 + 内层高亮色，保证亮衣服/暗衣服上都清楚
                var path = Path()
                for (a, b) in JointKey.skeletonEdges {
                    if let pa = pts[a], let pb = pts[b] {
                        path.move(to: mapPt(pa))
                        path.addLine(to: mapPt(pb))
                    }
                }
                context.stroke(path, with: .color(.black.opacity(0.55)), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
                context.stroke(path, with: .color(item.color), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))

                // 关节圆点
                for (_, p) in pts where p.x != 0 || p.y != 0 {
                    let mp = mapPt(p)
                    let rect = CGRect(x: mp.x - 4, y: mp.y - 4, width: 8, height: 8)
                    context.fill(Path(ellipseIn: rect), with: .color(.white))
                    context.stroke(Path(ellipseIn: rect), with: .color(item.color), lineWidth: 2)
                }

                // 头顶圆圈 + 标签（如「左位」「右位」）
                let headAnchor = pts[.nose] ?? pts[.neck]
                if let head = headAnchor {
                    let mh = mapPt(head)
                    let hr: CGFloat = 13
                    let hrect = CGRect(x: mh.x - hr, y: mh.y - hr - 6, width: hr * 2, height: hr * 2)
                    context.stroke(Path(ellipseIn: hrect), with: .color(item.color), lineWidth: 2.5)
                    if let label = item.label {
                        let labelPos = CGPoint(x: mh.x, y: max(14, mh.y - hr - 22))
                        let boxRect = CGRect(x: labelPos.x - 22, y: labelPos.y - 10, width: 44, height: 20)
                        context.fill(Path(roundedRect: boxRect, cornerRadius: 10), with: .color(item.color.opacity(0.9)))
                        context.draw(
                            Text(label).font(.system(size: 11, weight: .heavy)).foregroundColor(.white),
                            at: labelPos
                        )
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}
