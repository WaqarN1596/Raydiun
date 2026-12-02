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
    @State private var planDetailVisible = false
    @State private var showingTrainingIntelligence = false
    @State private var reviewedWorkout: ReviewedWorkout?
    @State private var workoutLaunchError: String?
    @State private var selectedDate = Date()
    @State private var coachOrigin: String?
    @State private var workoutRoute: WorkoutRoute?
    @State private var workoutStore = PhoneWorkoutStore()
    @State private var setup = TrainingSetupStore()
    @State private var showingSetup = false
    @State private var walkthroughOffer = false
    @State private var presentingWalkthroughOffer = false
    @State private var setupError = false
    @Environment(\.calendar) private var calendar
    private let preferences = RaydiunStorage.preferences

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
                    if tab == .home { selectedDate = .now }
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
            .defaultAppStorage(preferences)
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
                        ForgeImportHistoryView(store: workoutStore, back: "Today", done: { showingImport = false })
                    }
                    .navigationDestination(isPresented: $showingAtlas) {
                        ForgeAtlasView(store: workoutStore, goBack: {
                            showingAtlas = false
                            tab = .progress
                        })
                    }
                    .navigationDestination(isPresented: $showingTrainingIntelligence) {
                        ForgeIntelligenceView(store: workoutStore, openCoach: { coachOrigin = "Training intelligence" })
                    }
                    .navigationDestination(item: $reviewedWorkout) { _ in
                        if let id = reviewedWorkout?.id,
                           let workout = workoutStore.completed.first(where: { $0.id == id }) {
                            ForgeWorkoutSummary(workout: workout, correctionStore: workoutStore) { reviewedWorkout = nil }
                        }
                    }
            }
            destination(.train) {
                WorkoutTemplatesView(setup: setup, workoutActive: workoutStore.active != nil, workouts: workoutStore,
                                     startRoutine: { startTodayWorkout($0) },
                                     openWorkout: { startTodayWorkout(nil) }, addToWorkout: addToWorkout,
                                     showDetail: { trainDetailVisible = $0 })
            }
            destination(.plan) {
                ForgePlanView(selectedDate: $selectedDate, setup: setup, store: workoutStore,
                              isVisible: tab == .plan, openSetup: openTrainingSetup,
                              startRoutine: { startTodayWorkout($0) }, showDetail: { planDetailVisible = $0 })
            }
            destination(.progress) {
                PhoneWorkoutProgressView(store: workoutStore, startWorkout: { startTodayWorkout(nil) },
                                         showDetail: { progressDetailVisible = $0 }, openCoach: { coachOrigin = "Progress" }) {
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
                        coachOrigin = tab.label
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
        .accessibilityHidden(coachOrigin != nil)
        .fullScreenCover(item: $workoutRoute) { route in
            PhoneWorkoutView(store: workoutStore, preferredTemplateID: route.templateID, setup: setup, initiallyShowingRest: route.showRest,
                             initiallyShowingAssistant: route.showAssistant) {
                saveSetup { try setup.dismissWalkthrough() }
            }
        }
        .fullScreenCover(isPresented: Binding(
            get: { coachOrigin != nil }, set: { if !$0 { coachOrigin = nil } }
        )) {
            NavigationStack {
                CoachView(store: workoutStore, setup: setup, back: coachOrigin ?? "Today",
                          close: { coachOrigin = nil }) {
                    coachOrigin = nil
                    tab = .progress
                }
            }
            .preferredColorScheme(.dark)
            .tint(PhonePalette.action)
        }
    }

    private var dockHidden: Bool {
        switch tab {
        case .home:
            showingProfile || showingImport || showingAtlas || showingTrainingIntelligence
                || showingRoutineFromToday || reviewedWorkout != nil
        case .train: trainDetailVisible
        case .plan: planDetailVisible
        case .progress: progressDetailVisible
        }
    }

    private var profile: some View {
        ForgeProfileView(store: workoutStore, setup: setup, editSetup: openTrainingSetup,
                         openCoach: { coachOrigin = "Profile" }) {
            showingProfile = false
            startWalkthrough()
        }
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

    private func addToWorkout(_ exercise: ExerciseDefinition) {
        do {
            if workoutStore.active == nil {
                let library = ExerciseLibrary()
                library.loadIfNeeded()
                try workoutStore.start(template: nil, library: library)
            }
            try workoutStore.addExercise(exercise)
            openWorkout(nil)
        } catch { workoutLaunchError = error.localizedDescription }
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

struct ForgeHeader<Trailing: View>: View {
    let title: String
    let eyebrow: String?
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let eyebrow {
                Text(eyebrow).font(ForgeType.font(12, relativeTo: .caption)).foregroundStyle(PhonePalette.muted)
            }
            HStack(alignment: .center) {
                Text(title).font(ForgeType.font(34, relativeTo: .largeTitle, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 12)
                trailing().foregroundStyle(PhonePalette.action)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

extension ForgeHeader where Trailing == EmptyView {
    init(_ title: String, eyebrow: String? = nil) {
        self.init(title: title, eyebrow: eyebrow) { EmptyView() }
    }
}

struct ForgePageHeader: View {
    let title: String
    let back: String
    var goBack: (() -> Void)? = nil
    var backIdentifier = "forge.back"
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                if let goBack { goBack() } else { dismiss() }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.left").font(.system(size: 8, weight: .semibold))
                    Text(back.uppercased()).font(ForgeType.font(12, relativeTo: .caption))
                }
                .foregroundStyle(PhonePalette.muted)
                .frame(minHeight: 44, alignment: .top)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Back to " + back)
            .accessibilityIdentifier(backIdentifier)
            .padding(.bottom, -23)
            ForgeHeader(title)
        }
    }
}

struct ForgeScroll<Content: View>: View {
    var spacing: CGFloat = 18
    @ViewBuilder var content: () -> Content

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing, content: content)
                .frame(maxWidth: 560, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 4).padding(.bottom, 16)
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(PhonePalette.ink)
        .background(PhonePalette.canvas.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
    }
}

struct ForgeSecondaryStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(ForgeType.font(16))
            .multilineTextAlignment(.center)
            .foregroundStyle(PhonePalette.ink)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(PhonePalette.quietFill, in: .rect(cornerRadius: 16))
            .opacity(configuration.isPressed ? 0.65 : 1)
    }
}

