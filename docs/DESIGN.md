# LIMS — design spec

Written before the next screen is touched, and kept honest by the audit at the
bottom. This is a Flutter app, not a web page, so the directives that arrive in
web vocabulary are translated rather than copied: there is no `100dvh` here, but
there is `MediaQuery.paddingOf`, and there is no Tailwind class to reach for, so
the tokens live in `lib/core/theme/app_theme.dart` and
`lib/core/motion/motion.dart`.

---

## 1. Product and who is holding the phone

A phone-and-accessories shop in Tanzania. A shared counter phone, often on 3G,
often in one hand. Three people use the same install in a day: a **counter
cashier** selling, a **storekeeper** receiving and moving stock, a **branch
manager** or **owner** reading the numbers. Money is real, TZS, in cash.

That constrains the design more than any trend does:

- **Legible at arm's length on a cheap panel** — hence 13–14px body minimum, and
  dark ink rather than grey-on-white.
- **Readable in a hurry** — the number you came for is the biggest thing on the
  screen, everything else recedes.
- **Nothing animates forever** — a permanently moving screen is a battery drain
  and reads as jank on a mid-range Android.
- **No dark neon by default** — a shop is a bright room.

## 2. Palette

Exactly four families. No fifth, no ad-hoc hex in a screen (there are still
stragglers — see the audit).

| role | token | value | notes |
| --- | --- | --- | --- |
| canvas | `AppTheme.canvas` | `#F2F7FE` | a cool near-white, not grey |
| surface | white | `#FFFFFF` | cards only |
| ink | `ink900` / `ink500` | `#0D1B34` / `#68758C` | 15.9:1 and 4.9:1 on white |
| brand | `brand600` / `brand700` | `#1B6EF3` / `#0B4FCE` | actions and one accent, never both |
| signals | `successColor` / `warningColor` / `errorColor` | `#12B76A` / `#F79009` / `#F43F5E` | status only, never decoration |

Rules:

- **Blue is an action colour.** A blue pixel that does nothing is a lie about
  what is tappable.
- **The dark screen is a deliberate exception, not a theme.** Sign-in is near
  black (`#07070A`) with the ASCII veil; every screen behind it is high-key.
  That contrast *is* the doorway.
- Hairlines are `#E8EEF7`–`#F1F5F9`, never pure grey, and a card's edge is a
  hairline **plus** a soft shadow — one or the other alone reads as a smudge.

## 3. Typography

**Manrope**, bundled, five static weights (400/500/600/700/800). Reasons, in
order: a real `tnum` feature, enough weights for this hierarchy, OFL, 180KB.
Chosen over the Android default Roboto, which reads as "nobody chose".

- Scale in use: 24/22 (screen titles), 15–16 (section), 13.5–14 (body), 12–12.5
  (labels), 10–11 (captions). Never below 10.
- Display sizes carry negative tracking (`-0.3` to `-0.6`); small text does not.
- **Every figure that can change is tabular** (`AppTheme.tabular`): prices,
  quantities, counts. Proportional digits reflow the line when a 1 becomes an 8.
- Copy rules: sentence case, true ellipsis `…`, curly quotes in display copy,
  no "Trusted by 10,000+" anywhere, Swahili and English both fully written (see
  `lib/core/l10n/strings.dart` — no half-translated sentence).

## 4. Spacing and shape

- Gutter 18 (screens), card padding 12–16, gap between cards 10–14.
- Radii: 26 (dock), 22 (sheets/cards), 18 (list cards), 14–16 (inputs, buttons),
  99 (pills). Nothing square except dividers.
- Shadows: `color: 0x0A–0x0F0F3478`, blur 16–18, y 3–4. Never black, never
  large — a shadow at 30% is a drop shadow from another decade.
- Empty space is part of the layout: a screen with three things should look like
  it has three things, not three things and four containers.

## 5. Motion

Constants in `lib/core/motion/motion.dart`; nothing types its own duration.

| what | token | value |
| --- | --- | --- |
| press / colour tick | `Motion.tap` | 120ms |
| selection, expand | `Motion.state` | 200ms |
| whole surface change | `Motion.view` | 300ms |
| one-shot arrival | `Motion.entrance` | 420ms |
| metric counting up | `Motion.count` | 750ms |

- **Enter decelerates** (`easeOutCubic`), leave may accelerate. `easeIn` on an
  entrance is the one unforgivable one (it used to be in the toast — fixed).
- **Composite properties only**: opacity and transform. Nothing animates `height`
  except the deliberate sheet reveals.
- **One memorable motion idea per screen.** Home/dashboards: content arrives
  once, rising 14px, staggered 55ms. Sign-in: the ASCII veil parts light from
  shadow. Inventory: the pinned bar takes over as the title leaves. Everything
  else is a 120–200ms confirmation.
- **Everything is finite**, and `MediaQuery.disableAnimations` is obeyed through
  `Motion.enabled(context)`.

## 6. Touch and accessibility

- Minimum target **44×44** (`_filterRow` chips were 36 — fixed).
- Every icon-only control carries a tooltip/label; every image has a `semantics`
  or is excluded deliberately.
- Contrast target: **4.5:1** for body text, 3:1 for large. `ink500` passes,
  pure `#9AA8BF` captions did not and are being replaced on a per-screen basis.
- Focus: the app is used with keyboards on the desktop build — visible focus
  rings stay on.

## 7. The anti-slop list for this repo

1. No purple-to-cyan gradient. Brand is one blue ramp.
2. No dark navy "fintech" pages as a default.
3. No card inside a card inside a card.
4. No rounded icon tile above every heading.
5. No fabricated metrics, testimonials, or stock photos of smiling staff.
6. No lorem ipsum, no half-translated strings.
7. No animation that exists only to prove there is animation.
8. No new hex value in a screen file — add a token.

## 8. Audit — what this standard found (2026-12)

Fixed in 1.0.4:

| issue | where | fix |
| --- | --- | --- |
| Roboto, the Android default | `app_theme.dart` | Manrope, 5 static weights bundled |
| fade-in using `easeIn` | `ui_kit.dart` toast | `Motion.standard` (deceleration) |
| filter chips 36px tall | `stock_screen.dart` | 44px target, same visual pill |
| price/count text with proportional digits | `stock_screen.dart`, `MetricText` | `AppTheme.tabular` |
| `#9AA8BF` captions at 2.6:1 | `stock_screen.dart` | `ink500` (4.9:1) |
| screen-local durations | `stock_screen.dart` | `Motion.d(context, Motion.state)` |

Outstanding, tracked rather than hidden:

- `DashPalette.faint` (`#A9BAD6`, 2.2:1) is still used for chevrons and small
  captions in the dashboard kit: fine for a chevron, wrong for a caption.
- ~20 screens still carry inline hexes instead of tokens.
- Inventory cards ship a fixed 52px thumbnail; a product photo with a different
  aspect ratio is centre-cropped rather than letterboxed.
- No skeleton state while `LiveDataLoader` is fetching; the screens arrive at
  once rather than progressively.

## 9. How this is verified

There is no local Flutter toolchain in the agent environment, so:

- `flutter analyze` + widget tests + a release APK build run in CI on every pull
  request. That is the compile gate.
- Anything visual is checked by drawing a mock from the numbers in the code
  (`docs/preview/*.png`) — **a mock is never described as a screenshot** — and
  then by installing the APK on the shop phone.
