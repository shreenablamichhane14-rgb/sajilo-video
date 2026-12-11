import XCTest

/// The smoke test of the whole app on the iOS simulator.
///
/// Launched with `-uiTestSample YES` the app starts with one project, "Sample" (two small videos and a
/// photo from the bundle). The test opens it, plays it, opens every tool and uses it once, saves the
/// finished video and goes home, photographing every screen. Screenshots go into the test result and,
/// when SHOTS_DIR is set (xcodebuild passes TEST_RUNNER_SHOTS_DIR on as SHOTS_DIR), as PNG files there.
///
/// Controls are found only by accessibility identifier, never by their words, so the wording and the
/// language can change freely.
final class SmokeUITests: XCTestCase {
    private var app: XCUIApplication!
    private var shotIndex = 0

    override func setUpWithError() throws {
        // Keep going after a miss: one CI run should show everything that is wrong, not only the first thing.
        continueAfterFailure = true
        app = XCUIApplication()
        app.launchArguments += ["-uiTestSample", "YES", "-language", "en"]
        app.launch()
    }

    // MARK: - Helpers

    private func shot(_ name: String) {
        shotIndex += 1
        let label = String(format: "ui-%02d-%@", shotIndex, name)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = label
        attachment.lifetime = .keepAlways
        add(attachment)
        if let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty {
            let url = URL(fileURLWithPath: dir, isDirectory: true)
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: url.appendingPathComponent(label + ".png"))
        }
    }

    private func el(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// Waits for a control that the app cannot work without. A miss is a failure and a screenshot.
    @discardableResult
    private func need(_ id: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        if el(id).waitForExistence(timeout: timeout) { return true }
        shot("MISSING-" + id)
        XCTFail("not on screen: \(id)", file: file, line: line)
        return false
    }

    /// Taps a control. A miss is a failure and a screenshot, and the test goes on.
    @discardableResult
    private func tap(_ id: String, timeout: TimeInterval = 10, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let element = el(id)
        guard element.waitForExistence(timeout: timeout) else {
            shot("MISSING-" + id)
            XCTFail("cannot tap, not on screen: \(id)", file: file, line: line)
            return false
        }
        if element.isHittable {
            element.tap()
        } else {
            // Inside a scrolling panel: aim at its middle, which scrolls it into view when possible.
            element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        return true
    }

    /// Scrolls a horizontal row until the control can be tapped.
    private func reveal(_ id: String, rowPrefix: String) {
        let target = el(id)
        var tries = 0
        while tries < 12 && !(target.exists && target.isHittable) {
            let row = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH %@", rowPrefix))
                .allElementsBoundByIndex
            guard let anchor = row.first(where: { $0.isHittable }) else { break }
            let goRight = target.exists && target.frame.midX < app.frame.minX + 10
            let start = anchor.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5))
            let end = start.withOffset(CGVector(dx: goRight ? 180 : -180, dy: 0))
            // Slow and held at the end: a row that is still gliding swallows the next tap.
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 0.6)
            tries += 1
        }
        // The tool row also has a "More" button that moves it along three tools at a time.
        if rowPrefix == "tool." {
            var presses = 0
            while presses < 8 && !(target.exists && target.isHittable) && el("tool.more").exists {
                el("tool.more").tap()
                Thread.sleep(forTimeInterval: 0.9)
                presses += 1
            }
        }
    }

    private func waitGone(_ id: String, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !el(id).exists { return true }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return !el(id).exists
    }

    /// Scrolls the open panel up until the control can be tapped.
    private func revealInPanel(_ id: String) {
        let target = el(id)
        var tries = 0
        while tries < 6 && target.exists && !target.isHittable {
            let done = el("panel.done")
            guard done.exists else { break }
            let start = done.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 3.0))
            let end = start.withOffset(CGVector(dx: 0, dy: -140))
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 0.5)
            tries += 1
        }
    }

    private func tapInPanel(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        if el(id).waitForExistence(timeout: 8) { revealInPanel(id) }
        tap(id, timeout: 2, file: file, line: line)
    }

    private func openTool(_ tool: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        reveal("tool." + tool, rowPrefix: "tool.")
        Thread.sleep(forTimeInterval: 0.4)
        guard tap("tool." + tool, file: file, line: line) else { return false }
        guard el("panel.done").waitForExistence(timeout: 10) else {
            shot("MISSING-panel-" + tool)
            XCTFail("the \(tool) panel did not open", file: file, line: line)
            return false
        }
        // let the preview settle before the picture is taken
        Thread.sleep(forTimeInterval: 0.6)
        shot("tool-" + tool)
        return true
    }

    private func closeTool(file: StaticString = #filePath, line: UInt = #line) {
        dismissKeyboardIfShown()
        if el("panel.done").exists {
            el("panel.done").tap()
        }
        if !el("tool.magic").waitForExistence(timeout: 8) && !el("tool.trim").waitForExistence(timeout: 2) {
            shot("MISSING-toolrow")
            XCTFail("the tool row did not come back", file: file, line: line)
        }
    }

    private func dismissKeyboardIfShown() {
        guard app.keyboards.firstMatch.exists else { return }
        if el("text.keyboard.close").exists {
            el("text.keyboard.close").tap()
        } else {
            app.typeText("\n")
        }
        Thread.sleep(forTimeInterval: 0.4)
    }

    /// Answers a "may the app add to Photos" question from the system, should one appear.
    private func allowSystemAlerts() {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for title in ["Allow", "OK", "Allow Full Access", "Allow Access to All Photos", "Continue"] {
            let button = springboard.buttons[title]
            if button.exists && button.isHittable {
                button.tap()
                return
            }
        }
    }

    private func settle(_ seconds: TimeInterval = 1.0) {
        Thread.sleep(forTimeInterval: seconds)
    }

    // MARK: - The walk through the app

    func testWholeApp() throws {
        // Home
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 120))
        guard need("home.pick", timeout: 120), need("home.record", timeout: 5) else { return }
        guard need("home.project.0", timeout: 90) else { return }
        settle(1.5)
        shot("home")

        if tap("home.help") {
            if need("help.close") {
                settle(0.6)
                shot("help")
                tap("help.close")
            }
        }

        // Editor
        guard tap("home.project.0") else { return }
        guard need("editor.play", timeout: 90), need("editor.save", timeout: 10) else { return }

        // "What is this video for?": one tap and the phone makes the video by itself.
        if need("offer.auto", timeout: 20) {
            need("offer.skip", timeout: 3)
            need("offer.template.birthday", timeout: 3)
            settle(1.0)
            shot("offer")
            tap("offer.auto")
            if !waitGone("offer.auto", timeout: 90) {
                shot("MISSING-offer-finished")
                XCTFail("the automatic edit did not finish")
            }
            settle(3)
            shot("offer-made")
            // it starts playing the result: stop it for the steps below
            if el("editor.play").exists { tap("editor.play") }
            settle(0.5)
        }
        need("clip.0", timeout: 20)
        need("clip.2", timeout: 10)
        settle(3)
        shot("editor")

        tap("editor.play")
        settle(2)
        shot("editor-playing")
        tap("editor.play")
        settle(0.5)

        // Every tool, once
        if openTool("magic") {
            tapInPanel("magic.apply")
            settle(1.5)
            shot("magic-applied")
            closeTool()
        }
        if openTool("template") {
            tapInPanel("template.birthday")
            settle(2.5)
            shot("style-birthday")
            if el("editor.play").exists && el("editor.play").isHittable { tap("editor.play") }
            closeTool()
        }
        tap("clip.0")
        settle(0.8)
        if openTool("trim") {
            tapInPanel("trim.end.minus")
            tapInPanel("trim.end.minus")
            settle(1.2)
            shot("trim-shortened")
            closeTool()
        }
        if openTool("split") {
            let scrubber = el("editor.scrubber")
            if scrubber.exists {
                scrubber.adjust(toNormalizedSliderPosition: 0.12)
                settle(1.0)
            }
            tapInPanel("split.cut")
            settle(1.2)
            shot("split-done")
            closeTool()
        }
        if openTool("text") {
            tapInPanel("text.add")
            settle(1.0)
            dismissKeyboardIfShown()
            tapInPanel("text.style.yellow")
            tapInPanel("text.pos.top")
            settle(1.2)
            shot("text-added")
            closeTool()
        }
        if openTool("music") {
            tapInPanel("music.tune.happy")
            settle(1.2)
            shot("music-chosen")
            if el("music.more").waitForExistence(timeout: 5) {
                tapInPanel("music.more")
                if need("more.close", timeout: 10) {
                    settle(1.0)
                    shot("more-music")
                    tap("more.close")
                    settle(0.8)
                }
            } else {
                shot("MISSING-music.more")
                XCTFail("no More music button")
            }
            closeTool()
        }
        if openTool("effects") {
            tapInPanel("sfx.applause")
            // choosing a sound glides the list down to "Put it here": let it come to rest
            settle(0.9)
            tapInPanel("sfx.add")
            settle(0.8)
            tapInPanel("sfx.auto")
            settle(1.0)
            shot("sounds-added")
            closeTool()
        }
        if openTool("filter") {
            tapInPanel("filter.vivid")
            settle(1.2)
            shot("look-chosen")
            closeTool()
        }
        if openTool("speed") {
            tapInPanel("speed.fast")
            settle(1.5)
            shot("speed-fast")
            closeTool()
        }
        if openTool("volume") {
            tapInPanel("volume.mute")
            settle(0.8)
            shot("sound-off")
            closeTool()
        }
        if openTool("sticker") {
            tapInPanel("sticker.0")
            settle(1.2)
            shot("sticker-added")
            closeTool()
        }
        if openTool("adjust") {
            tapInPanel("adjust.brightness.plus")
            tapInPanel("adjust.brightness.plus")
            settle(1.2)
            shot("light-brighter")
            closeTool()
        }
        if openTool("rotate") {
            tapInPanel("rotate.mirror")
            tapInPanel("rotate.fill")
            settle(1.2)
            shot("turned")
            closeTool()
        }
        if openTool("format") {
            tapInPanel("format.vertical")
            settle(2.0)
            shot("shape-tall")
            closeTool()
        }
        if openTool("transition") {
            tapInPanel("transition.dissolve")
            settle(1.2)
            shot("blend-soft")
            closeTool()
        }
        if openTool("greenScreen") {
            tapInPanel("green.on")
            settle(2.5)
            shot("green-asked")
            // The sample has no plain green or blue background: the app changes nothing, says so, and
            // offers "Take green away anyway".
            if el("green.force").waitForExistence(timeout: 8) {
                tapInPanel("green.force")
                settle(1.5)
            }
            shot("green-on")
            if el("green.off").waitForExistence(timeout: 6) {
                tapInPanel("green.off")
                settle(0.8)
            } else {
                shot("MISSING-green.off")
                XCTFail("green screen did not switch on")
            }
            closeTool()
        }
        if openTool("voice") {
            // No microphone on the simulator and a system question would cover the screen: look only.
            need("voice.record", timeout: 5)
            closeTool()
        }
        if openTool("arrange") {
            tapInPanel("arrange.later")
            settle(1.5)
            shot("order-moved")
            closeTool()
        }

        // Delete asks first: look at the question, then keep the clip
        reveal("tool.delete", rowPrefix: "tool.")
        if tap("tool.delete") {
            if need("tool.delete.no", timeout: 8) {
                need("tool.delete.yes", timeout: 3)
                settle(0.5)
                shot("delete-question")
                tap("tool.delete.no")
                settle(0.5)
            }
        }

        // The film strip, undo and redo
        reveal("clip.1", rowPrefix: "clip.")
        tap("clip.1")
        settle(1.0)
        shot("clip-chosen")
        tap("editor.undo")
        settle(1.2)
        tap("editor.redo")
        settle(1.2)
        shot("after-undo-redo")

        // Save the finished video
        // One tap: no questions, the saving starts at once.
        guard tap("editor.save") else { return }
        settle(1.0)
        shot("save-working")
        var finished = false
        let deadline = Date().addingTimeInterval(240)
        while Date() < deadline {
            allowSystemAlerts()
            if el("export.success").exists { finished = true; break }
            if el("export.failed").exists { break }
            settle(1.5)
        }
        settle(0.8)
        shot(finished ? "save-finished" : "save-NOT-finished")
        XCTAssertTrue(finished, "the finished video was not saved")
        if finished {
            need("export.share", timeout: 5)
            // "Finished" means done with this video: it goes straight to Home, not back to the editor.
            tap("export.done")
        } else {
            // Not saved: "Back" leads to the editor, and Home is one more press from there.
            if el("export.close").exists {
                tap("export.close")
            }
            tap("editor.back")
        }

        // Back home
        if need("home.pick", timeout: 30) {
            need("home.project.0", timeout: 20)
            settle(2.0)
            shot("home-again")
        }
    }
}
