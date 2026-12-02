import SwiftUI

struct WorkoutTemplatesView: View {
    let setup: TrainingSetupStore
    let workoutActive: Bool
    let workouts: PhoneWorkoutStore
    let startRoutine: (UUID) -> Void
    let openWorkout: () -> Void
    let addToWorkout: (ExerciseDefinition) -> Void
    let showDetail: (Bool) -> Void
    private let store = WorkoutTemplateStore.local
    @State private var library = ExerciseLibrary()
    @State private var templates: [WorkoutTemplate]?
    @State private var loadFailed = false
    @State private var draft: WorkoutTemplate?
    @State private var preview: WorkoutTemplate?
    @State private var showingPreview = false
    @State private var showingImport = false
    @State private var pendingDeletion: WorkoutTemplate?
    @State private var saveFailed = false

    var body: some View {
        ForgeScroll(spacing: 22) {
            ForgeHeader(title: "Train", eyebrow: "YOUR TRAINING SPACE") {
                Button("Import ›") { showingImport = true }
                    .font(ForgeType.font(14, weight: .semibold)).foregroundStyle(PhonePalette.action)
                    .accessibilityIdentifier("train.import")
            }
            Button(workoutActive ? "Resume workout" : "Start empty workout", action: openWorkout)
                .buttonStyle(ForgeActionStyle())
                .accessibilityIdentifier("train.workout")
            VStack(alignment: .leading, spacing: 12) {
                Text("Recent & favorites").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                if let templates {
                    if templates.isEmpty { emptyRoutines }
                    ForEach(recentRoutines(templates)) { template in
                        routineButton(template)
                    }
                } else if loadFailed {
                    Text("Routines couldn’t load.").foregroundStyle(PhonePalette.muted)
                    Button("Try again", action: load)
                } else {
                    ProgressView("Loading routines")
                }
            }.padding(.top, 8)
            Divider().overlay(PhonePalette.line)
            VStack(alignment: .leading, spacing: 12) {
                Text("Your library").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                NavigationLink {
                    allRoutines.onAppear { showDetail(true) }
                } label: {
                    ForgeWorkoutRow(title: "All routines", detail: "\(templates?.count ?? 0) saved routines")
                }.buttonStyle(.plain).accessibilityIdentifier("train.routines")
                NavigationLink {
                    ExerciseLibraryView(library: library, store: workouts, addToWorkout: addToWorkout)
                        .onAppear { showDetail(true) }
                } label: {
                    ForgeWorkoutRow(title: "Exercises", detail: "Search the catalog by name or muscle")
                }.buttonStyle(.plain).accessibilityIdentifier("exercise.library")
                NavigationLink {
                    ForgeHistoryView(store: workouts, back: "Train")
                        .onAppear { showDetail(true) }
                } label: {
                    ForgeWorkoutRow(title: "Workout history", detail: "Review a saved session")
                }.buttonStyle(.plain)
            }
        }
        .onAppear {
            showDetail(false)
            load()
            library.load()
        }
        .navigationDestination(isPresented: $showingPreview) {
            if let preview {
                ForgeRoutinePreview(routine: preview, library: library, lastLoad: { id in
                    workouts.completed.flatMap(\.exercises).filter { $0.performance.exerciseId == id }
                        .flatMap(\.sets).first { $0.confirmed && $0.weight != nil }?.weight
                }, edit: { draft = preview }) {
                    showingPreview = false
                    startRoutine(preview.id)
                }
                .onAppear { showDetail(true) }
            }
        }
        .navigationDestination(isPresented: $showingImport) {
            ForgeImportHub(store: workouts).onAppear { showDetail(true) }
        }
        .onChange(of: setup.revision) { _, _ in load() }
        .sheet(item: $draft) { template in
            WorkoutTemplateEditor(template: template, library: library, onSave: save)
        }
        .confirmationDialog(
            "Delete template?", isPresented: Binding(
                get: { pendingDeletion != nil },
                set: { if !$0 { pendingDeletion = nil } }
            ),
            titleVisibility: .visible,
            presenting: pendingDeletion
        ) { template in
            Button("Delete Template", role: .destructive) {
                guard let templates else { return }
                do { try persist(templates.filter { $0.id != template.id }) }
                catch { saveFailed = true }
            }
        } message: { template in
            Text("“\(template.name)” will be removed from your templates.")
        }
        .alert("Couldn’t delete template", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your template is still available. Try deleting it again.")
        }
    }

