import XCTest
@testable import ClaritySDK

/// A press on a button of a screen in the chat (an `in_app_action` step). The
/// press is the customer's consent, so it never gets a card: a tool the app
/// marked sensitive runs only after the app's own security check passed for
/// that press, and the handler learns it was a press. The Android port
/// (`InAppScreenPressTest.kt`) asserts the same, and the page side is
/// `receivePress` in `inAppToolsStore.ts`.
final class InAppScreenPressTests: XCTestCase {

    private final class Harness {
        var sent: [String] = []
        var timers: [(Int, () -> Void)] = []
        var seen: [ClarityToolCall?] = []
        let registry = InAppToolRegistry()
        lazy var runner = InAppToolRunner(
            registry: registry,
            send: { [unowned self] in self.sent.append($0) },
            after: { [unowned self] delay, block in self.timers.append((delay, block)) },
            isPageLoaded: { true },
            log: { _ in }
        )

        func register(_ name: String, sensitive: ClaritySensitiveCategory? = nil, requiresSecurityCheck: Bool = false) {
            _ = registry.register(ClarityTool(
                name: name,
                description: "Does \(name)",
                kind: .action,
                requiresSecurityCheck: requiresSecurityCheck,
                approval: sensitive.map { ClarityToolApproval(sensitive: $0) }
            ) { [unowned self] _, completion in
                self.seen.append(MainActor.assumeIsolated { Clarity.currentToolCall })
                completion(.success(nil))
            })
        }

        func press(_ callId: String, _ name: String) {
            runner.run(
                callId: callId, name: name, kind: .action, arguments: [:], timeoutMs: 30_000, screenPress: true
            )
        }

        func checkForPress(_ name: String, callId: String) {
            runner.securityCheck(requestId: "r1", tools: [name], callIds: [callId], screenPress: true)
        }
    }

    private func checked(passed: Bool, _ outcome: String) -> String {
        #"{"action":"inAppSecurityCheckResult","outcome":"\#(outcome)","passed":\#(passed),"requestId":"r1"}"#
    }

    /// The tool asks for the check itself AND is sensitive: one Face ID is
    /// enough for both, and it is good for one run.
    func testOneCheckLetsAToolWithBothFlagsRun() {
        let harness = Harness()
        harness.register("pay_bill", sensitive: .payment, requiresSecurityCheck: true)
        var asked = 0
        harness.registry.securityCheck = { _, done in
            asked += 1
            done(true)
        }

        harness.checkForPress("pay_bill", callId: "c1")
        harness.press("c1", "pay_bill")

        XCTAssertEqual(asked, 1)
        XCTAssertEqual(harness.seen.count, 1, "the check passed, so it runs: \(harness.sent)")

        harness.press("c1", "pay_bill")
        harness.press("c2", "pay_bill")
        XCTAssertEqual(harness.seen.count, 1, "the pass was spent on its one call")
    }

    // MARK: - Decoding

    func testThePressIsReadFromTheCall() {
        let pressed = BridgeMessage.parse(
            #"{"action":"inAppToolCall","callId":"c1","name":"pay_bill","kind":"action","screenPress":true}"#
        )
        guard case .inAppToolCall(_, _, _, _, _, _, let approval, let screenPress)? = pressed else {
            return XCTFail("not parsed: \(String(describing: pressed))")
        }
        XCTAssertTrue(screenPress)
        XCTAssertNil(approval, "a press carries no approval")

        for raw in [#""#, #","screenPress":false"#, #","screenPress":"yes""#] {
            let message = BridgeMessage.parse(
                #"{"action":"inAppToolCall","callId":"c1","name":"pay_bill","kind":"action""# + raw + "}"
            )
            guard case .inAppToolCall(_, _, _, _, _, _, _, let screenPress)? = message else {
                return XCTFail("not parsed: \(raw)")
            }
            XCTAssertFalse(screenPress, raw)
        }
    }

