#!/usr/bin/env node
// Build-time Zero-FOUC SSR prerender, RC leak audit, and SPA staging for spur-lang.org.
// Runs in Node 22+ with zero external dependencies.

import assert from "node:assert/strict";
import crypto from "node:crypto";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const websiteDir = path.resolve(process.env.SITE_DIR || path.dirname(new URL(import.meta.url).pathname));
const distDir = path.resolve(process.env.DIST_DIR || path.join(websiteDir, "dist"));
const spurUiDir = path.resolve(process.env.SPUR_UI_DIR || path.resolve(websiteDir, "..", "..", "spur-ui"));
const wasmPath = path.resolve(process.env.WASM_PATH || path.join(distDir, "app.wasm"));
const shadersDir = process.env.SHADERS_DIR ? path.resolve(process.env.SHADERS_DIR) : "";
const loaderPath = `${wasmPath}.mjs`;

const runtimeDir = path.join(spurUiDir, "packages", "spur-ui-web");
if (!fs.existsSync(runtimeDir)) {
  throw new Error(`spur-ui-web runtime directory not found at ${runtimeDir}`);
}
if (!fs.existsSync(wasmPath) || !fs.existsSync(loaderPath)) {
  throw new Error(`Missing compiled WASM artifacts: ${wasmPath} / ${loaderPath}`);
}

const [{ prerenderWasmRoutes }, { stageWebDist }, { resolveSpurApp }, bridgeMod] = await Promise.all([
  import(pathToFileURL(path.join(runtimeDir, "ssr.mjs")).href),
  import(pathToFileURL(path.join(runtimeDir, "cli.mjs")).href),
  import(pathToFileURL(path.join(runtimeDir, "app_boot.mjs")).href),
  import(pathToFileURL(loaderPath).href),
]);

// 1. Verify WASM lifecycle + zero RC leaks (`spur_live_blocks() === 0n`).
async function verifyWasmLifecycle() {
  const wasmBytes = new Uint8Array(fs.readFileSync(wasmPath));
  const raw = await bridgeMod.instantiateSpur(wasmBytes);
  const app = resolveSpurApp(raw);

  const initFrameJson = app.spurAppInit("/");
  const initFrame = JSON.parse(initFrameJson);
  assert.equal(initFrame.v, 1, "Expected spur-ui/v1 frame");
  assert.ok(typeof initFrame.state === "string" && initFrame.state.length > 0, "Expected non-empty state");

  const transitions = [
    { kind: "click", id: "btn-theme" },
    { kind: "click", id: "btn-gpu-2" },
    { kind: "click", id: "btn-gpu-auto" },
    { kind: "click", id: "btn-proof-1" },
    { kind: "click", id: "btn-proof-2" },
    { kind: "click", id: "btn-proof-3" },
    { kind: "click", id: "btn-proof-fix" },
    { kind: "click", id: "btn-shader-1" },
    { kind: "click", id: "btn-shader-2" },
    { kind: "click", id: "btn-install-1" },
    { kind: "click", id: "btn-copy-hero" },
    { kind: "timer", id: "clear-copy" },
    { kind: "click", id: "btn-menu" },
    { kind: "close", id: "nav-drawer" },
  ];

  const noopEvents = [
    { kind: "viewport", id: "window", value: "1440x900" },
    { kind: "kv", id: "load-theme", ok: true, value: "dark" },
    { kind: "kv", id: "load-theme", ok: false, value: "" },
    { kind: "click", id: "btn-proof-0" },
    { kind: "click", id: "btn-gpu-auto" },
  ];
  for (const ev of noopEvents) {
    const out = app.spurAppEvent(initFrame.state, JSON.stringify(ev));
    assert.equal(out, "", `Expected empty no-op response for ${ev.kind}:${ev.id}`);
  }

  let curState = initFrame.state;
  for (const ev of transitions) {
    const nextJson = app.spurAppEvent(curState, JSON.stringify(ev));
    const nextFrame = JSON.parse(nextJson);
    assert.equal(nextFrame.v, 1, `Expected valid frame after ${ev.kind}:${ev.id}`);
    curState = nextFrame.state;
  }
  const lightNoop = app.spurAppEvent(curState, JSON.stringify({ kind: "kv", id: "load-theme", ok: true, value: "light" }));
  assert.equal(lightNoop, "", "Expected empty no-op response for redundant light load-theme");

  const liveFn =
    typeof raw?.spur_live_blocks === "function"
      ? raw.spur_live_blocks
      : typeof raw?.exports?.spur_live_blocks === "function"
        ? raw.exports.spur_live_blocks
        : null;
  if (typeof liveFn !== "function") {
    throw new Error(
      "Missing required WASM export `spur_live_blocks` in app.wasm; refusing to skip RC leak audit",
    );
  }
  const liveBlocks = liveFn();
  assert.equal(typeof liveBlocks, "bigint", `Expected bigint from spur_live_blocks(), got ${typeof liveBlocks}`);
  assert.equal(liveBlocks, 0n, `Expected spur_live_blocks() === 0n, got ${liveBlocks}`);
  return { transitionsRun: transitions.length, liveBlocks };
}

const lifecycle = await verifyWasmLifecycle();

// 2. Prerender "/" via spur-ui's SSR renderer.
const ssrMap = await prerenderWasmRoutes({
  wasmPath,
  loaderPath,
  routes: ["/"],
});
const rootSsr = ssrMap.get("/");
assert.ok(rootSsr && rootSsr.html.length > 1000, "Expected populated SSR #app markup");
assert.ok(rootSsr.html.includes("Fast as C. Compiles faster than Go."), "SSR HTML missing hero headline line 1");
assert.ok(rootSsr.html.includes("Safer than Rust."), "SSR HTML missing hero headline line 2");
assert.ok(rootSsr.html.includes("Memory-safe code can still be wrong."), "SSR HTML missing Rust vs Spur proof card");
assert.ok(rootSsr.html.includes("Built for AI agents. Verified by math."), "SSR HTML missing AI strip");
assert.ok(rootSsr.html.includes('data-spur-island="spur-gfx-stage"'), "SSR HTML missing spur-gfx-stage island");
assert.ok(rootSsr.html.includes('data-spur-island="spur-gfx-controls"'), "SSR HTML missing spur-gfx-controls island");
assert.ok(rootSsr.html.includes("spur-code"), "SSR HTML missing highlighted code blocks");
assert.ok(rootSsr.html.includes("spur-tone-accent"), "SSR HTML missing 5-color syntax spans");

// 3. Stage full SPA bundle with Zero-FOUC SSR + Apollo preset + single site_boot.mjs script.
const prePaintScript = [
  "<script>(function(){try{var t=localStorage.getItem('spur-theme');",
  "if(t==='light'||t==='dark'){var d=document.documentElement;",
  "d.setAttribute('data-spur-theme',t);d.dataset.theme=t;}}catch(e){}})();</script>",
].join("");

