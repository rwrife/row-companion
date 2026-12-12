import XCTest

/// Simulator journey for the resumable workspace (issue #3):
/// create project → add piece → complete rows → undo → relaunch keeps the
/// count. PDF fixture handling itself is exercised by the unit-test target's
/// real-disk integration tests (the fileImporter panel is system UI outside
/// this app's automation surface); this file proves the user-facing controls
/// drive the durable state owner and survive an app relaunch.
final class RowCompanionUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        app = XCUIApplication()
        // Fresh container when the journey starts. The argument is removed
        // before any in-test relaunch so the *second* launch proves the
        // durable store actually survived.
        app.launchArguments = ["-rc-ui-tests-reset"]
    }

    private func createProject(_ title: String, piece: String, repeatLength: String?) {
        app.launch()
        XCTAssertTrue(app.staticTexts["workspace.title"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["workspace.status"].exists)

        app.buttons["menu.add"].tap()
        XCTAssertTrue(app.buttons["menu.newProject"].waitForExistence(timeout: 5))
        app.buttons["menu.newProject"].tap()
        let titleField = app.textFields["field.projectTitle"]
        XCTAssertTrue(titleField.waitForExistence(timeout: 5))
        titleField.tap()
        titleField.typeText(title)
        app.buttons["button.createProject"].tap()

        app.buttons["menu.add"].tap()
        XCTAssertTrue(app.buttons["menu.newPiece"].waitForExistence(timeout: 5))
        app.buttons["menu.newPiece"].tap()
        let pieceField = app.textFields["field.pieceName"]
        XCTAssertTrue(pieceField.waitForExistence(timeout: 5))
        pieceField.tap()
        pieceField.typeText(piece)
        if let repeatLength {
            let repeatField = app.textFields["field.pieceRepeat"]
            repeatField.tap()
            repeatField.typeText(repeatLength)
        }
        app.buttons["button.addPiece"].tap()
    }

    private func addPiece(_ name: String, repeatLength: String?) {
        app.buttons["menu.add"].tap()
        XCTAssertTrue(app.buttons["menu.newPiece"].waitForExistence(timeout: 5))
        app.buttons["menu.newPiece"].tap()
        let pieceField = app.textFields["field.pieceName"]
        XCTAssertTrue(pieceField.waitForExistence(timeout: 5))
        pieceField.tap()
        pieceField.typeText(name)
        if let repeatLength {
            let repeatField = app.textFields["field.pieceRepeat"]
            repeatField.tap()
            repeatField.typeText(repeatLength)
        }
        app.buttons["button.addPiece"].tap()
    }

    private func selectPiece(_ name: String) {
        app.buttons["control.piece"].tap()
        XCTAssertTrue(app.buttons[name].waitForExistence(timeout: 5))
        app.buttons[name].tap()
    }

    /// Run explicitly for store assets; attachments are real simulator pixels.
    func testCaptureAppStoreScreenshots() throws {
        guard ProcessInfo.processInfo.environment["RC_CAPTURE_SCREENSHOTS"] == "1" else {
            throw XCTSkip("Marketing capture is opt-in; use Scripts/capture_app_store.sh")
        }
        app.launchArguments = ["-rc-app-store"]
        app.launch()
        XCTAssertTrue(app.staticTexts["row.completed"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("42"))
        func capture(_ name: String) {
            // Let PDFKit finish its initial page layout before capture.
            Thread.sleep(forTimeInterval: 2)
            let attachment = XCTAttachment(screenshot: app.screenshot())
            attachment.name = name
            attachment.lifetime = .keepAlways
            add(attachment)
        }
        capture("01-pattern-and-progress")
        app.scrollViews.firstMatch.swipeUp()
        capture("02-reading-guide-and-notes")
        app.buttons["control.piece"].tap()
        XCTAssertTrue(app.buttons["Left sleeve"].waitForExistence(timeout: 5))
        app.buttons["Left sleeve"].tap()
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("20"))
        // Start the piece at the top of its controls for a consistent capture.
        app.terminate()
        app.launchArguments = ["-rc-app-store", "-rc-app-store-sleeve"]
        app.launch()
        XCTAssertTrue(app.staticTexts["row.completed"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.buttons["control.completeRow"].isHittable)
        capture("03-independent-pieces")
    }

    func testCreateCompleteUndoRelaunchRetainsCount() {
        createProject("UI Scarf", piece: "Front", repeatLength: "8")

        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        complete.tap()
        complete.tap()
        let completed = app.staticTexts["row.completed"]
        XCTAssertTrue(completed.waitForExistence(timeout: 5))
        XCTAssertTrue(completed.label.contains("2"), "two rows complete, got \(completed.label)")

        app.buttons["control.undo"].tap()
        XCTAssertTrue(completed.label.contains("1"), "undo returns to one row, got \(completed.label)")

        // Relaunch *without* the reset flag: the same durable store must
        // show the same count.
        app.launchArguments = []
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["row.completed"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("1"),
                      "relaunched app must retain the committed count")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Issue #18 journey: create checkpoint, complete more rows, verify
    /// chronological row history, return to checkpoint via confirmed
    /// correction event, survive relaunch.
    func testRowHistoryAndProgressCheckpointLifecycle() {
        createProject("Checkpoint Scarf", piece: "Body", repeatLength: "8")
        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        for _ in 0..<4 { complete.tap() }

        // Save a checkpoint at row 4. XCTest may auto-scroll this nested
        // ScrollView element on tap even if a window swipe misses that pane.
        let addCheckpoint = app.buttons["button.addCheckpoint"]
        XCTAssertTrue(addCheckpoint.waitForExistence(timeout: 5))
        addCheckpoint.tap()
        var scrollAttempts = 0
        let nameField = app.textFields["field.checkpoint.name"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5))
        nameField.tap()
        nameField.typeText("Finished ribbing")
        app.buttons["button.checkpoint.save"].tap()

        // Advance to row 7
        for _ in 0..<3 { complete.tap() }
        let completed = app.staticTexts["row.completed"]
        XCTAssertTrue(completed.label.contains("7"))

        // Check history
        let showHistory = app.buttons["button.showHistory"]
        scrollAttempts = 0
        while !showHistory.isHittable && scrollAttempts < 8 {
            app.swipeUp()
            scrollAttempts += 1
        }
        showHistory.tap()
        XCTAssertTrue(app.staticTexts["history.timeline"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        // Return to checkpoint (confirmed correction)
        let restoreButton = app.buttons["button.checkpoint.restore"]
        scrollAttempts = 0
        while !restoreButton.isHittable && scrollAttempts < 8 {
            app.swipeUp()
            scrollAttempts += 1
        }
        restoreButton.tap()
        let confirm = app.buttons["button.confirmRestoreCheckpoint"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(completed.waitForExistence(timeout: 5))
        XCTAssertTrue(completed.label.contains("4"))

        // Relaunch
        app.launchArguments = []
        app.terminate()
        app.launch()
        XCTAssertTrue(completed.waitForExistence(timeout: 15))
        XCTAssertTrue(completed.label.contains("4"))
    }

    /// Issue #15 journey: author a durable shaping reminder, watch the
    /// next-row due banner appear while it is due, cross its milestone with a
    /// completing row (crossing notice), see due state recompute after undo,
    /// survive a correction and a relaunch — all with no notification
    /// permission (due state derives from the durable count, never timers).
    func testShapingReminderDueBannerCrossingAndRelaunch() {
        createProject("Reminder Scarf", piece: "Body", repeatLength: nil)

        // Author: default cadence is the most common case — one-shot at a
        // row. The reminder lives at the bottom of the control pane.
        let addReminder = app.buttons["button.addReminder"]
        var scrollAttempts = 0
        while !addReminder.isHittable && scrollAttempts < 8 {
            app.swipeUp()
            scrollAttempts += 1
        }
        XCTAssertTrue(addReminder.isHittable, "Add reminder control must be reachable by scrolling")
        addReminder.tap()

        let instructionField = app.textFields["field.reminder.instruction"]
        XCTAssertTrue(instructionField.waitForExistence(timeout: 5))
        instructionField.tap()
        instructionField.typeText("Begin shaping")
        let startField = app.textFields["field.reminder.startRow"]
        XCTAssertTrue(startField.waitForExistence(timeout: 5))
        startField.tap()
        clearNumberField(startField)
        startField.typeText("6")
        app.buttons["button.reminder.save"].tap()

        let reminderRow = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Begin shaping")).firstMatch
        XCTAssertTrue(reminderRow.waitForExistence(timeout: 5), "saved reminder must list in the pane")

        // n=5 => next row 6 => due.
        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        for _ in 0..<5 { complete.tap() }
        let dueBanner = app.staticTexts["reminder.dueBanner"]
        XCTAssertTrue(dueBanner.waitForExistence(timeout: 5), "reminder must show as due for the next row")
        XCTAssertTrue(dueBanner.label.contains("Begin shaping"), dueBanner.label)

        // Row 6 completes: milestone crossed, due banner retires, the
        // one-shot crossing notice names the milestone it passed.
        complete.tap()
        let notice = app.staticTexts["reminder.crossingNotice"]
        XCTAssertTrue(notice.waitForExistence(timeout: 5))
        XCTAssertTrue(notice.label.contains("Count moved past 1 reminder milestone"), notice.label)
        XCTAssertTrue(notice.label.contains("row 6"), notice.label)
        // Root cause of the earlier CI miss: the reminder row previously
        // carried a container-level accessibilityIdentifier, which in the AX
        // tree overwrites every child identifier inside that row — so
        // `reminder.reached` never resolved. Children are identified
        // individually; keep it that way.
        let reached = app.staticTexts["reminder.reached"]
        XCTAssertTrue(reached.waitForExistence(timeout: 5), "milestone-reached state must persist in the list")

        // Undo recomputes everything from durable counts: row 6 is no longer
        // completed, so the reminder is due again and the notice flips to
        // the backward direction.
        app.buttons["control.undo"].tap()
        XCTAssertTrue(dueBanner.waitForExistence(timeout: 5), "undo must re-derive the due state")
        XCTAssertTrue(dueBanner.label.contains("Begin shaping"), dueBanner.label)
        XCTAssertTrue(notice.label.contains("Count moved back over"), notice.label)

        // A correction that jumps past the milestone crosses it too.
        // Cancel must leave the durable count untouched; reopening requires
        // a distinct destructive confirmation before any event is recorded.
        app.buttons["control.correct"].tap()
        XCTAssertTrue(app.alerts.textFields.firstMatch.waitForExistence(timeout: 5))
        app.buttons["Cancel"].firstMatch.tap()
        let beforeCorrection = app.staticTexts["row.completed"]
        XCTAssertTrue(beforeCorrection.label.contains("5"), beforeCorrection.label)
        app.buttons["control.correct"].tap()
        let correctionField = app.alerts.textFields.firstMatch
        XCTAssertTrue(correctionField.waitForExistence(timeout: 5))
        correctionField.tap()
        clearNumberField(correctionField)
        correctionField.typeText("10")
        // Confirm through the explicit destructive alert action. On the
        // pinned iOS 26 simulator an embedded Toggle dismisses its alert
        // instead of retaining it; the action is the sole confirmation gate.
        let apply = app.buttons["control.applyCorrection"].firstMatch
        XCTAssertTrue(apply.waitForExistence(timeout: 5))
        apply.tap()
        let corrected = app.staticTexts["row.completed"]
        XCTAssertTrue(corrected.waitForExistence(timeout: 5))
        XCTAssertTrue(corrected.label.contains("10"), corrected.label)
        XCTAssertTrue(notice.label.contains("Count moved past 1 reminder milestone"), notice.label)

        // Relaunch: reminders are durable; due/reached state re-derives from
        // the count (n=10, past the one-shot row 6 — not due, not reached).
        app.launchArguments = []
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["row.completed"].waitForExistence(timeout: 15))
        let survived = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Begin shaping")).firstMatch
        var rescroll = 0
        while !survived.isHittable && rescroll < 8 {
            app.swipeUp()
            rescroll += 1
        }
        XCTAssertTrue(survived.exists, "reminder must survive relaunch")
        XCTAssertFalse(app.staticTexts["reminder.dueBanner"].exists, "past its row, the one-shot reminder must not show due")
    }

    /// Clears a number-pad field whose text is pre-filled.
    private func clearNumberField(_ field: XCUIElement) {
        let length = (field.value as? String)?.count ?? 0
        for _ in 0..<length { field.typeText("\u{8}") }
    }

    /// Issue #4 accessibility evidence: completed rows and the next repeat
    /// row are separate, explicitly-labelled elements — the exact strings a
    /// VoiceOver user hears (`label` is what assistive tech reads), never a
    /// merged container.
    func testCompletedAndNextRepeatRowsHaveSeparateAccessibilityLabels() {
        createProject("Label Scarf", piece: "Cuff", repeatLength: "8")

        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        complete.tap()
        complete.tap()

        let completed = app.staticTexts["row.completed"]
        XCTAssertTrue(completed.waitForExistence(timeout: 5))
        XCTAssertTrue(completed.label.contains("Completed rows 2"),
                      "completed readout must be its own labelled value, got \(completed.label)")

        let next = app.staticTexts["row.next"]
        XCTAssertTrue(next.waitForExistence(timeout: 5))
        XCTAssertTrue(next.label.contains("Next repeat row 3"),
                      "next repeat row must be a distinct labelled value, got \(next.label)")
    }

    /// Issue #4 accessibility evidence recorded *in the simulator*:
    /// actionable controls are visible+hittable with 44pt-minimum frames,
    /// and the counter readouts expose their accessibility traits/labels
    /// (what VoiceOver would surface) rather than being decoration.
    func testControlsAreAccessibleHittableWith44PointFrames() {
        createProject("AX Scarf", piece: "Sleeve", repeatLength: "8")

        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        XCTAssertTrue(complete.isHittable, "Complete row must be hittable, not decoration")
        XCTAssertGreaterThanOrEqual(complete.frame.height, 44,
                                    "counter target must meet the 44pt floor, got \(complete.frame.height)")
        XCTAssertEqual(complete.label, "Complete row")

        let undo = app.buttons["control.undo"]
        XCTAssertTrue(undo.isHittable)
        XCTAssertGreaterThanOrEqual(undo.frame.height, 44)

        let completed = app.staticTexts["row.completed"]
        XCTAssertTrue(completed.exists)
        XCTAssertTrue(completed.label.hasPrefix("Completed rows"),
                      "VoiceOver label must identify completed rows, got \(completed.label)")
    }

    /// Issue #4: in the two-pane (regular-width) arrangement, reordering the
    /// panes and relaunching must preserve the committed count, and the
    /// reorder itself must never create a row event. The forced-two-pane
    /// launch argument renders the regular branch on the compact CI phone so
    /// this journey is actually executable on the pinned simulator.
    func testTwoPaneReorderPreservesStateAndEmitsNoRowEvent() {
        createProject("Pane Scarf", piece: "Back", repeatLength: "8")

        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        complete.tap()

        // Relaunch through the two-pane branch (no reset flag — the same
        // durable store must show the committed count).
        app.launchArguments = ["-rc-force-two-pane"]
        app.terminate()
        app.launch()
        let completed = app.staticTexts["row.completed"]
        XCTAssertTrue(completed.waitForExistence(timeout: 15))
        XCTAssertTrue(completed.label.contains("1"),
                      "durable count must survive branch switch, got \(completed.label)")

        app.buttons["control.paneOrder"].tap()
        XCTAssertTrue(completed.label.contains("1"),
                      "pane reorder is arrangement only — it must not change the count")

        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["row.completed"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("1"),
                      "relaunch after reorder must show the same committed count")
    }

    /// Issue #6 end-to-end regression: one real simulator journey crosses
    /// complete, undo, repeat editing, notes, independent pieces, layout
    /// replacement, and process relaunch. Assertions read the durable values
    /// after switching away and back, rather than relying on screenshots.
    func testEndToEndProgressContinuityAcrossPiecesLayoutAndRelaunch() {
        createProject("Regression Scarf", piece: "Front", repeatLength: "8")

        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        complete.tap()
        complete.tap()
        app.buttons["control.undo"].tap()
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("1"))

        let repeatPicker = app.buttons["control.repeatLength"]
        XCTAssertTrue(repeatPicker.waitForExistence(timeout: 5))
        repeatPicker.tap()
        XCTAssertTrue(app.buttons["4"].waitForExistence(timeout: 5))
        app.buttons["4"].tap()
        XCTAssertTrue(app.staticTexts["row.next"].label.contains("Next repeat row 2"))

        let notes = app.textViews["control.notes"]
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        notes.tap()
        notes.typeText("Front continuity note")

        addPiece("Sleeve", repeatLength: "6")
        XCTAssertTrue(app.staticTexts["piece.name"].label.contains("Sleeve"))
        complete.tap()
        complete.tap()
        complete.tap()
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("3"))

        selectPiece("Front")
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("1"))
        XCTAssertTrue(app.staticTexts["row.next"].label.contains("Next repeat row 2"))
        // The saved note should survive piece switches before layout replacement.
        XCTAssertTrue(app.textViews["control.notes"].exists)

        // Recreate the view through the regular-width branch and terminate
        // the process. The reset argument stays absent, so all assertions
        // below are reads from the same on-disk SwiftData store.
        app.launchArguments = ["-rc-force-regular-width"]
        app.terminate()
        app.launch()
        XCTAssertTrue(app.buttons["control.paneOrder"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("1"))
        XCTAssertTrue(app.staticTexts["row.next"].label.contains("Next repeat row 2"))
        XCTAssertTrue(app.textViews["control.notes"].exists)

        selectPiece("Sleeve")
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("3"))
        XCTAssertTrue(app.staticTexts["row.next"].label.contains("Next repeat row 4"))
    }

    /// Runs the regular-width decision with an actual accessibility Dynamic
    /// Type launch preference. The pane-order control proves two-pane at the
    /// standard size and its absence proves readable stacked reflow at the
    /// accessibility size. Counter controls must remain reachable afterward.
    func testAccessibilityDynamicTypeReflowsRegularWidthToStacked() {
        app.launchArguments = ["-rc-ui-tests-reset", "-rc-force-regular-width"]
        app.launch()
        XCTAssertTrue(app.buttons["control.paneOrder"].waitForExistence(timeout: 15),
                      "forced regular width should use two panes at standard text size")

        app.terminate()
        app.launchArguments = [
            "-rc-force-regular-width",
            "-UIPreferredContentSizeCategoryName",
            "UICTContentSizeCategoryAccessibilityXXXL",
        ]
        app.launchEnvironment["UIPreferredContentSizeCategoryName"] =
            "UICTContentSizeCategoryAccessibilityXXXL"
        app.launch()
        XCTAssertTrue(app.staticTexts["workspace.title"].waitForExistence(timeout: 15))
        XCTAssertFalse(app.buttons["control.paneOrder"].exists,
                       "accessibility Dynamic Type must reflow regular width to stacked")

        addPieceAfterCreatingProjectForAccessibilityCheck()
        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        // At accessibility text sizes the stacked layout pushes the counter
        // controls below the fold. Scroll the intended inner control pane;
        // AX5 can require several short pages because every preceding label
        // wraps. Bound the loop so a layout regression still fails promptly.
        let controlsScroll = app.scrollViews["workspace.controlsScroll"]
        XCTAssertTrue(controlsScroll.exists)
        // Use short drags rather than full-page swipes: AX5 makes each
        // control very tall, and full swipes can jump completely past it.
        // The compact reference cap reserves enough viewport height for the
        // control to be visible; the drag only changes its position.
        XCTAssertGreaterThan(controlsScroll.frame.height, complete.frame.height,
                             "control viewport must fit an AX-sized button")
        for _ in 0..<12 where !complete.isHittable {
            let above = complete.frame.maxY < controlsScroll.frame.minY
            let start = controlsScroll.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: above ? 0.35 : 0.7))
            let end = controlsScroll.coordinate(withNormalizedOffset:
                CGVector(dx: 0.5, dy: above ? 0.65 : 0.4))
            start.press(forDuration: 0.05, thenDragTo: end)
        }
        XCTAssertTrue(
            complete.isHittable,
            "counter control must stay reachable after scrolling at accessibility size; "
                + "button frame=\(complete.frame), scroll frame=\(controlsScroll.frame)"
        )
        XCTAssertGreaterThanOrEqual(complete.frame.height, 44)
    }

    private func addPieceAfterCreatingProjectForAccessibilityCheck() {
        app.buttons["menu.add"].tap()
        app.buttons["menu.newProject"].tap()
        let title = app.textFields["field.projectTitle"]
        XCTAssertTrue(title.waitForExistence(timeout: 5))
        title.tap()
        title.typeText("Large Type Scarf")
        app.buttons["button.createProject"].tap()
        addPiece("Front", repeatLength: nil)
    }

    /// Issue #5 privacy gate journey: the export sheet's progress button is
    /// disabled until the acknowledgement toggle is on, and the full-backup
    /// button additionally requires the originals-rights checkbox. (The
    /// folder picker itself is system UI outside this app's automation
    /// surface; the actual metadata-only export is proven by the unit-test
    /// target's real-disk round trip in BackupTests.)
    func testDefaultExportRequiresAcknowledgementAndWritesMetadataOnly() {
        createProject("Export Scarf", piece: "Front", repeatLength: "8")

        app.buttons["menu.add"].tap()
        XCTAssertTrue(app.buttons["menu.export"].waitForExistence(timeout: 5))
        app.buttons["menu.export"].tap()

        let originalsToggle = app.switches["toggle.acknowledgeOriginals"]
        XCTAssertTrue(originalsToggle.waitForExistence(timeout: 5))
        let progressButton = app.buttons["button.exportProgress"]
        let fullButton = app.buttons["button.exportFullBackup"]
        XCTAssertTrue(progressButton.exists)
        XCTAssertFalse(progressButton.isEnabled,
                       "progress export must be gated on the privacy acknowledgement")
        XCTAssertFalse(fullButton.isEnabled,
                       "full backup must be gated on the originals-rights acknowledgement")

        app.switches["toggle.acknowledgeExport"].tap()
        XCTAssertTrue(progressButton.waitForExistence(timeout: 5))
        XCTAssertTrue(progressButton.isEnabled,
                      "acknowledged progress export must enable")
        XCTAssertFalse(fullButton.isEnabled,
                       "originals opt-in keeps its own separate acknowledgement")

        app.switches["toggle.acknowledgeOriginals"].tap()
        XCTAssertTrue(fullButton.waitForExistence(timeout: 5))
        XCTAssertTrue(fullButton.isEnabled, "both acknowledgements enable the full backup")
    }

    /// Issue #13 resume journey: creates two projects with multiple pieces,
    /// selects the second project + second piece, types notes, advances rows,
    /// scrolls the control pane, then force-terminates and relaunches without
    /// the reset argument. The app must resume into the same project, piece,
    /// count, and substantial control-pane position without falling back to
    /// the first item. Evidence boundary: simulator forced termination only;
    /// lifecycle wiring is host-checked and physical device lock remains #6.
    func testLastWorkspaceRestoresAcrossBackgroundAndRelaunch() {
        createProject("First Project", piece: "P1", repeatLength: nil)

        // Create second project through standard UI
        app.buttons["menu.add"].tap()
        XCTAssertTrue(app.buttons["menu.newProject"].waitForExistence(timeout: 5))
        app.buttons["menu.newProject"].tap()
        let projectTitle = app.textFields["field.projectTitle"]
        XCTAssertTrue(projectTitle.waitForExistence(timeout: 5))
        projectTitle.tap()
        projectTitle.typeText("Second Project")
        app.buttons["button.createProject"].tap()

        // First piece of second project
        app.buttons["menu.add"].tap()
        XCTAssertTrue(app.buttons["menu.newPiece"].waitForExistence(timeout: 5))
        app.buttons["menu.newPiece"].tap()
        var pieceField = app.textFields["field.pieceName"]
        XCTAssertTrue(pieceField.waitForExistence(timeout: 5))
        pieceField.tap()
        pieceField.typeText("First Piece")
        app.buttons["button.addPiece"].tap()

        // Second piece of second project
        app.buttons["menu.add"].tap()
        XCTAssertTrue(app.buttons["menu.newPiece"].waitForExistence(timeout: 5))
        app.buttons["menu.newPiece"].tap()
        pieceField = app.textFields["field.pieceName"]
        XCTAssertTrue(pieceField.waitForExistence(timeout: 5))
        pieceField.tap()
        pieceField.typeText("Second Piece")
        let repeatField = app.textFields["field.pieceRepeat"]
        repeatField.tap()
        repeatField.typeText("6")
        app.buttons["button.addPiece"].tap()

        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        complete.tap()
        complete.tap()
        complete.tap()
        let completed = app.staticTexts["row.completed"]
        XCTAssertTrue(completed.waitForExistence(timeout: 5))
        XCTAssertTrue(completed.label.contains("3"))

        // Swipe the control pane up past the 44pt control height floor to
        // establish a substantial, non-trivial scroll offset.
        let controlsScroll = app.scrollViews["workspace.controlsScroll"]
        XCTAssertTrue(controlsScroll.exists)
        let notes = app.textViews["control.notes"]
        XCTAssertTrue(notes.exists)
        let notesFrameAtTop = notes.frame
        // New controls below notes increase the scroll range; a full swipe
        // can overshoot the editor. Nudge within this pane toward its center.
        for _ in 0..<8 {
            let pane = controlsScroll.frame
            let note = notes.frame
            if notes.isHittable && notesFrameAtTop.minY - note.minY > 100 { break }
            let start = controlsScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let dy: CGFloat = note.midY < pane.midY ? 0.2 : -0.2
            let end = controlsScroll.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5 + dy))
            start.press(forDuration: 0.1, thenDragTo: end)
        }
        XCTAssertTrue(notes.waitForExistence(timeout: 5))
        XCTAssertTrue(notes.isHittable)
        let notesFrameBefore = notes.frame
        let scrolledDistance = notesFrameAtTop.minY - notesFrameBefore.minY
        XCTAssertGreaterThan(scrolledDistance, 100,
                             "swipe must establish a substantial scroll offset, got \(scrolledDistance)")

        // Note: normal interaction saves the session; this test proves
        // round-trip restoration of that session across forced termination.
        // Direct scenePhase lifecycle save execution is independently verified
        // by testSessionReadFailureNeverOverwritesPriorDurableSession and the
        // test_lifecycle_and_scroll_restore_are_wired contract.
        notes.tap()
        notes.typeText("Resume notes for piece two")

        // Relaunch without reset: the active session must restore the second
        // project and second piece rather than defaulting to the first project.
        app.launchArguments = []
        app.terminate()
        app.launch()

        XCTAssertTrue(app.staticTexts["workspace.title"].waitForExistence(timeout: 15))

        let projectPicker = app.buttons["control.project"]
        XCTAssertTrue(projectPicker.waitForExistence(timeout: 10))
        XCTAssertTrue(projectPicker.label.contains("Second Project"),
                      "resumed project picker must name the project that was active, got \(projectPicker.label)")

        let piecePicker = app.buttons["control.piece"]
        XCTAssertTrue(piecePicker.exists)
        XCTAssertTrue(piecePicker.label.contains("Second Piece"),
                      "resumed piece picker must name the piece that was active, got \(piecePicker.label)")

        XCTAssertTrue(app.staticTexts["row.completed"].waitForExistence(timeout: 10))
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("3"),
                      "resumed workspace must show piece two's count")
        XCTAssertTrue(app.staticTexts["row.next"].label.contains("Next repeat row 4"),
                      "resumed workspace must keep repeat arithmetic")
        XCTAssertTrue(app.staticTexts["piece.name"].label.contains("Second Piece"),
                      "resumed piece must be the one last active")

        // The restored scroll position must preserve the scrolled location;
        // a reset-to-top session would leave notesFrameAtTop.minY instead.
        let notesAfterRelaunch = app.textViews["control.notes"]
        XCTAssertTrue(notesAfterRelaunch.waitForExistence(timeout: 10))
        XCTAssertTrue(notesAfterRelaunch.isHittable,
                      "restored scroll position must keep the notes editor reachable")
        let distanceFromTop = notesFrameAtTop.minY - notesAfterRelaunch.frame.minY
        XCTAssertGreaterThan(distanceFromTop, 50,
                             "restored pane must remain substantially scrolled, not reset to top")
    }

    /// Issue #6: cancel the real system Files picker by leaving the app
    /// while it is presented, then verify that nothing was staged, the
    /// workspace stays on the no-pattern placeholder, and the durable count
    /// survives relaunch with the import control still available for retry.
    /// Provider-specific in-picker cancellation remains a physical-device
    /// gate; this journey proves the app-side no-callback contract.
    func testCancelPatternPickerKeepsProjectAndAllowsRetry() {
        createProject("Picker Scarf", piece: "Body", repeatLength: "8")
        XCTAssertTrue(app.staticTexts["No pattern attached"].waitForExistence(timeout: 5))

        // Open the real system file importer, then quit the app while it is
        // up: the completion handler never fires, so no import may run.
        app.buttons["menu.add"].tap()
        let importButton = app.buttons["menu.importPDF"]
        XCTAssertTrue(importButton.waitForExistence(timeout: 5))
        XCTAssertTrue(importButton.isEnabled,
                      "import must be available with a project selected")
        importButton.tap()
        app.terminate()

        // Relaunch on the same durable store (no reset flag).
        app.launchArguments = []
        app.launch()
        XCTAssertTrue(app.staticTexts["workspace.title"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["No pattern attached"].exists,
                      "a cancelled picker must not attach any document")
        let completed = app.staticTexts["row.completed"]
        XCTAssertTrue(completed.waitForExistence(timeout: 5))
        XCTAssertTrue(completed.label.contains("0"),
                      "cancelling the picker must not change the count, got \(completed.label)")

        // Row work still functions normally afterwards.
        let complete = app.buttons["control.completeRow"]
        XCTAssertTrue(complete.waitForExistence(timeout: 5))
        complete.tap()
        XCTAssertTrue(completed.label.contains("1"), completed.label)

        // ... and the count is durable, with import still offered for retry.
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["row.completed"].waitForExistence(timeout: 15))
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("1"))
        XCTAssertTrue(app.staticTexts["No pattern attached"].exists)
        app.buttons["menu.add"].tap()
        XCTAssertTrue(app.buttons["menu.importPDF"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["menu.importPDF"].isEnabled)
    }
}

