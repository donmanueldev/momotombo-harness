# Architecture

The decisions Momotombo made. In an existing codebase its structure wins: follow it next to existing code, and never restructure code you weren't asked to touch.

- **One Action per business operation.** Controllers, pages, and screens only adapt it to HTTP or UI. It receives plain data, never an HTTP request, a UI component, or a vendor SDK. The folders are in the project's `docs/backend/laravel-layers.md` and `docs/frontend/react-structure.md`.
- **An interface only for an external service** (payments, mail, SMS, AI, storage), so tests swap in a fake. Never for internal code with one implementation, and no layer that only forwards a call.
- **States are one enum** with its allowed transitions, not several booleans. Money, phone numbers, and time ranges are value objects.
- **Derived values are computed where they are read.** No copy kept equal by an effect, a watcher, or an observer.
- **Validate and authorize once, on the server, at the entry point.** Inside, trust the types.
- **Jobs, webhooks, and commands can run twice** without changing the result: record what was processed, and use an idempotency key for charges and messages.
- **Replacing something moves every caller and deletes the old path in the same change.** The exception is callers you don't deploy (a database read mid-deploy, an API that shipped mobile apps call): expand, migrate, and contract in a later release, and note when the contract step is due.

**Bad:** `BookingServiceInterface` with one `BookingService` that forwards to a manager. **Good:** Form Request → `CreateBooking` Action → `PaymentGateway` with `StripeGateway` and a fake for tests.
