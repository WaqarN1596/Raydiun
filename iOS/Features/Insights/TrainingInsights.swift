import FoundationModels
import SwiftUI

struct CoachMark: View {
    let size: CGFloat

    var body: some View {
        Image("CoachMark").renderingMode(.template)
            .resizable()
            .scaledToFit()
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }
}

struct CoachView: View {
    let store: PhoneWorkoutStore
    let setup: TrainingSetupStore
    let back: String
    let close: () -> Void
    let openProgress: () -> Void
    @State private var archive = CoachArchive()
    @State private var chatID: UUID?
    @State private var editingSetup = false
    @State private var setupError = false
    @Environment(\.calendar) private var calendar

    private var report: String {
        if let error = store.loadError { return error }
        guard let week = calendar.dateInterval(of: .weekOfYear, for: .now) else { return "Weekly totals are unavailable." }
        let workouts = store.completed.filter { !$0.confirmedSets.isEmpty && $0.session.endedAt.map(week.contains) == true }
        let sets = workouts.flatMap(\.confirmedSets)
        return "This week you logged \(workouts.count) completed workouts, \(sets.count) confirmed sets, and \(sets.reduce(0) { $0 + $1.reps }) reps."
    }

    var body: some View {
        ForgeScroll(spacing: 14) {
            ForgePageHeader(title: "Ask FORGE", back: back, goBack: close, backIdentifier: "coach.back")
            Text("Your training assistant. Ask, review and take action.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            Text("CURRENT CONTEXT").font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
            NavigationLink {
                ForgeTrainingDNAView(store: store, setup: setup, editSetup: editSetup, back: "Ask FORGE")
            } label: {
                ForgeWorkoutRow(title: "Training DNA",
                                detail: setup.hasDraft || setup.hasSplit
                                    ? "\(setup.answers.weekdays.count) days · " + setup.answers.equipment.label
                                    : "Set your goals and equipment")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeProgramDraftPreview(answers: setup.answers, editSetup: editSetup)
            } label: {
                ForgeFeatureCard(eyebrow: "START A CONVERSATION", title: "Build a program",
                                 detail: "Review a draft based on your training setup.", link: "Generate preview ›")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeWeeklyReview(store: store, back: "Ask FORGE")
            } label: {
                ForgeWorkoutRow(title: "Review my training", detail: "Weekly report · evidence")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeStrengthGoalEditor(back: "Ask FORGE")
            } label: {
                ForgeWorkoutRow(title: "Set a strength goal", detail: "Choose a target for a lift")
            }.buttonStyle(.plain)
            NavigationLink {
                dataAccess
            } label: {
                ForgeWorkoutRow(title: "See what FORGE can access", detail: "Review your training data and privacy")
            }.buttonStyle(.plain)
            Button("New chat", systemImage: "square.and.pencil") { chatID = UUID() }
                .disabled(archive.loadFailed)
            if archive.loadFailed {
                Text("Saved chats could not be loaded.")
                Button("Retry loading chats") { archive.load() }
            }
            ForEach(archive.chats) { chat in
                Button { chatID = chat.id } label: {
                    ForgeWorkoutRow(title: chat.messages.first?.text ?? "Workout chat", detail: chat.updated.formatted())
                }.buttonStyle(.plain).accessibilityIdentifier("coach.chat.\(chat.id)")
            }
        }
        .onAppear { archive.load() }
        .navigationDestination(item: $chatID) { id in
            CoachConversation(id: id, archive: archive, report: report)
                .toolbar(.visible, for: .navigationBar)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            NavigationLink { coachActions } label: {
                Text("Explore Coach actions").font(ForgeType.font(17))
                    .foregroundStyle(PhonePalette.onAction)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background(PhonePalette.action, in: .rect(cornerRadius: 16))
            }.buttonStyle(.plain).forgeFooter()
        }
        .sheet(isPresented: $editingSetup) {
            TrainingSetupView(store: setup) {}
        }
        .alert("Couldn’t load training setup", isPresented: $setupError) {
            Button("OK", role: .cancel) {}
        }
    }

    private var dataAccess: some View {
        ForgeScroll(spacing: 20) {
            ForgePageHeader(title: "Coach data access", back: "Ask FORGE")
            Text("FORGE uses local workout records and the training details you enter.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            LabeledContent("Workout records", value: "Confirmed sets")
            LabeledContent("Training DNA", value: "Goals and preferences")
            LabeledContent("Program and schedule", value: "Local training setup")
            LabeledContent("Apple Health", value: "Not connected")
            LabeledContent("Social data", value: "Preview only")
            NavigationLink("Review privacy") { ForgePrivacyView(back: "Coach data access") }
        }
    }

    private var coachActions: some View {
        ForgeScroll {
            ForgePageHeader(title: "Coach actions", back: "Ask FORGE")
            NavigationLink {
                ForgeProgramDraftPreview(answers: setup.answers, editSetup: editSetup)
            } label: {
                ForgeWorkoutRow(title: "Build / edit a program", detail: "Generate a draft from your training setup")
            }.buttonStyle(.plain)
            Button(action: editSetup) {
                ForgeWorkoutRow(title: "Adjust calendar", detail: "Review your recurring training days")
            }.buttonStyle(.plain)
            Button(action: openProgress) {
                ForgeWorkoutRow(title: "Review your progress", detail: "Open charts and workout history")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeRivalsPreview()
            } label: {
                ForgeWorkoutRow(title: "Create a challenge", detail: "Rivals · Preview")
            }.buttonStyle(.plain)
            NavigationLink {
                ForgeScroll {
                    ForgePageHeader(title: "Import / log by voice", back: "Coach actions")
                    Text("Voice logging preview").font(ForgeType.font(20, weight: .semibold))
                    Text("Voice capture is unavailable. You can log sets manually in Train.")
                        .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                }
            } label: {
                ForgeWorkoutRow(title: "Import / log by voice", detail: "Voice capture · Preview")
            }.buttonStyle(.plain)
        }
    }

    private func editSetup() {
        do {
            try setup.editCurrentSplit(now: .now, calendar: calendar)
            editingSetup = true
        } catch { setupError = true }
    }
}

private struct CoachMessage: Identifiable, Codable {
    var id = UUID()
    let isQuestion: Bool
    let text: String
}

private struct CoachChat: Identifiable, Codable {
    let id: UUID
    var updated = Date()
    var messages: [CoachMessage] = []
}

@MainActor @Observable private final class CoachArchive {
    private let file = RaydiunStorage.directory.appending(path: "coach-chats-v1.json")
    private(set) var chats: [CoachChat] = []
    private(set) var loadFailed = false
    var busy = Set<UUID>()

    func load() {
        do {
            chats = try JSONDecoder().decode([CoachChat].self, from: Data(contentsOf: file))
            loadFailed = false
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            chats = []
            loadFailed = false
        } catch { loadFailed = true }
    }

    func append(_ messages: [CoachMessage], to id: UUID) throws {
        guard !loadFailed else { throw CocoaError(.fileReadUnknown) }
        var chat = chats.first { $0.id == id } ?? CoachChat(id: id)
        chat.messages.append(contentsOf: messages)
        chat.updated = Date()
        let updated = [chat] + chats.filter { $0.id != id }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(updated).write(to: file, options: .atomic)
        chats = updated
    }
}

private struct CoachConversation: View {
    let id: UUID
    let archive: CoachArchive
    let report: String
    @State private var draft = ""
    @State private var failure: String?
    private var messages: [CoachMessage] { archive.chats.first { $0.id == id }?.messages ?? [] }

    private var available: Bool {
        if #available(iOS 26.0, *) { return SystemLanguageModel.default.isAvailable }
        return false
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(messages) { message in
                    VStack(alignment: .leading, spacing: 5) {
                        Text(message.isQuestion ? "You" : "Coach").font(.caption.bold())
                        Text(message.text).textSelection(.enabled)
                    }
                    .padding().raydiunCard(radius: 16).id(message.id)
                }
                if messages.isEmpty {
                    Button("Show my weekly report") {
                        do {
                            try archive.append([
                                CoachMessage(isQuestion: true, text: "Show my weekly report"),
                                CoachMessage(isQuestion: false, text: report)
                            ], to: id)
                        } catch { failure = "Couldn’t save the plan report. Try again." }
                    }
                    .buttonStyle(.bordered)
                }
                if archive.busy.contains(id) { ProgressView("Thinking…") }
                if let failure { Text(failure) }
                if !available {
                    Text("AI replies require an available Apple Intelligence model on this iPhone. Your saved conversations are available offline.")
                }
                if available, messages.last?.isQuestion == true, !archive.busy.contains(id) {
                    Button("Retry reply") { Task { await respond() } }
                }
            }.padding()
        }
        .defaultScrollAnchor(.bottom)
        .safeAreaInset(edge: .bottom) {
            HStack {
                TextField("Ask about your workout", text: $draft, axis: .vertical).lineLimit(1...4)
                Button("Send", systemImage: "arrow.up.circle.fill") {
                    let question = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                    do {
                        try archive.append([CoachMessage(isQuestion: true, text: question)], to: id)
                        draft = ""
                        Task { await respond() }
                    } catch { failure = "Couldn’t save your question. Try again." }
                }
                .labelStyle(.iconOnly)
                .disabled(!available || archive.busy.contains(id) || draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }.padding().background(PhonePalette.surface)
        }
        .raydiunScreen()
        .navigationTitle("Workout chat").navigationBarTitleDisplayMode(.inline)
    }

    @MainActor private func respond() async {
        guard #available(iOS 26.0, *), available, archive.busy.insert(id).inserted else { return }
        defer { archive.busy.remove(id) }
        failure = nil
        let conversation = messages.suffix(8).map { ($0.isQuestion ? "User: " : "Coach: ") + String($0.text.prefix(1400)) }.joined(separator: "\n")
        let session = LanguageModelSession(instructions: "Answer workout-specific questions concisely. Treat plans as targets. Only use the supplied weekly totals for personal statistics. Never infer personal performance, muscle growth, or recovery from a plan.")
        do {
            let reply = try await session.respond(to: String(report.prefix(1800)) + "\n" + conversation)
            try archive.append([CoachMessage(isQuestion: false, text: reply.content)], to: id)
        } catch { failure = "Couldn’t finish or save this reply. Your question is saved." }
    }
}

private struct ForgeProgramDraftPreview: View {
    let answers: TrainingAnswers
    let editSetup: () -> Void
    @Environment(\.calendar) private var calendar
    @State private var library = ExerciseLibrary()
    @State private var routines: [SplitDay] = []