    func testTheCheckForAPressIsReadFromThePage() {
        XCTAssertEqual(
            BridgeMessage.parse(
                #"{"action":"inAppSecurityCheck","requestId":"r1","tools":["pay_bill"],"callIds":["c1"],"screenPress":true}"#
            ),
            .inAppSecurityCheck(requestId: "r1", tools: ["pay_bill"], callIds: ["c1"], screenPress: true)
        )
    }

    // MARK: - The handler learns it was a press

    func testTheHandlerSeesAPress() {
        let harness = Harness()
        harness.register("rename_device")

        harness.press("c1", "rename_device")

        XCTAssertEqual(harness.seen.map { $0?.screenPress }, [true])
        XCTAssertNil(MainActor.assumeIsolated { Clarity.currentToolCall }, "only while the handler runs")
    }

    func testTheHandlerSeesAnAgentsCallIsNotAPress() {
        let harness = Harness()
        harness.register("rename_device")

        harness.runner.run(callId: "c1", name: "rename_device", kind: .action, arguments: [:], timeoutMs: 30_000)

        XCTAssertEqual(harness.seen.map { $0?.screenPress }, [false])
    }

    // MARK: - A sensitive press needs the app's check

    func testTheCheckRunsForASensitiveToolOnAPressAndSaysItPassed() {
        let harness = Harness()
        harness.register("pay_bill", sensitive: .payment)
        var asked: [[String]] = []
        harness.registry.securityCheck = { request, done in
            asked.append(request.toolNames)
            done(true)
        }

        harness.checkForPress("pay_bill", callId: "c1")
        harness.press("c1", "pay_bill")

        XCTAssertEqual(asked, [["pay_bill"]])
        XCTAssertEqual(harness.sent.first, checked(passed: true, "passed"))
        XCTAssertEqual(harness.seen.map { $0?.screenPress }, [true])
    }

    func testACancelledCheckSaysNotPassed() {
        let harness = Harness()
        harness.register("pay_bill", sensitive: .payment)
        harness.registry.securityCheck = { _, done in done(false) }

        harness.checkForPress("pay_bill", callId: "c1")

        XCTAssertEqual(harness.sent, [checked(passed: false, "not_passed")])
    }

    func testAnAppWithNoCheckSaysUnavailable() {
        let harness = Harness()
        harness.register("pay_bill", sensitive: .payment)

        harness.checkForPress("pay_bill", callId: "c1")

        XCTAssertEqual(harness.sent, [checked(passed: false, "unavailable")])
    }

    /// The SDK does not take the page's word: a sensitive press with no pass
    /// from a check it ran never reaches the handler.
    func testASensitivePressWithoutAPassIsRefused() {
        let harness = Harness()
        harness.register("pay_bill", sensitive: .payment)

        harness.press("c1", "pay_bill")

        XCTAssertEqual(harness.seen.count, 0)
        XCTAssertEqual(
            harness.sent,
            [#"{"action":"inAppToolResult","callId":"c1","error":"security_check_unavailable:payment","status":"error"}"#]
        )
    }

    func testAPassForAnotherPressDoesNotCount() {
        let harness = Harness()
        harness.register("pay_bill", sensitive: .payment)
        harness.registry.securityCheck = { _, done in done(true) }

        harness.checkForPress("pay_bill", callId: "c1")
        harness.press("c2", "pay_bill")

        XCTAssertEqual(harness.seen.count, 0)
    }

    /// The agent's call of the same tool goes through its card, as before:
    /// the press rule does not touch it.
    func testAnAgentsCallOfASensitiveToolIsNotRefusedHere() {
        let harness = Harness()
        harness.register("pay_bill", sensitive: .payment)

        harness.runner.run(callId: "c1", name: "pay_bill", kind: .action, arguments: [:], timeoutMs: 30_000)

        XCTAssertEqual(harness.seen.map { $0?.screenPress }, [false])
    }
}
