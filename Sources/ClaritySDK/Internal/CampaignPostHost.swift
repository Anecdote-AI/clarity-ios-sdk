#if canImport(UIKit)
import UIKit
import WebKit

/// A campaign announcement over the host app (ACX-2356), Android's
/// `CampaignPostHost` twin. The page asks (`showCampaignPost`); the engine
/// decides (`CampaignPostStart`) and hands the warm WebView to
/// `ClarityCampaignPostViewController`, a transparent full-screen overlay
/// presented from the key window's top view controller, as the chat is,
/// where the page draws the card. The overlay is modal for VoiceOver and
/// follows rotation with the app.
///
/// The page hears where it is through `onShown` (it is over the app: draw the
/// card) and `onGone` (it is off again: the chat may show). It is taken off
/// when the customer is done (`campaignPostClosed`), with the VoiceOver
/// escape gesture (dismissed), or when something else needs the WebView — the
/// chat opening, a call starting, a new page — and then the announcement
/// waits for its next turn. The stages are `CampaignPostStage`.
///
/// Main-thread confined by convention — see `MainThread`.
enum CampaignPostHost {

    private static var stage = CampaignPostStage()
    private static weak var overlay: ClarityCampaignPostViewController?

    /// The page is over the app now: it draws the card.
    static var onShown: (() -> Void)?

    /// The page is off the app again; `dismissed` when the customer's
    /// VoiceOver escape gesture took it.
    static var onGone: ((_ dismissed: Bool) -> Void)?

    /// An announcement is over the app, or on its way there.
    static var isActive: Bool {
        dropIfLost()
        return stage.isActive
    }

    /// An overlay shown that is no longer presented, and was never told (the
    /// app swapped its window's root controller under it): the page hears it
    /// is off, or it would keep its chat hidden and refuse every later post.
    private static func dropIfLost() {
        guard stage.stage == .shown, overlay?.presentingViewController == nil else { return }
        takeOff(dismissed: false)
    }

    /// Presents the overlay with `webView` from the top view controller.
    /// Returns the start's generation, for `giveUpIfNotShown`, or nil when no
    /// controller can present now (none, or one mid-transition, where UIKit
    /// drops a presentation silently): the page is told it is not shown, and
    /// asks again on the next check.
    static func start(webView: WKWebView) -> Int? {
        // The same condition the diagnostic screen presents under.
        guard let presenter = TopViewController.find(),
              !presenter.isBeingPresented,
              !presenter.isBeingDismissed,
              presenter.presentedViewController == nil
        else { return nil }
        let started = stage.start()
        let controller = ClarityCampaignPostViewController(webView: webView, generation: started)
        overlay = controller
        // Without an animation: the page fades the card in once it hears it
        // is shown, and the overlay itself draws nothing.
        presenter.present(controller, animated: false)
        return started
    }

    /// A presentation UIKit dropped, or an overlay that never came up: the
    /// page hears it is not shown, and stops hiding its chat.
    static func giveUpIfNotShown(_ started: Int) {
        guard stage.giveUpIfNotShown(started) else { return }
        let window = overlay
        overlay = nil
        window?.leave()
        onGone?(false)
    }

    /// The customer is done with the card, or something else needs the WebView.
    static func close() {
        takeOff(dismissed: false)
    }

    fileprivate static func appeared(_ controller: ClarityCampaignPostViewController) {
        guard controller === overlay, stage.appeared(controller.generation) else { return }
        onShown?()
    }

    /// The VoiceOver escape gesture over the card: the customer dismissed it.
    fileprivate static func escaped(_ controller: ClarityCampaignPostViewController) {
        guard controller === overlay else { return }
        takeOff(dismissed: true)
    }

    /// The overlay went away. Taken off already, nothing is left to do; gone
    /// without the SDK (the host dismissed what it was presented over), the
    /// page hears it is off.
    fileprivate static func disappeared(_ controller: ClarityCampaignPostViewController) {
        guard stage.takeOff(controller.generation) else { return }
        if overlay === controller { overlay = nil }
        controller.leave()
        onGone?(false)
    }

    /// The page hears at once, before the overlay has gone: a chat that opens
    /// next must not show the page still hiding its conversation.
    private static func takeOff(dismissed: Bool) {
        guard stage.takeOff() else { return }
        let window = overlay
        overlay = nil
        window?.leave()
        onGone?(dismissed)
    }
}

/// The transparent full-screen overlay a campaign announcement stands in,
/// over the host app (`CampaignPostHost`). It holds the warm WebView edge to
/// edge; the page draws the card and its dimmed backdrop itself, so nothing
/// here draws anything. Not the chat: the host is not told the widget opened.
final class ClarityCampaignPostViewController: UIViewController {

    private let webView: WKWebView
    /// The `CampaignPostStage` start this overlay belongs to.
    let generation: Int
    private var released = false

    init(webView: WKWebView, generation: Int) {
        self.webView = webView
        self.generation = generation
        super.init(nibName: nil, bundle: nil)
        // Over the app, which stays laid out (and visible) under it.
        modalPresentationStyle = .overFullScreen
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        // VoiceOver reads the card, never the app under it.
        view.accessibilityViewIsModal = true
        // Reclaim from any previous hierarchy first (the off-screen warmup
        // host) — "already has a parent" must never crash a presentation.
        webView.removeFromSuperview()
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        // Edge to edge, rotation included: the page keeps the card clear of
        // the notch and the home indicator itself (viewport-fit=cover).
        NSLayoutConstraint.activate([
            webView.topAnchor.constraint(equalTo: view.topAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        CampaignPostHost.appeared(self)
    }

    /// Covered by something presented over it is not gone; an overlay no
    /// longer presented is. Read a turn later, once UIKit has finished the
    /// transition — and held strongly until then, or a dismissed overlay
    /// could be released before it reports.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        DispatchQueue.main.async { [self] in
            guard presentingViewController == nil else { return }
            CampaignPostHost.disappeared(self)
        }
    }

    /// VoiceOver's two-finger scrub: the system's own way out of a modal.
    override func accessibilityPerformEscape() -> Bool {
        CampaignPostHost.escaped(self)
        return true
    }

    /// The app's own orientations: an announcement never turns a
    /// portrait-only app, and turns with one that rotates.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        presentingViewController?.supportedInterfaceOrientations ?? .all
    }

    /// Taken off (`CampaignPostHost`): the WebView leaves this overlay at once
    /// — the chat may be about to take it — and the overlay goes without an
    /// animation, as the page already faded the card out. Dismissed through
    /// its presenter, so whatever the page opened over it goes too.
    func leave() {
        guard !released else { return }
        released = true
        if webView.superview === view {
            webView.removeFromSuperview()
        }
        presentingViewController?.dismiss(animated: false)
    }
}
#endif
