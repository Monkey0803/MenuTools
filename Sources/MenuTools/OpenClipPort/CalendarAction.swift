// CalendarAction.swift
// Adapted from OpenClip Sources/Core/Actions/Builtin/CalendarAction.swift,
// commit da0528352c124a5f8bd0b17f95bc827630e68788.
// Copyright (c) 2026 Ganesh M and OpenClip Contributors. AGPL-3.0.
// The MenuTools adapter uses its private, all-day-aware ICS writer for native events.
import Foundation

enum OpenClipCalendarProvider: String, CaseIterable, Codable, Sendable {
    case native, busycal, fantastical, apple, google

    var titleKey: String { "textAction.calendarProvider.\(rawValue)" }
}

enum OpenClipCalendarError: Error {
    case noDate
}

struct OpenClipCalendarAction {
    let provider: OpenClipCalendarProvider

    func isEnabled(for text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= 300 else { return false }
        return TextActionCalendarDraft.make(from: trimmed) != nil
    }

    func destination(for selectedText: String) throws -> URL {
        let text = selectedText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let draft = TextActionCalendarDraft.make(from: text) else {
            throw OpenClipCalendarError.noDate
        }

        switch provider {
        case .google:
            return makeGoogleCalendarURL(title: text, startDate: draft.start, endDate: draft.end,
                                         isAllDay: draft.isAllDay, calendar: draft.calendar)

        case .busycal:
            if let encoded = text.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed),
               let url = URL(string: "busycalevent://new/\(encoded)") {
                return url
            }
            return try draft.writeTemporaryFile()

        case .fantastical:
            if let encoded = text.addingPercentEncoding(withAllowedCharacters: Self.queryValueAllowed),
               let url = URL(string: "x-fantastical3://parse?sentence=\(encoded)") {
                return url
            }
            return try draft.writeTemporaryFile()

        case .apple, .native:
            return try draft.writeTemporaryFile()
        }
    }

    private static var queryValueAllowed: CharacterSet {
        CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
    }

    private func makeGoogleCalendarURL(title: String, startDate: Date, endDate: Date,
                                       isAllDay: Bool, calendar: Calendar) -> URL {
        let dates: String
        if isAllDay {
            dates = "\(formatDay(startDate, calendar: calendar))/\(formatDay(endDate, calendar: calendar))"
        } else {
            dates = "\(formatDateForGCal(startDate))/\(formatDateForGCal(endDate))"
        }

        var components = URLComponents(string: "https://calendar.google.com/calendar/render")!
        components.queryItems = [
            URLQueryItem(name: "action", value: "TEMPLATE"),
            URLQueryItem(name: "text", value: title),
            URLQueryItem(name: "dates", value: dates)
        ]
        return components.url ?? URL(string: "https://calendar.google.com")!
    }

    private func formatDay(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    private func formatDateForGCal(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyyMMdd'T'HHmmss'Z'"
        return formatter.string(from: date)
    }
}
