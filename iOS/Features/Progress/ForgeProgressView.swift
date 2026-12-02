import Charts
import SwiftUI

struct ForgeHistoryView: View {
    let store: PhoneWorkoutStore
    let back: String
    var allowsImport = true
    @State private var search = ""
    @State private var filterDate = Date()
    @State private var filterByDay = false
    @State private var showCalendar = false
    @Environment(\.calendar) private var calendar

    private var months: [Date] {
        var seen = Set<Date>()
        return filtered.compactMap { workout in
            let date = workout.session.endedAt ?? workout.session.startedAt
            guard let month = calendar.dateInterval(of: .month, for: date)?.start,
                  seen.insert(month).inserted else { return nil }
            return month
        }
    }

    private var filtered: [PhoneWorkoutSummary] {
        store.completed.filter { workout in
            let date = workout.session.endedAt ?? workout.session.startedAt
            return (!filterByDay || calendar.isDate(date, inSameDayAs: filterDate))
                && (search.isEmpty || workout.title.localizedStandardContains(search)
                    || workout.exercises.contains { $0.name.localizedStandardContains(search) })
        }
    }

    var body: some View {
        ForgeScroll(spacing: 24) {
            ForgePageHeader(title: "History", back: back)
            TextField("Search sessions", text: $search, prompt: Text("Search sessions").foregroundStyle(PhonePalette.muted))
                .font(ForgeType.font(16)).padding(.horizontal, 16).frame(minHeight: 50)
                .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
                .accessibilityIdentifier("history.search")
            if let error = store.loadError {
                Text(error).foregroundStyle(PhonePalette.muted)
            } else if filtered.isEmpty {
                Text(search.isEmpty && !filterByDay ? "No completed workouts" : "No matching workouts")
                    .font(ForgeType.font(20, weight: .semibold))
                if filterByDay { Button("Show all days") { filterByDay = false } }
            }
            ForEach(months, id: \.self) { month in
                HStack {
                    Text(month.formatted(.dateTime.month(.wide).year()))
                        .font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    Spacer()
                    Button(filterByDay ? "Change day ›" : "Calendar ›") { showCalendar = true }
                        .font(ForgeType.font(13))
                }
                ForEach(filtered.filter { workout in
                    calendar.isDate(workout.session.endedAt ?? workout.session.startedAt,
                                    equalTo: month, toGranularity: .month)
                }) { workout in
                    NavigationLink {
                        if let saved = store.completed.first(where: { $0.id == workout.id }) {
                            ForgeSavedWorkoutDetail(store: store, workout: saved)
                        }
                    } label: {
                        let date = workout.session.endedAt ?? workout.session.startedAt
                        let duration = Int(max(0, date.timeIntervalSince(workout.session.startedAt)) / 60)
                        let count = workout.confirmedSets.count
                        let time = duration == 0 ? "<1 min" : "\(duration) min"
                        ForgeWorkoutRow(title: workout.title,
                                        detail: date.formatted(.dateTime.month(.abbreviated).day())
                                            + " · " + time + " · \(count) " + (count == 1 ? "set" : "sets"))
                    }.buttonStyle(.plain).accessibilityIdentifier("history.workout")
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if allowsImport {
                NavigationLink {
                    ForgeImportHistoryView(store: store, back: "History")
                } label: {
                    Text("Import a past workout").font(ForgeType.font(17)).foregroundStyle(PhonePalette.onAction)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(PhonePalette.action, in: .rect(cornerRadius: 16))
                }.buttonStyle(.plain).forgeFooter()
            }
        }
        .sheet(isPresented: $showCalendar) {
            VStack(spacing: 16) {
                DatePicker("Filter by day", selection: $filterDate, displayedComponents: .date)
                    .datePickerStyle(.graphical)
                Button("Show workouts on this day") { filterByDay = true; showCalendar = false }
                    .buttonStyle(ForgeActionStyle())
                Button("Show all workouts") { filterByDay = false; showCalendar = false }
            }.padding(24)
        }
    }
}

private struct ForgeSavedWorkoutDetail: View {
    let store: PhoneWorkoutStore
    let workout: PhoneWorkoutSummary
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ForgeWorkoutSummary(workout: store.completed.first { $0.id == workout.id } ?? workout,
                            correctionStore: store, back: "History", done: { dismiss() })
    }
}

struct PhoneWorkoutProgressView: View {
    let store: PhoneWorkoutStore
    let startWorkout: () -> Void
    let showDetail: (Bool) -> Void
    let openCoach: () -> Void
    var openedHistory: () -> Void = {}
    @State private var range = Period.fourWeeks
    @State private var route: Route?
    @Environment(\.calendar) private var calendar

