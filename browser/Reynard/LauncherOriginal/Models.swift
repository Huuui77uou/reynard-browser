import SwiftUI
import UIKit

struct Account: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String
    var avatarText: String = "m"
    var avatarImageFile: String? = nil
    var proxy: String = ""
    var tags: [String] = []
    var createdAt: Date = Date()
}

struct MergedGroup: Identifiable, Codable, Equatable {
    var id: UUID = UUID()
    var name: String = "联合工作组"
    var memberIDs: [UUID] = []
    var autoHandoff: Bool = false
    var stickyMedia: Bool = false
}

struct HistoryEntry: Identifiable, Codable {
    var id: UUID = UUID()
    var accountID: UUID
    var accountName: String
    var title: String
    var url: String
    var date: Date = Date()
}

enum AppLanguage: String, Codable, CaseIterable {
    case system, zh, en
}

struct Palette {
    let bg, chatBg, railBg, drawerBg, cardBg, textPrimary, textMuted, textDim: Color
    let iconPrimary, iconGray, blue, green, line, rowActive, inputBg, btnGray: Color
    let addStroke, railAddStroke, dotOff, mtileBg: Color

    static func make(dark: Bool) -> Palette {
        if dark {
            return Palette(
                bg: Color(hex: 0x0D0E11), chatBg: Color(hex: 0x121316), railBg: Color(hex: 0x0F1114),
                drawerBg: Color(hex: 0x121419), cardBg: Color(hex: 0x1D1F24),
                textPrimary: Color(hex: 0xE9EBEE), textMuted: Color(hex: 0x8A9099), textDim: Color(hex: 0x686E78),
                iconPrimary: Color(hex: 0xAEB4BD), iconGray: Color(hex: 0x7D838C),
                blue: Color(hex: 0x3D7FFF), green: Color(hex: 0x34C759), line: Color(hex: 0x23262D),
                rowActive: Color(hex: 0x1B2740), inputBg: Color(hex: 0x0F1114), btnGray: Color(hex: 0x22252C),
                addStroke: Color(hex: 0x2E3947), railAddStroke: Color(hex: 0x2C3644),
                dotOff: Color(hex: 0x4A4F57), mtileBg: .white)
        }
        return Palette(
            bg: Color(hex: 0xF2F4F7), chatBg: Color(hex: 0xFCFCFC), railBg: Color(hex: 0xEFF1F5),
            drawerBg: Color(hex: 0xF7F8FA), cardBg: .white,
            textPrimary: Color(hex: 0x17191E), textMuted: Color(hex: 0x5F6672), textDim: Color(hex: 0x8C93A0),
            iconPrimary: Color(hex: 0x4A515C), iconGray: Color(hex: 0x6B7280),
            blue: Color(hex: 0x2F7CF6), green: Color(hex: 0x28B44D), line: Color(hex: 0xDCE1E8),
            rowActive: Color(hex: 0xE3EEFF), inputBg: .white, btnGray: Color(hex: 0xE6EAF0),
            addStroke: Color(hex: 0xC5D0DF), railAddStroke: Color(hex: 0xB8C5D6),
            dotOff: Color(hex: 0xB8BFC9), mtileBg: Color(hex: 0xEBF1FA))
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: 1)
    }
}

struct L10n {
    let lang: AppLanguage
    var isEN: Bool {
        switch lang {
        case .en: return true
        case .zh: return false
        case .system: return !(Locale.preferredLanguages.first ?? "zh").hasPrefix("zh")
        }
    }
    func t(_ zh: String, _ en: String) -> String { isEN ? en : zh }
}

enum ProxyParse {
    struct Parsed { var scheme: String; var host: String; var port: Int; var user: String?; var password: String? }
    static func parse(_ raw: String) -> Parsed? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return nil }
        if !s.contains("://") { s = "http://" + s }
        guard let c = URLComponents(string: s), let host = c.host, let port = c.port else { return nil }
        let scheme = (c.scheme ?? "http").lowercased()
        guard ["http", "https", "socks5"].contains(scheme) else { return nil }
        return Parsed(scheme: scheme, host: host, port: port, user: c.user, password: c.password)
    }
    static func strippingCredentials(_ raw: String) -> String {
        guard let p = parse(raw) else { return raw }
        return "\(p.scheme)://\(p.host):\(p.port)"
    }
}
