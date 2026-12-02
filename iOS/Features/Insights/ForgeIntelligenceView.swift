import SwiftUI

struct ForgeIntelligenceView: View {
    let store: PhoneWorkoutStore
    let openCoach: () -> Void
    @AppStorage("forge.progression.manual") private var manualTargets = false

    private var latest: PhoneWorkoutSummary? {
        store.completed.first { !$0.confirmedSets.isEmpty }
    }

    private var review: ForgeLoadReview? {
        guard !manualTargets, let latest, let templateID = latest.session.templateId,
              let template = try? WorkoutTemplateStore.local.load().first(where: { $0.id == templateID })
        else { return nil }
        for target in template.exercises {
            let sets = latest.exercises.filter { $0.performance.exerciseId == target.exerciseId }.flatMap(\.sets)
                .filter { $0.confirmed && $0.kind != .warmUp }
            guard let exercise = latest.exercises.first(where: { $0.performance.exerciseId == target.exerciseId }),
                  let load = sets.first?.weight,
                  sets.allSatisfy({ $0.weight?.kilograms == load.kilograms }) else { continue }
            return ForgeLoadReview(name: exercise.name, target: target, sets: sets, load: load)
        }
        return nil
    }

    var body: some View {
        ForgeScroll(spacing: 18) {
            ForgePageHeader(title: "Training intelligence", back: "Today").padding(.bottom, 6)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("BUILT FROM YOUR TRAINING LOG")
                        .font(ForgeType.font(12, relativeTo: .caption, weight: .semibold))
                        .foregroundStyle(PhonePalette.action)
                    Spacer(minLength: 6)
                    NavigationLink {
                        allInsights
                    } label: {
                        Text("All insights ›").font(ForgeType.font(14, weight: .semibold))
                            .foregroundStyle(PhonePalette.action)
                    }.accessibilityIdentifier("intelligence.all")
                }
                Text("What matters for your next session.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            }
            Divider().overlay(PhonePalette.line).padding(.vertical, 4)
            if let review {
                NavigationLink {
                    evidence(review)
                } label: {
                    ForgeFeatureCard(eyebrow: "REVIEW · PROGRESSION RULE", title: review.name,
                                     detail: review.headline, link: "Review evidence ›")
                }.buttonStyle(.plain).accessibilityIdentifier("intelligence.evidence")
            } else if let latest {
                NavigationLink {
                    PhoneWorkoutLogView(store: store, workoutID: latest.id).toolbar(.visible, for: .navigationBar)
                } label: {
                    let count = latest.confirmedSets.count
                    let detail = count == 1 ? "1 confirmed set" : "\(count) confirmed sets"
                    ForgeFeatureCard(eyebrow: "REVIEW · CONFIRMED SETS", title: latest.title,
                                     detail: detail + " in your latest session.",
                                     link: "Review evidence ›")
                }.buttonStyle(.plain).accessibilityIdentifier("intelligence.evidence")
            } else {
                ForgeFeatureCard(eyebrow: "CONFIRMED SETS", title: "Build your baseline",
                                 detail: store.loadError ?? "Log workouts to build your training history.",
                                 link: "Weekly review is available in All insights")
            }
            NavigationLink {
                ForgeAtlasView(store: store, back: "Training intelligence")
            } label: {
                ForgeWorkoutRow(title: "Training balance", detail: "Weekly sets by muscle group")
            }.buttonStyle(.plain)
            Divider().overlay(PhonePalette.line)
            NavigationLink {
                ForgeStrengthDetail(store: store, earliest: .distantPast, openCoach: openCoach, back: "Training intelligence")
            } label: {
                ForgeWorkoutRow(title: "Strength trend", detail: "Compare confirmed sets across sessions")
            }.buttonStyle(.plain)
            Divider().overlay(PhonePalette.line)
            Button(action: openCoach) {
                ForgeWorkoutRow(title: "Ask FORGE", detail: "Review your local training report")
            }.buttonStyle(.plain)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NavigationLink {
                ForgeProgressionPreferences(back: "Training intelligence")
            } label: {
                Text("Intelligence preferences").font(ForgeType.font(16))
                    .foregroundStyle(PhonePalette.ink)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
            }.buttonStyle(.plain).forgeFooter()
        }
    }

