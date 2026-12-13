import XCTest

/// Hands for the maintainer's PC: taps and reads in any app on the phone, one small command at a time.
///
/// This test does nothing unless it is started with HANDS=1, which only the PC tool does (over USB, the
/// same way the walk-through is started). It then waits for command files in its own Documents/hands/in
/// folder, does what each one says and writes the answer into Documents/hands/out. The PC pushes and
/// pulls those files over the cable. In CI and in the walk-through it is skipped at once.
///
/// A command is a small JSON object with "op": app, list, tree, tap, press, tapAt, drag, read, type,
/// home, shot, wait, quit. It never knows a passcode and it ends by itself after HANDS_SECONDS.
final class HandsUITests: XCTestCase {
    private var current: XCUIApplication?

    func testHands() throws {
        let env = ProcessInfo.processInfo.environment
        guard env["HANDS"] == "1" else {
            throw XCTSkip("Hands are only used from the PC, with HANDS=1.")
        }
        continueAfterFailure = true
        let seconds = Double(env["HANDS_SECONDS"] ?? "") ?? 900
        let fileManager = FileManager.default
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first else {
            XCTFail("no Documents folder")
            return
        }
        let base = documents.appendingPathComponent("hands", isDirectory: true)
        let inbox = base.appendingPathComponent("in", isDirectory: true)
        let outbox = base.appendingPathComponent("out", isDirectory: true)
        try? fileManager.removeItem(at: base)
        try fileManager.createDirectory(at: inbox, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: outbox, withIntermediateDirectories: true)
        write(["ok": true, "ready": true], to: outbox.appendingPathComponent("ready.json"))
        print("SAJILO-HANDS: ready")

        let end = Date().addingTimeInterval(seconds)
        var next = 1
        while Date() < end {
            let file = inbox.appendingPathComponent("\(next).json")
            guard let data = try? Data(contentsOf: file), !data.isEmpty,
                  let object = try? JSONSerialization.jsonObject(with: data),
                  let command = object as? [String: Any] else {
                Thread.sleep(forTimeInterval: 0.2)
                continue
            }
            let op = command["op"] as? String ?? ""
            print("SAJILO-HANDS: \(next) \(op)")
            var answer = run(op, command, outbox: outbox, index: next)
            answer["n"] = next
            write(answer, to: outbox.appendingPathComponent("\(next).json"))
            next += 1
            if op == "quit" { break }
        }
        print("SAJILO-HANDS: finished")
    }

    // MARK: - Commands

    private func run(_ op: String, _ command: [String: Any], outbox: URL, index: Int) -> [String: Any] {
        switch op {
        case "app":
            let bundle = command["bundle"] as? String ?? ""
            if bundle.isEmpty { return failure("no bundle given") }
            let app = XCUIApplication(bundleIdentifier: bundle)
            if (command["activate"] as? Bool) ?? true { app.activate() }
            current = app
            return ["ok": true, "state": Int(app.state.rawValue)]
        case "list":
            return list(command)
        case "tree":
            guard let app = current else { return failure("no app chosen") }
            return ["ok": true, "tree": app.debugDescription]
        case "tap":
            return touch(command, long: false)
        case "press":
            return touch(command, long: true)
        case "tapAt":
            guard let app = current else { return failure("no app chosen") }
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let point = origin.withOffset(CGVector(dx: double(command["x"]), dy: double(command["y"])))
            point.tap()
            return ["ok": true]
        case "drag":
            guard let app = current else { return failure("no app chosen") }
            let origin = app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            let from = origin.withOffset(CGVector(dx: double(command["x1"]), dy: double(command["y1"])))
            let to = origin.withOffset(CGVector(dx: double(command["x2"]), dy: double(command["y2"])))
            from.press(forDuration: double(command["hold"], 0.05), thenDragTo: to)
            return ["ok": true]
        case "read":
            guard let target = find(command) else { return failure("no app chosen") }
            guard target.waitForExistence(timeout: double(command["wait"], 3)) else {
                return failure("no such element")
            }
            let frame = target.frame
            let value: String = target.value.map { "\($0)" } ?? ""
            return ["ok": true, "label": target.label, "id": target.identifier, "value": value,
                    "enabled": target.isEnabled, "selected": target.isSelected,
                    "x": clean(frame.minX), "y": clean(frame.minY), "w": clean(frame.width), "h": clean(frame.height)]
        case "type":
            guard let app = current else { return failure("no app chosen") }
            app.typeText(command["text"] as? String ?? "")
            return ["ok": true]
        case "home":
            XCUIDevice.shared.press(.home)
            return ["ok": true]
        case "shot":
            let file = outbox.appendingPathComponent("shot-\(index).png")
            do {
                try XCUIScreen.main.screenshot().pngRepresentation.write(to: file, options: .atomic)
                return ["ok": true, "file": file.lastPathComponent]
            } catch {
                return failure("no picture: \(error.localizedDescription)")
            }
        case "wait":
            Thread.sleep(forTimeInterval: min(double(command["seconds"], 1), 30))
            return ["ok": true]
        case "quit":
            return ["ok": true, "bye": true]
        default:
            return failure("unknown op: \(op)")
        }
    }

