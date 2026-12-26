import SwiftUI
import NOVACore
import NOVASystem

/// The Scheduling section: the master switch, a weekly overview, the schedule list, and the editor.
struct SchedulingView: View {
    @Bindable var manager: ScheduleManager
    @State private var editing = ScheduleDraft()
    @State private var isNew = false
    @State private var showEditor = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Scheduling").font(.title2.weight(.semibold))
                    Text("NOVA keeps the Mac awake only inside these windows, in local time.")
                        .font(.callout).foregroundStyle(.secondary)
                }
                Spacer()
                Toggle("Schedules on", isOn: Binding(get: { manager.isMasterEnabled }, set: { manager.setMasterEnabled($0) }))
                    .toggleStyle(.switch)
                    .accessibilityIdentifier("scheduleMasterToggle")
            }

            NextTransitionRow(manager: manager)

            WeeklyTimelineView(
                schedules: manager.schedules,
                activeIDs: manager.activeScheduleIDs,
                onSelect: { id in
                    guard let schedule = manager.schedules.first(where: { $0.id == id }) else { return }
                    isNew = false
                    editing = ScheduleDraft(editing: schedule)
                    showEditor = true
                },
                onCreate: { day, hour in
                    isNew = true
                    editing = ScheduleDraft(day: day, hour: hour)
                    showEditor = true
                })
                .frame(height: 170)

            HStack {
                Text("Schedules").font(.headline)
                Spacer()
                Button {
                    isNew = true
                    editing = ScheduleDraft()
                    showEditor = true
                } label: {
                    Label("New Schedule", systemImage: "plus")
                }
                .accessibilityIdentifier("newScheduleButton")
            }

            if manager.schedules.isEmpty {
                ContentUnavailableLabel()
            } else {
                List {
                    ForEach(manager.schedules) { schedule in
                        ScheduleRow(schedule: schedule,
                                    isActive: manager.activeScheduleIDs.contains(schedule.id),
                                    manager: manager,
                                    onEdit: {
                                        isNew = false
                                        editing = ScheduleDraft(editing: schedule)
                                        showEditor = true
                                    })
                    }
                }
                .listStyle(.inset)
            }
        }
        .padding(24)
        .sheet(isPresented: $showEditor) {
            ScheduleEditor(draft: editing, isNew: isNew) { saved in
                manager.upsert(saved)
                showEditor = false
            } onCancel: {
                showEditor = false
            }
        }
    }
}

private struct NextTransitionRow: View {
    let manager: ScheduleManager

    var body: some View {
        let next = manager.nextTransition
        let text: String
        if !manager.isMasterEnabled {
            text = "Schedules are off. Turn them on to enforce them."
        } else if let next {
            let when = next.date.formatted(date: .abbreviated, time: .shortened)
            text = next.isActivating ? "Next activation: \(when)" : "Next release: \(when)"
        } else {
            text = "No enabled schedules."
        }
        return HStack(spacing: 8) {
            Circle()
                .fill(manager.activeScheduleIDs.isEmpty ? Color.secondary.opacity(0.4) : Color.accentColor)
                .frame(width: 8, height: 8)
                .accessibilityHidden(true)
            Text(manager.activeScheduleIDs.isEmpty ? "No schedule is active right now." : "\(manager.activeScheduleIDs.count) active now.")
                .font(.callout.weight(.medium))
            Text("·").foregroundStyle(.secondary)
            Text(text).font(.callout).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("nextTransition")
    }
}

private struct ScheduleRow: View {
    let schedule: PowerSchedule
    let isActive: Bool
    let manager: ScheduleManager
    let onEdit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: isActive ? "bolt.fill" : "clock")
                .foregroundStyle(isActive ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                .frame(width: 18)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(schedule.name).font(.body.weight(.semibold))
                    if isActive {
                        Text("Active").font(.caption.weight(.medium))
                            .padding(.horizontal, 6).padding(.vertical, 1)
                            .background(.tint.opacity(0.18), in: Capsule())
                    }
                }
                Text("\(Copy.dayList(schedule.rule.days)) · \(Copy.timeRange(schedule.rule)) · \(schedule.displayMode == .keepDisplayOn ? "Display on" : "Display may sleep")")
                    .font(.caption).foregroundStyle(.secondary)
                if !schedule.details.isEmpty {
                    Text(schedule.details).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle("Enabled", isOn: Binding(get: { schedule.isEnabled }, set: { manager.setEnabled(id: schedule.id, $0) }))
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityLabel("\(schedule.name) enabled")
            Button("Edit", action: onEdit)
                .accessibilityIdentifier("edit-\(schedule.name)")
            Button(role: .destructive) {
                manager.remove(id: schedule.id)
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Delete \(schedule.name)")
        }
        .padding(.vertical, 4)
    }
}

