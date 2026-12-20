import AppKit
import Foundation
import Combine
import Carbon.HIToolbox

public enum AppInfo {
    public static let name = "iText"
    public static let version = "1.0.0"
}

public struct KeyShortcut: Codable, Equatable, Hashable {
    public var keyCode: UInt32
    public var modifiers: UInt32 // Carbon modifier flags

    public init(keyCode: UInt32, modifiers: UInt32) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    public static let captureDefault = KeyShortcut(keyCode: 18, modifiers: UInt32(cmdKey | shiftKey)) // ⌘⇧1
    public static let resultDefault = KeyShortcut(keyCode: 15, modifiers: UInt32(cmdKey | shiftKey))  // ⌘⇧R
    public static let fileDefault = KeyShortcut(keyCode: 1, modifiers: UInt32(cmdKey | shiftKey))     // ⌘⇧S

    public var hasCommand: Bool { modifiers & UInt32(cmdKey) != 0 }
    public var hasShift: Bool { modifiers & UInt32(shiftKey) != 0 }
    public var hasOption: Bool { modifiers & UInt32(optionKey) != 0 }
    public var hasControl: Bool { modifiers & UInt32(controlKey) != 0 }

    public var nsModifiers: NSEvent.ModifierFlags {
        var flags: NSEvent.ModifierFlags = []
        if hasCommand { flags.insert(.command) }
        if hasShift { flags.insert(.shift) }
        if hasOption { flags.insert(.option) }
        if hasControl { flags.insert(.control) }
        return flags
    }

    public var displayString: String {
        var s = ""
        if hasControl { s += "⌃" }
        if hasOption { s += "⌥" }
        if hasShift { s += "⇧" }
        if hasCommand { s += "⌘" }
        s += Self.keyName(for: keyCode)
        return s
    }

    /// Lowercase key equivalent usable in NSMenuItem, when the key is a printable ANSI key.
    public var menuKeyEquivalent: String {
        switch keyCode {
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 29: return "0"
        case 0: return "a"
        case 11: return "b"
        case 8: return "c"
        case 2: return "d"
        case 14: return "e"
        case 3: return "f"
        case 5: return "g"
        case 4: return "h"
        case 34: return "i"
        case 38: return "j"
        case 40: return "k"
        case 37: return "l"
        case 46: return "m"
        case 45: return "n"
        case 31: return "o"
        case 35: return "p"
        case 12: return "q"
        case 15: return "r"
        case 1: return "s"
        case 17: return "t"
        case 32: return "u"
        case 9: return "v"
        case 13: return "w"
        case 7: return "x"
        case 16: return "y"
        case 6: return "z"
        case 49: return " "
        default: return ""
        }
    }

    public static func keyName(for code: UInt32) -> String {
        switch code {
        case 18: return "1"; case 19: return "2"; case 20: return "3"; case 21: return "4"
        case 23: return "5"; case 22: return "6"; case 26: return "7"; case 28: return "8"
        case 25: return "9"; case 29: return "0"
        case 0: return "A"; case 11: return "B"; case 8: return "C"; case 2: return "D"
        case 14: return "E"; case 3: return "F"; case 5: return "G"; case 4: return "H"
        case 34: return "I"; case 38: return "J"; case 40: return "K"; case 37: return "L"
        case 46: return "M"; case 45: return "N"; case 31: return "O"; case 35: return "P"
        case 12: return "Q"; case 15: return "R"; case 1: return "S"; case 17: return "T"
        case 32: return "U"; case 9: return "V"; case 13: return "W"; case 7: return "X"
        case 16: return "Y"; case 6: return "Z"
        case 49: return "Space"; case 36: return "↩"; case 48: return "⇥"; case 51: return "⌫"
        case 53: return "⎋"; case 123: return "←"; case 124: return "→"; case 125: return "↓"; case 126: return "↑"
        default: return "Key\(code)"
        }
    }
}

public enum OCREngine: String, CaseIterable, Identifiable, Codable {
    case vision
    case googleCloud
    case tencent
    case baidu

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .vision: return "系统 Vision（离线）"
        case .googleCloud: return "Google OCR"
        case .tencent: return "腾讯 OCR"
        case .baidu: return "百度 OCR"
        }
    }
}

public enum TranslationEngine: String, CaseIterable, Identifiable, Codable {
    case googleFree
    case baidu
    case openAI

