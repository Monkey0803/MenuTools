import Foundation

/// 只生成待确认的日历草稿，不直接写入用户的日历数据库。
struct TextActionCalendarDraft {
    let title: String
    let start: Date
    let end: Date
    let isAllDay: Bool
    let calendar: Calendar

    static func make(from selection: String, calendar: Calendar = .current) -> Self? {
        let title = selection.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= 300,
              let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue),
              let match = detector.firstMatch(in: title, range: NSRange(title.startIndex..., in: title)),
              let date = match.date else { return nil }

        let matched = (title as NSString).substring(with: match.range)
        let fullWidthColon = String(UnicodeScalar(0xFF1A)!)
        let hourMarkers = [0x70B9, 0x65F6, 0x6642].compactMap(UnicodeScalar.init)
            .map { String($0) }.joined(separator: "|")
        let timePattern = #"\d{1,2}[:\#(fullWidthColon)]\d{2}|\d{1,2}\s*(?:\#(hourMarkers)|am|pm)"#
        let hasTime = matched.range(of: timePattern,
                                    options: [.regularExpression, .caseInsensitive]) != nil
        if hasTime {
            return Self(title: title, start: date, end: date.addingTimeInterval(3600),
                        isAllDay: false, calendar: calendar)
        }
        let start = calendar.startOfDay(for: date)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        return Self(title: title, start: start, end: end, isAllDay: true, calendar: calendar)
    }

    func icsContent(identifier: String = UUID().uuidString, createdAt: Date = Date()) -> String {
        let stamp = Self.utcTimestamp(createdAt)
        let startLine: String
        let endLine: String
        if isAllDay {
            startLine = "DTSTART;VALUE=DATE:\(dayString(start))"
            endLine = "DTEND;VALUE=DATE:\(dayString(end))"
        } else {
            startLine = "DTSTART:\(Self.utcTimestamp(start))"
            endLine = "DTEND:\(Self.utcTimestamp(end))"
        }
        let normalizedTitle = title.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let escapedTitle = normalizedTitle.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: ",", with: "\\,")
            .replacingOccurrences(of: ";", with: "\\;")
        return [
            "BEGIN:VCALENDAR", "VERSION:2.0", "PRODID:-//MenuTools//Text Actions//EN",
            "BEGIN:VEVENT", "UID:\(identifier)@menutools", "DTSTAMP:\(stamp)",
            "SUMMARY:\(escapedTitle)", startLine, endLine, "END:VEVENT", "END:VCALENDAR", ""
        ].map(Self.foldLine).joined(separator: "\r\n")
    }

    func writeTemporaryFile() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("menutools-calendar-\(UUID().uuidString).ics")
        let data = Data(icsContent().utf8)
        guard FileManager.default.createFile(atPath: url.path, contents: data,
                                             attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        return url
    }

    private func dayString(_ date: Date) -> String {
        let components = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", components.year ?? 0, components.month ?? 0, components.day ?? 0)
    }

    private static func utcTimestamp(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter.string(from: date)
    }

    /// iCalendar 每个内容行最多 75 字节；续行以一个空格开头。
    private static func foldLine(_ line: String) -> String {
        var result = ""
        var byteCount = 0
        for scalar in line.unicodeScalars {
            let character = String(scalar)
            let bytes = character.utf8.count
            if byteCount + bytes > 75 {
                result += "\r\n "
                byteCount = 1
            }
            result += character
            byteCount += bytes
        }
        return result
    }
}
