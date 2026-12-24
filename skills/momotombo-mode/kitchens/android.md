# Kitchen: Android native (Kotlin, Java)

For native Android apps (Kotlin, Jetpack Compose) and the Android side of Expo native modules (`modules/<name>/android`). Verified against the Android Gradle Plugin, Android Lint, Spotless, and detekt docs (December 2026). Check the installed versions' docs before changing this setup.

The installed skills own the how-to: `expo-module` (Expo Modules API, from Kotlin), `kotlin-tooling-java-to-kotlin` for converting Java, and `react-native-best-practices` for the bridge to JS. Write new code in Kotlin; Java only where the project already uses it.

## Tools

| Tool | Catches |
|---|---|
| Android Lint (`./gradlew lint`, `warningsAsErrors`) | API level misuse, missing permissions, leaks, accessibility, performance |
| Spotless with ktlint (Kotlin) and google-java-format (Java) | formatting |
| detekt | Kotlin complexity, code smells, unsafe calls |
| JUnit + Robolectric (`./gradlew test`), instrumented tests (`connectedAndroidTest`) | behavior |
| argent (`argent-ui-testing`, `argent-create-e2e`) | the flow on a real emulator, recorded as an e2e test |

## Setup

1. Add the Gradle plugins `com.diffplug.spotless` and detekt (check the plugin id of the detekt version you install; detekt 2 changed it). Spotless: `kotlin { ktlint() }`, `kotlinGradle { ktlint() }`, and `java { googleJavaFormat() }` when there is Java.
2. Android Lint in the app module: `lint { warningsAsErrors = true; abortOnError = true; checkDependencies = true }`. For an existing app, create a baseline only with the user's approval (`principles/never-lower-the-bar.md`).
3. Kotlin compiler: `kotlin { compilerOptions { allWarningsAsErrors = true } }`.
4. One check command (a Gradle task or a script):
   - check: `./gradlew spotlessCheck detekt lint test`
   - fast check: a script that runs the tests of the changed classes (`Foo.kt` is covered by `FooTest`); Gradle already skips the modules whose inputs didn't change:
     ```bash
     #!/bin/bash
     set -euo pipefail
     files=$({ git diff --name-only --diff-filter=d HEAD; git ls-files --others --exclude-standard; } | grep -E '\.(kt|java)$' || true)
     [ -n "$files" ] || exit 0
     tests=()
     while IFS= read -r class; do tests+=(--tests "*$class"); done < <(sed -E 's|.*/||; s|(Test)?\.[a-z]+$|Test|' <<<"$files" | sort -u)
     ./gradlew spotlessCheck detekt testDebugUnitTest "${tests[@]}"
     ```
     A module with no matching test must not fail: `android { testOptions { unitTests.all { it.filter.isFailOnNoMatchingTests = false } } }`.
   In an Expo app with Continuous Native Generation, `npx expo prebuild --clean` regenerates `android/`, so never configure plugins or lint settings there. Format and lint the tracked module sources (`modules/<name>/android/src`) with the ktlint and detekt command-line tools from the app's `check`, and run the module's unit tests through the generated project in CI (`npx expo prebuild && cd android && ./gradlew :<module>:testDebugUnitTest`).
5. Name both in the project's `AGENTS.md`.
6. Verify on a device: boot an emulator with argent (`argent-targets`), run the app, drive the changed flow, and save it as an e2e test (`argent-create-e2e`).
7. Prove it: a `!!` on a nullable value, an unused private function, and a misformatted line; the check must fail. Revert them.

## App architecture

For a native app, follow Google's app architecture guide: a UI layer (Compose screens and a `ViewModel` exposing one `StateFlow<UiState>`, where `UiState` is a sealed interface for loading, content, and error), an optional domain layer (use cases), and a data layer (repositories over Room, Retrofit or Ktor, DataStore). Inject with Hilt. Feature modules (`:feature:<name>`) depend on `:core:*` modules, never on each other. Test ViewModels with `kotlinx-coroutines-test` and a fake repository, screens with the Compose UI test APIs.

## What this enforces, and what stays with you

- Lint and compiler warnings are errors; formatting is never discussed in review.
- Still on you: coroutines on the right dispatcher (no I/O on main), lifecycle-aware collection, runtime permissions requested at the moment of use, and no secrets in `BuildConfig` or resources.
