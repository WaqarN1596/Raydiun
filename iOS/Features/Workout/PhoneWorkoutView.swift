import SwiftUI

struct PhoneWorkoutView: View {
    let store: PhoneWorkoutStore
    let preferredTemplateID: UUID?
    let setup: TrainingSetupStore
    var initiallyShowingRest = false
    var initiallyShowingAssistant = false
    let dismissWalkthrough: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var library = ExerciseLibrary()
    @State private var templates: [WorkoutTemplate] = []
    @State private var templateError: String?
    @State private var errorMessage: String?
    @State private var editingSet: SetRecord?
    @State private var selectedExercise: UUID?
    @State private var reps = ""
    @State private var weight = ""
    @State private var unit: WeightUnit = .kg
    @State private var restSeconds = 90
    @State private var setCommandID = UUID()
    @State private var finishedID: UUID?
    @State private var selectedPerformance: UUID?
    @State private var replacingPerformance: UUID?
    @State private var optionsSet: SetRecord?
    @State private var detail: Detail?

    private enum Detail: Hashable { case exercisePicker, routines, rest, assistant, setOptions, finish }
    @State private var notes = ""

    var body: some View {
        NavigationStack {
            Group {
                if let error = store.loadError {
                    ContentUnavailableView("Workout data unavailable", systemImage: "exclamationmark.triangle",
                                           description: Text(error + " No changes can be saved."))
                } else if let workout = store.active {
                    activeContent(workout)
                } else if let finishedID, let finished = store.completed.first(where: { $0.id == finishedID }) {
                    ForgeWorkoutSummary(workout: finished, correctionStore: store, back: "Workout", done: { dismiss() })
                } else {
                    startContent
                }
            }
            .raydiunScreen()
            .navigationTitle(store.active == nil && finishedID == nil ? "Start Workout" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Today", systemImage: "chevron.left") { dismiss() }
                        .accessibilityIdentifier("workout.close")
                }
                if let active = store.active, !active.exercises.isEmpty {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button {
                            detail = .assistant
                        } label: {
                            Image("ForgeMark").frame(width: 30, height: 30)
                        }.accessibilityLabel("Workout assistant")
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Finish") { detail = .finish }
                            .accessibilityIdentifier("workout.finish")
                    }
                }
            }
            .task {
                library.loadIfNeeded()
                reloadTemplates()
                if initiallyShowingRest { detail = .rest }
                if initiallyShowingAssistant { detail = .assistant }
            }
            .navigationDestination(item: $detail, destination: detailContent)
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
            .alert("Workout not saved", isPresented: Binding(
                get: { errorMessage != nil }, set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "Try again.")
            }
        }
    }

    @ViewBuilder private func detailContent(_ screen: Detail) -> some View {
        switch screen {
        case .exercisePicker:
            ForgeExercisePicker(library: library, title: replacingPerformance == nil ? "Add exercise" : "Swap exercise") { exercise in
                do {
                    if let replacingPerformance {
                        try store.substituteExercise(replacingPerformance, with: exercise)
                        selectedPerformance = replacingPerformance
                    } else {
                        try store.addExercise(exercise)
                        selectedPerformance = store.active?.exercises.last?.id
                    }
                    detail = nil
                } catch {
                    errorMessage = error.localizedDescription
                }
            }
        case .routines:
            List(templates) { template in
                Button(template.name) {
                    do {
                        try store.configureEmptyWorkout(with: template, library: library)
                        detail = nil
                    } catch {
                        errorMessage = error.localizedDescription
                    }
                }
            }
            .overlay { if templates.isEmpty { ContentUnavailableView("No saved routines", systemImage: "list.bullet") } }
            .raydiunScreen().navigationTitle("Train")
        case .rest:
            restPage
        case .assistant:
            if let workout = store.active {
                ForgeWorkoutAssistant(workout: workout, restSeconds: $restSeconds) { detail = nil }
            }
        case .setOptions:
            if let optionsSet {
                ForgeSetOptionsView(set: optionsSet,
                                    exercise: store.active?.exercises.first { $0.id == optionsSet.performanceId }?.name ?? "Exercise") { kind, effort in
                    try store.editSetOptions(optionsSet.id, kind: kind, repetitionsInReserve: effort)
                    detail = nil
                } remove: {
                    try store.undoSet(optionsSet.id)
                    detail = nil
                }
            }
        case .finish:
            if let workout = store.active { finishPage(workout) }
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

    @ViewBuilder private func activeContent(_ workout: PhoneWorkoutSummary) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForgeScreenTitle(workout.exercises.isEmpty ? "New workout" : workout.title)
                if [.start, .logSet, .finish, .viewLog].contains(setup.walkthrough) {
                    FirstWorkoutGuide(step: setup.walkthrough, onDismiss: dismissWalkthrough)
                }
                if workout.exercises.isEmpty {
                    emptyWorkout(workout)
                } else {
                    workoutHeader(workout)
                    if let exercise = workout.exercises.first(where: { $0.id == selectedPerformance }) ?? workout.exercises.first {
                        setTable(exercise, workout: workout)
                        exerciseQueue(workout, current: exercise.id)
                    }
                    Button("Add exercise", systemImage: "plus") {
                        replacingPerformance = nil
                        detail = .exercisePicker
                    }
                        .disabled(workout.session.status == .paused)
                    if workout.session.status == .paused {
                        Button("Resume workout") { perform { try store.resume() } }
                    } else {
                        Button("Pause workout") { perform { try store.pause() } }
                    }
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(.horizontal, 24).padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let end = workout.restEnd {
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    if end > clock.date {
                        Button { detail = .rest } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("REST").font(ForgeType.font(12)).foregroundStyle(PhonePalette.muted)
                                    Text(timer(end.timeIntervalSince(clock.date)))
                                        .font(ForgeType.font(34, relativeTo: .largeTitle, weight: .bold)).monospacedDigit()
                                }
                                Spacer()
                                Text("Open rest timer ›").font(ForgeType.font(13)).foregroundStyle(PhonePalette.action)
                            }
                            .padding(14)
                            .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                        }
                        .buttonStyle(.plain).padding(.horizontal, 24).padding(.vertical, 8)
                    }
                }
            }
        }
    }

    private func emptyWorkout(_ workout: PhoneWorkoutSummary) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(workout.session.startedAt, style: .timer)
                    .font(ForgeType.font(48, relativeTo: .largeTitle, weight: .bold)).monospacedDigit()
                Text("0 confirmed sets · Manual tracking").font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            }
            Divider().overlay(PhonePalette.line).padding(.vertical, 8)
            ForgeScreenTitle("Make this session your own.")
            Text("Add an exercise to start your first set. You can change the routine at any point.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            Button("Add exercise") {
                replacingPerformance = nil
                detail = .exercisePicker
            }
                .buttonStyle(ForgeActionStyle()).padding(.top, 38)
                .accessibilityIdentifier("workout.addExercise")
            Button { detail = .routines } label: {
                ForgeWorkoutRow(title: "Start from a routine", detail: "Choose an existing template")
            }.buttonStyle(.plain)
            Text("Your workout is saved as you go.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted).padding(.top, 48)
        }
    }

    private func plannedSets(_ workout: PhoneWorkoutSummary) -> Int? {
        workout.plannedSetCount
            ?? templates.first { $0.id == workout.session.templateId }?.exercises.reduce(0) { $0 + $1.targetSets }
    }

    private func workoutHeader(_ workout: PhoneWorkoutSummary) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(workout.session.startedAt, style: .timer)
                    .font(ForgeType.font(24, relativeTo: .title2, weight: .bold)).monospacedDigit().fixedSize()
                let confirmed = workout.confirmedSets.count
                Text(plannedSets(workout).map { "\(confirmed) / \($0) sets" } ?? "\(confirmed) confirmed sets")
                    .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
            }
            if let total = plannedSets(workout) {
                ForgeSetStrip(count: total, confirmed: workout.confirmedSets.count)
            }
            VStack(alignment: .leading, spacing: 4) {
                Text(workout.session.status == .paused ? "Paused" : "Manual tracking")
                    .font(ForgeType.font(15, weight: .semibold)).foregroundStyle(PhonePalette.action)
                Text("Watch optional").font(ForgeType.font(12)).foregroundStyle(PhonePalette.muted)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(PhonePalette.surface, in: .rect(cornerRadius: 12))
        }
    }

    private func setTable(_ exercise: PhoneWorkoutExercise, workout: PhoneWorkoutSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(exercise.name).font(ForgeType.font(24, relativeTo: .title2, weight: .semibold))
                Spacer()
                if exercise.sets.isEmpty && workout.session.status != .paused {
                    Button("Substitute exercise", systemImage: "arrow.triangle.swap") {
                        replacingPerformance = exercise.id
                        detail = .exercisePicker
                    }
                    .labelStyle(.iconOnly).frame(minWidth: 44, minHeight: 44)
                }
            }
            VStack(spacing: 0) {
                HStack {
                    Text("SET").frame(width: 32, alignment: .leading)
                    Text("WEIGHT").frame(maxWidth: .infinity, alignment: .leading)
                    Text("REPS").frame(width: 55)
                    Text("DONE").frame(width: 45)
                }
                .font(ForgeType.font(11, relativeTo: .caption2)).foregroundStyle(PhonePalette.muted)
                .padding(.horizontal, 12).padding(.vertical, 10)
                ForEach(exercise.sets) { set in
                    Divider().overlay(PhonePalette.line)
                    Button { openEditor(for: set) } label: {
                        HStack {
                            Text(set.index.formatted()).frame(width: 32, alignment: .leading)
                            Text(set.weight.map { "\($0.value(in: $0.displayUnit).formatted()) \($0.displayUnit.rawValue)" } ?? "—")
                                .frame(maxWidth: .infinity, alignment: .leading)
                            Text(set.reps.formatted()).frame(width: 55)
                            Image(systemName: "checkmark").frame(width: 45, height: 44)
                                .foregroundStyle(PhonePalette.onAction)
                                .background(PhonePalette.action, in: .rect(cornerRadius: 12))
                        }
                        .font(ForgeType.font(15)).padding(.horizontal, 12).padding(.vertical, 5)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Set \(set.index): \(set.reps) reps")
                    .accessibilityHint("Edit confirmed set")
                    .contextMenu {
                        Button("Edit set") { openEditor(for: set) }
                        Button("Set options") {
                            optionsSet = set
                            detail = .setOptions
                        }
                        Button("Undo set", role: .destructive) { perform { try store.undoSet(set.id) } }
                    }
                }
                Divider().overlay(PhonePalette.line)
                Button("Add set", systemImage: "plus") { openEditor(for: exercise.id) }
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.action)
                    .disabled(workout.session.status == .paused)
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 12)
                    .accessibilityIdentifier("workout.addSet")
            }
            .background(PhonePalette.surface, in: .rect(cornerRadius: 12))
        }
    }

    private func exerciseQueue(_ workout: PhoneWorkoutSummary, current: UUID) -> some View {
        ForEach(workout.exercises.filter { $0.id != current }) { exercise in
            Button { selectedPerformance = exercise.id } label: {
                ForgeWorkoutRow(title: exercise.name,
                                detail: exercise.sets.isEmpty ? "Up next" : "\(exercise.sets.count) sets confirmed")
            }.buttonStyle(.plain)
        }
    }

    private var restPage: some View {
        let end = store.active?.restEnd
        return ScrollView {
            VStack(alignment: .leading, spacing: 26) {
                ForgeScreenTitle("Rest")
                TimelineView(.periodic(from: .now, by: 1)) { clock in
                    let remaining = max(0, end?.timeIntervalSince(clock.date) ?? 0)
                    let latestSet = store.active?.confirmedSets.max {
                        ($0.endedAt ?? .distantPast) < ($1.endedAt ?? .distantPast)
                    }
                    let total = max(remaining, Double(latestSet?.restSeconds ?? restSeconds))
                    VStack(spacing: 12) {
                        Text(timer(remaining)).font(ForgeType.font(84, relativeTo: .largeTitle, weight: .bold))
                            .monospacedDigit().minimumScaleFactor(0.4).lineLimit(1)
                        Text("of " + timer(total)).font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                        ProgressView(value: remaining, total: max(total, 1)).tint(PhonePalette.action)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 28)
                    HStack(spacing: 12) {
                        restAdjustment("−15 sec", amount: -15)
                        restAdjustment("+15 sec", amount: 15)
                    }.disabled(remaining == 0 || store.active?.session.status == .paused)
                }
                Divider().overlay(PhonePalette.line)
                if let exercise = store.active?.exercises.first(where: { $0.id == selectedPerformance }) ?? store.active?.exercises.first {
                    Text("Next set").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    ForgeWorkoutRow(title: exercise.name, detail: "Set \(exercise.sets.count + 1)")
                }
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button(end == nil ? "Done" : "Skip rest") {
                perform {
                    if store.active?.session.status != .paused { try store.endRest() }
                    detail = nil
                }
            }.buttonStyle(ForgeActionStyle()).padding(.horizontal, 24).padding(.bottom, 12)
        }
    }

    private func restAdjustment(_ title: String, amount: Int) -> some View {
        Button(title) { perform { try store.adjustRest(by: amount) } }
            .buttonStyle(.plain)
            .font(ForgeType.font(17)).frame(maxWidth: .infinity, minHeight: 54)
            .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
    }

    private func timer(_ interval: TimeInterval) -> String {
        let seconds = Int(max(0, interval).rounded(.up))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func finishPage(_ workout: PhoneWorkoutSummary) -> some View {
        let count = workout.confirmedSets.count
        let missing = plannedSets(workout).map { max(0, $0 - count) } ?? 0
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForgeScreenTitle("Finish workout")
                Text(workout.title).font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                Text("\(max(0, Int(Date().timeIntervalSince(workout.session.startedAt) / 60))) minutes · \(count) confirmed sets")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                if missing > 0 {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("\(missing) planned \(missing == 1 ? "set is" : "sets are") incomplete")
                            .font(ForgeType.font(18, weight: .semibold)).foregroundStyle(.orange)
                        Text("Only completed sets will be saved.")
                            .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                    .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                }
                Text("Session notes").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                ZStack(alignment: .topLeading) {
                    if notes.isEmpty {
                        Text("How did the workout go?").foregroundStyle(PhonePalette.muted)
                            .padding(.horizontal, 5).padding(.vertical, 8).accessibilityHidden(true)
                    }
                    TextEditor(text: $notes).scrollContentBackground(.hidden).frame(minHeight: 140)
                        .accessibilityLabel("Session notes")
                }
                .font(ForgeType.font(15)).padding(12)
                .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 12) {
                Button("Save workout") {
                    perform {
                        try store.finish(notes: notes.trimmingCharacters(in: .whitespacesAndNewlines))
                        finishedID = workout.id
                        detail = nil
                    }
                }.buttonStyle(ForgeActionStyle())
                Button("Continue workout") { detail = nil }
                    .buttonStyle(.plain).font(ForgeType.font(16))
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
            }.padding(.horizontal, 24).padding(.bottom, 12).background(PhonePalette.canvas)
        }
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
                                    setRow(set, exercise: exercise.name)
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

    private func setRow(_ set: SetRecord, exercise: String) -> some View {
        let reps = "Set \(set.index) · \(set.reps) reps"
        let load = set.weight.map { weight in
            weight.value(in: weight.displayUnit).formatted(.number.precision(.fractionLength(0...1)))
                + " " + weight.displayUnit.rawValue
        }
        return Button {
            editing = set
        } label: {
            LabeledContent(exercise) {
                VStack(alignment: .trailing) {
                    Text(reps)
                    if let load { Text(load) }
                }
            }
        }
        .accessibilityLabel(exercise)
        .accessibilityValue(reps + (load.map { " · " + $0 } ?? ""))
        .accessibilityHint("Edit this set")
        .accessibilityIdentifier("history.editSet")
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

struct ForgeScreenTitle: View {
    let title: String

    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(ForgeType.font(34, relativeTo: .largeTitle, weight: .bold))
            .accessibilityAddTraits(.isHeader)
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ForgeWorkoutRow: View {
    let title: String
    let detail: String

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 5) {
                Text(title).font(ForgeType.font(17))
                Text(detail).font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(PhonePalette.muted)
                .accessibilityHidden(true)
        }
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

private struct ForgeExercisePicker: View {
    let library: ExerciseLibrary
    let title: String
    let add: (ExerciseDefinition) -> Void
    @State private var query = ""
    @State private var creating = false
    @State private var name = ""
    @State private var category = ""
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForgeScreenTitle(title)
                TextField("Search exercises", text: $query)
                    .font(.body).padding(16)
                    .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
                if let catalog = library.exercises {
                    let popular = ["Bench Press", "Incline Dumbbell Press", "Lat Pulldown", "Seated Cable Row", "Romanian Deadlift", "Lateral Raise"]
                    let matches = query.isEmpty ? catalog.sorted {
                        (popular.firstIndex(of: $0.name) ?? Int.max) < (popular.firstIndex(of: $1.name) ?? Int.max)
                    } : catalog.filter { $0.name.localizedStandardContains(query) || $0.movementCategory.localizedStandardContains(query) }
                    Text(query.isEmpty ? "Popular exercises" : "Search results")
                        .font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                        .padding(.top, 12)
                    if matches.isEmpty { Text("No matching exercises").foregroundStyle(PhonePalette.muted) }
                    LazyVStack(spacing: 12) {
                        ForEach(matches) { exercise in
                            Button { add(exercise) } label: {
                                ForgeWorkoutRow(title: exercise.name, detail: exercise.movementCategory)
                            }.buttonStyle(.plain)
                        }
                    }
                } else {
                    Text("Exercise library unavailable").foregroundStyle(PhonePalette.muted)
                }
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            Button("Create custom exercise") { creating = true }
                .buttonStyle(ForgeActionStyle()).padding(.horizontal, 24).padding(.bottom, 12)
                .background(PhonePalette.canvas)
        }
        .sheet(isPresented: $creating) {
            NavigationStack {
                Form {
                    TextField("Exercise name", text: $name)
                    TextField("Muscle group", text: $category)
                    if let error { Text(error).foregroundStyle(.red) }
                }
                .raydiunScreen().navigationTitle("Create custom exercise")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { creating = false } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            do {
                                try library.save(name: name, category: category, editing: nil)
                                creating = false
                                query = name.trimmingCharacters(in: .whitespacesAndNewlines)
                            } catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
        }
    }
}

struct ForgeWorkoutSummary: View {
    let workout: PhoneWorkoutSummary
    var correctionStore: PhoneWorkoutStore? = nil
    var back = "Today"
    let done: () -> Void
    @State private var trace = false

    var body: some View {
        let sets = workout.confirmedSets
        let unit = sets.compactMap(\.weight).first?.displayUnit ?? .kg
        let planned = max(workout.plannedSetCount ?? sets.count, sets.count)
        let missing = planned - sets.count
        let volume = sets.filter { $0.kind != .warmUp }.reduce(0.0) { $0 + ($1.weight?.value(in: unit) ?? 0) * Double($1.reps) }
        let elapsed = max(0, Int((workout.session.endedAt ?? .now).timeIntervalSince(workout.session.startedAt) / 60))
        return ForgeScroll(spacing: 20) {
            ForgePageHeader(title: "Session complete", back: back, goBack: done)
            Text(missing > 0 ? "SAVED ON DEVICE · PARTIAL SESSION" : "SAVED ON DEVICE")
                .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
            VStack(alignment: .leading, spacing: 6) {
                Text(workout.title).font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                Text((workout.session.endedAt ?? .now).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day()) + " · \(elapsed) min")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            }
            HStack(spacing: 18) {
                metric(sets.count.formatted(), "Sets")
                metric(volume.formatted(.number.precision(.fractionLength(0...1))), "Volume · \(unit.rawValue)")
                metric(sets.reduce(0) { $0 + $1.reps }.formatted(), "Reps")
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
            HStack {
                Text("Training Trace").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                Spacer()
                Button("Replay ›") { trace = true }.foregroundStyle(PhonePalette.action)
            }
            if planned > 0 { ForgeSetStrip(count: planned, confirmed: sets.count) }
            Text(missing > 0 ? "\(sets.count) confirmed · \(missing) planned sets skipped" :
                    "\(workout.exercises.filter { !$0.sets.isEmpty }.count) exercises completed")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            if let correctionStore {
                NavigationLink {
                    PhoneWorkoutLogView(store: correctionStore, workoutID: workout.id)
                        .toolbar(.visible, for: .navigationBar)
                } label: {
                    ForgeWorkoutRow(title: "Full workout log", detail: "Review or correct recorded sets")
                }.buttonStyle(.plain).accessibilityIdentifier("summary.fullLog")
            }
            if let notes = workout.notes, !notes.isEmpty {
                Divider()
                Text("Session notes").font(ForgeType.font(18, weight: .semibold))
                Text(notes).font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            }
        }
        .navigationDestination(isPresented: $trace) {
            ForgeWorkoutTrace(workout: workout, store: correctionStore)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Done", action: done).buttonStyle(ForgeActionStyle()).forgeFooter()
        }
    }

    private func metric(_ value: String, _ label: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(value).font(ForgeType.font(34, relativeTo: .title, weight: .bold))
            Text(label).font(ForgeType.font(12)).foregroundStyle(PhonePalette.muted)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct ForgeSetOptionsView: View {
    let exercise: String
    let set: SetRecord
    let save: (WorkoutSetKind, Int?) throws -> Void
    let remove: () throws -> Void
    @State private var kind: WorkoutSetKind
    @State private var effort: Int?
    @State private var confirmingRemoval = false
    @State private var error: String?

    init(set: SetRecord, exercise: String, save: @escaping (WorkoutSetKind, Int?) throws -> Void,
         remove: @escaping () throws -> Void) {
        self.set = set
        self.exercise = exercise
        self.save = save
        self.remove = remove
        _kind = State(initialValue: set.kind ?? .working)
        _effort = State(initialValue: set.repetitionsInReserve)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForgeScreenTitle("Set options")
                Text("\(exercise) · Set \(set.index)")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                Text("Set type").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                ForEach(WorkoutSetKind.allCases, id: \.self) { choice in
                    let (title, detail) = label(choice)
                    Button {
                        kind = choice
                    } label: {
                        ForgeWorkoutRow(title: title, detail: detail + (kind == choice ? " · Selected" : ""))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(kind == choice ? .isSelected : [])
                }
                Divider().overlay(PhonePalette.line)
                Text("Effort · optional").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                Picker("Repetitions in reserve", selection: $effort) {
                    Text("None").tag(Int?.none)
                    ForEach(0...10, id: \.self) { Text("RIR \($0)").tag(Optional($0)) }
                }
                Button("Remove set", role: .destructive) { confirmingRemoval = true }
                if let error { Text(error).foregroundStyle(.orange) }
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Remove this set?", isPresented: $confirmingRemoval) {
            Button("Remove set", role: .destructive) { perform(remove) }
        }
        .safeAreaInset(edge: .bottom) {
            Button("Save set options") { perform { try save(kind, effort) } }
                .buttonStyle(ForgeActionStyle()).padding(.horizontal, 24).padding(.bottom, 12)
                .background(PhonePalette.canvas)
        }
    }

    private func label(_ choice: WorkoutSetKind) -> (String, String) {
        switch choice {
        case .working: ("Working set", "Counts toward training volume")
        case .warmUp: ("Warm-up", "Not a working set")
        case .drop: ("Drop set", "Reduced load after working set")
        case .failure: ("Failure set", "Reached muscular failure")
        }
    }

    private func perform(_ action: () throws -> Void) {
        do { try action() } catch { self.error = error.localizedDescription }
    }
}

private struct ForgeWorkoutAssistant: View {
    let workout: PhoneWorkoutSummary
    @Binding var restSeconds: Int
    let returnToWorkout: () -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForgeScreenTitle("Workout assistant")
                Text(workout.title + " · current session only")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                VStack(alignment: .leading, spacing: 8) {
                    Text("CURRENT SESSION")
                        .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                    Text("Only 15 minutes left?").font(ForgeType.font(20, weight: .semibold))
                    Text("Keep completed sets and review a shorter remaining session.")
                        .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
                    NavigationLink("Adapt remaining workout ›") { shorteningPreview }
                        .font(ForgeType.font(14, weight: .semibold)).foregroundStyle(PhonePalette.action)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                NavigationLink {
                    ContentUnavailableView("Voice entry preview", systemImage: "mic",
                                           description: Text("Voice recognition is unavailable. Use manual set entry to log your reps and load."))
                } label: { ForgeWorkoutRow(title: "Log a set by voice", detail: "Review parsed weight, reps and effort") }
                    .buttonStyle(.plain)
                NavigationLink {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForgeScreenTitle("Swap an exercise")
                            Text("Select a workout exercise without recorded sets to change its movement.")
                                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                            ForEach(workout.exercises.filter { $0.sets.isEmpty }) { exercise in
                                Text(exercise.name).font(ForgeType.font(17))
                            }
                        }.padding(.horizontal, 24)
                    }.background(PhonePalette.canvas.ignoresSafeArea())
                } label: { ForgeWorkoutRow(title: "Swap an exercise", detail: "Equipment and past performance") }
                    .buttonStyle(.plain)
                NavigationLink {
                    Form {
                        Stepper("Rest: \(restSeconds) seconds", value: $restSeconds, in: 15...600, step: 15)
                        Text("Applies to subsequent sets in this workout.")
                    }.raydiunScreen().navigationTitle("Smart rest")
                } label: { ForgeWorkoutRow(title: "Smart rest", detail: "Choose a rest interval") }
                    .buttonStyle(.plain)
                NavigationLink {
                    ContentUnavailableView("Automatic tracking preview", systemImage: "applewatch",
                                           description: Text("Live rep detection is unavailable. Confirm reps and load manually."))
                } label: { ForgeWorkoutRow(title: "Automatic tracking", detail: "Rep confirmation remains required") }
                    .buttonStyle(.plain)
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
            Button("Return to workout", action: returnToWorkout).buttonStyle(ForgeActionStyle())
                .padding(.horizontal, 24).padding(.bottom, 12).background(PhonePalette.canvas)
        }
    }

    private var shorteningPreview: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                ForgeScreenTitle("Shorten workout")
                Text("Preview · Completed sets stay saved.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                if let exercise = workout.exercises.first(where: { $0.sets.isEmpty }) {
                    Text("Prioritize " + exercise.name).font(ForgeType.font(20, weight: .semibold))
                    Text("Choose this exercise in the workout queue and finish when you’re ready.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                } else {
                    Text("Use Finish in the workout to save your confirmed sets.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                }
            }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24)
        }.background(PhonePalette.canvas.ignoresSafeArea())
    }
}

