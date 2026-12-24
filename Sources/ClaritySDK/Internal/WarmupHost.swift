#if canImport(UIKit)
import UIKit
import WebKit

/// Keeps a loading WebView attached to a window, entirely off-screen.
///
/// WebKit suspends `requestAnimationFrame` for a WKWebView that is not in any
/// window, and the live-chat page reports `pageLoaded` from inside a double
/// rAF after authentication (`App.tsx` native-mode effect) — so a fully
/// detached load would NEVER reach `pageLoaded`, and reveal gating (present
/// only after `pageLoaded`) would dead-lock every open. Android's detached
/// WebView keeps firing rAF, which is why the same page works there; this
/// host is the iOS-only counterpart.
///
/// The host view sits fully outside the window's bounds, swallows no touches
/// and is invisible to accessibility — WebKit's page-visibility check only
/// cares about window attachment, not geometry. The WebView is hosted while
/// a load is in flight and again for the pre-present reveal gate; once warm
/// and idle it goes back to windowless (the page's websocket delivery is
/// event-driven and does not need rAF), so no display work leaks into the
/// host app's steady state.
///
/// Main-thread confined by convention — see `MainThread`.
enum WarmupHost {

    private static var host: UIView?
    private static var windowObservers: [NSObjectProtocol] = []

    /// Two window-heights above the top edge (one would put the host's
    /// bottom exactly AT the edge — a rounding error or transform away from
    /// leaking a visible line); the `max(…, 1)` floor keeps the offset
    /// non-zero even for a degenerate zero-height window at startup.
    private static let offscreenHeightMultiplier: CGFloat = 2

    /// Attach off-screen. Idempotent, and a no-op while the WebView is
    /// presented (already in a window). When the host app initialized the
    /// SDK before any window exists, the attach re-arms on the next window
    /// becoming key instead of silently dooming the load.
    static func attach(_ webView: WKWebView) {
        attachCount += 1
        if tryAttach(webView) {
            stopWaitingForWindow()
            return
        }
        ClarityLog.log("warmup: no window yet — will attach when one appears")
        guard windowObservers.isEmpty else { return }
        // Not only a window becoming key: an app prewarmed or launched into
        // the background (SwiftUI included) has its window key already when
        // its scene comes to the foreground, and no key change ever follows —
        // the load then waited for good. The scene's activation, and a window
        // becoming visible, re-try too.
        let names: [Notification.Name] = [
            UIWindow.didBecomeKeyNotification,
            UIWindow.didBecomeVisibleNotification,
            UIScene.willEnterForegroundNotification,
            UIScene.didActivateNotification,
        ]
        windowObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) {
                [weak webView] _ in
                guard let webView else {
                    stopWaitingForWindow()
                    return
                }
                if tryAttach(webView) { stopWaitingForWindow() }
            }
        }
    }

    /// Bumped by every `attach`: a wake ends only if nothing attached since.
    private static var attachCount = 0

    /// Hosts a loaded, windowless page for `duration` (ACX-2356, `PageWake`):
    /// WebKit may hold a hidden page's timers and requests until it is shown,
    /// and a campaign check sent to it would wait for the chat to open. Back
    /// to windowless afterwards — unless something else attached the WebView
    /// meanwhile (a presentation's reveal gate, a load), which then owns it;
    /// a presentation or the announcement's overlay that took it leaves the
    /// detach a no-op, as it is no longer hosted here.
    static func wake(_ webView: WKWebView, for duration: TimeInterval) {
        attach(webView)
        let woken = attachCount
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak webView] in
            guard let webView, woken == attachCount else { return }
            detach(webView)
        }
    }

    /// Return the WebView to windowless (no-op when it is not hosted here,
    /// e.g. presented). Always cancels a pending window-wait.
    static func detach(_ webView: WKWebView) {
        stopWaitingForWindow()
        if let host, webView.superview === host {
            webView.removeFromSuperview()
        }
        releaseIfEmpty()
    }

    /// Presentation reparents the WebView into the container's view — drop
    /// the then-empty host so nothing lingers in the host app's window.
    static func releaseIfEmpty() {
        guard let host, host.subviews.isEmpty else { return }
        host.removeFromSuperview()
        Self.host = nil
    }

    private static func tryAttach(_ webView: WKWebView) -> Bool {
        // Already in a window: presented, or hosted here by a previous call.
        // Not a window that left the screen (a launch or onboarding window
        // the app replaced, one of a scene now in the background): WebKit
        // suspends the page there as it does windowless, and the load would
        // never finish. The host moves to a live window instead.
        if let current = webView.window {
            if isLive(current) || webView.superview !== host { return true }
        }
        guard let window = ActiveWindow.anyWindow() else { return false }

        let host = self.host ?? {
            let view = UIView()
            view.isUserInteractionEnabled = false
            view.accessibilityElementsHidden = true
            self.host = view
            return view
        }()
        // Fully above the window's top edge: never composited on screen, yet
        // "in a window" — all WebKit needs to keep the page's rAF running.
        let bounds = window.bounds
        host.frame = bounds.offsetBy(
            dx: 0, dy: -Self.offscreenHeightMultiplier * max(bounds.height, 1)
        )
        if host.superview !== window {
            window.insertSubview(host, at: 0)
        }
        // Frame-managed here; the presented container re-enables Auto Layout.
        webView.translatesAutoresizingMaskIntoConstraints = true
        // Real viewport so the page lays out at presentation size, not 0×0.
        webView.frame = host.bounds
        host.addSubview(webView)
        ClarityLog.log("warmup: WebView attached off-screen for load")
        return true
    }

    private static func isLive(_ window: UIWindow) -> Bool {
        guard !window.isHidden, let scene = window.windowScene else { return false }
        return scene.activationState == .foregroundActive
            || scene.activationState == .foregroundInactive
    }

    private static func stopWaitingForWindow() {
        windowObservers.forEach(NotificationCenter.default.removeObserver)
        windowObservers = []
    }
}
#endif
