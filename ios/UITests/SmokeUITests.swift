import XCTest

/// The smoke test of the whole app: on the iOS simulator in CI, and on a real iPhone over USB.
///
/// Launched with `-uiTestSample YES` the app shows exactly one project, "Sample" (two small videos and a
/// photo from the bundle), and never shows, changes or deletes a real project. The test opens it, plays it,
/// opens every tool and uses it once, saves the finished video and goes home, photographing every screen.
/// Screenshots go into the test result and as PNG files into SHOTS_DIR (xcodebuild passes
/// TEST_RUNNER_SHOTS_DIR on as SHOTS_DIR) or, when that is not set (a real phone), into the test runner's own
/// Documents/shots folder, from where they are pulled over USB.
/// WALK (TEST_RUNNER_WALK in CI) can shorten the walk to some tools: see `wants(_:)`.
///
/// Controls are found only by accessibility identifier, never by their words, so the wording and the
/// language can change freely. Visibility is judged from frames, never with `isHittable`: asking XCTest for
/// the hittability of a control that is scrolled out of a row ends the whole test with an error.
final class SmokeUITests: XCTestCase {
    private var app: XCUIApplication!
    private var shotIndex = 0

    override func setUpWithError() throws {
        // Keep going after a miss: one run should show everything that is wrong, not only the first thing.
        continueAfterFailure = true
        let env = ProcessInfo.processInfo.environment
        if let target = env["TARGET_BUNDLE_ID"], !target.isEmpty {
            // On a real phone the app's bundle id carries the signing team's suffix.
            app = XCUIApplication(bundleIdentifier: target)
        } else {
            app = XCUIApplication()
        }
        let language = env["UI_LANGUAGE"] ?? "en"
        app.launchArguments += ["-uiTestSample", "YES", "-language", language.isEmpty ? "en" : language]
        if let folder = shotsFolder {
            // Only this test's own pictures of an earlier run go. In CI the unit tests write their
            // gallery pictures into the same folder earlier in the same run, and those must stay.
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files where file.lastPathComponent.hasPrefix("ui-") {
                try? FileManager.default.removeItem(at: file)
            }
        }
        app.launch()
    }

    // MARK: - Helpers

    private var shotsFolder: URL? {
        if let dir = ProcessInfo.processInfo.environment["SHOTS_DIR"], !dir.isEmpty {
            return URL(fileURLWithPath: dir, isDirectory: true)
        }
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent("shots", isDirectory: true)
    }

    private func shot(_ name: String) {
        shotIndex += 1
        let label = String(format: "ui-%02d-%@", shotIndex, name)
        let screenshot = XCUIScreen.main.screenshot()
        let attachment = XCTAttachment(screenshot: screenshot)
        attachment.name = label
        attachment.lifetime = .keepAlways
        add(attachment)
        if let folder = shotsFolder {
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try? screenshot.pngRepresentation.write(to: folder.appendingPathComponent(label + ".png"))
        }
        print("SAJILO-UI: shot \(label)")
    }

    private func el(_ id: String) -> XCUIElement {
        app.descendants(matching: .any).matching(identifier: id).firstMatch
    }

    /// True when the middle of the control lies on the screen. For a control of the tool row or the film
    /// strip it must also lie left of the button that is fixed at the row's right end.
    private func isOnScreen(_ element: XCUIElement, rowPrefix: String? = nil) -> Bool {
        guard element.exists else { return false }
        let frame = element.frame
        guard frame.width > 1, frame.height > 1 else { return false }
        let screen = app.frame
        let right = rowRightEdge(rowPrefix)
        return frame.midX > screen.minX + 4 && frame.midX < right
            && frame.midY > screen.minY + 4 && frame.midY < screen.maxY - 4
    }

    /// The right end of what shows of a row: the tool row ends at "More", the film strip at "Add".
    private func rowRightEdge(_ rowPrefix: String?) -> CGFloat {
        var right = app.frame.maxX - 4
        if rowPrefix == "tool." {
            let more = el("tool.more")
            if more.exists, more.frame.width > 1 { right = more.frame.minX - 4 }
        } else if rowPrefix == "clip." {
            let add = el("editor.add")
            if add.exists, add.frame.width > 1 { right = add.frame.minX - 4 }
        }
        return right
    }

