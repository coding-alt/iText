import AppKit
import Foundation
import MenuOCRLib

// MARK: - Command-line diagnostic mode

func argumentValue(_ name: String, in arguments: [String]) -> String? {
    guard let index = arguments.firstIndex(of: name), index + 1 < arguments.count else { return nil }
    let value = arguments[index + 1]
    return value.hasPrefix("--") ? nil : value
}

func runCLI(arguments: [String]) -> Int32? {
    if arguments.contains("--version") {
        print("\(AppInfo.name) \(AppInfo.version)")
        return 0
    }
    if arguments.contains("--launch-status") {
        print("登录时启动：\(LaunchAtLogin.statusDescription)（\(LaunchAtLogin.isEnabled ? "enabled" : "not enabled")）")
        return 0
    }
    if arguments.contains("--enable-launch-at-login") {
        do {
            try LaunchAtLogin.setEnabled(true)
            print("登录时启动：\(LaunchAtLogin.statusDescription)")
            return LaunchAtLogin.isRegistered ? 0 : 1
        } catch {
            print("无法开启登录时启动：\(error.localizedDescription)")
            return 1
        }
    }
    if arguments.contains("--disable-launch-at-login") {
        do {
            try LaunchAtLogin.setEnabled(false)
            print("登录时启动：\(LaunchAtLogin.statusDescription)")
            return LaunchAtLogin.isEnabled ? 1 : 0
        } catch {
            print("无法关闭登录时启动：\(error.localizedDescription)")
            return 1
        }
    }
    guard let ocrIndex = arguments.firstIndex(of: "--ocr"), ocrIndex + 1 < arguments.count else { return nil }
    let path = arguments[ocrIndex + 1]
    let engineName = argumentValue("--engine", in: arguments) ?? "vision"
    let languageName = argumentValue("--lang", in: arguments) ?? "auto"
    let translateTo = argumentValue("--translate", in: arguments)
    let outPath = argumentValue("--out", in: arguments)

    final class ResultBox: @unchecked Sendable {
        var exitCode: Int32 = 0
        var output: [String: Any] = [:]
    }
    let box = ResultBox()
    let semaphore = DispatchSemaphore(value: 0)

    Task.detached(priority: .userInitiated) {
        let started = Date()
        do {
            let url = URL(fileURLWithPath: path)
            let images = try ImageLoader.loadImages(from: url)
            let language = RecognitionLanguage(rawValue: languageName) ?? .auto
            let provider: OCRProvider
            switch engineName {
            case "google", "googleCloud":
                provider = GoogleCloudOCRProvider(apiKey: ProcessInfo.processInfo.environment["GOOGLE_VISION_API_KEY"] ?? "", optimize: true)
            case "tencent":
                provider = TencentOCRProvider(
                    appID: ProcessInfo.processInfo.environment["TENCENT_OCR_APP_ID"] ?? "",
                    appKey: ProcessInfo.processInfo.environment["TENCENT_OCR_APP_KEY"] ?? "",
                    optimize: true
                )
            case "baidu":
                provider = BaiduOCRProvider(
                    apiKey: ProcessInfo.processInfo.environment["BAIDU_OCR_API_KEY"] ?? "",
                    secretKey: ProcessInfo.processInfo.environment["BAIDU_OCR_SECRET_KEY"] ?? "",
                    optimize: true
                )
            default:
                provider = VisionOCRProvider(optimize: true)
            }
            var texts: [String] = []
            for image in images {
                let result = try await provider.recognize(image: image, language: language)
                texts.append(result.text)
            }
            let combined = texts.joined(separator: "\n\n")
            var translation: String?
            if let code = translateTo {
                translation = try await TranslationService.translate(combined, to: AppLanguage.language(for: code), provider: GoogleFreeTranslator())
            }
            if let outPath = outPath {
                try combined.write(toFile: outPath, atomically: true, encoding: .utf8)
            }
            let elapsed = Int(Date().timeIntervalSince(started) * 1000)
            var output: [String: Any] = [
                "text": combined,
                "engine": provider.providerName,
                "pages": images.count,
                "elapsed_ms": elapsed,
            ]
            if let translation = translation { output["translation"] = translation }
            box.output = output
        } catch {
            box.exitCode = 1
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            box.output = ["error": message]
        }
        semaphore.signal()
    }
    semaphore.wait()

    if let data = try? JSONSerialization.data(withJSONObject: box.output, options: [.prettyPrinted, .sortedKeys]),
       let json = String(data: data, encoding: .utf8) {
        print(json)
    }
    return box.exitCode
}

if let code = runCLI(arguments: CommandLine.arguments) {
    exit(code)
}

// MARK: - Menu bar application

final class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: AppController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        controller = AppController()
        controller.start()
        let args = CommandLine.arguments
        if args.contains("--show-preferences") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.controller.showPreferences()
            }
        }
        if args.contains("--show-result") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.controller.showResult()
            }
        }
        if let index = args.firstIndex(of: "--open"), index + 1 < args.count {
            let url = URL(fileURLWithPath: args[index + 1])
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
                self?.controller.handleFiles([url])
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        controller.handleFiles(urls)
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
