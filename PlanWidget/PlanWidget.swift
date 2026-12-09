import WidgetKit
import SwiftUI

struct PlanEntry: TimelineEntry {
    let date: Date
    let schedule: Schedule?
}

struct PlanProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlanEntry { PlanEntry(date: .now, schedule: Self.sample) }

    func getSnapshot(in context: Context, completion: @escaping (PlanEntry) -> Void) {
        completion(PlanEntry(date: .now, schedule: ScheduleCache.load() ?? (context.isPreview ? Self.sample : nil)))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlanEntry>) -> Void) {
        Task {
            var schedule = ScheduleCache.load()
            if schedule?.planID != AppConfig.planID { schedule = nil }
            if schedule == nil || Date().timeIntervalSince(schedule!.fetchedAt) > AppConfig.staleInterval {
                if let fresh = try? await ScheduleService(planID: AppConfig.planID).load(scope: .around(1), merging: schedule) {
                    schedule = fresh
                    ScheduleCache.save(fresh)
                }
            }
            completion(Self.timeline(for: schedule))
        }
    }

    static func timeline(for schedule: Schedule?) -> Timeline<PlanEntry> {
        let now = Date()
        let horizon = now.addingTimeInterval(36 * 3600)
        var dates: Set<Date> = [now]
        let cal = AppConfig.calendar
        if let s = schedule {
            for l in s.lessons where !l.isNotice && l.end > now && l.start < horizon {
                if l.start > now { dates.insert(l.start) }
                dates.insert(l.end)
            }
        }
        if let midnight = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) { dates.insert(midnight) }
        let entries = dates.filter { $0 <= horizon }.sorted().map { PlanEntry(date: $0, schedule: schedule) }
        return Timeline(entries: entries, policy: .after(now.addingTimeInterval(AppConfig.staleInterval)))
    }

    static var sample: Schedule {
        let cal = AppConfig.calendar
        let now = Date()
        let baseDay = cal.component(.hour, from: now) >= 15
            ? (cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now)) ?? cal.startOfDay(for: now))
            : cal.startOfDay(for: now)
        func l(_ h: Int, _ m: Int, _ dur: Int, _ code: String, _ name: String, _ kind: String, _ room: String, _ t: String, _ c: String) -> Lesson {
            let s = cal.date(byAdding: .minute, value: h * 60 + m, to: baseDay)!
            return Lesson(id: code + kind, weekID: 0, start: s, end: s.addingTimeInterval(Double(dur * 60)), subjectCode: code, subjectName: name,
                          kindCode: kind, teachers: [Teacher(code: "X", name: t)], rooms: [Room(code: room)], colorHex: c)
        }
        return Schedule(planID: 0, groupName: "Inf/S/Ist/5sem", weeks: [], lessons: [
            l(10, 0, 135, "BD", "Big Data", "lab", "B312", "mgr inż. Karolina Górska", "#a0a0ff"),
            l(12, 35, 90, "Io", "Inżynieria oprogramowania", "wyk", "L120", "dr Łukasz Więcław", "#4ec400"),
            l(14, 15, 90, "Ed", "Eksploracja danych", "wyk", "L120", "dr inż. Ruslana Ziubina", "#4ec400"),
        ], fetchedAt: now)
    }
}

struct PlanWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: PlanEntry

    var body: some View {
        Group {
            if let s = entry.schedule {
                switch family {
                case .systemSmall: SmallView(schedule: s, now: entry.date)
                case .systemMedium: DayListView(schedule: s, now: entry.date, maxItems: 3, compact: true)
                case .systemLarge: DayListView(schedule: s, now: entry.date, maxItems: 6, compact: false)
                default: TwoDaysView(schedule: s, now: entry.date)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: "calendar.badge.exclamationmark").font(.title2)
                    Text("Otwórz aplikację Plan UBB, aby pobrać plan").font(.caption).multilineTextAlignment(.center)
                }
                .foregroundStyle(.secondary)
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
        .widgetURL(URL(string: "planubb://open"))
    }
}

private func headerLabel(_ l: Lesson, now: Date) -> (String, Bool) {
    if l.isOngoing(at: now) { return ("TERAZ", true) }
    let cal = AppConfig.calendar
    if cal.isDate(l.start, inSameDayAs: now) { return ("NASTĘPNE", false) }
    return (Fmt.dayTitle(l.start, now: now).uppercased(), false)
}

func minutesLeft(to target: Date) -> Text {
    if #available(macOS 15.0, *) {
        return Text(.currentDate, format: .offset(to: target, allowedFields: [.hour, .minute], maxFieldCount: 2, sign: .never))
    }
    return Text(target, style: .relative)
}

func countdownText(for l: Lesson, now: Date) -> Text? {
    if l.isNotice { return nil }
    if l.isOngoing(at: now) { return Text("jeszcze \(minutesLeft(to: l.end))") }
    if l.start > now, l.start.timeIntervalSince(now) < 24 * 3600 { return Text("za \(minutesLeft(to: l.start))") }
    return nil
}

struct SmallView: View {
    let schedule: Schedule
    let now: Date

