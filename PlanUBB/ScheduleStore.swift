import Foundation
import SwiftUI
import WidgetKit
import AppKit

@MainActor
final class ScheduleStore: ObservableObject {
    @Published var schedule: Schedule?
    @Published var isLoading = false
    @Published var errorMessage: String?
    @Published var selectedWeekID: Int?
    @Published var now = Date()

    private var timer: Timer?
    private var clock: Timer?

    init() {
        schedule = ScheduleCache.load()
        if schedule?.planID != AppConfig.planID { schedule = nil }
        selectedWeekID = schedule?.defaultWeek()?.id

        Task { await refresh() }

        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { [weak self] _ in
            Task { await self?.refresh() }
        }
        clock = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
                await self?.refresh()
            }
        }
    }

    private func tick() {
        let old = now
        now = Date()
        if !AppConfig.calendar.isDate(old, inSameDayAs: now) { goToToday() }
    }

    var selectedWeek: Week? {
        guard let s = schedule else { return nil }
        return s.weeks.first { $0.id == selectedWeekID } ?? s.defaultWeek(for: now)
    }

    func goToToday() { selectedWeekID = schedule?.defaultWeek(for: now)?.id }

    func shiftWeek(_ delta: Int) {
        guard let s = schedule, let w = selectedWeek, let i = s.weeks.firstIndex(of: w) else { return }
        let j = i + delta
        if s.weeks.indices.contains(j) { selectedWeekID = s.weeks[j].id }
    }

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let planID = AppConfig.planID
            let existing = schedule?.planID == planID ? schedule : nil
            let s = try await ScheduleService(planID: planID).load(scope: .all, merging: existing)
            let firstLoad = schedule == nil
            schedule = s
            ScheduleCache.save(s)
            WidgetCenter.shared.reloadAllTimelines()
            if firstLoad || selectedWeekID == nil || !s.weeks.contains(where: { $0.id == selectedWeekID }) {
                goToToday()
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func changePlan(to id: Int) {
        guard id != AppConfig.planID else { return }
        AppConfig.planID = id
        schedule = nil
        selectedWeekID = nil
        Task { await refresh() }
    }
}
