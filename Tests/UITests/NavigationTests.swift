import XCTest

final class NavigationTests: XCTestCase {
    @MainActor
    func testPhoneTabsShowTheirDestinations() {
        let app = isolatedApp()
        app.launch()

        let destinations = [
            ("today", "Your first session."),
            ("train", "No templates"),
            ("plan", "This week"),
            ("progress", "Your progress starts here.")
        ]
        XCTAssertTrue(app.buttons["forge.tab.today"].waitForExistence(timeout: 8))
        for (tab, content) in destinations {
            app.buttons["forge.tab." + tab].tap()
            XCTAssertTrue(app.descendants(matching: .any)[content].firstMatch.waitForExistence(timeout: 5),
                          "Missing content for \(tab)")
            capture(app, name: "\(tab)-empty")
        }
        app.buttons["forge.tab.today"].tap()
        app.buttons["today.profile"].tap()
        XCTAssertTrue(app.staticTexts["Your profile"].waitForExistence(timeout: 5))
        capture(app, name: "profile")
    }

    @MainActor
    func testTodayLinksToImportProfileCoachAndEmptyProgress() {
        let app = isolatedApp()
        app.launch()

        app.buttons["Import past workouts"].tap()
        XCTAssertTrue(app.buttons["import.chooseFile"].waitForExistence(timeout: 5))
        capture(app, name: "import-workouts")
        app.buttons["forge.back"].tap()
        XCTAssertTrue(app.buttons["today.workout"].waitForExistence(timeout: 5))

        let insight = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "How it works")).firstMatch
        for _ in 0..<3 where !insight.isHittable { app.swipeUp() }
        insight.tap()
        XCTAssertTrue(app.staticTexts["Your progress starts here."].waitForExistence(timeout: 5))
        app.buttons["forge.tab.today"].tap()
        app.buttons["today.profile"].tap()
        XCTAssertTrue(app.staticTexts["Your profile"].waitForExistence(timeout: 5))

        app.buttons["profile.trainingSetup"].tap()
        XCTAssertTrue(app.staticTexts["Training DNA"].waitForExistence(timeout: 5))
        capture(app, name: "training-dna")
        app.buttons["forge.back"].tap()
        app.buttons["Ask FORGE"].tap()
        XCTAssertTrue(app.staticTexts["Ask FORGE"].waitForExistence(timeout: 5))
        capture(app, name: "ask-forge")
        let coachBack = app.buttons["coach.back"]
        XCTAssertTrue(coachBack.isHittable)
        coachBack.tap()
        XCTAssertTrue(app.staticTexts["Your profile"].waitForExistence(timeout: 5))
        app.buttons["forge.back"].tap()

        app.buttons["forge.tab.train"].tap()
        app.buttons["train.import"].tap()
        XCTAssertTrue(app.staticTexts["Import anything"].waitForExistence(timeout: 5))
        capture(app, name: "import-anything")
        app.buttons["import.history"].tap()
        XCTAssertTrue(app.buttons["import.chooseFile"].waitForExistence(timeout: 5))
        app.buttons["forge.back"].tap()
        XCTAssertTrue(app.staticTexts["Import anything"].waitForExistence(timeout: 5))
        app.buttons["forge.back"].tap()
        XCTAssertTrue(app.buttons["train.workout"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testImportMatchesAndSkipsDuplicate() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["RAYDIUN_IMPORT_FIXTURE"] == "1",
                          "Stage Forge route fixture.csv in the simulator’s local Files storage.")
        let app = isolatedApp()
        app.launch()
        app.buttons["Import past workouts"].tap()

        selectImportFixture(in: app)
        XCTAssertTrue(app.staticTexts["Review import"].waitForExistence(timeout: 8))
        capture(app, name: "import-preview")
        app.buttons["Review unresolved exercises"].tap()
        XCTAssertTrue(app.staticTexts["Resolve import"].waitForExistence(timeout: 5))
        capture(app, name: "import-matching")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Gym bench")).firstMatch.tap()
        app.buttons["Bench Press"].tap()
        app.buttons["Confirm matches"].tap()
        XCTAssertTrue(app.staticTexts["Ready to import"].waitForExistence(timeout: 5))
        capture(app, name: "import-confirmation")
        app.buttons["Import 3 workouts"].tap()
        XCTAssertTrue(app.staticTexts["History imported"].waitForExistence(timeout: 5))
        capture(app, name: "import-complete")
        app.buttons["View workout history"].tap()
        XCTAssertTrue(app.buttons["history.workout"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["forge.back"].tap()
        app.buttons["forge.back"].tap()
        selectImportFixture(in: app)
        XCTAssertTrue(app.staticTexts["3 duplicate workouts will be skipped."].waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["Continue to confirmation"].isEnabled)
        app.buttons["forge.back"].tap()
        app.buttons["forge.back"].tap()
        app.buttons["forge.tab.progress"].tap()
        app.buttons["All time"].tap()
        let strength = app.buttons["progress.strength"]
        XCTAssertTrue(strength.waitForExistence(timeout: 5))
        capture(app, name: "progress-weighted")
        strength.tap()
        XCTAssertTrue(app.staticTexts["Recorded milestones"].waitForExistence(timeout: 5))
        capture(app, name: "strength-progression")
    }

    @MainActor
    private func selectImportFixture(in app: XCUIApplication) {
        app.buttons["import.chooseFile"].tap()
        let fixture = app.cells["Forge route fixture, csv"]
        XCTAssertTrue(fixture.waitForExistence(timeout: 20), "Open the staged CSV in Files once to populate Recents.")
        // The picker opens a grid item from its file icon on iOS 26.
        fixture.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.24)).tap()
    }

    @MainActor
    func testCoachReopensWeeklyReport() {
        let app = isolatedApp()
        app.launch()
        app.buttons["forge.assistant"].tap()
        app.buttons["New chat"].tap()
        app.buttons["Show my weekly report"].tap()
        XCTAssertTrue(app.staticTexts["You"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        app.buttons["forge.assistant"].tap()
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", "coach.chat.")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["You"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testTemplateCRUDPersistsAcrossRelaunch() {
        let app = isolatedApp()
        launchTemplates(in: app)
        XCTAssertTrue(app.staticTexts["No templates"].waitForExistence(timeout: 5))

        app.buttons["templates.empty.add"].tap()
        XCTAssertFalse(app.buttons["Save"].isEnabled)
        app.textFields["template.name"].tap()
        app.textFields["template.name"].typeText("Push Day")
        app.buttons["template.exercise.add"].tap()
        app.buttons["Shoulder Press"].tap()
        app.buttons["Save"].tap()

        app.terminate()
        launchTemplates(in: app)
        let original = app.staticTexts["Push Day"]
        XCTAssertTrue(original.waitForExistence(timeout: 5))
        capture(app, name: "train-with-routine")
        original.tap()
        app.buttons["Edit routine"].tap()
        XCTAssertTrue(app.staticTexts["Shoulder Press"].exists)
        app.textFields["template.name"].tap()
        app.textFields["template.name"].typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: "Push Day".count) + "Upper Body")
        app.buttons["Save"].tap()

        app.terminate()
        launchTemplates(in: app)
        let updated = app.staticTexts["Upper Body"]
        XCTAssertTrue(updated.waitForExistence(timeout: 5))
        app.buttons["train.routines"].tap()
        app.staticTexts["Upper Body"].swipeLeft()
        app.buttons["Delete"].tap()
        app.buttons["Delete Template"].tap()

        app.terminate()
        launchTemplates(in: app)
        XCTAssertTrue(app.staticTexts["No templates"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testPlannedWorkoutSurvivesRelaunch() {
        let app = isolatedApp()
        launchTemplates(in: app)
        app.buttons["templates.empty.add"].tap()
        app.textFields["template.name"].tap()
        app.textFields["template.name"].typeText("Full Body A")
        app.buttons["template.exercise.add"].tap()
        app.buttons["Shoulder Press"].tap()
        app.buttons["Save"].tap()

        app.buttons["forge.tab.plan"].tap()
        let day = app.buttons["plan.day.today"]
        XCTAssertTrue(day.waitForExistence(timeout: 5))
        if !day.isHittable { app.swipeUp() }
        day.tap()
        app.buttons["Full Body A"].tap()
        capture(app, name: "plan-with-routine")
        day.tap()
        XCTAssertTrue(app.staticTexts["Shoulder Press"].waitForExistence(timeout: 5))
        capture(app, name: "plan-routine-preview")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["Full Body A"].waitForExistence(timeout: 5))
        app.buttons["Preview session"].tap()
        XCTAssertTrue(app.staticTexts["Shoulder Press"].waitForExistence(timeout: 5))
        app.buttons["forge.back"].tap()
        let start = app.buttons["today.workout"]
        start.tap()
        XCTAssertTrue(app.staticTexts["Manual tracking"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Shoulder Press"].exists)
        app.buttons["workout.close"].tap()
        XCTAssertTrue(app.staticTexts["SESSION IN PROGRESS"].waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.staticTexts["Shoulder Press"].waitForExistence(timeout: 5))

    }

    @MainActor
    func testCancelDiscardsNewTemplate() {
        let app = isolatedApp()
        launchTemplates(in: app)
        let add = app.buttons["templates.empty.add"]
        XCTAssertTrue(add.waitForExistence(timeout: 5))
        add.tap()
        app.textFields["template.name"].tap()
        app.textFields["template.name"].typeText("Discard this draft")
        app.buttons["Cancel"].tap()
        XCTAssertTrue(app.staticTexts["No templates"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testCustomExerciseValidationAndRenameUpdateSavedTemplate() {
        let app = isolatedApp()
        launchTemplates(in: app)
        app.buttons["exercise.library"].tap()
        app.buttons["exercise.library.add"].tap()

        let name = app.textFields["exercise.custom.name"]
        let save = app.buttons["exercise.custom.save"]
        let validation = app.staticTexts["exercise.custom.validation"]
        save.tap()
        XCTAssertEqual(validation.label, "Enter an exercise name.")
        name.tap()
        name.typeText(" squat ")
        save.tap()
        XCTAssertEqual(validation.label, "An exercise with this name already exists.")

        replaceText(in: name, old: " squat ", new: "Step Up")
        save.tap()
        app.buttons["forge.back"].tap()
        app.buttons["templates.empty.add"].tap()
        app.textFields["template.name"].tap()
        app.textFields["template.name"].typeText("Leg Day")
        app.buttons["template.exercise.add"].tap()
        app.buttons["Step Up"].tap()
        app.buttons["Save"].tap()

        app.terminate()
        launchTemplates(in: app)
        app.buttons["exercise.library"].tap()
        let custom = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Step Up")).firstMatch
        XCTAssertTrue(custom.waitForExistence(timeout: 5))
        custom.tap()
        replaceText(in: name, old: "Step Up", new: "STEP UP")
        save.tap()
        XCTAssertTrue(app.staticTexts["Exercises"].exists)

        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "STEP UP")).firstMatch.tap()
        replaceText(in: name, old: "STEP UP", new: "Box Step Up")
        save.tap()
        app.buttons["forge.back"].tap()

        app.terminate()
        launchTemplates(in: app)
        app.staticTexts["Leg Day"].tap()
        app.buttons["Edit routine"].tap()
        XCTAssertTrue(app.staticTexts["Box Step Up"].exists)
    }

    @MainActor
    func testBlankWorkoutAppearsInLogAndWeeklyProgressAfterRelaunch() {
        let app = isolatedApp()
        app.launch()
        let start = app.buttons["today.workout"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.staticTexts["New workout"].waitForExistence(timeout: 5))
        app.buttons["workout.addExercise"].tap()
        let search = app.textFields["Search exercises"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("Squat")
        app.staticTexts["Squat"].firstMatch.tap()
        app.buttons["workout.addSet"].tap()
        let reps = app.textFields["Reps"]
        XCTAssertTrue(reps.waitForExistence(timeout: 5))
        reps.tap()
        reps.typeText("8")
        app.buttons["Save"].tap()
        XCTAssertTrue(app.buttons["Set 1: 8 reps"].waitForExistence(timeout: 5))
        app.terminate()
        app.launch()
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        XCTAssertTrue(app.buttons["Set 1: 8 reps"].waitForExistence(timeout: 5))
        let finish = app.buttons["workout.finish"]
        for _ in 0..<3 where !finish.isHittable { app.swipeUp() }
        finish.tap()
        app.buttons["Save workout"].tap()
        XCTAssertTrue(app.staticTexts["Session complete"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        app.buttons["forge.tab.progress"].tap()
        let history = app.buttons["progress.history"]
        for _ in 0..<3 where !history.isHittable { app.swipeUp() }
        capture(app, name: "progress-with-record")
        history.tap()
        let record = app.buttons["history.workout"].firstMatch
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        capture(app, name: "workout-history")
        record.tap()
        let fullLog = app.buttons["summary.fullLog"]
        for _ in 0..<3 where !fullLog.isHittable { app.swipeUp() }
        fullLog.tap()
        let savedSet = app.buttons["history.editSet"].firstMatch
        XCTAssertTrue(savedSet.waitForExistence(timeout: 5))
        XCTAssertTrue((savedSet.value as? String)?.contains("8 reps") == true)
        savedSet.tap()
        replaceText(in: app.textFields["Reps"], old: "8", new: "9")
        app.buttons["Save"].tap()
        XCTAssertTrue(savedSet.waitForExistence(timeout: 5))
        XCTAssertTrue((savedSet.value as? String)?.contains("9 reps") == true)
        app.navigationBars["Workout Summary"].buttons.firstMatch.tap()
        app.buttons["Done"].tap()
        app.buttons["forge.back"].tap()
        let repsTotal = app.descendants(matching: .any)["progress.totalReps"].firstMatch
        for _ in 0..<3 where !repsTotal.isHittable { app.swipeUp() }
        XCTAssertTrue(repsTotal.waitForExistence(timeout: 5))
        XCTAssertTrue(repsTotal.label.contains("9") || (repsTotal.value as? String)?.contains("9") == true)
        let atlas = app.buttons["progress.atlas"]
        for _ in 0..<3 where !atlas.isHittable { app.swipeDown() }
        atlas.tap()
        XCTAssertTrue(app.staticTexts["Muscle Atlas"].waitForExistence(timeout: 5))
        capture(app, name: "muscle-atlas")
        app.buttons["View all muscle groups"].tap()
        XCTAssertTrue(app.staticTexts["Muscle groups"].waitForExistence(timeout: 5))
        capture(app, name: "muscle-groups")
        app.buttons["forge.back"].tap()
        app.buttons["forge.back"].tap()
        XCTAssertTrue(app.buttons["forge.tab.today"].waitForExistence(timeout: 5))
        app.buttons["forge.tab.today"].tap()
        let intelligence = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "View all insights")).firstMatch
        for _ in 0..<3 where !intelligence.isHittable { app.swipeUp() }
        intelligence.tap()
        XCTAssertTrue(app.staticTexts["Training intelligence"].waitForExistence(timeout: 5))
        capture(app, name: "training-intelligence")
        app.buttons["intelligence.all"].tap()
        XCTAssertTrue(app.staticTexts["All insights"].waitForExistence(timeout: 5))


        app.terminate()
        app.launch()
        app.buttons["forge.tab.progress"].tap()
        for _ in 0..<3 where !history.isHittable { app.swipeUp() }
        history.tap()
        XCTAssertTrue(record.waitForExistence(timeout: 5))
        record.tap()
        for _ in 0..<3 where !fullLog.isHittable { app.swipeUp() }
        fullLog.tap()
        XCTAssertTrue(savedSet.waitForExistence(timeout: 5))
        XCTAssertTrue((savedSet.value as? String)?.contains("9 reps") == true)

    }

    @MainActor
    func testWelcomeResumesDraftAndSavesRecurringSplit() {
        let app = isolatedApp(skipWelcome: false)
        app.launch()
        XCTAssertTrue(app.buttons["welcome.build"].waitForExistence(timeout: 8))
        app.buttons["welcome.build"].tap()
        let preview = app.buttons["setup.preview"]
        if !preview.isHittable { app.swipeUp() }
        preview.tap()
        XCTAssertTrue(app.navigationBars["Your weekly split"].waitForExistence(timeout: 5))
        app.buttons.matching(identifier: "setup.editRoutine").firstMatch.tap()
        let name = app.textFields["template.name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        let oldName = name.value as? String ?? ""
        name.typeText("X")
        let newName = name.value as? String ?? ""
        XCTAssertNotEqual(newName, oldName)
        let editedRoutine = app.buttons.matching(NSPredicate(format: "label == %@", "Edit " + newName)).firstMatch
        app.buttons["Save"].tap()
        XCTAssertTrue(editedRoutine.waitForExistence(timeout: 5))

        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["welcome.build"].waitForExistence(timeout: 8))
        app.buttons["welcome.build"].tap()
        XCTAssertTrue(editedRoutine.waitForExistence(timeout: 5))
        let save = app.buttons["setup.save"]
        for _ in 0..<4 where !save.isHittable { app.swipeUp() }
        save.tap()
        XCTAssertTrue(app.alerts["First workout"].waitForExistence(timeout: 5))
        app.alerts["First workout"].buttons["Maybe later"].tap()
        app.buttons["today.profile"].tap()
        XCTAssertTrue(app.buttons["profile.trainingSetup"].waitForExistence(timeout: 5))
        app.buttons["profile.trainingSetup"].tap()
        let schedule = app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Training schedule")).firstMatch
        XCTAssertTrue(schedule.waitForExistence(timeout: 5))
        schedule.tap()
        XCTAssertTrue(editedRoutine.waitForExistence(timeout: 5))
    }

    @MainActor
    private func replaceText(in field: XCUIElement, old: String, new: String) {
        field.tap()
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: old.count) + new)
    }

    @MainActor
    private func capture(_ app: XCUIApplication, name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    @MainActor
    private func isolatedApp(skipWelcome: Bool = true) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchEnvironment["RAYDIUN_UI_TEST_STORE"] = UUID().uuidString
        if !skipWelcome { app.launchArguments.append("-RaydiunShowWelcome") }
        return app
    }

    @MainActor
    private func launchTemplates(in app: XCUIApplication) {
        app.launch()
        app.buttons["forge.tab.train"].tap()
    }
}
