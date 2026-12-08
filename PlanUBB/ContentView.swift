import SwiftUI
import AppKit

struct ContentView: View {
    @EnvironmentObject var store: ScheduleStore

    var body: some View {
        VStack(spacing: 0) {
            if let s = store.schedule {
                NowBanner(schedule: s, now: store.now)
                    .padding(.horizontal, 16).padding(.top, 12)
                if let week = store.selectedWeek {
                    WeekView(schedule: s, week: week, now: store.now)
                } else {
                    Spacer()
                }
            } else if store.isLoading {
                ProgressView("Pobieram plan ze strony…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ContentUnavailableView {
                    Label("Brak planu", systemImage: "calendar.badge.exclamationmark")
                } description: {
                    Text(store.errorMessage ?? "Nie udało się pobrać planu.")
                } actions: {
                    Button("Spróbuj ponownie") { Task { await store.refresh() } }
                }
            }
        }
        .navigationTitle(store.schedule?.groupInfo.title ?? "Plan UBB")
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
    }

    private var subtitle: String {
        guard let w = store.selectedWeek else { return "" }
        var s = "Tydzień \(w.label)"
        if w.contains(store.now) { s += " (bieżący)" }
        if let info = store.schedule?.groupInfo { s = "\(info.details) · \(s)" }
        return s
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { store.shiftWeek(-1) } label: { Image(systemName: "chevron.left") }.help("Poprzedni tydzień")
            Button("Dziś") { store.goToToday() }.help("Przejdź do bieżącego tygodnia")
            Button { store.shiftWeek(1) } label: { Image(systemName: "chevron.right") }.help("Następny tydzień")
        }
        ToolbarItemGroup(placement: .primaryAction) {
            if let s = store.schedule {
                Picker("Tydzień", selection: Binding(get: { store.selectedWeek?.id ?? 0 }, set: { store.selectedWeekID = $0 })) {
                    ForEach(s.weeks) { w in
                        Text(w.contains(store.now) ? "\(w.label) • teraz" : w.label).tag(w.id)
                    }
                }
                .frame(width: 170)
            }
            if let err = store.errorMessage, store.schedule != nil {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).help(err)
            }
            ControlGroup {
                RefreshButton(isLoading: store.isLoading, fetchedAt: store.schedule?.fetchedAt) {
                    Task { await store.refresh() }
                }
                Button {
                    NSWorkspace.shared.open(ScheduleService.planURL(planID: AppConfig.planID, week: store.selectedWeek?.id))
                } label: {
                    Label("Otwórz na stronie", systemImage: "arrow.up.right.square")
                }
                .help("Otwórz ten tydzień na plany.ubb.edu.pl")
            }
        }
    }
}

struct NowBanner: View {
    let schedule: Schedule
    let now: Date

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let cur = schedule.current(at: now) {
                tile(title: "Teraz", lesson: cur, trailing: "do końca \(minutesText(cur.end.timeIntervalSince(now)))")
            }
            if let next = schedule.upcoming(after: now, limit: 1).first {
                tile(title: "Następne", lesson: next, trailing: relative(next.start))
            }
            if schedule.current(at: now) == nil && schedule.upcoming(after: now, limit: 1).isEmpty {
                Label("Brak nadchodzących zajęć", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                Spacer()
            }
        }
    }

    private func tile(title: String, lesson l: Lesson, trailing: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 3).fill(l.color).frame(width: 5)
            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text(title.uppercased()).font(.caption.bold()).foregroundStyle(l.color)
                    Spacer()
                    Text(trailing).font(.caption).foregroundStyle(.secondary)
                }
                Text(l.title).font(.headline).lineLimit(1)
                HStack(spacing: 12) {
                    Label(Fmt.range(l), systemImage: "clock")
                    Label(l.roomsText, systemImage: "mappin.and.ellipse")
                    Text(l.kindName)
                }
                .font(.subheadline).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(l.color.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }

    private func relative(_ date: Date) -> String {
        let cal = AppConfig.calendar
        let diff = date.timeIntervalSince(now)
        if cal.isDate(date, inSameDayAs: now) { return "za \(minutesText(diff))" }
        return "\(Fmt.dayTitle(date, now: now)), \(Fmt.time.string(from: date))"
    }
}

func minutesText(_ interval: TimeInterval) -> String {
    let m = max(0, Int((interval / 60).rounded(.up)))
    if m < 60 { return "\(m) min" }
    return m % 60 == 0 ? "\(m / 60) h" : "\(m / 60) h \(m % 60) min"
}

struct WeekView: View {
    let schedule: Schedule
    let week: Week
    let now: Date

    var body: some View {
        let cal = AppConfig.calendar
        let lessons = schedule.lessons(in: week)
        let days: [Date] = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: week.start) }
            .enumerated()
            .filter { i, d in i < 5 || lessons.contains { cal.isDate($0.start, inSameDayAs: d) } }
            .map(\.element)

        if !schedule.loadedWeekIDs.contains(week.id) {
            ContentUnavailableView("Tydzień jeszcze niepobrany", systemImage: "icloud.and.arrow.down", description: Text("Odśwież, aby pobrać ten tydzień."))
        } else {
            ScrollView {
                HStack(alignment: .top, spacing: 10) {
                    ForEach(days, id: \.self) { day in
                        DayColumn(day: day, lessons: lessons.filter { cal.isDate($0.start, inSameDayAs: day) }, now: now)
                    }
                }
                .padding(16)
            }
        }
    }
}

