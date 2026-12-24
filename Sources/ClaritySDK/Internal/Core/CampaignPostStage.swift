import Foundation

/// Where a campaign announcement's overlay is (ACX-2356), the state machine
/// of `CampaignPostHost` — Android's `CampaignPostHost` stages, kept apart
/// from UIKit so the rules are tested on Linux.
///
///   none ──start──▶ starting ──appeared──▶ shown ──takeOff──▶ none
///                      └── giveUp / takeOff ──▶ none
///
/// Each start has its generation: an overlay, a watchdog or a disappearance
/// left over from an earlier start changes nothing. The page hears `shown`
/// only from `appeared` (the card is drawn only then), and `gone` once from
/// whichever ends an active overlay.
struct CampaignPostStage: Equatable {

    enum Stage: Equatable { case none, starting, shown }

    private(set) var stage: Stage = .none
    private(set) var generation = 0

    /// An announcement is over the app, or on its way there.
    var isActive: Bool { stage != .none }

    /// A new overlay is on its way; returns its generation.
    mutating func start() -> Int {
        generation += 1
        stage = .starting
        return generation
    }

    /// The overlay of start `started` is on screen. True when the page is to
    /// hear it is shown: only once, and only for the current start.
    mutating func appeared(_ started: Int) -> Bool {
        guard started == generation, stage == .starting else { return false }
        stage = .shown
        return true
    }

    /// The overlay never came up (UIKit dropped the presentation): true when
    /// the page is to hear it is not shown.
    mutating func giveUpIfNotShown(_ started: Int) -> Bool {
        guard started == generation, stage == .starting else { return false }
        stage = .none
        return true
    }

    /// Taken off — by the customer, by something that needs the WebView, or
    /// gone on its own (`started` names the overlay that went; nil is
    /// whichever is current). True when the page is to hear it is gone.
    mutating func takeOff(_ started: Int? = nil) -> Bool {
        if let started, started != generation { return false }
        guard isActive else { return false }
        stage = .none
        return true
    }
}
