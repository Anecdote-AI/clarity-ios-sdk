import Foundation
import XCTest
@testable import ClaritySDK

/// The ticket a Clarity push names (`ticket_id`), read from a remote push or
/// from the SDK's own local notification. Android twin: `PushTicketTest.kt`.
final class PushTicketTests: XCTestCase {

    func testReadsThePositiveIdTheBackendSendsAsAString() {
        XCTAssertEqual(PushTicket.parse("123"), 123)
        XCTAssertEqual(PushTicket.parse(" 42 "), 42)
    }

    func testReadsANumber() {
        XCTAssertEqual(PushTicket.parse(123), 123)
        XCTAssertEqual(PushTicket.parse(NSNumber(value: 77)), 77)
    }

    /// An id the tap cannot use must not stop the tap: it opens the chat
    /// without a ticket, as before.
    func testAnythingElseIsNoTicket() {
        XCTAssertNil(PushTicket.parse(nil))
        XCTAssertNil(PushTicket.parse(""))
        XCTAssertNil(PushTicket.parse("   "))
        XCTAssertNil(PushTicket.parse("0"))
        XCTAssertNil(PushTicket.parse("-5"))
        XCTAssertNil(PushTicket.parse("+5"))
        XCTAssertNil(PushTicket.parse("12a"))
        XCTAssertNil(PushTicket.parse("1.5"))
        XCTAssertNil(PushTicket.parse("99999999999999999999"))
        XCTAssertNil(PushTicket.parse(0))
        XCTAssertNil(PushTicket.parse(-3))
        XCTAssertNil(PushTicket.parse(NSNumber(value: 1.5)))
        XCTAssertNil(PushTicket.parse(["123"]))
    }

    // An announcement's push brings the app forward instead of opening the
    // chat (ACX-2356); a chat message's push still opens its ticket. The keys
    // are the backend's (`app/mobile_push/consts.py`), as APNs delivers them.
    func testAnAnnouncementsPushIsToldApartFromAChatMessages() {
        let post: [AnyHashable: Any] = ["clarity_push": "true", "campaign_message_id": "7", "campaign_kind": "post"]
        let chat: [AnyHashable: Any] = [
            "clarity_push": "true", "campaign_message_id": "8", "campaign_kind": "chat", "ticket_id": "3",
        ]
        let reply: [AnyHashable: Any] = ["clarity_push": "true", "ticket_id": "3"]

        XCTAssertTrue(PushTicket.isCampaignPost(post))
        XCTAssertFalse(PushTicket.isCampaignPost(chat))
        XCTAssertFalse(PushTicket.isCampaignPost(reply))
        XCTAssertTrue(PushTicket.isCampaign(post))
        XCTAssertTrue(PushTicket.isCampaign(chat))
        XCTAssertFalse(PushTicket.isCampaign(reply))
        XCTAssertEqual(PushTicket.campaignMessageId(post), 7)
        XCTAssertEqual(PushTicket.parse(chat[PushTicket.userInfoKey]), 3, "a chat message's tap opens its ticket")
        // A backend from before the kind was sent: not taken for an announcement.
        XCTAssertFalse(PushTicket.isCampaignPost(["campaign_message_id": "7"]))
    }

    func testABlankCampaignIdIsNoCampaign() {
        XCTAssertFalse(PushTicket.isCampaign(["campaign_message_id": "  "]))
        XCTAssertFalse(PushTicket.isCampaign(["campaign_message_id": NSNull()]))
        XCTAssertTrue(PushTicket.isCampaign(["campaign_message_id": 9]))
    }
}

/// The notification a Clarity message is shown as (ACX-2356). Android twin:
/// the `NotificationSlot` cases of `PushTicketTest.kt`.
final class NotificationSlotTests: XCTestCase {

    private let reply: [AnyHashable: Any] = ["clarity_push": "true", "ticket_id": "3"]
    private let post: [AnyHashable: Any] = ["clarity_push": "true", "campaign_message_id": "7", "campaign_kind": "post"]
    private let chat: [AnyHashable: Any] = [
        "clarity_push": "true", "campaign_message_id": "8", "campaign_kind": "chat", "ticket_id": "3",
    ]

    // A campaign push never takes the support reply's notification, nor another
    // campaign's.
    func testACampaignPushNeverTakesTheReplysNotification() {
        XCTAssertEqual(NotificationSlot.of(reply), .reply)
        XCTAssertEqual(NotificationSlot.of(post), .campaign(messageId: 7, post: true))
        XCTAssertEqual(NotificationSlot.of(chat), .campaign(messageId: 8, post: false))
        let identifiers = Set([reply, post, chat].map { NotificationSlot.of($0).identifier })
        XCTAssertEqual(identifiers.count, 3)
        XCTAssertNotEqual(
            NotificationSlot.campaign(messageId: 9, post: true).identifier,
            NotificationSlot.campaign(messageId: 10, post: true).identifier
        )
    }

    // Hosts and earlier SDK versions know the reply's identifier: it stays.
    func testTheReplysIdentifierIsUnchanged() {
        XCTAssertEqual(NotificationSlot.reply.identifier, "clarity-support-message")
    }

    func testACampaignPushWithoutAUsableIdIsStillACampaigns() {
        let slot = NotificationSlot.of(["clarity_push": "true", "campaign_message_id": "x"])
        XCTAssertEqual(slot, .campaign(messageId: nil, post: false))
        XCTAssertNotEqual(slot.identifier, NotificationSlot.reply.identifier)
    }

    // A chat message's notification goes with the chat opening, an
    // announcement's only once it has shown; a session wipe takes both. The
    // reply's and the host app's own are never in the set.
    func testTheChatOpeningKeepsAnnouncementsNotifications() {
        let identifiers = [
            NotificationSlot.reply.identifier,
            NotificationSlot.campaign(messageId: 5, post: false).identifier,
            NotificationSlot.campaign(messageId: 6, post: true).identifier,
            "host-app-reminder",
        ]
        XCTAssertEqual(
            NotificationSlot.campaignIdentifiers(in: identifiers, keepingPosts: true),
            ["clarity-campaign-chat-5"]
        )
        XCTAssertEqual(
            NotificationSlot.campaignIdentifiers(in: identifiers, keepingPosts: false),
            ["clarity-campaign-chat-5", "clarity-campaign-post-6"]
        )
    }

    // The page names the announcement by the push's id: once it has shown,
    // its push — the system's alert, or the SDK's local one — is found and goes.
    func testTheAnnouncementShownFindsItsPush() {
        XCTAssertTrue(NotificationSlot.matchesCampaignPost(post, messageId: 7))
        let local: [AnyHashable: Any] = [
            "clarity_notification": true, "campaign_message_id": "7", "campaign_kind": "post",
        ]
        XCTAssertTrue(NotificationSlot.matchesCampaignPost(local, messageId: 7))

        XCTAssertFalse(NotificationSlot.matchesCampaignPost(post, messageId: 8), "another announcement's")
        XCTAssertFalse(NotificationSlot.matchesCampaignPost(chat, messageId: 8), "a chat message's")
        XCTAssertFalse(NotificationSlot.matchesCampaignPost(reply, messageId: 3))
        XCTAssertFalse(
            NotificationSlot.matchesCampaignPost(["campaign_message_id": "7", "campaign_kind": "post"], messageId: 7),
            "not Clarity's: the host app's own notification"
        )
    }
}