const siteShellCss = [
  '<style data-spur-ssr-styles="1">',
  /* WCAG calibrated Apollo Obsidian Dark & Alabaster Light token overrides (S4-B primary CTAs) */
  ':root,[data-spur-preset="apollo"],[data-spur-preset="apollo"][data-spur-theme="dark"],[data-spur-preset="apollo"] [data-spur-theme="dark"]{--spur-bg:#0e131a;--spur-fg:#FFF6E7;--spur-body:#D6DEE9;--spur-fg-muted:#C5D1DE;--spur-accent:#FFB48F;--spur-warn:#FFD181;--spur-success:#92EDB1;--spur-info:#8CDEF7;--spur-danger:#FF949B;--spur-primary:#D86036;--spur-on-primary:#171B20;--spur-primary-emphasis:#FF9267;--spur-focus:#FF9267;--spur-code-accent:#FFB48F;--spur-code-teal:#8CDEF7;--spur-code-ochre:#FFD181;--spur-code-success:#92EDB1;--spur-code-danger:#FF949B;--spur-code-muted:#C5D1DE}',
  ':root[data-spur-theme="light"],:root[data-theme="light"],[data-spur-preset="apollo"][data-spur-theme="light"],[data-spur-preset="apollo"] [data-spur-theme="light"]{--spur-bg:#f8f6f0;--spur-fg:#161C24;--spur-body:#303C48;--spur-fg-muted:#394553;--spur-accent:#802B12;--spur-warn:#603900;--spur-success:#114B29;--spur-info:#094659;--spur-danger:#8E1B24;--spur-primary:#B84A24;--spur-on-primary:#FFF8EE;--spur-primary-emphasis:#913014;--spur-focus:#B84A24;--spur-code-accent:#802B12;--spur-code-teal:#094659;--spur-code-ochre:#603900;--spur-code-success:#114B29;--spur-code-danger:#8E1B24;--spur-code-muted:#394553}',
  "html{scroll-behavior:smooth;scroll-padding-top:80px;overflow-x:clip}",
  "body{margin:0;background-color:var(--spur-bg,#0e131a);color:var(--spur-body,#D6DEE9);overflow-x:clip;transition:background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1)}",
  "h1,h2,h3,h4{color:var(--spur-fg,#FFF6E7);transition:color 420ms cubic-bezier(0.22,1,0.36,1)}",
  "#spur-gfx-root{position:fixed;top:0;left:0;width:100%;height:100vh;height:100lvh;z-index:0;pointer-events:none;overflow:hidden;transform:translate3d(0,0,0);contain:strict;background-color:var(--spur-bg,#0e131a);background-image:radial-gradient(circle at 70% 48%,rgba(216,96,54,0.14),rgba(71,127,145,0.08) 32%,transparent 62%);transition:background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1)}",
  ':root[data-spur-theme="light"] #spur-gfx-root,:root[data-theme="light"] #spur-gfx-root{background-color:var(--spur-bg,#f8f6f0);background-image:radial-gradient(circle at 70% 48%,rgba(216,96,54,0.11),rgba(71,127,145,0.07) 34%,transparent 64%)}',
  '@media (max-width:767px){#spur-gfx-root{background-image:radial-gradient(circle at 50% 68%,rgba(216,96,54,0.16),rgba(71,127,145,0.09) 34%,transparent 64%)}:root[data-spur-theme="light"] #spur-gfx-root,:root[data-theme="light"] #spur-gfx-root{background-image:radial-gradient(circle at 50% 68%,rgba(216,96,54,0.12),rgba(71,127,145,0.08) 36%,transparent 66%)}}',
  "#app,.spur-root{position:relative;z-index:1;isolation:isolate;background:transparent;min-height:100vh}",
  '[data-spur-island="spur-gfx-stage"]{position:fixed;width:0;height:0;overflow:hidden;pointer-events:none}',
  ".spur-link,.spur-link:hover{text-decoration:none}",
  ".spur-btn{min-height:unset}",
  /* S4-B Primary CTAs & active terracotta controls (#D86036/#171B20 dark, #B84A24/#FFF8EE light) */
  '#app [data-spur-id="nav-install-cta"],#app [data-spur-id="hero-copy"] a.spur-link[href="#install"],#app [data-spur-id="drawer-link-install"],#app [data-spur-id="btn-proof-fix"],#app [role="tab"][aria-selected="true"],#app [data-spur-id^="btn-gpu-"][aria-pressed="true"]{background-color:#D86036;color:#171B20;border-color:#D86036}',
  '#app [data-spur-id="nav-install-cta"]:hover,#app [data-spur-id="hero-copy"] a.spur-link[href="#install"]:hover,#app [data-spur-id="drawer-link-install"]:hover,#app [data-spur-id="btn-proof-fix"]:hover,#app [role="tab"][aria-selected="true"]:hover,#app [data-spur-id^="btn-gpu-"][aria-pressed="true"]:hover{background-color:#E47047;color:#171B20;border-color:#E47047}',
  ':root[data-spur-theme="light"] #app [data-spur-id="nav-install-cta"],:root[data-theme="light"] #app [data-spur-id="nav-install-cta"],:root[data-spur-theme="light"] #app [data-spur-id="hero-copy"] a.spur-link[href="#install"],:root[data-theme="light"] #app [data-spur-id="hero-copy"] a.spur-link[href="#install"],:root[data-spur-theme="light"] #app [data-spur-id="drawer-link-install"],:root[data-theme="light"] #app [data-spur-id="drawer-link-install"],:root[data-spur-theme="light"] #app [data-spur-id="btn-proof-fix"],:root[data-theme="light"] #app [data-spur-id="btn-proof-fix"],:root[data-spur-theme="light"] #app [role="tab"][aria-selected="true"],:root[data-theme="light"] #app [role="tab"][aria-selected="true"],:root[data-spur-theme="light"] #app [data-spur-id^="btn-gpu-"][aria-pressed="true"],:root[data-theme="light"] #app [data-spur-id^="btn-gpu-"][aria-pressed="true"]{background-color:#B84A24;color:#FFF8EE;border-color:#B84A24}',
  ':root[data-spur-theme="light"] #app [data-spur-id="nav-install-cta"]:hover,:root[data-theme="light"] #app [data-spur-id="nav-install-cta"]:hover,:root[data-spur-theme="light"] #app [data-spur-id="hero-copy"] a.spur-link[href="#install"]:hover,:root[data-theme="light"] #app [data-spur-id="hero-copy"] a.spur-link[href="#install"]:hover,:root[data-spur-theme="light"] #app [data-spur-id="drawer-link-install"]:hover,:root[data-theme="light"] #app [data-spur-id="drawer-link-install"]:hover,:root[data-spur-theme="light"] #app [data-spur-id="btn-proof-fix"]:hover,:root[data-theme="light"] #app [data-spur-id="btn-proof-fix"]:hover,:root[data-spur-theme="light"] #app [role="tab"][aria-selected="true"]:hover,:root[data-theme="light"] #app [role="tab"][aria-selected="true"]:hover,:root[data-spur-theme="light"] #app [data-spur-id^="btn-gpu-"][aria-pressed="true"]:hover,:root[data-theme="light"] #app [data-spur-id^="btn-gpu-"][aria-pressed="true"]:hover{background-color:#A13D1C;color:#FFF8EE;border-color:#A13D1C}',
  /* Copy button bordered pill specificity fix (overrides .spur-btn.spur-surface-none.spur-tone-muted 0,3,0) */
  '#app button.spur-btn[data-spur-id^="btn-copy-"],#app button.spur-btn[id*="copy"]{border-radius:999px;padding:6px 14px;min-height:34px;min-width:58px;font-size:12px;font-weight:600;line-height:1;flex-shrink:0}',
  '#app button.spur-btn.spur-surface-none[data-spur-id^="btn-copy-"],#app button.spur-btn.spur-surface-none[id*="copy"]{background-color:rgba(255,255,255,0.07);color:var(--spur-fg,#FFF6E7);border:1px solid rgba(255,255,255,0.24)}',
  '#app button.spur-btn.spur-surface-none[data-spur-id^="btn-copy-"]:hover,#app button.spur-btn.spur-surface-none[id*="copy"]:hover{background-color:rgba(216,96,54,0.16);color:#FFF6E7;border-color:#FF9267}',
  ':root[data-spur-theme="light"] #app button.spur-btn.spur-surface-none[data-spur-id^="btn-copy-"],:root[data-theme="light"] #app button.spur-btn.spur-surface-none[data-spur-id^="btn-copy-"],:root[data-spur-theme="light"] #app button.spur-btn.spur-surface-none[id*="copy"],:root[data-theme="light"] #app button.spur-btn.spur-surface-none[id*="copy"]{background-color:rgba(23,27,32,0.05);color:#161C24;border:1px solid rgba(23,27,32,0.18)}',
  ':root[data-spur-theme="light"] #app button.spur-btn.spur-surface-none[data-spur-id^="btn-copy-"]:hover,:root[data-theme="light"] #app button.spur-btn.spur-surface-none[data-spur-id^="btn-copy-"]:hover,:root[data-spur-theme="light"] #app button.spur-btn.spur-surface-none[id*="copy"]:hover,:root[data-theme="light"] #app button.spur-btn.spur-surface-none[id*="copy"]:hover{background-color:rgba(184,74,36,0.10);color:#161C24;border-color:#913014}',
  /* Layout & style containment on desktop only (avoid extra mobile compositor layers) */
  '@media (min-width:768px){#app [data-spur-id^="glass-"],#app [data-spur-id^="code-win-"],#app .spur-gfx-controls-panel{contain:layout style}}',
  /* Dark Obsidian Optical Surface (zero per-card backdrop-filter; specular sheen + crisp rim) */
  '#app [data-spur-id^="glass-"]{background-color:rgba(13,18,24,0.91);background-image:linear-gradient(180deg,rgba(255,255,255,0.055) 0%,rgba(255,255,255,0.015) 38%,rgba(0,0,0,0.06) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(255,255,255,0.22);box-shadow:inset 0 1px 0 rgba(255,255,255,0.30),inset 0 -1px 0 rgba(216,96,54,0.14),0 8px 22px rgba(0,0,0,0.20);transition:background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1),transform 240ms cubic-bezier(0.22,1,0.36,1)}',
  '#app [data-spur-id="hero-copy"] a.spur-link[href="./docs/index.html"]{background-color:rgba(13,18,24,0.91);background-image:linear-gradient(180deg,rgba(255,255,255,0.055) 0%,rgba(255,255,255,0.015) 40%,rgba(0,0,0,0.05) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(255,255,255,0.22);box-shadow:inset 0 1px 0 rgba(255,255,255,0.28),0 6px 18px rgba(0,0,0,0.18)}',
  '#app [data-spur-id="btn-theme"],#app [data-spur-id="btn-menu"]{background-color:rgba(13,18,24,0.91);background-image:linear-gradient(180deg,rgba(255,255,255,0.055) 0%,rgba(255,255,255,0.015) 40%,rgba(0,0,0,0.05) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(255,255,255,0.22);box-shadow:inset 0 1px 0 rgba(255,255,255,0.28),inset 0 -1px 0 rgba(216,96,54,0.14),0 8px 22px rgba(0,0,0,0.18);transition:background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1),transform 240ms cubic-bezier(0.22,1,0.36,1)}',
  '#app [data-spur-id="site-header"]{background-color:rgba(13,18,24,0.93);background-image:linear-gradient(180deg,rgba(255,255,255,0.055) 0%,rgba(255,255,255,0.015) 45%,rgba(0,0,0,0.04) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border-bottom:1px solid rgba(255,255,255,0.22);box-shadow:inset 0 1px 0 rgba(255,255,255,0.28),inset 0 -1px 0 rgba(216,96,54,0.14),0 6px 18px rgba(0,0,0,0.16);transition:background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1)}',
  '#app [data-spur-id="site-footer"]{background-color:rgba(13,18,24,0.91);background-image:linear-gradient(180deg,rgba(255,255,255,0.05) 0%,rgba(255,255,255,0.01) 42%,rgba(0,0,0,0.05) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border-bottom:none;border-top:1px solid rgba(255,255,255,0.22);box-shadow:inset 0 1px 0 rgba(255,255,255,0.28),0 -6px 18px rgba(0,0,0,0.16);transition:background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1)}',
  '#app [data-spur-id^="glass-eco-"]:hover,#app [data-spur-id="glass-eyebrow"]:hover,#app [data-spur-id="btn-theme"]:hover,#app [data-spur-id="btn-menu"]:hover{border-color:rgba(255,146,103,0.62);box-shadow:inset 0 1px 0 rgba(255,255,255,0.36),inset 0 -1px 0 rgba(216,96,54,0.22),0 10px 26px rgba(0,0,0,0.22);transform:translateY(-2px)}',
  /* Dark Obsidian Code Wells (0.93 opaque; no nested backdrop-filter layer) */
  '#app [data-spur-id^="code-win-"],#app [data-spur-id="gpu-code-panel"],#app [data-spur-id="install-cmd-panel"]{background-color:rgba(9,13,19,0.93);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(255,255,255,0.16);box-shadow:inset 0 1px 0 rgba(255,255,255,0.16),0 8px 20px rgba(0,0,0,0.18);transition:background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1)}',
  "#app .spur-code{background:transparent;border:none;color:var(--spur-body,#D6DEE9);transition:color 420ms cubic-bezier(0.22,1,0.36,1)}",
  '#app .spur-code,#app code,#app pre{font-variant-ligatures:none;font-feature-settings:"liga" 0,"calt" 0}',
  /* Light Alabaster Optical Surface & Code Wells (zero per-card backdrop-filter; specular highlight) */
  ':root[data-spur-theme="light"] #app [data-spur-id^="glass-"],:root[data-theme="light"] #app [data-spur-id^="glass-"]{background-color:rgba(251,249,244,0.94);background-image:linear-gradient(180deg,rgba(255,255,255,0.56) 0%,rgba(248,246,240,0.04) 52%,rgba(23,27,32,0.025) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(23,27,32,0.14);box-shadow:inset 0 1px 0 rgba(255,255,255,0.95),0 4px 16px rgba(23,27,32,0.07)}',
  ':root[data-spur-theme="light"] #app [data-spur-id="hero-copy"] a.spur-link[href="./docs/index.html"],:root[data-theme="light"] #app [data-spur-id="hero-copy"] a.spur-link[href="./docs/index.html"]{background-color:rgba(251,249,244,0.94);background-image:linear-gradient(180deg,rgba(255,255,255,0.55) 0%,rgba(248,246,240,0.0) 60%,rgba(23,27,32,0.025) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(23,27,32,0.14);box-shadow:inset 0 1px 0 rgba(255,255,255,0.95),0 4px 14px rgba(23,27,32,0.06)}',
  ':root[data-spur-theme="light"] #app [data-spur-id="btn-theme"],:root[data-theme="light"] #app [data-spur-id="btn-theme"],:root[data-spur-theme="light"] #app [data-spur-id="btn-menu"],:root[data-theme="light"] #app [data-spur-id="btn-menu"]{background-color:rgba(251,249,244,0.94);background-image:linear-gradient(180deg,rgba(255,255,255,0.52) 0%,rgba(248,246,240,0.0) 65%,rgba(23,27,32,0.02) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(23,27,32,0.14);box-shadow:inset 0 1px 0 rgba(255,255,255,0.95),0 4px 16px rgba(23,27,32,0.06)}',
  ':root[data-spur-theme="light"] #app [data-spur-id="site-header"],:root[data-theme="light"] #app [data-spur-id="site-header"]{background-color:rgba(251,249,244,0.93);background-image:linear-gradient(180deg,rgba(255,255,255,0.52) 0%,rgba(248,246,240,0.0) 65%,rgba(23,27,32,0.02) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border-bottom:1px solid rgba(23,27,32,0.14);box-shadow:inset 0 1px 0 rgba(255,255,255,0.95),0 4px 14px rgba(23,27,32,0.05)}',
  ':root[data-spur-theme="light"] #app [data-spur-id="site-footer"],:root[data-theme="light"] #app [data-spur-id="site-footer"]{background-color:rgba(251,249,244,0.94);background-image:linear-gradient(180deg,rgba(255,255,255,0.52) 0%,rgba(248,246,240,0.0) 65%,rgba(23,27,32,0.02) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border-bottom:none;border-top:1px solid rgba(23,27,32,0.14);box-shadow:inset 0 1px 0 rgba(255,255,255,0.95),0 -4px 14px rgba(23,27,32,0.05)}',
  /* Light backdrop blur ONLY on desktop sticky header (>= 768px) */
  '@media (min-width:768px){#app [data-spur-id="site-header"]{background-color:rgba(13,18,24,0.86);-webkit-backdrop-filter:blur(12px) saturate(112%);backdrop-filter:blur(12px) saturate(112%)}:root[data-spur-theme="light"] #app [data-spur-id="site-header"],:root[data-theme="light"] #app [data-spur-id="site-header"]{background-color:rgba(251,249,244,0.90);-webkit-backdrop-filter:blur(12px) saturate(105%);backdrop-filter:blur(12px) saturate(105%)}}',
  ':root[data-spur-theme="light"] #app [data-spur-id^="glass-eco-"]:hover,:root[data-theme="light"] #app [data-spur-id^="glass-eco-"]:hover,:root[data-spur-theme="light"] #app [data-spur-id="glass-eyebrow"]:hover,:root[data-theme="light"] #app [data-spur-id="glass-eyebrow"]:hover,:root[data-spur-theme="light"] #app [data-spur-id="btn-theme"]:hover,:root[data-theme="light"] #app [data-spur-id="btn-theme"]:hover,:root[data-spur-theme="light"] #app [data-spur-id="btn-menu"]:hover,:root[data-theme="light"] #app [data-spur-id="btn-menu"]:hover{border-color:rgba(145,48,20,0.55);box-shadow:inset 0 1px 0 rgba(255,255,255,0.96),0 8px 20px rgba(23,27,32,0.09)}',
  ':root[data-spur-theme="light"] #app [data-spur-id^="code-win-"],:root[data-theme="light"] #app [data-spur-id^="code-win-"],:root[data-spur-theme="light"] #app [data-spur-id="gpu-code-panel"],:root[data-theme="light"] #app [data-spur-id="gpu-code-panel"],:root[data-spur-theme="light"] #app [data-spur-id="install-cmd-panel"],:root[data-theme="light"] #app [data-spur-id="install-cmd-panel"]{background-color:rgba(252,250,245,0.96);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(23,27,32,0.13);box-shadow:inset 0 1px 0 rgba(255,255,255,0.92),0 4px 16px rgba(23,27,32,0.06)}',
  /* Zero layout-jump tab panels & live GPU controls host height reservation */
  '#app [data-spur-id="spur-gfx-controls-host"]{min-height:118px}',
  '@media (max-width:640px){#app [data-spur-id="spur-gfx-controls-host"]{min-height:268px}}',
  '@media (min-width:768px){#app [data-spur-id="proof-panel"] [data-spur-id^="code-win-"]{min-height:376px}#app [data-spur-id="gpu-code-panel"]{min-height:390px}#app [data-spur-id="install-cmd-panel"]{min-height:92px}}',
  /* Live GPU Uniform Instrument Inner Well (code-well surface + single hairline border; zero nested blur/drop-shadow) */
  '#app .spur-gfx-controls-panel{background-color:rgba(9,13,19,0.93);background-image:none;-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(255,255,255,0.16);box-shadow:none;border-radius:12px;padding:14px 16px;display:flex;flex-direction:column;gap:12px;transition:background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1)}',
  ':root[data-spur-theme="light"] #app .spur-gfx-controls-panel,:root[data-theme="light"] #app .spur-gfx-controls-panel{background-color:rgba(252,250,245,0.96);background-image:none;-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(23,27,32,0.13);box-shadow:none}',
  ".spur-gfx-controls-head{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:8px}",
  ".spur-gfx-controls-title-wrap{display:flex;flex-wrap:wrap;align-items:center;gap:8px}",
  ".spur-gfx-controls-title{font:700 12px/1.2 var(--spur-mono);letter-spacing:0.06em;text-transform:uppercase;color:var(--spur-warn,#FFD181)}",
  ".spur-gfx-controls-sub{font:500 11px/1.2 var(--spur-mono);color:var(--spur-fg-muted,#C5D1DE)}",
  ".spur-gfx-reset-btn{appearance:none;border:1px solid rgba(255,255,255,0.22);border-radius:8px;background:rgba(255,255,255,0.06);color:var(--spur-fg,#FFF6E7);font:600 12px/1 var(--spur-font);padding:7px 12px;min-height:32px;cursor:pointer;transition:border-color 240ms cubic-bezier(0.22,1,0.36,1),background-color 240ms cubic-bezier(0.22,1,0.36,1),color 240ms cubic-bezier(0.22,1,0.36,1),transform 240ms cubic-bezier(0.22,1,0.36,1)}",
  ".spur-gfx-reset-btn:hover{border-color:var(--spur-primary-emphasis,#FF9267);transform:translateY(-1px)}",
  ':root[data-spur-theme="light"] .spur-gfx-reset-btn,:root[data-theme="light"] .spur-gfx-reset-btn{border-color:rgba(23,27,32,0.18);background:rgba(23,27,32,0.04);color:#161C24}',
  ".spur-gfx-sliders-grid{display:grid;grid-template-columns:1fr;gap:12px}",
  "@media (min-width:600px){.spur-gfx-sliders-grid{grid-template-columns:repeat(3,minmax(0,1fr))}}",
  ".spur-gfx-slider-item{display:flex;flex-direction:column;gap:6px}",
  ".spur-gfx-slider-meta{display:flex;align-items:baseline;justify-content:space-between;gap:6px}",
  ".spur-gfx-slider-label{font:600 12px/1.2 var(--spur-font);color:var(--spur-fg,#FFF6E7);display:flex;align-items:baseline;gap:6px}",
  ".spur-gfx-slider-sym{font:500 11px/1.2 var(--spur-mono);color:var(--spur-info,#8CDEF7)}",
  ".spur-gfx-slider-val{font:700 12px/1.2 var(--spur-mono);font-variant-numeric:tabular-nums;color:var(--spur-accent,#FFB48F)}",
  ".spur-gfx-range{width:100%;margin:0;height:24px;background:transparent;accent-color:var(--spur-primary,#D86036);cursor:pointer;border-radius:6px}",
  "@media (pointer:coarse){.spur-gfx-range{height:44px;min-height:44px}}",
  '#app [data-spur-id="gpu-code-panel"] .spur-code{position:relative}',
  '#app [data-spur-id="gpu-code-panel"] .spur-code::before{content:"";position:absolute;left:0;right:0;top:0;height:var(--spur-hl-h,0px);opacity:var(--spur-hl-on,0);transform:translate3d(0,var(--spur-hl-top,0px),0);background:rgba(255,146,103,0.18);border-left:3px solid #FF9267;pointer-events:none;transition:transform 140ms cubic-bezier(0.22,1,0.36,1),opacity 160ms ease}',
  ':root[data-spur-theme="light"] #app [data-spur-id="gpu-code-panel"] .spur-code::before,:root[data-theme="light"] #app [data-spur-id="gpu-code-panel"] .spur-code::before{background:rgba(145,48,20,0.12);border-left:3px solid #913014}',
  /* Crisp :focus-visible rings (2px solid terracotta/accent, 2px offset) for buttons, links, tabs, sliders */
  '#app button:focus-visible,#app a:focus-visible,#app .spur-btn:focus-visible,#app .spur-link:focus-visible,#app [role="tab"]:focus-visible,#app .spur-gfx-reset-btn:focus-visible,#app .spur-gfx-range:focus-visible,#nav-drawer button:focus-visible,#nav-drawer a:focus-visible{outline:2px solid #FF9267;outline-offset:2px}',
  ':root[data-spur-theme="light"] #app button:focus-visible,:root[data-theme="light"] #app button:focus-visible,:root[data-spur-theme="light"] #app a:focus-visible,:root[data-theme="light"] #app a:focus-visible,:root[data-spur-theme="light"] #app .spur-btn:focus-visible,:root[data-theme="light"] #app .spur-btn:focus-visible,:root[data-spur-theme="light"] #app .spur-link:focus-visible,:root[data-theme="light"] #app .spur-link:focus-visible,:root[data-spur-theme="light"] #app [role="tab"]:focus-visible,:root[data-theme="light"] #app [role="tab"]:focus-visible,:root[data-spur-theme="light"] #app .spur-gfx-reset-btn:focus-visible,:root[data-theme="light"] #app .spur-gfx-reset-btn:focus-visible,:root[data-spur-theme="light"] #app .spur-gfx-range:focus-visible,:root[data-theme="light"] #app .spur-gfx-range:focus-visible,:root[data-spur-theme="light"] #nav-drawer button:focus-visible,:root[data-theme="light"] #nav-drawer button:focus-visible,:root[data-spur-theme="light"] #nav-drawer a:focus-visible,:root[data-theme="light"] #nav-drawer a:focus-visible{outline:2px solid #B84A24;outline-offset:2px}',
  /* Hero quick-install scroll behavior & typography + Desktop feathered hero scrim + Strict 3-layer mobile blur budget */
  '#app [data-spur-id="glass-eyebrow"]{align-items:center}',
  '#app [data-spur-id="glass-quick-install"]{justify-content:space-between;max-width:100%;overflow:hidden}',
  '#app [data-spur-id="glass-quick-install"]>:first-child{flex:1 1 0%;min-width:0;overflow-x:auto;overflow-y:hidden;-webkit-overflow-scrolling:touch;scrollbar-width:none}',
  '#app [data-spur-id="glass-quick-install"]>:first-child::-webkit-scrollbar,#app [data-spur-id="glass-quick-install"] .spur-code::-webkit-scrollbar{display:none}',
  '#app [data-spur-id="glass-quick-install"] .spur-code{flex:1 1 auto;min-width:0;margin:0;overflow-x:auto;overflow-y:hidden;white-space:nowrap;-webkit-overflow-scrolling:touch;scrollbar-width:none}',
  '#app [data-spur-id="gpu-scene-status"],#app [data-spur-id="gpu-scene-status-card"]{display:inline-block;min-width:19ch}',
  '#app [data-spur-id="hero-copy"] h1,#app [data-spur-id="hero-h1-accent"]{font-size:clamp(32px,3.6vw,46px);line-height:1.08;letter-spacing:-0.025em}',
  '#app [data-spur-id="hero-subtext"]{font-size:16px;line-height:1.5;max-width:480px}',
  '@media (max-width:640px){#app [data-spur-id="glass-quick-install"]{gap:6px;padding:6px 8px 6px 10px}#app [data-spur-id="glass-quick-install"]>:first-child{-webkit-mask-image:linear-gradient(90deg,#000 0%,#000 calc(100% - 22px),transparent 100%);mask-image:linear-gradient(90deg,#000 0%,#000 calc(100% - 22px),transparent 100%)}#app [data-spur-id="glass-quick-install"] .spur-code{min-width:0;overflow-x:auto;white-space:nowrap;-webkit-overflow-scrolling:touch;padding-right:20px}#app [data-spur-id="glass-quick-install"] [data-spur-id="btn-copy-hero"]{flex-shrink:0;min-width:44px;min-height:44px}}',
  '@media (max-width:767px){#app [data-spur-id="glass-eyebrow"]{padding:5px 10px}#app [data-spur-id="glass-eyebrow"] span{font-size:11px;line-height:1.25}#app [data-spur-id="hero-copy"] h1,#app [data-spur-id="hero-h1-accent"]{font-size:28px;line-height:1.12;letter-spacing:-0.02em}#app [data-spur-id="hero-subtext"]{font-size:15px;line-height:1.5}#app [data-spur-id="glass-gpu-bar"]{margin-top:clamp(108px,18svh,175px);margin-left:auto;margin-right:auto;background-color:rgba(13,18,24,0.93);border:1px solid rgba(255,255,255,0.24)}#app [data-spur-id="btn-theme"],#app [data-spur-id="btn-menu"]{width:44px;height:44px;min-width:44px;min-height:44px}#nav-drawer [data-spur-id="nav-drawer-close"]{min-width:44px;min-height:44px}#app button.spur-btn[data-spur-id^="btn-copy-"],#app button.spur-btn[id*="copy"]{min-height:44px;min-width:44px;padding:8px 14px}#app [data-spur-id^="btn-gpu-"],#app [role="tab"],#app [data-spur-id="btn-proof-fix"],#app .spur-gfx-reset-btn{min-height:44px;min-width:44px}#app .spur-gfx-reset-btn{padding:8px 14px}#app .spur-gfx-slider-item{gap:2px}#app .spur-gfx-range{height:44px;min-height:44px}#app [data-spur-id^="glass-"],#app [data-spur-id="site-header"],#app [data-spur-id="site-footer"],#app .spur-gfx-controls-panel,#app .spur-link,#app .spur-btn,:root[data-spur-theme="light"] #app [data-spur-id^="glass-"],:root[data-theme="light"] #app [data-spur-id^="glass-"],:root[data-spur-theme="light"] #app [data-spur-id="site-header"],:root[data-theme="light"] #app [data-spur-id="site-header"],:root[data-spur-theme="light"] #app [data-spur-id="site-footer"],:root[data-theme="light"] #app [data-spur-id="site-footer"],:root[data-spur-theme="light"] #app .spur-gfx-controls-panel,:root[data-theme="light"] #app .spur-gfx-controls-panel{-webkit-backdrop-filter:none;backdrop-filter:none}:root[data-spur-theme="light"] #app [data-spur-id="glass-gpu-bar"],:root[data-theme="light"] #app [data-spur-id="glass-gpu-bar"]{background-color:rgba(251,249,244,0.93);border:1px solid rgba(23,27,32,0.14)}}',
  '@media (min-width:960px){#app [data-spur-id="hero-copy"]{position:relative;z-index:1}#app [data-spur-id="hero-copy"]::before{content:"";position:absolute;top:-48px;bottom:-48px;left:-96px;right:-24px;z-index:-1;pointer-events:none;background:linear-gradient(90deg,rgba(14,19,26,0) 0%,rgba(14,19,26,0.72) 13%,rgba(14,19,26,0.68) 54%,rgba(14,19,26,0.34) 76%,rgba(14,19,26,0) 96%);-webkit-mask-image:linear-gradient(180deg,transparent 0%,#000 18%,#000 82%,transparent 100%);mask-image:linear-gradient(180deg,transparent 0%,#000 18%,#000 82%,transparent 100%)}:root[data-spur-theme="light"] #app [data-spur-id="hero-copy"]::before,:root[data-theme="light"] #app [data-spur-id="hero-copy"]::before{background:linear-gradient(90deg,rgba(248,246,240,0) 0%,rgba(248,246,240,0.72) 13%,rgba(248,246,240,0.68) 54%,rgba(248,246,240,0.34) 76%,rgba(248,246,240,0) 96%)}#app [data-spur-id="glass-gpu-bar"]{margin-left:auto}}',
  /* Crisp spring-eased interactive controls */
  '.spur-btn,[role="tab"]{transition:background-color 240ms cubic-bezier(0.22,1,0.36,1),color 240ms cubic-bezier(0.22,1,0.36,1),border-color 240ms cubic-bezier(0.22,1,0.36,1),transform 240ms cubic-bezier(0.22,1,0.36,1),box-shadow 240ms cubic-bezier(0.22,1,0.36,1)}',
  '.spur-btn:hover,[role="tab"]:hover{transform:translateY(-1px)}',
  '.spur-btn:active,[role="tab"]:active{transform:scale(0.97)}',
  /* Calibrated Obsidian / Alabaster Mobile Drawer + Refined Micro-Animations */
  "@keyframes spurDrawerLinkIn{from{opacity:0;transform:translateY(6px)}to{opacity:1;transform:translateY(0)}}",
  "@keyframes spurPanelSwap{from{opacity:0.76;transform:translateY(3px)}to{opacity:1;transform:translateY(0)}}",
  "#nav-drawer{position:fixed;inset:0 0 0 auto;margin:0;height:100dvh;max-height:100dvh;width:min(320px,86vw);border-radius:18px 0 0 18px;background-color:rgba(13,18,24,0.94);background-image:linear-gradient(135deg,rgba(255,255,255,0.04) 0%,rgba(0,0,0,0.03) 55%,rgba(255,255,255,0.02) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;color:var(--spur-fg,#FFF6E7);border:1px solid rgba(255,255,255,0.22);border-right:none;box-shadow:inset 1px 0 0 rgba(255,255,255,0.28),inset 0 1px 0 rgba(255,255,255,0.22),-10px 0 28px rgba(0,0,0,0.24);transform:translateX(100%);opacity:0;transition:transform 220ms cubic-bezier(0.22,1,0.36,1),opacity 220ms cubic-bezier(0.22,1,0.36,1),background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1),display 220ms allow-discrete,overlay 220ms allow-discrete}",
  ':root[data-spur-theme="light"] #nav-drawer,:root[data-theme="light"] #nav-drawer{background-color:rgba(251,249,244,0.96);background-image:linear-gradient(135deg,rgba(255,255,255,0.24) 0%,rgba(248,246,240,0.0) 100%);-webkit-backdrop-filter:none;backdrop-filter:none;border:1px solid rgba(23,27,32,0.13);border-right:none;box-shadow:inset 1px 0 0 rgba(255,255,255,0.96),-8px 0 24px rgba(23,27,32,0.08)}',
  "#nav-drawer[open]{-webkit-backdrop-filter:blur(12px) saturate(112%);backdrop-filter:blur(12px) saturate(112%);transform:translateX(0);opacity:1;transition:transform 300ms cubic-bezier(0.22,1,0.36,1),opacity 300ms cubic-bezier(0.22,1,0.36,1),background-color 420ms cubic-bezier(0.22,1,0.36,1),color 420ms cubic-bezier(0.22,1,0.36,1),border-color 420ms cubic-bezier(0.22,1,0.36,1),box-shadow 420ms cubic-bezier(0.22,1,0.36,1),display 300ms allow-discrete,overlay 300ms allow-discrete}",
  ':root[data-spur-theme="light"] #nav-drawer[open],:root[data-theme="light"] #nav-drawer[open]{-webkit-backdrop-filter:blur(12px) saturate(105%);backdrop-filter:blur(12px) saturate(105%)}',
  "#nav-drawer::backdrop{background:rgba(10,12,15,0.56);-webkit-backdrop-filter:none;backdrop-filter:none;opacity:0;transition:opacity 220ms cubic-bezier(0.22,1,0.36,1),display 220ms allow-discrete,overlay 220ms allow-discrete}",
  "#nav-drawer[open]::backdrop{opacity:1;transition:opacity 300ms cubic-bezier(0.22,1,0.36,1),display 300ms allow-discrete,overlay 300ms allow-discrete}",
  "@starting-style{#nav-drawer[open]{transform:translateX(100%);opacity:0}#nav-drawer[open]::backdrop{opacity:0}}",
  "#nav-drawer[open] .spur-col>a{animation:spurDrawerLinkIn 240ms cubic-bezier(0.22,1,0.36,1) both}",
  "#nav-drawer[open] .spur-col>a:nth-child(1){animation-delay:25ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(2){animation-delay:50ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(3){animation-delay:75ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(4){animation-delay:100ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(5){animation-delay:125ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(6){animation-delay:150ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(7){animation-delay:175ms}",
  '#app[data-spur-interacted="1"] [data-spur-id="proof-panel"],#app[data-spur-interacted="1"] [data-spur-id="gpu-code-panel"],#app[data-spur-interacted="1"] [data-spur-id="install-cmd-panel"]{animation:spurPanelSwap 240ms cubic-bezier(0.22,1,0.36,1)}',
  '@media (prefers-reduced-motion:reduce){html{scroll-behavior:auto}#nav-drawer,#nav-drawer[open],#nav-drawer::backdrop,#nav-drawer[open]::backdrop,#nav-drawer[open] .spur-col>a,[data-spur-id="proof-panel"],[data-spur-id="gpu-code-panel"],[data-spur-id="install-cmd-panel"],.spur-btn,[role="tab"],#app [data-spur-id^="glass-"],#app [data-spur-id="site-header"],#app [data-spur-id="site-footer"],#app [data-spur-id="btn-theme"],#app [data-spur-id="btn-menu"],#app [data-spur-id^="code-win-"],#app .spur-code,.spur-gfx-controls,.spur-gfx-controls-panel,[data-spur-island="spur-gfx-controls"],.spur-gfx-slider,.spur-gfx-sliders-grid,.spur-gfx-slider-item,.spur-gfx-range,.spur-gfx-reset-btn,#app [data-spur-id="gpu-code-panel"] .spur-code,#app [data-spur-id="gpu-code-panel"] .spur-code::before,h1,h2,h3,h4,body,#spur-gfx-root{animation:none!important;transition:none!important}.spur-btn:hover,.spur-btn:active,[role="tab"]:hover,[role="tab"]:active,#app [data-spur-id^="glass-eco-"]:hover,#app [data-spur-id="glass-eyebrow"]:hover,#app [data-spur-id="btn-theme"]:hover,#app [data-spur-id="btn-menu"]:hover,.spur-gfx-reset-btn:hover{transform:none!important}}',
  "</style>",
].join("");

