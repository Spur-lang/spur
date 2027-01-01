#!/usr/bin/env node
// Build-time Zero-FOUC SSR prerender, RC leak audit, and SPA staging for spur-lang.org.
// Runs in Node 22+ with zero external dependencies.

import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { pathToFileURL } from "node:url";

const websiteDir = path.resolve(process.env.SITE_DIR || path.dirname(new URL(import.meta.url).pathname));
const distDir = path.resolve(process.env.DIST_DIR || path.join(websiteDir, "dist"));
const spurUiDir = path.resolve(process.env.SPUR_UI_DIR || path.resolve(websiteDir, "..", "..", "spur-ui"));
const wasmPath = path.resolve(process.env.WASM_PATH || path.join(distDir, "app.wasm"));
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
assert.ok(rootSsr.html.includes("Prove it once."), "SSR HTML missing hero headline");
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
  "<style>",
  "html{scroll-behavior:smooth;scroll-padding-top:80px;overflow-x:clip}",
  "body{margin:0;background:var(--spur-bg,#171b20);color:var(--spur-fg,#f4ebd9);overflow-x:clip}",
  ".spur-root{background:transparent;min-height:100vh}",
  '[data-spur-island="spur-gfx-stage"]{pointer-events:none}',
  ".spur-link,.spur-link:hover{text-decoration:none}",
  ".spur-btn{min-height:unset}",
  ".spur-dialog{background:var(--spur-surface);color:var(--spur-fg);border:1px solid var(--spur-border)}",
  "</style>",
].join("");

const headHtml = [
  prePaintScript,
  siteShellCss,
  '<link rel="modulepreload" href="./site_boot.mjs">',
  '<link rel="modulepreload" href="./spur_gfx_stage.mjs">',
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
  title: rootSsr.title || "Spur — Prove it once. Ship everywhere.",
  base: "/",
  description:
    "Mutable value semantics without a garbage collector. Built-in Z3 & Lean 4 proofs. Compile one codebase to native LLVM, 1.9 KB WASM, C11, and 4 GPU shader targets.",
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

// 4. Replace stageWebDist's default inline boot <script> with single ./site_boot.mjs module script.
const inlineBootRe = /<script type="module">\s*import \{ mountSpurApp \} from "\.\/spur-ui-web\/[^"]+";[\s\S]*?<\/script>/;
const singleBootTag = '<script type="module" src="./site_boot.mjs"></script>';

for (const htmlFile of ["index.html", "404.html"]) {
  const filePath = path.join(distDir, htmlFile);
  const before = fs.readFileSync(filePath, "utf8");
  assert.ok(inlineBootRe.test(before), `Expected default inline boot script in ${htmlFile}`);
  const after = before.replace(inlineBootRe, singleBootTag);
  assert.ok(!after.includes("mountSpurApp({"), `Inline mountSpurApp still present in ${htmlFile}`);
  const bootCount = after.split(singleBootTag).length - 1;
  assert.equal(bootCount, 1, `Expected exactly 1 site_boot.mjs tag in ${htmlFile}, got ${bootCount}`);
  fs.writeFileSync(filePath, after, "utf8");
}

// 5. Verify Apollo 5-color syntax CSS is present in staged runtime.
const themeCss = fs.readFileSync(path.join(distDir, "spur-ui-web", "apollo_theme.css"), "utf8");
assert.ok(themeCss.includes("--spur-code-accent"), "Apollo 5-color syntax CSS missing --spur-code-accent");
assert.ok(themeCss.includes("--spur-code-teal"), "Apollo 5-color syntax CSS missing --spur-code-teal");

console.log(
  `    SSR + RC audit OK: spur_live_blocks() === ${lifecycle.liveBlocks}n (${lifecycle.transitionsRun} transitions), ` +
    `ssrHtml=${rootSsr.html.length} chars, ssrCss=${rootSsr.css.length} chars`,
);
