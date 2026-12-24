# UI

The screens of a big feature, or any screen or redesign when the user asks for this mode. A single screen asked for on its own uses one design skill, the user's OK on an artifact, and a screenshot, without this playbook.

**Outcome:** a screen with a visual direction chosen for this product, that answers its user's question at a glance, handles every state, and is proven on the real surface.

**The bar: neither generic nor flat.** A clean but thin screen of default components is unfinished. Every screen has:
- **Depth**: three levels (ground, surface, floating) told apart by tone and layered, tinted shadows. The same faint shadow on every card is not depth. In dark mode, higher levels are lighter.
- **Contrast of scale**: one dominant element per view. Equal cards in a row are not a composition.
- **Color with a job**: a palette from the product's world and one accent for the action and the main data. Not gray on white with a stock blue or purple.
- **Something real to look at**: the product's own content (photos, a chart for this data, a map, a preview), never icons in tinted squares.
- **Response**: hover, press, focus, and success states that move or change in 150 to 250ms.

These win over a design skill that prefers flat surfaces. A purple-to-blue wash, a glow, or gradient text is still a tell.

1. **Read what is decided**, in this order: the user's words and images, `DESIGN.md` or the real brand, the bar, the existing tokens and screens, then the design skill's rules. A stock shadcn/ui theme is not a decision. A sketch or mockup from the user is the spec: build from it and compare your render beside it. When the whole product looks flat, fix the tokens and shared variants before the screen.
2. **Study 3 to 5 shipped products** that solve the same screen, as images. Mobile: the Appllama MCP (about 15 credits per screen; on Expo, with `appllama-usage`). Web apps: `saasframe.io/categories/dashboard`. Web pages: `onepagelove.com`, `awwwards.com/websites`, `recent.design`. Write one line per reference: what makes it good and whether you take it. Take the pattern, never the brand, artwork, or text. Keep the best 2 or 3 screenshots, outside the repository, for step 8.
3. **Set the direction with one design skill.** They contradict each other, so never stack a second one:

   | Surface | Skill |
   |---|---|
   | Web page, or web app screen | `design-taste-frontend` (page run, or its `references/app-screens.md` run) |
   | Expo | `appllama-app-design-skill`, with `expo-native-ui` for the controls |
   | Native iOS, native Android | None: the platform's own system (HIG with SwiftUI, Material 3) |

   Add a craft skill only for the one job the screen needs: `animate` (`expo-animation` on Expo), `mobile-native`, `fix-layout-shift`. With an existing brand, keep its colors and typefaces (`--keep palette,type`).

   Write down who uses the screen, the one question it answers first, what is biggest because of that, and the one element only this product would have. Without a `DESIGN.md`, write a short one (palette with roles, type scale, spacing, radius, elevation levels) and put its values in the tokens. Git-ignore `.taste-skill/`.
4. **Show it before coding it.** Put the main screens in an artifact, phone and desktop, with realistic content, and wait for the user's OK before writing app code. Skip this only for a small change to an existing screen.
5. **Compose the behavior, design the look.** Controls come from the design system (`npx shadcn@latest add <component>`; `@expo/ui` on Expo) and are restyled through tokens and variants. Never hand-write a dialog, select, combobox, date picker, toast, or table, and never use one-off values.
6. **Cover every state**: loading, empty (what to do next), error (how to recover), success, a submit that blocks double sends and keeps the input on error. Labels, visible focus, a keyboard path, 4.5:1 contrast, 44pt targets on mobile, reduced motion. Then break it with worst-case data (`break-ui`).
7. **Look and fix.** Render it with realistic data and open the screenshots at 375, 768, and 1280px (phone and tablet on mobile), in light and dark when the product has both. Web: `agent-browser`, plus the design skill's `inspect.mjs` on pages without a login (`--allow shadow,heavy-shadow,gradient,button-fx` for the ones chosen on purpose; `lint.mjs` has no such flag, so ignore those findings there). Mobile: a local simulator with argent. Fix what looks worst first.
8. **Fresh eyes.** Give `design-critic` the screenshots, the lines from step 3, `DESIGN.md`, and the references, not your reasoning. Fix the findings that hold. A second round only if the first found a **Must fix**.

**Reply:** the final screenshots (phone and desktop), the direction in a sentence, what the critic found and you fixed, and what is still weak. When the user corrects the look, write the rule in `DESIGN.md` in the same turn.
