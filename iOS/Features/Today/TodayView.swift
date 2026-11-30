import SwiftUI
import UniformTypeIdentifiers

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
                ForgeRoutinePreview(routine: preview, library: library, lastLoad: history.lastLoad(for:)) {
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
        if case .flexible = state {
            Text("YOUR TRAINING SPACE").font(ForgeType.font(12, relativeTo: .caption))
                .foregroundStyle(PhonePalette.muted).frame(minHeight: 58)
        } else if typeSize.isAccessibilitySize {
            ScrollView(.horizontal) { HStack(spacing: 4) { dayCells } }
                .scrollIndicators(.hidden)
        } else {
            HStack(spacing: 4) { dayCells }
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
                    Text("elapsed · \(workout.confirmedSets.count) sets confirmed")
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
        let first = !store.completed.contains { !$0.confirmedSets.isEmpty }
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
                Button("Explore atlas ›", action: store.completed.contains { !$0.confirmedSets.isEmpty } ? openAtlas : openProgress)
                    .buttonStyle(.plain).font(ForgeType.font(13, relativeTo: .footnote)).foregroundStyle(PhonePalette.action)
            }
            ForgeBalanceCard(store: store, library: library, referenceDate: selectedDate)
        }
    }

    private func activeDetails(_ workout: PhoneWorkoutSummary) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Today’s training").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            ForEach(workout.exercises.prefix(3)) { exercise in
                Button { openWorkout(nil) } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(exercise.name).font(ForgeType.font(17))
                            Text("\(exercise.sets.filter(\.confirmed).count) sets confirmed")
                                .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").foregroundStyle(PhonePalette.muted)
                    }
                    .frame(minHeight: 54)
                }.buttonStyle(.plain)
            }
            if workout.restEnd != nil {
                Button("Open rest timer  ›", action: openRest)
                    .foregroundStyle(PhonePalette.action)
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
    var edit: (() -> Void)? = nil
    let start: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text(routine.name).font(ForgeType.font(34, relativeTo: .largeTitle, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("\(routine.exercises.count) exercises · \(routine.exercises.reduce(0) { $0 + $1.targetSets }) sets")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                ForgeSetStrip(count: routine.exercises.reduce(0) { $0 + $1.targetSets }, confirmed: 0)
                Text("Exercises").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                ForEach(routine.exercises.sorted { $0.position < $1.position }) { item in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(library.name(for: item.exerciseId)).font(ForgeType.font(17))
                        let load = lastLoad(item.exerciseId).map {
                            " · " + $0.value(in: item.preferredWeightUnit).formatted(.number.precision(.fractionLength(0...2))) + " " + item.preferredWeightUnit.rawValue
                        } ?? ""
                        Text("\(item.targetSets) × \(item.repMin)–\(item.repMax)" + load)
                            .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                    }.frame(minHeight: 48, alignment: .topLeading)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .navigationTitle("Routine")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if let edit {
                ToolbarItem(placement: .topBarTrailing) { Button("Edit routine", action: edit) }
            }
        }
        .safeAreaInset(edge: .bottom) {
            Button("Start workout", action: start).buttonStyle(ForgeActionStyle())
                .padding(.horizontal, 24).padding(.bottom, 12).background(PhonePalette.canvas)
        }
    }
}

struct ForgeSetStrip: View {
    let count: Int
    let confirmed: Int

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<min(max(count, 0), 32), id: \.self) { index in
                RoundedRectangle(cornerRadius: 4)
                    .fill(index < confirmed ? PhonePalette.action : PhonePalette.line)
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

private func forgeMuscleTotals(_ workouts: [PhoneWorkoutSummary], catalog: [ExerciseDefinition]) -> [(key: String, value: Int)] {
    let categories = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0.movementCategory) })
    var totals: [String: Int] = [:]
    for exercise in workouts.flatMap(\.exercises) {
        let count = exercise.sets.filter { $0.confirmed && $0.kind != .warmUp }.count
        guard count > 0 else { continue }
        totals[exercise.performance.exerciseId.flatMap { categories[$0] } ?? "Uncategorized", default: 0] += count
    }
    return totals.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
}

struct ForgeAtlasView: View {
    let store: PhoneWorkoutStore
    @Environment(\.calendar) private var calendar
    @State private var library = ExerciseLibrary()
    @State private var period = Period.week
    @State private var allGroups = false

