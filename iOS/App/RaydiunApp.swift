import SwiftUI
import UIKit

@main
struct RaydiunApp: App {
    @State private var tab = PhoneTab.home
    @State private var showingProfile = false
    @State private var selectedDate = Date()
    @State private var showingInsights = false
    @State private var workoutRoute: WorkoutRoute?
    @State private var workoutStore = PhoneWorkoutStore()
    @State private var setup = TrainingSetupStore()
    @State private var showingSetup = false
    @State private var walkthroughOffer = false
    @State private var presentingWalkthroughOffer = false
    @State private var setupError = false
    @State private var existingInstall = false
    @State private var showingIntro = true
    @State private var introFading = false
    @Environment(\.calendar) private var calendar
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some Scene {
        WindowGroup {
            ZStack {
                Group {
                    if setup.welcomeCompleted || existingInstall || setup.loadFailed {
                        phoneTabs
                    } else {
                        RaydiunWelcome(continuing: setup.hasDraft, build: { showingSetup = true }) {
                            saveSetup { try setup.completeWelcome() }
                        }
                    }
                }
                .accessibilityHidden(showingIntro)
                .allowsHitTesting(!showingIntro)
                if showingIntro {
                    launchIntro
                        .zIndex(1)
                }
            }
            .tint(PhonePalette.action)
            .task {
                let hasLocalData = workoutStore.loadError != nil || !workoutStore.sessions.isEmpty || hasSavedTemplates()
                existingInstall = hasLocalData && !setup.hasDraft
                if existingInstall && !setup.welcomeCompleted && !setup.loadFailed {
                    saveSetup { try setup.completeWelcome() }
                }
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("-RaydiunSkipWelcome") {
                    existingInstall = true
                    showingIntro = false
                    return
                }
                #endif
                await playIntro()
            }
            .sheet(isPresented: $showingSetup, onDismiss: offerWalkthroughIfNeeded) {
                TrainingSetupView(store: setup) {
                    tab = .home
                    selectedDate = .now
                    walkthroughOffer = setup.walkthrough == .inactive && workoutStore.completed.isEmpty
                }
            }
            .alert("First workout", isPresented: $presentingWalkthroughOffer) {
                Button("Show me") { startWalkthrough() }
                Button("Maybe later", role: .cancel) {}
            } message: {
                Text("Follow a short walkthrough to log your first workout and find it in Workout History.")
            }
            .alert("Couldn’t save setup changes", isPresented: $setupError) {
                Button("OK", role: .cancel) {}
            }
            .onChange(of: workoutStore.active?.id, initial: true) { _, _ in observeWorkout() }
            .onChange(of: workoutStore.active?.confirmedSets.count) { _, _ in observeWorkout() }
            .onChange(of: workoutStore.completed.first?.id) { _, _ in observeWorkout() }
        }
    }

    private var phoneTabs: some View {
        TabView(selection: $tab) {
            destination(.home) {
                TodayView(selectedDate: $selectedDate, isVisible: tab == .home, store: workoutStore, setup: setup,
                          dismissWalkthrough: { saveSetup { try setup.dismissWalkthrough() } },
                          openTrainingSetup: openTrainingSetup, openWorkout: openWorkout,
                          openProfile: { showingProfile = true }, openPlan: { tab = .plan },
                          openTrain: { tab = .train }, openProgress: { tab = .progress })
                    .navigationDestination(isPresented: $showingProfile) { profile }
            }
            destination(.train) {
                WorkoutTemplatesView(setup: setup, workoutActive: workoutStore.active != nil,
                                     openWorkout: { openWorkout(nil) }) { day in
                    selectedDate = day
                    tab = .home
                }
            }
            destination(.plan) {
                ForgePlanView(selectedDate: $selectedDate, setup: setup, store: workoutStore,
                              isVisible: tab == .plan, openSetup: openTrainingSetup)
            }
            destination(.progress) {
                PhoneWorkoutProgressView(store: workoutStore) {
                    saveSetup { try setup.viewedLog() }
                }
            }
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .tint(PhonePalette.action)
        .sheet(item: $workoutRoute) { route in
            PhoneWorkoutView(store: workoutStore, preferredTemplateID: route.templateID, setup: setup) {
                saveSetup { try setup.dismissWalkthrough() }
            }
        }
        .sheet(isPresented: $showingInsights) {
            NavigationStack {
                CoachView(store: workoutStore) {
                    showingInsights = false
                    tab = .progress
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { showingInsights = false }
                    }
                }
            }
        }
    }

    private var profile: some View {
        List {
            Section("Training") {
                Button(setup.hasSplit ? "Edit weekly split" : "Training setup", systemImage: "calendar",
                       action: openTrainingSetup)
                .accessibilityIdentifier("profile.trainingSetup")
                Button("First workout walkthrough", systemImage: "figure.strengthtraining.traditional") {
                    showingProfile = false
                    startWalkthrough()
                }
                .accessibilityIdentifier("profile.walkthrough")
            }
            .listRowBackground(PhonePalette.surface)
            Section("Insights") {
                Button("On-device Coach", systemImage: "sparkles") { showingInsights = true }
            }
            Section("Privacy") {
                Label("Workout data stays on your devices", systemImage: "lock")
                    .listRowBackground(PhonePalette.surface)
            }
        }
        .raydiunScreen()
        .navigationTitle("Profile")
        .toolbar(.visible, for: .navigationBar)
    }