    private var allInsights: some View {
        ForgeScroll {
            ForgePageHeader(title: "All insights", back: "Training intelligence")
            NavigationLink {
                ForgeStrengthDetail(store: store, earliest: .distantPast, openCoach: openCoach, back: "All insights")
            } label: {
                ForgeWorkoutRow(title: "Progression & strength", detail: "Estimated strength from comparable working sets")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeAtlasView(store: store, back: "All insights")
            } label: {
                ForgeWorkoutRow(title: "Volume & muscle balance", detail: "Estimated sets by muscle group")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeWeeklyReview(store: store, back: "All insights")
            } label: {
                ForgeWorkoutRow(title: "Frequency & consistency", detail: "Confirmed sessions in your training week")
            }.buttonStyle(.plain)
        }
    }

    private func evidence(_ review: ForgeLoadReview) -> some View {
        ForgeScroll(spacing: 22) {
            ForgePageHeader(title: review.reachedTarget ? "Review change" : "Keep your load", back: "Training intelligence")
            Text("RULE-BASED · REP TARGET").font(ForgeType.font(12, weight: .semibold))
                .foregroundStyle(PhonePalette.action)
            Text(review.name).font(ForgeType.font(24, relativeTo: .title2, weight: .semibold))
            VStack(alignment: .leading, spacing: 12) {
                Text(review.formattedLoad).font(ForgeType.font(42, relativeTo: .largeTitle, weight: .bold))
                Text("Target: \(review.target.targetSets) × \(review.target.repMin)–\(review.target.repMax) reps")
                    .font(ForgeType.font(17, weight: .semibold)).foregroundStyle(PhonePalette.action)
                Text("Last: " + review.sets.map { String($0.reps) }.joined(separator: ", ") + " reps")
                    .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
            Text("Why this insight?").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            Text(review.reachedTarget
                 ? "The recorded sets met your current rep ceiling. Check effort and technique over comparable sessions before changing your load."
                 : "The last recorded sets are below your current rep ceiling. Review your recorded effort before changing your load.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            if let latest {
                NavigationLink {
                    PhoneWorkoutLogView(store: store, workoutID: latest.id).toolbar(.visible, for: .navigationBar)
                } label: {
                    ForgeWorkoutRow(title: "Review recorded sets", detail: "Open the session behind this insight")
                }.buttonStyle(.plain)
            }
        }
    }
}

private struct ForgeLoadReview {
    let name: String
    let target: TemplateExercise
    let sets: [SetRecord]
    let load: WorkoutWeight

    var reachedTarget: Bool {
        sets.count >= target.targetSets && sets.allSatisfy { $0.reps >= target.repMax }
    }

    var formattedLoad: String {
        load.value(in: load.displayUnit).formatted(.number.precision(.fractionLength(0...1))) + " " + load.displayUnit.rawValue
    }

    var headline: String {
        reachedTarget ? "\(formattedLoad) · Rep ceiling met. Review your effort." :
            "\(formattedLoad) · Review the sets behind your current target."
    }
}

struct ForgeProgressionPreferences: View {
    let back: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage("forge.progression.manual") private var manualTargets = false
    @State private var draft = Mode.reviews

    private enum Mode: String, CaseIterable {
        case reviews = "Rep target reviews", manual = "Manual targets"
    }

    var body: some View {
        ForgeScroll(spacing: 22) {
            ForgePageHeader(title: "Progression", back: back)
            Text("Choose whether FORGE reviews confirmed sets against your routine’s rep target.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            Text("Method").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            ForEach(Mode.allCases, id: \.self) { mode in
                Button {
                    draft = mode
                } label: {
                    HStack {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(mode.rawValue).font(ForgeType.font(17))
                            Text(mode == .reviews ? "Review when recorded reps reach the target" : "Choose targets yourself")
                                .font(ForgeType.font(13)).foregroundStyle(PhonePalette.muted)
                        }
                        Spacer()
                        if draft == mode { Image(systemName: "checkmark").foregroundStyle(PhonePalette.action) }
                    }.frame(minHeight: 56).contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityAddTraits(draft == mode ? .isSelected : [])
            }
        }
        .onAppear { draft = manualTargets ? .manual : .reviews }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Save preferences") {
                manualTargets = draft == .manual
                dismiss()
            }.buttonStyle(ForgeActionStyle()).forgeFooter()
        }
    }
}
