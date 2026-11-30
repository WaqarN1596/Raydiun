import SwiftUI
import Charts

struct PhoneWorkoutView: View {
    let store: PhoneWorkoutStore
    let preferredTemplateID: UUID?
    let setup: TrainingSetupStore
    let dismissWalkthrough: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var library = ExerciseLibrary()
    @State private var templates: [WorkoutTemplate] = []
    @State private var templateError: String?
    @State private var errorMessage: String?
    @State private var choosingExercise = false
    @State private var editingSet: SetRecord?
    @State private var selectedExercise: UUID?
    @State private var reps = ""
    @State private var weight = ""
    @State private var unit: WeightUnit = .kg
    @State private var restSeconds = 90
    @State private var setCommandID = UUID()
    @State private var finishedID: UUID?
    @State private var confirmingFinish = false

    var body: some View {
        NavigationStack {
            Group {
                if let error = store.loadError {
                    ContentUnavailableView("Workout data unavailable", systemImage: "exclamationmark.triangle",
                                           description: Text(error + " No changes can be saved."))
                } else if let workout = store.active {
                    activeContent(workout)
                } else if let finishedID, store.completed.contains(where: { $0.id == finishedID }) {
                    PhoneWorkoutLogView(store: store, workoutID: finishedID)
                } else {
                    startContent
                }
            }
            .raydiunScreen()
            .navigationTitle(store.active?.title ?? (finishedID == nil ? "Start Workout" : "Workout Summary"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .task {
                library.loadIfNeeded()
                reloadTemplates()
            }
            .sheet(isPresented: $choosingExercise) {
                NavigationStack {
                    Group {
                        if let exercises = library.exercises {
                            List(exercises) { exercise in
                                Button(exercise.name) {
                                    perform { try store.addExercise(exercise) }
                                    choosingExercise = false
                                }
                            }
                        } else {
                            ContentUnavailableView("Exercise library unavailable", systemImage: "exclamationmark.triangle")
                        }
                    }
                    .raydiunScreen()
                    .navigationTitle("Add Exercise")
                    .toolbar { Button("Cancel") { choosingExercise = false } }
                }
            }
            .sheet(isPresented: Binding(
                get: { selectedExercise != nil || editingSet != nil },
                set: { if !$0 { selectedExercise = nil; editingSet = nil } }
            )) {
                NavigationStack {
                    Form {
                        TextField("Reps", text: $reps).keyboardType(.numberPad)
                        TextField("Weight (optional)", text: $weight).keyboardType(.decimalPad)
                        Picker("Unit", selection: $unit) {
                            Text("kg").tag(WeightUnit.kg)
                            Text("lb").tag(WeightUnit.lb)
                        }
                    }
                    .raydiunScreen()
                    .navigationTitle(editingSet == nil ? "Log Set" : "Edit Set")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { selectedExercise = nil; editingSet = nil }
                        }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save", action: saveSet).disabled(Int(reps) == nil)
                        }
                    }
                }
            }
            .confirmationDialog("Finish workout?", isPresented: $confirmingFinish, titleVisibility: .visible) {
                Button("Finish and save") {
                    guard let id = store.active?.id else { return }
                    perform {
                        try store.finish()
                        finishedID = id
                    }
                }
            }
            .alert("Workout not saved", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "Try again.")
            }
        }
    }

    @ViewBuilder
    private var walkthroughGuide: some View {
        if [.start, .logSet, .finish, .viewLog].contains(setup.walkthrough) {
            Section {
                FirstWorkoutGuide(step: setup.walkthrough, onDismiss: dismissWalkthrough)
            }
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
        }
    }

    private var startContent: some View {
        List {
            walkthroughGuide
            if let preferred = templates.first(where: { $0.id == preferredTemplateID }) {
                Section("Scheduled workout") {
                    templateButton(preferred)
                }
                .listRowBackground(PhonePalette.surface)
            }
            Section("Manual training") {
                Button("Start Blank Workout", systemImage: "plus") {
                    perform { try store.start(template: nil, library: library) }
                }
            }
            .listRowBackground(PhonePalette.surface)
            if templateError != nil || templates.isEmpty || templates.contains(where: { $0.id != preferredTemplateID }) {
                savedTemplates
            }
            Section {
                Text("Manual iPhone logging only. Motion recognition and Watch tracking are unavailable.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            .listRowBackground(PhonePalette.surface)
        }
    }

    private func templateButton(_ template: WorkoutTemplate) -> some View {
        Button(template.name) {
            perform { try store.start(template: template, library: library) }
        }
    }

    private var savedTemplates: some View {
        Section("From a saved template") {
            if let templateError {
                Text(templateError).foregroundStyle(.secondary)
                Button("Retry", action: reloadTemplates)
            } else if templates.isEmpty {
                Text("No saved templates. Start blank or create one in Train.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(templates.filter { $0.id != preferredTemplateID }) { template in
                    templateButton(template)
                }
            }
        }
        .listRowBackground(PhonePalette.surface)
    }

    private func activeContent(_ workout: PhoneWorkoutSummary) -> some View {
        List {
            walkthroughGuide
            Section {
                ViewThatFits(in: .horizontal) {
                    HStack {
                        workoutElapsed(workout)
                        Spacer()
                        Text("\(workout.confirmedSets.count) confirmed sets").foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading) {
                        workoutElapsed(workout)
                        Text("\(workout.confirmedSets.count) confirmed sets").foregroundStyle(.secondary)
                    }
                }
                Text(workout.session.status == .paused ? "Paused" : "In progress")
                Label("Manual tracking", systemImage: "hand.tap").font(.subheadline)
                    .foregroundStyle(PhonePalette.action)
                if let end = workout.restEnd {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        let remaining = max(0, Int(end.timeIntervalSince(context.date).rounded(.up)))
                        Text(remaining == 0 ? "Rest complete" : "Rest: \(remaining)s remaining")
                            .font(.title2.monospacedDigit())
                        if remaining > 0 && workout.session.status != .paused {
                            HStack {
                                Button("−15s") { perform { try store.adjustRest(by: -15) } }
                                Button("+15s") { perform { try store.adjustRest(by: 15) } }
                                Button("Skip") { perform { try store.endRest() } }
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
                if workout.session.status == .paused {
                    Button("Resume", systemImage: "play.fill") { perform { try store.resume() } }
                } else {
                    Button("Pause", systemImage: "pause.fill") { perform { try store.pause() } }
                    Stepper("Rest: \(restSeconds)s", value: $restSeconds, in: 5...3600, step: 5)
                    Button("Start Rest", systemImage: "timer") { perform { try store.rest(seconds: restSeconds) } }
                }
            }
            .listRowBackground(PhonePalette.surface)
            ForEach(workout.exercises) { exercise in
                Section(exercise.name) {
                    ForEach(exercise.sets) { set in
                        HStack {
                            Text("Set \(set.index): \(set.reps) reps")
                            Spacer()
                            if let weight = set.weight {
                                Text("\(weight.value(in: weight.displayUnit), specifier: "%.1f") \(weight.displayUnit.rawValue)")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Undo", role: .destructive) { perform { try store.undoSet(set.id) } }
                            Button("Edit") { openEditor(for: set) }
                        }
                    }
                    if workout.session.status != .paused {
                        Button("Log Set", systemImage: "plus") { openEditor(for: exercise.id) }
                    }
                }
                .listRowBackground(PhonePalette.surface)
            }
            Section {
                Button("Add Exercise", systemImage: "plus") { choosingExercise = true }
                    .disabled(workout.session.status == .paused)
                Button("Finish Workout", systemImage: "checkmark") {
                    confirmingFinish = true
                }
            }
            .listRowBackground(PhonePalette.surface)
        }
    }

    private func workoutElapsed(_ workout: PhoneWorkoutSummary) -> some View {
        Text(workout.session.startedAt, style: .timer)
            .font(.title2.bold().monospacedDigit())
            .accessibilityLabel("Time since workout started")
    }

    private func openEditor(for performanceId: UUID) {
        editingSet = nil
        reps = ""
        let lastWeight = store.lastWeight(for: performanceId)
        unit = lastWeight?.displayUnit ?? .kg
        weight = lastWeight.map { $0.value(in: unit).formatted(.number.grouping(.never)) } ?? ""
        setCommandID = UUID()
        selectedExercise = performanceId
    }

    private func openEditor(for set: SetRecord) {
        selectedExercise = nil
        editingSet = set
        setCommandID = UUID()
        reps = String(set.reps)
        unit = set.weight?.displayUnit ?? .kg
        weight = set.weight.map { String($0.value(in: unit)) } ?? ""
    }

    private func saveSet() {
        guard let count = Int(reps), count > 0, count <= 999 else {
            errorMessage = "Reps must be between 1 and 999."
            return
        }
        let trimmed = weight.trimmingCharacters(in: .whitespacesAndNewlines)
        var amount: WorkoutWeight?
        if !trimmed.isEmpty {
            guard let value = try? Double(trimmed, format: .number), let valid = WorkoutWeight(value: value, unit: unit) else {
                errorMessage = "Enter a nonnegative, finite weight."
                return
            }
            amount = valid
        }
        do {
            if let editingSet {
                try store.editSet(editingSet.id, reps: count, weight: amount, commandId: setCommandID)
            } else if let selectedExercise {
                try store.recordSet(performanceId: selectedExercise, reps: count, weight: amount,
                                    restSeconds: restSeconds, commandId: setCommandID)
            }
            editingSet = nil
            selectedExercise = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func reloadTemplates() {
        do {
            templates = try WorkoutTemplateStore.local.load()
            templateError = nil
        } catch {
            templateError = "Saved templates could not be read. Blank workouts remain available."
        }
    }

    private func perform(_ operation: () throws -> Void) {
        do { try operation() } catch { errorMessage = error.localizedDescription }
    }
}

struct PhoneWorkoutLogView: View {
    let store: PhoneWorkoutStore
    var workoutID: UUID? = nil
    @State private var editing: SetRecord?

    private var workouts: [PhoneWorkoutSummary] {
        guard let workoutID else { return store.completed }
        return store.completed.filter { $0.id == workoutID }
    }

    var body: some View {
        Group {
            if store.loadError != nil {
                ContentUnavailableView("Workout history unavailable", systemImage: "exclamationmark.triangle")
            } else if workouts.isEmpty {
                ContentUnavailableView("No completed workouts", systemImage: "book.closed",
                                       description: Text("Finish a workout to see it here."))
            } else {
                List {
                    ForEach(workouts) { workout in
                        Section {
                            if workout.confirmedSets.isEmpty {
                                Text("No sets logged").foregroundStyle(.secondary)
                            }
                            ForEach(workout.exercises) { exercise in
                                ForEach(exercise.sets.filter(\.confirmed)) { set in
                                    Button {
                                        editing = set
                                    } label: {
                                        LabeledContent(exercise.name) {
                                            VStack(alignment: .trailing) {
                                                Text("Set \(set.index) · \(set.reps) reps")
                                                if let weight = set.weight {
                                                    Text("\(weight.value(in: weight.displayUnit), specifier: "%.1f") \(weight.displayUnit.rawValue)")
                                                }
                                            }
                                        }
                                    }
                                    .accessibilityHint("Edit this set")
                                    .accessibilityIdentifier("history.editSet")
                                }
                            }
                        } header: {
                            VStack(alignment: .leading) {
                                Text(workout.title)
                                if let end = workout.session.endedAt { Text(end.formatted(date: .abbreviated, time: .shortened)) }
                            }
                        }
                    }
                }
            }
        }
        .raydiunScreen()
        .navigationTitle(workoutID == nil ? "Workout History" : "Workout Summary")
        .sheet(item: $editing) { set in
            SavedSetEditor(store: store, set: set)
        }
    }
}

private struct SavedSetEditor: View {
    let store: PhoneWorkoutStore
    let set: SetRecord
    @Environment(\.dismiss) private var dismiss
    @State private var reps = ""
    @State private var weight = ""
    @State private var unit: WeightUnit = .kg
    @State private var commandID = UUID()
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Reps", text: $reps).keyboardType(.numberPad)
                TextField("Weight (optional)", text: $weight).keyboardType(.decimalPad)
                Picker("Unit", selection: $unit) {
                    Text("kg").tag(WeightUnit.kg)
                    Text("lb").tag(WeightUnit.lb)
                }
                if let error { Text(error).foregroundStyle(.red) }
            }
            .navigationTitle("Correct Set")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onAppear {
                reps = String(set.reps)
                unit = set.weight?.displayUnit ?? .kg
                weight = set.weight.map { $0.value(in: unit).formatted(.number.grouping(.never)) } ?? ""
            }
        }
    }

    private func save() {
        guard let count = Int(reps), (1...999).contains(count) else {
            error = "Enter 1 to 999 reps."
            return
        }
        let text = weight.trimmingCharacters(in: .whitespacesAndNewlines)
        var amount: WorkoutWeight?
        if !text.isEmpty {
            guard let number = try? Double(text, format: .number),
                  let valid = WorkoutWeight(value: number, unit: unit) else {
                error = "Enter a nonnegative weight."
                return
            }
            amount = valid
        }
        do {
            try store.editSet(set.id, reps: count, weight: amount, commandId: commandID)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct PhoneTrainingBalance: View {
    let store: PhoneWorkoutStore
    let library: ExerciseLibrary
    @Environment(\.calendar) private var calendar

    private var confirmedExercises: [PhoneWorkoutExercise] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return store.completed.filter { $0.session.endedAt.map(week.contains) == true }.flatMap(\.exercises)
    }

    private var counts: [(key: String, value: Int)] {
        let categories = Dictionary(uniqueKeysWithValues: (library.exercises ?? []).map { ($0.id, $0.movementCategory) })
        var totals: [String: Int] = [:]
        for exercise in confirmedExercises {
            let count = exercise.sets.filter(\.confirmed).count
            guard count > 0 else { continue }
            let category = exercise.performance.exerciseId.flatMap { categories[$0] } ?? "Uncategorized"
            totals[category, default: 0] += count
        }
        return totals.sorted { $0.key < $1.key }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Confirmed sets this week").font(.subheadline.weight(.semibold))
            if counts.isEmpty {
                Text("Finish a workout to see your training balance.").foregroundStyle(PhonePalette.muted)
            } else {
                let totalReps = confirmedExercises.flatMap(\.sets).filter(\.confirmed).reduce(0) { $0 + $1.reps }
                LabeledContent("Total reps", value: String(totalReps))
                    .accessibilityIdentifier("progress.totalReps")
                ForEach(counts, id: \.key) { category in
                    LabeledContent(category.key, value: String(category.value))
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .raydiunCard()
    }
}

struct PhoneWorkoutProgressView: View {
    let store: PhoneWorkoutStore
    var openedHistory: () -> Void = {}
    @State private var library = ExerciseLibrary()
    @State private var selectedExercise: UUID?
    @State private var range = Period.fourWeeks
    @Environment(\.calendar) private var calendar

    private enum Period: String, CaseIterable {
        case fourWeeks = "4 weeks", twelveWeeks = "12 weeks", allTime = "All time"
        var weeks: Int? {
            switch self {
            case .fourWeeks: 4
            case .twelveWeeks: 12
            case .allTime: nil
            }
        }
    }

    private struct StrengthPoint: Identifiable {
        let id: UUID
        let date: Date
        let load: Double
    }

    private var strengthExercises: [(id: UUID, name: String)] {
        var names: [UUID: String] = [:]
        for exercise in store.completed.flatMap(\.exercises) {
            guard let id = exercise.performance.exerciseId, names[id] == nil,
                  exercise.sets.contains(where: { $0.confirmed && $0.weight != nil }) else { continue }
            names[id] = exercise.name
        }
        return names.map { (id: $0.key, name: $0.value) }.sorted { $0.name < $1.name }
    }

    private var points: [StrengthPoint] {
        guard let exercise = selectedExercise ?? strengthExercises.first?.id else { return [] }
        let earliest = range.weeks.flatMap { calendar.date(byAdding: .weekOfYear, value: -$0, to: .now) } ?? .distantPast
        return store.completed.compactMap { workout in
            guard let date = workout.session.endedAt, date >= earliest,
                  let load = workout.exercises.filter({ $0.performance.exerciseId == exercise }).flatMap(\.sets)
                    .filter(\.confirmed).compactMap({ $0.weight?.value(in: .kg) }).max() else { return nil }
            return StrengthPoint(id: workout.id, date: date, load: load)
        }.sorted { $0.date < $1.date }
    }

    var body: some View {
        List {
            if let error = store.loadError {
                ContentUnavailableView("Progress unavailable", systemImage: "exclamationmark.triangle",
                                       description: Text(error))
            } else {
                Section("Strength progression") {
                    Picker("Period", selection: $range) {
                        ForEach(Period.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    if !strengthExercises.isEmpty {
                        Picker("Exercise", selection: $selectedExercise) {
                            Text("First available").tag(UUID?.none)
                            ForEach(strengthExercises, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                    if points.count < 2 {
                        Text("Log weight in two workouts for the same exercise to see a trend.")
                            .foregroundStyle(.secondary)
                    } else {
                        Chart(points) { point in
                            LineMark(x: .value("Workout date", point.date), y: .value("Heaviest set (kg)", point.load))
                            PointMark(x: .value("Workout date", point.date), y: .value("Heaviest set (kg)", point.load))
                        }
                        .foregroundStyle(PhonePalette.action)
                        .frame(minHeight: 160)
                        .accessibilityLabel("Heaviest confirmed set per workout in kilograms")
                    }
                }
                Section("Training balance") {
                    PhoneTrainingBalance(store: store, library: library)
                }
                NavigationLink {
                    PhoneWorkoutLogView(store: store).onAppear(perform: openedHistory)
                } label: {
                    Label("Workout History", systemImage: "book.closed")
                }
                .accessibilityIdentifier("progress.history")
            }
        }
        .raydiunScreen()
        .navigationTitle("Progress")
        .task { library.loadIfNeeded() }
    }
}