    private enum Route: Hashable { case explore, strength, atlas, history }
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

    private var hasWorkouts: Bool { store.completed.contains { !$0.confirmedSets.isEmpty } }

    var body: some View {
        ForgeScroll(spacing: 22) {
            ForgeHeader(title: "Progress", eyebrow: "YOUR TRAINING OVER TIME") {
                if hasWorkouts {
                    Button("Explore ›") { route = .explore }.font(ForgeType.font(14, weight: .semibold))
                }
            }
            if let error = store.loadError {
                Text(error).foregroundStyle(PhonePalette.muted)
            } else if hasWorkouts {
                ForgeSegments(selection: $range, options: Period.allCases, label: "Progress period")
                Button { route = .strength } label: {
                    ForgeStrengthCard(trend: trend)
                }.buttonStyle(.plain).accessibilityIdentifier("progress.strength")
                Text("Training balance").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                    .padding(.top, 8).padding(.bottom, -14)
                Button { route = .atlas } label: {
                    balanceCard
                }.buttonStyle(.plain).accessibilityIdentifier("progress.atlas")
                Button { route = .history } label: {
                    ForgeWorkoutRow(title: "Workout history", detail: "Sessions, records and Training Trace")
                }.buttonStyle(.plain).accessibilityIdentifier("progress.history")
                LabeledContent("Total reps this week", value: weeklySets.reduce(0) { $0 + $1.reps }.formatted())
                    .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Total reps this week")
                    .accessibilityValue(weeklySets.reduce(0) { $0 + $1.reps }.formatted())
                    .accessibilityIdentifier("progress.totalReps")
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Your progress starts here.")
                        .font(ForgeType.font(40, relativeTo: .largeTitle, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Log a few workouts to see strength trends.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                }.padding(.top, 30).padding(.bottom, 24)
                Divider().overlay(PhonePalette.line)
                Text("What we’ll show").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                Button { route = .strength } label: {
                    ForgeWorkoutRow(title: "Strength changes", detail: "Estimated 1RM and personal milestones")
                }.buttonStyle(.plain)
                Button { route = .atlas } label: {
                    ForgeWorkoutRow(title: "Training balance", detail: "Estimated sets by muscle group")
                }.buttonStyle(.plain)
            }
        }
        .onAppear { showDetail(false) }
        .navigationDestination(item: $route) { selected in
            routeView(selected).onAppear { showDetail(true) }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if store.loadError == nil && !hasWorkouts {
                Button("Start a workout", action: startWorkout).buttonStyle(ForgeActionStyle())
                    .padding(.bottom, 84).forgeFooter()
            }
        }
    }

    private var weeklySets: [SetRecord] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return store.completed.filter { $0.session.endedAt.map(week.contains) == true }.flatMap(\.confirmedSets)
    }

