import SwiftUI

func forgeMuscleTotals(_ workouts: [PhoneWorkoutSummary], catalog: [ExerciseDefinition]) -> [(key: String, value: Int)] {
    forgeMuscleContributions(workouts, catalog: catalog).map { group, exercises in
        (key: group, value: exercises.values.reduce(0, +))
    }.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
}

private func forgeMuscleContributions(_ workouts: [PhoneWorkoutSummary],
                                      catalog: [ExerciseDefinition]) -> [String: [String: Int]] {
    let definitions = Dictionary(uniqueKeysWithValues: catalog.map { ($0.id, $0) })
    var totals: [String: [String: Int]] = [:]
    for exercise in workouts.flatMap(\.exercises) {
        let count = exercise.sets.filter { $0.confirmed && $0.kind != .warmUp }.count
        guard count > 0 else { continue }
        let definition = exercise.performance.exerciseId.flatMap { definitions[$0] }
        let group: String
        switch definition?.name {
        case "Dumbbell Romanian Deadlift": group = "Hamstrings"
        case "Standing Calf Raise": group = "Calves"
        case "Biceps Curl": group = "Biceps"
        default:
            let category = definition?.movementCategory ?? ""
            group = category.isEmpty ? "Uncategorized" : category
        }
        totals[group, default: [:]][exercise.name, default: 0] += count
    }
    return totals
}

struct ForgeAtlasView: View {
    let store: PhoneWorkoutStore
    var back = "Progress"
    var goBack: (() -> Void)? = nil
    @Environment(\.calendar) private var calendar
    @State private var library = ExerciseLibrary()
    @State private var period = Period.week
    @State private var allGroups = false

    private enum Period: String, CaseIterable {
        case week = "7 days", month = "30 days", session = "Session"
    }

    private var workouts: [PhoneWorkoutSummary] {
        if period == .session { return Array(store.completed.filter { !$0.confirmedSets.isEmpty }.prefix(1)) }
        let first = calendar.date(byAdding: .day, value: period == .week ? -6 : -29,
                                  to: calendar.startOfDay(for: .now)) ?? .now
        return store.completed.filter { $0.session.endedAt.map { $0 >= first && $0 <= .now } ?? false }
    }

