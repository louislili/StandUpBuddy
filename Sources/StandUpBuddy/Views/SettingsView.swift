import SwiftUI
import AVFoundation

struct SettingsView: View {
    @EnvironmentObject var settings: AppSettings
    @EnvironmentObject var vm: StandUpViewModel

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header

                permissionCard

                VStack(alignment: .leading, spacing: 12) {
                    sectionTitle("⏰", "时间与站立规则")

                    sliderRow(
                        title: "提醒间隔",
                        value: "\(Int(settings.intervalMinutes)) 分钟",
                        range: 5...120,
                        step: 5,
                        binding: $settings.intervalMinutes,
                        note: "默认 30 分钟；平时完全隐藏，只在菜单栏显示倒计时"
                    )
                    sliderRow(
                        title: "理想目标站立时长",
                        value: "\(Int(settings.targetStandSeconds)) 秒",
                        range: 20...180,
                        step: 5,
                        binding: $settings.targetStandSeconds,
                        note: "累计站满这个秒数，立刻放礼花出分，不需要等你坐下"
                    )
                    sliderRow(
                        title: "提前结算门槛",
                        value: "\(Int(settings.minimumStandSeconds)) 秒",
                        range: 10...60,
                        step: 5,
                        binding: $settings.minimumStandSeconds,
                        note: "站够这么久才会亮起「提前结算」按钮；正常等站满自动出分即可"
                    )
                    sliderRow(
                        title: "免罚宽限期",
                        value: "\(Int(settings.graceSeconds)) 秒",
                        range: 5...120,
                        step: 5,
                        binding: $settings.graceSeconds,
                        note: "超过宽限仍未站起，刘海下方的惩罚气泡就开始长大"
                    )
                    sliderRow(
                        title: "礼花后庆祝停留",
                        value: "\(Int(settings.resultHoldSeconds)) 秒",
                        range: 6...30,
                        step: 1,
                        binding: $settings.resultHoldSeconds,
                        note: "三波礼花与评分全部展示后，再多留几秒让你看，然后丝滑关闭"
                    )
                }
                .padding(16)
                .background(groupCardStyle)

                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("🌙", "夜间免打扰")
                    Toggle("开启免打扰时段（这段时间绝不提醒）", isOn: $settings.quietHoursEnabled)
                    if settings.quietHoursEnabled {
                        HStack(spacing: 14) {
                            Text("从")
                                .font(.callout)
                            Picker("", selection: $settings.quietStartHour) {
                                ForEach(0..<24, id: \.self) { h in
                                    Text(String(format: "%02d:00", h)).tag(Double(h))
                                }
                            }
                            .labelsHidden()
                            .frame(width: 90)
                            Text("到")
                                .font(.callout)
                            Picker("", selection: $settings.quietEndHour) {
                                ForEach(0..<24, id: \.self) { h in
                                    Text(String(format: "%02d:00", h)).tag(Double(h))
                                }
                            }
                            .labelsHidden()
                            .frame(width: 90)
                            Spacer()
                        }
                        Text("默认 23:00–08:00：半夜和凌晨不会弹卡片、不会开摄像头。跨午夜也能正确识别。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Text("电脑锁屏时也不会触发；解锁后自动恢复倒计时。菜单栏图标会显示 🌙（免打扰中）或 🔒（已锁屏）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(groupCardStyle)

                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("🎛️", "声音与启动")
                    Toggle("礼花与站立提示音效", isOn: $settings.soundEnabled)
                    Toggle("开机自动启动（仅菜单栏常驻，平时不弹窗）", isOn: Binding(
                        get: { settings.launchAtLoginEnabled },
                        set: { settings.setLaunchAtLogin($0) }
                    ))
                    if !settings.launchAtLoginMessage.isEmpty {
                        Text(settings.launchAtLoginMessage)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .background(groupCardStyle)

                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("✨", "立即体验与预览")
                    HStack(spacing: 8) {
                        Button("🎉 3S 礼花") { vm.previewResult(confettiTier: true) }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.purple)
                        Button("🌿 A 级结算") { vm.previewResult(confettiTier: false) }
                            .buttonStyle(.bordered)
                        Button("😈 惩罚气泡") { vm.previewPenalty() }
                            .buttonStyle(.bordered)
                            .tint(Theme.red)
                    }
                    Button("💪 现在开始一次真实监督（打开摄像头）") { vm.startSession() }
                        .buttonStyle(.borderedProminent)
                        .tint(Theme.green)
                        .controlSize(.large)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text("预览结束后会自动关闭；菜单栏图标随时可以暂停 1 小时或退出。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(16)
                .background(groupCardStyle)

                VStack(alignment: .leading, spacing: 10) {
                    sectionTitle("🔓", "随时退出（绝不绑死电脑）")
                    Text("• 全局 Control + Q：不管你正在用哪个软件，按下立即收浮窗、关摄像头并退出本软件。\n• 只有软件开着时热键才生效，退出后彻底交还；默认不开机自启。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Button("⏻ 立即退出（等同 Ctrl+Q）") { vm.onRequestImmediateQuit?() }
                            .buttonStyle(.borderedProminent)
                            .tint(Theme.purple)
                    }
                }
                .padding(16)
                .background(groupCardStyle)

                Text("隐私承诺：所有姿态识别均在本机通过 Apple Vision 完成，不录像、不截屏保存、不上传任何画面。锁屏或离开工位超过 2.5 秒时不计惩罚。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
                    .padding(.bottom, 8)
            }
            .padding(20)
        }
        .frame(width: 540, height: 700)
        .onChange(of: settings.intervalMinutes) { _, _ in vm.rescheduleInterval() }
        .onAppear { settings.refreshLaunchAtLoginStatus(); vm.camera.refreshPermissionStatus() }
    }

    private var header: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 14).fill(Theme.heroGradient)
                Image(systemName: "figure.stand")
                    .font(.system(size: 26, weight: .bold))
                    .foregroundStyle(.white)
            }
            .frame(width: 50, height: 50)
            VStack(alignment: .leading, spacing: 2) {
                Text("站起来 · 设置")
                    .font(.system(size: 22, weight: .heavy, design: .rounded))
                Text("每小时站立打卡 · AI 识别 · S 级礼花")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 3) {
                Text("下次提醒")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(vm.countdownDetail)
                    .font(.caption)
                    .fontWeight(.bold)
            }
        }
    }

    private var permissionCard: some View {
        let status = vm.camera.permissionStatus
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                sectionTitle("📷", "摄像头权限")
                Spacer()
                Text(permissionLabel(status))
                    .font(.caption)
                    .fontWeight(.bold)
                    .foregroundStyle(permissionColor(status))
            }
            HStack(spacing: 10) {
                Button(status == .notDetermined ? "申请摄像头权限" : "重新检查权限") {
                    vm.camera.start()
                }
                .buttonStyle(.borderedProminent)
                Button("打开系统隐私设置") { vm.camera.openCameraSettings() }
                    .buttonStyle(.bordered)
                Spacer()
            }
        }
        .padding(16)
        .background(groupCardStyle)
    }

    private func permissionLabel(_ s: AVAuthorizationStatus) -> String {
        switch s {
        case .authorized: return "已授权 ✓"
        case .notDetermined: return "未申请"
        case .denied: return "已拒绝"
        case .restricted: return "受系统限制"
        @unknown default: return "未知"
        }
    }

    private func permissionColor(_ s: AVAuthorizationStatus) -> Color {
        switch s {
        case .authorized: return Theme.green
        case .notDetermined: return Theme.yellow
        default: return Theme.red
        }
    }

    private func sectionTitle(_ emoji: String, _ text: String) -> some View {
        HStack(spacing: 6) {
            Text(emoji)
            Text(text).font(.system(size: 14, weight: .heavy, design: .rounded))
        }
    }

    private func sliderRow(title: String, value: String, range: ClosedRange<Double>, step: Double, binding: Binding<Double>, note: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text(value).font(.system(size: 13, weight: .heavy, design: .rounded)).foregroundStyle(Theme.purple)
            }
            Slider(value: binding, in: range, step: step)
            Text(note).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var groupCardStyle: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous)
            .fill(Color(NSColor.controlBackgroundColor))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Color.gray.opacity(0.12), lineWidth: 1))
    }
}
