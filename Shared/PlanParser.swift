import Foundation

struct ParsedPage {
    struct WeekOption { var id: Int; var label: String; var selected: Bool }
    struct LegendEntry { var code: String; var day: Int?; var startMinutes: Int?; var name: String; var note: String? }
    struct Block {
        var day: Int
        var startMinutes: Int
        var endMinutes: Int
        var subject: String
        var kind: String
        var isNotice: Bool
        var teachers: [(code: String, id: Int)]
        var rooms: [(code: String, id: Int)]
        var colorHex: String?
    }

    var groupName: String = ""
    var breadcrumb: [String] = []
    var weekLabel: String?
    var yearStart: Int?
    var weeks: [WeekOption] = []
    var legend: [LegendEntry] = []
    var roomDetails: [String: String] = [:]
    var blocks: [Block] = []

    var selectedWeekID: Int? { weeks.first(where: \.selected)?.id }
}

enum PlanParser {
    static let dayNames = ["poniedziałek", "wtorek", "środa", "czwartek", "piątek", "sobota", "niedziela"]

    static func parse(_ html: String) -> ParsedPage {
        var page = ParsedPage()

        if let m = html.firstMatch(#"Plan zaj[^-<]*-\s*(.*?),\s*tydzie[^ ]*\s+(\d\d\.\d\d-\d\d\.\d\d),\s*rok\s+(\d{4})"#) {
            page.groupName = m[1].trimmed
            page.weekLabel = m[2]
            page.yearStart = Int(m[3])
        } else if let m = html.firstMatch(#"Plan zaj[^-<]*-\s*([^<,]*)"#) {
            page.groupName = m[1].trimmed
        }

        if let m = html.firstMatch(#"<div class=\"?title\"?[^>]*>\s*(Grupy\s*\\[^<]*?)\s*</div>"#) {
            page.breadcrumb = m[1].htmlDecoded.components(separatedBy: "\\").map(\.trimmed).filter { !$0.isEmpty }
        }

        if let sel = html.firstMatch(#"<select id="wBWeek"[^>]*>(.*?)</select>"#) {
            for m in sel[1].allMatches(#"<option value="(\d+)"\s*(selected)?\s*>\s*([^<]*?)\s*</option>"#) {
                guard let id = Int(m[1]), id > 0 else { continue }
                page.weeks.append(.init(id: id, label: m[3], selected: !m[2].isEmpty))
            }
        }

        let rows = html.allMatches(#"<div class="cd" style="top: (\d+)px; left: (\d+)px; width: \d+px; height: (\d+)px; line-height: \d+px;">\s*(\d\d):(\d\d)-"#)
        var gridTop = 214.0, gridHour = 8, pxPerHour = 45.0
        if let first = rows.first, let t = Double(first[1]), let h = Int(first[4]) {
            gridTop = t; gridHour = h
            let tops = Array(Set(rows.compactMap { Double($0[1]) })).sorted()
            if tops.count > 1 { pxPerHour = tops[1] - tops[0] }
            else if let hh = Double(first[3]) { pxPerHour = hh + 2 }
        }
        let pxPerMinute = pxPerHour / 60

        var columns: [(left: Double, width: Double, day: Int)] = []
        for m in html.allMatches(#"<div class="cd" style="top: \d+px; left: (\d+)px; width: (\d+)px; height: \d+px;">\s*([^<]+?)\s*</div>"#) {
            if let d = dayNames.firstIndex(of: m[3].lowercased()), let l = Double(m[1]), let w = Double(m[2]) {
                columns.append((l, w, d))
            }
        }

        if let leg = html.firstMatch(#"id="legend"(.*?)</div>\s*</div>"#)?[1] {
            for m in leg.allMatches(#"<strong>(.*?)</strong>\s*(?:\(([^)]*)\))?\s*-\s*(.*?)(?=<br|<hr|</div>|$)"#) {
                let code = m[1].htmlDecoded.trimmed
                var text = m[3].htmlDecoded.trimmed
                var note: String?
                var day: Int?, start: Int?
                if !m[2].isEmpty {
                    let q = m[2].lowercased()
                    day = dayNames.firstIndex { q.contains($0) }
                    if let t = q.firstMatch(#"(\d{1,2}):(\d\d)"#), let h = Int(t[1]), let mi = Int(t[2]) { start = h * 60 + mi }
                    if let r = text.range(of: ", ") {
                        note = String(text[r.upperBound...]).trimmed
                        text = String(text[..<r.lowerBound])
                    }
                }
                page.legend.append(.init(code: code, day: day, startMinutes: start, name: text, note: note))
            }
            if let roomsPart = leg.components(separatedBy: "<hr />").last, !roomsPart.contains("<strong>") {
                var lastCode: String?
                let lines = roomsPart.replacingOccurrences(of: "<br />", with: "\n").strippingTags.htmlDecoded
                for line in lines.components(separatedBy: .newlines).map(\.trimmed) where !line.isEmpty {
                    if let m = line.firstMatch(#"^(\S+)\s+-\s+(.*)$"#) {
                        lastCode = m[1]; page.roomDetails[m[1]] = m[2].trimmed
                    } else if let c = lastCode {
                        page.roomDetails[c, default: ""] += " " + line
                    }
                }
            }
        }

        for m in html.allMatches(#"<div id="course_\d+"[^>]*?style="([^"]*)"[^>]*>(.*?)</div>"#) {
            let style = m[1]
            guard let top = style.firstMatch(#"top:\s*(\d+)px"#).flatMap({ Double($0[1]) }),
                  let left = style.firstMatch(#"left:\s*(\d+)px"#).flatMap({ Double($0[1]) }),
                  let height = style.firstMatch(#"height:\s*(\d+)px"#).flatMap({ Double($0[1]) })
            else { continue }
            if style.contains("display: none") { continue }

            let day = columns.first(where: { left >= $0.left - 1 && left < $0.left + $0.width + 1 })?.day
                ?? max(0, Int((left - 88) / 192))

            let start = roundTo5(Double(gridHour * 60) + (top - gridTop - 1) / pxPerMinute)
            let duration = roundTo5((height + pxPerHour / 4) / pxPerMinute)
            var startMin = start, endMin = start + max(duration, 15)

            let inner = m[2].replacingOccurrences(of: #"<img[^>]*>"#, with: "", options: .regularExpression)
            let parts = inner.components(separatedBy: "<br />")
            let head = (parts.first ?? "").strippingTags.htmlDecoded.trimmed
            guard !head.isEmpty else { continue }

            let headParts = head.components(separatedBy: ",").map(\.trimmed)
            let isNotice = headParts.count < 2
            let subject = isNotice ? head : headParts[0]
            let kind = isNotice ? "" : headParts[1]

            let teachers = inner.allMatches(#"type=10&(?:amp;)?id=(\d+)"\s*>([^<]+)</a>"#).compactMap { t in Int(t[1]).map { (t[2].htmlDecoded.trimmed, $0) } }
            let rooms = inner.allMatches(#"type=20&(?:amp;)?id=(\d+)"\s*>([^<]+)</a>"#).compactMap { r in Int(r[1]).map { (r[2].htmlDecoded.trimmed, $0) } }

            if let t = inner.firstMatch(#"(\d{1,2}):(\d\d)\s*-\s*(\d{1,2}):(\d\d)"#),
               let h1 = Int(t[1]), let m1 = Int(t[2]), let h2 = Int(t[3]), let m2 = Int(t[4]) {
                startMin = h1 * 60 + m1; endMin = h2 * 60 + m2
            }
            let color = style.firstMatch(#"background-color:\s*(#[0-9a-fA-F]{6})"#)?[1]

            page.blocks.append(.init(day: day, startMinutes: startMin, endMinutes: endMin, subject: subject, kind: kind,
                                     isNotice: isNotice, teachers: teachers, rooms: rooms, colorHex: color))
        }
        return page
    }

    static func parseTeacherName(_ html: String) -> String? {
        guard let m = html.firstMatch(#"Plan zaj[^-<]*-\s*(.*?),\s*tydzie"#) else { return nil }
        let n = m[1].htmlDecoded.trimmed
        return n.isEmpty ? nil : n
    }

    private static func roundTo5(_ v: Double) -> Int { Int((v / 5).rounded()) * 5 }
}

extension String {
    func allMatches(_ pattern: String) -> [[String]] {
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else { return [] }
        let ns = self as NSString
        return re.matches(in: self, range: NSRange(location: 0, length: ns.length)).map { m in
            (0..<m.numberOfRanges).map { i in
                let r = m.range(at: i)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
        }
    }

    func firstMatch(_ pattern: String) -> [String]? { allMatches(pattern).first }

    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }

    var strippingTags: String { replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression) }

    var htmlDecoded: String {
        var s = self
        let map = ["&nbsp;": " ", "&quot;": "\"", "&#39;": "'", "&apos;": "'", "&lt;": "<", "&gt;": ">", "&bdquo;": "„", "&rdquo;": "”", "&ndash;": "–", "&oacute;": "ó", "&Oacute;": "Ó"]
        for (k, v) in map { s = s.replacingOccurrences(of: k, with: v) }
        for m in s.allMatches(#"&#(\d+);"#) {
            if let c = Int(m[1]).flatMap(UnicodeScalar.init) { s = s.replacingOccurrences(of: m[0], with: String(Character(c))) }
        }
        return s.replacingOccurrences(of: "&amp;", with: "&")
    }
}
