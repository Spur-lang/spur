# Spur Apollo Design System

Canonical visual, token, and component specification for **Spur** (`spur-lang.org`, `spur3 doc` HTML output, CLI/TUI diagnostics, and future `spur-ui` applications). Built directly on the `S4-B` Diagonal Apollo Coin palette documented in [`docs/BRAND.md`](./BRAND.md) and implemented as CSS custom properties in [`website/tokens.css`](../website/tokens.css).

---

## 1. Design Principles

1. **Apollo Precision.** Every screen reads like flight telemetry: crisp `1px` hairlines, consistent `4px` spatial rhythm, aligned columns, and tabular numerals (`font-variant-numeric: tabular-nums`) on metrics, proof counts, and tables.
2. **Warm-Industrial Contrast.** Ground interfaces in deep Slate (`#171B20`) by default or Warm Off-white (`#F8F7F4`) in light mode. Reserve Spur Terracotta (`#D86036`), Apollo Ochre (`#DCA54A` / `#C99536`), and Orbital Teal (`#477F91`) for hierarchy, actions, proof badges, and code semantics—never decorative wallpaper.
3. **Zero Visual Bloat.** No neon glows, heavy blur stacks, animated background noise, or framework bloat. Static HTML + `tokens.css` + lean Spur-compiled WASM deliver instant first paint and calm readability.
4. **Mobile-First Clarity.** Every layout works cleanly from `390px` mobile up to `1280px+` desktop with zero horizontal page overflow (`overflow-x` contained strictly inside code blocks and wide tables) and `>= 44px` touch targets on interactive controls.

---

## 2. Color System & Semantic Tokens

All color values live in [`website/tokens.css`](../website/tokens.css). Default `:root` (and `[data-theme="dark"]`) renders the Dark Slate theme; `[data-theme="light"]` switches to Warm Off-white.

### Surface, Ink & Accent Matrix

| Token | Dark Slate (`:root`) | Light Off-white (`[data-theme="light"]`) | Purpose |
| --- | --- | --- | --- |
| `--spur-bg` | `#171B20` | `#F8F7F4` | Primary page canvas. |
| `--spur-bg-elevated` | `#1D2229` | `#FFFFFF` | Sticky navbar, drawers, raised modals. |
| `--spur-bg-surface` | `#222831` | `#EFECE4` | Cards, panels, inactive tabs, callouts. |
| `--spur-bg-code` | `#111419` | `#F1EFE8` | Code blocks, terminal output, inline code. |
| `--spur-border` | `#2C3440` | `#DBD5C9` | Hairline dividers and card frames. |
| `--spur-border-strong` | `#3F4A5A` | `#C2BAAB` | Active inputs, hover borders, table headers. |
| `--spur-ink` | `#F4F1EA` | `#171B20` | Primary body copy and headings. |
| `--spur-ink-muted` | `#B2B8C2` | `#4B535E` | Secondary copy, descriptions, nav links. |
| `--spur-ink-subtle` | `#86909E` | `#646D7A` | Captions, metadata, timestamps, comments. |
| `--spur-terracotta` | `#D86036` | `#D86036` | Primary CTA fills, active borders, brand accents. |
| `--spur-terracotta-hover` | `#E57249` | `#C24F27` | Primary CTA hover fill. |
| `--spur-accent-ink` | `#E57249` | `#B84A24` | Accessible inline links and accent labels. |
| `--spur-ochre` | `#DCA54A` | `#C99536` | Brand ochre band, tier/proof markers. |
| `--spur-teal` | `#477F91` | `#477F91` | Graphical accents, effect borders, target strips. |
| `--spur-teal-ink` | `#66A3B8` | `#336271` | Accessible teal text, effect tags, secondary links. |
| `--spur-ok` / `--spur-warn` / `--spur-err` | `#34C78A` / `#DCA54A` / `#F2646D` | `#16794F` / `#8A6118` / `#C42B3A` | Verification pass, warnings, failed obligations. |

### Verified WCAG AA / AAA Contrast Pairings