    /// Everything on the screen that has a name, an identifier or a value, from one snapshot.
    private func list(_ command: [String: Any]) -> [String: Any] {
        guard let app = current else { return failure("no app chosen") }
        let snapshot: XCUIElementSnapshot
        do {
            snapshot = try app.snapshot()
        } catch {
            return failure("no snapshot: \(error.localizedDescription)")
        }
        let wanted = (command["contains"] as? String ?? "").lowercased()
        let everything = (command["all"] as? Bool) ?? false
        var rows: [[String: Any]] = []
        walk(snapshot, depth: 0, wanted: wanted, everything: everything, into: &rows)
        return ["ok": true, "count": rows.count, "rows": rows]
    }

    private func walk(_ node: XCUIElementSnapshot, depth: Int, wanted: String, everything: Bool,
                      into rows: inout [[String: Any]]) {
        if rows.count >= 600 { return }
        let label = String(node.label.prefix(200))
        let identifier = String(node.identifier.prefix(120))
        let rawValue: String = node.value.map { "\($0)" } ?? ""
        let value = String(rawValue.prefix(200))
        let named = !label.isEmpty || !identifier.isEmpty || !value.isEmpty
        let matches = wanted.isEmpty || label.lowercased().contains(wanted)
            || identifier.lowercased().contains(wanted) || value.lowercased().contains(wanted)
        if (named || everything) && matches {
            let frame = node.frame
            let row: [String: Any] = [
                "d": depth,
                "t": Int(node.elementType.rawValue),
                "label": label,
                "id": identifier,
                "value": value,
                "x": clean(frame.minX), "y": clean(frame.minY), "w": clean(frame.width), "h": clean(frame.height),
                "enabled": node.isEnabled,
                "selected": node.isSelected,
            ]
            rows.append(row)
        }
        for child in node.children {
            walk(child, depth: depth + 1, wanted: wanted, everything: everything, into: &rows)
        }
    }

    private func touch(_ command: [String: Any], long: Bool) -> [String: Any] {
        guard let target = find(command) else { return failure("no app chosen") }
        guard target.waitForExistence(timeout: double(command["wait"], 3)) else {
            return failure("no such element")
        }
        // Read everything before the touch: a menu item is gone once it has been tapped, and asking a vanished
        // element for its label ends the whole test.
        let frame = target.frame
        let label = target.label
        let point = target.coordinate(withNormalizedOffset: CGVector(dx: double(command["dx"], 0.5),
                                                                     dy: double(command["dy"], 0.5)))
        if long {
            point.press(forDuration: double(command["seconds"], 1.0))
        } else {
            point.tap()
        }
        return ["ok": true, "label": label,
                "x": clean(frame.minX), "y": clean(frame.minY), "w": clean(frame.width), "h": clean(frame.height)]
    }

    // MARK: - Helpers

    private func find(_ command: [String: Any]) -> XCUIElement? {
        guard let app = current else { return nil }
        var found = app.descendants(matching: elementType(command["type"] as? String ?? "any"))
        if let identifier = command["id"] as? String, !identifier.isEmpty {
            found = found.matching(NSPredicate(format: "identifier == %@", identifier))
        }
        if let label = command["label"] as? String, !label.isEmpty {
            found = found.matching(NSPredicate(format: "label ==[c] %@", label))
        }
        if let part = command["contains"] as? String, !part.isEmpty {
            found = found.matching(NSPredicate(format: "label CONTAINS[c] %@", part))
        }
        return found.element(boundBy: Int(double(command["index"])))
    }

    private func elementType(_ name: String) -> XCUIElement.ElementType {
        switch name {
        case "button": return .button
        case "switch": return .`switch`
        case "toggle": return .toggle
        case "text": return .staticText
        case "cell": return .cell
        case "field": return .textField
        case "image": return .image
        case "other": return .other
        case "link": return .link
        case "alert": return .alert
        case "sheet": return .sheet
        case "table": return .table
        case "collection": return .collectionView
        case "scroll": return .scrollView
        case "nav": return .navigationBar
        case "tabbar": return .tabBar
        default: return .any
        }
    }

    private func double(_ value: Any?, _ fallback: Double = 0) -> Double {
        if let number = value as? NSNumber { return number.doubleValue }
        if let text = value as? String, let parsed = Double(text) { return parsed }
        return fallback
    }

    private func clean(_ value: CGFloat) -> Double {
        let number = Double(value)
        return number.isFinite ? (number * 10).rounded() / 10 : 0
    }

    private func failure(_ text: String) -> [String: Any] {
        ["ok": false, "error": text]
    }

    private func write(_ object: [String: Any], to url: URL) {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            try? Data("{\"ok\":false,\"error\":\"the answer could not be written\"}".utf8).write(to: url, options: .atomic)
            return
        }
        try? data.write(to: url, options: .atomic)
    }
}
