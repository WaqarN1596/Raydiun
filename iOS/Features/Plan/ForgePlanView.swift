import SwiftUI

struct ForgePlanView: View {
    @Binding var selectedDate: Date
    let setup: TrainingSetupStore
    let store: PhoneWorkoutStore
    let isVisible: Bool
    let openSetup: () -> Void
    let startRoutine: (UUID) -> Void
    let showDetail: (Bool) -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(PhoneSchedule.storageKey) private var scheduleData = Data()
    @State private var templates: [WorkoutTemplate] = []
    @State private var library = ExerciseLibrary()
    @State private var editingDay: Day?
    @State private var editingWeek = false
    @State private var previewID: UUID?
    @State private var failure: String?

    private struct Day: Identifiable {
        let date: Date
        var id: Date { date }
    }

    private var week: [Date] {
        var monday = calendar
        monday.firstWeekday = 2
        return PhoneSchedule.week(containing: selectedDate, calendar: monday)
    }

    private func completed(on day: Date, routine: WorkoutTemplate) -> PhoneWorkoutSummary? {
        store.completed.first {
            $0.session.templateId == routine.id && !$0.confirmedSets.isEmpty
                && calendar.isDate($0.session.endedAt ?? $0.session.startedAt, inSameDayAs: day)
        }
    }

    private func routine(on date: Date) -> WorkoutTemplate? {
        let id = PhoneSchedule.decode(scheduleData)?[PhoneSchedule.key(for: date, calendar: calendar)]
            ?? setup.recurringTemplate(on: date, calendar: calendar)
        return templates.first { $0.id == id }
    }

