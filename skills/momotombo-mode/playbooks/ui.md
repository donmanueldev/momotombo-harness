# UI

For any screen or component that is created or changes. Called from `playbooks/feature.md` and `playbooks/big-feature.md`.

**Outcome:** a screen built from the design system that handles every state, reads as designed rather than generated, and is proven on the real surface.

**Size it.** A copy, color, or spacing tweak to an existing screen: steps 1 to 3 and one screenshot at the width it affects. A new screen, a new component, or a layout change: every step.

1. Compose, don't invent. Use the project's design-system components: on web, add missing ones with `npx shadcn@latest add <component>`; never hand-write a dialog, select, combobox, date picker, toast, or table (`catalog.md`). On Expo, native controls from `@expo/ui` (`expo-ui`, `expo-native-ui`); on native Android, Material 3 Compose components; on native iOS, SwiftUI system controls. Spacing, color, radius, and type come from the project's tokens (`@theme`), never one-off values.
2. Every state: loading, empty (says what to do next), error (what happened and how to recover), success. Forms: inline field errors, a pending submit that blocks double sends, input kept on error (`docs/frontend/inertia-forms-and-states.md` in Laravel projects).
3. Copy says what the action does, in the product's words. No filler headings, emoji labels, or "Welcome to your dashboard".
4. Look and fix, at most 3 rounds: open the screen (web: `agent-browser`; mobile: a local simulator or emulator driven with argent, `argent-test-ui-flow`), screenshot it at 375px, 768px, and 1280px (phone and tablet on mobile), and critique it against the checklist in this step, reading `web-design-guidelines` and `unslop` only the first time in a session: spacing rhythm, hierarchy, alignment, contrast, focus states, and the AI tells (purple gradients, glows, gradient text, uppercase tracked labels, cards inside cards, centered everything). Fix the worst problem first, then screenshot again.
5. Break it once with worst-case data (`break-ui`): long names, empty lists, huge numbers, missing fields, non-Latin text. Fix what overflows or breaks.
6. Accessibility: a label for every control, visible focus, a full keyboard path, text contrast of at least 4.5:1, touch targets of at least 44pt on mobile, reduced motion respected.

**Stop:** when the last screenshot shows no problem you would fix and the worst-case data renders. Inconclusive or untaken screenshots are not a pass.

**Reply:** the final screenshots (phone and desktop), what each round fixed, and the components you added.