| Pairing | Theme | Contrast Ratio | WCAG Level |
| --- | --- | --- | --- |
| `--spur-ink` (`#F4F1EA`) on `--spur-bg` (`#171B20`) | Dark | `15.33:1` | AAA |
| `--spur-ink-muted` (`#B2B8C2`) on `--spur-bg` (`#171B20`) | Dark | `8.67:1` | AAA |
| `--spur-ink-subtle` (`#86909E`) on `--spur-bg` (`#171B20`) | Dark | `5.35:1` | AA |
| `--spur-ink-on-accent` (`#171B20`) on `--spur-terracotta` (`#D86036`) | Dark | `4.65:1` | AA |
| `--spur-ochre` (`#DCA54A`) on `--spur-bg` (`#171B20`) | Dark | `7.84:1` | AAA |
| `--spur-teal-ink` (`#66A3B8`) on `--spur-bg` (`#171B20`) | Dark | `6.17:1` | AA |
| `--spur-ok` (`#34C78A`) / `--spur-err` (`#F2646D`) on `--spur-bg` | Dark | `7.98:1` / `5.62:1` | AAA / AA |
| `--spur-ink` (`#171B20`) on `--spur-bg` (`#F8F7F4`) | Light | `16.15:1` | AAA |
| `--spur-ink-muted` (`#4B535E`) on `--spur-bg` (`#F8F7F4`) | Light | `7.27:1` | AAA |
| `--spur-ink-subtle` (`#646D7A`) on `--spur-bg` (`#F8F7F4`) | Light | `4.89:1` | AA |
| `--spur-accent-ink` (`#B84A24`) on `--spur-bg` (`#F8F7F4`) | Light | `4.85:1` | AA |
| `#FFFFFF` on `#B84A24` (light primary button) | Light | `5.19:1` | AA |
| `--spur-teal-ink` (`#336271`) / `--spur-warn` (`#8A6118`) on `--spur-bg` | Light | `6.27:1` / `5.15:1` | AA |
| `--spur-ok` (`#16794F`) / `--spur-err` (`#C42B3A`) on `--spur-bg` | Light | `5.05:1` / `5.22:1` | AA |

> **Rule:** Never place raw `#D86036` (`3.47:1`) or `#C99536` body text on `#F8F7F4`, or raw `#477F91` (`3.88:1`) body text on `#171B20`. Always use `--spur-accent-ink`, `--spur-warn`, and `--spur-teal-ink` for readable prose and links.

### Syntax Highlighting Tokens

| Token | Dark | Light | Spur Grammar Role |
| --- | --- | --- | --- |
| `--spur-syn-kw` | `#E57249` | `#B84A24` | `function`, `let`, `read`, `edit`, `take`, `return`, `if`, `end`, `package` |
| `--spur-syn-type` | `#DCA54A` | `#8A6118` | `Int`, `Text`, `Cents`, `Secret<T>`, `Memory<item>`, `unit`, `struct`, `enum` |
| `--spur-syn-fn` | `#F4EBD9` | `#171B20` | Function and method identifiers (`addDeposit`, `assertEq`) |
| `--spur-syn-str` | `#34C78A` | `#16794F` | String and character literals |
| `--spur-syn-num` | `#66A3B8` | `#336271` | Numeric literals and unit suffixes (`1000 Cents`) |
| `--spur-syn-comment` | `#86909E` | `#646D7A` | `--` line comments and docstrings |
| `--spur-syn-contract` | `#DCA54A` | `#8A6118` | `requires`, `ensures`, `invariant`, `law` clauses |
| `--spur-syn-effect` | `#66A3B8` | `#336271` | `effects [io, alloc, fs]`, `effects none`, `must` |

---

## 3. Typography & Fluid Scale

- **UI Sans (`--spur-font-sans`):** `"Inter", "Space Grotesk", -apple-system, BlinkMacSystemFont, "Segoe UI", system-ui, sans-serif`
- **Code / Technical Mono (`--spur-font-mono`):** `"JetBrains Mono", "Berkeley Mono", "IBM Plex Mono", ui-monospace, SFMono-Regular, Menlo, Consolas, monospace`
- **Prose Measure (`--spur-measure`):** Cap long-form prose and doc paragraphs at `65ch` for optimal scan speed.
- **Tabular Figures:** Apply `font-variant-numeric: tabular-nums` to all code blocks, benchmark tables, line numbers, proof counts, and version badges.

| Role | Token | Size | Weight | Line Height | Tracking |
| --- | --- | --- | --- | --- | --- |
| **Hero Display** | `--spur-text-hero` | `clamp(2.2rem, 4.8vw, 3.5rem)` | `800` | `1.08` | `-0.03em` |
| **Page Title (`h1` docs)** | `--spur-text-3xl` | `clamp(1.85rem, 3.4vw, 2.6rem)` | `750` | `1.12` | `-0.025em` |
| **Section Heading (`h2`)** | `--spur-text-2xl` | `clamp(1.5rem, 2.5vw, 2rem)` | `700` | `1.2` | `-0.02em` |
| **Card / Subheading (`h3`)** | `--spur-text-xl` | `1.25rem` (`20px`) | `650` | `1.3` | `-0.01em` |
| **Lead / Intro** | `--spur-text-lg` | `1.125rem` (`18px`) | `450` | `1.6` | `0` |
| **Body Prose** | `--spur-text-base` | `1rem` (`16px`) | `400` | `1.6` | `0` |
| **UI / Table / Code** | `--spur-text-sm` | `0.875rem` (`14px`) | `450–600` | `1.55` | `0` |
| **Badges / Eyebrows / Meta** | `--spur-text-xs` | `0.75rem` (`12px`) | `600` | `1.4` | `+0.02em` (mono) |

