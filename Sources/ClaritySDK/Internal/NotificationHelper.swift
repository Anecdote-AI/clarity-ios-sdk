#if canImport(UIKit)
import Foundation
import UserNotifications

/// Local "new support message" notification, shown when an agent reply
/// arrives while the widget is hidden. Port of Android's NotificationHelper:
/// a SINGLE constant identifier so a newer reply replaces the previous
/// notification in place (no stacking), and the SDK NEVER prompts for
/// notification permission — that is the host app's decision; without
/// authorization this is a silent no-op.
///
/// A campaign message (ACX-2356) is filed under its own identifier per
/// message (`NotificationSlot`), so it never replaces an unread reply, nor
/// another campaign's.
enum NotificationHelper {

    static let notificationIdentifier = NotificationSlot.replyIdentifier
    /// Marker in userInfo so `Clarity.handleNotificationResponse` can route taps.
    static let userInfoMarkerKey = NotificationSlot.localMarkerKey

    /// Bumped by a cancel, captured by `showNewMessage`, re-checked before
    /// the request is filed — one counter per kind of notification (reply,
    /// campaign chat message, announcement). `getNotificationSettings` answers
    /// asynchronously, so without this a cancel landing in that window (agent
    /// reply immediately followed by opening the widget, `resetSession()` or
    /// an identity switch) would be undone by the pending `add` — notifying
    /// over a visible widget, or showing the previous user's message preview
    /// to the new one. Only ever touched on the main thread.
    private static var generations: [String: Int] = [:]

    private static let replyKind = "reply"
    private static let campaignChatKind = "campaignChat"
    private static let campaignPostKind = "campaignPost"

    private static func kind(of slot: NotificationSlot) -> String {
        switch slot {
        case .reply: return replyKind
        case let .campaign(_, post): return post ? campaignPostKind : campaignChatKind
        }
    }

    private static func bump(_ kinds: [String]) {
        kinds.forEach { generations[$0, default: 0] += 1 }
    }

    /// Safe from any thread: `Clarity.handlePush` forwards straight from the
    /// host's push handler, so the generation bookkeeping hops to main first.
    /// - Parameter language: `ClarityConfig.language`; the title and the
    ///   fallback body follow it like the chat does (`NativeStrings`).
    /// - Parameter ticketId: the push's conversation (`PushTicket`), kept in
    ///   userInfo so a tap opens the chat at it.
    /// - Parameter slot: the notification it is shown as
    ///   (`NotificationSlot.of`); a campaign's keeps both campaign keys in
    ///   userInfo, so its tap is routed as the push's would be.
    static func showNewMessage(
        _ text: String,
        language: String?,
        ticketId: Int? = nil,
        slot: NotificationSlot = .reply
    ) {
        MainThread.run {
            let slotKind = kind(of: slot)
            let issuedGeneration = generations[slotKind, default: 0]
            let center = UNUserNotificationCenter.current()
            center.getNotificationSettings { settings in
                guard settings.authorizationStatus == .authorized
                    || settings.authorizationStatus == .provisional
                else { return }

                let content = UNMutableNotificationContent()
                content.title = NativeStrings.text(.notificationTitle, language: language)
                content.body = text.isEmpty
                    ? NativeStrings.text(.notificationFallbackBody, language: language)
                    : text
                content.sound = .default
                var userInfo: [AnyHashable: Any] = [userInfoMarkerKey: true]
                if let ticketId {
                    userInfo[PushTicket.userInfoKey] = String(ticketId)
                }
                if case let .campaign(messageId, post) = slot {
                    if let messageId {
                        userInfo[PushTicket.campaignMessageKey] = String(messageId)
                    }
                    userInfo[PushTicket.campaignKindKey] = post
                        ? PushTicket.campaignKindPost
                        : PushTicket.campaignKindChat
                }
                content.userInfo = userInfo
                content.interruptionLevel = .active

                let request = UNNotificationRequest(
                    identifier: slot.identifier,
                    content: content,
                    trigger: nil
                )
                MainThread.run {
                    guard issuedGeneration == generations[slotKind, default: 0] else { return }
                    center.add(request, withCompletionHandler: nil)
                }
            }
        }
    }

    /// The reply's notification.
    static func cancel() {
        MainThread.run {
            bump([replyKind])
            remove(identifiers: [notificationIdentifier])
        }
    }

    /// The notification a tap came from, and only it: an announcement's tap
    /// must not clear an unread reply's.
    static func cancel(identifier: String) {
        MainThread.run {
            remove(identifiers: [identifier])
        }
    }

    /// The SDK's own campaign notifications: chat messages' (read in the chat,
    /// they go when it opens, as a reply's does), and announcements' too
    /// unless `keepingPosts` — an announcement is not read in the chat, and
    /// its notification stays until it has shown, or the session it belongs
    /// to ends.
    static func cancelCampaigns(keepingPosts: Bool) {
        MainThread.run {
            bump(keepingPosts ? [campaignChatKind] : [campaignChatKind, campaignPostKind])
            let center = UNUserNotificationCenter.current()
            center.getPendingNotificationRequests { requests in
                let ids = NotificationSlot.campaignIdentifiers(
                    in: requests.map(\.identifier), keepingPosts: keepingPosts
                )
                if !ids.isEmpty { center.removePendingNotificationRequests(withIdentifiers: ids) }
            }
            center.getDeliveredNotifications { notifications in
                let ids = NotificationSlot.campaignIdentifiers(
                    in: notifications.map(\.request.identifier), keepingPosts: keepingPosts
                )
                if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
            }
        }
    }

    /// The announcement `messageId` has shown over the app: its push has
    /// nothing left to say. Both kinds go — the SDK's local one, filed under
    /// the announcement's identifier, and the alert the system displayed,
    /// whose identifier iOS picked, found by its payload.
    static func cancelCampaignPost(messageId: Int) {
        MainThread.run {
            bump([campaignPostKind])
            remove(identifiers: [NotificationSlot.campaign(messageId: messageId, post: true).identifier])
            let center = UNUserNotificationCenter.current()
            center.getDeliveredNotifications { notifications in
                let ids = notifications
                    .filter {
                        NotificationSlot.matchesCampaignPost(
                            $0.request.content.userInfo, messageId: messageId
                        )
                    }
                    .map(\.request.identifier)
                if !ids.isEmpty { center.removeDeliveredNotifications(withIdentifiers: ids) }
            }
        }
    }

    private static func remove(identifiers: [String]) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}
#endif