    public var id: String { rawValue }
    public var displayName: String {
        switch self {
        case .googleFree: return "Google 翻译（免密钥）"
        case .baidu: return "百度翻译"
        case .openAI: return "OpenAI（ChatGPT）"
        }
    }
}

public enum RecognitionLanguage: String, CaseIterable, Identifiable, Codable {
    case auto
    case simplifiedChinese
    case traditionalChinese
    case english
    case japanese
    case korean
    case french
    case german
    case spanish
    case russian

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .auto: return "自动识别"
        case .simplifiedChinese: return "简体中文"
        case .traditionalChinese: return "繁體中文"
        case .english: return "English"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .french: return "Français"
        case .german: return "Deutsch"
        case .spanish: return "Español"
        case .russian: return "Русский"
        }
    }

    public var visionCodes: [String] {
        switch self {
        case .auto: return ["zh-Hans", "en-US"]
        case .simplifiedChinese: return ["zh-Hans"]
        case .traditionalChinese: return ["zh-Hant"]
        case .english: return ["en-US"]
        case .japanese: return ["ja-JP"]
        case .korean: return ["ko-KR"]
        case .french: return ["fr-FR"]
        case .german: return ["de-DE"]
        case .spanish: return ["es-ES"]
        case .russian: return ["ru-RU"]
        }
    }
}

public struct AppLanguage: Identifiable, Hashable, Codable {
    public let id: String // BCP-47-ish code, also Google translate code
    public let name: String // Chinese display name
    public let baiduCode: String

    public init(id: String, name: String, baiduCode: String) {
        self.id = id
        self.name = name
        self.baiduCode = baiduCode
    }

    public var googleCode: String { id }