    private var launchIntro: some View {
        ZStack {
            LinearGradient(colors: [Color(red: 0.16, green: 0.40, blue: 0.34),
                                    Color(red: 0.04, green: 0.14, blue: 0.11)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
                .opacity(introFading ? 0 : 1)
            CoachMark(size: 110)
                .foregroundStyle(.white)
                .scaleEffect(introFading && !reduceMotion ? 1.46 : 1)
                .opacity(introFading ? 0 : 1)
        }
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func playIntro() async {
        guard showingIntro else { return }
        do {
            try await Task.sleep(for: .milliseconds(reduceMotion ? 100 : 500))
            withAnimation(.easeInOut(duration: reduceMotion ? 0.15 : 0.45)) { introFading = true }
            try await Task.sleep(for: .milliseconds(reduceMotion ? 150 : 450))
        } catch {
            // If the launch view is cancelled, reveal the destination immediately.
        }
        showingIntro = false
    }

    private func hasSavedTemplates() -> Bool {
        do { return try !WorkoutTemplateStore.local.load().isEmpty }
        catch { return true }
    }

    private func openTrainingSetup() {
        saveSetup {
            try setup.editCurrentSplit(now: .now, calendar: calendar)
            showingSetup = true
        }
    }

    private func offerWalkthroughIfNeeded() {
        guard walkthroughOffer else { return }
        walkthroughOffer = false
        presentingWalkthroughOffer = true
    }

    private func startWalkthrough() {
        saveSetup {
            try setup.startWalkthrough()
            observeWorkout()
            tab = .home
        }
    }

    private func observeWorkout() {
        saveSetup { try setup.observeWorkout(active: workoutStore.active, completed: workoutStore.completed) }
    }

    private func saveSetup(_ change: () throws -> Void) {
        do { try change() }
        catch { setupError = true }
    }

    private func destination<Content: View>(_ destination: PhoneTab, @ViewBuilder content: () -> Content) -> some View {
        NavigationStack { content() }
            .tabItem { Label(destination.label, systemImage: destination.icon) }
            .tag(destination)
    }

    private func openWorkout(_ templateID: UUID?) {
        workoutRoute = WorkoutRoute(templateID: templateID)
    }


}

private struct WorkoutRoute: Identifiable {
    let id = UUID()
    let templateID: UUID?
}

private enum PhoneTab: Hashable {
    case home, train, plan, progress

    var label: String {
        switch self {
        case .home: "Today"
        case .train: "Train"
        case .plan: "Plan"
        case .progress: "Progress"
        }
    }

    var icon: String {
        switch self {
        case .home: "house"
        case .train: "dumbbell"
        case .plan: "calendar"
        case .progress: "chart.xyaxis.line"
        }
    }
}

enum PhonePalette {
    static let canvas = adaptive(0xF0F3EF, 0x121614)
    static let glow = adaptive(0xB8DBCC, 0x204638)
    static let surface = adaptive(0xFDFEFD, 0x1C231F)
    static let line = adaptive(0xDCE4DE, 0x3C4A40)
    static let ink = adaptive(0x12231D, 0xF2F5EF)
    static let muted = adaptive(0x52625A, 0xAAB8AF)
    static let action = adaptive(0x1D493D, 0xB5E3A3)
    static let onAction = adaptive(0xFFFFFF, 0x18251A)
    static let brandMark = adaptive(0x1D493D, 0xF2F5EF)
    static let quietFill = adaptive(0xE2E9E3, 0x252D27)
    static let badge = adaptive(0xE4EFE9, 0x19382F)

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let hex = traits.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((hex >> 16) & 255) / 255,
                           green: CGFloat((hex >> 8) & 255) / 255,
                           blue: CGFloat(hex & 255) / 255, alpha: 1)
        })
    }
}

struct RaydiunPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline.weight(.semibold))
            .textCase(.uppercase)
            .tracking(1.6)
            .multilineTextAlignment(.center)
            .foregroundStyle(PhonePalette.onAction)
            .padding(.horizontal, 18)
            .padding(.vertical, 15)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(PhonePalette.action, in: Capsule())
            .contentShape(Rectangle())
            .accessibilityActivationPoint(.center)
            .shadow(color: .black.opacity(configuration.isPressed ? 0.08 : 0.18), radius: 12, y: 7)
            .opacity(isEnabled ? (configuration.isPressed ? 0.82 : 1) : 0.45)
    }
}

extension View {
    func raydiunCard(radius: CGFloat = 22) -> some View {
        background(PhonePalette.surface, in: RoundedRectangle(cornerRadius: radius))
            .clipShape(RoundedRectangle(cornerRadius: radius))
            .overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(PhonePalette.line) }
            .foregroundStyle(PhonePalette.ink)
    }

    func raydiunScreen() -> some View {
        scrollContentBackground(.hidden)
            .background(PhonePalette.canvas.ignoresSafeArea())
            .foregroundStyle(PhonePalette.ink)
            .tint(PhonePalette.action)
    }
}
