# Spur Brand Kit — Apollo Identity (`S4-B`)

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../assets/logo/spur-apollo-banner-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="../assets/logo/spur-apollo-banner-light.svg" />
    <img alt="Spur · Diagonal Apollo Coin — Prove it once. Run it everywhere." src="../assets/logo/spur-apollo-banner-dark.svg" width="704" />
  </picture>
</p>

Spur's official visual identity is the **`S4-B` Diagonal Apollo Coin**: a circular precision emblem divided at `-25°` into warm-industrial Terracotta, Apollo Ochre, and Orbital Teal bands, anchored on deep Slate (`#171B20`), overlaid with a Cream (`#F4EBD9`) italic `S` and a 6-point Terracotta spur rowel.

For UI tokens, typography, accessibility ratios, and component specifications, see **[`docs/DESIGN_SYSTEM.md`](./DESIGN_SYSTEM.md)** and **[`website/tokens.css`](../website/tokens.css)**.

## Official Brand Assets

All canonical vector assets live in `assets/logo/` and are mirrored for web runtime delivery in `website/assets/`.

| Canonical Path (`assets/logo/`) | Website Mirror (`website/assets/`) | ViewBox | Variant & Use |
| --- | --- | --- | --- |
| [`spur-apollo-mark-dark.svg`](../assets/logo/spur-apollo-mark-dark.svg) | [`spur-logo.svg`](../website/assets/spur-logo.svg) | `0 0 120 120` | Primary Apollo Coin mark on dark Slate backgrounds (`#171B20`). |
| [`spur-apollo-mark-light.svg`](../assets/logo/spur-apollo-mark-light.svg) | [`spur-logo-light.svg`](../website/assets/spur-logo-light.svg) | `0 0 120 120` | Primary Apollo Coin mark on light Off-white backgrounds (`#F8F7F4`) with 4px rim contrast and `#C99536` ochre. |
| [`spur-apollo-favicon.svg`](../assets/logo/spur-apollo-favicon.svg) | [`favicon.svg`](../website/assets/favicon.svg) | `0 0 32 32` | Optical small-size mark with thickened strokes and simplified 3-band coin for `16px–32px` tabs. |
| [`spur-apollo-lockup-dark.svg`](../assets/logo/spur-apollo-lockup-dark.svg) | [`spur-lockup-dark.svg`](../website/assets/spur-lockup-dark.svg) | `0 0 396 120` | Horizontal coin + italic `SPUR` wordmark in Cream (`#F4EBD9`) for dark headers and slides. |
| [`spur-apollo-lockup-light.svg`](../assets/logo/spur-apollo-lockup-light.svg) | [`spur-lockup-light.svg`](../website/assets/spur-lockup-light.svg) | `0 0 396 120` | Horizontal coin + italic `SPUR` wordmark in Slate (`#171B20`) for light docs and print. |
| [`spur-apollo-banner-dark.svg`](../assets/logo/spur-apollo-banner-dark.svg) | [`spur-banner-dark.svg`](../website/assets/spur-banner-dark.svg) | `0 0 704 214` | README & social hero banner on Slate (`#171B20`) with tagline *Prove it once. Run it everywhere.* |
| [`spur-apollo-banner-light.svg`](../assets/logo/spur-apollo-banner-light.svg) | [`spur-banner-light.svg`](../website/assets/spur-banner-light.svg) | `0 0 704 214` | README & social hero banner on Off-white (`#F8F7F4`) with Slate wordmark and tagline. |
| *(web utility)* | [`spur-logo-monochrome.svg`](../website/assets/spur-logo-monochrome.svg) | `0 0 120 120` | Single-ink knockout silhouette (`#171B20` light / `#F4EBD9` dark) for stamps, etching, and monochrome badges. |

## Official Color Palette

