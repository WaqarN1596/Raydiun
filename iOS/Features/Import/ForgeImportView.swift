import SwiftUI
import UniformTypeIdentifiers

struct ForgeImportHub: View {
    let store: PhoneWorkoutStore

    var body: some View {
        ForgeScroll(spacing: 18) {
            ForgePageHeader(title: "Import anything", back: "Train")
            Text("Bring workout history into FORGE.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted).padding(.bottom, 12)
            NavigationLink {
                planPreview("Workout screenshot")
            } label: {
                ForgeFeatureCard(eyebrow: "PREVIEW", title: "Workout screenshot",
                                 detail: "See how a recognized plan would be reviewed.", link: "Review a sample plan ›")
            }.buttonStyle(.plain)
            NavigationLink {
                planPreview("Handwritten or PDF plan")
            } label: {
                ForgeWorkoutRow(title: "Handwritten or PDF plan", detail: "Plan recognition · Preview")
            }.buttonStyle(.plain)
            NavigationLink {
                planPreview("Text description")
            } label: {
                ForgeWorkoutRow(title: "Text description", detail: "Routine parsing · Preview")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeImportHistoryView(store: store, back: "Import anything")
            } label: {
                ForgeWorkoutRow(title: "Heavy / Strong export", detail: "Import workout history from CSV or JSON")
            }.buttonStyle(.plain).accessibilityIdentifier("import.history")
            Text("Review exercise matches and units before saving any workouts.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
        }
    }

    private func planPreview(_ title: String) -> some View {
        ForgeScroll {
            ForgePageHeader(title: title, back: "Import anything")
            ForgeFeatureCard(eyebrow: "SAMPLE PLAN · PREVIEW", title: "Upper body workout",
                             detail: "Bench press · 3 × 8\nDumbbell row · 3 × 10", link: "Sample for review")
            Text("Workout screenshot, PDF and text recognition are preview features.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
        }
    }
}

struct ForgeImportHistoryView: View {
    let store: PhoneWorkoutStore
    var back = "Train"
    var done: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var library = ExerciseLibrary()
    @State private var showingPicker = false
    @State private var defaultCSVUnit: WeightUnit?
    @State private var preview: PhoneHistoryImport?
    @State private var matches: [String: PhoneWorkoutStore.ImportExerciseMatch] = [:]
    @State private var stage = Stage.source
    @State private var editing: Name?
    @State private var confirmationFromMatching = false
    @State private var imported = 0
    @State private var excluded = 0
    @State private var error: String?

    private enum Stage { case source, preview, matching, confirmation, complete }
    private struct Name: Identifiable {
        let value: String
        var id: String { value }
    }

    private var newWorkouts: [PhoneHistoryImport.Workout] {
        let existing = Set(store.sessions.map(\.id))
        return (preview?.workouts ?? []).filter { !existing.contains($0.id) }
    }

    private var duplicates: Int { (preview?.workouts.count ?? 0) - newWorkouts.count }
    private var names: [String] { Set(newWorkouts.flatMap(\.exercises).map(\.name)).sorted() }
    private var unresolved: [String] { names.filter { matches[$0] == nil } }

    var body: some View {
        ForgeScroll(spacing: 22) {
            ForgePageHeader(title: title, back: backLabel, goBack: goBack)
            switch stage {
            case .source: sources
            case .preview: filePreview
            case .matching: matching
            case .confirmation: confirmation
            case .complete: completion
            }
            if let error { Text(error).font(ForgeType.font(14)).foregroundStyle(.orange) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer.forgeFooter() }
        .task { library.loadIfNeeded() }
        .fileImporter(isPresented: $showingPicker, allowedContentTypes: [.commaSeparatedText, .json]) { result in
            do { try readFile(result.get()) }
            catch { self.error = error.localizedDescription }
        }
        .sheet(item: $editing) { name in
            NavigationStack {
                List {
                    Button("Keep imported name") { select(.keepImportedName, for: name.value) }
                    ForEach((library.exercises ?? []).sorted { $0.name < $1.name }) { exercise in
                        Button(exercise.name) { select(.exercise(exercise.id), for: name.value) }
                    }
                }
                .raydiunScreen()
                .navigationTitle(name.value)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { editing = nil } }
                }
            }
        }
    }

    private var title: String {
        switch stage {
        case .source: "Import workouts"
        case .preview: "Review import"
        case .matching: "Resolve import"
        case .confirmation: "Ready to import"
        case .complete: "History imported"
        }
    }

    private var backLabel: String {
        switch stage {
        case .source: back
        case .preview, .complete: "Import workouts"
        case .matching: "Review import"
        case .confirmation: confirmationFromMatching ? "Resolve import" : "Review import"
        }
    }

    private var sources: some View {
        VStack(alignment: .leading, spacing: 21) {
            Text("Bring your past training with you.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted).padding(.bottom, 10)
            ForEach(["Heavy", "Strong", "Other CSV or JSON"], id: \.self) { source in
                Button { showingPicker = true } label: {
                    ForgeWorkoutRow(title: source, detail: "Choose an exported workout history file")
                }.buttonStyle(.plain)
            }
            ForgeFeatureCard(eyebrow: "IMPORT HISTORY", title: "Before importing",
                             detail: "Review exercise names, units and duplicates before you confirm.",
                             link: "Existing records and corrections are preserved")
                .padding(.top, 12)
            Picker("CSV without weight units", selection: $defaultCSVUnit) {
                Text("Require units").tag(WeightUnit?.none)
                Text("Kilograms").tag(Optional(WeightUnit.kg))
                Text("Pounds").tag(Optional(WeightUnit.lb))
            }.font(ForgeType.font(14))
            DisclosureGroup("Supported file format") {
                Text("CSV requires a start time, exercise name and rep count. Weighted sets need a unit. Version 1 JSON uses a workouts array with ISO 8601 dates.")
                    .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted).padding(.top, 8)
            }.font(ForgeType.font(14))
        }
    }

    private var filePreview: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text((preview?.workouts.count ?? 0).formatted())
                .font(ForgeType.font(54, relativeTo: .largeTitle, weight: .bold))
            Text("Workouts found · \(unresolved.count) exercise names need review")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            Text("Exercise matching").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold)).padding(.top, 12)
            ForEach(names, id: \.self) { name in matchRow(name) }
            if duplicates > 0 {
                Text("\(duplicates) duplicate workouts will be skipped.")
                    .font(ForgeType.font(16, weight: .semibold)).foregroundStyle(PhonePalette.action)
            }
        }
    }

    private var matching: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("\(unresolved.count) EXERCISES NEED REVIEW")
                .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(unresolved.isEmpty ? PhonePalette.action : .orange)
            Text("Choose a catalog exercise or keep each imported name.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            ForEach(names, id: \.self) { name in matchRow(name) }
            if duplicates > 0 {
                Text("\(duplicates) duplicates will be skipped.").font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            }
        }
    }

    private func matchRow(_ name: String) -> some View {
        Button { editing = Name(value: name) } label: {
            ForgeWorkoutRow(title: name, detail: matchDetail(name))
        }.buttonStyle(.plain)
    }

    private func matchDetail(_ name: String) -> String {
        switch matches[name] {
        case let .exercise(id): "Matched · " + library.name(for: id)
        case .keepImportedName: "Keep imported name"
        case nil: "Choose exercise · Resolve"
        }
    }

    private var confirmation: some View {
        VStack(alignment: .leading, spacing: 22) {
            Text("✓  ALL MATCHES RESOLVED").font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
            Text("\(newWorkouts.count) workouts").font(ForgeType.font(36, relativeTo: .largeTitle, weight: .bold))
            Text("\(preview?.workouts.count ?? 0) found · \(duplicates) duplicates excluded")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            ForgeFeatureCard(eyebrow: "IMPORT HISTORY", title: "Before saving",
                             detail: "Imported dates, units and sets are retained after validation.",
                             link: "Existing records and corrections are preserved")
        }
    }

    private var completion: some View {
        VStack(alignment: .leading, spacing: 24) {
            Text("✓  SAVED TO YOUR TRAINING LOG").font(ForgeType.font(12, weight: .semibold))
                .foregroundStyle(PhonePalette.action)
            Text("\(imported) workouts").font(ForgeType.font(36, relativeTo: .largeTitle, weight: .bold))
            Text("\(excluded) duplicates skipped").font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            Text("Review your imported sessions in the workout history.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted).padding(.top, 24)
        }
    }

    @ViewBuilder private var footer: some View {
        VStack(spacing: 12) {
            switch stage {
            case .source:
                Button("Choose workout file") { showingPicker = true }.buttonStyle(ForgeActionStyle())
                    .accessibilityIdentifier("import.chooseFile")
            case .preview:
                Button(unresolved.isEmpty ? "Continue to confirmation" : "Review unresolved exercises") {
                    confirmationFromMatching = false
                    stage = unresolved.isEmpty ? .confirmation : .matching
                }.buttonStyle(ForgeActionStyle()).disabled(newWorkouts.isEmpty)
            case .matching:
                Button("Confirm matches") {
                    confirmationFromMatching = true
                    stage = .confirmation
                }
                    .buttonStyle(ForgeActionStyle()).disabled(!unresolved.isEmpty || newWorkouts.isEmpty)
                Button("Cancel import", action: reset).buttonStyle(ForgeSecondaryStyle())
            case .confirmation:
                Button(newWorkouts.count == 1 ? "Import 1 workout" : "Import \(newWorkouts.count) workouts", action: commit)
                    .buttonStyle(ForgeActionStyle()).disabled(!unresolved.isEmpty || newWorkouts.isEmpty)
                Button("Cancel", action: goBack).buttonStyle(ForgeSecondaryStyle())
            case .complete:
                NavigationLink {
                    ForgeHistoryView(store: store, back: "History imported", allowsImport: false)
                } label: {
                    Text("View workout history").font(ForgeType.font(17)).foregroundStyle(PhonePalette.onAction)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(PhonePalette.action, in: .rect(cornerRadius: 16))
                }.buttonStyle(.plain)
                Button("Done") {
                    if let done { done() } else { dismiss() }
                }.buttonStyle(ForgeSecondaryStyle())
            }
        }
    }

    private func readFile(_ url: URL) throws {
        let imported = try PhoneHistoryImport.read(url, defaultCSVUnit: defaultCSVUnit)
        library.load()
        guard !library.loadFailed else { throw CocoaError(.fileReadCorruptFile) }
        preview = imported
        var matched: [String: PhoneWorkoutStore.ImportExerciseMatch] = [:]
        for name in names {
            if let item = library.exercises?.first(where: { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }) {
                matched[name] = .exercise(item.id)
            }
        }
        matches = matched
        stage = .preview
        error = nil
    }

    private func select(_ match: PhoneWorkoutStore.ImportExerciseMatch, for name: String) {
        matches[name] = match
        editing = nil
    }

    private func commit() {
        guard let preview, unresolved.isEmpty, !newWorkouts.isEmpty else { return }
        do {
            imported = try store.importHistory(preview, library: library, exerciseMatches: matches)
            excluded = preview.workouts.count - imported
            stage = .complete
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func reset() {
        preview = nil
        matches = [:]
        error = nil
        stage = .source
    }

    private func goBack() {
        switch stage {
        case .source: dismiss()
        case .preview, .complete: reset()
        case .matching: stage = .preview
        case .confirmation: stage = confirmationFromMatching ? .matching : .preview
        }
    }
}