    private var emptyRoutines: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("No templates").font(ForgeType.font(17, weight: .semibold))
            Text("Create a routine to plan your next workout.")
                .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
            Button("New Template", systemImage: "plus", action: makeDraft)
                .accessibilityIdentifier("templates.empty.add")
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
    }

    private var allRoutines: some View {
        List {
            if let templates {
                if templates.isEmpty { emptyRoutines.listRowBackground(PhonePalette.canvas) }
                ForEach(templates) { routineButton($0).listRowBackground(PhonePalette.canvas) }
                Button("New routine", systemImage: "plus", action: makeDraft)
                    .listRowBackground(PhonePalette.canvas)
                    .accessibilityIdentifier("templates.add")
            } else {
                Button("Retry loading routines", action: load)
            }
        }
        .listStyle(.plain)
        .raydiunScreen()
        .navigationTitle("All routines")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }

    private func recentRoutines(_ templates: [WorkoutTemplate]) -> [WorkoutTemplate] {
        let used = workouts.completed.compactMap(\.session.templateId)
        var seen = Set<UUID>()
        let ordered = (used + templates.map(\.id)).filter { seen.insert($0).inserted }
        return Array(ordered.compactMap { id in templates.first { $0.id == id } }.prefix(3))
    }

    private func routineButton(_ template: WorkoutTemplate) -> some View {
        let last = workouts.completed.first { $0.session.templateId == template.id }?.session.endedAt
        let detail = "\(template.exercises.count) exercises · \(template.exercises.reduce(0) { $0 + $1.targetSets }) sets"
            + (last.map { " · " + $0.formatted(.dateTime.month(.abbreviated).day()) } ?? "")
        return Button {
            preview = template
            showingPreview = true
        } label: {
            ForgeWorkoutRow(title: template.name, detail: detail)
        }
        .buttonStyle(.plain)
        .swipeActions(allowsFullSwipe: false) {
            Button("Delete", role: .destructive) { pendingDeletion = template }
        }
        .accessibilityAction(named: Text("Delete template")) { pendingDeletion = template }
    }

    private func load() {
        do {
            templates = try store.load()
            loadFailed = false
        } catch {
            templates = nil
            loadFailed = true
        }
    }

    private func makeDraft() {
        draft = WorkoutTemplate(id: UUID(), name: "", goal: .hypertrophy, exercises: [])
    }

    private func save(_ template: WorkoutTemplate) throws {
        guard var updated = templates else { throw CocoaError(.fileReadUnknown) }
        if let index = updated.firstIndex(where: { $0.id == template.id }) {
            updated[index] = template
        } else {
            updated.append(template)
        }
        try persist(updated)
        if preview?.id == template.id { preview = template }
        draft = nil
    }

    private func persist(_ updated: [WorkoutTemplate]) throws {
        try store.save(updated)
        templates = updated
    }
}