---

## 4. Spacing, Grid & Responsive Breakpoints

### Spacing Scale (`4px` Base Grid)

`--spur-space-1` (`4px`), `-2` (`8px`), `-3` (`12px`), `-4` (`16px`), `-5` (`20px`), `-6` (`24px`), `-8` (`32px`), `-10` (`40px`), `-12` (`48px`), `-16` (`64px`).

### Container & Chrome Constants

- `--spur-max-width: 1120px` — marketing, showcase, and target matrix container.
- `--spur-docs-width: 820px` — API reference and field-guide reading column.
- `--spur-nav-h: 64px` — fixed/sticky top header height.
- Radii: `--spur-radius-sm` (`6px` buttons/code chips), `--spur-radius-md` (`10px` cards/tabs), `--spur-radius-lg` (`14px` hero panels), `--spur-radius-pill` (`999px` badges/eyebrows).

### Responsive Breakpoints

| Breakpoint | Width | Grid & Layout Behavior |
| --- | --- | --- |
| **Mobile** | `390px` (`< 768px`) | Single column, `16px` (`--spur-space-4`) side gutters, collapsible nav drawer & docs TOC drawer, stacked hero and proof cards, `>= 44px` tap targets. |
| **Tablet** | `768px` (`>= 768px`) | `24px` gutters, 2-column target cards & split code panels, full horizontal navbar links visible. |
| **Laptop** | `1024px` (`>= 1024px`) | Hero 2-column split (`1.15fr / 0.85fr`), 3-column feature grids, docs 2-column layout (240px left module sidebar + main content). |
| **Desktop** | `1280px` (`>= 1280px`) | Full `1120px` centered marketing grid; docs 3-column layout (240px module nav + `820px` content + 200px right on-page TOC). |

---

## 5. Core Component Spec

### Navbar & Mobile Drawer
- Sticky top bar (`height: var(--spur-nav-h)`), `--spur-bg-elevated` background with `1px solid var(--spur-border)` bottom rule.
- Left: `28px × 28px` Apollo Coin mark (`spur-logo.svg` / `spur-logo-light.svg`) + bold `SPUR` label, or horizontal lockup (`height: 30px`).
- Right: primary navigation links, compact theme toggle (`dark`/`light`), and primary `Install` action.
- Below `768px`: collapse nav links into a full-width slide-down drawer triggered by an accessible `aria-expanded` menu button (`44px × 44px` hit box).

### Hero & Live Proof Card
- Asymmetric 2-column grid on `>= 1024px` (stacks cleanly on `< 1024px`): headline + concise value proposition + install command/CTAs on the left; a framed Live Proof Card on the right.
- Live Proof Card uses `--spur-bg-surface`, `1px solid var(--spur-border)`, `--spur-radius-lg`, displaying a compact Spur snippet (`--spur-bg-code`) paired with a live verification footer (`Tier 0 / Z3 / Lean 4` status pills).

### Segmented Tabs
- Used for interactive code walkthroughs, target selectors, and install OS tabs.
- Container: horizontally scrollable flex row (`gap: var(--spur-space-2)`) with `role="tablist"` and arrow-key navigation.
- Inactive tab: `--spur-bg-surface`, `--spur-ink-muted`, `1px solid var(--spur-border)`.
- Active tab (`aria-selected="true"`): `--spur-terracotta-soft` fill, `--spur-terracotta` border, `--spur-accent-ink` text.

### Proof & Effect Badges
- Pill shape (`--spur-radius-pill`), `--spur-font-mono`, `--spur-text-xs`, `font-weight: 600`, `white-space: nowrap`:
  - **Proved / Verified:** `--spur-ok-soft` fill, `--spur-ok` text & border.
  - **Effects (`effects [io]` / `effects none`):** `--spur-teal-soft` fill, `--spur-teal-ink` text, `--spur-teal` border.
  - **Contract / Tier (`Tier 0`, `Z3`, `Lean 4`, `Quint`):** `--spur-ochre-soft` fill, `--spur-warn` text, `--spur-ochre` border.
  - **Denied / Unsafe (`UnsafeForbid`, `failed`):** `--spur-err-soft` fill, `--spur-err` text & border.