    public static let all: [AppLanguage] = [
        .init(id: "zh-CN", name: "简体中文", baiduCode: "zh"),
        .init(id: "zh-TW", name: "繁體中文", baiduCode: "cht"),
        .init(id: "en", name: "English", baiduCode: "en"),
        .init(id: "ja", name: "日本語", baiduCode: "jp"),
        .init(id: "ko", name: "한국어", baiduCode: "kor"),
        .init(id: "fr", name: "Français", baiduCode: "fra"),
        .init(id: "de", name: "Deutsch", baiduCode: "de"),
        .init(id: "es", name: "Español", baiduCode: "spa"),
        .init(id: "ru", name: "Русский", baiduCode: "ru"),
        .init(id: "pt", name: "Português", baiduCode: "pt"),
        .init(id: "it", name: "Italiano", baiduCode: "it"),
        .init(id: "ar", name: "العربية", baiduCode: "ara"),
        .init(id: "nl", name: "Nederlands", baiduCode: "nl"),
        .init(id: "pl", name: "Polski", baiduCode: "pl"),
        .init(id: "tr", name: "Türkçe", baiduCode: "tr"),
        .init(id: "th", name: "ไทย", baiduCode: "th"),
        .init(id: "vi", name: "Tiếng Việt", baiduCode: "vie"),
        .init(id: "id", name: "Bahasa Indonesia", baiduCode: "id"),
        .init(id: "ms", name: "Bahasa Melayu", baiduCode: "may"),
        .init(id: "hi", name: "हिन्दी", baiduCode: "hi"),
        .init(id: "sv", name: "Svenska", baiduCode: "swe"),
        .init(id: "da", name: "Dansk", baiduCode: "dan"),
        .init(id: "fi", name: "Suomi", baiduCode: "fin"),
        .init(id: "no", name: "Norsk", baiduCode: "nor"),
        .init(id: "cs", name: "Čeština", baiduCode: "cs"),
        .init(id: "hu", name: "Magyar", baiduCode: "hu"),
        .init(id: "ro", name: "Română", baiduCode: "rom"),
        .init(id: "el", name: "Ελληνικά", baiduCode: "el"),
        .init(id: "he", name: "עברית", baiduCode: "heb"),
        .init(id: "uk", name: "Українська", baiduCode: "ukr"),
        .init(id: "bg", name: "Български", baiduCode: "bul"),
        .init(id: "hr", name: "Hrvatski", baiduCode: "hrv"),
        .init(id: "sk", name: "Slovenčina", baiduCode: "slo"),
        .init(id: "sl", name: "Slovenščina", baiduCode: "slv"),
        .init(id: "sr", name: "Српски", baiduCode: "srp"),
        .init(id: "et", name: "Eesti", baiduCode: "est"),
        .init(id: "lv", name: "Latviešu", baiduCode: "lav"),
        .init(id: "lt", name: "Lietuvių", baiduCode: "lit"),
        .init(id: "fa", name: "فارسی", baiduCode: "per"),
        .init(id: "bn", name: "বাংলা", baiduCode: "ben"),
        .init(id: "ta", name: "தமிழ்", baiduCode: "tam"),
        .init(id: "te", name: "తెలుగు", baiduCode: "tel"),
        .init(id: "ur", name: "اردو", baiduCode: "urd"),
        .init(id: "fil", name: "Filipino", baiduCode: "fil"),
        .init(id: "my", name: "မြန်မာ", baiduCode: "bur"),
        .init(id: "km", name: "ខ្មែរ", baiduCode: "khm"),
        .init(id: "lo", name: "ລາວ", baiduCode: "lao"),
        .init(id: "mn", name: "Монгол", baiduCode: "mon"),
        .init(id: "ne", name: "नेपाली", baiduCode: "nep"),
        .init(id: "si", name: "සිංහල", baiduCode: "sin"),
        .init(id: "sw", name: "Kiswahili", baiduCode: "swa"),
        .init(id: "af", name: "Afrikaans", baiduCode: "afr"),
        .init(id: "sq", name: "Shqip", baiduCode: "alb"),
        .init(id: "am", name: "አማርኛ", baiduCode: "amh"),
        .init(id: "hy", name: "Հայերեն", baiduCode: "arm"),
        .init(id: "az", name: "Azərbaycan", baiduCode: "aze"),
        .init(id: "eu", name: "Euskara", baiduCode: "baq"),
        .init(id: "be", name: "Беларуская", baiduCode: "bel"),
        .init(id: "bs", name: "Bosanski", baiduCode: "bos"),
        .init(id: "ca", name: "Català", baiduCode: "cat"),
        .init(id: "co", name: "Corsu", baiduCode: "cos"),
        .init(id: "cy", name: "Cymraeg", baiduCode: "wel"),
        .init(id: "eo", name: "Esperanto", baiduCode: "epo"),
        .init(id: "fy", name: "Frysk", baiduCode: "fry"),
        .init(id: "ga", name: "Gaeilge", baiduCode: "gle"),
        .init(id: "gd", name: "Gàidhlig", baiduCode: "gla"),
        .init(id: "gl", name: "Galego", baiduCode: "glg"),
        .init(id: "gu", name: "ગુજરાતી", baiduCode: "guj"),
        .init(id: "ha", name: "Hausa", baiduCode: "hau"),
        .init(id: "haw", name: "ʻŌlelo Hawaiʻi", baiduCode: "haw"),
        .init(id: "iw", name: "עברית", baiduCode: "heb"),
        .init(id: "is", name: "Íslenska", baiduCode: "ice"),
        .init(id: "jw", name: "Jawa", baiduCode: "jav"),
        .init(id: "ka", name: "ქართული", baiduCode: "geo"),
        .init(id: "kk", name: "Қазақ", baiduCode: "kaz"),
        .init(id: "kn", name: "ಕನ್ನಡ", baiduCode: "kan"),
        .init(id: "ku", name: "Kurdî", baiduCode: "kur"),
        .init(id: "ky", name: "Кыргызча", baiduCode: "kir"),
        .init(id: "la", name: "Latina", baiduCode: "lat"),
        .init(id: "lb", name: "Lëtzebuergesch", baiduCode: "ltz"),
        .init(id: "mk", name: "Македонски", baiduCode: "mac"),
        .init(id: "ml", name: "മലയാളം", baiduCode: "mal"),
        .init(id: "mr", name: "मराठी", baiduCode: "mar"),
        .init(id: "mt", name: "Malti", baiduCode: "mlt"),
        .init(id: "pa", name: "ਪੰਜਾਬੀ", baiduCode: "pan"),
        .init(id: "ps", name: "پښتو", baiduCode: "pus"),
        .init(id: "so", name: "Soomaali", baiduCode: "som"),
        .init(id: "su", name: "Basa Sunda", baiduCode: "sun"),
        .init(id: "tl", name: "Tagalog", baiduCode: "tgl"),
        .init(id: "uz", name: "Oʻzbek", baiduCode: "uzb"),
        .init(id: "xh", name: "isiXhosa", baiduCode: "xho"),
        .init(id: "yi", name: "ייִדיש", baiduCode: "yid"),
        .init(id: "yo", name: "Yorùbá", baiduCode: "yor"),
        .init(id: "zu", name: "isiZulu", baiduCode: "zul"),
    ]

