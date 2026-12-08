import SwiftUI

struct MenuBarLabel: View {
    @EnvironmentObject var store: ScheduleStore

    var body: some View {
        if let s = store.schedule {
            if let cur = s.current(at: store.now) {
                Text("\(cur.subjectCode) \(cur.roomsText) • \(Fmt.time.string(from: cur.end))")
            } else if let next = s.upcoming(after: store.now, limit: 1).first,
                      AppConfig.calendar.isDate(next.start, inSameDayAs: store.now) {
                Text("\(next.subjectCode) \(Fmt.time.string(from: next.start)) \(next.roomsText)")
            } else {
                Image(systemName: "calendar")
            }
        } else {
            Image(systemName: "calendar")
        }
    }
}

struct MenuBarView: View {
    @EnvironmentObject var store: ScheduleStore
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let s = store.schedule, let focus = s.focusDay(at: store.now) {
                Text(Fmt.dayTitle(focus.day, now: store.now)).font(.headline)
                ForEach(focus.lessons) { l in
                    HStack(alignment: .top, spacing: 8) {
                        RoundedRectangle(cornerRadius: 2).fill(l.color).frame(width: 4)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(l.title).font(.callout.weight(.semibold))
                            Text("\(Fmt.range(l)) • \(l.roomsText) • \(l.kindName)").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if l.isOngoing(at: store.now) && !l.isNotice { Text("TERAZ").font(.caption2.bold()).foregroundStyle(l.color) }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .opacity(l.end <= store.now ? 0.5 : 1)
                }
            } else {
                Text(store.isLoading ? "Pobieram plan…" : "Brak nadchodzących zajęć").foregroundStyle(.secondary)
            }
            Divider()
            HStack {
                Button("Otwórz plan") { WindowOpener.shared.showMain() }
                    .keyboardShortcut(.defaultAction)
                Button("Odśwież") { Task { await store.refresh() } }.disabled(store.isLoading)
                Spacer()
                SettingsLink { Image(systemName: "gearshape") }
                    .simultaneousGesture(TapGesture().onEnded { NSApp.activate(ignoringOtherApps: true) })
                    .help("Ustawienia")
                Button("Zakończ") { NSApp.terminate(nil) }
            }
            if let s = store.schedule {
                Text("Aktualizacja: \(Fmt.stamp.string(from: s.fetchedAt))").font(.caption2).foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(width: 340)
    }
}

struct SettingsView: View {
    @EnvironmentObject var store: ScheduleStore
    @State private var input = ""

    var body: some View {
        Form {
            Section {
                TextField("Link do planu lub ID", text: $input)
                Text("Wklej link z plany.ubb.edu.pl (np. plan.php?type=0&id=146185…) albo samo ID grupy.")
                    .font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("Aktualne ID: \(AppConfig.planID)").foregroundStyle(.secondary)
                    Spacer()
                    Button("Zapisz") {
                        if let id = Self.extractID(input) { store.changePlan(to: id) }
                    }
                    .disabled(Self.extractID(input) == nil)
                }
            }
            if let s = store.schedule {
                Section {
                    LabeledContent("Grupa", value: s.groupName)
                    LabeledContent("Tygodni", value: "\(s.weeks.count)")
                    LabeledContent("Zajęć", value: "\(s.lessons.filter { !$0.isNotice }.count)")
                    LabeledContent("Ostatnia aktualizacja", value: Fmt.stamp.string(from: s.fetchedAt))
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .onAppear { input = String(AppConfig.planID) }
    }

    static func extractID(_ s: String) -> Int? {
        let t = s.trimmed
        if let v = Int(t), v > 0 { return v }
        if let m = t.firstMatch(#"[?&]id=(\d+)"#) { return Int(m[1]) }
        return nil
    }
}
