# Production ready

The team lead's pass before work is called done: would this survive real users, real data, and an attacker? Run it at the end of `playbooks/feature.md` and `playbooks/big-feature.md`, and in `playbooks/integrate.md`. Check only the lenses for the layers the change touched; skip the rest and say so.

**Outcome:** every touched layer checked with evidence, gaps fixed, and nothing claimed that wasn't run.

## Lenses

**Users and roles**
- One test per role for every protected action: the allowed role succeeds and every other role (and a guest) gets 403 or a redirect. Another user's record by id must fail (no IDOR).
- The main user flow runs end to end on the real surface: Pest browser tests or Playwright on web, argent on mobile (`argent-create-e2e` to keep it).

**Security** (`principles/authorize-at-the-boundary.md`, `principles/safe-defaults.md`)
- Every input validated on the server; mass assignment closed (`$fillable` or Data objects, never `$request->all()`).
- Output escaped; no raw HTML from users; uploads checked by type and size and stored outside the web root.
- Rate limits on login, signup, password reset, OTP, and any endpoint that sends mail, SMS, or costs money.
- No secrets or personal data in logs, errors, analytics, or prompts (`principles/secrets-and-pii-never-logged.md`).
- Auth, payments, personal data, uploads, or integrations changed: run `security-reviewer` on the diff.

**Database** (`docs/database/postgres-migrations.md` in Laravel projects)
- Constraints in the database, not only in code: `NOT NULL`, foreign keys, unique indexes for what must be unique.
- An index for every new `WHERE`, `ORDER BY`, and foreign key the feature queries.
- No N+1: lazy loading is off outside production (`Model::shouldBeStrict()`), and list endpoints are checked with the query log on realistic data.
- Migrations are reversible, and safe on a large table (no long locks; expand, migrate, contract for renames).
- Multi-step writes in a transaction; jobs and webhooks idempotent (`principles/idempotent-operations.md`).

**Backend**
- Outbound HTTP has timeouts and retries with backoff; failures are reported, not swallowed (`principles/make-it-observable.md`).
- Slow work (mail, exports, third-party calls) runs in queued jobs with a retry limit.
- Lists are paginated; uploads and payloads have a size limit.

**Frontend and mobile** (`playbooks/ui.md`)
- Loading, empty, error, and success states, seen on screen.
- Screenshots at 375px, 768px, and 1280px on web (or phone and tablet on mobile) with no overflow and no horizontal scroll. Reuse the ones `playbooks/ui.md` already took for this change; take new ones only for screens it didn't cover.
- Keyboard path, visible focus, labels, 4.5:1 contrast; no console errors or warnings during the flow.

**DevOps**
- New environment variables added to `.env.example` with a safe placeholder, read only through `config/` in Laravel (no `env()` outside config files).
- The app boots from a clean checkout with the documented commands (Docker Compose up, migrations, seed data for local only).
- CI runs the project's full check. (The full check itself runs in `playbooks/integrate.md`, not here.)
- A new external dependency (service, queue, bucket) is documented in `AGENTS.md`, with how to run it locally.

**Other stacks**: the lenses above name Laravel tools; apply their equivalent, plus:
- Go: request structs validated at the handler, a `context` deadline on every outbound call and query, placeholders only in SQL, `go test -race` green.
- Rust: no `unsafe` without a stated safety invariant and a test, compile-time checked queries (`sqlx` macros), timeouts on HTTP clients, secrets wrapped so they never print (`secrecy`).
- Android: no exported component without a permission, cleartext traffic off, secrets in the Keystore, R8 on in release builds, no personal data in Logcat.
- iOS: App Transport Security left on, secrets in the Keychain, personal data logged only with `privacy: .private`, file data protection set.
- Expo: no secrets in `EXPO_PUBLIC_*`, tokens in `expo-secure-store`, deep link parameters validated, update code signing on for over-the-air updates.

## Steps

1. List the layers the diff touched.
2. Walk those lenses. For each item, show the evidence (a test name, a command and its output, a screenshot) or fix it now.
3. Anything that needs the user (a production secret, a paid service, a design decision) goes to the reply, not into a guess.

**Stop:** when every item in the touched lenses has evidence or is listed as open.

**Reply:** one line per lens checked, with its evidence; what you fixed; what is open and why.
