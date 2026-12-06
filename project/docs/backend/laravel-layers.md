# 🎯 Laravel layers

## 💡 Convention

Each kind of code has one home, and dependencies point inward: HTTP adapts to Actions, Actions use models, value objects, and contracts, and nothing inside depends on HTTP or a vendor SDK.

| Folder | Holds | Depends on |
|---|---|---|
| `app/Http/Controllers` | receive a Form Request, call one Action, return a response | Requests, Actions, Resources |
| `app/Http/Requests` | validation and `authorize()` for every input | rules, Policies |
| `app/Policies` | who may do what | models |
| `app/Actions` | one business operation each, `handle()` only | models, Data, Enums, Contracts |
| `app/Data` | typed input and output (`spatie/laravel-data`) | Enums, value objects |
| `app/Enums` | backed enums for statuses, types, roles | nothing |
| `app/Models` | Eloquent models, relations, casts, scopes | Enums, value objects |
| `app/Contracts` | interfaces for external services only (payments, SMS, AI, storage) | Data |
| `app/Services/<Vendor>` | the adapter that implements a contract with the vendor's SDK | Contracts, the SDK |
| `app/Jobs`, `app/Listeners` | async work that calls an Action | Actions |

Bind each contract to its adapter in a service provider. Tests use a fake adapter or the framework fakes (`Http::fake()`, `Mail::fake()`, `Queue::fake()`). The rules are enforced by Pest architecture tests in `tests/Unit/ArchTest.php`, so a violation fails the check.

## 🏆 Benefits

- An agent knows where the next feature goes without exploring the codebase.
- A vendor change touches one adapter; Actions and tests stay the same.
- Architecture drift fails CI instead of waiting for a reviewer.

## 👀 Examples

### ✅ Good: the rules as Pest architecture tests

```php
arch()->preset()->php();
arch()->preset()->security();
arch()->preset()->laravel();

arch('actions do not touch HTTP')
    ->expect('App\Actions')
    ->not->toUse(['Illuminate\Http\Request', 'Illuminate\Support\Facades\Request']);

arch('actions expose handle')
    ->expect('App\Actions')
    ->toHaveMethod('handle');

arch('controllers delegate to actions')
    ->expect('App\Http\Controllers')
    ->not->toUse('Illuminate\Support\Facades\DB');

arch('vendor SDKs live only in their adapter')
    ->expect('Stripe')
    ->toOnlyBeUsedIn('App\Services\Stripe');
```

### ❌ Bad: the vendor SDK inside an Action

```php
final class CreateBooking
{
    public function handle(User $user, BookingData $data): Booking
    {
        $charge = (new \Stripe\StripeClient(config('services.stripe.secret')))
            ->charges->create(['amount' => $data->total->getMinorAmount()->toInt()]);

        return $user->bookings()->create([...$data->toArray(), 'charge_id' => $charge->id]);
    }
}
```

Tests can't run without Stripe, and switching providers means rewriting the Action. Inject a `PaymentGateway` contract instead.

## 🧐 Real world examples

- <!-- Link tests/Unit/ArchTest.php and an Action with its contract once they exist -->

## 🔗 Related agreements

- [Thin controllers and Actions](thin-controllers-and-actions.md)
- `momotombo-mode`: `principles/deep-modules.md`, `catalog.md`
