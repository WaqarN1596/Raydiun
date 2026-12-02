import SwiftUI

struct ForgeTrainingGoalsView: View {
    let setup: TrainingSetupStore
    let editSchedule: () -> Void
    var back = "Plan"
    @AppStorage("forge.strengthGoal.v1") private var savedGoal = Data()
    @State private var library = ExerciseLibrary()

    var body: some View {
        ForgeScroll {
            ForgePageHeader(title: "Training goals", back: back)
            if let goal = try? JSONDecoder().decode(ForgeStrengthGoal.self, from: savedGoal) {
                NavigationLink {
                    ForgeStrengthGoalEditor(back: "Training goals")
                } label: {
                    ForgeFeatureCard(eyebrow: "ACTIVE · STRENGTH", title: library.name(for: goal.exerciseID),
                                     detail: "\(goal.weight.value(in: goal.weight.displayUnit).formatted()) \(goal.weight.displayUnit.rawValue) single-rep target",
                                     link: "Review target ›")
                }.buttonStyle(.plain)
            }
            Text("Your training priorities").font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            if setup.hasDraft || setup.hasSplit {
                LabeledContent("Primary goal", value: setup.answers.goal.rawValue.capitalized)
                LabeledContent("Sessions per week", value: setup.answers.weekdays.count.formatted())
            } else {
                Text("Choose a goal and weekly schedule in training setup.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            }
            Button(action: editSchedule) {
                ForgeWorkoutRow(title: "Training consistency", detail: "Edit your weekly session goal")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeStrengthGoalEditor(back: "Training goals")
            } label: {
                ForgeWorkoutRow(title: "Create a goal", detail: "Set a strength target")
            }.buttonStyle(.plain)
        }.task { library.loadIfNeeded() }
    }
}

struct ForgeProfileView: View {
    let store: PhoneWorkoutStore
    let setup: TrainingSetupStore
    let editSetup: () -> Void
    let openCoach: () -> Void
    let walkthrough: () -> Void

    var body: some View {
        ForgeScroll(spacing: 15) {
            ForgePageHeader(title: "Your profile", back: "Today")
            Text("Personalize how FORGE supports your training.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                .padding(.bottom, 18)
            NavigationLink {
                ForgeTrainingDNAView(store: store, setup: setup, editSetup: editSetup, back: "Profile")
            } label: {
                ForgeFeatureCard(eyebrow: "TRAINING DNA", title: "Your training profile",
                                 detail: "Goals, equipment and learned patterns — yours to control.", link: "Explore profile ›")
            }
            .buttonStyle(.plain).accessibilityIdentifier("profile.trainingSetup")
            NavigationLink {
                ForgeRivalsPreview()
            } label: {
                ForgeWorkoutRow(title: "FORGE Rivals", detail: "Friends, challenges and shared training · Preview")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeTrainingGoalsView(setup: setup, editSchedule: editSetup, back: "Profile")
            } label: {
                ForgeWorkoutRow(title: "Training goals", detail: "Strength, consistency and priorities")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeGymProfilesView(setup: setup, editSetup: editSetup, back: "Profile")
            } label: {
                ForgeWorkoutRow(title: "Gym profiles", detail: "Equipment and preferred increments")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeNotificationsView()
            } label: {
                ForgeWorkoutRow(title: "Notifications", detail: "Training reminders and social updates")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeSettingsView(editSetup: editSetup, walkthrough: walkthrough)
            } label: {
                ForgeWorkoutRow(title: "Settings & privacy", detail: "App and device settings")
            }.buttonStyle(.plain)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Ask FORGE", action: openCoach).buttonStyle(ForgeActionStyle()).forgeFooter()
        }
    }
}

struct ForgeFeatureCard: View {
    let eyebrow: String
    let title: String
    let detail: String
    let link: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(eyebrow).font(ForgeType.font(12, relativeTo: .caption, weight: .semibold)).foregroundStyle(PhonePalette.action)
            Text(title).font(ForgeType.font(20, relativeTo: .title3, weight: .semibold))
            Text(detail).font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
            Text(link).font(ForgeType.font(14, weight: .semibold)).foregroundStyle(PhonePalette.action).padding(.top, 4)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

struct ForgeTrainingDNAView: View {
    let store: PhoneWorkoutStore
    let setup: TrainingSetupStore
    let editSetup: () -> Void
    let back: String

    private var configured: Bool { setup.hasSplit || setup.hasDraft }

    var body: some View {
        ForgeScroll(spacing: 14) {
            ForgePageHeader(title: "Training DNA", back: back)
            Text("What FORGE knows about your training — you control it.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            section("YOU PROVIDED")
            NavigationLink {
                ForgeTrainingGoalsView(setup: setup, editSchedule: editSetup, back: "Training DNA")
            } label: {
                ForgeWorkoutRow(title: "Goals & priorities",
                                detail: configured ? setup.answers.goal.rawValue.capitalized : "Set a goal")
            }.buttonStyle(.plain)
            Button(action: editSetup) {
                ForgeWorkoutRow(title: "Training schedule",
                                detail: configured ? "\(setup.answers.weekdays.count) days / week · \(setup.answers.minutes) min" : "Set your schedule")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeGymProfilesView(setup: setup, editSetup: editSetup, back: "Training DNA")
            } label: {
                ForgeWorkoutRow(title: "Equipment", detail: configured ? setup.answers.equipment.label : "Choose your equipment")
            }.buttonStyle(.plain)
            section("OBSERVED FROM LOGS")
            NavigationLink {
                ForgeWeeklyReview(store: store, back: "Training DNA")
            } label: {
                ForgeWorkoutRow(title: "Training patterns", detail: "Review evidence from your confirmed workouts")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeProgressionPreferences(back: "Training DNA")
            } label: {
                ForgeWorkoutRow(title: "Coach preferences", detail: "Choose whether to see progression reviews")
            }.buttonStyle(.plain)
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(ForgeType.font(12, relativeTo: .caption, weight: .semibold)).foregroundStyle(PhonePalette.action)
    }
}

private struct ForgeGymProfilesView: View {
    let setup: TrainingSetupStore
    let editSetup: () -> Void
    let back: String

    var body: some View {
        ForgeScroll {
            ForgePageHeader(title: "Gym profiles", back: back)
            Text("Your equipment shapes generated program drafts.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            Button(action: editSetup) {
                ForgeFeatureCard(eyebrow: "TRAINING EQUIPMENT",
                                 title: setup.hasDraft || setup.hasSplit ? setup.answers.equipment.label : "Choose your equipment",
                                 detail: "Review equipment for your current program.", link: "Edit gym profile ›")
            }.buttonStyle(.plain)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Manage active gym", action: editSetup).buttonStyle(ForgeActionStyle()).forgeFooter()
        }
    }
}

private struct ForgeNotificationsView: View {
    var body: some View {
        ForgeScroll {
            ForgePageHeader(title: "Notifications", back: "Profile")
            Text("Rest completion is shown during an active workout.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            ForgeFeatureCard(eyebrow: "PREVIEW", title: "Training reminders",
                             detail: "Scheduled reminders and weekly review notifications are preview features.", link: "Preview only")
            ForgeFeatureCard(eyebrow: "PREVIEW", title: "Social updates",
                             detail: "Challenge milestones and friend records are part of the Rivals preview.", link: "Preview only")
        }
    }
}

private struct ForgeSettingsView: View {
    let editSetup: () -> Void
    let walkthrough: () -> Void

    var body: some View {
        ForgeScroll(spacing: 15) {
            ForgePageHeader(title: "Settings", back: "Profile")
            section("Training")
            Button(action: editSetup) {
                ForgeWorkoutRow(title: "Training setup", detail: "Goals, equipment and weekly schedule")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeProgressionPreferences(back: "Settings")
            } label: {
                ForgeWorkoutRow(title: "Training & intelligence", detail: "Progression and suggestions")
            }.buttonStyle(.plain)
            Button(action: walkthrough) {
                ForgeWorkoutRow(title: "First workout walkthrough", detail: "Learn to log a manual workout")
            }.buttonStyle(.plain).accessibilityIdentifier("profile.walkthrough")
            Divider().overlay(PhonePalette.line)
            section("Connected devices")
            NavigationLink {
                ForgeScroll {
                    ForgePageHeader(title: "Apple Watch", back: "Settings")
                    Text("Preview · Rep assistance").font(ForgeType.font(20, weight: .semibold))
                    Text("Use manual tracking on iPhone. The Watch companion is a preview.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                }
            } label: {
                ForgeWorkoutRow(title: "Apple Watch", detail: "Optional rep assistance · Preview")
            }.buttonStyle(.plain)
            Divider().overlay(PhonePalette.line)
            section("Your data")
            NavigationLink {
                ForgePrivacyView(back: "Settings")
            } label: {
                ForgeWorkoutRow(title: "Privacy and permissions", detail: "Review local storage and data access")
            }.buttonStyle(.plain)
        }
    }

    private func section(_ title: String) -> some View {
        Text(title).font(ForgeType.font(22, relativeTo: .title2, weight: .semibold))
            .accessibilityAddTraits(.isHeader)
    }
}

struct ForgePrivacyView: View {
    let back: String

    var body: some View {
        ForgeScroll {
            ForgePageHeader(title: "Privacy and data", back: back)
            Text("Workout records, routines and saved chats stay on this device.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            Text("Manual workouts use the sets you enter. Import reads only the file you choose.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
        }
    }
}

private struct ForgeStrengthGoal: Codable {
    let exerciseID: UUID
    let weight: WorkoutWeight
}

struct ForgeStrengthGoalEditor: View {
    let back: String
    @Environment(\.dismiss) private var dismiss
    @AppStorage("forge.strengthGoal.v1") private var savedGoal = Data()
    @State private var library = ExerciseLibrary()
    @State private var exerciseID: UUID?
    @State private var load = ""
    @State private var unit = WeightUnit.lb

    private var weight: WorkoutWeight? {
        guard let amount = try? Double(load, format: .number), amount > 0 else { return nil }
        return WorkoutWeight(value: amount, unit: unit)
    }

    var body: some View {
        ForgeScroll(spacing: 22) {
            ForgePageHeader(title: "Create strength goal", back: back)
            Text("Choose a target for a recorded single rep.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            VStack(alignment: .leading, spacing: 12) {
                Picker("Exercise", selection: $exerciseID) {
                    Text("Choose exercise").tag(UUID?.none)
                    ForEach((library.exercises ?? []).sorted { $0.name < $1.name }) { exercise in
                        Text(exercise.name).tag(Optional(exercise.id))
                    }
                }
                TextField("Target load", text: $load).keyboardType(.decimalPad)
                    .accessibilityIdentifier("goal.load")
                Picker("Units", selection: $unit) {
                    Text("lb").tag(WeightUnit.lb)
                    Text("kg").tag(WeightUnit.kg)
                }.pickerStyle(.segmented)
            }
            .padding(16)
            .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
        }
        .task {
            library.loadIfNeeded()
            if let saved = try? JSONDecoder().decode(ForgeStrengthGoal.self, from: savedGoal) {
                exerciseID = saved.exerciseID
                unit = saved.weight.displayUnit
                load = saved.weight.value(in: unit).formatted(.number.grouping(.never))
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                Button("Save goal") {
                    guard let exerciseID, let weight,
                          let data = try? JSONEncoder().encode(ForgeStrengthGoal(exerciseID: exerciseID, weight: weight))
                    else { return }
                    savedGoal = data
                    dismiss()
                }.buttonStyle(ForgeActionStyle()).disabled(exerciseID == nil || weight == nil)
                Button("Cancel") { dismiss() }.buttonStyle(ForgeSecondaryStyle())
            }.forgeFooter()
        }
    }
}