    public static func language(for id: String) -> AppLanguage {
        all.first(where: { $0.id == id }) ?? all[0]
    }
}

public struct OCRResult: Equatable {
    public var text: String
    public var providerName: String

    public init(text: String, providerName: String) {
        self.text = text
        self.providerName = providerName
    }
}

public enum OCRError: LocalizedError, Equatable {
    case noTextFound
    case missingConfiguration(String)
    case invalidImage
    case network(String)
    case server(String)
    case screenRecordingPermission

    public var errorDescription: String? {
        switch self {
        case .noTextFound:
            return "未在图片中识别到文字。请尝试选择更清晰的区域。"
        case .missingConfiguration(let what):
            return "缺少配置：\(what)。请打开“偏好设置”填写后再试。"
        case .invalidImage:
            return "无法读取该图片或 PDF 文件。"
        case .network(let message):
            return "网络请求失败：\(message)"
        case .server(let message):
            return "服务返回错误：\(message)"
        case .screenRecordingPermission:
            return "需要“屏幕录制”权限才能识别屏幕上的文字。\n\n1. 打开“系统设置 → 隐私与安全性 → 屏幕与系统音频录制”（旧版系统为“屏幕录制”）。\n2. 在列表中找到并开启“iText”，然后重新启动 iText。\n3. 如果列表中没有“iText”，请点击列表下方的“+”，在“应用程序”中选择 iText 添加后开启。\n4. 如果列表中已有 iText 且已开启但仍提示无权限（例如从旧版本升级），请选中旧的 iText 条目并点击“−”移除，再点击“+”重新添加并开启。"
        }
    }
}

@MainActor
public final class SettingsStore: ObservableObject {
    public static let shared = SettingsStore()
    public static let didChange = Notification.Name("MenuOCR.settingsDidChange")

    private let defaults: UserDefaults
    private let keyPrefix = "menuocr."

    @Published public var captureShortcut: KeyShortcut { didSet { persist(captureShortcut, "captureShortcut") } }
    @Published public var resultShortcut: KeyShortcut { didSet { persist(resultShortcut, "resultShortcut") } }
    @Published public var fileShortcut: KeyShortcut { didSet { persist(fileShortcut, "fileShortcut") } }
    @Published public var showImage: Bool { didSet { persist(showImage, "showImage") } }
    @Published public var autoHide: Bool { didSet { persist(autoHide, "autoHide") } }
    @Published public var alwaysOnTop: Bool { didSet { persist(alwaysOnTop, "alwaysOnTop") } }
    @Published public var continuous: Bool { didSet { persist(continuous, "continuous") } }
    @Published public var optimizationEnabled: Bool { didSet { persist(optimizationEnabled, "optimizationEnabled") } }
    @Published public var ocrEngine: OCREngine { didSet { persist(ocrEngine.rawValue, "ocrEngine") } }
    @Published public var recognitionLanguage: RecognitionLanguage { didSet { persist(recognitionLanguage.rawValue, "recognitionLanguage") } }
    @Published public var translationEngine: TranslationEngine { didSet { persist(translationEngine.rawValue, "translationEngine") } }
    @Published public var targetLanguageID: String { didSet { persist(targetLanguageID, "targetLanguageID") } }
    @Published public var ocrGoogleAPIKey: String { didSet { persist(ocrGoogleAPIKey, "ocrGoogleAPIKey") } }
    @Published public var ocrBaiduAPIKey: String { didSet { persist(ocrBaiduAPIKey, "ocrBaiduAPIKey") } }
    @Published public var ocrBaiduSecretKey: String { didSet { persist(ocrBaiduSecretKey, "ocrBaiduSecretKey") } }
    @Published public var ocrTencentAppID: String { didSet { persist(ocrTencentAppID, "ocrTencentAppID") } }
    @Published public var ocrTencentAppKey: String { didSet { persist(ocrTencentAppKey, "ocrTencentAppKey") } }
    @Published public var autoLaunch: Bool { didSet { persist(autoLaunch, "autoLaunch") } }
    @Published public var screenCapturingSound: Bool { didSet { persist(screenCapturingSound, "screenCapturingSound") } }
    @Published public var hasPromptedScreenRecording: Bool { didSet { persist(hasPromptedScreenRecording, "hasPromptedScreenRecording") } }
    @Published public var translateBaiduAppID: String { didSet { persist(translateBaiduAppID, "translateBaiduAppID") } }
    @Published public var translateBaiduKey: String { didSet { persist(translateBaiduKey, "translateBaiduKey") } }
    @Published public var openAIBaseURL: String { didSet { persist(openAIBaseURL, "openAIBaseURL") } }
    @Published public var openAIAPIKey: String { didSet { persist(openAIAPIKey, "openAIAPIKey") } }
    @Published public var openAIModel: String { didSet { persist(openAIModel, "openAIModel") } }
    @Published public private(set) var monthlyCount: Int { didSet { persist(monthlyCount, "monthlyCount") } }
    @Published public private(set) var monthlyKey: String { didSet { persist(monthlyKey, "monthlyKey") } }

