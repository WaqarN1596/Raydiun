import SwiftUI
import UIKit
import CoreText

@main
struct RaydiunApp: App {
    @State private var tab = PhoneTab.home
    @State private var showingProfile = false
    @State private var showingAtlas = false
    @State private var showingImport = false
    @State private var showingRoutineFromToday = false
    @State private var trainDetailVisible = false
    @State private var progressDetailVisible = false
    @State private var showingTrainingIntelligence = false
    @State private var reviewedWorkout: ReviewedWorkout?
    @State private var workoutLaunchError: String?
    @State private var selectedDate = Date()
    @State private var showingInsights = false
    @State private var workoutRoute: WorkoutRoute?
    @State private var workoutStore = PhoneWorkoutStore()
    @State private var setup = TrainingSetupStore()
    @State private var showingSetup = false
    @State private var walkthroughOffer = false
    @State private var presentingWalkthroughOffer = false
    @State private var setupError = false
    @Environment(\.calendar) private var calendar

    init() {
        if let url = Bundle.main.url(forResource: "InterVariable", withExtension: "ttf") {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if opensWelcomeFixture && !setup.welcomeCompleted && !setup.loadFailed {
                    RaydiunWelcome(continuing: setup.hasDraft, build: { showingSetup = true }) {
                        saveSetup { try setup.completeWelcome() }
                    }
                } else {
                    phoneTabs
                }
            }
            .preferredColorScheme(.dark)
            .tint(PhonePalette.action)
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
                TodayView(selectedDate: $selectedDate, showingPreview: $showingRoutineFromToday, isVisible: tab == .home, store: workoutStore, setup: setup,
                          dismissWalkthrough: { saveSetup { try setup.dismissWalkthrough() } },
                          openTrainingSetup: openTrainingSetup, openWorkout: startTodayWorkout,
                          openProfile: { showingProfile = true }, openPlan: { tab = .plan },
                          openTrain: { tab = .train }, openProgress: { tab = .progress },
                          openAtlas: { showingAtlas = true },
                          openRest: { workoutRoute = WorkoutRoute(templateID: nil, showRest: true) },
                          openInsights: { showingTrainingIntelligence = true },
                          reviewWorkout: { reviewedWorkout = ReviewedWorkout(id: $0) },
                          openImport: { showingImport = true })
                    .navigationDestination(isPresented: $showingProfile) { profile }
                    .navigationDestination(isPresented: $showingImport) {
                        ForgeImportHistoryView(store: workoutStore)
                    }
                    .navigationDestination(isPresented: $showingAtlas) {
                        ForgeAtlasView(store: workoutStore)
                    }
                    .navigationDestination(isPresented: $showingTrainingIntelligence) {
                        ForgeIntelligenceView(store: workoutStore, openProgress: {
                            showingTrainingIntelligence = false
                            tab = .progress
                        }, openCoach: { showingInsights = true })
                    }
                    .navigationDestination(item: $reviewedWorkout) { _ in
                        if let id = reviewedWorkout?.id,
                           let workout = workoutStore.completed.first(where: { $0.id == id }) {
                            ForgeWorkoutSummary(workout: workout) { reviewedWorkout = nil }
                        }
                    }
            }
            destination(.train) {
                WorkoutTemplatesView(setup: setup, workoutActive: workoutStore.active != nil, workouts: workoutStore,
                                     startRoutine: { startTodayWorkout($0) },
                                     openWorkout: { startTodayWorkout(nil) },
                                     showDetail: { trainDetailVisible = $0 }) { day in
                    selectedDate = day
                    tab = .home
                }
            }
            destination(.plan) {
                ForgePlanView(selectedDate: $selectedDate, setup: setup, store: workoutStore,
                              isVisible: tab == .plan, openSetup: openTrainingSetup)
            }
            destination(.progress) {
                PhoneWorkoutProgressView(store: workoutStore, startWorkout: { startTodayWorkout(nil) },
                                         showDetail: { progressDetailVisible = $0 }) {
                    saveSetup { try setup.viewedLog() }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !dockHidden {
                ForgeDock(selection: $tab) {
                    if tab == .home, workoutStore.active != nil {
                        workoutRoute = WorkoutRoute(templateID: nil, showAssistant: true)
                    } else {
                        showingInsights = true
                    }
                }
            }
        }
        .alert("Couldn’t start workout", isPresented: Binding(
            get: { workoutLaunchError != nil }, set: { if !$0 { workoutLaunchError = nil } }
        )) {
            Button("OK", role: .cancel) { workoutLaunchError = nil }
        } message: { Text(workoutLaunchError ?? "") }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .tint(PhonePalette.action)
        .fullScreenCover(item: $workoutRoute) { route in
            PhoneWorkoutView(store: workoutStore, preferredTemplateID: route.templateID, setup: setup, initiallyShowingRest: route.showRest,
                             initiallyShowingAssistant: route.showAssistant) {
                saveSetup { try setup.dismissWalkthrough() }
            }
        }
        .sheet(isPresented: $showingInsights) {
            NavigationStack {
                CoachView(store: workoutStore, setup: setup) {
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

    private var dockHidden: Bool {
        switch tab {
        case .home:
            showingProfile || showingImport || showingAtlas || showingTrainingIntelligence
                || showingRoutineFromToday || reviewedWorkout != nil
        case .train: trainDetailVisible
        case .plan: false
        case .progress: progressDetailVisible
        }
    }

    private var profile: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                ForgeScreenTitle("Your profile")
                Text("Personalize how FORGE supports your training.")
                    .font(ForgeType.font(15)).foregroundStyle(PhonePalette.muted)
                VStack(alignment: .leading, spacing: 8) {
                    Text("TRAINING DNA").font(ForgeType.font(12, weight: .semibold)).foregroundStyle(PhonePalette.action)
                    Text("Your training profile").font(ForgeType.font(20, weight: .semibold))
                    Text("Goals, equipment and learned patterns — yours to control.")
                        .font(ForgeType.font(14)).foregroundStyle(PhonePalette.muted)
                    Button("Explore profile ›", action: openTrainingSetup)
                        .font(ForgeType.font(14, weight: .semibold)).foregroundStyle(PhonePalette.action)
                        .accessibilityIdentifier("profile.trainingSetup")
                }
                .frame(maxWidth: .infinity, alignment: .leading).padding(16)
                .background(PhonePalette.surface, in: .rect(cornerRadius: 16))
                .padding(.top, 14)
                NavigationLink {
                    ForgeRivalsPreview()
                } label: {
                    ForgeWorkoutRow(title: "FORGE Rivals", detail: "Friends, challenges and shared training")
                }.buttonStyle(.plain)
                Button(action: openTrainingSetup) {
                    ForgeWorkoutRow(title: "Training goals", detail: "Strength, consistency and priorities")
                }.buttonStyle(.plain)
                profilePreview("Gym profiles", "Equipment and preferred increments")
                profilePreview("Notifications", "Training reminders and social updates")
                NavigationLink {
                    profileSettings
                } label: {
                    ForgeWorkoutRow(title: "Settings & privacy", detail: "Existing app and device settings")
                }.buttonStyle(.plain)
            }.padding(.horizontal, 24)
        }
        .background(PhonePalette.canvas.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            Button("Ask FORGE") { showingInsights = true }
                .buttonStyle(ForgeActionStyle()).padding(.horizontal, 24).padding(.bottom, 12)
                .background(PhonePalette.canvas)
        }
    }

    private func profilePreview(_ title: String, _ detail: String) -> some View {
        NavigationLink {
            ContentUnavailableView(title, systemImage: "eye", description: Text("V4 preview · \(detail)"))
                .navigationTitle(title)
        } label: { ForgeWorkoutRow(title: title, detail: detail) }
            .buttonStyle(.plain)
    }

    private var profileSettings: some View {
        List {
            Section("Training") {
                Button(setup.hasSplit ? "Edit weekly split" : "Training setup", systemImage: "calendar",
                       action: openTrainingSetup)
                Button("First workout walkthrough", systemImage: "figure.strengthtraining.traditional") {
                    showingProfile = false
                    startWalkthrough()
                }
                .accessibilityIdentifier("profile.walkthrough")
            }
            Section("Privacy") {
                Label("Workout data stays on your devices", systemImage: "lock")
            }
        }
        .raydiunScreen()
        .navigationTitle("Settings & privacy")
    }

    private var opensWelcomeFixture: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("-RaydiunShowWelcome")
        #else
        false
        #endif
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
        NavigationStack { content().toolbar(.hidden, for: .tabBar) }
            .tabItem { Label(destination.label, image: destination.icon) }
            .tag(destination)
    }

