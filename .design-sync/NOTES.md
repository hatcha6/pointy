# design-sync notes — Daftar Admin Console (relay/console-ui)

## Setup
- The console is an app with no library build. `.design-sync/console-lib/` is a dev-only package
  (`daftar-admin-console`) whose `index.ts` re-exports every file in `relay/console-ui/src/components`
  plus the console stylesheets and the IBM Plex Sans Arabic fontsource CSS (inlined as data URIs by esbuild).
  `config.entry` points at it. No build command is needed: esbuild bundles the TS directly.
- `ConsoleProvider` (console-lib/provider.tsx) = QueryClient + RouterProvider + ToastProvider, sets
  `<html dir="rtl" lang="ar">` and an optional `data-theme` (the dark theme keys off `:root[data-theme]`).
  `seed` pre-fills query keys for data-bound cards; a nested `<ConsoleProvider seed>` in a preview overrides the outer one.
- `ApiError` is exported only so the Unavailable previews can build one; it is excluded as a component.
- Per clone: `ln -sfn ../../relay/console-ui/node_modules .design-sync/console-lib/node_modules`
  (gitignored), or the d.ts extraction loses @types/react.
- Build: `node .ds-sync/package-build.mjs --config .design-sync/config.json --node-modules relay/console-ui/node_modules --out ./ds-bundle`
- Browser: only full Chromium 1208 is cached; use playwright@1.58.2 in .ds-sync and
  `DS_CHROMIUM_PATH="$HOME/Library/Caches/ms-playwright/chromium-1208/chrome-mac-arm64/Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing"`.
- Sub-agents: owner's rule is one at a time (quota); author previews in-session in batches.

## Preview conventions
- Arabic copy with Latin digits (the console formats with ar-LY-u-nu-latn / en-US numbers).
- Dialog cards need a viewport >= 1000px wide, or they render as the phone bottom sheet (760px breakpoint).
- DataTable `empty` takes an `<Empty>` element, as every console caller does.

## Progress (stopped 2026-12-08, first sync, nothing published yet)
- Target artifact created and recorded in artifact.json (empty).
- Scope chosen by the user: full high-fidelity sync (all 77 components).
- 27 previews authored in `.design-sync/previews/` and captured, NOT yet graded: Button, Notice, Dialog,
  DataTable (graded by eye: good after the fixes above), plus Badge, Card, Empty, Skeleton, SkeletonRows,
  Money, TimeAgo, CopyText, Switch, Field, Tabs, Segmented, Fold, Stacked, Pager, Combobox, ConfigList,
  ConfigValue, AutoView, Unavailable, ProfitCell, SaleProfit, PageHeader.
- Next: grade those sheets; author the feature components (finance/, system/, cards/, tables, money-dialogs,
  customer dialogs, Inbox, Shell, CommandPalette…) with seeded query data; set groups (most land in
  "general"); dtsPropsFor for Button (HTML button props dropped) and DataTable (generic T);
  conventions.md; driver run; publish.

## Re-sync risks
- console-lib/index.ts lists component files by hand: a new file in src/components needs a line there.
- Previews seed query keys copied from lib/*.ts; a renamed key silently drops a card to its loading state.
