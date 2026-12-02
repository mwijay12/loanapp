# LIMS (loanapp) — Agent Handoff

Read this file first. It is written for an agent with **no prior context** on
this conversation — everything needed to keep working safely is here or
linked from here. It was produced by scanning `frontend/`, `backend/`,
`.github/workflows/`, `docs/`, and the git history as of **2026-10-27**,
commit `7960b4c`.

Reply to the user in **Swahili** (mixed with English technical terms) unless
they switch language — that has been the working language throughout.

---

## 1. What this app is

**LIMS** — Loan & Inventory Management System for Tanzanian phone
dealerships (Kariakoo, Mbezi, Arusha, Mwanza, Dodoma). Multi-branch,
serialized dual-IMEI phone inventory + hire-purchase credit (loans) + cash
POS + attendance + petty cash, in English and Kiswahili.

- **Repo:** https://github.com/mwijay12/loanapp (branch `main`)
- **Stack:** Flutter (Dart) + Riverpod + go_router, Supabase (PostgreSQL +
  Auth), Cloudinary (images), Cloudflare Tunnel (web preview hosting).
- **Architect/owner:** David Erick Mwijage (@mwijay12). Lead dev credited in
  docs: Godfrey Shora.

## 2. Repo layout

```
project/
├── frontend/                  Flutter app (THIS is where almost all work happens)
│   ├── lib/core/              routing, services (Supabase/Cloudinary/GPS), theming, l10n, shared widgets
│   ├── lib/features/          ~20 feature modules (auth, home, stock, loans, sales, petty_cash, admin, ...)
│   └── pubspec.yaml           go_router ^13.0.1, flutter_riverpod, supabase_flutter, image_picker, pdf, ...
├── backend/
│   ├── supabase/schema.sql              12 core tables (branches, employees, phones, customers, sales,
│   │                                     loans, loan_payments, stock_transfers, transfer_items, attendance,
│   │                                     daily_closing, notifications, audit_logs)
│   ├── supabase/migrations/*.sql        23 incremental migrations (RLS, product_units/IMEI, petty_cash, ...)
│   ├── API_AND_SCHEMA_SPECIFICATION.md  aspirational/companion spec — NOT all of it is implemented, see §6
│   └── lib/supabase_client.dart
├── docs/                       two audit/strategy PDFs+DOCX, see §6 — read before proposing new features
├── .github/workflows/
│   ├── android-apk.yml         builds a release APK on push to main / tags v* (needs SUPABASE_URL/ANON_KEY secrets)
│   └── supabase-heartbeat.yml  pings Supabase every 2 days so the free tier doesn't pause
├── run_tunnel.py               starts `python3 -m http.server` on the built web/ + a cloudflared tunnel
├── cloudflared                 bundled binary used by run_tunnel.py
└── .tools/flutter/             a Flutter SDK was unpacked here in a previous session (see §5 — currently
                                 broken: package_config.json points at a stale /home/accio/... path)
```

## 3. How the user works (read before touching anything)