    private func startTodayWorkout(_ templateID: UUID?) {
        do {
            if workoutStore.active == nil {
                let template: WorkoutTemplate?
                if let templateID {
                    guard let saved = try WorkoutTemplateStore.local.load().first(where: { $0.id == templateID }) else {
                        throw CocoaError(.fileNoSuchFile)
                    }
                    template = saved
                } else {
                    template = nil
                }
                let library = ExerciseLibrary()
                library.loadIfNeeded()
                try workoutStore.start(template: template, library: library)
            }
            openWorkout(templateID)
        } catch {
            workoutLaunchError = error.localizedDescription
        }
    }

    private func openWorkout(_ templateID: UUID?) {
        workoutRoute = WorkoutRoute(templateID: templateID)
    }


}

private struct WorkoutRoute: Identifiable {
    let id = UUID()
    let templateID: UUID?
    var showRest = false
    var showAssistant = false
}

private struct ReviewedWorkout: Hashable { let id: UUID }

private enum PhoneTab: CaseIterable, Hashable {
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
        case .home: "ForgeToday"
        case .train: "ForgeTrain"
        case .plan: "ForgePlan"
        case .progress: "ForgeProgress"
        }
    }
}

enum PhonePalette {
    static let canvas = adaptive(0xF0F3EF, 0x111513)
    static let glow = adaptive(0xB8DBCC, 0x204638)
    static let surface = adaptive(0xFDFEFD, 0x1B211E)
    static let line = adaptive(0xDCE4DE, 0x3C4A40)
    static let ink = adaptive(0x12231D, 0xF2F5EF)
    static let muted = adaptive(0x52625A, 0xACBAAF)
    static let action = adaptive(0x1D493D, 0xB8E7A6)
    static let onAction = adaptive(0xFFFFFF, 0x142419)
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

enum ForgeType {
    static func font(_ size: CGFloat, relativeTo style: Font.TextStyle = .body,
                     weight: Font.Weight = .regular) -> Font {
        .custom("InterVariable", size: size, relativeTo: style).weight(weight)
    }
}

struct ForgeActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(ForgeType.font(17))
            .foregroundStyle(PhonePalette.onAction)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(PhonePalette.action, in: .rect(cornerRadius: 16))
            .opacity(configuration.isPressed || !enabled ? 0.65 : 1)
    }
}