    private enum Period: String, CaseIterable {
        case week = "7 days", month = "30 days", session = "Session"
    }

    private var rows: [(key: String, value: Int)] {
        if period == .session {
            return forgeMuscleTotals(Array(store.completed.prefix(1)), catalog: library.exercises ?? [])
        }
        let first = calendar.date(byAdding: .day, value: period == .week ? -6 : -29, to: calendar.startOfDay(for: .now)) ?? .now
        return forgeMuscleTotals(
            store.completed.filter { $0.session.endedAt.map { $0 >= first } ?? false },
            catalog: library.exercises ?? []
        )
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForgeScreenTitle("Muscle Atlas")
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.pickerStyle(.segmented)
                HStack(spacing: 8) {
                    anatomy("AtlasAnterior", label: "FRONT")
                    anatomy("AtlasPosterior", label: "BACK")
                }
                .frame(maxWidth: .infinity).padding(20)
                .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                Text("ESTIMATED SET CONTRIBUTION")
                    .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                if rows.isEmpty {
                    Text("Log a workout to see estimated set contribution.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                } else {
                    ForEach(Array(rows.prefix(3)), id: \.key) { row in
                        VStack(spacing: 8) {
                            LabeledContent(row.key, value: "\(row.value) sets").font(ForgeType.font(15))
                            ProgressView(value: Double(row.value), total: Double(rows.first?.value ?? 1))
                                .tint(PhonePalette.action)
                        }
                    }
                }
                Text("Illustration is schematic. Bars estimate sets from logged exercises, not activation or recovery.")
                    .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .task { library.loadIfNeeded() }
        .navigationDestination(isPresented: $allGroups) {
            List {
                ForEach(rows, id: \.key) { row in
                    LabeledContent(row.key, value: "\(row.value) sets")
                }
            }.raydiunScreen().navigationTitle("Muscle groups")
        }
        .safeAreaInset(edge: .bottom) {
            Button("View all muscle groups") { allGroups = true }
                .buttonStyle(ForgeActionStyle()).padding(.horizontal, 24).padding(.bottom, 12)
                .background(PhonePalette.canvas)
        }
    }

    private func anatomy(_ asset: String, label: String) -> some View {
        VStack(spacing: 12) {
            Image(asset).accessibilityHidden(true)
            Text(label).font(ForgeType.font(12)).foregroundStyle(PhonePalette.muted)
        }
    }
}

struct ForgeIntelligenceView: View {
    let store: PhoneWorkoutStore
    let openProgress: () -> Void
    let openCoach: () -> Void
    @State private var showingEvidence = false

    private var latest: PhoneWorkoutSummary? { store.completed.first { !$0.confirmedSets.isEmpty } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForgeScreenTitle("Training intelligence")
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("BUILT FROM YOUR TRAINING LOG")
                            .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                        Spacer()
                        Button("All insights ›") { showingEvidence = true }
                            .font(ForgeType.font(13, weight: .semibold)).foregroundStyle(PhonePalette.action)
                    }
                    Text("What matters for your next session.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                }
                Divider().overlay(PhonePalette.line)
                VStack(alignment: .leading, spacing: 8) {
                    Text("REVIEW · CONFIRMED SETS")
                        .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                    Text(latest?.title ?? "Build your baseline").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    Text(latest.map { "\($0.confirmedSets.count) confirmed sets in your latest session." } ??
                         "Your training insights will appear as you log workouts.")
                        .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
                    Button("Review evidence ›") { showingEvidence = true }
                        .font(ForgeType.font(14, weight: .semibold)).foregroundStyle(PhonePalette.action)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                NavigationLink {
                    ForgeAtlasView(store: store)
                } label: {
                    ForgeWorkoutRow(title: "Training balance", detail: "Weekly sets by muscle group")
                }.buttonStyle(.plain)
                Divider().overlay(PhonePalette.line)
                Button(action: openProgress) {
                    ForgeWorkoutRow(title: "Strength trend", detail: "Compare confirmed sets across sessions")
                }.buttonStyle(.plain)
                Divider().overlay(PhonePalette.line)
                Button(action: openCoach) {
                    ForgeWorkoutRow(title: "Ask FORGE", detail: "Review your local training report")
                }.buttonStyle(.plain)
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showingEvidence) {
            PhoneWorkoutLogView(store: store, workoutID: latest?.id)
        }
    }
}

@MainActor
private struct HomeTrainingHistory {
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

struct ForgePlanView: View {
    @Binding var selectedDate: Date
    let setup: TrainingSetupStore
    let store: PhoneWorkoutStore
    let isVisible: Bool
    let openSetup: () -> Void
    @Environment(\.calendar) private var calendar
    @AppStorage(PhoneSchedule.storageKey) private var scheduleData = Data()
    @State private var templates: [WorkoutTemplate] = []
    @State private var editingDay: Day?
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

