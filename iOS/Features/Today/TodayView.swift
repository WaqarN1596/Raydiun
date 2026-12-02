import SwiftUI

struct TodayView: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage(PhoneSchedule.storageKey) private var scheduleData = Data()
    @State private var library = ExerciseLibrary()
    @State private var templates: [WorkoutTemplate] = []
    @State private var loadError: String?
    @State private var preview: WorkoutTemplate?
    @Binding var selectedDate: Date
    @Binding var showingPreview: Bool

    let isVisible: Bool
    let store: PhoneWorkoutStore
    let setup: TrainingSetupStore
    let dismissWalkthrough: () -> Void
    let openTrainingSetup: () -> Void
    let openWorkout: (UUID?) -> Void
    let openProfile: () -> Void
    let openPlan: () -> Void
    let openTrain: () -> Void
    let openProgress: () -> Void
    let openAtlas: () -> Void
    let openRest: () -> Void
    let openInsights: () -> Void
    let reviewWorkout: (UUID) -> Void
    let openImport: () -> Void

    private enum DayState {
        case active(PhoneWorkoutSummary), completed(PhoneWorkoutSummary, partial: Bool)
        case training(WorkoutTemplate), rest, flexible, first
    }

    private var schedule: [String: UUID]? { PhoneSchedule.decode(scheduleData) }
    private var history: HomeTrainingHistory { HomeTrainingHistory(store: store, calendar: calendar) }
    private var week: [Date] {
        var monday = calendar
        monday.firstWeekday = 2
        return PhoneSchedule.week(containing: selectedDate, calendar: monday)
    }

    private var nextSession: (date: Date, template: WorkoutTemplate)? {
        for offset in 1...28 {
            guard let date = calendar.date(byAdding: .day, value: offset, to: selectedDate) else { continue }
            if let template = routine(on: date) { return (date, template) }
        }
        return nil
    }

    private var state: DayState {
        if let active = store.active { return .active(active) }
        if let completed = history.finished(on: selectedDate).first {
            let planned = templates.first { $0.id == completed.session.templateId }
            let count = completed.plannedSetCount ?? planned.map(targetSets)
            return .completed(completed, partial: count.map { completed.confirmedSets.count < $0 } ?? false)
        }
        if let planned = routine(on: selectedDate) { return .training(planned) }
        if setup.hasSplit || schedule?.isEmpty == false { return .rest }
        return store.completed.contains { !$0.confirmedSets.isEmpty } ? .flexible : .first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.bottom, 18)
                rhythm.padding(.bottom, 20)
                hero
                if let error = loadError ?? store.loadError {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(error).font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                        Button("Try again", action: reload)
                    }.padding(.top, 12)
                }
                if [.start, .logSet, .finish, .viewLog].contains(setup.walkthrough) {
                    FirstWorkoutGuide(step: setup.walkthrough, onDismiss: dismissWalkthrough).padding(.top, 12)
                }
                rule.padding(.top, 14).padding(.bottom, 20)
                if case let .active(workout) = state {
                    activeDetails(workout)
                } else {
                    intelligence
                    rule.padding(.vertical, 18)
                    balance
                }
            }
            .frame(maxWidth: 560)
            .padding(.horizontal, 24)
            .padding(.top, 4)
            .padding(.bottom, 10)
            .frame(maxWidth: .infinity)
        }
        .foregroundStyle(PhonePalette.ink)
        .background(PhonePalette.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(isPresented: $showingPreview) {
            if let preview {
                ForgeRoutinePreview(routine: preview, library: library, lastLoad: history.lastLoad(for:), back: "Today") {
                    showingPreview = false
                    openWorkout(preview.id)
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: setup.revision) { _, _ in reload() }
        .onChange(of: isVisible) { _, visible in if visible { reload() } }
    }

    private var header: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 6) {
                Text(selectedDate.formatted(.dateTime.weekday(.wide)).uppercased() + " / " +
                     selectedDate.formatted(.dateTime.month(.abbreviated).day()).uppercased())
                    .font(ForgeType.font(12, relativeTo: .caption)).foregroundStyle(PhonePalette.muted)
                Text("Today").font(ForgeType.font(34, relativeTo: .largeTitle, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
            }
            Spacer()
            Button(action: openProfile) {
                Image("ForgeProfile").frame(width: 24, height: 24)
                    .frame(width: 44, height: 44, alignment: .trailing)
                    .foregroundStyle(PhonePalette.muted)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile")
            .accessibilityIdentifier("today.profile")
        }
    }

    @ViewBuilder private var rhythm: some View {
        if usesTrainingSpaceLabel {
            Text("YOUR TRAINING SPACE").font(ForgeType.font(12, relativeTo: .caption))
                .foregroundStyle(PhonePalette.muted)
                .padding(.top, 14).frame(minHeight: 58, alignment: .topLeading)
        } else if typeSize.isAccessibilitySize {
            ScrollView(.horizontal) { HStack(spacing: 4) { dayCells } }
                .scrollIndicators(.hidden)
        } else {
            HStack(spacing: 4) { dayCells }
        }
    }

    private var usesTrainingSpaceLabel: Bool {
        switch state {
        case .first, .flexible: true
        default: false
        }
    }

    private var dayCells: some View {
        ForEach(week, id: \.self) { day in
            let selected = calendar.isDate(day, inSameDayAs: selectedDate)
            let completed = !history.finished(on: day).isEmpty
            let planned = routine(on: day) != nil
            Button {
                selectedDate = day
            } label: {
                VStack(spacing: 4) {
                    Text(day.formatted(.dateTime.weekday(.narrow))).font(ForgeType.font(11, relativeTo: .caption2))
                        .foregroundStyle(PhonePalette.muted)
                    Text(day.formatted(.dateTime.day())).font(ForgeType.font(17, weight: .semibold))
                        .foregroundStyle(selected ? PhonePalette.action : PhonePalette.ink)
                    Circle().fill(completed || planned ? PhonePalette.action : PhonePalette.line)
                        .frame(width: 5, height: 5).accessibilityHidden(true)
                }
                .frame(minWidth: 38, maxWidth: .infinity, minHeight: 58)
                .background(selected ? PhonePalette.quietFill : PhonePalette.surface, in: .rect(cornerRadius: 12))
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
            .accessibilityValue(completed ? "Workout completed" : planned ? "Workout planned" : "")
            .accessibilityAddTraits(selected ? .isSelected : [])
        }
    }

    @ViewBuilder private var hero: some View {
        switch state {
        case let .active(workout):
            heroTitle("SESSION IN PROGRESS", workout.title) {
                HStack(spacing: 4) {
                    Text(workout.session.startedAt, style: .timer).fixedSize()
                    if let planned = workout.plannedSetCount, planned > 0 {
                        Text("elapsed · \(workout.confirmedSets.count) of \(planned) sets")
                    } else {
                        Text("elapsed · \(workout.confirmedSets.count) sets confirmed")
                    }
                }
            }
            primary("Resume workout") { openWorkout(nil) }
            secondary("View session queue") { openWorkout(nil) }
        case let .completed(workout, partial):
            heroTitle(partial ? "SESSION SAVED" : "SESSION COMPLETE", "Nice work today.") {
                Text("\(workout.confirmedSets.count) sets · \(duration(of: workout)) min · Workout saved")
            }
            primary("Review workout") { reviewWorkout(workout.id) }
            secondary(nextSession.map { "Next session: " + $0.date.formatted(.dateTime.weekday(.wide)) } ?? "View training week",
                      action: openPlan)
        case let .training(routine):
            heroTitle("UP NEXT", routine.name) {
                Text("\(routine.exercises.count) exercises · \(targetSets(routine)) sets")
            }
            primary("Start workout") { openWorkout(routine.id) }
            HStack(spacing: 4) {
                secondary("Preview session") { preview = routine; showingPreview = true }
                Text("·").accessibilityHidden(true)
                secondary("Other routines", action: openTrain)
            }
        case .rest:
            heroTitle("PLANNED REST", "Make room to recover.") {
                Text(nextSession.map { "Next: \($0.template.name) · " + $0.date.formatted(.dateTime.weekday(.wide)) } ?? "No upcoming routine")
            }
            primary("View training week", action: openPlan)
            secondary("Start unplanned workout") { openWorkout(nil) }
        case .flexible:
            let last = store.completed.first { !$0.confirmedSets.isEmpty }
            let lastRoutine = templates.first { $0.id == last?.session.templateId }
            heroTitle("FLEXIBLE TRAINING", "Train your way.") {
                Text(last.map { "Last session: " + $0.title } ?? "Choose a routine or start empty.")
            }
            primary(lastRoutine.map { "Repeat " + $0.name } ?? "Browse routines") {
                if let lastRoutine { preview = lastRoutine; showingPreview = true } else { openTrain() }
            }
            secondary("Start empty workout") { openWorkout(nil) }
        case .first:
            heroTitle("START HERE", "Your first session.") { Text("No Watch or program required.") }
            primary("Start a workout") { openWorkout(nil) }
            secondary("Import past workouts", action: openImport)
        }
    }

    private func heroTitle<Detail: View>(_ eyebrow: String, _ title: String, @ViewBuilder detail: () -> Detail) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(eyebrow).font(ForgeType.font(12, relativeTo: .caption, weight: .semibold))
                .foregroundStyle(PhonePalette.action)
            Text(title).font(ForgeType.font(30, relativeTo: .title, weight: .bold)).accessibilityAddTraits(.isHeader)
            detail().font(ForgeType.font(15, relativeTo: .subheadline)).foregroundStyle(PhonePalette.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
    }

    private func primary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action).buttonStyle(ForgeActionStyle())
            .padding(.top, 16).padding(.bottom, 8)
            .accessibilityIdentifier("today.workout")
    }

    private func secondary(_ label: String, action: @escaping () -> Void) -> some View {
        Button(label, action: action).buttonStyle(.plain)
            .font(ForgeType.font(13, relativeTo: .footnote)).foregroundStyle(PhonePalette.muted)
            .padding(.vertical, 4)
    }

    private var rule: some View { Rectangle().fill(PhonePalette.line).frame(height: 1) }

    private var intelligence: some View {
        let first = if case .first = state { true } else { false }
        return VStack(alignment: .leading, spacing: 10) {
            Text("TRAINING INTELLIGENCE").font(ForgeType.font(12, relativeTo: .caption, weight: .semibold))
                .foregroundStyle(PhonePalette.action)
            Text(first ? "Build your baseline" : "Build on your last session")
                .font(ForgeType.font(18, relativeTo: .headline, weight: .semibold))
            Text(first ? "Log a few sessions to unlock useful insights." : "Review confirmed sets before choosing a load.")
                .font(ForgeType.font(14, relativeTo: .subheadline)).foregroundStyle(PhonePalette.muted)
            Button(first ? "How it works  ›" : "View all insights  ›", action: first ? openProgress : openInsights)
                .buttonStyle(.plain).font(ForgeType.font(15, relativeTo: .subheadline)).foregroundStyle(PhonePalette.action)
        }
        .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
    }

    private var balance: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Training balance").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                Spacer()
                Button("Explore atlas ›", action: {
                    if case .first = state { openProgress() } else { openAtlas() }
                })
                    .buttonStyle(.plain).font(ForgeType.font(13, relativeTo: .footnote)).foregroundStyle(PhonePalette.action)
            }
            ForgeBalanceCard(store: store, library: library, referenceDate: selectedDate)
        }
    }

    private func activeDetails(_ workout: PhoneWorkoutSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today’s training").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            let count = workout.confirmedSets.count
            if max(count, workout.plannedSetCount ?? 0) > 0 {
                ForgeSetStrip(count: max(count, workout.plannedSetCount ?? 0), confirmed: count)
            }
            ForEach(workout.exercises.prefix(3)) { exercise in
                Button { openWorkout(nil) } label: {
                    let confirmed = exercise.sets.filter(\.confirmed).count
                    ForgeWorkoutRow(title: exercise.name, detail: confirmed == 0 ? "Up next" : "\(confirmed) sets confirmed")
                }.buttonStyle(.plain)
            }
            if let end = workout.restEnd, end > .now {
                Divider().overlay(PhonePalette.line)
                VStack(alignment: .leading, spacing: 6) {
                    Text(workout.title).font(ForgeType.font(17, weight: .semibold))
                    HStack(spacing: 4) {
                        Text("Rest ·")
                        Text(end, style: .timer).monospacedDigit()
                    }
                    .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                    Button("Open rest timer  ›", action: openRest)
                        .font(ForgeType.font(13)).foregroundStyle(PhonePalette.action)
                }
            }

        }
    }

    private func targetSets(_ routine: WorkoutTemplate) -> Int {
        routine.exercises.reduce(0) { $0 + $1.targetSets }
    }

    private func duration(of workout: PhoneWorkoutSummary) -> Int {
        max(0, Int((workout.session.endedAt ?? .now).timeIntervalSince(workout.session.startedAt) / 60))
    }

    private func routine(on date: Date) -> WorkoutTemplate? {
        guard let schedule else { return nil }
        let id = schedule[PhoneSchedule.key(for: date, calendar: calendar)] ?? setup.recurringTemplate(on: date, calendar: calendar)
        return templates.first { $0.id == id }
    }

    private func reload() {
        do {
            templates = try WorkoutTemplateStore.local.load()
            library.load()
            loadError = schedule == nil ? "The saved schedule couldn’t be read." : nil
        } catch {
            loadError = error.localizedDescription
        }
    }
}