private struct ContentUnavailableLabel: View {
    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: "calendar.badge.clock").font(.title).foregroundStyle(.secondary)
            Text("No schedules yet").font(.headline)
            Text("Create one to keep the Mac awake at set times, such as weekday working hours.")
                .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 24)
    }
}

/// A seven-row overview of the week. Bars show when each enabled schedule is active; where two schedules overlap, the
/// shared part is drawn in a second colour. Tapping a bar opens that schedule; tapping an empty hour starts a new one.
/// The schedule list and editor carry the same information in text, so the drawing is hidden from VoiceOver.
struct WeeklyTimelineView: View {
    let schedules: [PowerSchedule]
    let activeIDs: Set<UUID>
    /// Tapping a schedule's bar opens it in the editor. Nothing changes until the user saves.
    var onSelect: (UUID) -> Void = { _ in }
    /// Tapping an empty hour starts a new schedule there.
    var onCreate: (Weekday, Int) -> Void = { _, _ in }
    private let calendar: Calendar = .autoupdatingCurrent
    private static let labelWidth: CGFloat = 36

    var body: some View {
        GeometryReader { proxy in
            let grid = WeekGrid(calendar: calendar, schedules: schedules)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in
                    draw(grid, into: &context, size: size)
                }
                dayLabels(grid)
                Color.clear
                    .contentShape(Rectangle())
                    .gesture(SpatialTapGesture().onEnded { value in
                        handleTap(at: value.location, size: proxy.size, grid: grid)
                    })
            }
        }
        .accessibilityHidden(true)
    }

    private func draw(_ grid: WeekGrid, into context: inout GraphicsContext, size: CGSize) {
        let rowHeight = size.height / 7
        let plotWidth = size.width - Self.labelWidth
        for offset in 0..<7 {
            let y = CGFloat(offset) * rowHeight
            let track = CGRect(x: Self.labelWidth, y: y + rowHeight * 0.2, width: plotWidth, height: rowHeight * 0.6)
            context.fill(Path(roundedRect: track, cornerRadius: 4), with: .color(.secondary.opacity(0.12)))
            let windows = grid.windows(offset: offset)
            for item in windows {
                let bar = barRect(for: item.interval, grid: grid, offset: offset, track: track)
                let color: Color = activeIDs.contains(item.id) ? .accentColor : .accentColor.opacity(0.45)
                context.fill(Path(roundedRect: bar, cornerRadius: 3), with: .color(color))
            }
            // Overlaps are drawn last, in a distinct colour, so two schedules sharing a time are visible.
            for (i, a) in windows.enumerated() {
                for b in windows[(i + 1)...] {
                    guard let shared = a.interval.intersection(with: b.interval), shared.duration > 0 else { continue }
                    let bar = barRect(for: shared, grid: grid, offset: offset, track: track)
                    context.fill(Path(roundedRect: bar, cornerRadius: 3), with: .color(.orange))
                }
            }
        }
    }

    private func barRect(for interval: DateInterval, grid: WeekGrid, offset: Int, track: CGRect) -> CGRect {
        let dayStart = grid.dayStart(offset)
        let dayLength = grid.dayEnd(offset).timeIntervalSince(dayStart)
        let x0 = track.minX + track.width * CGFloat(interval.start.timeIntervalSince(dayStart) / dayLength)
        let x1 = track.minX + track.width * CGFloat(interval.end.timeIntervalSince(dayStart) / dayLength)
        return CGRect(x: x0, y: track.minY, width: max(x1 - x0, 2), height: track.height)
    }

    private func dayLabels(_ grid: WeekGrid) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { offset in
                Text(calendar.veryShortWeekdaySymbols[(calendar.component(.weekday, from: grid.dayStart(offset)) - 1) % 7])
                    .font(.caption2).foregroundStyle(.secondary)
                    .frame(maxHeight: .infinity)
            }
        }
        .frame(width: Self.labelWidth - 6)
        .accessibilityHidden(true)
    }

    private func handleTap(at point: CGPoint, size: CGSize, grid: WeekGrid) {
        let rowHeight = size.height / 7
        let offset = min(max(Int(point.y / rowHeight), 0), 6)
        let plotWidth = size.width - Self.labelWidth
        guard plotWidth > 0, point.x >= Self.labelWidth else { return }
        let fraction = Double((point.x - Self.labelWidth) / plotWidth)
        let dayStart = grid.dayStart(offset)
        let dayLength = grid.dayEnd(offset).timeIntervalSince(dayStart)
        let time = dayStart.addingTimeInterval(fraction * dayLength)

        // A schedule's bar under the tap wins over creating a new one.
        if let hit = grid.windows(offset: offset).last(where: { $0.interval.contains(time) }) {
            onSelect(hit.id)
            return
        }
        let hour = min(max(Int(fraction * 24), 0), 23)
        let weekday = Weekday(rawValue: calendar.component(.weekday, from: dayStart))
        if let weekday { onCreate(weekday, hour) }
    }
}