    private var completedDays: Int {
        week.filter { day in
            guard let routine = routine(on: day) else { return false }
            return store.completed.contains {
                $0.session.templateId == routine.id && !$0.confirmedSets.isEmpty
                    && calendar.isDate($0.session.endedAt ?? $0.session.startedAt, inSameDayAs: day)
            }
        }.count
    }

    private func routine(on date: Date) -> WorkoutTemplate? {
        let id = PhoneSchedule.decode(scheduleData)?[PhoneSchedule.key(for: date, calendar: calendar)]
            ?? setup.recurringTemplate(on: date, calendar: calendar)
        return templates.first { $0.id == id }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("YOUR TRAINING WEEK").font(ForgeType.font(12)).foregroundStyle(PhonePalette.muted)
                HStack {
                    ForgeScreenTitle("Plan")
                    Button("Goals ›", action: openSetup)
                        .font(ForgeType.font(14, weight: .semibold)).foregroundStyle(PhonePalette.action)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: 4) {
                        ForEach(week, id: \.self) { day in
                            Button {
                                selectedDate = day
                            } label: {
                                VStack(spacing: 5) {
                                    Text(day.formatted(.dateTime.weekday(.narrow))).font(ForgeType.font(11))
                                    Text(day.formatted(.dateTime.day())).font(ForgeType.font(17, weight: .semibold))
                                    Circle().fill(routine(on: day) == nil ? PhonePalette.line : PhonePalette.action)
                                        .frame(width: 5, height: 5)
                                }
                                .frame(minWidth: 46, minHeight: 58)
                                .foregroundStyle(calendar.isDate(day, inSameDayAs: selectedDate) ? PhonePalette.action : PhonePalette.ink)
                                .background(PhonePalette.surface, in: .rect(cornerRadius: 12))
                            }.buttonStyle(.plain)
                                .accessibilityLabel(day.formatted(date: .complete, time: .omitted))
                        }
                    }
                }.scrollIndicators(.hidden)
                let planned = week.filter { routine(on: $0) != nil }.count
                LabeledContent("Sessions planned", value: planned.formatted())
                    .font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                ProgressView(value: Double(completedDays), total: Double(max(planned, 1)))
                    .tint(PhonePalette.action)
                    .accessibilityLabel("\(completedDays) of \(planned) planned sessions completed")
                HStack {
                    Text("This week").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    Spacer()
                    DatePicker("Edit week", selection: $selectedDate, displayedComponents: .date)
                        .labelsHidden().accessibilityLabel("Choose training week")
                }
                ForEach(week, id: \.self) { date in
                    Button {
                        editingDay = Day(date: date)
                    } label: {
                        let count = store.completed.filter {
                            !$0.confirmedSets.isEmpty && calendar.isDate($0.session.endedAt ?? $0.session.startedAt, inSameDayAs: date)
                        }.count
                        let routine = routine(on: date)
                        ForgeWorkoutRow(
                            title: date.formatted(.dateTime.weekday(.abbreviated).day()) + "  ·  " + (routine?.name ?? "Rest"),
                            detail: count > 0 ? "\(count) completed" : routine.map { "\($0.exercises.count) exercises" } ?? "Planned recovery"
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier(calendar.isDateInToday(date) ? "plan.day.today" : "plan.day")
                }
            }.frame(maxWidth: 560).padding(.horizontal, 24).padding(.bottom, 14)
                .frame(maxWidth: .infinity)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .onAppear(perform: reload)
        .onChange(of: isVisible) { _, visible in if visible { reload() } }
        .onChange(of: setup.revision) { _, _ in reload() }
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
                        Button("Make rest day", role: .destructive) { assign(nil, on: day.date) }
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

    private func reload() {
        do { templates = try WorkoutTemplateStore.local.load() }
        catch { failure = error.localizedDescription }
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

struct ForgeImportHistoryView: View {
    let store: PhoneWorkoutStore
    @State private var library = ExerciseLibrary()
    @State private var showingPicker = false
    @State private var defaultCSVUnit: WeightUnit?
    @State private var preview: PhoneHistoryImport?
    @State private var confirming = false
    @State private var imported: Int?
    @State private var error: String?

    private var existing: Set<UUID> { Set(store.sessions.map(\.id)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForgeScreenTitle(imported != nil ? "Import complete" : preview != nil ? "Import preview" : "Import history")
                if let imported {
                    Text("\(imported) workouts saved to this device.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                } else if let preview {
                    let conflicts = preview.workouts.filter { existing.contains($0.id) }.count
                    Text("\(preview.workouts.count - conflicts) workouts ready to import")
                        .font(ForgeType.font(18, weight: .semibold))
                    if conflicts > 0 {
                        Text("\(conflicts) existing workouts will be skipped.")
                            .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                    }
                    let catalog = library.exercises ?? []
                    let mapped = preview.workouts.flatMap(\.exercises).map(\.name)
                    let unmatched = Set(mapped.filter { name in
                        !catalog.contains { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }
                    })
                    if !unmatched.isEmpty {
                        Text("Unmatched exercises will keep their imported names: " + unmatched.sorted().joined(separator: ", "))
                            .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
                    }
                    ForEach(preview.workouts) { workout in
                        ForgeWorkoutRow(title: workout.title,
                                        detail: existing.contains(workout.id) ? "Already on this device" :
                                            "\(workout.exercises.flatMap(\.sets).count) confirmed sets")
                    }
                    Button("Import workouts") { confirming = true }
                        .buttonStyle(ForgeActionStyle()).disabled(preview.workouts.count == conflicts)
                    Button("Choose another file") { showingPicker = true }
                } else {
                    Text("Bring past workouts into your training log.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                    ForEach(["Heavy", "Strong", "Other CSV"], id: \.self) { source in
                        Button { showingPicker = true } label: {
                            ForgeWorkoutRow(title: source, detail: "Review imported exercise names and units")
                        }.buttonStyle(.plain)
                    }
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Before importing").font(ForgeType.font(20, weight: .semibold))
                        Text("Review exercise names, units and duplicates before you confirm.")
                            .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(16)
                        .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                    Picker("If the CSV has no units", selection: $defaultCSVUnit) {
                        Text("Require units").tag(WeightUnit?.none)
                        Text("Kilograms").tag(Optional(WeightUnit.kg))
                        Text("Pounds").tag(Optional(WeightUnit.lb))
                    }
                    Button("Choose workout file") { showingPicker = true }.buttonStyle(ForgeActionStyle())
                    DisclosureGroup("Supported file format") {
                        Text("CSV requires a start time, exercise name and rep count. Include a weight unit for weighted sets. You can also use a version 1 JSON file with a workouts array. Each workout has id, title, startedAt, endedAt, and exercises. Dates use ISO 8601. Each exercise has name and sets. Sets require reps and can include weight with kilograms and displayUnit (kg or lb).")
                            .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted).padding(.top, 8)
                    }
                }
                if let error { Text(error).foregroundStyle(.orange) }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .toolbar(.visible, for: .navigationBar)
        .navigationBarTitleDisplayMode(.inline)
        .task { library.loadIfNeeded() }
        .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.commaSeparatedText, .json]) { result in
            do {
                preview = try PhoneHistoryImport.read(result.get(), defaultCSVUnit: defaultCSVUnit)
                error = nil
            } catch { self.error = error.localizedDescription }
        }
        .confirmationDialog("Save workout history?", isPresented: $confirming) {
            Button("Save to this device") {
                guard let preview else { return }
                do {
                    imported = try store.importHistory(preview, library: library)
                    self.preview = nil
                    error = nil
                } catch { self.error = error.localizedDescription }
            }
        } message: {
            Text("Existing workouts and corrections are preserved.")
        }
    }
}
