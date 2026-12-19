import Foundation
import ServiceManagement

/// Registers the app as a login item. `SMAppService.mainApp` is preferred; when
/// the app is running from a translated/quarantined location where the service
/// is unavailable, a per-user LaunchAgent is installed instead.
public enum LaunchAtLogin {
    private static let agentLabel = "com.kavin.itext-replica.login"

    private static var agentURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(agentLabel).plist")
    }

    public static var usesLaunchAgent: Bool {
        FileManager.default.fileExists(atPath: agentURL.path)
    }

    public static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled || usesLaunchAgent
    }

    /// True when the app is registered but may still need approval in System Settings.
    public static var isRegistered: Bool {
        SMAppService.mainApp.status == .enabled
            || SMAppService.mainApp.status == .requiresApproval
            || usesLaunchAgent
    }

    public static var statusDescription: String {
        if usesLaunchAgent { return "已开启（用户 LaunchAgent）" }
        switch SMAppService.mainApp.status {
        case .enabled: return "已开启"
        case .notRegistered: return "未开启"
        case .requiresApproval: return "需要在系统设置中批准"
        case .notFound: return "未开启"
        @unknown default: return "未知状态"
        }
    }

    public static func setEnabled(_ enabled: Bool) throws {
        if enabled {
            removeLaunchAgent()
            if SMAppService.mainApp.status != .enabled {
                do {
                    try SMAppService.mainApp.register()
                } catch {
                    try installLaunchAgent()
                    return
                }
            }
            switch SMAppService.mainApp.status {
            case .enabled, .requiresApproval:
                return
            default:
                try installLaunchAgent()
            }
        } else {
            switch SMAppService.mainApp.status {
            case .enabled, .requiresApproval:
                try SMAppService.mainApp.unregister()
            default:
                break
            }
            removeLaunchAgent()
        }
    }

    private static func installLaunchAgent() throws {
        guard let executable = Bundle.main.executableURL?.path else {
            throw NSError(domain: "LaunchAtLogin", code: 1, userInfo: [
                NSLocalizedDescriptionKey: "无法定位应用可执行文件",
            ])
        }
        let fm = FileManager.default
        try fm.createDirectory(at: agentURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let plist: [String: Any] = [
            "Label": agentLabel,
            "ProgramArguments": [executable],
            "RunAtLoad": true,
            "ProcessType": "Interactive",
            "LimitLoadToSessionType": "Aqua",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try data.write(to: agentURL, options: .atomic)
        runLaunchctl(["bootstrap", "gui/\(getuid())", agentURL.path])
    }

    private static func removeLaunchAgent() {
        guard usesLaunchAgent else { return }
        runLaunchctl(["bootout", "gui/\(getuid())/\(agentLabel)"])
        try? FileManager.default.removeItem(at: agentURL)
    }

    private static func runLaunchctl(_ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
        process.waitUntilExit()
    }
}
