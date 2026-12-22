# 🎯 Tailwind CSS and responsive layout

## 💡 Convention

- **Tokens, not values.** Colors, radii, fonts, spacing scales, and shadows live in `@theme` in the app's CSS entry file, with light and dark values as CSS variables. Their values come from the project's `DESIGN.md`; the default shadcn/ui theme is only the starting point. Components use the token utilities (`bg-primary`, `text-muted-foreground`, `rounded-lg`). Arbitrary values (`w-[437px]`, `#7c3aed`) only for a one-off the design really needs, never for a color.
- **Depth is a scale.** Define the elevation levels once (`--shadow-raised`, `--shadow-floating`, and a surface tone for each level) and use them by role. Not the same `shadow-sm` on every card.
- **Mobile first.** Unprefixed classes style the phone; `sm:`, `md:`, `lg:` add to larger screens. Design at 375px first, then check 768px and 1280px.
- **Fluid over fixed.** No fixed widths or heights on containers: `w-full max-w-*`, `min-h-*`, `flex-1`, `grid` with `auto-fit`/`minmax`. Add `min-w-0` to flex and grid children that hold text so long content truncates (`truncate`, `line-clamp-*`) instead of overflowing.
- **Container queries for components.** A component that lives in different widths (a card in a sidebar and in a grid) responds to its container (`@container` and `@md:`), not the viewport.
- **Spacing rhythm.** Space between siblings with `gap-*` on the parent or `space-y-*`, not margins on each child. Use a small set of steps (for example 2, 4, 6, 8, 12) consistently.
- **Variants in one place.** Component variants (size, intent) go through `cva` with complete class strings, as shadcn/ui does. Never build a class from pieces (`` `bg-${color}-500` ``): Tailwind can't see it.
- **States are styled.** Every interactive element has `hover:`, `focus-visible:` (a visible ring), `disabled:`, and `aria-invalid:` styles. Motion respects `motion-reduce:`.
- **Plain CSS only for what utilities can't say:** complex animations (`@keyframes` in `@theme`), third-party widget overrides, and `@utility` for a pattern repeated across many files.

## 🏆 Benefits

- The same screen works from a phone to a wide monitor without per-page fixes.
- Restyling the product is a token change, not a hunt through components.
- Class lint and sorting make every diff readable and catch dead or conflicting classes.

## 👀 Examples

### ✅ Good: tokens, mobile first, safe overflow

```tsx
<ul className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
    {projects.map((project) => (
        <li key={project.id} className="flex min-w-0 items-center gap-3 rounded-lg border bg-card p-4">
            <Avatar name={project.owner} />
            <p className="truncate font-medium">{project.name}</p>
        </li>
    ))}
</ul>
```

### ❌ Bad: fixed widths, raw colors, desktop first

```tsx
<div style={{ display: 'flex' }}>
    {projects.map((project) => (
        <div key={project.id} className="w-[320px] mr-4 bg-[#f3f4f6] text-[#7c3aed] max-md:w-full">
            <p>{project.name}</p>
        </div>
    ))}
</div>
```

## 🧐 Real world examples

- <!-- Link the CSS entry file with @theme and a responsive page once they exist -->

## 🔗 Related agreements

- [React structure](react-structure.md)
- [Inertia forms and UI states](inertia-forms-and-states.md)
- `momotombo-mode`: `kitchens/react.md` (Tailwind lint), `playbooks/ui.md`
