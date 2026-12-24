# Changelog

## 1.9.0

Campaign posts over the app.

- **Campaign posts** (announcements your team sends from the Support Portal's
  Campaigns page) now show over your app in a transparent full-screen overlay,
  presented from the top view controller. A post shows only while the app is
  active, the chat is closed and no voice call is on; it is modal for
  VoiceOver (the escape gesture closes it) and turns with the app. The SDK
  advertises it to the chat (`nativeCapabilities` gains `campaignPost`),
  answers the chat's `showCampaignPost` / `campaignPostClosed` with
  `campaignPostShown {shown, dismissed}`, and sends `checkCampaignPosts` when
  the page has loaded, when the app comes back from the background, and when a
  campaign push arrives (through `handlePush`) or a post's push is tapped. A
  post is not the chat: no `ClarityListener` callback, and `isWidgetVisible`
  stays `false`.
- **A post's push opens no chat.** `handleNotificationResponse` brings a tapped
  post's push (`campaign_kind: post`) to the app, where the post shows; a
  campaign chat message's push still opens its conversation. Showing a post
  removes its notification.
- **`handlePush` from `willPresent`**: for a campaign push it makes the chat look
  for a post at once; it still shows nothing for an alert push. The README's
  `willPresent` example now calls it.
- **Each campaign message gets its own local notification** (a payload without
  an alert, shown by `handlePush`), so it never replaces an unread support
  reply's, nor another campaign's. Opening the chat clears campaign chat
  messages' local notifications as it clears a reply's, and keeps posts'.

## 1.8.0

Screen presses and the security check, and a fix for the sheet's shadow during a `.fade` tool reveal.

- **A press on a screen's button** (an `in_app_action` step) of an action that
  always asks on a card — `sensitive`, `requiresSecurityCheck`, or one that
  reads like a payment — runs only after the app's security check passed for
  that press. The page asks for it with `inAppSecurityCheck` +
  `screenPress: true`; the SDK runs the check whatever the tool registered
  and answers `outcome` `passed`, `not_passed` or `unavailable` (no check
  set). A `sensitive` tool's press runs only with a pass from a check this SDK
  ran for that call id; without one it is answered
  `security_check_unavailable:<category>`. `click_element` refuses a payment
  control on a press, as under a grant.
- **`Clarity.currentToolCall`** (`ClarityToolCall.screenPress`): inside a
  handler, whether the customer pressed a screen's button for the call
  (bridge field `screenPress` on `inAppToolCall`).
- **Fix: a `.fade` tool reveal now fades the whole sheet.** Before, only the
  chat view faded, and the sheet's background card and shadow stayed over the
  app while the tool ran.

## 1.7.1

Voice call state for the app, calls that survive the chat closing, and `show(message:)`.

- **Open the chat with a message already sent**: `Clarity.show(message:mode:sheetHeightFraction:)` presents
  the widget and sends `message` as the customer's message, as if they had
  typed it. From the chat's home screen the widget opens a conversation first;
  in an open conversation the message goes there; over a closed one it starts
  a new conversation for it. Sent once (bridge action `sendMessage` with
  `text`, never logged); `dismiss()`, a tapped push and a channel change
  (`updateConfig`) before the chat has sent it drop it. Needs a chat that knows
  `sendMessage`; an older one ignores it and only opens.
- **Voice call state for the app**: `ClarityListener.onVoiceCallEvent(_:)`
  (`ClarityVoiceCallEvent`: `started`, `collapsed`, `expanded`, `ended`) and
  `Clarity.isVoiceCallActive`.
- **Closing the chat during a voice call** (its ✕, the page's ✕, a swipe
  down) collapses the call to its bubble; before, the sheet went and the call
  went on talking with nothing on screen, and `startVoiceCall(.bubble)` then
  showed nothing. `Clarity.dismiss()` during a call in the sheet ends the call,
  as it already did in the bubble. `startVoiceCall` with a call already on
  shows that call; `startVoiceCall(.bubble)` with the call on in the sheet
  collapses it to the bubble (as on Android) instead of doing nothing.
- **No second `ended` after the app ended a call**: a status the page sent
  before it heard `dismiss()` no longer puts the call back on, so the app no
  longer heard `started` and later another `ended` (on `resetSession()`).
- **`startVoiceCall(.sheet)` hung on its spinner** when the page was already
  loaded: the call started in the hidden WebView, whose microphone request
  WebKit holds without asking. The call now starts once the sheet is on
  screen.
