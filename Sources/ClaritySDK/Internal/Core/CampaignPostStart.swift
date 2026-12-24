import Foundation

/// Whether the page may be laid over the app for a campaign announcement now
/// (ACX-2356, `CampaignPostHost`). Android twin: `CampaignPostStart.kt`.
///
/// An announcement never covers the customer's chat or a voice call, and it
/// waits for the app to be active with a screen to stand on: nobody would see
/// it in the background, and presenting from a controller mid-transition is
/// silently dropped by UIKit. A refusal is not lost — the page asks again on
/// the next check (the app comes back to the foreground, a campaign push
/// arrives or is tapped). Pure, so `swift test` covers it on Linux.
enum CampaignPostStart {

    static func allowed(
        /// The page is loaded: it is the one that asked.
        pageLoaded: Bool,
        /// The chat is on screen, or on its way there (a `show()` still
        /// loading, waiting for its first frame, or retrying its presenter).
        chatOpen: Bool,
        /// A voice call is on, in the sheet or as its bubble, or asked for.
        voiceCall: Bool,
        /// The app is active and one of its controllers can present now.
        appOnScreen: Bool,
        /// An announcement is already over the app, or on its way.
        postShowing: Bool
    ) -> Bool {
        pageLoaded && !chatOpen && !voiceCall && appOnScreen && !postShowing
    }
}

/// When the page should look for an announcement because the app came to the
/// foreground (ACX-2356), Android's `AppOnScreen.onCameToForeground` twin.
///
/// `didBecomeActive` also follows the app's own permission prompts, Control
/// Center and the notification shade — none of them the app coming back —
/// so only an activation after the app was in the background counts. A
/// tapped announcement's push asks for one check at the next activation as
/// well, as the app may not be active yet when the tap is delivered.
/// Main-thread confined by its owner. Pure, so `swift test` covers it on Linux.
struct AppForegroundGate: Equatable {

    private var wasInBackground = false
    private var checkRequested = false

    /// The app went to the background.
    mutating func enteredBackground() {
        wasInBackground = true
    }

    /// A check is wanted at the next activation, whatever came before it.
    mutating func requestCheck() {
        checkRequested = true
    }

    /// The app became active; true when the page is to look for an
    /// announcement now. Each reason is used up.
    mutating func becameActive() -> Bool {
        let check = wasInBackground || checkRequested
        wasInBackground = false
        checkRequested = false
        return check
    }
}

/// Whether a check needs the hidden page woken first (ACX-2356), Android's
/// `PageWake.needed` twin. Once loaded and idle the widget's WebView is
/// windowless (`WarmupHost.detach`), where WebKit treats the page as hidden
/// and may hold its timers and requests until it is shown again: a
/// `checkCampaignPosts` would then be answered only when the chat next opens.
/// Hosted off-screen for a moment (`WarmupHost.wake`), the page counts as
/// shown and does its work. Pure, so `swift test` covers it on Linux.
enum PageWake {

    static func needed(
        pageLoaded: Bool,
        /// The WebView is in a window already (presented, or hosted).
        inWindow: Bool,
        /// Something is about to take the WebView (a presentation, the post).
        taken: Bool,
        /// The app has a foreground window to host it in.
        appOnScreen: Bool
    ) -> Bool {
        pageLoaded && !inWindow && !taken && appOnScreen
    }
}
