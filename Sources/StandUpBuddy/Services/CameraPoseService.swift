import Foundation
import AVFoundation
import CoreImage
import Vision
import SwiftUI
import AppKit
import StandUpCore

final class CameraPoseService: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()

    @Published private(set) var isRunning = false
    @Published private(set) var permissionStatus: AVAuthorizationStatus = .notDetermined
    @Published private(set) var cameraError: String?
    @Published private(set) var latestSample: PoseSample?
    @Published private(set) var latestTracks: [Int: PoseSample] = [:]
    @Published private(set) var videoAspect: CGFloat = 4.0 / 3.0
    /// 在场检测结果：画面里有几个人（只在 probeOnly 模式下更新）
    @Published var presenceCount: Int = 0
    /// true = 只做「有没有人」的检测，不跑骨架；用于到点触发前的静默探测
    var probeOnly = false
    /// 探测期间已处理多少帧（判断摄像头到底出没出画面）
    private(set) var probeFrameCount = 0
    /// 最近一次「确定画面里有人」的时间（人脸 / 上半身 / 骨架 任一命中即刷新），systemUptime 时钟
    /// 普通属性，不走 @Published，避免高频触发界面重绘
    private(set) var lastHumanSignalAt: TimeInterval = -1000
    /// 人体信号计数（每检出一次有人 +1），供主循环增量同步给状态机
    private(set) var humanSignalCounter: Int = 0

    /// 最近 window 秒内是否确认过有人在镜头前
    func isHumanPresent(within window: TimeInterval, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        lastHumanSignalAt > 0 && (now - lastHumanSignalAt) <= window
    }

    /// 每次推理完成回调（约 12fps），无人时也会回调以驱动超时逻辑
    var onPoseSample: ((PoseSample?) -> Void)?

    private let output = AVCaptureVideoDataOutput()
    private let captureQueue = DispatchQueue(label: "com.jiawei.standup.camera.session")
    private let visionQueue = DispatchQueue(label: "com.jiawei.standup.camera.vision", qos: .userInitiated)
    private let request2D = VNDetectHumanBodyPoseRequest()
    private let personRectRequest = VNDetectHumanRectanglesRequest()
    private var configured = false
    private var loggedFrameSize = false
    private var inFlight = false
    private var lastVisionTimestamp: TimeInterval = 0
    private var visionOrientation: CGImagePropertyOrientation = .up
    private var orientationLocked = false
    private var probeFrames = 0
    private var missedLockedFrames = 0
    private var lastTargetCenterX: CGFloat?
    private struct TrackNode { var id: Int; var x: Double; var y: Double; var lastSeen: TimeInterval }
    private var trackNodes: [TrackNode] = []
    private var nextTrackID = 1
    private var dumpDiagCounter = 0

    var debugLogPath: String?
    private let debugFileQueue = DispatchQueue(label: "com.jiawei.standup.debuglog")

    private func writeDebug(_ text: String) {
        guard let path = debugLogPath else { return }
        debugFileQueue.async {
            let line = "\(String(format: "%.2f", ProcessInfo.processInfo.systemUptime)) \(text)\n"
            guard let data = line.data(using: .utf8) else { return }
            if !FileManager.default.fileExists(atPath: path) {
                FileManager.default.createFile(atPath: path, contents: data)
            } else if let fh = FileHandle(forWritingAtPath: path) {
                _ = try? fh.seekToEnd()
                _ = try? fh.write(contentsOf: data)
                try? fh.close()
            }
        }
    }

    override init() {
        super.init()
        permissionStatus = AVCaptureDevice.authorizationStatus(for: .video)
    }

    func refreshPermissionStatus() {
        DispatchQueue.main.async {
            self.permissionStatus = AVCaptureDevice.authorizationStatus(for: .video)
        }
    }

    func start() {
        probeFrameCount = 0
        refreshPermissionStatus()
        let status = AVCaptureDevice.authorizationStatus(for: .video)
        switch status {
        case .authorized:
            startCapture()
        case .notDetermined:
            DispatchQueue.main.async { self.cameraError = nil }
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                guard let self else { return }
                DispatchQueue.main.async {
                    self.permissionStatus = granted ? .authorized : .denied
                    if granted {
                        self.startCapture()
                    } else {
                        self.cameraError = "摄像头权限未授权，AI 无法监督站立"
                    }
                }
            }
        case .denied, .restricted:
            DispatchQueue.main.async {
                self.permissionStatus = status
                self.cameraError = "摄像头权限未开启，请在系统设置里允许「站起来」使用摄像头"
            }
        @unknown default:
            DispatchQueue.main.async { self.cameraError = "未知的摄像头权限状态" }
        }
    }

    private func configureSessionIfNeeded() {
        guard !configured else { return }
        session.beginConfiguration()

        let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front)
            ?? AVCaptureDevice.default(for: .video)
        guard let device, let input = try? AVCaptureDeviceInput(device: device), session.canAddInput(input) else {
            session.commitConfiguration()
            DispatchQueue.main.async { self.cameraError = "没有找到可用的内置摄像头" }
            return
        }
        session.addInput(input)

        // 关键：以前用 .medium（640×480，4:3）会把 16:9 传感器的左右两边裁掉，横向只用约 75%。
        // 现在直接上这颗镜头能给的最高 16:9 宽画幅（1920×1080 / 1280×720），横向视野拉满，
        // 人站得更开也能进画面，远处的人也因为像素更多而更容易被追踪。
        var chosenInfo = "medium(4:3)"
        if session.canSetSessionPreset(.hd1920x1080) {
            session.sessionPreset = .hd1920x1080
            chosenInfo = "1920x1080(16:9)"
        } else if session.canSetSessionPreset(.hd1280x720) {
            session.sessionPreset = .hd1280x720
            chosenInfo = "1280x720(16:9)"
        } else if session.canSetSessionPreset(.high) {
            session.sessionPreset = .high
            chosenInfo = "high"
        } else {
            session.sessionPreset = .medium
        }
        writeDebug("CAM preset=\(chosenInfo)")

        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: captureQueue)
        if session.canAddOutput(output) {
            session.addOutput(output)
        }
        session.commitConfiguration()
        configured = true
    }

    private func startCapture() {
        captureQueue.async {
            self.configureSessionIfNeeded()
            guard self.configured else { return }
            if !self.session.isRunning {
                self.session.startRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = self.session.isRunning
                self.cameraError = self.session.isRunning ? nil : "摄像头启动失败"
            }
        }
    }

    func stop() {
        captureQueue.async {
            if self.session.isRunning {
                self.session.stopRunning()
            }
            DispatchQueue.main.async {
                self.isRunning = false
            }
        }
    }

    func openCameraSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Camera") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - 2D 人体姿态识别（纯本地、不录像不保存）

    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard !inFlight else { return }
        let now = ProcessInfo.processInfo.systemUptime
        guard now - lastVisionTimestamp >= 0.08 else { return }
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        inFlight = true
        lastVisionTimestamp = now
        let aspect = CGFloat(CVPixelBufferGetWidth(pixelBuffer)) / CGFloat(max(1, CVPixelBufferGetHeight(pixelBuffer)))
        if !loggedFrameSize {
            loggedFrameSize = true
            writeDebug(String(format: "CAM frame %dx%d aspect=%.3f", CVPixelBufferGetWidth(pixelBuffer), CVPixelBufferGetHeight(pixelBuffer), Double(aspect)))
        }

        visionQueue.async { [weak self] in
            guard let self else { return }
            defer { self.inFlight = false }

            // Mac 内置摄像头输出固定为横平竖直的原生横屏帧：直接 .up 交给 Vision，再把 x 水平翻转到镜像预览坐标。
            // 不做方向猜测、不做预热等待，第一帧就能检出骨架。
            self.visionOrientation = .upMirrored
            let orientation = self.visionOrientation
            let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: orientation, options: [:])

            // 静默在场检测：只回答「画面里有没有人」，不跑骨架、不推任何画面
            if self.probeOnly {
                // 近距半身/露脸/低头：人脸 + 上半身矩形 + 骨架三路并行，任一命中就算「有人」
                let faceReq = VNDetectFaceRectanglesRequest()
                let rects = VNDetectHumanRectanglesRequest()
                rects.upperBodyOnly = true
                let poseReq = VNDetectHumanBodyPoseRequest()
                var faces = 0
                var upper = 0
                var bodies = 0
                if (try? handler.perform([faceReq, rects, poseReq])) != nil {
                    faces = (faceReq.results ?? []).count
                    upper = (rects.results ?? []).count
                    bodies = (poseReq.results ?? []).count
                }
                let found = max(faces, max(upper, bodies))
                if found > 0 {
                    self.lastHumanSignalAt = now
                    self.humanSignalCounter &+= 1
                }
                self.writeDebug("PROBE persons=\(found) upper=\(upper) body=\(bodies) frames=\(self.probeFrameCount + 1)")
                DispatchQueue.main.async {
                    self.probeFrameCount += 1
                    self.presenceCount = max(self.presenceCount, found)
                }
                return
            }

            let req = VNDetectHumanBodyPoseRequest()
            var sample: PoseSample? = nil
            var obsInfo = ""
            var tracked: [Int: PoseSample] = [:]
            do {
                let faceReq = VNDetectFaceRectanglesRequest()
                let upperReq = VNDetectHumanRectanglesRequest()
                upperReq.upperBodyOnly = true
                try handler.perform([req, faceReq, upperReq])
                let obsList = req.results ?? []
                let humanHits = max(faceReq.results?.count ?? 0, max(upperReq.results?.count ?? 0, obsList.count))
                if humanHits > 0 {
                    self.lastHumanSignalAt = now
                    self.humanSignalCounter &+= 1
                }
                sample = self.pickMainSubject(obsList, timestamp: now)
                tracked = self.trackAllSubjects(obsList, timestamp: now)
                if let first = obsList.first, let all = try? first.recognizedPoints(.all) {
                    let ls = all[.leftShoulder]
                    let rs = all[.rightShoulder]
                    let nk = all[.neck]
                    obsInfo = String(format: " tr=%d ls=%.2f(%.2f,%.2f) rs=%.2f(%.2f,%.2f) nk=%.2f(%.2f,%.2f)",
                        tracked.count, ls?.confidence ?? 0, ls?.location.x ?? -1, ls?.location.y ?? -1,
                        rs?.confidence ?? 0, rs?.location.x ?? -1, rs?.location.y ?? -1,
                        nk?.confidence ?? 0, nk?.location.x ?? -1, nk?.location.y ?? -1)
                } else {
                    obsInfo = String(format: " tr=%d", tracked.count)
                }
            } catch {
                sample = nil
                obsInfo = " err=\(error.localizedDescription)"
            }
            let sy = sample?.shoulderMid.map { Double($0.y) } ?? -1
            let sw = sample?.shoulderWidth ?? -1
            self.writeDebug(String(format: "2D o=%d pts=%d sy=%.3f sw=%.3f%@", orientation.rawValue, sample?.points.count ?? 0, sy, sw, obsInfo))

            DispatchQueue.main.async {
                self.videoAspect = aspect
                self.latestSample = sample
                self.latestTracks = tracked
                self.onPoseSample?(sample)
            }
        }
    }

    func resetTrackers() {
        visionQueue.async {
            self.trackNodes = []
            self.nextTrackID = 1
            self.lastTargetCenterX = nil
        }
        DispatchQueue.main.async { self.latestTracks = [:] }
    }

    /// 多目标稳定跟踪：按肩中点最近邻匹配保持 ID 稳定（支持最多 8 个跟踪节点）
    private func trackAllSubjects(_ observations: [VNHumanBodyPoseObservation], timestamp: TimeInterval) -> [Int: PoseSample] {
        let samples = observations.compactMap { makeSample2D($0, timestamp: timestamp) }
        trackNodes = trackNodes.filter { timestamp - $0.lastSeen <= 2.2 }
        var pairs: [(dist: Double, nodeIdx: Int, sampleIdx: Int)] = []
        for (ni, node) in trackNodes.enumerated() {
            for (si, sample) in samples.enumerated() {
                guard let mid = sample.shoulderMid else { continue }
                let d = hypot(Double(mid.x) - node.x, (Double(mid.y) - node.y) * 1.3)
                if d < 0.28 { pairs.append((d, ni, si)) }
            }
        }
        pairs.sort { $0.dist < $1.dist }
        var usedNodes = Set<Int>()
        var usedSamples = Set<Int>()
        var matchedNodeSamples: [(nodeIdx: Int, trackID: Int, sample: PoseSample)] = []
        for pair in pairs {
            if usedNodes.contains(pair.nodeIdx) || usedSamples.contains(pair.sampleIdx) { continue }
            guard trackNodes.indices.contains(pair.nodeIdx), samples.indices.contains(pair.sampleIdx) else { continue }
            usedNodes.insert(pair.nodeIdx)
            usedSamples.insert(pair.sampleIdx)
            matchedNodeSamples.append((pair.nodeIdx, trackNodes[pair.nodeIdx].id, samples[pair.sampleIdx]))
        }
        var result: [Int: PoseSample] = [:]
        for item in matchedNodeSamples {
            guard trackNodes.indices.contains(item.nodeIdx) else { continue }
            if let mid = item.sample.shoulderMid {
                trackNodes[item.nodeIdx].x = trackNodes[item.nodeIdx].x * 0.4 + Double(mid.x) * 0.6
                trackNodes[item.nodeIdx].y = trackNodes[item.nodeIdx].y * 0.4 + Double(mid.y) * 0.6
            }
            trackNodes[item.nodeIdx].lastSeen = timestamp
            result[item.trackID] = item.sample
        }
        for (si, sample) in samples.enumerated() where !usedSamples.contains(si) {
            guard let mid = sample.shoulderMid, trackNodes.count < 8 else { continue }
            let id = nextTrackID
            nextTrackID += 1
            trackNodes.append(TrackNode(id: id, x: Double(mid.x), y: Double(mid.y), lastSeen: timestamp))
            result[id] = sample
        }
        return result
    }

    /// 在画面里的所有人里选出「用户本人」：优先离镜头近（肩宽宽）、位置居中、且与上一帧目标位置连续，忽略背景路人
    private func pickMainSubject(_ observations: [VNHumanBodyPoseObservation], timestamp: TimeInterval) -> PoseSample? {
        var candidates: [PoseSample] = observations.compactMap { makeSample2D($0, timestamp: timestamp) }
        // 粘性锁定：上一帧主目标还在附近时，只在它附近挑，绝不跳到旁边走动的人身上
        if let lastX = lastTargetCenterX {
            let near = candidates.filter { abs(Double($0.shoulderMid?.x ?? 0) - Double(lastX)) < 0.28 }
            if !near.isEmpty { candidates = near }
        }
        var bestSample: PoseSample? = nil
        var bestScore = -1.0
        for s in candidates {
            guard let mid = s.shoulderMid else { continue }
            let cx = Double(mid.x)
            let sw = s.shoulderWidth ?? 0.2
            let centerScore = max(0, 1 - abs(cx - 0.5) * 2.2)
            let sizeScore = min(1.0, sw / 0.30)
            var trackBonus = 0.0
            if let lastX = lastTargetCenterX, abs(CGFloat(cx) - lastX) < 0.22 {
                trackBonus = 0.45
            }
            let score = centerScore * 0.45 + sizeScore * 0.40 + trackBonus
            if score > bestScore {
                bestScore = score
                bestSample = s
            }
        }
        if let m = bestSample?.shoulderMid {
            lastTargetCenterX = m.x
        }
        return bestSample
    }

    private func makeSample2D(_ obs: VNHumanBodyPoseObservation, timestamp: TimeInterval) -> PoseSample? {
        var points: [JointKey: CGPoint] = [:]
        guard let all = try? obs.recognizedPoints(.all) else { return nil }
        // 注意：Vision orientation 用的是 .upMirrored，返回的 pt.x 已经是左右镜像后的画面坐标；
        // 视频预览 conn.isVideoMirrored = true 也是同一镜像方向。这里绝不能再 1 - x（会二次镜像导致骨骼左右反、左/右位标签反）。
        func mapped(_ pt: CGPoint) -> CGPoint {
            CGPoint(x: pt.x, y: pt.y)
        }
        let mapping: [JointKey: VNHumanBodyPoseObservation.JointName] = [
            .nose: .nose, .neck: .neck,
            .leftShoulder: .leftShoulder, .rightShoulder: .rightShoulder,
            .leftElbow: .leftElbow, .rightElbow: .rightElbow,
            .leftWrist: .leftWrist, .rightWrist: .rightWrist,
            .leftHip: .leftHip, .rightHip: .rightHip,
            .leftKnee: .leftKnee, .rightKnee: .rightKnee,
            .leftAnkle: .leftAnkle, .rightAnkle: .rightAnkle
        ]
        for (key, joint) in mapping {
            let threshold: Float = (key == .leftShoulder || key == .rightShoulder) ? 0.08 : 0.15
            if let p = all[joint], p.confidence >= threshold {
                points[key] = mapped(p.location)
            }
        }
        if points[.leftShoulder] == nil || points[.rightShoulder] == nil,
           let neck = points[.neck],
           let ls = points[.leftShoulder] ?? points[.rightShoulder] {
            let synth = CGPoint(x: 2 * neck.x - ls.x, y: 2 * neck.y - ls.y)
            if points[.leftShoulder] == nil { points[.leftShoulder] = synth }
            if points[.rightShoulder] == nil { points[.rightShoulder] = synth }
        }

        guard points[.leftShoulder] != nil, points[.rightShoulder] != nil else { return nil }
        points[.centerHead] = points[.nose]
        points[.neck] = points[.neck] ?? {
            guard let l = points[.leftShoulder], let r = points[.rightShoulder] else { return nil }
            return CGPoint(x: (l.x + r.x) / 2, y: (l.y + r.y) / 2)
        }()
        return PoseSample(timestamp: timestamp, points: points, threeD: nil)
    }
}

