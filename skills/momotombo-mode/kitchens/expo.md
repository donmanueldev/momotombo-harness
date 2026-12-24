# Kitchen: Expo (React Native)

Verified against docs.expo.dev for SDK 58 (React Native 0.88) in November 2026: the React Compiler, ESLint, unit testing, typed routes, environment variables, CNG, and MCP guides. Check the docs for the project's SDK before changing this setup.

The Expo plugin skills own the how-to of routing (`expo-router`), native UI (`expo-native-ui`, `expo-ui`), animation (`expo-animation`), data fetching (`expo-data-fetching`), native modules (`expo-module`), builds and updates (`eas-*`), and upgrades (`expo-upgrade`). Software Mansion's `react-native-best-practices` owns performance and its libraries (Reanimated, Gesture Handler, Screens). Use those skills; this kitchen only sets up what rejects bad code.

## Tools

| Tool | Catches |
|---|---|
| React Compiler | memoizes for you; no manual `useMemo`, `useCallback`, `memo` |
| `eslint-config-expo` (via `npx expo lint`) | Expo and React rules; on SDK 55 and later it includes the React Compiler rules |
| `eslint-plugin-react-you-might-not-need-an-effect` (`strict`) | effects used for derived state, event logic, chained updates |
| TypeScript `strict` + typed routes | untyped code and links to routes that don't exist |
| `npx expo install --check`, `npx expo-doctor` | dependency versions that don't match the SDK, broken project config |
| knip | unused files, exports, types, and dependencies |
| jscpd | copy-pasted blocks |
| Jest (`jest-expo`) | behavior |

## Setup

1. Install packages with `npx expo install <package>`, never `npm install`, so versions match the SDK.
2. In `app.json`: `"experiments": { "reactCompiler": true, "typedRoutes": true }`.
3. Run `npx expo lint` once to create the ESLint config if there is none.
4. Install `eslint-plugin-react-you-might-not-need-an-effect` and add its `configs.strict` to `eslint.config.js`, plus the `no-restricted-imports` and `no-restricted-properties` rules that ban manual `useMemo`, `useCallback`, and `memo` from `kitchens/react.md`. Below SDK 55, also install `eslint-plugin-react-compiler` and add `reactCompiler.configs.recommended`. For dead code and duplication: `npx expo install knip jscpd -- --save-dev` (knip detects Expo Router's `app/` entry files through its Expo plugin; run `npx knip` once and add anything it reports as a false positive to `knip.json` `ignore`), and a `.jscpd.json` with `{ "path": ["app", "src"], "minTokens": 70, "threshold": 1, "gitignore": true, "exitCode": 1, "reporters": ["console"] }`.
5. `tsconfig.json`: `"strict": true`, and keep the generated `expo-env.d.ts` and `.expo/types` in `include` (typed routes). Git-ignore `expo-env.d.ts`.
6. Tests: `npx expo install jest-expo jest @types/jest --dev` and `"jest": { "preset": "jest-expo" }` in `package.json`. SDK 58 needs Jest 30; test screens with `@testing-library/react-native` 14 or later, not `react-test-renderer`.
7. Scripts in `package.json`:
   ```json
   "check": "tsc --noEmit && expo lint -- --max-warnings 0 && knip && jscpd && expo install --check && npx expo-doctor && jest && npm audit --omit=dev",
   "check:fast": "tsc --noEmit --incremental --tsBuildInfoFile node_modules/.cache/tsbuildinfo && expo lint -- --max-warnings 0 && jest --onlyChanged --passWithNoTests"
   ```
   `expo lint` caches, so it re-lints only changed files.
8. Native folders: with Continuous Native Generation, keep `/ios` and `/android` in `.gitignore` and regenerate them with `npx expo prebuild --clean`.
9. Environment variables: read them only as `process.env.EXPO_PUBLIC_NAME` (static dot access; destructuring and `process.env['NAME']` are not inlined). Git-ignore `.env.local`. `EXPO_PUBLIC_*` values ship in the bundle: never secrets.
10. Verify on a simulator, not only in tests: `npx expo run:ios` (or `run:android`), then drive the changed flow with argent (`argent-metro-debugger`, `argent-ui-testing`) and save it as an e2e test with `argent-create-e2e`. Native module code (`modules/<name>/android`, `ios`) also follows `kitchens/android.md` and `kitchens/ios.md`.
11. Prove it: add a component that copies a prop into state with `useEffect`, a `<Link href="/missing">`, an exported function nothing imports, and a duplicated 15-line block; `npm run check` must fail. Revert them.

Check native config (`app.json`, config plugins, permissions) against the Expo docs for the project's SDK before changing it.
