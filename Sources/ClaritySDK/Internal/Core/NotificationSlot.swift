import Foundation

/// The notification a Clarity message is shown as (ACX-2356), Android's
/// `NotificationSlot` twin. iOS replaces a notification filed under the same
/// request identifier. A support reply has one, and the newest replaces it; a
/// campaign message has its own per message, so an announcement never takes
/// the place of an unread reply, nor of another campaign's.
///
/// This names the SDK's own local notifications only. A remote alert push the
/// system displayed has an identifier iOS picked, one per push, so it is found
/// by its payload instead (`matchesCampaignPost`). Pure, so `swift test`
/// covers it on Linux.
enum NotificationSlot: Equatable {
    case reply
    /// `messageId` is the push's `campaign_message_id` (nil when unusable);
    /// `post`: the campaign is an announcement.
    case campaign(messageId: Int?, post: Bool)

    /// The reply's identifier, unchanged from the SDK's first release.
    static let replyIdentifier = "clarity-support-message"

    /// A campaign chat message's: read in the chat, it goes when the chat opens.
    static let campaignChatPrefix = "clarity-campaign-chat-"

    /// An announcement's: it goes once the announcement has shown over the app.
    static let campaignPostPrefix = "clarity-campaign-post-"

    var identifier: String {
        switch self {
        case .reply:
            return Self.replyIdentifier
        case let .campaign(messageId, post):
            return (post ? Self.campaignPostPrefix : Self.campaignChatPrefix) + String(messageId ?? 0)
        }
    }

    /// The slot a push's payload is shown in.
    static func of(_ userInfo: [AnyHashable: Any]) -> NotificationSlot {
        guard PushTicket.isCampaign(userInfo) else { return .reply }
        return .campaign(
            messageId: PushTicket.campaignMessageId(userInfo),
            post: PushTicket.isCampaignPost(userInfo)
        )
    }

    /// The identifiers the SDK's local campaign notifications are filed under,
    /// out of `identifiers`: chat messages', and announcements' too unless
    /// `keepingPosts`. A reply's, and the host app's own, are never among them.
    static func campaignIdentifiers(in identifiers: [String], keepingPosts: Bool) -> [String] {
        identifiers.filter {
            $0.hasPrefix(campaignChatPrefix) || (!keepingPosts && $0.hasPrefix(campaignPostPrefix))
        }
    }

    /// Whether a notification's payload is the push of the announcement
    /// `messageId` — a remote alert the system displayed, or the SDK's own
    /// local one (which copies both campaign keys). Showing that announcement
    /// leaves its push nothing to say.
    static func matchesCampaignPost(_ userInfo: [AnyHashable: Any], messageId: Int) -> Bool {
        let isClarity = Clarity.isClarityPush(userInfo: userInfo)
            || (userInfo[localMarkerKey] as? Bool) == true
        return isClarity
            && PushTicket.isCampaignPost(userInfo)
            && PushTicket.campaignMessageId(userInfo) == messageId
    }

    /// The marker in the userInfo of the SDK's own local notifications
    /// (`NotificationHelper.userInfoMarkerKey`).
    static let localMarkerKey = "clarity_notification"
}
