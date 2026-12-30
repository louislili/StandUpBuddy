import Foundation
import ServiceManagement
import SwiftUI
import StandUpCore

final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard
    @Published var resultHoldSeconds: Double {
        didSet { defaults.set(resultHoldSeconds, forKey: "resultHoldSeconds") }
    }

    @Published var intervalMinutes: Double {
        didSet { defaults.set(intervalMinutes, forKey: "intervalMinutes") }
    }
    @Published var targetStandSeconds: Double {
        didSet { defaults.set(targetStandSeconds, forKey: "targetStandSeconds") }
    }
    @Published var minimumStandSeconds: Double {
        didSet { defaults.set(minimumStandSeconds, forKey: "minimumStandSeconds") }
    }
    @Published var graceSeconds: Double {
        didSet { defaults.set(graceSeconds, forKey: "graceSeconds") }
    }
    @Published var soundEnabled: Bool {
        didSet { defaults.set(soundEnabled, forKey: "soundEnabled") }
    }

    /// 夜间免打扰时段：这段时间里绝不弹卡片；锁屏时也绝不触发
    @Published var quietHoursEnabled: Bool {
        didSet { defaults.set(quietHoursEnabled, forKey: "quietHoursEnabled") }
    }
    @Published var quietStartHour: Double {
        didSet { defaults.set(quietStartHour, forKey: "quietStartHour") }
    }
    @Published var quietEndHour: Double {
        didSet { defaults.set(quietEndHour, forKey: "quietEndHour") }
    }

    @Published private(set) var launchAtLoginEnabled: Bool = false
    @Published var launchAtLoginMessage: String = ""

    init() {
        defaults.register(defaults: [
            "intervalMinutes": 30.0,
            "targetStandSeconds": 60.0,
            "minimumStandSeconds": 15.0,
            "graceSeconds": 15.0,
            "resultHoldSeconds": 12.0,
            "soundEnabled": true,
            "quietHoursEnabled": true,
            "quietStartHour": 23.0,
            "quietEndHour": 8.0
        ])
        intervalMinutes = defaults.double(forKey: "intervalMinutes")
        targetStandSeconds = defaults.double(forKey: "targetStandSeconds")
        minimumStandSeconds = defaults.double(forKey: "minimumStandSeconds")
        // 旧默认是 60 秒（用户反馈太久），若存的仍是旧出厂值 60 则一并迁移到 15 秒
        if abs(defaults.double(forKey: "graceSeconds") - 60.0) < 0.01 {
            defaults.set(15.0, forKey: "graceSeconds")
        }
        graceSeconds = defaults.double(forKey: "graceSeconds")
        resultHoldSeconds = defaults.double(forKey: "resultHoldSeconds")
        soundEnabled = defaults.bool(forKey: "soundEnabled")
        quietHoursEnabled = defaults.bool(forKey: "quietHoursEnabled")
        quietStartHour = defaults.double(forKey: "quietStartHour")
        quietEndHour = defaults.double(forKey: "quietEndHour")
        refreshLaunchAtLoginStatus()
        // 保证最低站立时长不超过目标时长太多
        if minimumStandSeconds > targetStandSeconds {
            minimumStandSeconds = max(10, targetStandSeconds * 0.5)
        }
    }

    var quietHoursLabel: String {
        String(format: "%02d:00–%02d:00", Int(quietStartHour.rounded()), Int(quietEndHour.rounded()))
    }

    /// 当前是否处于免打扰时段（支持跨午夜，例如 23:00–08:00）
    func isInQuietHours(at date: Date = Date()) -> Bool {
        guard quietHoursEnabled else { return false }
        let start = Int(quietStartHour.rounded())
        let end = Int(quietEndHour.rounded())
        guard start != end else { return false }
        let hour = Calendar.current.component(.hour, from: date)
        if start < end { return hour >= start && hour < end }
        return hour >= start || hour < end
    }

    /// 免打扰结束的时刻（今天还没到就是今天，已经过了就顺到明天）
    func nextQuietEnd(after date: Date = Date()) -> Date {
        let cal = Calendar.current
        var comps = cal.dateComponents([.year, .month, .day], from: date)
        comps.hour = Int(quietEndHour.rounded())
        comps.minute = 0
        comps.second = 0
        guard var candidate = cal.date(from: comps) else { return date.addingTimeInterval(3600) }
        if candidate <= date {
            candidate = cal.date(byAdding: .day, value: 1, to: candidate) ?? candidate.addingTimeInterval(86400)
        }
        return candidate
    }

    func config() -> SessionConfig {
        SessionConfig(
            intervalMinutes: intervalMinutes,
            targetStandSeconds: targetStandSeconds,
            minimumStandSeconds: min(minimumStandSeconds, targetStandSeconds),
            graceSeconds: graceSeconds,
            resultHoldSeconds: resultHoldSeconds
        )
    }

    func refreshLaunchAtLoginStatus() {
        launchAtLoginEnabled = (SMAppService.mainApp.status == .enabled)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
            launchAtLoginMessage = enabled ? "已开启开机自动启动" : "已关闭开机自动启动"
        } catch {
            launchAtLoginMessage = "系统未允许自动启动：\(error.localizedDescription)"
        }
        refreshLaunchAtLoginStatus()
    }
}
