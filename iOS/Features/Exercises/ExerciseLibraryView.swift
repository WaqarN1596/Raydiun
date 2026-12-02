import SwiftUI

struct ExerciseCatalogContent<Content: View>: View {
    let library: ExerciseLibrary
    @ViewBuilder let content: ([ExerciseDefinition]) -> Content

    var body: some View {
        Group {
            if let exercises = library.exercises {
                content(exercises)
            } else if library.loadFailed {
                ContentUnavailableView {
                    Label("Exercise library couldn’t load", systemImage: "exclamationmark.triangle")
                } actions: {
                    Button("Try Again", action: library.load)
                }
            } else {
                ProgressView("Loading exercises")
            }
        }
        .task { library.loadIfNeeded() }
    }
}

struct ExerciseLibraryView: View {
    let library: ExerciseLibrary
    let store: PhoneWorkoutStore
    let addToWorkout: (ExerciseDefinition) -> Void
    @State private var query = ""
    @State private var category: String?
    @State private var favoritesOnly = false
    @State private var creating = false
    @AppStorage("forge.favoriteExercises.v1") private var savedFavorites = Data()

    private var favorites: Set<UUID> {
        (try? JSONDecoder().decode(Set<UUID>.self, from: savedFavorites)) ?? []
    }

    var body: some View {
        ForgeScroll(spacing: 18) {
            ForgePageHeader(title: "Exercises", back: "Train")
            HStack {
                TextField("Search exercises", text: $query).font(ForgeType.font(16))
                if !query.isEmpty {
                    Button("Clear search", systemImage: "xmark") { query = "" }
                        .labelStyle(.iconOnly)
                }
            }.padding(.horizontal, 16).frame(minHeight: 50)
                .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
            ExerciseCatalogContent(library: library) { exercises in
                let categories = Set(exercises.map(\.movementCategory)).subtracting([""]).sorted()
                let matches = exercises.filter { exercise in
                    (category == nil || exercise.movementCategory == category)
                        && (!favoritesOnly || favorites.contains(exercise.id))
                        && (query.isEmpty || exercise.name.localizedStandardContains(query)
                            || exercise.movementCategory.localizedStandardContains(query))
                }
                HStack {
                    Picker("Muscles", selection: $category) {
                        Text("All muscles").tag(String?.none)
                        ForEach(categories, id: \.self) { Text($0).tag(Optional($0)) }
                    }.background(PhonePalette.quietFill, in: .rect(cornerRadius: 12))
                    Toggle("Favorites", isOn: $favoritesOnly).toggleStyle(.button).font(ForgeType.font(13))
                }
                if matches.isEmpty {
                    Text("No exercises found.").font(ForgeType.font(29, relativeTo: .title, weight: .bold))
                        .padding(.top, 34)
                    Text("Try another name or clear your filters.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                    Button("Clear filters") {
                        query = ""
                        category = nil
                        favoritesOnly = false
                    }.buttonStyle(ForgeSecondaryStyle())
                } else {
                    Text("Exercise library").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                        .accessibilityAddTraits(.isHeader).padding(.top, 8)
                    ForEach(matches.filter(\.isCustom) + matches.filter { !$0.isCustom }) { exercise in
                        NavigationLink {
                            if exercise.isCustom {
                                CustomExerciseEditor(library: library, exercise: exercise)
                            } else {
                                ForgeExerciseDetail(exercise: exercise, library: library, store: store,
                                                    back: "Exercises", addToWorkout: addToWorkout)
                            }
                        } label: {
                            ForgeWorkoutRow(title: exercise.name,
                                            detail: [exercise.movementCategory, "Manual only"].filter { !$0.isEmpty }.joined(separator: " · "))
                        }.buttonStyle(.plain)
                        .accessibilityIdentifier("exercise.row.\(exercise.id)")
                    }
                }
            }
        }
        .navigationDestination(isPresented: $creating) {
            CustomExerciseEditor(library: library)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Create custom exercise") { creating = true }
                .buttonStyle(ForgeActionStyle()).forgeFooter()
                .accessibilityIdentifier("exercise.library.add")
        }
    }
}

struct ForgeExerciseDetail: View {
    let exercise: ExerciseDefinition
    let library: ExerciseLibrary
    var store: PhoneWorkoutStore? = nil
    let back: String
    var addToWorkout: ((ExerciseDefinition) -> Void)? = nil
    @AppStorage("forge.favoriteExercises.v1") private var savedFavorites = Data()

    private var favorites: Set<UUID> {
        (try? JSONDecoder().decode(Set<UUID>.self, from: savedFavorites)) ?? []
    }