struct ForgeRoutinePreview: View {
    let routine: WorkoutTemplate
    let library: ExerciseLibrary
    let lastLoad: (UUID) -> WorkoutWeight?
    var back = "Train / Routine"
    var edit: (() -> Void)? = nil
    let start: () -> Void

    var body: some View {
        let exercises = routine.exercises.sorted { $0.position < $1.position }
        ForgeScroll(spacing: 18) {
            ForgePageHeader(title: routine.name, back: back)
            Text("\(exercises.count) exercises · \(exercises.reduce(0) { $0 + $1.targetSets }) sets")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            let displayed = Array(exercises.prefix(32))
            HStack(spacing: 10) {
                ForEach(displayed) { exercise in
                    ForgeSetStrip(count: exercise.targetSets, confirmed: 0, segmentWidth: 14)
                        .accessibilityHidden(true)
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 3).padding(.top, 4)
            HStack {
                Text("Exercises").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                if let edit {
                    Button("Edit routine", action: edit).font(ForgeType.font(14, weight: .semibold))
                }
            }.padding(.top, 10)
            VStack(spacing: 12) {
                ForEach(exercises) { item in
                    let title = library.name(for: item.exerciseId)
                    let detail = exerciseDetail(item)
                    if let exercise = library.exercises?.first(where: { $0.id == item.exerciseId }) {
                        NavigationLink {
                            ForgeExerciseDetail(exercise: exercise, library: library, back: routine.name)
                        } label: {
                            ForgeWorkoutRow(title: title, detail: detail)
                        }.buttonStyle(.plain)
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(title).font(ForgeType.font(17))
                            Text(detail).font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                        }.frame(maxWidth: .infinity, minHeight: 56, alignment: .leading)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Start workout", action: start).buttonStyle(ForgeActionStyle()).forgeFooter()
        }
    }

    private func exerciseDetail(_ item: TemplateExercise) -> String {
        let reps = item.repMin == item.repMax ? String(item.repMin) : "\(item.repMin)–\(item.repMax)"
        let detail = "\(item.targetSets) × \(reps)"
        guard let weight = lastLoad(item.exerciseId) else { return detail }
        let unit = item.preferredWeightUnit
        let amount = weight.value(in: unit).formatted(.number.precision(.fractionLength(0...2)))
        return "\(detail) · \(amount) \(unit.rawValue)"
    }

}

struct ForgeSetStrip: View {
    let count: Int
    let confirmed: Int
    var segmentWidth: CGFloat? = nil

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<min(max(count, 0), 32), id: \.self) { index in
                RoundedRectangle(cornerRadius: 4)
                    .fill(index < confirmed ? PhonePalette.action : PhonePalette.line)
                    .frame(maxWidth: segmentWidth)
                    .frame(height: 26)
            }
        }
        .accessibilityLabel("\(confirmed) of \(count) sets confirmed")
    }
}