private struct ForgeWorkoutTrace: View {
    let workout: PhoneWorkoutSummary
    let store: PhoneWorkoutStore?

    private struct Entry: Identifiable {
        let name: String
        let record: SetRecord
        var id: UUID { record.id }
    }

    private var entries: [Entry] {
        let sets = workout.exercises.flatMap { exercise in
            exercise.sets.filter(\.confirmed).map { Entry(name: exercise.name, record: $0) }
        }
        return sets.enumerated().sorted { a, b in
            let first = a.element.record.endedAt
            let second = b.element.record.endedAt
            if let first, let second, first != second { return first < second }
            if (first == nil) != (second == nil) { return first != nil }
            return a.offset < b.offset
        }.map(\.element)
    }

    var body: some View {
        let sets = entries
        ForgeScroll(spacing: 22) {
            ForgePageHeader(title: "Training Trace", back: "Workout summary")
            Text(workout.title + (workout.session.endedAt.map { " · \(elapsed(to: $0) / 60) min" } ?? ""))
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            if !sets.isEmpty {
                ForgeSetStrip(count: max(workout.plannedSetCount ?? sets.count, sets.count), confirmed: sets.count)
            }
            Text("SESSION TIMELINE")
                .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                .accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) {
                event("Workout started", detail: "Manual session", at: workout.session.startedAt)
                ForEach(sets) { entry in
                    event("\(entry.name) · Set \(entry.record.index)", detail: setDetail(entry.record), at: entry.record.endedAt)
                }
                event("Workout saved", detail: "\(sets.count) confirmed sets", at: workout.session.endedAt, last: true)
            }
            if sets.contains(where: { $0.record.endedAt == nil }) {
                Text("Some sets have no recorded time.")
                    .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let store {
                NavigationLink {
                    PhoneWorkoutLogView(store: store, workoutID: workout.id)
                        .toolbar(.visible, for: .navigationBar)
                } label: {
                    Text("View full workout log").font(ForgeType.font(17)).foregroundStyle(PhonePalette.onAction)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(PhonePalette.action, in: .rect(cornerRadius: 16))
                }.buttonStyle(.plain).forgeFooter()
            }
        }
    }

    private func setDetail(_ set: SetRecord) -> String {
        let reps = "\(set.reps) reps"
        guard let weight = set.weight else { return reps }
        let unit = weight.displayUnit
        return "\(weight.value(in: unit).formatted()) \(unit.rawValue) × \(reps)"
    }

    private func event(_ title: String, detail: String, at date: Date?, last: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Color.clear.frame(width: 16).overlay(alignment: .top) {
                if !last {
                    Rectangle().fill(PhonePalette.line).frame(width: 2).padding(.top, 12)
                }
                Circle().fill(PhonePalette.action).frame(width: 12, height: 12).padding(.top, 6)
            }.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(ForgeType.font(16, weight: .semibold))
                Text(detail).font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
            }.padding(.bottom, 18)
            Spacer(minLength: 4)
            if let date {
                let seconds = elapsed(to: date)
                Text(String(format: "%02d:%02d", seconds / 60, seconds % 60))
                    .font(ForgeType.font(12)).foregroundStyle(PhonePalette.muted)
                    .accessibilityLabel("\(seconds / 60) minutes, \(seconds % 60) seconds after start")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func elapsed(to date: Date) -> Int {
        Int(max(0, date.timeIntervalSince(workout.session.startedAt)))
    }
}