// Compute deterministic 10-char SHA-256 build hash across all versioned frontend/WASM/shader assets.
function computeBuildVersion() {
  const hash = crypto.createHash("sha256");
  const candidates = [
    ["app.wasm", wasmPath],
    ["app.wasm.mjs", loaderPath],
    ["site_boot.mjs", path.join(websiteDir, "site_boot.mjs")],
    ["spur_gfx_stage.mjs", path.join(websiteDir, "spur_gfx_stage.mjs")],
    ["spur-ui-web/apollo.css", path.join(runtimeDir, "apollo.css")],
    ["spur-ui-web/apollo_theme.css", path.join(runtimeDir, "apollo_theme.css")],
    ["spur-ui-web/app.mjs", path.join(runtimeDir, "app.mjs")],
  ];
  if (shadersDir && fs.existsSync(path.join(shadersDir, "spur_backdrop_frag.wgsl"))) {
    candidates.push(
      ["shaders/spur_backdrop_frag.wgsl", path.join(shadersDir, "spur_backdrop_frag.wgsl")],
      ["shaders/spur_backdrop_frag.glsl", path.join(shadersDir, "spur_backdrop_frag.glsl")],
      ["shaders/spur_backdrop_vert.glsl", path.join(shadersDir, "spur_backdrop_vert.glsl")],
    );
  } else {
    candidates.push(
      ["shaders/spur_backdrop_frag.spur", path.join(websiteDir, "shaders", "spur_backdrop_frag.spur")],
      ["shaders/spur_backdrop_vert.spur", path.join(websiteDir, "shaders", "spur_backdrop_vert.spur")],
    );
  }
  for (const [label, filePath] of candidates) {
    if (!fs.existsSync(filePath)) continue;
    hash.update(label);
    hash.update("\0");
    hash.update(fs.readFileSync(filePath));
    hash.update("\0");
  }
  return hash.digest("hex").slice(0, 10);
}

