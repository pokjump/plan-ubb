import Foundation

enum PlanError: LocalizedError {
    case badResponse(Int)
    case noData

    var errorDescription: String? {
        switch self {
        case .badResponse(let c): return "Serwer planu zwrócił błąd \(c)."
        case .noData: return "Nie udało się odczytać planu ze strony."
        }
    }
}

struct ScheduleService {
    enum Scope {
        case all
        case around(Int)
    }

    var planID: Int = AppConfig.planID

    private let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: c)
    }()

    static func planURL(planID: Int, week: Int? = nil) -> URL {
        var s = "plan.php?type=0&id=\(planID)&winW=1131&winH=636&loadBG=000000"
        if let week { s += "&w=\(week)" }
        return URL(string: s, relativeTo: AppConfig.baseURL)!.absoluteURL
    }

    func fetchHTML(_ url: URL) async throws -> String {
        var req = URLRequest(url: url)
        req.setValue("Mozilla/5.0 (Macintosh) PlanUBB", forHTTPHeaderField: "User-Agent")
        let (data, resp) = try await session.data(for: req)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 { throw PlanError.badResponse(http.statusCode) }
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    func load(scope: Scope, merging existing: Schedule?) async throws -> Schedule {
        let mainPage = PlanParser.parse(try await fetchHTML(Self.planURL(planID: planID)))
        guard !mainPage.weeks.isEmpty else { throw PlanError.noData }

        let yearStart = mainPage.yearStart ?? Self.guessYearStart()
        let weeks = mainPage.weeks.compactMap { Self.makeWeek($0, yearStart: yearStart) }

        let now = Date()
        let currentIdx = weeks.firstIndex { $0.contains(now) }
            ?? weeks.firstIndex { $0.start > now }
            ?? max(0, weeks.count - 1)
        let targetIDs: [Int]
        switch scope {
        case .all: targetIDs = weeks.map(\.id)
        case .around(let n): targetIDs = weeks[currentIdx...min(weeks.count - 1, currentIdx + n)].map(\.id)
        }

        var pages: [Int: ParsedPage] = [:]
        if let sel = mainPage.selectedWeekID { pages[sel] = mainPage }
        let toFetch = targetIDs.filter { pages[$0] == nil }
        try await withThrowingTaskGroup(of: (Int, ParsedPage).self) { group in
            var iterator = toFetch.makeIterator()
            func addNext() {
                guard let id = iterator.next() else { return }
                group.addTask {
                    let html = try await fetchHTML(Self.planURL(planID: planID, week: id))
                    return (id, PlanParser.parse(html))
                }
            }
            for _ in 0..<4 { addNext() }
            while let (id, page) = try await group.next() {
                pages[id] = page
                addNext()
            }
        }

        var teacherNames = TeacherCache.load()
        let allTeacherIDs = Set(pages.values.flatMap { $0.blocks.flatMap { $0.teachers.map(\.id) } })
        let missing = allTeacherIDs.filter { teacherNames[$0] == nil }
        await withTaskGroup(of: (Int, String?).self) { group in
            for id in missing {
                group.addTask {
                    let url = URL(string: "plan.php?type=10&id=\(id)&winW=1131&winH=636&loadBG=000000", relativeTo: AppConfig.baseURL)!.absoluteURL
                    let html = try? await fetchHTML(url)
                    return (id, html.flatMap(PlanParser.parseTeacherName))
                }
            }
            for await (id, name) in group { if let name { teacherNames[id] = name } }
        }
        TeacherCache.save(teacherNames)

        var lessons: [Lesson] = []
        let cal = AppConfig.calendar
        for id in targetIDs {
            guard let page = pages[id], let week = weeks.first(where: { $0.id == id }) else { continue }
            for b in page.blocks {
                guard let dayDate = cal.date(byAdding: .day, value: b.day, to: week.start),
                      let start = cal.date(byAdding: .minute, value: b.startMinutes, to: dayDate),
                      let end = cal.date(byAdding: .minute, value: b.endMinutes, to: dayDate) else { continue }

                let legend = Self.legendEntry(for: b, in: page)
                let teachers = b.teachers.map { Teacher(code: $0.code, id: $0.id, name: teacherNames[$0.id]) }
                let rooms = b.rooms.map { r in
                    Room(code: r.code, details: page.roomDetails[r.code] ?? pages.values.lazy.compactMap { $0.roomDetails[r.code] }.first)
                }
                var name = legend?.name
                if b.isNotice { name = b.subject }
                lessons.append(Lesson(
                    id: "\(id)-\(b.day)-\(b.startMinutes)-\(b.subject)-\(b.kind)-\(b.rooms.map(\.code).joined())",
                    weekID: id, start: start, end: end,
                    subjectCode: b.subject, subjectName: name, kindCode: b.kind,
                    teachers: teachers, rooms: rooms, colorHex: b.colorHex,
                    note: legend?.note, isNotice: b.isNotice))
            }
        }

        var loaded = Set(targetIDs)
        if let existing, existing.planID == planID {
            lessons += existing.lessons.filter { !loaded.contains($0.weekID) }
            loaded.formUnion(existing.loadedWeekIDs)
        }

        return Schedule(planID: planID,
                        groupName: mainPage.groupName.isEmpty ? (existing?.groupName ?? "") : mainPage.groupName,
                        weeks: weeks,
                        lessons: lessons.sorted { $0.start < $1.start },
                        fetchedAt: Date(),
                        loadedWeekIDs: loaded,
                        breadcrumb: mainPage.breadcrumb.isEmpty ? existing?.breadcrumb : mainPage.breadcrumb)
    }

    private static func legendEntry(for b: ParsedPage.Block, in page: ParsedPage) -> ParsedPage.LegendEntry? {
        let candidates = page.legend.filter { $0.code == b.subject }
        if let exact = candidates.first(where: { $0.day == b.day && $0.startMinutes.map { abs($0 - b.startMinutes) <= 10 } == true }) {
            return exact
        }
        return candidates.first(where: { $0.day == nil }) ?? candidates.first
    }

    static func makeWeek(_ o: ParsedPage.WeekOption, yearStart: Int) -> Week? {
        guard let m = o.label.firstMatch(#"(\d\d)\.(\d\d)-(\d\d)\.(\d\d)"#),
              let d = Int(m[1]), let mo = Int(m[2]) else { return nil }
        let cal = AppConfig.calendar
        let year = mo >= 8 ? yearStart : yearStart + 1
        guard let day = cal.date(from: DateComponents(year: year, month: mo, day: d)) else { return nil }
        let monday = cal.dateInterval(of: .weekOfYear, for: day)?.start ?? day
        guard let end = cal.date(byAdding: .day, value: 7, to: monday) else { return nil }
        return Week(id: o.id, label: o.label, start: monday, end: end)
    }

    static func guessYearStart(_ date: Date = .now) -> Int {
        let c = AppConfig.calendar.dateComponents([.year, .month], from: date)
        return (c.month ?? 1) >= 8 ? (c.year ?? 2026) : (c.year ?? 2026) - 1
    }
}

enum ScheduleCache {
    static var directory: URL {
        if let g = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: AppConfig.appGroup) {
            return g
        }
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PlanUBB")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static var fileURL: URL { directory.appendingPathComponent("schedule.json") }

    static func load() -> Schedule? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        let dec = JSONDecoder()
        dec.dateDecodingStrategy = .secondsSince1970
        return try? dec.decode(Schedule.self, from: data)
    }

    static func save(_ s: Schedule) {
        let enc = JSONEncoder()
        enc.dateEncodingStrategy = .secondsSince1970
        if let data = try? enc.encode(s) { try? data.write(to: fileURL, options: .atomic) }
    }
}

enum TeacherCache {
    static var fileURL: URL { ScheduleCache.directory.appendingPathComponent("teachers.json") }

    static func load() -> [Int: String] {
        guard let data = try? Data(contentsOf: fileURL),
              let dict = try? JSONDecoder().decode([String: String].self, from: data) else { return [:] }
        return Dictionary(uniqueKeysWithValues: dict.compactMap { k, v in Int(k).map { ($0, v) } })
    }

    static func save(_ d: [Int: String]) {
        let dict = Dictionary(uniqueKeysWithValues: d.map { (String($0.key), $0.value) })
        if let data = try? JSONEncoder().encode(dict) { try? data.write(to: fileURL, options: .atomic) }
    }
}