    private var balanceCard: some View {
        let days = calendar.date(byAdding: .day, value: -6, to: calendar.startOfDay(for: .now)) ?? .now
        let working = store.completed.filter { $0.session.endedAt.map { $0 >= days && $0 <= .now } == true }
            .flatMap(\.confirmedSets).filter { $0.kind != .warmUp }.count
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: 24) { anatomy; balanceText(working) }
            VStack(alignment: .leading, spacing: 12) { anatomy; balanceText(working) }
        }
        .frame(maxWidth: .infinity, minHeight: 170, alignment: .leading)
        .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
    }

    private var anatomy: some View {
        HStack(spacing: 6) {
            Image("ProgressAtlasFront").accessibilityHidden(true)
            Image("ProgressAtlasBack").accessibilityHidden(true)
        }.padding(.leading, 8)
    }

    private func balanceText(_ count: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(count.formatted()).font(ForgeType.font(42, relativeTo: .largeTitle, weight: .bold))
            Text("Working sets").font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
            Text("Last 7 days").font(ForgeType.font(16, weight: .semibold)).foregroundStyle(PhonePalette.action)
        }.padding(.trailing, 12)
    }

    private var trend: ForgeStrengthTrend {
        let earliest = range.weeks.flatMap { calendar.date(byAdding: .weekOfYear, value: -$0, to: .now) } ?? .distantPast
        return ForgeStrengthTrend(workouts: store.completed, earliest: earliest)
    }

    @ViewBuilder private func routeView(_ selected: Route) -> some View {
        switch selected {
        case .strength:
            ForgeStrengthDetail(store: store, earliest: trend.earliest, openCoach: openCoach)
        case .atlas:
            ForgeAtlasView(store: store)
        case .history:
            ForgeHistoryView(store: store, back: "Progress")
                .onAppear(perform: openedHistory)
        case .explore:
            ForgeScroll {
                ForgePageHeader(title: "Explore progress", back: "Progress")
                Text("Your training over time, based on confirmed records.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                NavigationLink {
                    ForgeWeeklyReview(store: store, back: "Explore progress")
                } label: { ForgeWorkoutRow(title: "Weekly review", detail: "Review your recent training") }.buttonStyle(.plain)
                NavigationLink {
                    ForgeStrengthDetail(store: store, earliest: trend.earliest, openCoach: openCoach, back: "Explore progress")
                } label: { ForgeWorkoutRow(title: "Strength progression", detail: "Estimated strength and top recorded sets") }
                    .buttonStyle(.plain)
                NavigationLink {
                    ForgeAtlasView(store: store, back: "Explore progress")
                } label: { ForgeWorkoutRow(title: "Muscle Atlas", detail: "Estimated working sets by muscle group") }
                    .buttonStyle(.plain)
                NavigationLink {
                    ForgeHistoryView(store: store, back: "Explore progress")
                } label: { ForgeWorkoutRow(title: "Training history", detail: "Confirmed records and sessions") }
                    .buttonStyle(.plain)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button("Ask FORGE about progress", action: openCoach).buttonStyle(ForgeActionStyle()).forgeFooter()
            }
        }
    }
}

struct ForgeSegments<Option: Hashable & RawRepresentable>: View where Option.RawValue == String {
    @Binding var selection: Option
    let options: [Option]
    let label: String
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
        layout {
            ForEach(options, id: \.self) { option in
                Button {
                    selection = option
                } label: {
                    Text(option.rawValue).font(ForgeType.font(14))
                        .foregroundStyle(selection == option ? PhonePalette.action : PhonePalette.muted)
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(selection == option ? PhonePalette.quietFill : .clear, in: .rect(cornerRadius: 10))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityAddTraits(selection == option ? .isSelected : [])
            }
        }.padding(4)
            .background(PhonePalette.surface, in: .rect(cornerRadius: 12))
            .accessibilityElement(children: .contain).accessibilityLabel(label)
    }
}

private struct ForgeStrengthTrend {
    struct Point: Identifiable {
        let id: UUID
        let date: Date
        let set: SetRecord
        let estimate: Double
    }

    let workouts: [PhoneWorkoutSummary]
    let earliest: Date
    var selectedExercise: UUID? = nil

    var exercises: [(id: UUID, name: String)] {
        var seen = Set<UUID>()
        return workouts.flatMap(\.exercises).compactMap { exercise in
            guard let id = exercise.performance.exerciseId,
                  exercise.sets.contains(where: { estimate($0) != nil }),
                  seen.insert(id).inserted else { return nil }
            return (id, exercise.name)
        }
    }

    var exerciseID: UUID? { selectedExercise ?? exercises.first?.id }
    var name: String? { exercises.first { $0.id == exerciseID }?.name }
    var unit: WeightUnit { points.last?.set.weight?.displayUnit ?? .kg }

    var points: [Point] {
        guard let exerciseID else { return [] }
        return workouts.compactMap { workout in
            guard let date = workout.session.endedAt, date >= earliest, date <= .now else { return nil }
            return workout.exercises.filter { $0.performance.exerciseId == exerciseID }.flatMap(\.sets)
                .compactMap { set in estimate(set).map { Point(id: workout.id, date: date, set: set, estimate: $0) } }
                .max { $0.estimate < $1.estimate }
        }.sorted { $0.date < $1.date }
    }

    private func estimate(_ set: SetRecord) -> Double? {
        guard set.confirmed, set.kind != .warmUp, (1...10).contains(set.reps),
              let weight = set.weight, weight.kilograms > 0 else { return nil }
        return set.reps == 1 ? weight.kilograms : weight.kilograms * (1 + Double(set.reps) / 30)
    }
}