struct DayColumn: View {
    let day: Date
    let lessons: [Lesson]
    let now: Date

    var isToday: Bool { AppConfig.calendar.isDate(day, inSameDayAs: now) }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.weekday.string(from: day).capitalizedFirst).font(.title3.bold())
                Text(Fmt.dateShort.string(from: day)).foregroundStyle(.secondary)
                Spacer()
                if isToday { Text("DZIŚ").font(.caption2.bold()).padding(.horizontal, 6).padding(.vertical, 2).background(.tint, in: Capsule()).foregroundStyle(.white) }
            }
            .padding(.bottom, 2)

            if lessons.isEmpty {
                Text("Brak zajęć").foregroundStyle(.tertiary).frame(maxWidth: .infinity, minHeight: 60)
            }
            ForEach(lessons) { l in
                LessonCard(lesson: l, now: now)
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .top)
        .background(
            RoundedRectangle(cornerRadius: 12)
                .fill(isToday ? Color.accentColor.opacity(0.07) : Color.secondary.opacity(0.05))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12).strokeBorder(isToday ? Color.accentColor.opacity(0.5) : .clear, lineWidth: 1.5)
        )
    }
}

struct LessonCard: View {
    let lesson: Lesson
    let now: Date
    @State private var showDetails = false

    var body: some View {
        let l = lesson
        let ongoing = l.isOngoing(at: now) && !l.isNotice
        let past = l.end <= now
        HStack(alignment: .top, spacing: 8) {
            RoundedRectangle(cornerRadius: 2).fill(l.color).frame(width: 4)
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(Fmt.range(l)).font(.callout.monospacedDigit().weight(.semibold))
                    Spacer()
                    if ongoing { Text("TERAZ").font(.caption2.bold()).foregroundStyle(l.color) }
                }
                if l.isNotice {
                    Label(l.title, systemImage: "exclamationmark.bubble.fill").font(.callout.weight(.semibold)).foregroundStyle(.red)
                } else {
                    Text(l.title).font(.callout.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                    Text(l.kindName).font(.caption).foregroundStyle(l.color).bold()
                }
                if !l.rooms.isEmpty {
                    Label(l.roomsText, systemImage: "mappin.and.ellipse").font(.caption)
                }
                if !l.teachers.isEmpty {
                    Label(l.teachersText, systemImage: "person").font(.caption).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note = l.note {
                    Label(note, systemImage: "info.circle").font(.caption).foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if ongoing {
                    ProgressView(value: now.timeIntervalSince(l.start), total: l.end.timeIntervalSince(l.start)).tint(l.color)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .padding(8)
        .background(l.color.opacity(ongoing ? 0.22 : 0.12), in: RoundedRectangle(cornerRadius: 8))
        .opacity(past ? 0.55 : 1)
        .contentShape(Rectangle())
        .onTapGesture { showDetails = true }
        .popover(isPresented: $showDetails, arrowEdge: .trailing) { LessonDetails(lesson: l) }
    }
}

struct LessonDetails: View {
    let lesson: Lesson

    var body: some View {
        let l = lesson
        VStack(alignment: .leading, spacing: 10) {
            Text(l.title).font(.title3.bold())
            if !l.isNotice { Text("\(l.kindName) • \(l.subjectCode)").foregroundStyle(l.color).bold() }
            Label("\(Fmt.dayLong.string(from: l.start).capitalizedFirst), \(Fmt.range(l))", systemImage: "clock")
            if !l.teachers.isEmpty {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Prowadzący").font(.caption).foregroundStyle(.secondary)
                    ForEach(l.teachers, id: \.self) { t in Text(t.displayName) }
                }
            }
            if !l.rooms.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Sala").font(.caption).foregroundStyle(.secondary)
                    ForEach(l.rooms, id: \.self) { r in
                        VStack(alignment: .leading) {
                            Text(r.code).bold()
                            if let d = r.details, !d.isEmpty { Text(d).font(.caption).foregroundStyle(.secondary) }
                        }
                    }
                }
            }
            if let note = l.note { Label(note, systemImage: "info.circle").foregroundStyle(.orange) }
        }
        .padding()
        .frame(width: 320, alignment: .leading)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct RefreshButton: View {
    let isLoading: Bool
    let fetchedAt: Date?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            if #available(macOS 15.0, *) {
                Label("Odśwież", systemImage: "arrow.clockwise")
                    .symbolEffect(.rotate, options: .repeat(.continuous), isActive: isLoading)
            } else if isLoading {
                ProgressView().controlSize(.small)
            } else {
                Label("Odśwież", systemImage: "arrow.clockwise")
            }
        }
        .disabled(isLoading)
        .help(helpText)
    }

    private var helpText: String {
        if isLoading { return "Pobieram plan…" }
        guard let d = fetchedAt else { return "Odśwież plan" }
        return "Odśwież plan (ostatnio: \(Fmt.stamp.string(from: d)))"
    }
}
