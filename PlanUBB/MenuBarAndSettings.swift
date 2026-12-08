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
            if let s = store.schedule {
                Text(s.groupInfo.full).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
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