    public var targetLanguage: AppLanguage {
        get { AppLanguage.language(for: targetLanguageID) }
        set { targetLanguageID = newValue.id }
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let store = defaults
        let prefix = "menuocr."
        func string(_ key: String, _ fallback: String) -> String {
            store.string(forKey: prefix + key) ?? fallback
        }
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            if store.object(forKey: prefix + key) == nil { return fallback }
            return store.bool(forKey: prefix + key)
        }
        func shortcut(_ key: String, _ fallback: KeyShortcut) -> KeyShortcut {
            guard let data = store.data(forKey: prefix + key),
                  let decoded = try? JSONDecoder().decode(KeyShortcut.self, from: data) else { return fallback }
            return decoded
        }

        captureShortcut = shortcut("captureShortcut", .captureDefault)
        resultShortcut = shortcut("resultShortcut", .resultDefault)
        fileShortcut = shortcut("fileShortcut", .fileDefault)
        showImage = bool("showImage", true)
        autoHide = bool("autoHide", true)
        alwaysOnTop = bool("alwaysOnTop", false)
        continuous = bool("continuous", false)
        optimizationEnabled = bool("optimizationEnabled", true)
        ocrEngine = OCREngine(rawValue: string("ocrEngine", OCREngine.vision.rawValue)) ?? .vision
        recognitionLanguage = RecognitionLanguage(rawValue: string("recognitionLanguage", RecognitionLanguage.auto.rawValue)) ?? .auto
        translationEngine = TranslationEngine(rawValue: string("translationEngine", TranslationEngine.googleFree.rawValue)) ?? .googleFree
        let systemLang = Locale.preferredLanguages.first?.lowercased() ?? "zh"
        let defaultTarget = systemLang.hasPrefix("zh") ? "zh-CN" : "en"
        targetLanguageID = string("targetLanguageID", defaultTarget)
        ocrGoogleAPIKey = string("ocrGoogleAPIKey", "")
        ocrBaiduAPIKey = string("ocrBaiduAPIKey", "")
        ocrBaiduSecretKey = string("ocrBaiduSecretKey", "")
        ocrTencentAppID = string("ocrTencentAppID", "")
        ocrTencentAppKey = string("ocrTencentAppKey", "")
        autoLaunch = bool("autoLaunch", false)
        screenCapturingSound = bool("screenCapturingSound", true)
        hasPromptedScreenRecording = bool("hasPromptedScreenRecording", false)
        translateBaiduAppID = string("translateBaiduAppID", "")
        translateBaiduKey = string("translateBaiduKey", "")
        openAIBaseURL = string("openAIBaseURL", "https://api.openai.com/v1")
        openAIAPIKey = string("openAIAPIKey", "")
        openAIModel = string("openAIModel", "gpt-4o-mini")
        monthlyCount = defaults.integer(forKey: keyPrefix + "monthlyCount")
        monthlyKey = string("monthlyKey", "")

        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    private func persist(_ value: Any, _ key: String) {
        if let shortcut = value as? KeyShortcut, let data = try? JSONEncoder().encode(shortcut) {
            defaults.set(data, forKey: keyPrefix + key)
        } else {
            defaults.set(value, forKey: keyPrefix + key)
        }
        NotificationCenter.default.post(name: Self.didChange, object: self)
    }

    /// Increments the monthly recognition counter. Returns the new count.
    @discardableResult
    public func registerRecognition(now: Date = Date()) -> Int {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM"
        let key = formatter.string(from: now)
        if monthlyKey != key {
            monthlyKey = key
            monthlyCount = 0
        }
        monthlyCount += 1
        return monthlyCount
    }

    public func resetMonthlyCount() {
        monthlyCount = 0
        monthlyKey = ""
    }
}
