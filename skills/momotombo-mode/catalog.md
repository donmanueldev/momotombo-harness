# Catalog: solved problems

The usual answer per stack for problems agents tend to hand-roll. Read only the section for the stack you are working in. Check the project first: if it already solves the problem another way, follow it. Read the package's current docs for the installed version; this list names packages, not versions. Criteria for installing are in `principles/use-the-ecosystem.md`.

## Laravel

| Problem | Use |
|---|---|
| Input validation | Form Requests with built-in rules (`Rule::enum`, `Rule::unique`, `Password::defaults()`, `email:rfc,dns`, `date`, `after`) |
| Phone numbers | `propaganistas/laravel-phone` |
| Business hours, schedules | `spatie/opening-hours` |
| Money, currency | `brick/money` (or `moneyphp/money` if the project has it) |
| DTOs, typed request/response data | `spatie/laravel-data` |
| Roles and permissions | Policies and Gates; `spatie/laravel-permission` when roles are data |
| Model states and transitions | backed enums; `spatie/laravel-model-states` when transitions have rules |
| Files and media | Laravel Storage; `spatie/laravel-medialibrary` for attached media and conversions |
| CSV import/export | `league/csv` |
| PDF | `spatie/laravel-pdf` |
| Activity log, audit | `spatie/laravel-activitylog` |
| Settings | `spatie/laravel-settings` |
| Query filters and sorting from the URL | `spatie/laravel-query-builder` |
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
| Client-fetched data | TanStack Query (`kitchens/react.md`, Rules for this stack) |
| Charts | shadcn `chart` (Recharts) |
| A control shadcn/ui doesn't have (tree, color picker, token input, rating, timeline) | UI SDK (`@ui-sdk/react`, Vercel, Apache-2.0): unstyled, accessible behaviors, styled with the project's Tailwind tokens. Beta: pin the exact version, import per component (`@ui-sdk/react/tree`), and add its skill to the project only when you adopt it (`npx skills add vercel-labs/ui --skill ui-sdk`). Never to replace shadcn/ui components the project already uses. |

## Expo (React Native)

| Problem | Use |
|---|---|
| Native controls (sheets, pickers, switches, menus, sliders) | `@expo/ui` |
| Images | `expo-image` |
| Secure tokens | `expo-secure-store` |
| Forms | `react-hook-form` + `zod` |
| Server state | TanStack Query |
| Client state shared across screens | Zustand (`docs/mobile/server-and-client-state.md`); never a copy of server data |
| Lists | `@shopify/flash-list` |
| Animations, gestures | Reanimated, Gesture Handler (`expo-animation`) |

## Go, Rust, Android, iOS

Only the choices that aren't obvious; for the rest, the standard library and the platform's own APIs.

| Stack | Use |
|---|---|
| Go | `net/http` `ServeMux`, `chi` only for middleware groups; `sqlc` with `pgx`; `pressly/goose`; `caarlos0/env`; `log/slog`; `google/go-cmp` and `testcontainers-go` in tests |
| Rust | `thiserror` in libraries, `anyhow` in binaries; `axum`; `sqlx`; `tracing`; `jiff` for dates (`chrono` if the project has it) |
| Android | Compose, Material 3, Navigation Compose; Hilt; Room; DataStore; `kotlinx.serialization`; Coil; secrets in the Keystore (`androidx.security:security-crypto` is deprecated); `libphonenumber` |
| iOS | SwiftUI, `@Observable`, SwiftData; `URLSession`; Nuke for image caching at scale; Keychain; PhoneNumberKit |
