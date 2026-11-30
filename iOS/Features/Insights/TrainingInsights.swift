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
    let openProgress: () -> Void
    @State private var archive = CoachArchive()
    @State private var chatID: UUID?
    @State private var programPreview = false
    @State private var coachActions = false

    private var report: String {
        if let error = store.loadError { return error }
        let calendar = Calendar.current
        let thisWeek = store.completed.filter {
            guard let end = $0.session.endedAt else { return false }
            return calendar.isDate(end, equalTo: .now, toGranularity: .weekOfYear)
        }
        let sets = thisWeek.flatMap(\.confirmedSets)
        return "This week you logged \(thisWeek.count) completed workouts, \(sets.count) confirmed sets, and \(sets.reduce(0) { $0 + $1.reps }) reps."
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForgeScreenTitle("Ask FORGE")
                Text("Your training assistant. Ask, review and take action.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                Text("CURRENT CONTEXT").font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                NavigationLink {
                    List {
                        LabeledContent("Training days", value: setup.answers.weekdays.count.formatted())
                        LabeledContent("Equipment", value: setup.answers.equipment.label)
                        LabeledContent("Goal", value: setup.answers.goal.rawValue.capitalized)
                    }.raydiunScreen().navigationTitle("Training DNA")
                } label: {
                    ForgeWorkoutRow(title: "Training DNA",
                                    detail: "\(setup.answers.weekdays.count) days · " + setup.answers.equipment.label)
                }.buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 8) {
                    Text("START A CONVERSATION").font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                    Text("Build a program").font(ForgeType.font(20, weight: .semibold))
                    Text("Review a draft based on your training setup.")
                        .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
                    Button("Generate preview ›") { programPreview = true }
                        .font(ForgeType.font(14, weight: .semibold)).foregroundStyle(PhonePalette.action)
                        .padding(.top, 12)
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                NavigationLink {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            ForgeScreenTitle("Weekly review")
                            Text(report).font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                            Button("View detailed progress", action: openProgress).buttonStyle(ForgeActionStyle())
                        }.padding(.horizontal, 24)
                    }
                    .background(PhonePalette.canvas.ignoresSafeArea())
                } label: {
                    ForgeWorkoutRow(title: "Review my training", detail: "Weekly report · evidence")
                }.buttonStyle(.plain)
                NavigationLink {
                    List {
                        Label("Weekly totals from confirmed workouts", systemImage: "chart.bar")
                        Label("Chat history stored on this device", systemImage: "lock")
                    }.raydiunScreen().navigationTitle("Coach data access")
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
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { archive.load() }
        .navigationDestination(item: $chatID) { id in
            CoachConversation(id: id, archive: archive, report: report)
        }
        .navigationDestination(isPresented: $programPreview) {
            ForgeProgramDraftPreview(answers: setup.answers)
        }
        .navigationDestination(isPresented: $coachActions) {
            List {
                Button("Review your progress", action: openProgress)
                Button("Generate program preview") { programPreview = true }
                Button("New chat") { chatID = UUID() }
            }.raydiunScreen().navigationTitle("Coach actions")
        }
        .safeAreaInset(edge: .bottom) {
            Button("Explore Coach actions") { coachActions = true }
                .buttonStyle(ForgeActionStyle()).padding(.horizontal, 24).padding(.bottom, 12)
                .background(PhonePalette.canvas)
        }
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
    @Environment(\.calendar) private var calendar
    @State private var library = ExerciseLibrary()
    @State private var routines: [SplitDay] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForgeScreenTitle("Program proposal")
                Text("Preview · Your current plan stays as it is.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                ForEach(routines) { day in
                    NavigationLink {
                        List(day.template.exercises) { exercise in
                            ForgeWorkoutRow(title: library.name(for: exercise.exerciseId),
                                            detail: "\(exercise.targetSets) × \(exercise.repMin)–\(exercise.repMax)")
                        }.raydiunScreen().navigationTitle(day.template.name)
                    } label: {
                        ForgeWorkoutRow(title: day.template.name, detail: "\(day.template.exercises.count) exercises")
                    }.buttonStyle(.plain)
                }
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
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
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                ForgeScreenTitle("FORGE Rivals")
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
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) {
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
            }.padding(.horizontal, 24).padding(.bottom, 12).background(PhonePalette.canvas)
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
        ContentUnavailableView(title, systemImage: "eye", description: Text("Preview · " + detail))
            .background(PhonePalette.canvas.ignoresSafeArea())
            .navigationTitle(title)
    }
}
