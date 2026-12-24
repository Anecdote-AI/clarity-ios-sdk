import XCTest
@testable import ClaritySDK

final class OutboundMessageTests: XCTestCase {

    private func parse(_ json: String) throws -> [String: Any] {
        try XCTUnwrap(JSONEncoding.object(from: json), "not a JSON object: \(json)")
    }

    func testSetDeviceTokenAlwaysCarriesIosPlatform() throws {
        let object = try parse(OutboundMessage.setDeviceToken("abc123"))
        XCTAssertEqual(object["action"] as? String, "setDeviceToken")
        XCTAssertEqual(object["token"] as? String, "abc123")
        // The page defaults a missing platform to "android" — ios must be explicit.
        XCTAssertEqual(object["platform"] as? String, "ios")
    }

    func testSetUserAttributes() throws {
        let object = try parse(OutboundMessage.setAttributes(["plan": "gold"], scope: .user))
        XCTAssertEqual(object["action"] as? String, "setUserAttributes")
        XCTAssertEqual(object["attributes"] as? [String: String], ["plan": "gold"])
    }

    func testSetTicketAttributes() throws {
        let object = try parse(OutboundMessage.setAttributes(["topic": "billing"], scope: .ticket))
        XCTAssertEqual(object["action"] as? String, "setTicketAttributes")
        XCTAssertEqual(object["attributes"] as? [String: String], ["topic": "billing"])
    }

    /// Typed values keep their JSON types through the bridge payload; `.null`
    /// serializes as a JSON null (backend: "remove this key").
    func testSetAttributesTypedValues() throws {
        let object = try parse(OutboundMessage.setAttributes(
            ["seats": 7, "rate": 0.5, "vip": true, "region": ["emea"], "legacy": nil],
            scope: .user
        ))
        let attributes = try XCTUnwrap(object["attributes"] as? [String: Any])
        XCTAssertEqual(attributes["seats"] as? Int, 7)
        XCTAssertEqual(attributes["rate"] as? Double, 0.5)
        XCTAssertEqual(attributes["vip"] as? Bool, true)
        XCTAssertEqual(attributes["region"] as? [String], ["emea"])
        XCTAssertTrue(attributes["legacy"] is NSNull)
    }

    func testLogEvent() throws {
        let object = try parse(OutboundMessage.logEvent(name: "opened_cart", params: ["items": "3"]))
        XCTAssertEqual(object["action"] as? String, "logEvent")
        XCTAssertEqual(object["name"] as? String, "opened_cart")
        XCTAssertEqual(object["params"] as? [String: String], ["items": "3"])
    }

    func testRefreshConversation() throws {
        let object = try parse(OutboundMessage.refreshConversation())
        XCTAssertEqual(object["action"] as? String, "refreshConversation")
        XCTAssertEqual(object.count, 1, "action-only payload — no extra fields")
    }

    func testSendMessage() throws {
        let payload = OutboundMessage.sendMessage("My card is blocked")
        let object = try parse(payload)
        XCTAssertEqual(object["action"] as? String, "sendMessage")
        XCTAssertEqual(object["text"] as? String, "My card is blocked")
        // The customer's words never reach the device log.
        XCTAssertEqual(OutboundMessage.loggableSummary(ofPayload: payload), "sendMessage")
    }

    /// A tapped push opens its conversation; the page reads `ticketId` as a
    /// JSON number and ignores the tap otherwise.
    func testOpenTicketCarriesTheIdAsANumber() throws {
        let object = try parse(OutboundMessage.openTicket(ticketId: 123))
        XCTAssertEqual(object["action"] as? String, "openTicket")
        XCTAssertEqual(object["ticketId"] as? Int, 123)
        XCTAssertNil(object["ticketId"] as? String, "a number, never a string")
        XCTAssertEqual(object.count, 2)
    }

    func testWidgetVisibilityChanged() throws {
        let visible = try parse(OutboundMessage.widgetVisibilityChanged(visible: true))
        XCTAssertEqual(visible["action"] as? String, "widgetVisibilityChanged")
        XCTAssertEqual(visible["visible"] as? Bool, true)

        let hidden = try parse(OutboundMessage.widgetVisibilityChanged(visible: false))
        XCTAssertEqual(hidden["visible"] as? Bool, false)
    }

    /// The page draws the bubble in the corner it is told, spelled as
    /// `NativeSdkVoiceBubbleCorner` (Android's `voiceBubbleCorner`).
    func testVoiceCallCollapsed() throws {
        let collapsed = try parse(
            OutboundMessage.voiceCallCollapsed(true, corner: .bottomEnd, onLeft: false)
        )
        XCTAssertEqual(collapsed["action"] as? String, "voiceCallCollapsed")
        XCTAssertEqual(collapsed["collapsed"] as? Bool, true)
        XCTAssertEqual(collapsed["corner"] as? String, "bottomEnd")
        XCTAssertEqual(collapsed["side"] as? String, "right")

        let opened = try parse(
            OutboundMessage.voiceCallCollapsed(false, corner: .topStart, onLeft: true)
        )
        XCTAssertEqual(opened["collapsed"] as? Bool, false)
        XCTAssertEqual(opened["corner"] as? String, "topStart")
    }