private struct ForgeDock: View {
    @Binding var selection: PhoneTab
    let openForge: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        contents
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
    }

    @ViewBuilder private var contents: some View {
        if #available(iOS 26.0, *) {
            GlassEffectContainer(spacing: 8) {
                HStack(spacing: 8) {
                    tabs.glassEffect(.regular.tint(PhonePalette.quietFill.opacity(0.68)), in: .capsule)
                    assistant.glassEffect(.regular.tint(PhonePalette.quietFill.opacity(0.68)).interactive(), in: .circle)
                }
            }
        } else {
            HStack(spacing: 8) {
                tabs.background(.regularMaterial, in: .capsule)
                    .overlay { Capsule().strokeBorder(PhonePalette.line).allowsHitTesting(false) }
                assistant.background(.regularMaterial, in: .circle)
                    .overlay { Circle().strokeBorder(PhonePalette.line).allowsHitTesting(false) }
            }
        }
    }

    private var tabs: some View {
        HStack(spacing: 0) {
            ForEach(PhoneTab.allCases, id: \.self) { tab in
                Button {
                    selection = tab
                } label: {
                    VStack(spacing: 4) {
                        Image(tab.icon).frame(width: 24, height: 24)
                        if !textSize.isAccessibilitySize {
                            Text(tab.label).font(ForgeType.font(12, relativeTo: .caption))
                                .lineLimit(1)
                                .minimumScaleFactor(0.65)
                        }
                    }
                    .foregroundStyle(selection == tab ? PhonePalette.action : PhonePalette.muted)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .background {
                        if selection == tab {
                            Capsule().fill(PhonePalette.line)
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
                .accessibilityIdentifier("forge.tab.\(tab.label.lowercased())")
            }
        }
        .padding(4)
        .frame(minHeight: 64)
    }

    private var assistant: some View {
        Button(action: openForge) {
            Image("ForgeMark")
                .frame(width: 30, height: 30)
                .foregroundStyle(PhonePalette.action)
                .frame(width: 64, height: 64)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask Forge")
        .accessibilityIdentifier("forge.assistant")
    }
}