struct WorkoutTemplateEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var template: WorkoutTemplate
    @State private var choosingExercise = false
    @State private var replacingEntry: UUID?
    @State private var search = ""
    @State private var saveFailed = false

    let library: ExerciseLibrary
    let onSave: (WorkoutTemplate) throws -> Void

    init(template: WorkoutTemplate, library: ExerciseLibrary, onSave: @escaping (WorkoutTemplate) throws -> Void) {
        _template = State(initialValue: template)
        self.library = library
        self.onSave = onSave
    }

    private var trimmedName: String {
        template.name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Plan") {
                    TextField("Template name", text: $template.name)
                        .accessibilityIdentifier("template.name")
                    Picker("Goal", selection: $template.goal) {
                        Text("Strength").tag(WorkoutGoal.strength)
                        Text("Hypertrophy").tag(WorkoutGoal.hypertrophy)
                        Text("Endurance").tag(WorkoutGoal.endurance)
                    }
                }
                .listRowBackground(PhonePalette.surface)
                Section {
                    ForEach($template.exercises) { $exercise in
                        NavigationLink {
                            TemplateExerciseEditor(exercise: $exercise, name: library.name(for: exercise.exerciseId))
                        } label: {
                            VStack(alignment: .leading) {
                                Text(library.name(for: exercise.exerciseId))
                                Text("\(exercise.targetSets) sets · \(exercise.repMin)–\(exercise.repMax) reps · \(exercise.initialRestSeconds) s rest")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .swipeActions(allowsFullSwipe: false) {
                            Button("Replace", systemImage: "arrow.triangle.swap") {
                                replacingEntry = exercise.id
                                search = ""
                                choosingExercise = true
                            }
                        }
                    }
                    .onMove { template.exercises.move(fromOffsets: $0, toOffset: $1) }
                    .onDelete { template.exercises.remove(atOffsets: $0) }

                    Button("Add Exercise", systemImage: "plus") {
                        replacingEntry = nil
                        search = ""
                        choosingExercise = true
                    }
                        .accessibilityIdentifier("template.exercise.add")
                } header: {
                    Text("Exercises")
                } footer: {
                    if template.exercises.isEmpty {
                        Text("Add an exercise to save this template.")
                    }
                }
                .listRowBackground(PhonePalette.surface)
            }
            .raydiunScreen()
            .navigationTitle("Workout Template")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save)
                        .disabled(trimmedName.isEmpty || template.exercises.isEmpty)
                }
                ToolbarItem(placement: .secondaryAction) {
                    EditButton().disabled(template.exercises.isEmpty)
                }
            }
            .task { library.loadIfNeeded() }
            .sheet(isPresented: $choosingExercise) {
                NavigationStack {
                    ExerciseCatalogContent(library: library) { exercises in
                        let matches = exercises.filter {
                            search.isEmpty || $0.name.localizedStandardContains(search)
                                || $0.movementCategory.localizedStandardContains(search)
                        }
                        List(matches.filter(\.isCustom) + matches.filter { !$0.isCustom }) { exercise in
                            Button(exercise.name) {
                                if let replacingEntry,
                                   let index = template.exercises.firstIndex(where: { $0.id == replacingEntry }) {
                                    template.exercises[index].exerciseId = exercise.id
                                    choosingExercise = false
                                    return
                                }
                                template.exercises.append(TemplateExercise(
                                    id: UUID(), exerciseId: exercise.id, targetSets: 3, repMin: 8,
                                    repMax: 12, initialRestSeconds: 90,
                                    position: template.exercises.count, preferredWeightUnit: .kg
                                ))
                                choosingExercise = false
                            }
                        }
                    }
                    .raydiunScreen()
                    .searchable(text: $search, prompt: "Exercises or muscle groups")
                    .navigationTitle(replacingEntry == nil ? "Choose Exercise" : "Replace Exercise")
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Cancel") { choosingExercise = false }
                        }
                    }
                }
            }
            .alert("Couldn’t save template", isPresented: $saveFailed) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Your edits are still here. Try saving again.")
            }
        }
    }

    private func save() {
        var updated = template
        updated.name = trimmedName
        for index in updated.exercises.indices {
            updated.exercises[index].position = index
        }
        do {
            try onSave(updated)
        } catch {
            saveFailed = true
        }
    }
}

private struct TemplateExerciseEditor: View {
    @Binding var exercise: TemplateExercise
    let name: String

    var body: some View {
        Form {
            Stepper("Target sets: \(exercise.targetSets)", value: $exercise.targetSets, in: 1...99)
                .accessibilityIdentifier("exercise.sets")
            Stepper("Minimum reps: \(exercise.repMin)", value: $exercise.repMin, in: 1...exercise.repMax)
                .accessibilityIdentifier("exercise.reps.minimum")
            Stepper("Maximum reps: \(exercise.repMax)", value: $exercise.repMax, in: exercise.repMin...999)
                .accessibilityIdentifier("exercise.reps.maximum")
            Stepper("Rest: \(exercise.initialRestSeconds) seconds", value: $exercise.initialRestSeconds, in: 0...3600, step: 5)
                .accessibilityIdentifier("exercise.rest")
        }
        .raydiunScreen()
        .navigationTitle(name)
    }
}
