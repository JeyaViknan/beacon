# ADR 0017 — Native SwiftUI iPhone app, for Apple's real Liquid Glass

**Status:** accepted · **Date:** 2026-10-24 · Supersedes ADR 0015 (Capacitor shell) and the iPhone-app half of ADR 0016

## Context
Jeya wanted the iPhone app to use Apple's actual Liquid Glass, including the gliding tab bar, not a lookalike. Apple's guidance ("Adopting Liquid Glass") is plain:
- **Standard components adopt it automatically.** SwiftUI and UIKit bars, tab bars, sheets, popovers and controls get Liquid Glass when built with the iOS 26 SDK. That covers the floating tab bar with its moving selection lens, `tabBarMinimizeBehavior(.onScrollDown)`, grouped glass toolbar buttons, sheets, `Toggle`, segmented `Picker`, and `Form`.
- **Custom glass has its own API.** Custom views use `glassEffect(_:in:)` inside a `GlassEffectContainer`; buttons use `.buttonStyle(.glass / .glassProminent)`; app icons use Icon Composer's layered `.icon` format.
- **Web content can't have it.** Safari and WKWebView have no public Liquid Glass API. The only way in is a private CSS property behind a private WebKit setting, which is App Store-unsafe. The Capacitor app (a WKWebView) could only imitate it with `backdrop-filter`.

## Decision
- **Rebuild the iPhone app natively in SwiftUI** (`ios/`, iOS 26+, Xcode 26+), on standard components only:
  - **Navigation:** `TabView` / `Tab` with a badge and minimize-on-scroll, `NavigationStack` with large titles, and `ToolbarItemGroup`s that become shared glass capsules.
  - **Content:** `List` / `Form` (inset grouped, with iOS 26's sentence-case headers), Swift Charts, `ContentUnavailableView`, and `.refreshable`.
  - **Actions:** sheets with `.cancel` / `.confirm` toolbar roles (the glass ✕ and the tinted ✓), `confirmationDialog`, `.glassProminent` on the login button, and `sensoryFeedback` haptics.
- **SF Symbols come from the system** through `Image(systemName:)`, so no symbol shapes ship and the ADR 0016 export pipeline is gone.
- **The app icon is an Icon Composer document** (`AppIcon.icon`), chosen in a design review over two alternatives. It's a status lamp, like the indicator light on good hardware: a green glass lens, lit from inside, in a graphite bezel on brushed aluminium. Apple's premium icons show a real object, use glass where light passes through it, keep colour in the object over a neutral background, and avoid symbol-on-colour, thin lines and hand-made effects; the lamp follows all of these. Icon Composer's `ictool` rendered every appearance for review, and the system renders the Liquid Glass, dark, tinted and clear versions.
- **Same API, same rules.** The app calls the API over HTTPS through CloudFront, and the JWT is kept in the Keychain. Form validation mirrors the API's `ProductInput`, and the client tests cover decoding, validation and formatting.
- **`-mock` launch argument:** the app runs on built-in sample data, for screenshots, UI review without credentials, and an offline demo backup.
- **Signing stays out of the repo.** The personal team ID goes in the gitignored `ios/Config/Signing.xcconfig`, which `Base.xcconfig` includes.
- **The web app stays** as the Web Push client and keeps ADR 0016's iOS styling and look-alike icons. The Capacitor shell, `web/ios` and the SF Symbols export are removed.

## Consequences
- The iPhone app now behaves like any iOS 26 app, and future iOS releases restyle it automatically.
- There are two UI codebases (React and SwiftUI) over one API. The API contract (HANDOVER §9) is the shared boundary.
- iOS needs a Mac with Xcode 26+ to build. CI doesn't build the app yet, because the hosted macOS runners' Xcode versions vary; that's a follow-up.
- The API still allows the old Capacitor origin (`capacitor://localhost`) by CORS. It's harmless and can be dropped in the next backend change.
- The free Apple ID limits still apply: reinstall every 7 days, and no native push (ADR 0015).
