import Foundation

enum Fmt {
    private static let isoWithFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let isoPlain: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let displayDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    static func count(_ value: Int?) -> String {
        guard let value else { return "—" }
        let magnitude = Swift.abs(value)
        switch magnitude {
        case 1_000_000_000...:
            return String(format: "%.1fB", Double(value) / 1_000_000_000)
        case 1_000_000...:
            return String(format: "%.1fM", Double(value) / 1_000_000)
        case 1_000...:
            return String(format: "%.1fk", Double(value) / 1_000)
        default:
            return "\(value)"
        }
    }

    static func bytes(_ value: Int64?) -> String {
        guard let value else { return "—" }
        let units = ["B", "KB", "MB", "GB", "TB"]
        var result = Double(value)
        var index = 0
        while result >= 1024 && index < units.count - 1 {
            result /= 1024
            index += 1
        }
        if index == 0 { return "\(value) B" }
        return String(format: "%.1f %@", result, units[index])
    }

    /// 解析 "790.3M"、"3.8G"、"1.2 GB" 这类人类可读大小为字节数。
    static func parseSize(_ text: String?) -> Int64? {
        guard let text else { return nil }
        let cleaned = text.trimmingCharacters(in: .whitespaces)
            .uppercased()
            .replacingOccurrences(of: " ", with: "")
        guard !cleaned.isEmpty else { return nil }
        var multiplier = 1.0
        var numberText = cleaned
        if let last = cleaned.last, "KMGT".contains(last) {
            numberText = String(cleaned.dropLast())
            switch last {
            case "K": multiplier = 1_024
            case "M": multiplier = 1_024 * 1_024
            case "G": multiplier = 1_024 * 1_024 * 1_024
            case "T": multiplier = 1_024 * 1_024 * 1_024 * 1_024
            default: break
            }
        }
        guard let number = Double(numberText) else { return nil }
        return Int64(number * multiplier)
    }

    static func date(_ text: String?) -> String {
        guard let text, !text.isEmpty else { return "—" }
        var parsed = isoWithFraction.date(from: text)
        if parsed == nil { parsed = isoPlain.date(from: text) }
        guard let parsed else { return text }
        return displayDate.string(from: parsed)
    }

    static func sanitizeFolderName(_ id: String) -> String {
        id.replacingOccurrences(of: "/", with: "__")
            .replacingOccurrences(of: ":", with: "-")
    }
}