extension View {
    func forgeFooter() -> some View {
        frame(maxWidth: 560)
            .padding(.horizontal, 24).padding(.top, 8).padding(.bottom, 16)
            .frame(maxWidth: .infinity)
            .background(PhonePalette.canvas)
    }
}

private struct ForgeDock: View {
    @Binding var selection: PhoneTab
    let openForge: () -> Void
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        contents
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
    }

    @ViewBuilder private var contents: some View {
        if #available(iOS 26.0, *) {
            HStack(spacing: 8) {
                tabs.background {
                    Color.clear
                        .glassEffect(.regular.tint(PhonePalette.glow.opacity(0.32)), in: .capsule)
                        .overlay {
                            Capsule().fill(.linearGradient(
                                colors: [.white.opacity(0.12), .clear, .black.opacity(0.12)],
                                startPoint: .top, endPoint: .bottom
                            ))
                        }
                }
                assistant.glassEffect(.regular.tint(PhonePalette.glow.opacity(0.32)).interactive(), in: .circle)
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
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.label)
                .accessibilityAddTraits(selection == tab ? .isSelected : [])
                .accessibilityIdentifier("forge.tab.\(tab.label.lowercased())")
            }
        }
        .background { selectionIndicator }
        .padding(4)
        .frame(minHeight: 64)
    }

    private var selectionIndicator: some View {
        GeometryReader { geometry in
            let tabs = PhoneTab.allCases
            let index = tabs.firstIndex(of: selection) ?? 0
            let width = geometry.size.width / CGFloat(tabs.count)
            selectionLens
                .frame(width: width, height: geometry.size.height)
                .position(x: width * (CGFloat(index) + 0.5), y: geometry.size.height / 2)
                .animation(reduceMotion ? nil : .spring(response: 0.34, dampingFraction: 0.76), value: selection)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    @ViewBuilder private var selectionLens: some View {
        if #available(iOS 26.0, *), !reduceTransparency {
            Color.clear
                .glassEffect(.clear.tint(PhonePalette.glow.opacity(0.40)), in: .capsule)
                .overlay {
                    Capsule().fill(.linearGradient(
                        stops: [
                            .init(color: .black.opacity(0.48), location: 0),
                            .init(color: .clear, location: 0.23),
                            .init(color: .clear, location: 0.77),
                            .init(color: .black.opacity(0.44), location: 1)
                        ],
                        startPoint: .top, endPoint: .bottom
                    ))
                    Capsule().strokeBorder(lensReflection, lineWidth: 2).blur(radius: 1.1)
                    Capsule().strokeBorder(lensReflection, lineWidth: 0.75)
                }
                .padding(.vertical, -8)
        } else {
            Capsule().fill(PhonePalette.line)
        }
    }

    private var lensReflection: LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.72), location: 0),
                .init(color: .cyan.opacity(0.36), location: 0.27),
                .init(color: .white.opacity(0.08), location: 0.47),
                .init(color: .black.opacity(0.36), location: 0.64),
                .init(color: PhonePalette.action.opacity(0.68), location: 0.90),
                .init(color: .cyan.opacity(0.32), location: 1)
            ],
            startPoint: .topLeading, endPoint: .bottomTrailing
        )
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