- **The microphone is no longer asked for on every page load**: once the app
  has the system's permission the chat gets it; not asked yet, the system
  prompt shows once (WebKit's own per-load prompt is gone).
- **A call asked for in the bubble no longer gives up after 8 s** while the
  customer answers the microphone prompt or the call is still connecting; the
  chat opens when the page reports the call cannot start, or after 45 s.
- **`updateConfig` with another channel, organization, base URL or app id
  starts a fresh web session**: the previous channel's conversation, kept in
  the widget's cookies and storage, no longer comes back on the new one.
  The device's push binding to the previous channel's session is dropped too,
  and a tapped push the page had not opened yet is forgotten.
- **Preloading before the app has a live window**: a load started while the
  app was launching or prewarmed in the background, or hosted in a window the
  app then replaced, finishes once a window is on screen (scene activation,
  a window becoming visible, `show()`), instead of waiting for a key-window
  change that never came.

## 1.7.0

Push notifications that open their conversation, sign-out that stops the
previous customer's pushes, no doubled alert from `handlePush`, and approval
modes for in-app actions.

- **Signing out stops the previous customer's pushes.** `resetSession()` and
  an `identify` that switches to a different user now unbind the device token
  from the session that ended (`POST /api/live-chat/device/unregister`, read
  from the session cookie just before the wipe), so a signed-out phone no
  longer receives that customer's messages until the page loads again. The
  token is kept and registered for the next session as before. Fire-and-forget;
  needs a platform with the unregister endpoint (an older one answers 404,
  which changes nothing).
- **A push notification opens its conversation.** The Support Portal now
  sends APNs alert pushes (set up under Settings › Channels › Mobile › Push
  notifications with your APNs key). `handleNotificationResponse` reads the
  push's `ticket_id` — from a push the system displayed, or from the SDK's own
  notification, which `handlePush` now carries it in — and opens the chat at
  that conversation, also on a cold start, where it waits for the page to load.
  `handlePush` posts nothing for an alert push (the system shows it), so a
  push is never shown twice. A push without a ticket, or one the session
  cannot read, opens the chat as before. Needs a chat page with the
  `openTicket` bridge action; an older page ignores it. No public API change.
- **Approval modes of in-app actions**: `ClarityTool` takes
  `label` (the card's words for the action, at most 60 characters) and
  `approval` (`ClarityToolApproval`: `allowForSession`, `allowAll`, `sensitive`
  — `ClaritySensitiveCategory`), and `ClarityConfig.inAppToolApproval`
  (`ClarityInAppToolApproval`) narrows the channel's **Customer approval** mode for the
  whole app. They reach the chat with the declarations (`label`, `approval`,
  and `approvalModes` on `inAppToolsRegistered`). A call that came without a
  card (`approval: "session" | "allow_all"`) runs only when the tool's
  registration and the app's modes allow it; a tool that always asks (declared
  `sensitive`, `requiresSecurityCheck`, or money in its name or label, from the
  platform's lexicon) is answered `approval_required:<category>`, and the
  platform puts the card up instead, saying why. The ready-made `click_element`
  refuses the same way to press, without a card, a control that reads like a
  payment, a checkout link, "Confirm" next to an amount, or deleting the
  account. Needs a chat and platform with approval modes; an older one never
  sends `approval`, so nothing runs without a card that did not before.

## 1.6.0

- **Ready-made in-app tools** (`ClarityConfig.inAppToolTemplates`). The SDK
  implements a set of tools itself, with the web's names, results and
  defaults: `read_page`, `show_on_page` and `get_page_text` (the current
  screen), `find_on_site` and `read_link` (your public help website),
  `open_link` (your declared screens, through `Clarity.setNavigator`),
  `get_form`, `focus_form_field` and `fill_form_fields` (the form on screen;
  one field flat as `field` and `value`, or several in `fields`),
  `get_diagnostics`, `reload_page` (through `Clarity.setScreenReloader`) and
  `get_location`.
  - Every group is on by default (`inAppToolTemplates` left nil);
    `ClarityToolTemplates(location: false)` turns off only that group; an
    empty `ClarityToolTemplates()` or `ClarityToolTemplates.disabled` turns
    them all off. They are offered only while the channel has **Use for
    chat** / **Use for voice** on.
  - Your own tools come first; one with a template's name replaces it.
  - The tools never read what is typed in a field, never fill a password,
    code or card field, and skip views marked `clarityPrivate`. SwiftUI text
    and buttons are read only while an assistive technology is on; name the
    ones that matter with `.clarityLabel(_:)`.
  - `get_location` lives in the new opt-in `ClarityLocation` module
    (`ClaritySDK/Location` subspec) and needs
    `NSLocationWhenInUseUsageDescription`. The CocoaPods pod now has a
    default `Core` subspec.
  - `get_diagnostics` reads the camera and the microphone only when the app
    has their usage string (`not_declared` otherwise), and the core never
    references `AVCaptureDevice` directly, so an app without those strings is
    not flagged by App Store review (ITMS-90683).
- **`click_element`, the seventh ready-made group (`click`, on by default).**
  Presses a button, link, switch or tab on the current screen for the
  customer, after they allow it on the card: found by name as `show_on_page`
  finds it, scrolled into view, checked visible and enabled, then pressed
  (`sendActions(for: .touchUpInside)`; a SwiftUI control through the new
  `clarityLabel(_:role:url:action:)` action, or `accessibilityActivate()`
  while VoiceOver is on). It refuses a text field, a disabled or hidden
  control, anything private, and a control marked with the new
  `UIView.clarityNoClick` / `.clarityNoClick()`. A text link opens only on
  your `siteSearch` website or one of your own URL schemes, and only when the
  text view's delegate agrees. `ClarityToolTemplates(click: false)` turns it
  off. New `ClarityElementRole.status`: a SwiftUI status line `read_page`
  lists with the screen's messages.
- **`ClarityTool(rememberResult:)`.** An action without arguments can keep its
  answer for the session once the customer allowed it: it is then offered as
  a read that answers at once, without a second card. It is forgotten on a
  logout, another user or another org/channel, and an answer that arrives
  after that is not kept; the page hears the action again when it expires.
  A tool with `requiresSecurityCheck` is never remembered: it asks for the
  card and the check every time.
- **Security: only the chat page can call your app's tools, and the SDK
  checks each call itself.** The bridge now accepts messages only from the
  chat page — the WebView's main frame, at the origin of `baseUrl` — and drops
  them from any frame inside it, such as content shown in a conversation.
  A call the chat did not handle as the tool's kind (an action without the
  customer's Allow) is answered with the error `kind_mismatch` and the handler
  does not run. A tool registered with `requiresSecurityCheck` runs only on a
  security check that passed in your app for that card: each pass covers one
  step, once, within 10 minutes; otherwise the call is answered with
  `security_check_required`. No change is needed in your code.
- **The agent gets the app's tools in the order the app registered them.**
  They were sorted by name, which put the tools an app listed first at the
  end, and the agent neglects the tools listed last: on a replayed production
  turn it did the right thing in 1 of 12 runs with the list sorted, against
  10 of 12 in the declared order. Registering a name again replaces the tool
  in its place.
- **At most 32 tools are declared** (the platform's limit). The platform
  refuses a longer list whole, which left the agent with no tool at all; the
  tools registered past the 32nd are now left out and named in a
  `[ClaritySDK]` console warning.

## 1.5.0

- **A voice call collapses to a bubble.** The call's header has a collapse
  arrow: the chat fades out and the call goes on in a bubble (the assistant's
  aura and status) in a corner over the app, in a window that never takes the
  app's keyboard or any touch outside the bubble. A tap on the bubble, the
  call ending, or a card the customer must answer opens the call again.
  `ClarityConfig.voiceBubblePosition` picks the corner. An in-app tool that
  shows something during a call collapses the chat instead of stepping it
  aside; the app's own `Clarity.stepAside` still steps it aside, with
  `onChatSteppedAside` / `onChatReturned`.
- **`Clarity.dismiss()` ends a call that is in the bubble.** Nothing would be
  left on screen to show it; the host hears `onWidgetDismissed` as for any
  close.
- **A tool can fold the call back to its bubble.** `ClarityTool` gains
  `collapseCallOnAllow`: during a voice call, once the customer allows a card
  whose every step has it set, the call collapses to the bubble, so the app
  is in view while the steps run. Only for `kind: .action`.
- **The bubble can be dragged.** The customer drags it anywhere over the app;
  let go, it sticks to the nearer side, clear of the bars and the keyboard. A
  grip on the bubble says so; a tap still opens the call.
- **The voice assistant straight away.** `Clarity.startVoiceCall(.sheet | .bubble)` opens a call
  in the customer's conversation without the chat — in the sheet, or collapsed
  to the bubble from the start. A channel without voice opens the chat.
- **Fix:** a widget page that reloaded itself lost the app's in-app tools, and
  every call the agent made came back "not available in the app". The tools,
  attributes, push token and visibility are now sent again.

## 1.4.0

- **In-app tools.** `Clarity.registerTool(_:)` declares a `ClarityTool` (name,
  description, kind — read, safe action or action —, parameters JSON Schema,
  optional result schema and timeout) with the code that runs it; the support
  agent can then call it inside your app. A read runs when the agent needs the
  data, a safe action (open a screen) runs at once when the customer asks, and
  an action asks the customer to Allow it first; the actions of one reply share
  one Allow.
  `unregisterTool(_:)` removes one. A declaration the platform would refuse is
  refused at registration with the reason in the log. See "In-app tools" in the
  README.
  A tool with a `ClarityToolReveal` shows what it did: while it runs, the chat
  steps aside (a strip, or a fade) with a loader, and comes back after a short
  pause, or when the app calls `Clarity.bringChatBack()` (`waitForApp`). The
  app can step the chat aside itself (`Clarity.stepAside`), and
  `ClarityListener` gets `onChatSteppedAside` / `onChatReturned`.
  An action registered with `requiresSecurityCheck: true` asks who holds the
  phone once per card: `Clarity.setSecurityCheck(_:)` sets the app's check
  (Face ID, a passcode, a PIN screen), which runs once when the customer taps
  Allow, before any step; not passed → nothing runs and the card asks again.

- **Verified user identity.** `ClarityUser` gains `jwt`: a token your own
  backend signs with the channel's identity secret. The SDK carries it to the
  chat, where the platform verifies it before trusting the `externalId`. See
  "Verify who the user is" in the README. `ClarityUser.userHash` is deprecated:
  it was never verified by the platform — use `jwt`. The secret itself must
  never ship inside the app.

## 1.3.0

- **The SDK's own strings speak the chat's language.** The notification title
  and fallback text, the image preview's error and retry, and the native ✕'s
  VoiceOver label were always English. They now follow `language` (else the
  device's language) like the chat, with Arabic alongside English; any other
  language still gets English.
- **The native ✕ follows the chat's direction.** With `showNativeCloseButton`
  it was pinned to the app's trailing edge, so an English app with
  `language: "ar"` showed it on the right while the chat's own close button
  sat on the left — two crosses. It now takes the side of the page's own close
  button (left for a right-to-left chat), covering it as it does when the two
  agree.
- **`autoFocusInput` focuses the composer again.** The widget lands on Home,
  which has no composer, so the focus the SDK applied once on opening found
  nothing and the setting did nothing. When there is no composer yet, the SDK
  now waits for one and focuses it the moment the customer enters a
  conversation — once per opening, and never after the widget closes.
- **An html screen can take the whole sheet.** A screen registered to open
  over everything around the chat window now asks the container for the
  room (`requestPresentation` over the page bridge): a bottom sheet rises
  to its largest detent for as long as the screen is open — in place, the
  WebView attached throughout, so nothing the customer typed is lost and
  nothing leaves the screen — and drops back to your `sheetHeightFraction`
  when the screen collapses. A `.fullScreen` presentation already gives the
  whole screen and does nothing. Without this release such a screen fills
  the sheet as sized, which is what it did before. A screen registered for
  the chat window is unaffected: it fills the widget as presented.
- **The edge swipe leaves an html screen opened over the chat.** A screen a
  template registers to open over the whole chat now stands in the
  WebView's history while it is open, and `allowsBackForwardNavigationGestures`
  lets the back swipe pop it — the screen collapses into its message the way
  its own ✕ collapses it. With no screen open the swipe does nothing; the
  widget's own close paths are unchanged. Without this release the page still
  opens and closes such screens; only the gesture is missing.

## 1.2.0

- **HTML widgets render again.** The navigation policy treated every
  cross-origin navigation as a link the customer followed, including ones
  targeting a SUB-frame. An html widget is a sandboxed iframe whose `src`
  redirects to presigned object storage — a foreign origin by design — so the
  widget's own document was handed to the external browser and the frame was
  cancelled, leaving an empty box that timed out into the page's "content
  unavailable" fallback. Only main-frame navigations (and new windows, i.e.
  `target=_blank`) are links now. Ordinary links in messages and articles are
  unaffected: they are main-frame navigations.

- **Voice calls and composer dictation.** When the host app declares
  `NSMicrophoneUsageDescription`, the widget URL now carries
  `nativeCapabilities=microphone`, and the chat offers its microphone
  controls inside the SDK (the page kept them hidden in every SDK WebView
  until now). Without the key nothing changes. See README "Voice and
  dictation".

## 1.1.0

- **`ClarityConfig.showDiagnosticsOnFailure`.** When the widget fails to load,
  the SDK can now present a screen naming the reason instead of nothing at all.
  Previously a failed load left an integrator with a dead Help button and no
  signal unless they had registered a listener.

  This surface is **developer-only** and must never reach an end user. It is
  presented only when all of: a `show()` was actually waiting on the load (a
  background `preload()` failing stays silent rather than stealing focus), and
  the HOST app is debuggable — the app being developed, not this SDK, since an
  SDK consumed as a release binary into a debug app is still a development
  build from the integrator's point of view. Set the flag explicitly to
  override that default in either direction; leave it `nil` to decide from the
  build. The decision is a pure function, unit-tested directly rather than
  inferred from a simulator run, because "never in a release build" is the
  whole contract.

- Removed a dead `WKProcessPool` from the WebView factory (no behaviour
  change — `WKProcessPool` has been a no-op since iOS 15, the deployment floor).

Note: the rejected-session diagnosis shipped in the same period is a **page**
change, not an SDK one. `pageLoadedError` has been decoded since before 1.0.2,
so that fix reaches users on a frontend deploy with no SDK upgrade required.

## 1.0.2

Packaging-only release — no code changes.

- **CocoaPods support.** `ClaritySDK.podspec` now ships alongside
  `Package.swift`, so CocoaPods-based hosts can consume the SDK. Swift
  Package Manager remains the recommended channel; the pod resolves the same
  tag and the same source. The pod version is read from
  `ClarityVersion.swift`, so it can never diverge from the release tag.

## 1.0.1

Documentation-only release — no code changes.

- The README is now the full step-by-step integration guide
  (credentials, install, initialize, identify, events & badge,
  `refresh()`, typed attributes, product events, APNs, camera
  provisioning, error model, troubleshooting) and serves as this
  repository's landing page.

## 1.0.0

First public release — full feature parity with the Android SDK
(`com.onclarity:clarity-android-sdk` 1.2.x), proven by a 43-test hosted
e2e suite against a live Clarity environment.

- Warm pre-loaded `WKWebView` engine with reveal gating: the widget is
  presented only after the chat page reports itself authenticated and
  painted — never a blank sheet. Loads keep the WebView attached to an
  invisible off-screen host so WebKit never suspends the page's
  `requestAnimationFrame` mid-boot.
- Bottom-sheet (custom detent, any height fraction 0.3–1.0) and
  full-screen presentation; unanimated mode switching that keeps the
  conversation alive; sheet drag-to-dismiss, full-screen swipe-down on
  the chat header, page ✕ and native ✕ all routed through one close
  latch.
- Identity: `identify` with visitor-merge semantics, keyed on the stable
  `externalId` — switching it = logout + login with a scoped web-session
  wipe (cookies + origin storage for the widget's domain only, awaited
  before the next load), while a same-id profile update keeps the session
  and conversation; `resetSession` for explicit logout.
- User/ticket attributes and product events, queued until the page is
  live and replayed on load.
- Binary new-message flag (`unreadCount` 1/0) + per-message `onNewMessage`
  while the chat is closed; local
  notification with a single replaced identifier (never prompts for
  permission); APNs token forwarding (`setDeviceToken`), push routing
  helpers (`isClarityPush` / `handlePush` / `handleNotificationResponse`).
- `Clarity.refresh()` — on-demand sync of the latest ticket state (status
  changes + any replies the best-effort realtime channel missed); results
  surface through the normal listener callbacks.
- `Clarity.currentTicketStatus` + `onTicketStatusChanged` — native mirror
  of the conversation's status ("open"/"closed"), derived from the same
  event stream the chat renders.
- `Clarity.isWidgetVisible`; `Clarity.show(mode:sheetHeightFraction:from:)`
  to pin the presenting view controller (multi-scene hosts).
- `onWidgetShown` contract: fires only when the widget is actually on
  screen, always after that presentation's unread reset.
- Native full-screen image preview for attachments (session cookies
  shared, pinch-to-zoom, retry state); message links open in the external
  browser via the `openLink` bridge action.
- Crash safety at the camera seam: the attachment picker's "Take Photo"
  option can no longer terminate a host app that does not declare
  `NSCameraUsageDescription`. The camera picker is blocked (with a debug
  warning) instead of triggering the iOS privacy kill; Photo Library and
  file uploads keep working. Page `getUserMedia` requests are likewise
  denied unless the host declares the matching usage keys, and an
  init-time audit warns about missing provisioning. Declare
  `NSCameraUsageDescription` to enable camera capture — see README
  "Attachments and the camera".
- Classified errors (`network` / `handshakeRejected` / `pageLoadFailed` /
  `rendererCrashed` / `internalError`) with `recoverable` — only a 4xx
  credential rejection is non-recoverable; a retried-out 5xx stays
  transient. Automatic recovery from WebKit content-process termination
  preserves a pending `show()` and re-presents a widget that was on
  screen when the renderer died.