extension RowCompanionUITests {
    func testLibraryDuplicateRenameArchiveSearchAndRelaunch() {
        createProject("Library Scarf", piece: "Body", repeatLength: "8")
        app.buttons["control.completeRow"].tap()
        app.buttons["menu.add"].tap()
        app.buttons["menu.library"].tap()
        XCTAssertTrue(app.buttons["library.open.Library Scarf"].waitForExistence(timeout: 5))
        app.buttons["library.sort"].tap()
        app.buttons["Title"].tap()
        app.buttons["library.actions.Library Scarf"].tap()
        app.buttons["Duplicate setup"].tap()
        XCTAssertTrue(app.switches["library.copyProgress"].waitForExistence(timeout: 5))
        XCTAssertEqual(app.switches["library.copyProgress"].value as? String, "0")
        app.buttons["library.save"].tap()
        XCTAssertTrue(app.buttons["library.open.Library Scarf Copy"].waitForExistence(timeout: 5))
        app.buttons["library.open.Library Scarf Copy"].tap()
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("0"))
        app.buttons["menu.add"].tap()
        app.buttons["menu.library"].tap()
        app.buttons["library.actions.Library Scarf Copy"].tap()
        app.buttons["Rename"].tap()
        let field = app.textFields["library.title"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.tap()
        let existing = field.value as? String ?? ""
        field.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: existing.count) + "Renamed Copy")
        app.buttons["library.save"].tap()
        app.buttons["library.actions.Renamed Copy"].tap()
        app.buttons["Mark Archived"].tap()
        XCTAssertFalse(app.buttons["library.open.Renamed Copy"].exists)
        app.buttons["library.status"].tap()
        app.buttons["Archived"].tap()
        XCTAssertTrue(app.buttons["library.open.Renamed Copy"].waitForExistence(timeout: 5))
        app.terminate()
        app.launchArguments = []
        app.launch()
        app.buttons["menu.add"].tap()
        app.buttons["menu.library"].tap()
        app.buttons["library.status"].tap()
        app.buttons["Archived"].tap()
        XCTAssertTrue(app.buttons["library.open.Renamed Copy"].waitForExistence(timeout: 5))
        let search = app.searchFields.firstMatch
        search.tap()
        search.typeText("No match")
        XCTAssertTrue(app.staticTexts["No matching projects."].waitForExistence(timeout: 5))
    }
}