/// The week's geometry and the windows of each schedule on each day. Shared by drawing and tap handling, so the two
/// always agree about where a bar is.
private struct WeekGrid {
    let calendar: Calendar
    let schedules: [PowerSchedule]
    private let weekStart: Date

    init(calendar: Calendar, schedules: [PowerSchedule]) {
        self.calendar = calendar
        self.schedules = schedules
        self.weekStart = calendar.dateInterval(of: .weekOfYear, for: .now)?.start ?? calendar.startOfDay(for: .now)
    }

    func dayStart(_ offset: Int) -> Date {
        calendar.startOfDay(for: calendar.date(byAdding: .day, value: offset, to: weekStart) ?? weekStart)
    }

    func dayEnd(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: 1, to: dayStart(offset)) ?? dayStart(offset).addingTimeInterval(86_400)
    }

    /// Enabled schedules that are active during the given day, clipped to that day.
    func windows(offset: Int) -> [(id: UUID, interval: DateInterval)] {
        let evaluator = ScheduleEvaluator(calendar: calendar)
        let dayStart = dayStart(offset)
        let dayEnd = dayEnd(offset)
        var result: [(id: UUID, interval: DateInterval)] = []
        for schedule in schedules where schedule.isEnabled {
            for candidate in [dayStart, calendar.date(byAdding: .day, value: -1, to: dayStart) ?? dayStart] {
                guard let window = evaluator.window(starting: candidate, for: schedule.rule),
                      let clipped = window.intersection(with: DateInterval(start: dayStart, end: dayEnd)),
                      clipped.duration > 0 else { continue }
                result.append((schedule.id, clipped))
            }
        }
        return result
    }
}

// MARK: - Editor

struct ScheduleEditor: View {
    @State var draft: ScheduleDraft
    let isNew: Bool
    let onSave: (PowerSchedule) -> Void
    let onCancel: () -> Void
    @State private var problem: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "New Schedule" : "Edit Schedule").font(.title3.weight(.semibold))
            Form {
                TextField("Name", text: $draft.name)
                    .accessibilityIdentifier("scheduleName")
                TextField("Description (optional)", text: $draft.details)

                Section("Days") {
                    HStack {
                        Button("Weekdays") { draft.days = .weekdays }
                        Button("Weekends") { draft.days = .weekend }
                        Button("Every day") { draft.days = .everyDay }
                    }
                    .buttonStyle(.bordered)
                    HStack {
                        ForEach(Weekday.allCases, id: \.self) { day in
                            Toggle(Copy.shortDayName(day), isOn: Binding(
                                get: { draft.days.contains(day) },
                                set: { isOn in
                                    if isOn { draft.days.insert(day) } else { draft.days.remove(day) }
                                }))
                                .toggleStyle(.button)
                                .accessibilityLabel(Copy.fullDayName(day))
                        }
                    }
                }

                Section("Times") {
                    DatePicker("Start", selection: timeBinding(\.start), displayedComponents: .hourAndMinute)
                    DatePicker("End", selection: timeBinding(\.end), displayedComponents: .hourAndMinute)
                    if draft.end < draft.start && draft.start != draft.end {
                        Text("This window continues past midnight into the next morning.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }

                Section("Assertion") {
                    Picker("Display", selection: $draft.displayMode) {
                        Text("Keep display on").tag(DisplayMode.keepDisplayOn)
                        Text("Allow display to sleep").tag(DisplayMode.allowDisplaySleep)
                    }
                    .pickerStyle(.radioGroup)
                }
            }
            .formStyle(.grouped)

            if let problem {
                Text(problem).font(.callout).foregroundStyle(.orange)
            }

            HStack {
                Spacer()
                Button("Cancel", role: .cancel, action: onCancel)
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        onSave(try draft.build())
                    } catch let error as ScheduleDraft.ValidationError {
                        problem = ScheduleDraft.message(for: error)
                    } catch {
                        problem = "The schedule could not be saved."
                    }
                }
                .keyboardShortcut(.defaultAction)
                .accessibilityIdentifier("saveSchedule")
            }
        }
        .padding(20)
        .frame(width: 480)
    }

    /// Bridges `TimeOfDay` to the date picker, which works in dates. Only the hour and minute are kept.
    private func timeBinding(_ keyPath: WritableKeyPath<ScheduleDraft, TimeOfDay>) -> Binding<Date> {
        Binding(
            get: {
                let time = draft[keyPath: keyPath]
                return Calendar.autoupdatingCurrent.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: .now) ?? .now
            },
            set: { date in
                let parts = Calendar.autoupdatingCurrent.dateComponents([.hour, .minute], from: date)
                if let time = TimeOfDay(hour: parts.hour ?? 0, minute: parts.minute ?? 0) {
                    draft[keyPath: keyPath] = time
                }
            })
    }
}