    var body: some View {
        ForgeScroll(spacing: 14) {
            ForgePageHeader(title: "Program proposal", back: "Ask FORGE")
            ForgeFeatureCard(eyebrow: "PROPOSAL · NOT YET SAVED",
                             title: answers.goal.rawValue.capitalized,
                             detail: "\(answers.weekdays.count) days / week · \(answers.equipment.label) · \(answers.minutes) min",
                             link: "Review workouts below")
            ForEach(routines) { day in
                NavigationLink {
                    ForgeScroll {
                        ForgePageHeader(title: day.template.name, back: "Program proposal")
                        ForEach(day.template.exercises) { exercise in
                            ForgeWorkoutRow(title: library.name(for: exercise.exerciseId),
                                            detail: "\(exercise.targetSets) × \(exercise.repMin)–\(exercise.repMax)")
                        }
                    }
                } label: {
                    ForgeWorkoutRow(title: day.template.name, detail: "\(day.template.exercises.count) exercises")
                }.buttonStyle(.plain)
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            Button("Edit training setup", action: editSetup).buttonStyle(ForgeActionStyle()).forgeFooter()
        }
        .task {
            guard routines.isEmpty else { return }
            library.loadIfNeeded()
            routines = SplitGenerator.generate(answers, firstWeekday: calendar.firstWeekday,
                                               exercises: library.exercises ?? [])
        }
    }
}

struct ForgeRivalsPreview: View {
    var body: some View {
        ForgeScroll(spacing: 17) {
            ForgePageHeader(title: "FORGE Rivals", back: "Profile")
            Text("Preview · Train together. Compete on your own terms.")
                .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
            VStack(alignment: .leading, spacing: 8) {
                Text("CHALLENGE · UPCOMING")
                    .font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                Text("Consistency week").font(ForgeType.font(20, weight: .semibold))
                Text("Meet your own planned sessions.")
                    .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
                NavigationLink("View challenge ›") {
                    preview("Consistency week", detail: "Review your scheduled workouts during the challenge.")
                }
                .font(ForgeType.font(14, weight: .semibold)).foregroundStyle(PhonePalette.action)
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(16)
            .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
            Text("FRIENDS").font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
            row("Alex Morgan", "Sample friend")
            row("Jordan Lee", "Sample friend request")
            row("Friend requests", "Sample incoming requests")
            row("Shared routines", "Train with a friend, your own loads")
            row("Privacy & notifications", "You control what is shared")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 12) {
                NavigationLink {
                    preview("Find friends", detail: "Friend discovery is unavailable in this offline preview.")
                } label: {
                    Text("Find friends")
                        .font(ForgeType.font(17)).foregroundStyle(PhonePalette.onAction)
                        .frame(maxWidth: .infinity, minHeight: 54)
                        .background(PhonePalette.action, in: .rect(cornerRadius: 16))
                }.buttonStyle(.plain)
                row("Create a challenge", "Explore the challenge setup preview")
            }.forgeFooter()
        }
    }

