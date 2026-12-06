# Catalog: solved problems

The usual answer per stack for problems agents tend to hand-roll. Read only the section for the stack you are working in. Check the project first: if it already solves the problem another way, follow it. Read the package's current docs for the installed version; this list names packages, not versions. Criteria for installing are in `principles/use-the-ecosystem.md`.

## Laravel

| Problem | Use |
|---|---|
| Input validation | Form Requests with built-in rules (`Rule::enum`, `Rule::unique`, `Password::defaults()`, `email:rfc,dns`, `date`, `after`) |
| Phone numbers | `propaganistas/laravel-phone` |
| Business hours, schedules | `spatie/opening-hours` |
| Dates, time zones | Carbon (ships with Laravel) |
| Money, currency | `brick/money` (or `moneyphp/money` if the project has it) |
| DTOs, typed request/response data | `spatie/laravel-data` |
| Roles and permissions | Policies and Gates; `spatie/laravel-permission` when roles are data |
| Model states and transitions | backed enums; `spatie/laravel-model-states` when transitions have rules |
| Files and media | Laravel Storage; `spatie/laravel-medialibrary` for attached media and conversions |
| CSV import/export | `league/csv` |
| PDF | `spatie/laravel-pdf` |
| Slugs, string helpers | `Str::slug`, `Str` and `Stringable` |
| Activity log, audit | `spatie/laravel-activitylog` |
| Settings | `spatie/laravel-settings` |
| Query filters and sorting from the URL | `spatie/laravel-query-builder` |
| Rate limiting, retries, locks | `RateLimiter`, `retry()`, `Cache::lock()` |
| HTTP clients to third parties | `Http` facade; `saloonphp/saloon` for a full SDK |

## React (web, Inertia)

| Problem | Use |
|---|---|
| Any UI control (dialog, select, combobox, popover, tabs, tooltip, sheet) | shadcn/ui: `npx shadcn@latest add <component>` |
| Date and date-range pickers | shadcn `calendar` / `date-picker` (react-day-picker) |
| Toasts | shadcn `sonner` |
| OTP input | shadcn `input-otp` |
| Command palette | shadcn `command` (cmdk) |
| Data tables | shadcn `data-table` (`@tanstack/react-table`) |
| Forms with Inertia | Inertia `<Form>` / `useForm` |
| Schemas, parsing external data | `zod` |
| Phone input and formatting | `libphonenumber-js` (`react-phone-number-input` for the field) |
| Dates, time zones | `date-fns` + `@date-fns/tz` (or `Temporal` where supported) |
| Number, currency, relative time formatting | `Intl.NumberFormat`, `Intl.RelativeTimeFormat` |
| Client-fetched data | TanStack Query (`kitchens/react.md`) |
| Icons | `lucide-react` (ships with shadcn/ui) |
| Class merging | `cn()` from shadcn (`clsx` + `tailwind-merge`) |
| Charts | shadcn `chart` (Recharts) |
| A control shadcn/ui doesn't have (tree, color picker, token input, rating, timeline) | UI SDK (`@ui-sdk/react`, Vercel, Apache-2.0): unstyled, accessible behaviors, styled with the project's Tailwind tokens. Beta: pin the exact version, import per component (`@ui-sdk/react/tree`), and add its skill to the project only when you adopt it (`npx skills add vercel-labs/ui --skill ui-sdk`). Never to replace shadcn/ui components the project already uses. |

## Expo (React Native)

| Problem | Use |
|---|---|
| Native controls (sheets, pickers, switches, menus, sliders) | `@expo/ui` |
| Navigation | Expo Router |
| Images | `expo-image` |
| Secure tokens | `expo-secure-store` |
| Forms | `react-hook-form` + `zod` |
| Server state | TanStack Query |
| Client state shared across screens | Zustand (`docs/mobile/server-and-client-state.md`); never a copy of server data |
| Lists | `@shopify/flash-list` |
| Animations, gestures | Reanimated, Gesture Handler (`expo-animation`) |
| Haptics | `expo-haptics` |
| Dates | `date-fns` |

## Go

| Problem | Use |
|---|---|
| HTTP routing | `net/http` `ServeMux` (method and path patterns); `chi` for middleware groups |
| Validation | `go-playground/validator` |
| Config from env | `caarlos0/env` |
| Logging | `log/slog` |
| SQL | `sqlc` (typed queries from SQL) with `pgx` |
| Migrations | `pressly/goose` or `golang-migrate` |
| CLI | `spf13/cobra` |
| Testing helpers | `testing` + `google/go-cmp`; `testcontainers-go` for a real Postgres |
| Retries, backoff | `cenkalti/backoff` |
| UUIDs | `google/uuid` |

## Rust

| Problem | Use |
|---|---|
| Errors | `thiserror` (libraries), `anyhow` (binaries) |
| Serialization | `serde`, `serde_json` |
| Async runtime | `tokio` |
| HTTP server | `axum` |
| HTTP client | `reqwest` |
| SQL | `sqlx` (compile-time checked queries) |
| CLI | `clap` (derive) |
| Logging, tracing | `tracing`, `tracing-subscriber` |
| Dates, time zones | `jiff` (or `chrono` if the project has it) |
| Validation | `validator`; newtypes with `TryFrom` for domain values |

## Android (Kotlin)

| Problem | Use |
|---|---|
| UI, navigation | Jetpack Compose, Material 3, Navigation Compose (type-safe routes) |
| State, lifecycle | `ViewModel`, `StateFlow`, `collectAsStateWithLifecycle` |
| Dependency injection | Hilt |
| Local database | Room |
| Key-value settings | DataStore |
| HTTP, JSON | Retrofit or Ktor client, `kotlinx.serialization` |
| Images | Coil |
| Background work | WorkManager |
| Secure storage | Android Keystore (directly, or through Tink); `androidx.security:security-crypto` is deprecated |
| Dates | `java.time` (with desugaring below API 26) |
| Phone numbers | `libphonenumber` |

## iOS (Swift)

| Problem | Use |
|---|---|
| UI, navigation | SwiftUI, `NavigationStack` |
| State | `@Observable` (Observation) |
| Persistence | SwiftData (or Core Data if the project has it) |
| HTTP, JSON | `URLSession` async/await, `Codable` |
| Images | `AsyncImage`; Nuke or Kingfisher for caching at scale |
| Secure storage | Keychain Services (or a wrapper the project has) |
| Background work | `BackgroundTasks` |
| Dates, number and currency formatting | `Date.FormatStyle`, `FormatStyle` APIs |
| Phone number detection | `NSDataDetector`; PhoneNumberKit for parsing and formatting |
| Logging | `os.Logger` |
