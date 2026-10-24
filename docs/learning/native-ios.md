# Native iPhone app (SwiftUI) — interview notes

**Built:** a native SwiftUI app (`ios/`, iOS 26+) over the same REST API as the web app. It has:
- a `TabView` with a badge and minimize-on-scroll, `NavigationStack`s, and inset grouped `List` / `Form`;
- Swift Charts, sheets with glass ✕/✓, pull-to-refresh, haptics, and system SF Symbols;
- a JWT in the Keychain, an Icon Composer icon, and a `-mock` mode on sample data.

The first version was a Capacitor wrapper (ADR 0015); ADR 0017 replaced it.

**Why this design:**
- **Real Liquid Glass needs real components.** Apple applies it to standard SwiftUI/UIKit bars, sheets and controls built with the iOS 26 SDK. Web content (WKWebView) has no public API for it, so the wrapper could only imitate it with CSS blur.
- **Standard over custom.** No custom glass views: Apple advises using glass sparingly and letting the system style navigation. Future iOS updates restyle the app for free.
- **One API, two clients.** The PWA stays as the Web Push client. The API contract (HANDOVER §9) is the shared boundary, and client-side validation mirrors the API's `ProductInput`.
- **Licence-clean icons.** `Image(systemName:)` uses the system's SF Symbols, so nothing is copied. The app icon is Beacon's own mark, because Apple forbids SF Symbols in icons.
- **Secrets stay out of the repo.** The signing team ID lives in a gitignored xcconfig; the token lives in the Keychain, this device only.

**Interview questions**
1. *Why rewrite in SwiftUI instead of keeping the web wrapper?* Liquid Glass, the minimizing tab bar, sheets and haptics come free with native components. A web view can only fake them, and Apple's guidance is to use standard components.
2. *How does the app authenticate?* POST /auth/login returns a JWT. It's stored in the Keychain (`AfterFirstUnlockThisDeviceOnly`) and sent as a Bearer token. A 401 logs the user out.
3. *How do you test UI without production credentials?* The `-mock` launch argument swaps the network for an in-app sample server. The Swift Testing unit tests cover decoding, validation and formatting.
4. *What is an Icon Composer `.icon` file?* A layered icon: a background fill plus glass layers. iOS renders its specular highlights and its light, dark and tinted versions.
5. *Why no push in the native app?* APNs needs Apple's paid Developer Program, so alerts come by email and through the web app's Web Push.