| Swatch Name | Hex | CSS Token | Primary Role |
| --- | --- | --- | --- |
| **Apollo Slate** | `#171B20` | `--spur-slate` | Primary dark background, coin frame, and light-mode primary ink. |
| **Warm Off-white** | `#F8F7F4` | `--spur-offwhite` | Primary light background for documentation and light banners. |
| **Apollo Cream** | `#F4EBD9` | `--spur-cream` | Monogram `S`, dark lockup wordmark, and warm display highlights. |
| **Spur Terracotta** | `#D86036` | `--spur-terracotta` | Primary brand accent, upper diagonal band, rowel fill, primary CTAs. |
| **Terracotta Hover** | `#E57249` | `--spur-terracotta-hover` | Interactive hover state and dark-mode accent text. |
| **Apollo Ochre (Dark)** | `#DCA54A` | `--spur-ochre` | Middle diagonal band on dark surfaces, proof/contract highlights. |
| **Apollo Ochre (Light)** | `#C99536` | `--spur-ochre` *(light)* | Deeper light-calibrated middle band on `#F8F7F4` surfaces. |
| **Orbital Teal** | `#477F91` | `--spur-teal` | Lower diagonal bands, target/effect accents, graphical borders. |
| **Bright Teal** | `#66A3B8` | `--spur-teal-bright` | Accessible teal links, metadata, and numeric syntax on dark Slate. |

## GitHub Dark / Light Embed Snippets

Use `<picture>` with `prefers-color-scheme` so GitHub, docs portals, and package READMEs switch automatically between dark and light assets:

```html
<!-- Repository Hero Banner -->
<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="./assets/logo/spur-apollo-banner-dark.svg" />
    <source media="(prefers-color-scheme: light)" srcset="./assets/logo/spur-apollo-banner-light.svg" />
    <img alt="Spur — Prove it once. Run it everywhere." src="./assets/logo/spur-apollo-banner-dark.svg" width="704" />
  </picture>
</p>

<!-- Compact Horizontal Lockup -->
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./assets/logo/spur-apollo-lockup-dark.svg" />
  <source media="(prefers-color-scheme: light)" srcset="./assets/logo/spur-apollo-lockup-light.svg" />
  <img alt="Spur" src="./assets/logo/spur-apollo-lockup-dark.svg" height="36" />
</picture>
```

## Minimum Sizes & Clearspace

| Context | Minimum Size | Required Asset |
| --- | --- | --- |
| **Browser Favicon / App Tab** | `16px × 16px` | `spur-apollo-favicon.svg` |
| **Navigation Bar Mark** | `28px × 28px` | `spur-apollo-mark-dark.svg` / `spur-apollo-mark-light.svg` |
| **App Icon / Social Avatar** | `64px × 64px` | `spur-apollo-mark-dark.svg` / `spur-apollo-mark-light.svg` |
| **Hero / Splash / Slide** | `128px+` (`36px+` lockup height) | `spur-apollo-mark-*.svg`, `lockup`, or `banner` |

- **Coin Clearspace:** Maintain at least **`0.25 × D`** (one-quarter of the coin diameter) of unobstructed breathing room on all four sides of the mark.
- **Lockup Clearspace:** Maintain at least **`0.5 × H`** (half the coin height) around the horizontal lockup. Never pair custom text closer than the lockup's built-in `20:120` gap.

## Do's & Don'ts

**Do:**
- Use the `-dark` assets on `#171B20` (and dark surfaces `#0D1117`–`#222831`) and the `-light` assets on `#F8F7F4` (or pure `#FFFFFF`).
- Use `spur-apollo-favicon.svg` whenever rendering below `28px`.
- Keep the `-25°` band orientation and exact aspect ratios intact.

**Don't:**
- **Do not** recolor the Terracotta, Ochre, or Teal bands or apply neon outer glows or drop-shadow halos around the coin.
- **Do not** rotate, skew, stretch, or crop into the circular Slate rim.
- **Do not** place the dark wordmark on dark backgrounds or the light wordmark on light backgrounds.
- **Do not** reconstruct the italic `SPUR` wordmark from arbitrary system fonts; use the outlined vector paths in `spur-apollo-lockup-*.svg`.
