# Kitchen: React (web, with Inertia or Vite)

Verified in November 2026 against react.dev (React Compiler, You Might Not Need an Effect), `eslint-plugin-react-hooks` 7.x, `eslint-plugin-react-you-might-not-need-an-effect`, typescriptlang.org and typescript-eslint.io, tailwindcss.com (v4), tanstack.com/query (v5), and inertiajs.com (v3). The ESLint config below was run on a test project: it fails each bad example and passes the good one. Check the installed versions' docs before changing this setup.

## Setup

1. Install: `npm install -D babel-plugin-react-compiler @babel/core eslint-plugin-react-hooks@latest eslint-plugin-react-you-might-not-need-an-effect typescript-eslint`, plus `@tanstack/eslint-plugin-query` when the project uses TanStack Query. Add `knip jscpd` for dead code and duplication (in a Laravel project, jscpd is already set up by `kitchens/laravel.md`). Configure both to skip generated code: `knip.json` with `{ "ignore": ["**/components/ui/**", "**/actions/**", "**/routes/**", "**/wayfinder/**"] }` (Wayfinder output in Laravel projects), and outside Laravel a `.jscpd.json` like the one in `kitchens/laravel.md` with `"path": ["src"]`. Run `npx knip` once on a fresh project and add the entry files it can't find (Inertia pages are loaded through `import.meta.glob`, so list `resources/js/pages/**/*.tsx` under `entry`).
2. Enable the compiler in `vite.config.*`:
   - `@vitejs/plugin-react` 6 or later (Vite 8): also install `@rolldown/plugin-babel`, and add `babel({ presets: [reactCompilerPreset()] })` next to `react()`, importing `reactCompilerPreset` from `@vitejs/plugin-react` and `babel` from `@rolldown/plugin-babel`.
   - `@vitejs/plugin-react` 5 or earlier: `react({ babel: { plugins: ['babel-plugin-react-compiler'] } })`.
3. TypeScript: pin `"typescript": "~6.0"`. TypeScript 7 (the native `tsc`) ships no API yet, and typescript-eslint supports only up to 6.0. In `tsconfig.json`:
   ```json
   "strict": true,
   "noUncheckedIndexedAccess": true,
   "isolatedModules": true,
   "types": ["vite/client"]
   ```
   Add `"exactOptionalPropertyTypes": true` in new projects.
4. In `eslint.config.*`, add to the exported config array:
   ```js
   import tseslint from 'typescript-eslint';
   import reactHooks from 'eslint-plugin-react-hooks';
   import reactYouMightNotNeedAnEffect from 'eslint-plugin-react-you-might-not-need-an-effect';
   import pluginQuery from '@tanstack/eslint-plugin-query';

   const manualMemo = 'React Compiler memoizes for you. Remove it, or measure and justify it in the PR.';

   ...tseslint.configs.strictTypeChecked,
   { languageOptions: { parserOptions: { projectService: true } } },
   reactHooks.configs.flat.recommended,
   reactYouMightNotNeedAnEffect.configs.strict,
   ...pluginQuery.configs['flat/recommended'],
   {
     rules: {
       'react-hooks/exhaustive-deps': 'error',
       '@typescript-eslint/switch-exhaustiveness-check': 'error',
     },
   },
   {
     ignores: ['**/components/ui/**'],
     rules: {
       'no-restricted-imports': ['error', { paths: [{ name: 'react', importNames: ['useMemo', 'useCallback', 'memo'], message: manualMemo }] }],
       'no-restricted-properties': ['error',
         { object: 'React', property: 'useMemo', message: manualMemo },
         { object: 'React', property: 'useCallback', message: manualMemo },
         { object: 'React', property: 'memo', message: manualMemo },
       ],
     },
   },
   ```
   The memoization ban skips `components/ui/`, where shadcn/ui generates components that use `React.useMemo`. Leave out the TanStack line when the project doesn't use it. Run `npx eslint --print-config <a .tsx file>` and confirm `react-hooks/set-state-in-effect` and `react-hooks/use-memo` are `error`.
5. Scripts in `package.json`:
   ```json
   "check": "tsc --noEmit && eslint . --max-warnings 0 && knip && jscpd && vitest run && npm audit --omit=dev",
   "check:fast": "tsc --noEmit --incremental --tsBuildInfoFile node_modules/.cache/tsbuildinfo && eslint --cache --max-warnings 0 . && vitest run --changed --passWithNoTests"
   ```
   Drop the `vitest` parts if the project has no Vitest yet, and say so. In a Laravel + Inertia project, drop `jscpd` here: `composer check` runs it over `resources/js` too.
6. Existing code: add no new manual memoization. Remove existing `useMemo`, `useCallback`, and `memo` only file by file with tests around them, because removing it can change what the compiler outputs (react.dev). Fix the effects the rules flag the same way. Don't disable the rules.
7. Prove it: add a component that copies a prop into state with `useEffect`, a `switch` that misses a union member, an exported function nothing imports, and a duplicated 15-line block; `npm run check` must fail. Revert them.

## Rules for this stack

- No new `useMemo`, `useCallback`, or `memo`. An exception (a memoized value used as an effect dependency) needs an inline `eslint-disable-next-line` with the reason.
- Page data comes from Inertia props and refreshes with partial reloads. TanStack Query is only for client-fetched data that isn't a page prop (live search, polling, infinite lists); never copy props into its cache.
- Tailwind v4 is CSS-first: tokens in `@theme`, no `tailwind.config.js`. Map a dynamic value to a complete class string (`` `bg-${color}-600` `` is never generated).
- Lint and sort classes with `prettier-plugin-tailwindcss` (`tailwindStylesheet` points at the CSS entry file) and `eslint-plugin-better-tailwindcss`, with `settings: { 'better-tailwindcss': { entryPoint: 'resources/css/app.css' } }` and its recommended preset as errors.