const BUILD_V = computeBuildVersion();

const headHtml = [
  `<script>window.__SPUR_BUILD_V="${BUILD_V}";</script>`,
  prePaintScript,
  siteShellCss,
  '<link rel="preload" href="./assets/spur-lockup-dark.svg" as="image">',
  '<link rel="preload" href="./assets/spur-lockup-light.svg" as="image">',
  `<link rel="modulepreload" href="./site_boot.mjs?v=${BUILD_V}">`,
  `<link rel="modulepreload" href="./spur_gfx_stage.mjs?v=${BUILD_V}">`,
].join("\n");

const assets = [
  { dest: "site_boot.mjs", src: path.join(websiteDir, "site_boot.mjs") },
  { dest: "spur_gfx_stage.mjs", src: path.join(websiteDir, "spur_gfx_stage.mjs") },
  { dest: "assets", src: path.join(websiteDir, "assets") },
  { dest: "install.sh", src: path.join(websiteDir, "install.sh") },
  { dest: "install.ps1", src: path.join(websiteDir, "install.ps1") },
  { dest: "tokens.css", src: path.join(websiteDir, "tokens.css") },
  { dest: "styles.css", src: path.join(websiteDir, "styles.css") },
];

const staged = stageWebDist({
  outDir: distDir,
  title: rootSsr.title || "Spur: Fast as C. Compiles faster than Go. Safer than Rust.",
  base: "/",
  description:
    "Write once, run natively everywhere. The more you prove, the faster and smaller your binaries get.",
  favicon: "assets/favicon.svg",
  wasmPath,
  loaderPath,
  runtimeDir,
  preset: "apollo",
  themeColor: "#0e131a",
  prerenderHtml: rootSsr.html,
  prerenderCss: rootSsr.css,
  headHtml,
  assets,
  appEntries: ["website::app::spurAppInit", "website::app::spurAppEvent"],
  bundle: true,
  hashAssets: true,
});