// MARK: - 摄像头预览 SwiftUI 封装

struct CameraPreviewView: NSViewRepresentable {
    let session: AVCaptureSession
    var fill: Bool = false

    final class PreviewContainer: NSView {
        let previewLayer = AVCaptureVideoPreviewLayer()
        override init(frame frameRect: NSRect) {
            super.init(frame: frameRect)
            wantsLayer = true
            layer?.backgroundColor = NSColor(hexRGB: "#141430")?.cgColor
            layer?.addSublayer(previewLayer)
        }
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            previewLayer.frame = bounds
            if let conn = previewLayer.connection, conn.isVideoMirroringSupported {
                conn.automaticallyAdjustsVideoMirroring = false
                conn.isVideoMirrored = true
            }
            CATransaction.commit()
        }
    }

    func makeNSView(context: Context) -> PreviewContainer {
        let view = PreviewContainer(frame: .zero)
        view.previewLayer.session = session
        view.previewLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        return view
    }

    func updateNSView(_ nsView: PreviewContainer, context: Context) {
        if nsView.previewLayer.session !== session {
            nsView.previewLayer.session = session
        }
        nsView.previewLayer.videoGravity = fill ? .resizeAspectFill : .resizeAspect
        nsView.layoutSubtreeIfNeeded()
    }
}

private extension NSColor {
    convenience init?(hexRGB: String) {
        let s = hexRGB.replacingOccurrences(of: "#", with: "")
        guard s.count == 6, let v = Int(s, radix: 16) else { return nil }
        self.init(calibratedRed: CGFloat((v >> 16) & 0xFF) / 255.0, green: CGFloat((v >> 8) & 0xFF) / 255.0, blue: CGFloat(v & 0xFF) / 255.0, alpha: 1)
    }
}
