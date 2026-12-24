# Production ready

Would this survive real users, real data, and an attacker? Run it only from `playbooks/integrate.md`, once per change, and only for the lenses the change touched. For each item, show the evidence (a test, a command's output, a screenshot) or fix it now.

**Users and roles**
- One test per role for every protected action: the allowed role succeeds, every other role and a guest get 403 or a redirect, and another user's record by id fails.
- The main user flow runs end to end on the real surface.

**Security**
- Every input validated and every action authorized on the server; mass assignment closed (never `$request->all()`).
- Uploads checked by type and size and stored outside the web root. No raw HTML from users.
- Rate limits on login, signup, password reset, OTP, and anything that sends mail or SMS or costs money.
- No secrets or personal data in logs, errors, analytics, or prompts: log the record id, the action, and the outcome.

**Database** (`docs/database/postgres-migrations.md`)
- `NOT NULL`, foreign keys, and unique indexes in the database, not only in code. An index for every new `WHERE`, `ORDER BY`, and foreign key.
- List endpoints checked for N+1 with the query log on realistic data.
- Migrations reversible and safe on a large table (no long locks; expand, migrate, contract for renames).
- Multi-step writes in a transaction. Jobs and webhooks can run twice.

**Backend**
- Outbound HTTP has timeouts and retries with backoff. Slow work runs in queued jobs with a retry limit. Lists are paginated.
- Each job, webhook, payment, and AI call writes one structured log per outcome (action, record id, result, duration) and reports failures to the error tracker. Trigger it and read the entry.

**Frontend and mobile**
- Loading, empty, error, and success seen on screen, at 375, 768, and 1280px with no overflow. Reuse the screenshots `playbooks/ui.md` took.
- Keyboard path, visible focus, labels, contrast; no console errors during the flow.

**DevOps**
- New environment variables in `.env.example`, read only through `config/` in Laravel. A new external service (queue, bucket) is in `AGENTS.md`, with how to run it locally.
- The app boots from a clean checkout with the documented commands, and CI runs the full check.

**Other stacks**: the same lenses, plus:
- Go: a `context` deadline on every outbound call and query; `go test -race` green.
- Rust: no `unsafe` without a stated invariant and a test; `sqlx` checked queries; secrets wrapped with `secrecy`.
- Android: no exported component without a permission, cleartext off, secrets in the Keystore, R8 on in release.
- iOS: App Transport Security on, secrets in the Keychain, personal data logged only with `privacy: .private`.
- Expo: no secrets in `EXPO_PUBLIC_*`, tokens in `expo-secure-store`, deep link parameters validated, update code signing on for over-the-air updates.

**Reply:** one line per lens with its evidence, what you fixed, and what is open and why (a production secret, a paid service, a design decision).