const assetMap = staged.assetMap || {};
for (const key of ["spur-ui.min.css", "spur-ui.min.mjs", "app.wasm", "app.wasm.mjs"]) {
  assert.ok(
    typeof assetMap[key] === "string" && assetMap[key].length > 0,
    `Missing fingerprinted ${key} in staged assetMap`,
  );
}

// 4. Inject fingerprinted app.wasm preload in <head>, #spur-gfx-root before #app, and replace default inline boot <script> with single ./site_boot.mjs?v=BUILD_V module.
const inlineBootRe = /<script type="module">\s*import \{ mountSpurApp \} from "\.\/spur-ui-web\/[^"]+";[\s\S]*?<\/script>/;
const singleBootTag = `<script type="module" src="./site_boot.mjs?v=${BUILD_V}"></script>`;
const appDivRe = /<div id="app"(?=[\s>])/;
const gfxRootTag = '<div id="spur-gfx-root" aria-hidden="true"></div>\n';
const loaderPreloadTag = `<link rel="modulepreload" href="${assetMap["app.wasm.mjs"]}">`;
const wasmPreloadTag = `<link rel="preload" as="fetch" href="${assetMap["app.wasm"]}" crossorigin>`;

for (const htmlFile of ["index.html", "404.html"]) {
  const filePath = path.join(distDir, htmlFile);
  const before = fs.readFileSync(filePath, "utf8");
  assert.ok(inlineBootRe.test(before), `Expected default inline boot script in ${htmlFile}`);
  assert.ok(appDivRe.test(before), `Expected <div id="app"> in ${htmlFile}`);
  assert.ok(before.includes(loaderPreloadTag), `Expected loader modulepreload in ${htmlFile}`);
  const withWasmPreload = before.replace(loaderPreloadTag, `${loaderPreloadTag}\n${wasmPreloadTag}`);
  const withGfxRoot = withWasmPreload.replace(appDivRe, `${gfxRootTag}<div id="app"`);
  const after = withGfxRoot.replace(inlineBootRe, singleBootTag);
  assert.ok(!after.includes("mountSpurApp({"), `Inline mountSpurApp still present in ${htmlFile}`);
  assert.ok(!after.includes("\u2014"), `Unexpected em dash in ${htmlFile}`);
  assert.ok(after.includes(`<script>window.__SPUR_BUILD_V="${BUILD_V}";</script>`), `Missing __SPUR_BUILD_V in ${htmlFile}`);
  assert.ok(after.includes("window.__SPUR_ASSETS__="), `Missing window.__SPUR_ASSETS__ in ${htmlFile}`);
  assert.ok(after.includes(`href="${assetMap["spur-ui.min.css"]}"`), `Missing fingerprinted CSS link in ${htmlFile}`);
  assert.ok(after.includes(`href="${assetMap["spur-ui.min.mjs"]}"`), `Missing fingerprinted JS modulepreload in ${htmlFile}`);
  assert.ok(after.includes(`href="${assetMap["app.wasm.mjs"]}"`), `Missing fingerprinted loader modulepreload in ${htmlFile}`);
  assert.ok(after.includes(wasmPreloadTag), `Missing fingerprinted app.wasm preload link in ${htmlFile}`);
  assert.ok(!after.includes("spur_backdrop_frag.wgsl"), `Unexpected unconditional WGSL preload link in ${htmlFile}`);
  assert.ok(after.includes('<div id="spur-gfx-root" aria-hidden="true"></div>\n<div id="app"'), `Missing #spur-gfx-root before #app in ${htmlFile}`);
  assert.ok(after.includes('href="./assets/spur-lockup-dark.svg" as="image"'), `Missing dark lockup preload link in ${htmlFile}`);
  assert.ok(after.includes('href="./assets/spur-lockup-light.svg" as="image"'), `Missing light lockup preload link in ${htmlFile}`);
  const bootCount = after.split(singleBootTag).length - 1;
  assert.equal(bootCount, 1, `Expected exactly 1 site_boot.mjs tag in ${htmlFile}, got ${bootCount}`);
  fs.writeFileSync(filePath, after, "utf8");
}

