import Foundation

/// JSON builders for the native→page direction, delivered by evaluating
/// `window.ClarityBridge.onMessage("<json>")` in the widget WebView.
///
/// The page-side handler is `handleMessageFromNativeSdk` in
/// `anecdote-live-chat/src/utils/nativeSdkBridge.ts`.
enum OutboundMessage {

    /// One builder for both attribute scopes — identical payload shape,
    /// scope-tagged action. Values serialize as their JSON types; `.null`
    /// becomes a JSON null, which the backend treats as "remove this key".
    ///
    /// Callers must pass finite values only: a NaN/inf would make
    /// `JSONSerialization` reject the whole payload, downgrading it to
    /// action-only. The engine sanitizes once when it stores attributes
    /// (`droppingNonFiniteValues`), and everything sent here — direct send
    /// and pageLoaded flush alike — comes from that store.
    static func setAttributes(
        _ attributes: [String: ClarityAttributeValue], scope: AttributeScope
    ) -> String {
        payload(
            action: scope.action,
            fields: ["attributes": attributes.mapValues { $0.jsonValue }]
        )
    }

    static func logEvent(name: String, params: [String: String]) -> String {
        payload(action: "logEvent", fields: ["name": name, "params": params])
    }

    /// `platform` is always sent explicitly: the page-side handler defaults a
    /// missing platform to `"android"` (nativeSdkBridge.ts) — an iOS token
    /// registered under the wrong platform would break push routing later.
    static func setDeviceToken(_ token: String) -> String {
        payload(action: "setDeviceToken", fields: ["token": token, "platform": ClarityPlatform.identifier])
    }

    static func widgetVisibilityChanged(visible: Bool) -> String {
        payload(action: "widgetVisibilityChanged", fields: ["visible": visible])
    }

    /// The call collapsed to its bubble in this corner (the page then draws
    /// only the bubble), or opened again. Spelling: `NativeSdkVoiceBubbleCorner`.
    ///
    /// `side` is the screen edge the bubble is against (`onLeft`), for the
    /// page: the chat's language may run the other way from the app, and the
    /// app's own views may run the other way from the app's language.
    static func voiceCallCollapsed(
        _ collapsed: Bool, corner: ClarityVoiceBubblePosition, onLeft: Bool
    ) -> String {
        payload(
            action: "voiceCallCollapsed",
            fields: [
                "collapsed": collapsed, "corner": pageCorner(corner),
                "side": onLeft ? "left" : "right",
            ]
        )
    }

    /// The host app asked for the voice assistant straight away: the page opens
    /// a conversation and starts a call in it, collapsed to the bubble in this
    /// corner from the start when `collapsed`.
    static func startVoiceCall(
        collapsed: Bool, corner: ClarityVoiceBubblePosition, onLeft: Bool
    ) -> String {
        payload(
            action: "startVoiceCall",
            fields: [
                "collapsed": collapsed, "corner": pageCorner(corner),
                "side": onLeft ? "left" : "right",
            ]
        )
    }

    /// The host closed the widget while its call was a bubble: the call ends.
    static func endVoiceCall() -> String {
        payload(action: "endVoiceCall", fields: [:])
    }

    private static func pageCorner(_ position: ClarityVoiceBubblePosition) -> String {
        switch position {
        case .topStart: return "topStart"
        case .topEnd: return "topEnd"
        case .bottomStart: return "bottomStart"
        case .bottomEnd: return "bottomEnd"
        }
    }

    /// The customer tapped a push about this conversation: the page switches
    /// the chat to it, or keeps its normal start when the session cannot read
    /// it. `ticketId` is a JSON number (`openTicket` in nativeSdkBridge.ts).
    static func openTicket(ticketId: Int) -> String {
        payload(action: "openTicket", fields: ["ticketId": ticketId])
    }

    /// Host-requested on-demand sync: the page refetches the conversation
    /// events, so the latest ticket state (status + any missed replies) flows
    /// through the normal reporting path.
    static func refreshConversation() -> String {
        payload(action: "refreshConversation", fields: [:])
    }

    /// `Clarity.show(message:)`: the page sends `text` as the customer's
    /// message once a chat can take it. Never logged (`loggableFields`).
    static func sendMessage(_ text: String) -> String {
        payload(action: "sendMessage", fields: ["text": text])
    }

    /// The answer to the page's `showCampaignPost`, and any later change
    /// (ACX-2356): `shown` is whether the page is over the app now — the page
    /// draws the card only after `true`, so it is sent only once the overlay is
    /// really on screen. `dismissed`: the customer took it off natively (the
    /// VoiceOver escape gesture), which the page reports as a dismissal.
    static func campaignPostShown(shown: Bool, dismissed: Bool) -> String {
        payload(action: "campaignPostShown", fields: ["shown": shown, "dismissed": dismissed])
    }

    /// Something may have brought a campaign announcement (the app came back
    /// to the foreground, a campaign push arrived or was tapped): the page asks
    /// for its campaign messages again.
    static func checkCampaignPosts() -> String {
        payload(action: "checkCampaignPosts", fields: [:])
    }

    /// Fields that may appear in a log line: SDK-generated, never
    /// host-supplied. `visible` is load-bearing for diagnosis — unread-badge
    /// and notification timing questions are answered by the order of the
    /// visibility flips against message delivery, and an action name alone
    /// cannot answer them. `shown`/`dismissed` answer the same for a campaign
    /// announcement over the app.
    private static let loggableFields = ["visible", "collapsed", "corner", "side", "shown", "dismissed"]

    /// The loggable form of a payload built above: the action name plus the
    /// allowlisted fields, and NOTHING else. The payloads carry the APNs device
    /// token, host-supplied attribute values and event params; `ClarityLog`
    /// writes to the device console, which ends up in any sysdiagnose the
    /// customer collects, so logging a whole payload would leak that data.
    static func loggableSummary(ofPayload payload: String) -> String {
        guard let data = payload.data(using: .utf8),
              let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let action = object["action"] as? String
        else { return "unknown" }

        let extras: [String] = loggableFields.compactMap { key in
            guard let value = object[key] else { return nil }
            if let flag = value as? Bool { return "\(key)=\(flag)" }
            return "\(key)=\(value)"
        }
        return ([action] + extras).joined(separator: " ")
    }

    private static func payload(action: String, fields: [String: Any]) -> String {
        var object: [String: Any] = fields
        object["action"] = action
        return JSONEncoding.string(fromJSONObject: object) ?? #"{"action":"\#(action)"}"#
    }
}
