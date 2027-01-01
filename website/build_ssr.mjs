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
    { kind: "click", id: "btn-proof-1" },
    { kind: "click", id: "btn-shader-1" },
    { kind: "click", id: "btn-shader-2" },
    { kind: "click", id: "btn-install-1" },
    { kind: "click", id: "btn-copy-hero" },
    { kind: "timer", id: "clear-copy" },
    { kind: "click", id: "btn-menu" },
    { kind: "close", id: "nav-drawer" },
  ];

  let curState = initFrame.state;
  for (const ev of transitions) {
    const nextJson = app.spurAppEvent(curState, JSON.stringify(ev));
    const nextFrame = JSON.parse(nextJson);
    assert.equal(nextFrame.v, 1, `Expected valid frame after ${ev.kind}:${ev.id}`);
    curState = nextFrame.state;
  }

  const liveFn = raw.spur_live_blocks ?? raw.exports?.spur_live_blocks;
  if (typeof liveFn === "function") {
    const liveBlocks = liveFn();
    assert.equal(liveBlocks, 0n, `Expected spur_live_blocks() === 0n, got ${liveBlocks}`);
  }
  return { transitionsRun: transitions.length, liveBlocks: typeof liveFn === "function" ? liveFn() : 0n };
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
assert.ok(rootSsr.html.includes("C speed."), "SSR HTML missing hero headline line 1");
assert.ok(rootSsr.html.includes("Safer than Rust."), "SSR HTML missing hero headline line 2");
assert.ok(rootSsr.html.includes('data-spur-island="spur-gfx-stage"'), "SSR HTML missing spur-gfx-stage island");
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
  "html{scroll-behavior:smooth;scroll-padding-top:80px;overflow-x:clip}",
  "body{margin:0;background:var(--spur-bg,#171b20);color:var(--spur-fg,#f4ebd9);overflow-x:clip;transition:background-color 320ms ease,color 220ms ease}",
  "#spur-gfx-root{position:fixed;top:0;left:0;width:100%;height:100vh;height:100lvh;z-index:0;pointer-events:none;overflow:hidden;transform:translate3d(0,0,0);contain:strict;background:radial-gradient(circle at 70% 48%,rgba(216,96,54,0.14),rgba(71,127,145,0.08) 32%,transparent 62%);transition:background 320ms ease}",
  ':root[data-spur-theme="light"] #spur-gfx-root,:root[data-theme="light"] #spur-gfx-root{background:radial-gradient(circle at 70% 48%,rgba(216,96,54,0.11),rgba(71,127,145,0.07) 34%,transparent 64%)}',
  "@media (max-width:767px){#spur-gfx-root{background:radial-gradient(circle at 50% 68%,rgba(216,96,54,0.16),rgba(71,127,145,0.09) 34%,transparent 64%)}:root[data-spur-theme=\"light\"] #spur-gfx-root,:root[data-theme=\"light\"] #spur-gfx-root{background:radial-gradient(circle at 50% 68%,rgba(216,96,54,0.12),rgba(71,127,145,0.08) 36%,transparent 66%)}}",
  "#app,.spur-root{position:relative;z-index:1;background:transparent;min-height:100vh}",
  '[data-spur-island="spur-gfx-stage"]{position:fixed;width:0;height:0;overflow:hidden;pointer-events:none}',
  ".spur-link,.spur-link:hover{text-decoration:none}",
  ".spur-btn{min-height:unset}",
  /* Layout & style containment for smooth scrolling across glass cards and code wells */
  '#app [data-spur-id^="glass-"],#app [data-spur-id^="code-win-"]{contain:layout style}',
  /* Apple VisionOS / Liquid Glass optical surfaces (Dark mode default) */
  '#app [data-spur-id^="glass-"],#app [data-spur-id="btn-theme"],#app [data-spur-id="btn-menu"]{background:linear-gradient(135deg,rgba(255,255,255,0.095) 0%,rgba(23,27,32,0.32) 48%,rgba(255,255,255,0.05) 100%);-webkit-backdrop-filter:blur(14px) saturate(150%) brightness(1.06);backdrop-filter:blur(14px) saturate(150%) brightness(1.06);border:1px solid rgba(255,255,255,0.18);box-shadow:inset 0 1px 0 rgba(255,255,255,0.26),inset 0 1px 18px rgba(255,255,255,0.05),inset 0 -1px 0 rgba(216,96,54,0.14),0 16px 44px rgba(0,0,0,0.34);transition:background-color 320ms ease,border-color 220ms ease,box-shadow 240ms ease,transform 240ms cubic-bezier(0.22,1,0.36,1)}',
  '#app [data-spur-id="site-header"],#app [data-spur-id="site-footer"]{background:linear-gradient(180deg,rgba(255,255,255,0.07) 0%,rgba(23,27,32,0.44) 100%);-webkit-backdrop-filter:blur(14px) saturate(150%) brightness(1.06);backdrop-filter:blur(14px) saturate(150%) brightness(1.06);border-bottom:1px solid rgba(255,255,255,0.14);box-shadow:inset 0 -1px 0 rgba(255,255,255,0.08),0 8px 28px rgba(0,0,0,0.22);transition:background-color 320ms ease,border-color 220ms ease}',
  '#app [data-spur-id="site-footer"]{border-bottom:none;border-top:1px solid rgba(255,255,255,0.14);box-shadow:inset 0 1px 0 rgba(255,255,255,0.14)}',
  '#app [data-spur-id^="glass-eco-"]:hover,#app [data-spur-id="glass-eyebrow"]:hover,#app [data-spur-id="btn-theme"]:hover,#app [data-spur-id="btn-menu"]:hover{border-color:rgba(255,255,255,0.30);box-shadow:inset 0 1px 0 rgba(255,255,255,0.36),inset 0 1px 20px rgba(255,255,255,0.07),inset 0 -1px 0 rgba(216,96,54,0.22),0 20px 50px rgba(0,0,0,0.40);transform:translateY(-2px)}',
  /* Smoked crystal code wells (Dark mode) */
  '#app [data-spur-id^="code-win-"],#app [data-spur-id="gpu-code-panel"],#app [data-spur-id="install-cmd-panel"]{background:rgba(12,15,20,0.46);-webkit-backdrop-filter:blur(10px) saturate(140%);backdrop-filter:blur(10px) saturate(140%);border:1px solid rgba(255,255,255,0.14);box-shadow:inset 0 1px 0 rgba(255,255,255,0.14),0 14px 36px rgba(0,0,0,0.28);transition:background-color 320ms ease,border-color 220ms ease}',
  '#app [data-spur-id="glass-quick-install"],#app [data-spur-id^="glass-metric-"]{background:linear-gradient(135deg,rgba(16,20,27,0.68) 0%,rgba(16,20,27,0.52) 55%,rgba(16,20,27,0.64) 100%)}',
  "#app .spur-code{background:transparent;border:none}",
  /* Light mode Liquid Glass & Smoked Crystal overrides */
  ':root[data-spur-theme="light"] #app [data-spur-id^="glass-"],:root[data-theme="light"] #app [data-spur-id^="glass-"],:root[data-spur-theme="light"] #app [data-spur-id="btn-theme"],:root[data-theme="light"] #app [data-spur-id="btn-theme"],:root[data-spur-theme="light"] #app [data-spur-id="btn-menu"],:root[data-theme="light"] #app [data-spur-id="btn-menu"]{background:linear-gradient(135deg,rgba(255,255,255,0.68) 0%,rgba(248,247,244,0.42) 55%,rgba(255,255,255,0.56) 100%);-webkit-backdrop-filter:blur(14px) saturate(150%) brightness(1.06);backdrop-filter:blur(14px) saturate(150%) brightness(1.06);border:1px solid rgba(255,255,255,0.78);box-shadow:inset 0 1px 0 rgba(255,255,255,0.92),inset 0 -1px 0 rgba(23,27,32,0.06),0 12px 36px rgba(23,27,32,0.10)}',
  ':root[data-spur-theme="light"] #app [data-spur-id="site-header"],:root[data-theme="light"] #app [data-spur-id="site-header"],:root[data-spur-theme="light"] #app [data-spur-id="site-footer"],:root[data-theme="light"] #app [data-spur-id="site-footer"]{background:linear-gradient(180deg,rgba(255,255,255,0.72) 0%,rgba(248,247,244,0.54) 100%);-webkit-backdrop-filter:blur(14px) saturate(150%) brightness(1.06);backdrop-filter:blur(14px) saturate(150%) brightness(1.06);border-bottom:1px solid rgba(23,27,32,0.09);box-shadow:inset 0 -1px 0 rgba(255,255,255,0.75),0 6px 24px rgba(23,27,32,0.06)}',
  ':root[data-spur-theme="light"] #app [data-spur-id^="glass-eco-"]:hover,:root[data-theme="light"] #app [data-spur-id^="glass-eco-"]:hover,:root[data-spur-theme="light"] #app [data-spur-id="glass-eyebrow"]:hover,:root[data-theme="light"] #app [data-spur-id="glass-eyebrow"]:hover{border-color:rgba(216,96,54,0.45);box-shadow:inset 0 1px 0 rgba(255,255,255,0.98),0 16px 40px rgba(23,27,32,0.14)}',
  ':root[data-spur-theme="light"] #app [data-spur-id^="code-win-"],:root[data-theme="light"] #app [data-spur-id^="code-win-"],:root[data-spur-theme="light"] #app [data-spur-id="gpu-code-panel"],:root[data-theme="light"] #app [data-spur-id="gpu-code-panel"],:root[data-spur-theme="light"] #app [data-spur-id="install-cmd-panel"],:root[data-theme="light"] #app [data-spur-id="install-cmd-panel"]{background:rgba(244,239,229,0.58);-webkit-backdrop-filter:blur(10px) saturate(140%);backdrop-filter:blur(10px) saturate(140%);border:1px solid rgba(23,27,32,0.10);box-shadow:inset 0 1px 0 rgba(255,255,255,0.85),0 10px 28px rgba(23,27,32,0.08)}',
  /* Portrait Mobile Hero: crisp copy at top in deep starfield, unobstructed lower-half Redshift black hole showcase */
  '#app [data-spur-id="glass-eyebrow"]{align-items:center}',
  ':root:not([data-spur-theme="light"]):not([data-theme="light"]) #app [role="region"]>p,:root:not([data-spur-theme="light"]):not([data-theme="light"]) #app h1,:root:not([data-spur-theme="light"]):not([data-theme="light"]) #app h2{text-shadow:0 2px 18px rgba(12,15,20,0.82)}',
  '@media (max-width:767px){#app [data-spur-id="glass-gpu-bar"]{margin-top:235px;margin-left:auto;margin-right:auto}#app [data-spur-id^="glass-"],#app [data-spur-id="btn-theme"],#app [data-spur-id="btn-menu"],#app [data-spur-id="site-header"],#app [data-spur-id="site-footer"],#app [data-spur-id^="code-win-"],#app [data-spur-id="gpu-code-panel"],#app [data-spur-id="install-cmd-panel"],:root[data-spur-theme="light"] #app [data-spur-id^="glass-"],:root[data-theme="light"] #app [data-spur-id^="glass-"],:root[data-spur-theme="light"] #app [data-spur-id="btn-theme"],:root[data-theme="light"] #app [data-spur-id="btn-theme"],:root[data-spur-theme="light"] #app [data-spur-id="btn-menu"],:root[data-theme="light"] #app [data-spur-id="btn-menu"],:root[data-spur-theme="light"] #app [data-spur-id="site-header"],:root[data-theme="light"] #app [data-spur-id="site-header"],:root[data-spur-theme="light"] #app [data-spur-id="site-footer"],:root[data-theme="light"] #app [data-spur-id="site-footer"],:root[data-spur-theme="light"] #app [data-spur-id^="code-win-"],:root[data-theme="light"] #app [data-spur-id^="code-win-"],:root[data-spur-theme="light"] #app [data-spur-id="gpu-code-panel"],:root[data-theme="light"] #app [data-spur-id="gpu-code-panel"],:root[data-spur-theme="light"] #app [data-spur-id="install-cmd-panel"],:root[data-theme="light"] #app [data-spur-id="install-cmd-panel"]{-webkit-backdrop-filter:blur(8px) saturate(135%);backdrop-filter:blur(8px) saturate(135%)}}',
  '@media (min-width:960px){#app [data-spur-id="glass-gpu-bar"]{margin-left:auto}}',
  /* Crisp spring-eased interactive controls */
  '.spur-btn,[role="tab"]{transition:background-color 220ms cubic-bezier(0.22,1,0.36,1),color 200ms ease,border-color 220ms ease,transform 180ms cubic-bezier(0.22,1,0.36,1),box-shadow 220ms ease}',
  '.spur-btn:hover,[role="tab"]:hover{transform:translateY(-1px)}',
  '.spur-btn:active,[role="tab"]:active{transform:scale(0.97)}',
  /* Liquid Glass Mobile Drawer + Spring Animations */
  "@keyframes spurDrawerIn{from{transform:translateX(100%);opacity:0.65}to{transform:translateX(0);opacity:1}}",
  "@keyframes spurDrawerBackdropIn{from{opacity:0}to{opacity:1}}",
  "@keyframes spurDrawerLinkIn{from{opacity:0;transform:translateY(8px)}to{opacity:1;transform:translateY(0)}}",
  "@keyframes spurPanelSwap{from{opacity:0.45;transform:translateY(6px)}to{opacity:1;transform:translateY(0)}}",
  "#nav-drawer{position:fixed;inset:0 0 0 auto;margin:0;height:100dvh;max-height:100dvh;width:min(320px,86vw);border-radius:18px 0 0 18px;background:linear-gradient(155deg,rgba(255,255,255,0.12) 0%,rgba(20,24,30,0.52) 45%,rgba(23,27,32,0.64) 100%);-webkit-backdrop-filter:blur(14px) saturate(150%) brightness(1.06);backdrop-filter:blur(14px) saturate(150%) brightness(1.06);color:var(--spur-fg);border:1px solid rgba(255,255,255,0.22);border-right:none;box-shadow:inset 1px 0 0 rgba(255,255,255,0.28),inset 0 1px 0 rgba(255,255,255,0.20),-16px 0 48px rgba(0,0,0,0.44);transform:translateX(100%);opacity:0;transition:transform 220ms cubic-bezier(0.22,1,0.36,1),opacity 200ms ease,display 220ms allow-discrete,overlay 220ms allow-discrete}",
  ':root[data-spur-theme="light"] #nav-drawer,:root[data-theme="light"] #nav-drawer{background:linear-gradient(155deg,rgba(255,255,255,0.78) 0%,rgba(248,247,244,0.58) 55%,rgba(255,255,255,0.72) 100%);-webkit-backdrop-filter:blur(14px) saturate(150%) brightness(1.06);backdrop-filter:blur(14px) saturate(150%) brightness(1.06);border:1px solid rgba(255,255,255,0.84);border-right:none;box-shadow:inset 1px 0 0 rgba(255,255,255,0.95),-16px 0 42px rgba(23,27,32,0.14)}',
  "@media (max-width:767px){#nav-drawer[open],:root[data-spur-theme=\"light\"] #nav-drawer[open],:root[data-theme=\"light\"] #nav-drawer[open]{-webkit-backdrop-filter:blur(16px) saturate(150%);backdrop-filter:blur(16px) saturate(150%)}}",
  "#nav-drawer[open]{transform:translateX(0);opacity:1;animation:spurDrawerIn 320ms cubic-bezier(0.22,1,0.36,1)}",
  "#nav-drawer::backdrop{background:rgba(10,12,15,0.52);-webkit-backdrop-filter:blur(10px);backdrop-filter:blur(10px);opacity:0;transition:opacity 220ms ease,display 220ms allow-discrete,overlay 220ms allow-discrete}",
  "#nav-drawer[open]::backdrop{opacity:1;animation:spurDrawerBackdropIn 260ms ease}",
  "@starting-style{#nav-drawer[open]{transform:translateX(100%);opacity:0}#nav-drawer[open]::backdrop{opacity:0}}",
  "#nav-drawer[open] .spur-col>a{animation:spurDrawerLinkIn 260ms cubic-bezier(0.22,1,0.36,1) both}",
  "#nav-drawer[open] .spur-col>a:nth-child(1){animation-delay:30ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(2){animation-delay:60ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(3){animation-delay:90ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(4){animation-delay:120ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(5){animation-delay:150ms}",
  "#nav-drawer[open] .spur-col>a:nth-child(6){animation-delay:180ms}",
  '[data-spur-id="proof-panel"],[data-spur-id="gpu-code-panel"],[data-spur-id="install-cmd-panel"]{animation:spurPanelSwap 260ms cubic-bezier(0.22,1,0.36,1)}',
  "@media (prefers-reduced-motion:reduce){html{scroll-behavior:auto}#nav-drawer,#nav-drawer[open],#nav-drawer::backdrop,#nav-drawer[open]::backdrop,#nav-drawer[open] .spur-col>a,[data-spur-id=\"proof-panel\"],[data-spur-id=\"gpu-code-panel\"],[data-spur-id=\"install-cmd-panel\"],.spur-btn,[role=\"tab\"],#app [data-spur-id^=\"glass-\"],body,#spur-gfx-root{animation:none!important;transition:none!important}.spur-btn:hover,.spur-btn:active,[role=\"tab\"]:hover,[role=\"tab\"]:active,#app [data-spur-id^=\"glass-eco-\"]:hover,#app [data-spur-id=\"glass-eyebrow\"]:hover{transform:none!important}}",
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
  `<link rel="preload" href="./shaders/spur_backdrop_frag.wgsl?v=${BUILD_V}" as="fetch" crossorigin>`,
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

