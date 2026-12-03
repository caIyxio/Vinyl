# Vinyl

A native SwiftUI iOS music app.

## Current implementation

- Black first-launch canvas with a bottom-to-top reveal of the Vinyl gradient.
- Plus Jakarta Sans bundled from `fonts/`.
- Haptic, character-by-character tagline: “your soon favorite music app”.
- Sign up and Log In entry points.
- Carbyne URL-scheme detection and a Continue with Carbyne deep-link entry point.

## Open in Xcode

Open `Vinyl.xcodeproj`, select the Vinyl target, set your signing team, and run on an iPhone or simulator.

## Carbyne integration status

Vinyl checks for the `carbyne://` URL scheme and opens `carbyne://vinyl/continue`. Carbyne must register that scheme and implement the matching route before detection and handoff can work. The real Carbyne avatar also requires a shared profile/session handoff; the current screen uses a neutral system avatar until that contract exists.

LiveContainer is listed as a queryable scheme, but iOS does not expose a supported way for one app to inspect the apps installed inside another app's container. Reliable in-container detection needs a documented LiveContainer launch/URL contract and testing.

## Authentication

The sign-up and login views are UI entry points only. They are not yet wired to Supabase. The next integration step is to connect the existing Carbyne Supabase project and confirm the shared profile schema and session-sharing approach. Do not put a Supabase service-role key in the iOS app.


## Build an IPA with GitHub Actions

Every push to `main` that changes the app, project, fonts, or this workflow starts **Build unsigned IPA**. It can also be started manually from the repository's Actions tab.

When the workflow succeeds, download the `Vinyl-unsigned-IPA` artifact from the run. It is an unsigned development IPA: install it through your sideloading tool so that tool can sign it with your device's provisioning. It is not App Store-signed.
