import XCTest
@testable import ClaritySDK

/// Campaign announcements over the app (ACX-2356): when the page may be laid
/// over the app, when it is to look for one, and the overlay's own stages.
/// Android twins: `CampaignPostStartTest`, `HostScreensTest`, `PageWakeTest`.
final class CampaignPostStartTests: XCTestCase {

    private func allowed(
        pageLoaded: Bool = true,
        chatOpen: Bool = false,
        voiceCall: Bool = false,
        appOnScreen: Bool = true,
        postShowing: Bool = false
    ) -> Bool {
        CampaignPostStart.allowed(
            pageLoaded: pageLoaded,
            chatOpen: chatOpen,
            voiceCall: voiceCall,
            appOnScreen: appOnScreen,
            postShowing: postShowing
        )
    }

    func testAnAnnouncementShowsOverAnAppWithNothingElseOnScreen() {
        XCTAssertTrue(allowed())
    }

    func testItNeverCoversTheChatACallOrAnotherAnnouncement() {
        XCTAssertFalse(allowed(chatOpen: true))
        XCTAssertFalse(allowed(voiceCall: true))
        XCTAssertFalse(allowed(postShowing: true))
    }

    func testItWaitsForTheAppToBeOnScreenAndThePageToBeLoaded() {
        XCTAssertFalse(allowed(appOnScreen: false))
        XCTAssertFalse(allowed(pageLoaded: false))
    }
}

final class AppForegroundGateTests: XCTestCase {

    // Announcements are looked for again when the app comes back, not when
    // it merely became active again.
    func testTheAppComesToTheForegroundOnlyFromTheBackground() {
        var gate = AppForegroundGate()
        XCTAssertFalse(gate.becameActive(), "launched active: the page looks by itself once it loads")

        gate.enteredBackground()
        XCTAssertTrue(gate.becameActive())
    }

    // Regression guard: `didBecomeActive` also follows a permission prompt,
    // Control Center and the notification shade, none of which left the app.
    func testAnActivationWithoutABackgroundIsNoComingBack() {
        var gate = AppForegroundGate()
        gate.enteredBackground()
        XCTAssertTrue(gate.becameActive())

        XCTAssertFalse(gate.becameActive(), "the shade pulled down and back up")
        XCTAssertFalse(gate.becameActive(), "a permission prompt answered")
    }

    // A tapped announcement's push may be delivered before the app is active.
    func testATappedPushChecksAtTheNextActivation() {
        var gate = AppForegroundGate()
        gate.requestCheck()
        XCTAssertTrue(gate.becameActive())
        XCTAssertFalse(gate.becameActive(), "used up")
    }

    func testTwoReasonsMakeOneCheck() {
        var gate = AppForegroundGate()
        gate.enteredBackground()
        gate.requestCheck()
        XCTAssertTrue(gate.becameActive())
        XCTAssertFalse(gate.becameActive())
    }
}

final class PageWakeTests: XCTestCase {

    private func needed(
        pageLoaded: Bool = true,
        inWindow: Bool = false,
        taken: Bool = false,
        appOnScreen: Bool = true
    ) -> Bool {
        PageWake.needed(
            pageLoaded: pageLoaded, inWindow: inWindow, taken: taken, appOnScreen: appOnScreen
        )
    }

    func testALoadedPageOffScreenIsWokenForACheck() {
        XCTAssertTrue(needed())
    }

    func testAPageOnScreenOrAboutToBeTakenIsLeftAlone() {
        XCTAssertFalse(needed(inWindow: true))
        XCTAssertFalse(needed(taken: true))
    }

    func testNothingToWakeWithoutAPageOrAWindow() {
        XCTAssertFalse(needed(pageLoaded: false))
        XCTAssertFalse(needed(appOnScreen: false))
    }
}

final class CampaignPostStageTests: XCTestCase {

    // The page draws the card only after it hears it is shown: that comes
    // from the overlay being on screen, once.
    func testThePageHearsShownOnlyOnceTheOverlayIsOnScreen() {
        var stage = CampaignPostStage()
        let started = stage.start()
        XCTAssertTrue(stage.isActive)
        XCTAssertEqual(stage.stage, .starting)

        XCTAssertTrue(stage.appeared(started))
        XCTAssertEqual(stage.stage, .shown)
        XCTAssertFalse(stage.appeared(started), "a second appearance is no second answer")
    }

    func testTakenOffThePageHearsItGoneOnce() {
        var stage = CampaignPostStage()
        let started = stage.start()
        _ = stage.appeared(started)

        XCTAssertTrue(stage.takeOff())
        XCTAssertFalse(stage.isActive)
        XCTAssertFalse(stage.takeOff(), "nothing is over the app any more")
        XCTAssertFalse(stage.takeOff(started), "its disappearance after the take-off")
    }

    // A presentation UIKit dropped must not keep the page hiding its chat.
    func testAnOverlayThatNeverCameUpIsGivenUp() {
        var stage = CampaignPostStage()
        let started = stage.start()

        XCTAssertTrue(stage.giveUpIfNotShown(started))
        XCTAssertFalse(stage.isActive)
        XCTAssertFalse(stage.appeared(started), "a late appearance is no answer")
    }

    func testTheWatchdogLeavesAShownOverlayAlone() {
        var stage = CampaignPostStage()
        let started = stage.start()
        _ = stage.appeared(started)

        XCTAssertFalse(stage.giveUpIfNotShown(started))
        XCTAssertEqual(stage.stage, .shown)
    }

    // An earlier start's overlay, watchdog or disappearance changes nothing.
    func testAnEarlierStartChangesNothing() {
        var stage = CampaignPostStage()
        let first = stage.start()
        XCTAssertTrue(stage.takeOff())
        let second = stage.start()

        XCTAssertFalse(stage.appeared(first))
        XCTAssertFalse(stage.giveUpIfNotShown(first))
        XCTAssertFalse(stage.takeOff(first))
        XCTAssertEqual(stage.stage, .starting)
        XCTAssertTrue(stage.appeared(second))
    }
}
