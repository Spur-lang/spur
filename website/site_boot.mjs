// Single-mount browser boot for spur-lang.org.
// Wires spur-ui's WASM app, Apollo theme/meta sync, and the live spur-gfx 3D backdrop island.

import { mountSpurApp } from "./spur-ui-web/app.mjs";
import { instantiateSpur } from "./app.wasm.mjs";
import { mountSpurGfxStage } from "./spur_gfx_stage.mjs";

const THEME_META_COLOR = Object.freeze({ dark: "#171b20", light: "#f8f7f4" });
const BACKEND_DISPLAY = Object.freeze({ webgpu: "WebGPU", webgl2: "WebGL2" });

function syncThemeAttributes() {
  const root = document.documentElement;
  const raw = root.getAttribute("data-spur-theme") || root.dataset.theme || "dark";
  const theme = raw === "light" ? "light" : "dark";
  if (root.dataset.theme !== theme) root.dataset.theme = theme;
  const meta = document.querySelector('meta[name="theme-color"]');
  if (meta) {
    const color = THEME_META_COLOR[theme];
    if (meta.getAttribute("content") !== color) meta.setAttribute("content", color);
  }
  try {
    localStorage.setItem("spur-theme", theme);
  } catch {
    // Ignore storage quota or private-mode restrictions.
  }
}

function initThemeObserver() {
  syncThemeAttributes();
  const observer = new MutationObserver(() => syncThemeAttributes());
  observer.observe(document.documentElement, {
    attributes: true,
    attributeFilter: ["data-spur-theme"],
  });
}

function initBackendBadgeSync(appRoot) {
  let detectedLabel = "";

  const applyLabel = () => {
    if (!detectedLabel) return;
    const el = appRoot?.querySelector('[data-spur-id="gpu-backend-label"]');
    if (el && el.textContent !== detectedLabel) {
      el.textContent = detectedLabel;
    }
  };

  window.addEventListener("spur-gfx-ready", (ev) => {
    const key = String(ev?.detail?.backend ?? "").toLowerCase();
    detectedLabel = BACKEND_DISPLAY[key] || (key ? key.toUpperCase() : "");
    applyLabel();
  });

  if (appRoot && typeof MutationObserver === "function") {
    const badgeObserver = new MutationObserver(() => applyLabel());
    badgeObserver.observe(appRoot, { childList: true, subtree: true, characterData: true });
  }
}

async function boot() {
  initThemeObserver();
  const root = document.querySelector("#app");
  if (!root) throw new Error("spur-lang.org: missing #app mount root");
  initBackendBadgeSync(root);

  const wasmUrl = new URL("./app.wasm", document.baseURI).href;
  const resp = await fetch(wasmUrl, { credentials: "same-origin" });
  if (!resp.ok) {
    throw new Error(`spur-lang.org: failed to fetch app.wasm (HTTP ${resp.status})`);
  }
  const wasmBytes = new Uint8Array(await resp.arrayBuffer());
  const loaded = await instantiateSpur(wasmBytes);

  await mountSpurApp({
    root,
    spur: loaded,
    manifestUrl: new URL("./web-manifest.json", document.baseURI).href,
    islands: {
      "spur-gfx-stage": mountSpurGfxStage,
    },
    cmdOptions: {
      kvPrefix: "",
    },
  });
}

boot().catch((err) => {
  console.error("[spur-lang.org]", err);
});