private struct ForgeStrengthCard: View {
    let trend: ForgeStrengthTrend

    var body: some View {
        let points = trend.points
        VStack(alignment: .leading, spacing: 12) {
            Text(trend.name.map { $0.uppercased() + " / ESTIMATED 1RM" } ?? "STRENGTH PROGRESSION")
                .font(ForgeType.font(11, relativeTo: .caption2)).foregroundStyle(PhonePalette.muted)
            if let last = points.last {
                HStack {
                    let value = WorkoutWeight(value: last.estimate, unit: .kg)?.value(in: trend.unit) ?? last.estimate
                    Text(value.formatted(.number.precision(.fractionLength(0...1))) + " " + trend.unit.rawValue)
                        .font(ForgeType.font(42, relativeTo: .largeTitle, weight: .bold))
                    Spacer()
                    if let first = points.first, points.count > 1 {
                        Text((last.estimate / first.estimate - 1).formatted(.percent.precision(.fractionLength(1)).sign(strategy: .always())))
                            .font(ForgeType.font(16, weight: .semibold)).foregroundStyle(PhonePalette.action)
                    }
                }
                if points.count > 1 {
                    Chart(points) { point in
                        LineMark(x: .value("Workout date", point.date), y: .value("Estimated 1RM in kilograms", point.estimate))
                        if point.id == last.id {
                            PointMark(x: .value("Workout date", point.date), y: .value("Estimated 1RM in kilograms", point.estimate))
                        }
                    }
                    .foregroundStyle(PhonePalette.action)
                    .chartYScale(domain: (points.map(\.estimate).min() ?? 0) * 0.96...(points.map(\.estimate).max() ?? 1) * 1.04)
                    .chartYAxis {
                        AxisMarks(position: .leading) { _ in AxisGridLine().foregroundStyle(PhonePalette.line) }
                    }
                    .chartXAxis(.hidden)
                    .frame(height: 76)
                    HStack {
                        Text(points.first?.date.formatted(.dateTime.month(.abbreviated).day()) ?? "")
                        Spacer()
                        Text(last.date.formatted(.dateTime.month(.abbreviated).day()))
                    }.font(ForgeType.font(11, relativeTo: .caption2)).foregroundStyle(PhonePalette.muted)
                } else {
                    Text("Log another comparable workout to see a trend.")
                        .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
                }
            } else {
                Text("Log a weighted working set of 1–10 reps to see an estimate.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(16)
        .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
    }
}

struct ForgeStrengthDetail: View {
    let store: PhoneWorkoutStore
    let earliest: Date
    let openCoach: () -> Void
    var back = "Progress"
    @State private var exercise: UUID?

    var body: some View {
        let trend = ForgeStrengthTrend(workouts: store.completed, earliest: earliest, selectedExercise: exercise)
        ForgeScroll(spacing: 24) {
            ForgePageHeader(title: trend.name ?? "Strength progression", back: back)
            if trend.exercises.count > 1 {
                Picker("Exercise", selection: $exercise) {
                    ForEach(trend.exercises, id: \.id) { Text($0.name).tag(Optional($0.id)) }
                }.onAppear { if exercise == nil { exercise = trend.exerciseID } }
            }
            ForgeStrengthCard(trend: trend)
            if !trend.points.isEmpty {
                Text("Recorded milestones").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
                ForEach(Array(trend.points.suffix(5).reversed())) { point in
                    if let workout = store.completed.first(where: { $0.id == point.id }), let weight = point.set.weight {
                        NavigationLink {
                            ForgeSavedWorkoutDetail(store: store, workout: workout)
                        } label: {
                            ForgeWorkoutRow(title: point.date.formatted(.dateTime.month(.abbreviated).day()),
                                            detail: weight.value(in: weight.displayUnit).formatted()
                                                + " \(weight.displayUnit.rawValue) × \(point.set.reps)")
                        }.buttonStyle(.plain)
                    }
                }
            }
            Divider().overlay(PhonePalette.line)
            Text("Estimated from recorded weight and repetitions. Single reps use the recorded load.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Ask FORGE about this lift", action: openCoach)
                .buttonStyle(ForgeSecondaryStyle()).forgeFooter()
        }
    }
}