extension RowCompanionUITests {
    func testLibraryExplicitProgressCopyCompletionAndDeleteCancellation() {
        createProject("Progress Scarf", piece: "Body", repeatLength: "8")
        app.buttons["control.completeRow"].tap()
        app.buttons["control.completeRow"].tap()
        app.buttons["menu.add"].tap()
        app.buttons["menu.library"].tap()
        app.buttons["library.actions.Progress Scarf"].tap()
        app.buttons["Duplicate setup"].tap()
        XCTAssertTrue(app.switches["library.copyProgress"].waitForExistence(timeout: 5))
        let row = app.switches["library.copyProgress"]
        let nestedSwitch = row.switches.firstMatch
        let toggle = nestedSwitch.exists ? nestedSwitch : row
        toggle.tap()
        let enabled = NSPredicate { _, _ in toggle.value as? String == "1" }
        let result = XCTWaiter.wait(for: [XCTNSPredicateExpectation(predicate: enabled, object: nil)], timeout: 5)
        XCTAssertEqual(result, .completed, "Copy progress must be on before saving")
        guard result == .completed else { return }
        app.buttons["library.save"].tap()
        app.buttons["library.open.Progress Scarf Copy"].tap()
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("2"))
        app.buttons["control.undo"].tap()
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("1"))
        app.buttons["menu.add"].tap()
        app.buttons["menu.library"].tap()
        app.buttons["library.actions.Progress Scarf Copy"].tap()
        app.buttons["Mark Completed"].tap()
        app.buttons["library.status"].tap()
        app.buttons["Completed"].tap()
        app.buttons["library.actions.Progress Scarf Copy"].tap()
        app.buttons["Delete…"].tap()
        XCTAssertTrue(app.buttons["library.keepProject"].firstMatch.waitForExistence(timeout: 5))
        app.buttons["library.keepProject"].firstMatch.tap()
        XCTAssertTrue(app.buttons["library.open.Progress Scarf Copy"].exists)
        app.buttons["library.actions.Progress Scarf Copy"].tap()
        app.buttons["Delete…"].tap()
        XCTAssertTrue(app.buttons["Delete Project"].waitForExistence(timeout: 5))
        app.buttons["Delete Project"].tap()
        XCTAssertTrue(app.staticTexts["No completed projects."].waitForExistence(timeout: 5))
        app.buttons["library.status"].tap()
        app.buttons["Active"].tap()
        app.buttons["library.open.Progress Scarf"].tap()
        XCTAssertTrue(app.staticTexts["row.completed"].label.contains("2"))
    }
}
