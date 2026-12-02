import XCTest
@testable import SwitchboardCore

final class YAMLTests: XCTestCase {
    func testBlockStructures() throws {
        let yaml = """
        # comment
        services:
          - name: Web   # trailing comment
            command: python3 -m http.server 8000
            env:
              A: "1"
              B: it's
          -   name: 'Two'
              tags: [a, "b c", ~]
        empty:
        list:
        - x
        - y
        """
        let root = try YAML.parse(yaml)
        guard case .sequence(let services)? = root["services"] else { return XCTFail("no services") }
        XCTAssertEqual(services.count, 2)
        XCTAssertEqual(services[0]["name"], .scalar("Web"))
        XCTAssertEqual(services[0]["command"], .scalar("python3 -m http.server 8000"))
        XCTAssertEqual(services[0]["env"]?["A"], .scalar("1"))
        XCTAssertEqual(services[0]["env"]?["B"], .scalar("it's"))
        XCTAssertEqual(services[1]["name"], .scalar("Two"))
        XCTAssertEqual(services[1]["tags"], .sequence([.scalar("a"), .scalar("b c"), .null]))
        XCTAssertEqual(root["empty"], .null)
        XCTAssertEqual(root["list"], .sequence([.scalar("x"), .scalar("y")]))
    }

    func testScalarsAndQuotes() throws {
        let yaml = #"""
        url: http://localhost:8000/a#b
        hash: "echo # not a comment"
        single: 'it''s'
        escapes: "a\tb\n\"c\" é"
        colon: "key: value"
        flow: { NODE_ENV: development, "X Y": 'z', EMPTY: }
        nested: { a: [1, 2], b: {c: d} }
        """#
        let root = try YAML.parse(yaml)
        XCTAssertEqual(root["url"], .scalar("http://localhost:8000/a#b"))
        XCTAssertEqual(root["hash"], .scalar("echo # not a comment"))
        XCTAssertEqual(root["single"], .scalar("it's"))
        XCTAssertEqual(root["escapes"], .scalar("a\tb\n\"c\" é"))
        XCTAssertEqual(root["colon"], .scalar("key: value"))
        XCTAssertEqual(root["flow"]?["NODE_ENV"], .scalar("development"))
        XCTAssertEqual(root["flow"]?["X Y"], .scalar("z"))
        XCTAssertEqual(root["flow"]?["EMPTY"], .null)
        XCTAssertEqual(root["nested"]?["a"], .sequence([.scalar("1"), .scalar("2")]))
        XCTAssertEqual(root["nested"]?["b"]?["c"], .scalar("d"))
    }

    func testEmptyDocument() throws {
        XCTAssertEqual(try YAML.parse(""), .null)
        XCTAssertEqual(try YAML.parse("# only a comment\n\n"), .null)
    }

    func testErrorsReportLineNumbers() {
        assertError("a: 1\n\tb: 2", line: 2, contains: "tabs")
        assertError("a: 1\n  b: 2", line: 2, contains: "indentation")
        assertError("a: 1\na: 2", line: 2, contains: "Duplicate")
        assertError("a: |\n  text", line: 1, contains: "Block scalars")
        assertError("a: \"open", line: 1, contains: "closing")
        assertError("a: {b: c", line: 1, contains: "Expected")
        assertError("a: 1\n- b", line: 2, contains: "list item")
        assertError("a: \"x\" y", line: 1, contains: "after value")
    }

    private func assertError(_ yaml: String, line: Int, contains text: String, file: StaticString = #filePath, lineNo: UInt = #line) {
        do {
            _ = try YAML.parse(yaml)
            XCTFail("expected error for \(yaml.debugDescription)", file: file, line: lineNo)
        } catch let error as YAMLError {
            XCTAssertEqual(error.line, line, "\(error)", file: file, line: lineNo)
            XCTAssertTrue(error.message.localizedCaseInsensitiveContains(text), "\(error)", file: file, line: lineNo)
        } catch {
            XCTFail("unexpected \(error)", file: file, line: lineNo)
        }
    }
}

final class ConfigTests: XCTestCase {
    func testSampleParses() throws {
        let services = try SwitchboardConfig.parse(SwitchboardConfig.sample, homeDirectory: "/Users/me")
        XCTAssertEqual(services, [
            ServiceConfig(name: "Python web server", command: "python3 -m http.server 8000",
                          url: URL(string: "http://localhost:8000"), workingDirectory: "/Users/me"),
        ])
    }

    func testAllKeys() throws {
        let yaml = """
        services:
          - name: Jupyter
            command: jupyter lab --no-browser
            url: http://localhost:8888/lab
            cwd: ~/notebooks
            env: { PYTHONUNBUFFERED: "1", EMPTY: }
            autostart: yes
          - name: Worker
            command: celery -A app worker
            cwd: /srv/app
        """
        let services = try SwitchboardConfig.parse(yaml, homeDirectory: "/Users/me")
        XCTAssertEqual(services[0].url?.absoluteString, "http://localhost:8888/lab")
        XCTAssertEqual(services[0].workingDirectory, "/Users/me/notebooks")
        XCTAssertEqual(services[0].environment, ["PYTHONUNBUFFERED": "1", "EMPTY": ""])
        XCTAssertTrue(services[0].autostart)
        XCTAssertNil(services[1].url)
        XCTAssertEqual(services[1].workingDirectory, "/srv/app")
        XCTAssertFalse(services[1].autostart)
    }

    func testEmptyServices() throws {
        XCTAssertEqual(try SwitchboardConfig.parse(""), [])
        XCTAssertEqual(try SwitchboardConfig.parse("services:\n"), [])
    }

    func testConfigErrors() {
        assertConfigError("- a", contains: "services:")
        assertConfigError("other: 1", contains: "Missing")
        assertConfigError("services: x", contains: "must be a list")
        assertConfigError("services:\n  - command: ls", contains: "missing \"name\"")
        assertConfigError("services:\n  - name: A", contains: "missing \"command\"")
        assertConfigError("services:\n  - name: A\n    command: ls\n    comand: x", contains: "unknown key \"comand\"")
        assertConfigError("services:\n  - name: A\n    command: ls\n    url: file:///etc/passwd", contains: "http")
        assertConfigError("services:\n  - name: A\n    command: ls\n    url: javascript:alert(1)", contains: "http")
        assertConfigError("services:\n  - name: A\n    command: ls\n    port: 99999", contains: "port")
        assertConfigError("services:\n  - name: A\n    command: ls\n    port: 1\n    url: http://a", contains: "not both")
        assertConfigError("services:\n  - name: A\n    command: ls\n    autostart: maybe", contains: "true or false")
        assertConfigError("services:\n  - name: A\n    command: ls\n    env: [a]", contains: "env")
        assertConfigError("services:\n  - name: A\n    command: ls\n  - name: A\n    command: pwd", contains: "Two services")
    }

    private func assertConfigError(_ yaml: String, contains text: String, file: StaticString = #filePath, line: UInt = #line) {
        do {
            _ = try SwitchboardConfig.parse(yaml)
            XCTFail("expected error for \(yaml.debugDescription)", file: file, line: line)
        } catch {
            XCTAssertTrue(error.localizedDescription.contains(text), "\(error.localizedDescription)", file: file, line: line)
        }
    }
}