- The user communicates in **Swahili**, runs a real Tanzanian phone shop
  business, and is **non-technical** — they describe symptoms ("database
  inaonekana tupu", "app inafunga"), not root causes. Investigate the
  codebase yourself; do not ask them to debug.
- They are often in a hurry ("niondoke hapa" = "let me get going") — be
  decisive, fix forward, report concisely, do not over-ask.
- **Never invent demo data or claim a fix "should work" without reading the
  code path.** This user has explicitly and angrily called out fabricated
  claims before ("hiyo ni uongo mkubwa" — "that's a huge lie") when told data
  existed without actually reading from Supabase. Always verify against the
  actual table/column before describing data as present or connected.
- GitHub push requires a **Personal Access Token** pasted by the user into
  chat. There is no stored credential helper. The token lives only in
  `.git/config`'s remote URL (`git remote -v` to see it) — it has gone stale
  / been replaced multiple times already. If `git push` fails with
  `could not read Password`, the token is invalid/expired — ask the user for
  a fresh one, do not guess or reuse an old one from memory/history.
- Supabase PAT (management API token) has also been supplied in chat before,
  for inspecting the live database directly, separate from the anon
  key/dart-defines used by the app at runtime.

## 4. Current known-good state (as of commit `7960b4c`)

Done and pushed to `origin/main`:

1. **Live Supabase connection** — the app reads real data when built with
   `--dart-define=SUPABASE_URL=...` `SUPABASE_ANON_KEY=...` (see
   `frontend/lib/core/services/api_service.dart` `SupabaseConfig`). Without
   those defines it falls back to `demoMode` mock data
   (`frontend/lib/core/data/mock_lims_data.dart`).
2. **Dashboard KPI = Gross Sales** — "Leo" / "Today" figures read `total`
   (contract value), not `paid` (cash collected), from
   `frontend/lib/core/data/sales_provider.dart`. Day boundary is **East
   Africa Time (UTC+3)**, via `isEatToday()` / `eatDateOf()` in that same
   file — every "today" metric in the app must use this helper, never
   `DateTime.now()` directly, or a late-evening sale rolls into the wrong day.
3. **Petty Cash module** — `frontend/lib/features/petty_cash/`, table
   `public.petty_cash` (migration `2026_10_24_01_petty_cash.sql`: `amount`,
   `category`, `description`, `branch_id`, `staff_id`). Labels are "Petty
   Cash" / "Record New Expense" (English UI chrome) with a Swahili category
   option "Usafi" (cleaning) — **the user prefers Swahili labels for specific
   UI elements like category names**, keep that pattern when adding
   categories, but don't blanket-translate the whole module without asking.
   **RLS note:** current policies allow anonymous INSERT/SELECT ("demo/preview
   mode" per migration comment) — tighten this before a real production
   rollout (see §6, Gap register, which flags RLS/receipting generally).
4. **Back-button stability (`7960b4c`)** — `frontend/lib/core/widgets/back_guard.dart`
   (`BackGuard`) wraps all 14 top-level routes declared in
   `frontend/lib/core/routing/app_router.dart` via a `_standalone(...)`
   helper, plus `onException` → `/home` for dead routes. **Read this file
   before adding any new top-level `GoRoute`** — it must be wrapped with
   `_standalone(...)` or the same close-on-back bug returns. Routes already
   inside `ShellRoute` (`/home`, `/stock`, `/loans`, `/reports`, `/account`)
   are protected by `AppShell`'s own `PopScope` instead — do not double-wrap
   those.
5. **Login demo prefill** — `AppConstants.prefillDemoCredentials` (separate
   from `AppConstants.demoMode`, which stays `false` so the till reads real
   Supabase data) keeps `demo.admin@example.com` / `Demo@2026` pre-filled on
   the login screen for quick access. **Unverified:** whether that account
   actually exists in Supabase Auth with that password — if the user reports
   login failing with those prefilled values, that's the first thing to check
   (`profiles` table + Supabase Auth users, not just the Flutter constant).
6. **`run_tunnel.py`** resolves `cloudflared` and `frontend/build/web` from
   its own file location (`os.path.dirname(os.path.abspath(__file__))`), not
   a hardcoded absolute path — keep it that way if the workspace path changes
   again (it already has, twice, across sessions: `/home/accio/...` →
   `/root/.accio/...`).

## 5. Toolchain status — READ BEFORE BUILDING

- `.tools/flutter/` has a Flutter SDK, but **`frontend/.dart_tool/package_config.json`
  is stale**: it resolves `go_router`, `riverpod`, etc. to
  `/root/.pub-cache/hosted/pub.dev/...` paths that do **not exist** on this
  machine, and the `flutter` package itself to a `/home/accio/...` path that
  no longer exists either. Result: `flutter analyze` / `flutter build` /
  `flutter run` will NOT currently work until `cd frontend && flutter pub get`
  is re-run successfully (needs network access to pub.dev, which may or may
  not be available in this sandbox — check before assuming it'll work).
- **Offline syntax check that DOES work without pub deps:**
  `../.tools/flutter/bin/dart format --output=none <file>.dart` — parses
  without resolving imports, catches real syntax errors, doesn't rewrite the
  file. Use this after any Dart edit when `flutter pub get` isn't available.
- The already-deployed Cloudflare Tunnel web build is **stale relative to
  `main`** — it was built before the back-button fix in `7960b4c`. Rebuilding
  requires a working `flutter pub get` + `flutter build web
  --dart-define=...`. Do not claim the live link reflects the latest commit
  unless you rebuilt and redeployed it in this session.
- `git log --oneline -5` and `git status --short` before starting any
  session — there may be uncommitted work or the remote may have moved.

## 6. What's genuinely missing (don't rediscover this from scratch)

Two audit documents already exist in `docs/` —
`LIMS_Reality_Check_Gaps_and_Monetisation_Strategy_TZ_v1.0.{pdf,docx}` and
`LIMS_Technical_Audit_and_Implementation_Blueprint_v1.0.{pdf,docx}` — read
them (`read` tool handles PDF text/pages) before proposing new epics, so you
don't re-derive conclusions that are already written down. Headline finding:

> The spec/app models **a stock system**, but the actual Tanzanian phone-shop
> business runs on **credit** (hire-purchase financing). Margins on hardware
> are thin (8–15%); the real profit/risk centre is the loan.

Seven capability gaps identified there, ranked by commercial leverage:

1. **Device locking & recovery** — no mechanism to make an unpaid financed
   handset recoverable (e.g. remote lock). Flagged as the single largest
   lever on default loss.
2. **Automated mobile money repayment rails** — collections are currently
   manual/cash-counter, not integrated with M-Pesa/Tigo Pesa/Airtel Money
   APIs.
3. **Borrower identity / KYC / guarantor mapping** — present in the UI
   (`sell_loan_screen.dart` collects NIDA, guarantor, passport photo) but
   under-specified as a *system-level* risk model (no credit scoring, no
   cross-branch borrower history check).
4. **Agent & consignment inventory** — ledger only understands branches, not
   third-party sellers/consignment stock.
5. **Dual-IMEI trapping, trade-in & blacklist registry** — `phones` table has
   `primary_imei`/`secondary_imei` but no blacklist/bypass-prevention layer.
6. **Fiscal compliance & receipting** — `AppConstants.companyTin` /
   `companyVrn` in `app_constants.dart` are explicitly marked
   `TODO(David): PLACEHOLDERS ... never confirmed against a TRA certificate.`
   Get the real business TIN/VRN/EFD serial before any real receipt is
   printed for a customer.
7. **Credit decisioning & collections operations** — no arrears ladder, no
   reminder workflow, no restructuring state machine; `loans` table has a
   `status` enum but nothing drives transitions automatically.

Do **not** build all of this speculatively. Wait for the user to prioritize;
this section exists so you recognize these as *known, already-documented*
gaps rather than re-investigating them from zero each session.

## 7. Conventions to preserve

- **Comments-as-rationale style.** Much of this codebase uses long doc
  comments explaining *why* a design choice was made (not just what it does)
  — e.g. `sell_loan_screen.dart`'s `_borrowerPassportBytes` comment about a
  fabricated Unsplash photo that used to be shown as "the borrower's KYC
  portrait". Match this style in new code: explain the bug/incident a change
  prevents, not just the mechanism.
- **No fabricated data, ever.** Several existing comments document removing
  previously-fabricated mock content (fake photos, fake "today" numbers).
  Treat this as a hard project norm, not just this agent's own instruction.
- **Codes vs. labels.** Payment channels, categories etc. are stored as
  lowercase codes (`'cash'`, `'mpesa'`) and rendered through a
  locale-specific label function at display time — never persist a
  human-readable/translated string to the database (see
  `_paymentChannelLabel` in `sell_loan_screen.dart` for the pattern and the
  bug it fixed: a sale stored as "Fedha kaunta" in Swahili and "Cash at
  counter" in English, breaking reports that grouped by that column).
- **Role source of truth is the server.** `frontend/lib/core/constants/app_constants.dart`
  `UserRoles` strings must stay in sync with `profiles.role` CHECK constraint
  and `role_permissions.role` in Supabase — the client never invents a role,
  it only projects what the server returns.
- **Supervisor PIN** for loans above TZS 1,000,000 is injected via
  `--dart-define=SUPERVISOR_PIN=...` and is empty (fail-closed, blocks
  high-value loans) unless a build sets it — don't hardcode a PIN.
- Keep `AppConstants.demoMode = false` in anything resembling a production
  build; it compiles out the offline/mock fallback entirely when false.

## 8. Suggested next steps (not mandatory — confirm with user first)

- Rebuild & redeploy the Flutter web bundle once `flutter pub get` works, so
  the Cloudflare Tunnel link reflects commit `7960b4c`'s back-button fix.
- Verify `demo.admin@example.com` / `Demo@2026` actually authenticates against
  the live Supabase project (§4.5).
- Tighten `petty_cash` RLS policies before this leaves "demo/preview mode".
- Replace the placeholder TIN/VRN/company address in `app_constants.dart`
  with verified figures before printing a real customer receipt.
- Work through the Gap register in §6 in the priority order the user picks —
  don't self-select gap #1 (device locking) just because the audit doc ranks
  it highest; confirm with the user, it may not match their immediate
  commercial priority.

## 9. Afterglow — the success light (added after `dabba63`)

The user brought a React component ("Afterglow", hairlineui.com) and asked for
the app to be polished with it. This app is Flutter, so the effect was
re-implemented natively rather than ported: **`frontend/lib/core/motion/afterglow.dart`**.

- **What it does.** `Afterglow(GlobalKey<AfterglowState> …)` wraps one card.
  `key.currentState!.play(update)` runs `update()` at once, takes a
  `RepaintBoundary` picture of the old content first, then sends a band of light
  across the element from the last press (or a named edge). The old copy is
  punched away grain-by-grain just behind the bright front. Values wrapped in
  `Glint` catch the light once, nearest first, after the front has passed them.
- **Timing** lives in `AfterglowTiming` (2s total, 1.1s of travel). The front is
  exponential — two thirds of the distance in 320ms — because a plain
  `easeOutQuart` cleared the card in 450ms and the dissolve flashed past.
- **No text diffing.** The React version compares every text node; Flutter has
  no honest equivalent, so the caller wraps the few values it knows changed in
  `Glint`. Do not try to diff render objects to automate this.
- **Degrades honestly.** `toImage` is unavailable on some renderers (and on
  web builds without CanvasKit); when the snapshot never arrives the light,
  the edge and the glint still run and the content is simply not dissolved.
  Reduced motion (`MediaQuery.disableAnimations`) runs `update()` and nothing
  else.
- **Where it is wired:** a recorded loan repayment (`_balanceGlow` in
  `borrower_loan_details_screen.dart`, wrapping `_buildLoanFinancialsCard`, with
  `Total Repaid` / `Remaining Balance` / `% Repaid` inside `Glint`), and the POS
  success dialog (`sell_loan_screen.dart`, `autoplay: true`, receipt ID glinted).
- **Preview:** `docs/preview/afterglow.html` (open it in a browser) is a canvas
  redraw of the same maths, for approving the look without a Flutter build.
  It is a mock — never describe it as the app.
- **Not verified in this sandbox:** no Flutter SDK and no pub.dev access here, so
  `flutter analyze` / `flutter test` could not be run. The Dart was checked with
  a tree-sitter grammar only (syntax, not types). Run
  `cd frontend && flutter pub get && flutter test test/afterglow_test.dart`
  before shipping.

## 10. GradientASCII — the light on the sign-in (added after `07228f6`)

React Bits' `<GradientASCII />` is a React + WebGL component. It was asked for on
the login screen; this app is Flutter, so it is **re-implemented, not wrapped**.

- **Where it is:** `frontend/lib/core/motion/gradient_ascii.dart`.
  `GradientAscii` (widget), `HorizonLight` (the shader's `horizon` maths) and
  `VeilLight` (a curtain from the top edge), both pure and unit-tested. The
  character pass is a single `drawAtlas` over a glyph strip rendered once —
  ~700 `TextPainter`s per frame is a stall on a shop phone.
- **Two shapes** (`AsciiShape`): `horizon` is the component's own arch, for
  artwork inside a card; `veil` is a curtain that dissolves into the page, for a
  full-bleed backdrop. The sign-in uses `veil`.
- **Not ported:** mouse trail, click wave, depth-of-field mips, GPU grain.
- **The veil's numbers are the design:** it must be *gone* before the content
  starts. `reach = lerp(0.22, 0.60, softness)`, a `crown` that dims the top edge,
  a horizontal vignette, and the sign-in asks for `softness: 0.10` — characters
  end around a quarter of the page, so the headline sits on near-black. The
  first version kept them to two thirds of the screen and the heading had to be
  squinted through.
- **Bounded, like the rest of `core/motion`:** intro, then `drift` (16s on the
  sign-in), then the last frame stays put. Stop is measured on the **clock**, not
  on summed `dt` (clamped at 50ms, which once kept the ticker alive past its
  window). `disableAnimations` paints one still frame.
- **The sign-in is now the one dark screen in a light app** (`login_screen.dart`,
  all colours local to that file): near-black page, the veil behind the top
  quarter, a 34px headline, dark form controls, a white primary button, and an
  EN/SW switch in the top bar — the form is translated, so the switch has to be
  reachable before signing in.
- **Demo credentials, same card:** six tiles (role icon, role, the mailbox half
  of the address, a check on the selected one) plus the shared password as a
  tap-to-copy pill. Selecting a tile fills both fields; typing one of the demo
  addresses selects it back. Still inside `if (AppConstants.prefillDemoCredentials)`.
- **Avatar bug fixed alongside:** `settings_screen.dart` discarded
  `AvatarService.lastError` and showed the same "Could not save the photo" for
  four different failures ("no database in this build", "picker would not open",
  "avatars bucket missing", "upload rejected"). It now shows the reason.
- **Preview:** `docs/preview/login-mock.png` was drawn with the same field maths
  by a throwaway script (`.cache/dartparse/login-mock2.cjs`, snapshot-excluded,
  `@napi-rs/canvas`). It is a **mock drawn from the Dart constants, not a
  screenshot of the app** — fonts and spacing are close, not exact.
- **Verified:** `flutter analyze` clean and the motion tests green in CI. The
  widget has not been seen on a device.

## 11. The blank dashboard, and the app icon (added after `973241a`)

### Why a Branch Manager's home was its greeting and nothing else

`Entrance` (`frontend/lib/core/motion/motion_widgets.dart`) built its child like
this:

```dart
final t = _slice.evaluate(_controller);   // 0 on the first build
if (t >= 1.0) return widget.child;
return Opacity(opacity: t, ...);
```

Nothing listened to `_controller`, so the widget never rebuilt while the arrival
ran. The card was painted once at `t = 0` — fully transparent — and only became
visible when *something else* rebuilt the screen (a live counter ticking, the
greeting's 30-second timer). On a page that did not rebuild, the body stayed at
opacity 0 forever while the sticky header, which is outside the `Entrance`,
rendered normally. That is the "just Good afternoon" screen. `DashPage` wraps
every dashboard child in an `Entrance`, so every role was one quiet frame away
from the same thing.

Fixed by wrapping the builder in an `AnimatedBuilder` (child passed through, not
rebuilt), and by treating a muted ticker (`TickerMode.of(context) == false`) as
"arrive immediately" instead of "wait forever". `test/motion_test.dart` now pins
it: an `Entrance` in a host that never rebuilds must be opaque after its
duration, and that test is in the CI step.

### App icon

`android/app/src/main/res/` now carries a drawn icon: a white device with a dark
glass and the horizon light rising inside it, on the brand ramp.

- Legacy `mipmap-*/ic_launcher.png` (48/72/96/144/192) — full-bleed, masked by
  the launcher.
- Adaptive (`mipmap-anydpi-v26/ic_launcher.xml`): `@drawable/ic_launcher_background`
  (the same ramp as a gradient shape) + `mipmap-*/ic_launcher_foreground.png`
  (108/162/216/288/324), with the mark inside the middle 66% so no launcher mask
  can clip it.
- Source: `.cache/dartparse/icon.cjs` (throwaway, snapshot-excluded,
  `@napi-rs/canvas`). `docs/preview/app-icon.png` is the proof sheet: the mark at
  320, 144, 96, 72 and 48 px, plus a circular mask preview.
- Nothing is drawn by hand at each density — the master is 1024px and every size
  is a resample of it, so the small ones cannot drift from the large one.

## 12. Sign-out that signs out, and an inventory page that scrolls (1.0.3)

### The dead "Sign Out" row

The Operations sheet (the "more" menu) ended with a **Sign Out** row that ran
`context.go('/login')` and nothing else. The auth guard
(`app_router.dart`) redirects anything that is not signed in *away* from
`/login`, and it was still signed in — so the router turned straight around to
the dashboard. The row looked broken, and the only exit that worked was the one
in Settings, because that copy happened to clear the role.

The same ritual was copy-pasted into five places, all slightly different:

| where | what it cleared |
| --- | --- |
| Operations sheet | nothing at all |
| Account menu | role only |
| Session guard (idle) | role + name |
| Shell back button | role only |
| Settings | role + name + branch + avatar |

They now all call `signOutAndLeave()` in `lib/core/data/session_exit.dart`, and
that function does one more thing the old ones never did: it calls
`ApiService().signOut()`. Supabase keeps the access token on disk and `main`
restores it at launch, so a sign-out that only cleared memory signed the same
person back in after the app was closed — which is exactly wrong on a counter
phone that changes hands between shifts.

### Inventory scrolling

`/stock` was a single `ListView` carrying its own header, so the title, search
field and filter row all left together and searching again cost a full scroll
up. It was also eager: list mode spread `...products.map(...)` into the children
list and grid mode used a shrink-wrapped `GridView`, i.e. every card built
before the first frame finished on a 200-model shelf.

- `CustomScrollView` + `SliverList.builder` / `SliverGrid.builder` — rows and
  tiles are built as they arrive.
- A 56px bar painted **over** the scroll view once the big header is gone
  (opacity + `IgnorePointer`, not a sliver, so appearing causes no layout jump):
  title, count, search, list/grid switch. The search button scrolls home and
  then focuses the field.
- Grid columns from `maxCrossAxisExtent: 210` — a phone keeps exactly the
  155x199 tile the fixed two-column grid produced, a tablet gets four.
- Bottom padding 120 → 24. The dock lives in the shell's `bottomNavigationBar`,
  so the body already ends above it; the old number was most of a screen of dead
  scroll.
- Empty state is a card with a *clear filters* action instead of one grey
  sentence.
- Household items: `_searchCtrl` is now disposed (it never was), the search
  hint and the counts are translated (`stock.searchHint`, `stock.countLine`,
  `stock.emptyTitle`, `stock.emptyBody`, `stock.clearFilters`).

Not done, deliberately: nothing here changes what a role may see, and the
`ProductItem` model, the filters and the detail sheet are untouched.

`docs/preview/inventory-mock.png` -- **drawn mock, not a screenshot** -- shows
the 1.0.3 inventory page at rest and 200px down (the pinned bar, with cards
passing underneath it). Source: `.cache/dartparse/inv-mock.cjs` (throwaway).

## 13. The design standard, and what it changed (1.0.4)

`docs/DESIGN.md` is now the written spec: persona, palette, type, spacing,
motion, touch rules, an anti-slop list for this repo, and an audit table that
says what is fixed and what is still owed. Read it before touching a screen.

What this pass changed in code:

- **The typeface.** Roboto (the Android default, i.e. no decision) ->
  **Manrope**, bundled in five static weights at 180KB. Instanced from the
  upstream variable font with `fonttools` because Flutter resolves `fontWeight`
  by picking a declared asset; a variable file with no `fontVariations` set would
  render every weight at its default. Licence in `assets/fonts/Manrope-OFL.txt`.
  One line changed the whole app: `AppTheme._fontFamily`.
- **Tabular figures** (`AppTheme.tabular`) on counts and stock lines, so a
  quantity does not reflow the row when it changes.
- **Filter chips 36 -> 44** tap target (the pill keeps its size; the strip around
  it is the hit area).
- **`Curves.easeIn` on the toast entrance** -> `Motion.standard`. Entrances
  decelerate.
- **`#9AA8BF` captions (2.6:1)** -> `ink500` (4.9:1) on the inventory screen.
- The stray 200ms in the chips now reads `Motion.d(context, Motion.state)`.

Not done, and listed in DESIGN.md §8 rather than hidden: `DashPalette.faint`
still under-contrast for captions in the dashboard kit, ~20 screens still carry
inline hexes, no skeleton state while live data loads, and inventory thumbnails
centre-crop rather than letterbox.

`docs/preview/inventory-mock.png` was redrawn with the real bundled Manrope and
with the rows the code actually renders (no invented price line — the first
version of that mock had one, which is exactly the kind of flattering lie a mock
is not allowed to tell).