    func testStartVoiceCall() throws {
        let message = try parse(
            OutboundMessage.startVoiceCall(collapsed: true, corner: .topStart, onLeft: true)
        )
        XCTAssertEqual(message["action"] as? String, "startVoiceCall")
        XCTAssertEqual(message["collapsed"] as? Bool, true)
        XCTAssertEqual(message["corner"] as? String, "topStart")
        XCTAssertEqual(message["side"] as? String, "left")
    }

    /// Regression: an LTR app with an Arabic chat put the aura on the inner
    /// side. The page gets the screen edge the bubble is on, whatever the
    /// corner's start and end.
    func testTheSideIsTheScreenEdgeNotTheCorner() throws {
        let rtlHost = try parse(
            OutboundMessage.voiceCallCollapsed(true, corner: .bottomStart, onLeft: false)
        )
        XCTAssertEqual(rtlHost["corner"] as? String, "bottomStart")
        XCTAssertEqual(rtlHost["side"] as? String, "right")
    }

    func testEndVoiceCall() throws {
        XCTAssertEqual(try parse(OutboundMessage.endVoiceCall())["action"] as? String, "endVoiceCall")
    }

    func testDeterministicOutput() {
        XCTAssertEqual(
            OutboundMessage.setAttributes(["b": "2", "a": "1"], scope: .user),
            OutboundMessage.setAttributes(["a": "1", "b": "2"], scope: .user)
        )
    }

    /// The log line built from this must never be able to carry the payload —
    /// device tokens, attribute values and event params live in there.
    func testLoggableSummaryDropsEverySensitiveField() {
        let token = OutboundMessage.setDeviceToken("apns-secret-token")
        XCTAssertEqual(OutboundMessage.loggableSummary(ofPayload: token), "setDeviceToken")

        let attributes = OutboundMessage.setAttributes(["email": "a@b.c"], scope: .user)
        XCTAssertEqual(
            OutboundMessage.loggableSummary(ofPayload: attributes), AttributeScope.user.action
        )
        XCTAssertFalse(OutboundMessage.loggableSummary(ofPayload: attributes).contains("a@b.c"))

        let event = OutboundMessage.logEvent(name: "checkout", params: ["cart": "42"])
        XCTAssertEqual(OutboundMessage.loggableSummary(ofPayload: event), "logEvent")
        XCTAssertFalse(OutboundMessage.loggableSummary(ofPayload: event).contains("checkout"))

        XCTAssertEqual(OutboundMessage.loggableSummary(ofPayload: "not json"), "unknown")
        XCTAssertEqual(OutboundMessage.loggableSummary(ofPayload: #"{"no":"action"}"#), "unknown")
    }

    /// The visibility flag stays in the log: badge/notification timing is
    /// diagnosed from the order of these flips against message delivery, and it
    /// is SDK-generated, never host data.
    func testLoggableSummaryKeepsTheVisibilityFlag() {
        XCTAssertEqual(
            OutboundMessage.loggableSummary(
                ofPayload: OutboundMessage.widgetVisibilityChanged(visible: true)
            ),
            "widgetVisibilityChanged visible=true"
        )
        XCTAssertEqual(
            OutboundMessage.loggableSummary(
                ofPayload: OutboundMessage.widgetVisibilityChanged(visible: false)
            ),
            "widgetVisibilityChanged visible=false"
        )
    }

    // Campaign announcements (ACX-2356), spelled as the page reads them
    // (`NativeSdkInboundAction` in the live-chat `consts.ts`).
    func testTheCampaignPostAnswer() throws {
        let shown = try parse(OutboundMessage.campaignPostShown(shown: true, dismissed: false))
        XCTAssertEqual(shown["action"] as? String, "campaignPostShown")
        XCTAssertEqual(shown["shown"] as? Bool, true)
        XCTAssertEqual(shown["dismissed"] as? Bool, false)
        XCTAssertEqual(shown.count, 3)

        let dismissed = try parse(OutboundMessage.campaignPostShown(shown: false, dismissed: true))
        XCTAssertEqual(dismissed["shown"] as? Bool, false)
        XCTAssertEqual(dismissed["dismissed"] as? Bool, true)
    }

    func testCheckCampaignPostsCarriesOnlyItsAction() throws {
        let object = try parse(OutboundMessage.checkCampaignPosts())
        XCTAssertEqual(object["action"] as? String, "checkCampaignPosts")
        XCTAssertEqual(object.count, 1)
    }

    /// Whether the page was told it is over the app is what a "the post never
    /// showed" question is answered from; SDK-generated, never host data.
    func testLoggableSummaryKeepsTheCampaignPostAnswer() {
        XCTAssertEqual(
            OutboundMessage.loggableSummary(
                ofPayload: OutboundMessage.campaignPostShown(shown: false, dismissed: true)
            ),
            "campaignPostShown shown=false dismissed=true"
        )
    }
}