### Target Matrix Cards
- Showcase compilation targets (**Native LLVM**, **WebAssembly**, **Freestanding C11**, **GPU Shaders**) in a `1 → 2 → 4` responsive grid (`gap: var(--spur-space-4)`).
- Each card (`--spur-bg-surface`, `1px solid var(--spur-border)`, `--spur-radius-md`, `padding: var(--spur-space-5)`) has a 3px top accent bar (Terracotta / Ochre / Teal), target title, honest status pill, and single-line CLI command. Wide comparison matrices wrap in `.spur-table-wrap { overflow-x: auto; }`.

### Scrollable Code Blocks
- Framed container (`--spur-bg-code`, `1px solid var(--spur-border)`, `--spur-radius-md`, `overflow: hidden`).
- Top header bar (`--spur-bg-elevated`, `1px solid var(--spur-border)`): filename or target label in mono on left; `Copy` button on right (with `Copied` state in `--spur-ok`).
- Body `<pre>`: `overflow-x: auto`, `padding: var(--spur-space-4)`, `--spur-text-sm`, `--spur-leading-code`, tabular numbers. Never forces horizontal page scroll.

### Docs Layout & Mobile TOC / Module Drawer
- Desktop (`>= 1280px`): sticky left module tree (`240px`), central reading column (`max-width: var(--spur-docs-width)`), sticky right "On this page" TOC (`200px`).
- Mobile/Tablet (`< 1024px`): compact sub-header bar directly beneath the navbar with **Modules** and **On this page** drawer toggles (`min-height: 44px`), keeping the reading column unobstructed at `100%` width.
- Signature cards in API docs render function headers in `--spur-bg-code` with distinct highlighting for `requires`/`ensures` (`--spur-syn-contract`) and `effects [...]` (`--spur-syn-effect`).

### Buttons & Focus Rings
- **Primary Button:** Background `--spur-terracotta` (`#D86036` dark with `#171B20` ink; `#B84A24` light with `#FFFFFF` ink for `>= 4.65:1` AA), hover `--spur-terracotta-hover`, `--spur-radius-sm`, `min-height: 40px` (`44px` on touch).
- **Secondary Button:** Background `--spur-bg-surface`, `1px solid var(--spur-border-strong)`, `--spur-ink` text; hover border `--spur-terracotta`.
- **Ghost / Subtle Action:** Transparent background, `--spur-ink-muted` text, hover `--spur-bg-surface` + `--spur-ink`.
- **Focus Ring (Mandatory):** Every interactive control applies `:focus-visible { outline: none; box-shadow: var(--spur-focus-ring); }` (`2px` `--spur-bg` offset + `2px` `--spur-terracotta` ring). Never suppress focus indicators.

---

## 6. Usage Across Surfaces

### `website/tokens.css` & `website/app/`
Import `tokens.css` before component stylesheets (`<link rel="stylesheet" href="./tokens.css" />` or `@import "./tokens.css";`). Toggle light mode by setting `document.documentElement.dataset.theme = "light"` (or removing it for default dark Slate). Spur-compiled WASM modules in `website/app/` emit semantic class names (`.spur-panel`, `.spur-tab`, `.spur-pill-*`) that consume `--spur-*` variables—never inline hardcoded hex colors.

### `spur3 doc` Generated Documentation
`spur doc` emits standalone HTML pages that inline or link the canonical `tokens.css` token block, matching `spur-lang.org` across dark/light themes, syntax tokens, signature cards, and the responsive mobile module/TOC drawer.

### CLI / TUI & Future `spur-ui` Mapping
| Token Role | Web (`tokens.css`) | CLI / TUI (ANSI Truecolor / 256) | `spur-ui` Theme Struct Field |
| --- | --- | --- | --- |
| Primary Brand / Prompt | `--spur-terracotta` (`#D86036`) | `38;2;216;96;54` (ANSI `166`) | `theme.accent` |
| Proof / Warning | `--spur-ochre` (`#DCA54A`) | `38;2;220;165;74` (ANSI `179`) | `theme.warn` |
| Effects / Info / Target | `--spur-teal-bright` (`#66A3B8`) | `38;2;102;163;184` (ANSI `73`) | `theme.info` |
| Pass / Verified | `--spur-ok` (`#34C78A`) | `38;2;52;199;138` (ANSI `78`) | `theme.ok` |
| Error / Obligation Failed | `--spur-err` (`#F2646D`) | `38;2;242;100;109` (ANSI `203`) | `theme.err` |
| Muted Diagnostics | `--spur-ink-muted` (`#B2B8C2`) | `38;2;178;184;194` (ANSI `249`) | `theme.ink_muted` |