struct ForgeBalanceCard: View {
    let store: PhoneWorkoutStore
    let library: ExerciseLibrary
    let referenceDate: Date
    @Environment(\.calendar) private var calendar

    private var counts: [(key: String, value: Int)] {
        let first = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: referenceDate)) ?? referenceDate
        let end = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: referenceDate)) ?? referenceDate
        return forgeMuscleTotals(
            store.completed.filter { $0.session.endedAt.map { $0 >= first && $0 < end } ?? false },
            catalog: library.exercises ?? []
        )
    }

    var body: some View {
        let totals = counts
        ViewThatFits(in: .horizontal) {
            if totals.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Your training map").font(ForgeType.font(18, weight: .semibold))
                    Text("Log a workout to see estimated sets by muscle group.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                }
            } else {
                HStack(alignment: .top, spacing: 24) {
                    total(totals)
                    rows(totals)
                }
                VStack(alignment: .leading, spacing: 12) {
                    total(totals)
                    rows(totals)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
        .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
    }

    private func total(_ counts: [(key: String, value: Int)]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(counts.reduce(0) { $0 + $1.value }.formatted())
                .font(ForgeType.font(36, relativeTo: .largeTitle, weight: .bold))
            Text("Working sets").font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
            Text("Last 7 days").font(ForgeType.font(12)).foregroundStyle(PhonePalette.muted)
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private func rows(_ counts: [(key: String, value: Int)]) -> some View {
        VStack(spacing: 10) {
            ForEach(Array(counts.prefix(3)), id: \.key) { row in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(row.key)
                        Spacer()
                        Text(row.value.formatted()).foregroundStyle(PhonePalette.muted)
                    }.font(ForgeType.font(12, relativeTo: .caption))
                    ProgressView(value: Double(row.value), total: Double(counts.first?.value ?? 1))
                        .tint(PhonePalette.action)
                }
            }
        }
    }
}

@MainActor
struct HomeTrainingHistory {
    let store: PhoneWorkoutStore
    let calendar: Calendar

    private var completed: [PhoneWorkoutSummary] {
        store.completed.filter { !$0.confirmedSets.isEmpty }
    }

    func finished(in days: [Date]) -> [PhoneWorkoutSummary] {
        completed.filter { workout in
            guard let end = workout.session.endedAt else { return false }
            return days.contains { calendar.isDate(end, inSameDayAs: $0) }
        }
    }

    func finished(on date: Date) -> [PhoneWorkoutSummary] { finished(in: [date]) }

    func lastLoad(for exerciseID: UUID) -> WorkoutWeight? {
        completed
            .flatMap { workout in
                workout.exercises.filter { $0.performance.exerciseId == exerciseID }.flatMap { exercise in
                    exercise.sets.compactMap { set -> (date: Date, weight: WorkoutWeight)? in
                        guard set.confirmed, let weight = set.weight else { return nil }
                        return (set.endedAt ?? workout.session.endedAt ?? workout.session.startedAt, weight)
                    }
                }
            }
            .max { $0.date < $1.date }?.weight
    }


}

enum PhoneSchedule {
    static var storageKey: String {
        #if DEBUG && targetEnvironment(simulator)
        if let testID = ProcessInfo.processInfo.environment["RAYDIUN_UI_TEST_STORE"],
           let uuid = UUID(uuidString: testID) {
            return "raydiun.phone.schedule.v1.\(uuid.uuidString)"
        }
        #endif
        return "raydiun.phone.schedule.v1"
    }

    static func decode(_ data: Data) -> [String: UUID]? {
        if data.isEmpty { return [:] }
        return try? JSONDecoder().decode([String: UUID].self, from: data)
    }

    static func week(containing date: Date, calendar: Calendar) -> [Date] {
        let start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    static func key(for date: Date, calendar: Calendar) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let day = gregorian.dateComponents([.year, .month, .day], from: date)
        return "\(day.year ?? 0)-\(day.month ?? 0)-\(day.day ?? 0)"
    }
}
