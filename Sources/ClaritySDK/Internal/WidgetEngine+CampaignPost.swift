#if canImport(UIKit)
import UIKit
import WebKit

/// `WidgetEngine`'s campaign half (ACX-2356): a campaign announcement
/// ("post") shows over the host app, never in the chat. The page decides
/// what to show and asks (`showCampaignPost`); the engine decides whether it
/// can be shown now (`CampaignPostStart`) and lays the page over the app
/// (`CampaignPostHost`), answering `campaignPostShown`. It tells the page
/// when to look again (`checkCampaignPosts`): the page loaded, the app came
/// back to the foreground, a campaign push arrived, or an announcement's push
/// was tapped. Android twin: the campaign part of `WidgetWebViewController`.
extension WidgetEngine {

    private static let campaignPostWatchdog: TimeInterval = 2.0
    private static let pageWakeDuration: TimeInterval = 1.5

    /// The overlay's answers, and the app's comings back. Once, at init.
    func installCampaignPostHooks() {
        guard lifecycleObservers.isEmpty else { return }
        // A campaign announcement over the app: the page draws its card once
        // it is there, and shows its chat again once it is off.
        CampaignPostHost.onShown = { [weak self] in
            guard let self else { return }
            // The off-screen host the WebView came from is empty now.
            WarmupHost.releaseIfEmpty()
            // Seen in the app: its push, still in the list, has nothing left to say.
            if let messageId = self.campaignPostMessageId {
                NotificationHelper.cancelCampaignPost(messageId: messageId)
            }
            self.sendCampaignPostShown(shown: true, dismissed: false)
        }
        CampaignPostHost.onGone = { [weak self] dismissed in
            self?.sendCampaignPostShown(shown: false, dismissed: dismissed)
        }
        let center = NotificationCenter.default
        lifecycleObservers = [
            center.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                self?.foregroundGate.enteredBackground()
            },
            // Back from the background, the app may have an announcement waiting.
            center.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                guard let self, self.foregroundGate.becameActive() else { return }
                self.checkCampaignPosts()
            },
        ]
    }

    /// The page has a campaign announcement waiting: laid over the app when
    /// nothing else is on screen (`CampaignPostStart`), else it hears it is
    /// not shown and waits for the next check.
    func showCampaignPost(messageId: Int?) {
        let appActive = UIApplication.shared.applicationState == .active
        let allowed = webView != nil && CampaignPostStart.allowed(
            pageLoaded: state == .loaded,
            chatOpen: chatOpenOrOnItsWay,
            voiceCall: voice.callActive || voice.collapsed || collapsedCall != nil
                || pendingVoiceStart != nil || voiceStartOnAppear,
            appOnScreen: appActive && TopViewController.find() != nil,
            postShowing: CampaignPostHost.isActive
        )
        var started: Int?
        if allowed, let webView {
            // Before the start: the overlay may appear inside it, and its
            // notification is cleared then.
            campaignPostMessageId = messageId
            started = CampaignPostHost.start(webView: webView)
            if started == nil { campaignPostMessageId = nil }
        }
        guard let started else {
            debug("campaign post: not now")
            // Asked while the shade, Control Center or a system prompt was
            // over the app: no trip to the background follows, so the page
            // looks again when the app is active once more.
            if !appActive { foregroundGate.requestCheck() }
            sendCampaignPostShown(shown: false, dismissed: false)
            return
        }
        debug("campaign post: over the app")
        // A presentation UIKit swallowed must not keep the page hiding its
        // chat: well inside the page's own wait for an answer.
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.campaignPostWatchdog) {
            CampaignPostHost.giveUpIfNotShown(started)
        }
    }

    /// The customer is done with the announcement, or something else needs
    /// the WebView: the page hears it is off (`CampaignPostHost.onGone`).
    func closeCampaignPost() {
        CampaignPostHost.close()
    }

    func sendCampaignPostShown(shown: Bool, dismissed: Bool) {
        sendMessageToWebView(OutboundMessage.campaignPostShown(shown: shown, dismissed: dismissed))
    }

    /// Something may have brought a campaign announcement: a loaded page asks
    /// for its list again. A page still loading fetches it anyway. A page
    /// hidden off any window may hold its requests until it is shown: it is
    /// woken for a moment first (`PageWake`).
    func checkCampaignPosts() {
        guard state == .loaded, let webView else { return }
        wakeHiddenPage(webView)
        sendMessageToWebView(OutboundMessage.checkCampaignPosts())
    }

    private func wakeHiddenPage(_ webView: WKWebView) {
        let needed = PageWake.needed(
            pageLoaded: state == .loaded,
            inWindow: webView.window != nil,
            taken: chatOpenOrOnItsWay || CampaignPostHost.isActive || collapsedCall != nil,
            appOnScreen: ActiveWindow.anyWindow() != nil
        )
        guard needed else { return }
        debug("page: waking the hidden page for a moment")
        WarmupHost.wake(webView, for: Self.pageWakeDuration)
    }

    /// An announcement's push was tapped: the system brings the app forward,
    /// and the page looks for the announcement to show over it — now when
    /// the app is already active, else once it is. A page not loaded yet
    /// starts loading, and looks once it has.
    func campaignPostPushTapped() {
        preload()
        if UIApplication.shared.applicationState == .active {
            checkCampaignPosts()
        } else {
            foregroundGate.requestCheck()
        }
    }
}
#endif