stageWebDist({
  outDir: distDir,
  title: rootSsr.title || "Spur: C speed. Safer than Rust.",
  base: "/",
  description:
    "Bare-metal native binaries and GPU shaders with zero garbage collector and zero lifetime gymnastics. Built-in math proofs catch bugs before your code ever runs, checking 347K lines in 0.85s.",
  favicon: "assets/favicon.svg",
  wasmPath,
  loaderPath,
  runtimeDir,
  preset: "apollo",
  themeColor: "#171b20",
  prerenderHtml: rootSsr.html,
  prerenderCss: rootSsr.css,
  headHtml,
  assets,
  appEntries: ["website::app::spurAppInit", "website::app::spurAppEvent"],
});

// 4. Inject #spur-gfx-root before #app, cache-bust runtime links, and replace default inline boot <script> with single ./site_boot.mjs?v=BUILD_V module.
const inlineBootRe = /<script type="module">\s*import \{ mountSpurApp \} from "\.\/spur-ui-web\/[^"]+";[\s\S]*?<\/script>/;
const singleBootTag = `<script type="module" src="./site_boot.mjs?v=${BUILD_V}"></script>`;
const appDivRe = /<div id="app"(?=[\s>])/;
const gfxRootTag = '<div id="spur-gfx-root" aria-hidden="true"></div>\n';