    private var latestSet: SetRecord? {
        store?.completed.lazy.flatMap(\.exercises)
            .filter { $0.performance.exerciseId == exercise.id }
            .flatMap(\.sets).first { $0.confirmed && $0.kind != .warmUp }
    }

    var body: some View {
        ForgeScroll(spacing: 22) {
            ForgePageHeader(title: exercise.name, back: back)
            Text("Manual tracking").font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            HStack(spacing: 18) {
                HStack(spacing: 6) {
                    Image("ProgressAtlasFront").accessibilityHidden(true)
                    Image("ProgressAtlasBack").accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 8) {
                    Text("Movement category").font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                    Text(exercise.movementCategory.isEmpty ? "Uncategorized" : exercise.movementCategory)
                        .font(ForgeType.font(20, weight: .semibold))
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
            Text("Your performance").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            if let latestSet {
                Text(loadDescription(latestSet))
                    .font(ForgeType.font(28, relativeTo: .title, weight: .bold))
                Text("Last confirmed working set").font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            } else {
                Text("No working sets here yet.").font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            }
            Divider().overlay(PhonePalette.line)
            NavigationLink {
                ForgeScroll {
                    ForgePageHeader(title: "Alternatives", back: exercise.name)
                    let alternatives = (library.exercises ?? []).filter {
                        $0.id != exercise.id && $0.movementCategory == exercise.movementCategory
                    }
                    if alternatives.isEmpty {
                        Text("No other catalog exercises in this category.").foregroundStyle(PhonePalette.muted)
                    }
                    ForEach(alternatives) { alternative in
                        NavigationLink {
                            ForgeExerciseDetail(exercise: alternative, library: library, store: store,
                                                back: "Alternatives", addToWorkout: addToWorkout)
                        } label: {
                            ForgeWorkoutRow(title: alternative.name, detail: alternative.movementCategory)
                        }.buttonStyle(.plain)
                    }
                }
            } label: {
                ForgeWorkoutRow(title: "Alternatives", detail: "Exercises in the same movement category")
            }.buttonStyle(.plain)
            Button(favorites.contains(exercise.id) ? "Remove from favorites" : "Add to favorites",
                   action: toggleFavorite)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if let addToWorkout {
                Button("Add to workout") { addToWorkout(exercise) }.buttonStyle(ForgeActionStyle()).forgeFooter()
            }
        }
    }

    private func loadDescription(_ set: SetRecord) -> String {
        guard let weight = set.weight else { return "\(set.reps) reps" }
        return "\(weight.value(in: weight.displayUnit).formatted()) \(weight.displayUnit.rawValue) × \(set.reps)"
    }

    private func toggleFavorite() {
        var updated = favorites
        if !updated.insert(exercise.id).inserted { updated.remove(exercise.id) }
        if let encoded = try? JSONEncoder().encode(updated) { savedFavorites = encoded }
    }
}

private struct CustomExerciseEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var category: String
    @State private var validationMessage: String?
    @State private var saveFailed = false

    let library: ExerciseLibrary
    let exerciseID: UUID?

    init(library: ExerciseLibrary, exercise: ExerciseDefinition? = nil) {
        self.library = library
        exerciseID = exercise?.id
        _name = State(initialValue: exercise?.name ?? "")
        _category = State(initialValue: exercise?.movementCategory ?? "")
    }

    var body: some View {
        ForgeScroll(spacing: 22) {
            ForgePageHeader(title: exerciseID == nil ? "Custom exercise" : "Edit exercise", back: "Exercises")
            Text("Exercise name").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            TextField("Exercise name", text: $name)
                .font(ForgeType.font(16)).padding(.horizontal, 16).frame(minHeight: 54)
                .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
                .accessibilityIdentifier("exercise.custom.name")
            Text("Muscle group").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            TextField("Movement category (optional)", text: $category)
                .font(ForgeType.font(16)).padding(.horizontal, 16).frame(minHeight: 54)
                .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
                .accessibilityIdentifier("exercise.custom.category")
            if let validationMessage {
                Text(validationMessage).foregroundStyle(.red)
                    .accessibilityIdentifier("exercise.custom.validation")
            }
            Divider().overlay(PhonePalette.line)
            Text("Custom exercises are available for manual tracking.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
        }
        .onChange(of: name) { validationMessage = nil }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Save exercise", action: save).buttonStyle(ForgeActionStyle()).forgeFooter()
                .accessibilityIdentifier("exercise.custom.save")
        }
        .alert("Couldn’t save exercise", isPresented: $saveFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Your edits are still here. Try saving again.")
        }
    }

    private func save() {
        do {
            try library.save(name: name, category: category, editing: exerciseID)
            dismiss()
        } catch let error as ExerciseLibrary.SaveError {
            validationMessage = error.localizedDescription
        } catch {
            saveFailed = true
        }
    }
}