    var body: some View {
        let catalog = library.exercises ?? []
        let rows = forgeMuscleTotals(workouts, catalog: catalog)
        let contributions = forgeMuscleContributions(workouts, catalog: catalog)
        ForgeScroll(spacing: 18) {
            ForgePageHeader(title: "Muscle Atlas", back: back, goBack: goBack)
                .padding(.bottom, 4)
            ForgeSegments(selection: $period, options: Period.allCases, label: "Atlas period")
            HStack(spacing: 8) {
                anatomy("AtlasAnterior", label: "FRONT")
                anatomy("AtlasPosterior", label: "BACK")
            }
            .frame(maxWidth: .infinity, minHeight: 290).padding(.horizontal, 12)
            .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
            Text("ESTIMATED SET CONTRIBUTION")
                .font(ForgeType.font(12, relativeTo: .caption, weight: .semibold))
                .foregroundStyle(PhonePalette.action).padding(.top, 4)
            if rows.isEmpty {
                Text("Log a workout to see estimated set contribution.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            } else {
                ForEach(Array(rows.prefix(3)), id: \.key) { row in
                    groupLink(row.key, sets: row.value, maximum: rows.first?.value ?? 1,
                              contributions: contributions[row.key] ?? [:], back: "Muscle Atlas")
                }
            }
            Text("Illustration is schematic. Estimates use the exercises and working sets you log.")
                .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
        }
        .task { library.loadIfNeeded() }
        .navigationDestination(isPresented: $allGroups) {
            ForgeScroll(spacing: 24) {
                ForgePageHeader(title: "Muscle groups", back: "Muscle Atlas")
                Text(period.rawValue.uppercased() + " · ESTIMATED SETS")
                    .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                if rows.isEmpty {
                    Text("No working sets in this period.").font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                }
                ForEach(rows, id: \.key) { row in
                    groupLink(row.key, sets: row.value, maximum: rows.first?.value ?? 1,
                              contributions: contributions[row.key] ?? [:], back: "Muscle groups")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("View all muscle groups") { allGroups = true }
                .buttonStyle(ForgeActionStyle()).forgeFooter()
        }
    }

    private func anatomy(_ asset: String, label: String) -> some View {
        VStack(spacing: 12) {
            Image(asset).resizable().scaledToFit().frame(maxWidth: 104).frame(height: 220)
                .accessibilityHidden(true)
            Text(label).font(ForgeType.font(12)).foregroundStyle(PhonePalette.muted)
        }
    }

    private func groupLink(_ group: String, sets: Int, maximum: Int,
                           contributions: [String: Int], back: String) -> some View {
        NavigationLink {
            ForgeMuscleGroupView(group: group, contributions: contributions, period: period.rawValue.uppercased(),
                                 isWeekly: period == .week, back: back, store: store)
        } label: {
            ForgeMuscleRow(group: group, sets: sets, maximum: maximum, isWeekly: period == .week)
        }.buttonStyle(.plain)
    }
}

private struct ForgeMuscleRow: View {
    let group: String
    let sets: Int
    let maximum: Int
    let isWeekly: Bool
    @AppStorage("forge.muscleTargets.v1") private var encodedTargets = Data()

    var body: some View {
        let target = isWeekly ? (try? JSONDecoder().decode([String: Int].self, from: encodedTargets))?[group] : nil
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(group).font(ForgeType.font(16))
                Spacer()
                let label = sets == 1 ? "1 set" : "\(sets) sets"
                Text(target.map { "\(sets) / \($0) sets" } ?? label)
                    .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
            }
            ForgeMeter(value: sets, total: target ?? maximum)
        }
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct ForgeMuscleGroupView: View {
    let group: String
    let contributions: [String: Int]
    let period: String
    let isWeekly: Bool
    let back: String
    let store: PhoneWorkoutStore
    @AppStorage("forge.muscleTargets.v1") private var encodedTargets = Data()
    @State private var editingTarget = false
    @State private var draft = ""
    @State private var showAdjustment = false

    private var targets: [String: Int] {
        (try? JSONDecoder().decode([String: Int].self, from: encodedTargets)) ?? [:]
    }

    var body: some View {
        let total = contributions.values.reduce(0, +)
        let target = isWeekly ? targets[group] : nil
        ForgeScroll(spacing: 22) {
            ForgePageHeader(title: group, back: back)
            Text(period).font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
            Text(target.map { "\(total) / \($0)" } ?? total.formatted())
                .font(ForgeType.font(60, relativeTo: .largeTitle, weight: .bold))
            Text(target.map { total >= $0 ? "Estimated sets · Target met" : "Estimated sets · Below target" } ?? "Estimated working sets")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                .padding(.top, -14)
            if let target { ForgeMeter(value: total, total: target) }
            Text("Contributing exercises").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            ForEach(contributions.keys.sorted(), id: \.self) { name in
                VStack(alignment: .leading, spacing: 6) {
                    Text(name).font(ForgeType.font(17))
                    Text("\(contributions[name, default: 0]) working sets")
                        .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                }.frame(minHeight: 44, alignment: .leading)
                    .accessibilityElement(children: .combine)
            }
            if let target, total < target {
                Divider().overlay(PhonePalette.line)
                Text("Review your plan if you want to add volume.")
                    .font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if isWeekly {
                VStack(spacing: 12) {
                    if let target, total < target {
                        Button("Review plan adjustment") { showAdjustment = true }
                            .buttonStyle(ForgeActionStyle())
                    }
                    Button("Edit personal target") {
                        draft = targets[group].map(String.init) ?? ""
                        editingTarget = true
                    }.buttonStyle(ForgeSecondaryStyle())
                }.forgeFooter()
            }
        }
        .navigationDestination(isPresented: $showAdjustment) {
            ForgeBalanceAdjustmentView(store: store, back: group)
        }
        .alert("Weekly working-set target", isPresented: $editingTarget) {
            TextField("Sets", text: $draft).keyboardType(.numberPad)
            Button("Save") {
                guard let count = Int(draft), (1...100).contains(count) else { return }
                saveTarget(count)
            }
            Button("Remove target", role: .destructive) { saveTarget(nil) }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Enter a weekly target from 1 to 100 sets.") }
    }

    private func saveTarget(_ count: Int?) {
        var updated = targets
        updated[group] = count
        if let data = try? JSONEncoder().encode(updated) { encodedTargets = data }
    }
}