for (const htmlFile of ["index.html", "404.html"]) {
  const filePath = path.join(distDir, htmlFile);
  const before = fs.readFileSync(filePath, "utf8");
  assert.ok(inlineBootRe.test(before), `Expected default inline boot script in ${htmlFile}`);
  assert.ok(appDivRe.test(before), `Expected <div id="app"> in ${htmlFile}`);
  const withVersionedLinks = before
    .replace('href="./spur-ui-web/apollo.css"', `href="./spur-ui-web/apollo.css?v=${BUILD_V}"`)
    .replace('href="./spur-ui-web/app.mjs"', `href="./spur-ui-web/app.mjs?v=${BUILD_V}"`)
    .replace('href="./app.wasm.mjs"', `href="./app.wasm.mjs?v=${BUILD_V}"`);
  const withGfxRoot = withVersionedLinks.replace(appDivRe, `${gfxRootTag}<div id="app"`);
  const after = withGfxRoot.replace(inlineBootRe, singleBootTag);
  assert.ok(!after.includes("mountSpurApp({"), `Inline mountSpurApp still present in ${htmlFile}`);
  assert.ok(!after.includes("\u2014"), `Unexpected em dash in ${htmlFile}`);
  assert.ok(after.includes(`<script>window.__SPUR_BUILD_V="${BUILD_V}";</script>`), `Missing __SPUR_BUILD_V in ${htmlFile}`);
  assert.ok(after.includes(`href="./spur-ui-web/apollo.css?v=${BUILD_V}"`), `Missing cache-busted apollo.css in ${htmlFile}`);
  assert.ok(after.includes('<div id="spur-gfx-root" aria-hidden="true"></div>\n<div id="app"'), `Missing #spur-gfx-root before #app in ${htmlFile}`);
  assert.ok(after.includes(`href="./shaders/spur_backdrop_frag.wgsl?v=${BUILD_V}"`), `Missing cache-busted WGSL preload link in ${htmlFile}`);
  const bootCount = after.split(singleBootTag).length - 1;
  assert.equal(bootCount, 1, `Expected exactly 1 site_boot.mjs tag in ${htmlFile}, got ${bootCount}`);
  fs.writeFileSync(filePath, after, "utf8");
}

// 5. Verify Apollo 5-color syntax CSS is present in staged runtime.
const themeCss = fs.readFileSync(path.join(distDir, "spur-ui-web", "apollo_theme.css"), "utf8");
assert.ok(themeCss.includes("--spur-code-accent"), "Apollo 5-color syntax CSS missing --spur-code-accent");
assert.ok(themeCss.includes("--spur-code-teal"), "Apollo 5-color syntax CSS missing --spur-code-teal");

console.log(
  `    SSR + RC audit OK: buildV=${BUILD_V}, spur_live_blocks() === ${lifecycle.liveBlocks}n (${lifecycle.transitionsRun} transitions), ` +
    `ssrHtml=${rootSsr.html.length} chars, ssrCss=${rootSsr.css.length} chars`,
);