    /// Waits for a control that the app cannot work without. A miss is a failure and a screenshot.
    @discardableResult
    private func need(_ id: String, timeout: TimeInterval = 20, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        if el(id).waitForExistence(timeout: timeout) { return true }
        shot("MISSING-" + id)
        XCTFail("not on screen: \(id)", file: file, line: line)
        return false
    }

    /// Taps a control in its middle. A miss is a failure and a screenshot, and the test goes on.
    @discardableResult
    private func tap(_ id: String, timeout: TimeInterval = 10, rowPrefix: String? = nil,
                     file: StaticString = #filePath, line: UInt = #line) -> Bool {
        let element = el(id)
        guard element.waitForExistence(timeout: timeout) else {
            shot("MISSING-" + id)
            XCTFail("cannot tap, not on screen: \(id)", file: file, line: line)
            return false
        }
        guard isOnScreen(element, rowPrefix: rowPrefix) else {
            shot("HIDDEN-" + id)
            XCTFail("cannot tap, scrolled out of sight: \(id) at \(element.frame)", file: file, line: line)
            return false
        }
        element.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        return true
    }

    /// Scrolls a horizontal row (the tool row "tool." or the film strip "clip.") until the control shows.
    /// Each drag starts inside what shows, on the side the row moves away from, so it stays on the screen
    /// all the way. Started on the leftmost button and pushed left, a drag left the screen at once and the
    /// row hardly moved (CI run 49120812476: a walk that went straight to a tool far down the row).
    private func reveal(_ id: String, rowPrefix: String) {
        let target = el(id)
        var tries = 0
        while tries < 18 && !isOnScreen(target, rowPrefix: rowPrefix) {
            let rowY: CGFloat
            if target.exists {
                rowY = target.frame.midY
            } else {
                let first = app.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier BEGINSWITH %@", rowPrefix)).firstMatch
                guard first.exists else { break }
                rowY = first.frame.midY
            }
            let left = app.frame.minX + 4
            let right = rowRightEdge(rowPrefix)
            // The control is to the left of what shows: pull the row to the right. Otherwise push it left.
            let pullRight = target.exists && target.frame.midX < left
            let distance = min(CGFloat(170), max(CGFloat(60), right - left - 110))
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let start = origin.withOffset(CGVector(dx: pullRight ? left + 50 : right - 50, dy: rowY))
            let end = start.withOffset(CGVector(dx: pullRight ? distance : -distance, dy: 0))
            // Slow and held at the end: a row that is still gliding swallows the next tap.
            start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            Thread.sleep(forTimeInterval: 0.6)
            tries += 1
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

    /// Scrolls the open panel until the control shows: up or down, or, when the control already sits at
    /// a height that shows but in a row that moves sideways (the text styles), that row to the side.
    private func revealInPanel(_ id: String) {
        let target = el(id)
        var tries = 0
        while tries < 10 && target.exists && !isOnScreen(target) {
            let done = el("panel.done")
            guard done.exists else { break }
            let frame = target.frame
            let screen = app.frame
            let heightShows = frame.midY > done.frame.maxY && frame.midY < screen.maxY - 4
            if heightShows {
                // Only its row has to move. The finger goes down in the middle of the screen, on that row.
                let isToTheRight = frame.midX > screen.midX
                let start = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0))
                    .withOffset(CGVector(dx: 0, dy: frame.midY - screen.minY))
                let end = start.withOffset(CGVector(dx: isToTheRight ? -170 : 170, dy: 0))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            } else {
                let above = frame.midY < done.frame.maxY
                let start = done.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 3.0))
                let end = start.withOffset(CGVector(dx: 0, dy: above ? 140 : -140))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            }
            Thread.sleep(forTimeInterval: 0.5)
            tries += 1
        }
    }

    private func tapInPanel(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        if el(id).waitForExistence(timeout: 8) { revealInPanel(id) }
        tap(id, timeout: 2, file: file, line: line)
    }

    /// A point on the screen, given in the screen's own points.
    private func screenPoint(_ x: CGFloat, _ y: CGFloat) -> XCUICoordinate {
        let screen = app.frame
        return app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: x - screen.minX, dy: y - screen.minY))
    }

    /// Brings a control of the open panel well into the part of the panel that shows, so that a tap in
    /// its middle lands on it. `revealInPanel` stops as soon as the middle is anywhere on the screen. In a
    /// long panel or in a grid of big tiles (Look and Effects since 1.6) that middle can then still lie
    /// under the panel's title and help line, or under its soft lower edge and the home bar, and a tap
    /// there does nothing. Here the middle must lie at least 80 points below Done (a help line in Nepali
    /// can take three lines and reach below Done), at least 50 points above the bottom of the screen and
    /// 30 points in from the sides. The list is moved up or down by as much as that needs; a control in a
    /// row that moves sideways (the ways a text moves) is brought in by moving its row. The search ends
    /// when the control no longer moves: the list is at its end, and what shows then is tapped as it is.
    private func revealWellInPanel(_ id: String) {
        let target = el(id)
        guard target.waitForExistence(timeout: 8) else { return }
        var tries = 0
        var stuck = 0
        while tries < 16 && stuck < 2 {
            let done = el("panel.done")
            guard target.exists, done.exists else { break }
            let frame = target.frame
            let screen = app.frame
            let top = done.frame.maxY + 80
            let bottom = screen.maxY - 50
            guard frame.width > 1, frame.height > 1, bottom - top > 40 else { break }
            let left = screen.minX + 30
            let right = screen.maxX - 30
            let heightIsGood = frame.midY > top && frame.midY < bottom
            let sideIsGood = frame.midX > left && frame.midX < right
            if heightIsGood && sideIsGood { break }
            // How far the middle is from the good part, to tell afterwards whether the drag brought it closer.
            let missHeightBefore: CGFloat = max(top - frame.midY, frame.midY - bottom, 0)
            let missSideBefore: CGFloat = max(left - frame.midX, frame.midX - right, 0)
            let missBefore: CGFloat = missHeightBefore + missSideBefore
            if heightIsGood {
                // Only its row has to move. The finger goes down in the middle of the screen, on that row.
                let toTheRight = frame.midX > screen.midX
                let start = screenPoint(screen.midX, frame.midY)
                let end = start.withOffset(CGVector(dx: toTheRight ? -170 : 170, dy: 0))
                start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
            } else {
                // The finger goes down near the left edge, clear of the knob of a slider (a drag that starts
                // on it would move the slider, not the list), and moves the list by as much as brings the
                // middle of the control to the middle of the good part, at most what fits on the screen.
                let goal = (top + bottom) / 2
                let x = screen.minX + 40
                if frame.midY >= bottom {
                    // Too low: the list goes up.
                    let low = screen.maxY - 60
                    let distance = min(frame.midY - goal, 240)
                    let start = screenPoint(x, low)
                    let end = screenPoint(x, low - distance)
                    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
                } else {
                    // Too high: the list goes down.
                    let distance = min(goal - frame.midY, max(screen.maxY - 20 - top, 0))
                    let start = screenPoint(x, top)
                    let end = screenPoint(x, top + distance)
                    start.press(forDuration: 0.05, thenDragTo: end, withVelocity: .slow, thenHoldForDuration: 0.4)
                }
            }
            // Held at the end and given time: a list that is still gliding gives a wrong frame.
            Thread.sleep(forTimeInterval: 0.6)
            guard target.exists else { break }
            let moved = target.frame
            let missHeightAfter: CGFloat = max(top - moved.midY, moved.midY - bottom, 0)
            let missSideAfter: CGFloat = max(left - moved.midX, moved.midX - right, 0)
            let missAfter: CGFloat = missHeightAfter + missSideAfter
            // No closer: the list is at its end (a list pulled past its end springs back), or a slider took
            // the drag. Twice in a row ends the search.
            if missAfter > missBefore - 4 {
                stuck += 1
            } else {
                stuck = 0
            }
            tries += 1
        }
    }

    /// `tapInPanel`, but the control is first brought well into view (`revealWellInPanel`). Used for the
    /// controls that came with 1.6. A miss is a failure and a MISSING or HIDDEN picture, and the test goes on.
    private func tapWellInPanel(_ id: String, file: StaticString = #filePath, line: UInt = #line) {
        revealWellInPanel(id)
        tap(id, timeout: 2, file: file, line: line)
    }

    /// True when the time under the preview ("0:04 / 0:09") stays the same for over a second, so the video
    /// is not playing. It shows whole seconds, so a video that plays changes it within that time.
    private func videoStandsStill() -> Bool {
        let time = el("editor.time")
        guard time.exists else { return true }
        let before = time.label
        Thread.sleep(forTimeInterval: 1.2)
        guard time.exists else { return true }
        return time.label == before
    }

    /// Waits until the video stands still, at most `timeout` seconds.
    private func waitUntilStill(timeout: TimeInterval = 20) {
        guard el("editor.time").waitForExistence(timeout: 3) else { return }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if videoStandsStill() { return }
        }
    }

    /// Puts the playhead at the start of clip `index` again: when the video stands still, a tap on its
    /// card. Several steps since 1.6 play part of the video so that the change is seen or heard, and
    /// closing a panel does not stop it. The clip tools work on the clip under the playhead, so without
    /// this they would work on whatever clip the video had reached (Speed and Sound could meet the photo,
    /// which has neither). Before 1.6 nothing moved the playhead after "Cut", so the clip tools always
    /// worked on clip 1, the second part of the first video; this keeps it so.
    private func backToClip(_ index: Int) {
        let id = "clip.\(index)"
        var tries = 0
        while tries < 3 {
            waitUntilStill()
            guard el(id).waitForExistence(timeout: 5) else { return }
            reveal(id, rowPrefix: "clip.")
            settle(0.4)
            tap(id, rowPrefix: "clip.")
            settle(0.8)
            // A tap on a card moves the playhead but does not stop a video that still plays: then once more.
            if videoStandsStill() { return }
            tries += 1
        }
    }

    private func openTool(_ tool: String, file: StaticString = #filePath, line: UInt = #line) -> Bool {
        guard el("tool.more").waitForExistence(timeout: 10) else {
            shot("MISSING-toolrow-before-" + tool)
            XCTFail("the tool row is not there before \(tool)", file: file, line: line)
            return false
        }
        reveal("tool." + tool, rowPrefix: "tool.")
        // Should the drags not bring it into view: the row's own More button moves it three tools on per
        // press and starts again after the end, so every tool comes into view within a round.
        var presses = 0
        while presses < 16 && !isOnScreen(el("tool." + tool), rowPrefix: "tool.") && el("tool.more").exists {
            el("tool.more").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
            Thread.sleep(forTimeInterval: 0.8)
            presses += 1
        }
        Thread.sleep(forTimeInterval: 0.4)
        guard tap("tool." + tool, rowPrefix: "tool.", file: file, line: line) else { return false }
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
        let done = el("panel.done")
        if done.exists {
            done.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        }
        if !el("tool.more").waitForExistence(timeout: 10) {
            shot("MISSING-toolrow")
            XCTFail("the tool row did not come back", file: file, line: line)
        }
    }

    private func dismissKeyboardIfShown() {
        guard app.keyboards.firstMatch.exists else { return }
        let close = el("text.keyboard.close")
        if close.exists, isOnScreen(close) {
            close.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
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
            if button.exists {
                button.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
                return
            }
        }
    }

    private func settle(_ seconds: TimeInterval = 1.0) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// The parts of the walk to run come from WALK: empty or "all" runs every part, a list such as
    /// "visual,filter" only those tools (names as in `openTool`, plus "delete"). The start (Home, the editor,
    /// the ready-made edit) and the end (undo, redo, save, Home) always run, so a short walk still proves
    /// that the video opens and saves. A short walk is how a small change is checked in a few minutes.
    private func wants(_ part: String) -> Bool {
        let raw = (ProcessInfo.processInfo.environment["WALK"] ?? "").trimmingCharacters(in: .whitespaces)
        if raw.isEmpty || raw.lowercased() == "all" { return true }
        return raw.split(separator: ",").contains { $0.trimmingCharacters(in: .whitespaces) == part }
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
            // The simulator swallowed this tap once (CI run 49124702970: Home stayed as it was for 20 s, and
            // the rest of the walk passed). One more tap after 6 quiet seconds; a Help that never opens still
            // fails below.
            if !el("help.close").waitForExistence(timeout: 6), !el("help.close").exists, el("home.help").exists {
                print("SAJILO-UI: Help did not open after 6 s, tapping it once more")
                tap("home.help")
            }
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
        if wants("magic"), openTool("magic") {
            // Since 1.6: "Clear, bright picture" (the polish engine), off for one picture and on again.
            tapWellInPanel("magic.polish.off")
            settle(1.5)
            shot("magic-polish-off")
            tapWellInPanel("magic.polish.on")
            settle(1.0)
            // That card is at the bottom of the panel and the big button at its top.
            revealWellInPanel("magic.apply")
            tapInPanel("magic.apply")
            settle(1.5)
            shot("magic-applied")
            closeTool()
        }
        if wants("template"), openTool("template") {
            tapInPanel("template.birthday")
            settle(2.5)
            shot("style-birthday")
            if isOnScreen(el("editor.play")) { tap("editor.play") }
            closeTool()
        }
        reveal("clip.0", rowPrefix: "clip.")
        tap("clip.0", rowPrefix: "clip.")
        settle(0.8)
        if wants("trim"), openTool("trim") {
            tapInPanel("trim.end.minus")
            tapInPanel("trim.end.minus")
            settle(1.2)
            shot("trim-shortened")
            closeTool()
        }
        if wants("split"), openTool("split") {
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
        if wants("text"), openTool("text") {
            tapInPanel("text.add")
            settle(1.0)
            dismissKeyboardIfShown()
            tapInPanel("text.style.yellow")
            tapInPanel("text.pos.top")
            settle(1.2)
            shot("text-added")
            // Since 1.6: how the text moves. The choice plays the start of the text, so it is seen moving.
            tapWellInPanel("text.motion.pop")
            settle(1.5)
            shot("text-moving")
            closeTool()
        }
        if wants("music"), openTool("music") {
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
            // Since 1.6, in the card of the song in use: where the song starts (5 seconds a press) and a
            // soft start. Each press plays the video from its beginning.
            tapWellInPanel("music.start.plus")
            settle(1.2)
            need("music.start.value", timeout: 5)
            tapWellInPanel("music.softStart")
            settle(1.2)
            shot("music-start-soft")
            closeTool()
        }
        if wants("effects"), openTool("effects") {
            tapInPanel("sfx.applause")
            // choosing a sound glides the list down to "Put it here": let it come to rest
            settle(0.9)
            tapInPanel("sfx.add")
            settle(0.8)
            tapInPanel("sfx.auto")
            settle(1.0)
            shot("sounds-added")
            // Since 1.6: each placed sound can be made louder and moved. Each press plays the stretch around it.
            tapWellInPanel("sfx.louder.0")
            settle(1.0)
            tapWellInPanel("sfx.later.0")
            settle(1.5)
            shot("sound-louder-later")
            closeTool()
        }
        // The steps above played parts of the video. The clip tools below work on the clip under the playhead.
        backToClip(1)
        if wants("filter"), openTool("filter") {
            // Since 1.6 the looks are a grid that scrolls up and down.
            revealWellInPanel("filter.vivid")
            tapInPanel("filter.vivid")
            settle(1.2)
            shot("look-chosen")
            // One of the new looks, then less of it.
            tapWellInPanel("filter.cinema")
            settle(1.2)
            shot("look-cinema")
            tapWellInPanel("filter.strength.minus")
            tapWellInPanel("filter.strength.minus")
            settle(1.2)
            shot("look-less-strong")
            closeTool()
        }
        // Since 1.6: "Effects", things that move over a clip. Falling paper stays on every clip, so the save
        // at the end shows that a video with an effect can be saved.
        if wants("visual"), openTool("visual") {
            tapWellInPanel("visual.confetti")
            settle(2.0)
            shot("effect-confetti")
            tapWellInPanel("visual.glow")
            settle(2.0)
            shot("effect-glow")
            tapWellInPanel("visual.confetti")
            settle(1.0)
            tapWellInPanel("visual.all")
            settle(1.5)
            shot("effect-all-clips")
            closeTool()
        }
        backToClip(1)
        if wants("speed"), openTool("speed") {
            tapInPanel("speed.fast")
            settle(1.5)
            shot("speed-fast")
            closeTool()
        }
        if wants("volume"), openTool("volume") {
            tapInPanel("volume.mute")
            settle(0.8)
            shot("sound-off")
            closeTool()
        }
        if wants("sticker"), openTool("sticker") {
            tapInPanel("sticker.0")
            settle(1.2)
            shot("sticker-added")
            // Since 1.6: how the chosen sticker moves.
            tapWellInPanel("sticker.motion.float")
            settle(1.5)
            shot("sticker-moving")
            closeTool()
        }
        backToClip(1)
        if wants("adjust"), openTool("adjust") {
            tapInPanel("adjust.brightness.plus")
            tapInPanel("adjust.brightness.plus")
            settle(1.2)
            shot("light-brighter")
            closeTool()
        }
        if wants("rotate"), openTool("rotate") {
            tapInPanel("rotate.mirror")
            tapInPanel("rotate.fill")
            settle(1.2)
            shot("turned")
            closeTool()
        }
        if wants("format"), openTool("format") {
            tapInPanel("format.vertical")
            settle(2.0)
            shot("shape-tall")
            closeTool()
        }
        if wants("transition"), openTool("transition") {
            tapInPanel("transition.dissolve")
            settle(1.2)
            shot("blend-soft")
            // Since 1.6: a flash of light, and the picture coming closer. Zoom stays chosen.
            tapWellInPanel("transition.flash")
            settle(1.2)
            tapWellInPanel("transition.zoom")
            settle(1.2)
            shot("blend-zoom")
            closeTool()
        }
        if wants("greenScreen"), openTool("greenScreen") {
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
                // Since 1.6: a cleaner edge, a ready-made picture behind, and the person cut out without a cloth.
                tapWellInPanel("green.edge.plus")
                settle(0.8)
                tapWellInPanel("green.bg.sunset")
                settle(1.5)
                shot("green-sunset")
                tapWellInPanel("green.mode.person")
                settle(2.0)
                shot("green-person")
                tapWellInPanel("green.mode.color")
                settle(1.0)
                revealWellInPanel("green.off")
                tapInPanel("green.off")
                settle(0.8)
            } else {
                shot("MISSING-green.off")
                XCTFail("green screen did not switch on")
            }
            closeTool()
        }
        if wants("voice"), openTool("voice") {
            // No microphone on the simulator and a system question would cover the screen: look only.
            need("voice.record", timeout: 5)
            closeTool()
        }
        if wants("arrange"), openTool("arrange") {
            tapInPanel("arrange.later")
            settle(1.5)
            shot("order-moved")
            closeTool()
        }

        // Delete asks first: look at the question, then keep the clip
        if wants("delete") {
            reveal("tool.delete", rowPrefix: "tool.")
            settle(0.4)
            if tap("tool.delete", rowPrefix: "tool.") {
                if need("tool.delete.no", timeout: 8) {
                    need("tool.delete.yes", timeout: 3)
                    settle(0.5)
                    shot("delete-question")
                    tap("tool.delete.no")
                    settle(0.5)
                }
            }
        }

        // The film strip, undo and redo
        reveal("clip.1", rowPrefix: "clip.")
        settle(0.4)
        tap("clip.1", rowPrefix: "clip.")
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
