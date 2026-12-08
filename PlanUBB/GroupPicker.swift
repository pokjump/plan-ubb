import SwiftUI

@MainActor
final class GroupPickerModel: ObservableObject {
    struct Level: Identifiable {
        let id = UUID()
        var title: String
        var options: [GroupNode]
        var selection: GroupNode?
    }

    @Published var levels: [Level] = []
    @Published var isLoading = false
    @Published var errorMessage: String?
    private var started = false

    var chosen: GroupNode? {
        guard let last = levels.last(where: { $0.selection != nil })?.selection, last.isGroup else { return nil }
        return last
    }

    var breadcrumb: [String] { levels.compactMap { $0.selection?.name } }

    func start() async {
        guard !started else { return }
        started = true
        await load { [Level(title: "Wydział", options: try await GroupTree.roots())] }
    }

    func select(id: Int?, at index: Int) async {
        guard levels.indices.contains(index) else { return }
        let node = levels[index].options.first { $0.id == id }
        levels = Array(levels.prefix(index + 1))
        levels[index].selection = node
        guard let node, node.hasChildren else { return }

        var children: [GroupNode] = []
        await load { children = try await GroupTree.children(of: node); return nil }
        guard levels.count == index + 1, levels[index].selection == node, !children.isEmpty else { return }
        levels.append(Level(title: Self.title(for: children, depth: index + 1), options: children))
        if children.count == 1 { await select(id: children[0].id, at: index + 1) }
    }

    private func load(_ work: () async throws -> [Level]?) async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            if let l = try await work() { levels = l }
        } catch {
            errorMessage = "Nie udało się pobrać listy grup: \(error.localizedDescription)"
            started = false
        }
    }

    static func title(for nodes: [GroupNode], depth: Int) -> String {
        if nodes.allSatisfy(\.isGroup) { return "Grupa" }
        let names = nodes.map(\.prettyName)
        if names.allSatisfy({ $0.hasPrefix("Semestr") }) { return "Semestr" }
        if names.allSatisfy({ $0.hasSuffix("stopień") }) { return "Stopień" }
        if names.allSatisfy({ $0.hasPrefix("Specjalność") }) { return "Specjalność" }
        switch depth {
        case 1: return "Tryb studiów"
        case 2: return "Kierunek"
        default: return "Grupa / specjalność"
        }
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: ScheduleStore
    @StateObject private var picker = GroupPickerModel()
    @State private var input = ""

    var body: some View {
        Form {
            Section("Obecna grupa") {
                if let s = store.schedule {
                    GroupLabel(info: s.groupInfo)
                } else {
                    Text("Plan nr \(AppConfig.planID)").foregroundStyle(.secondary)
                }
            }

            Section {
                ForEach(Array(picker.levels.enumerated()), id: \.element.id) { index, level in
                    Picker(level.title, selection: Binding<Int?>(
                        get: { level.selection?.id },
                        set: { newID in Task { await picker.select(id: newID, at: index) } }
                    )) {
                        Text("Wybierz…").tag(Int?.none)
                        ForEach(level.options) { node in
                            Text(node.prettyName).tag(Int?.some(node.id))
                        }
                    }
                }
                if picker.isLoading {
                    HStack { ProgressView().controlSize(.small); Text("Wczytuję…").foregroundStyle(.secondary) }
                }
                if let err = picker.errorMessage {
                    HStack {
                        Text(err).foregroundStyle(.red).font(.caption)
                        Spacer()
                        Button("Ponów") { Task { await picker.start() } }
                    }
                }
                if let group = picker.chosen {
                    HStack(alignment: .center) {
                        GroupLabel(info: GroupInfo(code: group.name, breadcrumb: picker.breadcrumb))
                        Spacer()
                        Button(group.id == AppConfig.planID ? "Wybrana" : "Ustaw") {
                            store.changePlan(to: group.id)
                        }
                        .buttonStyle(.borderedProminent)
                        .disabled(group.id == AppConfig.planID)
                    }
                }
            } header: {
                Text("Wybierz z listy")
            } footer: {
                Text("Ta sama lista co na plany.ubb.edu.pl, w zakładce Grupy.").font(.caption).foregroundStyle(.secondary)
            }

            Section {
                HStack {
                    TextField("Link do planu lub ID", text: $input)
                        .onSubmit(applyInput)
                    Button("Ustaw", action: applyInput).disabled(Self.extractID(input) == nil)
                }
            } header: {
                Text("Albo podaj ID")
            } footer: {
                Text("Wklej link z plany.ubb.edu.pl (np. plan.php?type=0&id=146185) albo samo ID.")
                    .font(.caption).foregroundStyle(.secondary)
            }

            if let s = store.schedule {
                Section("Dane") {
                    LabeledContent("ID planu", value: String(s.planID))
                    LabeledContent("Kod grupy", value: s.groupName)
                    LabeledContent("Zajęć w semestrze", value: "\(s.lessons.filter { !$0.isNotice }.count)")
                    LabeledContent("Ostatnia aktualizacja", value: Fmt.stamp.string(from: s.fetchedAt))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 540)
        .frame(minHeight: 520)
        .task { await picker.start() }
        .onAppear { input = String(AppConfig.planID) }
    }

    private func applyInput() {
        if let id = Self.extractID(input) { store.changePlan(to: id) }
    }

    static func extractID(_ s: String) -> Int? {
        let t = s.trimmed
        if let v = Int(t), v > 0 { return v }
        if let m = t.firstMatch(#"[?&]id=(\d+)"#) { return Int(m[1]) }
        return nil
    }
}

struct GroupLabel: View {
    let info: GroupInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(info.title).font(.headline)
            Text(info.details).foregroundStyle(.secondary)
            if let f = info.faculty {
                Text([f, info.mode].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.tertiary)
            }
        }
    }
}