    var body: some View {
        let lesson = schedule.current(at: now) ?? schedule.upcoming(after: now, limit: 1).first
        if let l = lesson {
            let (head, ongoing) = headerLabel(l, now: now)
            VStack(alignment: .leading, spacing: 3) {
                Text(head).font(.caption2.bold()).foregroundStyle(l.color)
                Text(l.title).font(.headline).lineLimit(3).minimumScaleFactor(0.8)
                Text(l.kindName).font(.caption).foregroundStyle(.secondary)
                Spacer(minLength: 2)
                HStack(spacing: 6) {
                    Label(l.roomsText, systemImage: "mappin.and.ellipse").lineLimit(1)
                    Text(Fmt.range(l)).monospacedDigit().foregroundStyle(.secondary)
                }
                .font(.caption.bold())
                if let c = countdownText(for: l, now: now) {
                    c.font(.callout.weight(.semibold)).foregroundStyle(ongoing ? l.color : .primary)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                if ongoing {
                    ProgressView(timerInterval: l.start...l.end, countsDown: false) { EmptyView() } currentValueLabel: { EmptyView() }
                        .tint(l.color)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            VStack { Image(systemName: "party.popper").font(.title); Text("Brak zajęć").font(.caption) }
                .foregroundStyle(.secondary)
        }
    }
}

struct LessonRow: View {
    let lesson: Lesson
    let now: Date
    let compact: Bool
    var showsCountdown = false

    var body: some View {
        let l = lesson
        let ongoing = l.isOngoing(at: now) && !l.isNotice
        HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                Text(Fmt.time.string(from: l.start)).font(.caption.monospacedDigit().bold())
                Text(Fmt.time.string(from: l.end)).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
            }
            .frame(width: 38, alignment: .leading)
            VStack(alignment: .leading, spacing: 1) {
                Text(l.title).font(.caption.weight(.semibold)).lineLimit(compact ? 1 : 2)
                Text(compact ? "\(l.kindName) • \(l.roomsText)" : "\(l.kindName) • \(l.roomsText) • \(l.teachersText)")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if showsCountdown, let c = countdownText(for: l, now: now) {
                c.font(.caption2.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(ongoing ? l.color : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: compact ? 84 : 96, alignment: .trailing)
            } else if ongoing {
                Text("TERAZ").font(.system(size: 8, weight: .heavy)).foregroundStyle(l.color)
            }
        }
        .padding(.leading, 9)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2).fill(l.color).frame(width: 3)
        }
        .padding(.vertical, 2).padding(.horizontal, 4)
        .background(ongoing ? l.color.opacity(0.18) : .clear, in: RoundedRectangle(cornerRadius: 5))
        .opacity(l.end <= now ? 0.45 : 1)
    }
}

struct DayListView: View {
    let schedule: Schedule
    let now: Date
    let maxItems: Int
    let compact: Bool

    var body: some View {
        if let focus = schedule.focusDay(at: now) {
            let all = focus.lessons
            let firstActive = all.firstIndex { $0.end > now } ?? 0
            let startIdx = max(0, min(firstActive - (compact ? 0 : 1), all.count - maxItems))
            let shown = Array(all.dropFirst(startIdx).prefix(maxItems))
            VStack(alignment: .leading, spacing: compact ? 3 : 5) {
                HStack {
                    Text(Fmt.dayTitle(focus.day, now: now)).font(.headline)
                    Text(Fmt.dateShort.string(from: focus.day)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Text("\(all.filter { !$0.isNotice }.count) zajęć").font(.caption2).foregroundStyle(.secondary)
                }
                let highlighted = schedule.current(at: now)?.id ?? schedule.upcoming(after: now, limit: 1).first?.id
                ForEach(shown) { LessonRow(lesson: $0, now: now, compact: compact, showsCountdown: $0.id == highlighted) }
                if all.count > shown.count + startIdx {
                    Text("+ \(all.count - shown.count - startIdx) więcej").font(.caption2).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                if !compact, let next = nextDayAfter(focus.day) {
                    Divider()
                    Text("\(Fmt.dayTitle(next.day, now: now)): \(next.lessons.count) zajęć, od \(Fmt.time.string(from: next.lessons[0].start)) (\(next.lessons[0].subjectCode), \(next.lessons[0].roomsText))")
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Text("Brak nadchodzących zajęć").foregroundStyle(.secondary)
        }
    }

    private func nextDayAfter(_ day: Date) -> (day: Date, lessons: [Lesson])? {
        let cal = AppConfig.calendar
        guard let endOfDay = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: day)),
              let n = schedule.upcoming(after: endOfDay, limit: 1).first else { return nil }
        return (n.start, schedule.lessons(on: n.start).filter { !$0.isNotice })
    }
}

struct TwoDaysView: View {
    let schedule: Schedule
    let now: Date

    var body: some View {
        let cal = AppConfig.calendar
        let first = schedule.focusDay(at: now)
        let second: (day: Date, lessons: [Lesson])? = first.flatMap { f in
            guard let eod = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: f.day)),
                  let n = schedule.upcoming(after: eod, limit: 1).first else { return nil }
            return (n.start, schedule.lessons(on: n.start))
        }
        let highlighted = schedule.current(at: now)?.id ?? schedule.upcoming(after: now, limit: 1).first?.id
        let days = [first, second].compactMap { $0 }
        if days.isEmpty {
            Text("Brak nadchodzących zajęć").foregroundStyle(.secondary)
        } else {
            HStack(alignment: .top, spacing: 14) {
                ForEach(Array(days.enumerated()), id: \.offset) { _, d in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(Fmt.dayTitle(d.day, now: now)).font(.headline)
                        ForEach(d.lessons.prefix(7)) { LessonRow(lesson: $0, now: now, compact: false, showsCountdown: $0.id == highlighted) }
                        Spacer(minLength: 0)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
    }
}

struct PlanUBBWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: AppConfig.widgetKind, provider: PlanProvider()) { entry in
            PlanWidgetView(entry: entry)
        }
        .configurationDisplayName("Plan zajęć")
        .description("Bieżące i nadchodzące zajęcia z planu UBB.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .systemExtraLarge])
    }
}

@main
struct PlanWidgetBundle: WidgetBundle {
    var body: some Widget { PlanUBBWidget() }
}
