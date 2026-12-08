import Foundation

struct GroupNode: Identifiable, Hashable {
    var id: Int
    var name: String
    var childType: String?
    var childLink: String?
    var planType: Int?

    var hasChildren: Bool { childType != nil }
    var isGroup: Bool { planType == 0 }
}

enum GroupTree {
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    private static func get(_ path: String) async throws -> String {
        let url = URL(string: path, relativeTo: AppConfig.baseURL)!.absoluteURL
        let (data, resp) = try await session.data(from: url)
        if let http = resp as? HTTPURLResponse, http.statusCode != 200 { throw PlanError.badResponse(http.statusCode) }
        return String(decoding: data, as: UTF8.self)
    }

    static func roots() async throws -> [GroupNode] {
        let html = try await get("left_menu.php")
        return html.allMatches(#"branch\(\s*(\d+)\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*'([^']*)'\s*\)"#).compactMap { m in
            guard let id = Int(m[2]) else { return nil }
            return GroupNode(id: id, name: m[4].htmlDecoded.trimmed, childType: m[1], childLink: m[3], planType: nil)
        }
    }

    static func children(of node: GroupNode) async throws -> [GroupNode] {
        guard let type = node.childType else { return [] }
        let html = try await get("left_menu_feed.php?type=\(type)&branch=\(node.id)&link=\(node.childLink ?? "0")&bOne=1&iPos=1")
        return parseItems(html)
    }

    static func parseItems(_ html: String) -> [GroupNode] {
        var result: [GroupNode] = []
        for item in html.allMatches(#"<li[^>]*>(.*?)(?=<li|</ul>|$)"#) {
            let s = item[1]
            let branch = s.firstMatch(#"get_left_tree_branch\(\s*'(\d+)'\s*,\s*'[^']*'\s*,\s*'[^']*'\s*,\s*'([^']*)'\s*,\s*'([^']*)'"#)
            let link = s.firstMatch(#"href="plan\.php\?type=(\d+)&(?:amp;)?id=(\d+)"[^>]*>([^<]*)<"#)
            let id = Int(link?[2] ?? "") ?? Int(branch?[1] ?? "")
            guard let id else { continue }
            let name = (link?[3] ?? s.strippingTags).htmlDecoded.trimmed
            guard !name.isEmpty else { continue }
            result.append(GroupNode(id: id, name: name, childType: branch?[2], childLink: branch?[3],
                                    planType: link.flatMap { Int($0[1]) }))
        }
        return result
    }
}

struct GroupInfo: Equatable {
    var faculty: String?
    var mode: String?
    var field: String?
    var degree: String?
    var semester: Int?
    var group: String?
    var specialization: String?
    var code: String

    init(code: String, breadcrumb: [String] = []) {
        self.code = code
        var crumbs = breadcrumb.map(\.trimmed).filter { !$0.isEmpty }
        if crumbs.first?.lowercased() == "grupy" { crumbs.removeFirst() }
        faculty = crumbs.first { $0.lowercased().hasPrefix("wydział") }
        mode = crumbs.first { ["stacjonarne", "niestacjonarne"].contains(where: $0.lowercased().hasPrefix) }
        if let modeIdx = crumbs.firstIndex(where: { $0 == mode }), modeIdx + 1 < crumbs.count {
            field = Self.cleanField(crumbs[modeIdx + 1])
        }
        for c in crumbs {
            if let m = c.firstMatch(#"\b(I{1,3}|jednolite)\s*stopie[ńn]"#) { degree = "\(m[1]) stopień"; break }
            if c.lowercased().contains("jednolite") { degree = "Jednolite magisterskie"; break }
        }

        let parts = code.split(separator: "/").map(String.init)
        var groupNo: String?, sub: String?, spec: [String] = []
        var afterSem = false
        for p in parts {
            if let m = p.firstMatch(#"^(\d+)\s*sem$"#) { semester = Int(m[1]); afterSem = true; continue }
            guard afterSem else {
                if degree == nil, let m = p.firstMatch(#"^(I{1,3})st$"#) { degree = "\(m[1]) stopień" }
                continue
            }
            if let m = p.firstMatch(#"^(\d+)\s*gr\.?$"#) { groupNo = m[1] }
            else if p.count <= 2, p == p.lowercased(), p.first?.isLetter == true { sub = p }
            else { spec.append(p) }
        }
        if let g = groupNo { group = g + (sub ?? "") } else if let s = sub { group = s }
        specialization = spec.isEmpty ? nil : spec.joined(separator: "/")
    }

    static func cleanField(_ s: String) -> String {
        s.replacingOccurrences(of: #"\s+(S|NW|NZ|N|ST)$"#, with: "", options: .regularExpression).trimmed
    }

    var title: String {
        let t = [field, degree].compactMap { $0 }.joined(separator: ", ")
        return t.isEmpty ? code : t
    }

    var details: String {
        var p: [String] = []
        if let s = semester { p.append("Semestr \(s)") }
        if let g = group { p.append("Grupa \(g)") }
        if let s = specialization { p.append("spec. \(s)") }
        return p.isEmpty ? code : p.joined(separator: " · ")
    }

    var full: String { "\(title) · \(details)" }
}

extension GroupNode {
    var prettyName: String {
        let n = name
        if n.contains("/"), let m = n.firstMatch(#"(I{1,3})\s*stopie[ńn]"#) { return "\(m[1]) stopień" }
        guard n.contains("/") else { return GroupInfo.cleanField(n) }
        let info = GroupInfo(code: n)
        let last = n.split(separator: "/").last.map(String.init) ?? n
        if isGroup {
            var p: [String] = []
            if let g = info.group { p.append("Grupa \(g)") }
            if let s = info.specialization { p.append("spec. \(s)") }
            return p.isEmpty ? last : p.joined(separator: ", ")
        }
        if last.firstMatch(#"^\d+\s*sem$"#) != nil, let s = info.semester { return "Semestr \(s)" }
        guard info.semester != nil else { return last }
        switch (info.group, info.specialization) {
        case let (g?, s?): return "Grupa \(g), spec. \(s)"
        case let (g?, nil): return "Grupa \(g)"
        case let (nil, s?): return "Specjalność \(s)"
        default: return last
        }
    }
}
