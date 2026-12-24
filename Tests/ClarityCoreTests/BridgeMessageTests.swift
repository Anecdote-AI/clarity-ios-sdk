import XCTest
@testable import ClaritySDK

final class BridgeMessageTests: XCTestCase {

    /// One assertion shape for every parse case; `nil` = expected parse failure.
    private func assertParse(
        _ json: String,
        _ expected: BridgeMessage?,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        XCTAssertEqual(BridgeMessage.parse(json), expected, file: file, line: line)
    }

    func testPageLoaded() {
        assertParse(#"{"action":"pageLoaded"}"#, .pageLoaded)
    }

    func testPageLoadedErrorWithFullPayload() {
        assertParse(
            #"{"action":"pageLoadedError","error":{"code":503,"message":"boot failed"}}"#,
            .pageLoadedError(code: 503, message: "boot failed")
        )
    }

    func testPageLoadedErrorDefaultsWhenErrorMissing() {
        assertParse(#"{"action":"pageLoadedError"}"#, .pageLoadedError(code: 0, message: "unknown"))
    }

    /// The REAL payload the live-chat page sends when its `session/complete`
    /// is rejected — byte-identical to the literal asserted in
    /// `nativeSdkSessionRejected.test.ts` and `MessageActionTest.kt`. This is
    /// the path a customer hit: without it the SDK could only report a generic
    /// load timeout 15s later.
    func testRejectedSessionPayloadFromTheLiveChatPage() {
        assertParse(
            #"{"action":"pageLoadedError","error":{"code":401,"message":"live chat session was not completed: the identity token was refused (identity_token_invalid) - issue a fresh one before the widget loads"}}"#,
            .pageLoadedError(
                code: 401,
                message: "live chat session was not completed: the identity token was refused "
                    + "(identity_token_invalid) - issue a fresh one before the widget loads"
            )
        )
    }

    func testContentHeightRequiresHeight() {
        assertParse(
            #"{"action":"contentHeightDidChange","height":420.5}"#,
            .contentHeightDidChange(height: 420.5)
        )
        // Android's getDouble throws on absence — parse failure, not zero.
        assertParse(#"{"action":"contentHeightDidChange"}"#, nil)
    }

    /// A message that does not parse may still carry a tool call's
    /// arguments or the customer's words: the log gets its size only.
    func testAnUnparseableMessageIsLoggedWithoutItsText() {
        let raw = #"{"action":"inAppToolCall","callId":"","name":"pay","arguments":{"iban":"DE89370400440532013000"}}"#
        XCTAssertNil(BridgeMessage.parse(raw))

        let line = BridgeMessage.unparseableLogLine(raw)

        XCTAssertFalse(line.contains("DE89"))
        XCTAssertFalse(line.contains("pay"))
        XCTAssertEqual(line, "Failed to parse message (\(raw.utf8.count) bytes)")
    }

    func testClose() {
        assertParse(#"{"action":"close"}"#, .close)
    }

    func testNewMessageDefaultsToEmptyText() {
        assertParse(#"{"action":"newMessage","text":"hi"}"#, .newMessage(text: "hi", ticketId: nil))
        assertParse(#"{"action":"newMessage"}"#, .newMessage(text: "", ticketId: nil))
    }

    // A reply that arrives while the app's chat is connected gets no push: the
    // SDK's own notification stands in, and its tap must open the reply's
    // conversation, not the chat's start (MessageActionTest.kt, same cases).
    func testNewMessageCarriesItsConversation() {
        assertParse(
            #"{"action":"newMessage","text":"It ships today","ticketId":19}"#,
            .newMessage(text: "It ships today", ticketId: 19)
        )
        assertParse(
            #"{"action":"newMessage","text":"hi","ticketId":2.5}"#,
            .newMessage(text: "hi", ticketId: nil)
        )
    }

    func testUnreadCountDefaultsToZero() {
        assertParse(#"{"action":"unreadCountDidChange","count":3}"#, .unreadCountDidChange(count: 3))
        assertParse(#"{"action":"unreadCountDidChange"}"#, .unreadCountDidChange(count: 0))
    }

    func testOpenImageAndLink() {
        assertParse(#"{"action":"openImage","url":"https://x/img.png"}"#, .openImage(url: "https://x/img.png"))
        assertParse(#"{"action":"openLink","url":"https://x/page"}"#, .openLink(url: "https://x/page"))
    }

    /// An html screen asking for the room around the chat window. A bottom
    /// sheet bounds the page at its own height, so `fullScreen` is the only
    /// way a screen can cover the device; `default` gives the host app's own
    /// presentation back. Anything else means the host's presentation too — a
    /// word we do not know is no reason to throw a sheet open over the app.
    /// Same cases as Android's `MessageActionTest`.
    func testPresentationRequestDecodesTheOneWordThatMeansFullScreen() {
        assertParse(
            #"{"action":"requestPresentation","presentation":"fullScreen"}"#,
            .requestPresentation(fullScreen: true)
        )
        assertParse(
            #"{"action":"requestPresentation","presentation":"default"}"#,
            .requestPresentation(fullScreen: false)
        )
        assertParse(
            #"{"action":"requestPresentation"}"#,
            .requestPresentation(fullScreen: false)
        )
        assertParse(
            #"{"action":"requestPresentation","presentation":"sheet"}"#,
            .requestPresentation(fullScreen: false)
        )
    }

    /// The payloads live chat sends during a voice call (`nativeSdkBridge.ts`);
    /// the same literals as Android's `MessageActionTest.kt`.
    func testTheVoiceCallReportsWhatTheAssistantIsDoing() {
        assertParse(
            #"{"action":"voiceCallStatus","state":"speaking","label":"Speaking"}"#,
            .voiceCallStatus(state: "speaking", label: "Speaking")
        )
        assertParse(#"{"action":"collapseVoiceCall"}"#, .collapseVoiceCall)
        assertParse(
            #"{"action":"voiceBubbleSize","width":172,"height":84}"#,
            .voiceBubbleSize(width: 172, height: 84)
        )
        assertParse(#"{"action":"expandVoiceCall"}"#, .expandVoiceCall)
    }

    /// A status without its fields is not a call: an empty state reads as no
    /// call at all (`WidgetVoice`), never as a parse failure.
    func testVoiceCallStatusDefaultsToEmptyFields() {
        assertParse(#"{"action":"voiceCallStatus"}"#, .voiceCallStatus(state: "", label: ""))
        assertParse(
            #"{"action":"voiceCallStatus","state":"ended","label":42}"#,
            .voiceCallStatus(state: "ended", label: "")
        )
    }

    func testUnknownActionPreserved() {
        assertParse(#"{"action":"somethingNew"}"#, .unknown(action: "somethingNew"))
    }

    func testUnparseableInputsReturnNil() {
        assertParse("not json", nil)
        assertParse("{}", nil)
        assertParse(#"{"action":42}"#, nil)
        assertParse(#"[1,2,3]"#, nil)
        assertParse("", nil)
    }

    /// Extra fields must never break parsing (the page may evolve first).
    func testExtraFieldsTolerated() {
        assertParse(#"{"action":"pageLoaded","future":"field"}"#, .pageLoaded)
    }

    // Campaign announcements (ACX-2356): Android twin `MessageActionTest`
    // `theCampaignPostHandshakeDecodes`.
    func testTheCampaignPostHandshakeDecodes() {
        assertParse(#"{"action":"showCampaignPost","messageId":12}"#, .showCampaignPost(messageId: 12))
        // The id only clears the post's notification: a missing or unusable one still asks.
        assertParse(#"{"action":"showCampaignPost"}"#, .showCampaignPost(messageId: nil))
        assertParse(#"{"action":"showCampaignPost","messageId":"x"}"#, .showCampaignPost(messageId: nil))
        assertParse(#"{"action":"showCampaignPost","messageId":-4}"#, .showCampaignPost(messageId: nil))
        assertParse(#"{"action":"campaignPostClosed"}"#, .campaignPostClosed)
    }
}
