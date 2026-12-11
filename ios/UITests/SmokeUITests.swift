import XCTest

/// Placeholder: proves that the UI test target launches the app on the simulator and that
/// screenshots reach the CI artifact. Replaced by the real walk through the editor.
final class SmokeUITests: XCTestCase {
    private var shotIndex = 0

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

    func testLaunch() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 120))
        shot("launch")
    }
}
