import Foundation
import SwiftUI

enum AppConfig {
    static let appGroup = "YMC38X248V.planubb"
    static let defaultPlanID = 146185
    static let baseURL = URL(string: "https://plany.ubb.edu.pl/")!
    static let widgetKind = "PlanUBBWidget"
    static let staleInterval: TimeInterval = 3 * 3600

    static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroup) ?? .standard
    }

    static var planID: Int {
        get {
            let v = defaults.integer(forKey: "planID")
            return v > 0 ? v : defaultPlanID
        }
        set { defaults.set(newValue, forKey: "planID") }
    }

    static var timeZone: TimeZone { TimeZone(identifier: "Europe/Warsaw") ?? .current }

    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = timeZone
        c.locale = Locale(identifier: "pl_PL")
        c.firstWeekday = 2
        return c
    }
}

struct Teacher: Codable, Hashable {
    var code: String
    var id: Int?
    var name: String?

    var displayName: String { name ?? code }
}

struct Room: Codable, Hashable {
    var code: String
    var details: String?
}

struct Lesson: Codable, Hashable, Identifiable {
    var id: String
    var weekID: Int
    var start: Date
    var end: Date
    var subjectCode: String
    var subjectName: String?
    var kindCode: String
    var teachers: [Teacher]
    var rooms: [Room]
    var colorHex: String?
    var note: String?
    var isNotice: Bool = false

    var title: String { subjectName ?? subjectCode }
    var kindName: String { isNotice ? "Komunikat" : LessonKind.name(for: kindCode) }
    var roomsText: String { rooms.map(\.code).joined(separator: ", ") }
    var teachersText: String { teachers.map(\.displayName).joined(separator: ", ") }

    var color: Color { isNotice ? .red : (Color(hex: colorHex) ?? LessonKind.color(for: kindCode)) }

    func isOngoing(at date: Date) -> Bool { start <= date && date < end }
}

struct Week: Codable, Hashable, Identifiable {
    var id: Int
    var label: String
    var start: Date
    var end: Date

    func contains(_ date: Date) -> Bool { start <= date && date < end }
}

struct Schedule: Codable {
    var planID: Int
    var groupName: String
    var weeks: [Week]
    var lessons: [Lesson]
    var fetchedAt: Date
    var loadedWeekIDs: Set<Int> = []
    var breadcrumb: [String]? = nil

    var groupInfo: GroupInfo { GroupInfo(code: groupName, breadcrumb: breadcrumb ?? []) }

    func lessons(on day: Date) -> [Lesson] {
        let cal = AppConfig.calendar
        return lessons.filter { cal.isDate($0.start, inSameDayAs: day) }.sorted { $0.start < $1.start }
    }

    func lessons(in week: Week) -> [Lesson] {
        lessons.filter { week.contains($0.start) }.sorted { $0.start < $1.start }
    }

    func week(containing date: Date) -> Week? { weeks.first { $0.contains(date) } }

    func defaultWeek(for date: Date = .now) -> Week? {
        guard let w = week(containing: date) ?? weeks.first(where: { $0.start > date }) ?? weeks.last else { return nil }
        let wd = AppConfig.calendar.component(.weekday, from: date)
        if w.contains(date), wd == 1 || wd == 7,
           !lessons.contains(where: { $0.end > date && w.contains($0.start) }),
           let idx = weeks.firstIndex(of: w), idx + 1 < weeks.count {
            return weeks[idx + 1]
        }
        return w
    }

    func current(at date: Date) -> Lesson? {
        lessons.filter { !$0.isNotice && $0.isOngoing(at: date) }.sorted { $0.start < $1.start }.first
    }

    func upcoming(after date: Date, limit: Int = 50) -> [Lesson] {
        Array(lessons.filter { !$0.isNotice && $0.start > date }.sorted { $0.start < $1.start }.prefix(limit))
    }

    func focusDay(at date: Date) -> (day: Date, lessons: [Lesson])? {
        let today = lessons(on: date)
        if today.contains(where: { !$0.isNotice && $0.end > date }) { return (date, today) }
        guard let next = upcoming(after: date, limit: 1).first else { return nil }
        return (next.start, lessons(on: next.start))
    }
}

enum LessonKind {
    static func name(for code: String) -> String {
        switch code.lowercased() {
        case "wyk", "w": return "Wykład"
        case "lab", "l": return "Laboratorium"
        case "ćw", "cw", "ćwi", "c": return "Ćwiczenia"
        case "lek": return "Lektorat"
        case "proj", "p", "pro": return "Projekt"
        case "sem", "s": return "Seminarium"
        case "konw", "kon": return "Konwersatorium"
        case "wf": return "Wychowanie fizyczne"
        case "e-l", "el": return "E-learning"
        case "egz": return "Egzamin"
        case "zal": return "Zaliczenie"
        default: return code
        }
    }

    static func color(for code: String) -> Color {
        switch code.lowercased() {
        case "wyk": return .green
        case "lab": return .blue
        case "lek": return .orange
        case "ćw", "cw": return .purple
        case "proj": return .pink
        default: return .gray
        }
    }
}

extension Color {
    init?(hex: String?) {
        guard var s = hex?.trimmingCharacters(in: .whitespaces), !s.isEmpty else { return nil }
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6, let v = UInt32(s, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255)
    }
}

enum Fmt {
    private static func make(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "pl_PL")
        f.timeZone = AppConfig.timeZone
        f.dateFormat = format
        return f
    }
    static let time = make("HH:mm")
    static let dayLong = make("EEEE, d MMMM")
    static let dayShort = make("EEE d.MM")
    static let weekday = make("EEEE")
    static let dateShort = make("d.MM")
    static let stamp = make("d.MM HH:mm")

    static func range(_ l: Lesson) -> String { "\(time.string(from: l.start))–\(time.string(from: l.end))" }

    static func dayTitle(_ date: Date, now: Date = .now) -> String {
        let cal = AppConfig.calendar
        if cal.isDate(date, inSameDayAs: now) { return "Dziś" }
        if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(date, inSameDayAs: t) { return "Jutro" }
        return dayLong.string(from: date).capitalizedFirst
    }
}

extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
