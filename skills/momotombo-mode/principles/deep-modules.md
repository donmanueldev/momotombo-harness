# Deep modules

**When:** deciding where code goes, what a class or function exposes, or whether to add an interface. The `codebase-design` skill has the full vocabulary (module, interface, depth, seam, adapter).

- A module is deep when a small interface hides a lot of behavior. Prefer one `CreateBooking` Action that validates availability, charges, and notifies over five shallow classes that each forward a call.
- One reason to change per module: an Action or use case does one business operation; a controller, page, or screen only adapts it to HTTP or UI.
- Dependencies point inward: domain logic and Actions never import HTTP requests, UI components, or vendor SDKs. They receive plain data, models, and value objects.
- An interface only at a real seam: an external service (payments, mail, SMS, AI, storage, a third-party API), so tests swap in a fake and the vendor can change. Never an interface with one implementation for internal code.
- Domain concepts get a type: a backed enum, a value object (`Money`, `PhoneNumber`, `TimeRange`), or a DTO, not loose strings and arrays passed through layers.
- Follow the project's architecture docs (`docs/backend/laravel-layers.md`, `docs/frontend/react-structure.md`, or its own): each kind of code has one home, so the next feature knows where to go without exploring.
- In an existing codebase, its structure wins: follow it for code you add next to existing code, and apply these rules to new modules and to code you are already changing. Never restructure untouched code to fit them (`principles/smallest-change.md`).
**Bad:** a controller that validates, queries, charges Stripe, and sends mail; or `BookingServiceInterface` with one `BookingService`. **Good:** Form Request → `CreateBooking` Action → `PaymentGateway` interface with `StripeGateway` and a fake for tests.
