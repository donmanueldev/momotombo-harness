# Kitchen: iOS native (Swift, Objective-C)

For native iOS apps (Swift, SwiftUI), Swift packages, and the iOS side of Expo native modules (`modules/<name>/ios`). Verified against the Swift, swift-format, SwiftLint, and Xcode docs (December 2026). Check the installed versions' docs before changing this setup.

The installed skills own the how-to: `write-swift` (modern Swift and SwiftUI), `expo-module` (Expo Modules API, from Swift), `apple-design` for interaction and motion, and `react-native-best-practices` for the bridge to JS. Write new code in Swift; Objective-C only where the project already uses it.

## Tools

| Tool | Catches |
|---|---|
| Swift 6 language mode (strict concurrency) | data races, actor isolation mistakes, at compile time |
| swift-format (`swift format`, ships with the toolchain) | formatting |
| SwiftLint (`--strict`) | force unwraps, force casts, complexity, style |
| Periphery (`periphery scan`) | unused declarations, protocols, and imports across the project |
| `xcodebuild analyze`, clang-format | Objective-C memory and logic issues, formatting |
| Swift Testing / XCTest (`xcodebuild test`, `swift test`) | behavior |
| argent (`argent-ui-testing`, `argent-create-e2e`) | the flow on a real simulator, recorded as an e2e test |

## Setup

1. Swift 6 language mode in the package or target settings, with "Treat Warnings as Errors" on.
2. `.swift-format` from `swift format dump-configuration`; `.swiftlint.yml` with `opt_in_rules: [force_unwrapping, implicitly_unwrapped_optional]` and `excluded: [.build, Pods, DerivedData]`; Periphery with `brew install periphery` (a machine tool: ask the user first) and `periphery scan --setup` to write `.periphery.yml`.
3. One check command (a `Makefile` or script):
   - check: `swift format lint --strict --recursive Sources Tests && swiftlint --strict && periphery scan --strict && xcodebuild test -scheme <App> -destination 'platform=iOS Simulator,name=<device>'`
   - fast check: a script that lints the changed files and runs their suites (`Foo.swift` is covered by `FooTests`):
     ```bash
     #!/bin/bash
     set -euo pipefail
     files=$({ git diff --name-only --diff-filter=d HEAD; git ls-files --others --exclude-standard; } | grep '\.swift$' || true)
     [ -n "$files" ] || exit 0
     suites=$(sed -E 's|.*/||; s|(Tests)?\.swift$|Tests|' <<<"$files" | sort -u)
     tr '\n' '\0' <<<"$files" | xargs -0 swift format lint --strict
     tr '\n' '\0' <<<"$files" | xargs -0 swiftlint lint --strict
     swift test --filter "$(paste -sd '|' - <<<"$suites")"
     ```
     In an app, the last line becomes `xcodebuild test -scheme <App> -destination '…'` with one `-only-testing:<App>Tests/<Suite>` for each suite that exists.
   Use the project's real source folders in place of `Sources Tests` (an app target often has `<App>/` and `<App>Tests/`).
   For a Swift package, `swift test` replaces `xcodebuild test`. In an Expo app, prebuild regenerates `ios/`: run swift-format and SwiftLint on the tracked module sources (`modules/<name>/ios`) and keep their config files there, never in `ios/`.
4. Name both in the project's `AGENTS.md`.
5. Verify on a simulator: set it up with argent (`argent-targets`), run the app, drive the changed flow, and save it as an e2e test (`argent-create-e2e`).
6. Prove it: a force unwrap, a mutable global shared across tasks, and a misformatted line; the check must fail. Revert them.

## App architecture

For a native app: SwiftUI views over `@Observable` models owned by the view or injected through the environment; one model per screen exposing an enum state (loading, loaded, failed). Data access goes through protocols at real seams only (network, persistence, system services), implemented with `URLSession` async/await and SwiftData or Core Data, so tests swap in fakes. Features live in local Swift packages (`Packages/<Feature>`) that depend on shared core packages, never on each other. Test models with Swift Testing and UI flows with argent.

## What this enforces, and what stays with you

- Concurrency bugs fail the build; force unwraps fail the lint; dead code fails Periphery.
- Still on you: Keychain for secrets (never `UserDefaults`), permission prompts at the moment of use with a clear purpose string, and main-actor UI updates only.