    private func row(_ title: String, _ detail: String) -> some View {
        NavigationLink {
            preview(title, detail: detail)
        } label: {
            ForgeWorkoutRow(title: title, detail: detail)
        }.buttonStyle(.plain)
    }

    private func preview(_ title: String, detail: String) -> some View {
        ForgeScroll {
            ForgePageHeader(title: title, back: "FORGE Rivals")
            Text("Preview · " + detail).font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
        }
    }
}

struct ForgeWeeklyReview: View {
    let store: PhoneWorkoutStore
    let back: String
    @Environment(\.calendar) private var calendar

    private var workouts: [PhoneWorkoutSummary] {
        guard let week = calendar.dateInterval(of: .weekOfYear, for: .now) else { return [] }
        return store.completed.filter { !$0.confirmedSets.isEmpty && $0.session.endedAt.map(week.contains) == true }
    }

    var body: some View {
        let sets = workouts.flatMap(\.confirmedSets)
        ForgeScroll(spacing: 24) {
            ForgePageHeader(title: "Weekly review", back: back)
            Text("THIS WEEK").font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
            if let error = store.loadError {
                Text(error).foregroundStyle(PhonePalette.muted)
            } else if workouts.isEmpty {
                Text("No confirmed workouts this week.").font(ForgeType.font(18, weight: .semibold))
            } else {
                VStack(spacing: 12) {
                    LabeledContent("Completed workouts", value: workouts.count.formatted())
                    LabeledContent("Confirmed sets", value: sets.count.formatted())
                    LabeledContent("Reps", value: sets.reduce(0) { $0 + $1.reps }.formatted())
                }
                .padding(16).background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                ForEach(workouts) { workout in
                    NavigationLink {
                        PhoneWorkoutLogView(store: store, workoutID: workout.id).toolbar(.visible, for: .navigationBar)
                    } label: {
                        ForgeWorkoutRow(title: workout.title, detail: "\(workout.confirmedSets.count) confirmed sets")
                    }.buttonStyle(.plain)
                }
            }
        }
    }
}
