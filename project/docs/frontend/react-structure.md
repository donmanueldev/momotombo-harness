# 🎯 React structure (Inertia)

## 💡 Convention

| Folder | Holds |
|---|---|
| `resources/js/pages` | one Inertia page per route: typed props in, components out, no data fetching or business rules |
| `resources/js/layouts` | app and auth layouts |
| `resources/js/components/ui` | shadcn/ui components, added with `npx shadcn@latest add`; change them only to restyle |
| `resources/js/components/<domain>` | components for one area of the product (`bookings/`, `billing/`) |
| `resources/js/hooks` | reusable client logic shared by several components |
| `resources/js/lib` | pure helpers with no React (formatting with `Intl`, `cn()`) |
| `resources/js/types` | shared types; page props come from the server's Data classes when generated |
| `resources/js/actions`, `routes` | Wayfinder-generated route and controller functions; never hand-write URLs |

- A component used by one area lives in that area's folder; move it to `components/` only when a second area uses it.
- Derived values come from the server in props or are computed in render, never copied into state (`principles/derive-dont-sync.md`).
- Before writing a component, check `components/ui` and the shadcn registry; before writing a helper, check the platform (`Intl`, `URL`, `structuredClone`) and `catalog.md`.

## 🏆 Benefits

- A new screen follows one path: page → domain components → ui components.
- Generated code (shadcn, Wayfinder) stays generated, so upgrades are a command, not a merge.
- No duplicate buttons, dialogs, or date helpers across areas.

## 👀 Examples

### ✅ Good: a page that composes

```tsx
export default function BookingsIndex({ bookings }: { bookings: BookingData[] }) {
    return (
        <AppLayout>
            {bookings.length === 0 ? <BookingsEmptyState /> : <BookingsTable bookings={bookings} />}
        </AppLayout>
    );
}
```

### ❌ Bad: a page that fetches, formats, and hand-builds a dialog

```tsx
export default function BookingsIndex() {
    const [bookings, setBookings] = useState([]);
    useEffect(() => { fetch('/api/bookings').then((r) => r.json()).then(setBookings); }, []);
    const fmt = (d: string) => d.split('T')[0].split('-').reverse().join('/');
    return <div className="fixed inset-0 bg-black/50">...</div>;
}
```

## 🧐 Real world examples

- <!-- Link a page and its domain components once they exist -->

## 🔗 Related agreements

- [Inertia forms and UI states](inertia-forms-and-states.md)
- `momotombo-mode`: `playbooks/ui.md`, `catalog.md`