// 5. Verify Apollo 5-color syntax CSS is present in the bundled runtime stylesheet.
const bundledCssPath = path.join(distDir, assetMap["spur-ui.min.css"].replace(/^\.\//, ""));
const themeCss = fs.readFileSync(bundledCssPath, "utf8");
assert.ok(themeCss.includes("--spur-code-accent"), "Bundled Apollo CSS missing --spur-code-accent");
assert.ok(themeCss.includes("--spur-code-teal"), "Bundled Apollo CSS missing --spur-code-teal");

const jsStats = staged.bundleStats?.js;
const cssStats = staged.bundleStats?.css;
console.log(
  `    SSR + RC audit OK: buildV=${BUILD_V}, spur_live_blocks() === ${lifecycle.liveBlocks}n (${lifecycle.transitionsRun} transitions), ` +
    `ssrHtml=${rootSsr.html.length} chars, ssrCss=${rootSsr.css.length} chars`,
);
if (jsStats && cssStats) {
  console.log(
    `    bundled runtime: ${assetMap["spur-ui.min.mjs"]} (${jsStats.rawBytes} B raw / ${jsStats.gzipBytes} B gz, ${jsStats.moduleCount} mods), ` +
      `${assetMap["spur-ui.min.css"]} (${cssStats.rawBytes} B raw / ${cssStats.gzipBytes} B gz, ${cssStats.sourceCount} files)`,
  );
}