    var body: some View {
        let planned = week.filter { routine(on: $0) != nil }.count
        let done = week.filter { day in
            routine(on: day).flatMap { completed(on: day, routine: $0) } != nil
        }.count
        ForgeScroll(spacing: 20) {
            ForgeHeader(title: "Plan", eyebrow: "YOUR TRAINING WEEK") {
                NavigationLink {
                    ForgeTrainingGoalsView(setup: setup, editSchedule: openSetup).onAppear { showDetail(true) }
                } label: {
                    Text("Goals ›").font(ForgeType.font(14, weight: .semibold))
                }.buttonStyle(.plain).foregroundStyle(PhonePalette.action)
            }
            if typeSize.isAccessibilitySize {
                ScrollView(.horizontal) { weekStrip }.scrollIndicators(.hidden)
            } else {
                weekStrip
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(week.first?.formatted(.dateTime.month(.abbreviated).day()).uppercased() ?? "")
                    .font(ForgeType.font(12, relativeTo: .caption, weight: .semibold))
                    .foregroundStyle(PhonePalette.action)
                HStack(alignment: .firstTextBaseline) {
                    Text(planned == 1 ? "1 session planned" : "\(planned) sessions planned")
                        .font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    Spacer()
                    Text("\(done) done").font(ForgeType.font(14)).foregroundStyle(PhonePalette.action)
                }
                ForgeMeter(value: done, total: max(planned, 1))
                    .accessibilityLabel("\(done) of \(planned) planned sessions completed")
            }
            HStack {
                Text("This week").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("Edit week") { editingWeek = true }
                    .font(ForgeType.font(13)).foregroundStyle(PhonePalette.action).accessibilityIdentifier("plan.editWeek")
            }
            VStack(spacing: 12) {
                ForEach(planned == 0 ? week : week.filter { routine(on: $0) != nil || calendar.isDateInToday($0) },
                        id: \.self) { day in agendaRow(day) }
                if planned > 0, let saturday = week.dropLast().last, let sunday = week.last,
                   routine(on: saturday) == nil, routine(on: sunday) == nil,
                   !calendar.isDateInToday(saturday), !calendar.isDateInToday(sunday) {
                    Button { editingWeek = true } label: {
                        ForgeWorkoutRow(title: "SAT–SUN  ·  Rest", detail: "Planned recovery")
                    }.buttonStyle(.plain)
                }
            }
            if planned > 0 {
                NavigationLink {
                    ForgeBalanceAdjustmentView(store: store, editWeek: { editingWeek = true }, back: "Plan")
                        .onAppear { showDetail(true) }
                } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Training balance").font(ForgeType.font(17, weight: .semibold))
                            .foregroundStyle(PhonePalette.action)
                        Text("Review weekly volume ›").font(ForgeType.font(16))
                    }
                    .padding(16).frame(maxWidth: .infinity, alignment: .leading)
                    .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                }.buttonStyle(.plain)
            }
        }
        .onAppear { showDetail(false); reload(); library.load() }
        .onChange(of: isVisible) { _, visible in if visible { reload() } }
        .onChange(of: setup.revision) { _, _ in reload() }
        .navigationDestination(item: $previewID) { id in
            if let routine = templates.first(where: { $0.id == id }) {
                ForgeRoutinePreview(routine: routine, library: library,
                                    lastLoad: HomeTrainingHistory(store: store, calendar: calendar).lastLoad(for:), back: "Plan") {
                    previewID = nil
                    startRoutine(routine.id)
                }.onAppear { showDetail(true) }
            }
        }
        .navigationDestination(isPresented: $editingWeek) {
            ForgeScroll {
                ForgePageHeader(title: "Edit program", back: "Plan")
                DatePicker("Training week", selection: $selectedDate, displayedComponents: .date)
                ForEach(week, id: \.self) { day in
                    Button { editingDay = Day(date: day) } label: {
                        ForgeWorkoutRow(title: day.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()),
                                        detail: routine(on: day)?.name ?? "Rest")
                    }.buttonStyle(.plain)
                }
                Button(setup.hasSplit ? "Edit recurring split" : "Set up recurring split", action: openSetup)
                    .buttonStyle(ForgeSecondaryStyle())
            }.onAppear { showDetail(true) }
        }
        .sheet(item: $editingDay) { day in
            NavigationStack {
                List {
                    ForEach(templates) { template in
                        Button(template.name) { assign(template.id, on: day.date) }
                    }
                    if templates.isEmpty {
                        Text("Create a routine in Train to add it to your plan.")
                    }
                    if routine(on: day.date) != nil {
                        Button("Make rest day") { assign(nil, on: day.date) }
                    }
                }
                .raydiunScreen()
                .navigationTitle(day.date.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editingDay = nil } } }
            }
        }
        .alert("Plan unavailable", isPresented: Binding(
            get: { failure != nil }, set: { if !$0 { failure = nil } }
        )) {
            Button("OK", role: .cancel) { failure = nil }
        } message: { Text(failure ?? "") }
    }

    private var weekStrip: some View {
        HStack(spacing: 4) {
            ForEach(week, id: \.self) { day in
                let selected = calendar.isDate(day, inSameDayAs: selectedDate)
                let planned = routine(on: day) != nil
                Button { selectedDate = day } label: {
                    VStack(spacing: 4) {
                        Text(day.formatted(.dateTime.weekday(.narrow))).font(ForgeType.font(11, relativeTo: .caption2))
                            .foregroundStyle(PhonePalette.muted)
                        Text(day.formatted(.dateTime.day())).font(ForgeType.font(17, weight: .semibold))
                            .foregroundStyle(selected ? PhonePalette.action : PhonePalette.ink)
                        Circle().fill(planned ? PhonePalette.action : PhonePalette.line)
                            .frame(width: 5, height: 5).accessibilityHidden(true)
                    }
                    .frame(minWidth: 38, maxWidth: .infinity, minHeight: 58)
                    .background(selected ? PhonePalette.quietFill : PhonePalette.surface, in: .rect(cornerRadius: 12))
                    .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                    .accessibilityValue(planned ? "Workout planned" : "Rest")
                    .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func agendaRow(_ date: Date) -> some View {
        let scheduled = routine(on: date)
        let finished = scheduled.flatMap { completed(on: date, routine: $0) }
        return Button {
            if let scheduled { previewID = scheduled.id } else { editingDay = Day(date: date) }
        } label: {
            ForgeWorkoutRow(
                title: date.formatted(.dateTime.weekday(.abbreviated).day()).uppercased() + "  ·  " + (scheduled?.name ?? "Rest"),
                detail: finished.map { "Completed · \($0.confirmedSets.count) sets" }
                    ?? scheduled.map {
                        let count = $0.exercises.count
                        return "\(calendar.isDateInToday(date) ? "Today" : "Planned") · \(count) " + (count == 1 ? "exercise" : "exercises")
                    }
                    ?? "Planned recovery"
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(calendar.isDateInToday(date) ? "plan.day.today" : "plan.day")
        .accessibilityAction(named: Text("Change routine")) { editingDay = Day(date: date) }
    }

    private func reload() {
        do {
            templates = try WorkoutTemplateStore.local.load()
            if PhoneSchedule.decode(scheduleData) == nil { failure = "The saved schedule couldn’t be read." }
        } catch { failure = error.localizedDescription }
    }

    private func assign(_ id: UUID?, on date: Date) {
        guard var schedule = PhoneSchedule.decode(scheduleData) else {
            failure = "The saved schedule couldn’t be read."
            return
        }
        schedule[PhoneSchedule.key(for: date, calendar: calendar)] = id
        do {
            let updated = try JSONEncoder().encode(schedule)
            if id == nil { try setup.skip(date, calendar: calendar) }
            scheduleData = updated
            editingDay = nil
        } catch {
            editingDay = nil
            failure = error.localizedDescription
        }
    }
}

struct ForgeMeter: View {
    let value: Int
    let total: Int

    var body: some View {
        GeometryReader { geometry in
            let fraction = min(1, Double(value) / Double(max(1, total)))
            ZStack(alignment: .leading) {
                Capsule().fill(PhonePalette.line)
                Capsule().fill(PhonePalette.action).frame(width: geometry.size.width * fraction)
            }
        }
        .frame(height: 5)
        .accessibilityHidden(true)
    }
}

struct ForgeBalanceAdjustmentView: View {
    let store: PhoneWorkoutStore
    var editWeek: (() -> Void)? = nil
    let back: String

    var body: some View {
        ForgeScroll {
            ForgePageHeader(title: "Review weekly volume", back: back)
            Text("Use confirmed working sets to decide whether to adjust your plan.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            NavigationLink {
                ForgeAtlasView(store: store)
            } label: {
                ForgeWorkoutRow(title: "Muscle Atlas", detail: "See the working sets behind your training balance")
            }.buttonStyle(.plain)
            if let editWeek {
                Button("Edit week", action: editWeek).buttonStyle(ForgeActionStyle())
            }
        }
    }
}
