// Single-mount parallel browser boot for spur-lang.org.
// Boots the persistent #spur-gfx-root 3D GPU stage IMMEDIATELY in parallel with app.wasm,
// and wires the spur-ui "spur-gfx-stage" island as a lightweight zero-DOM controller bridge.

const BUILD_V = typeof window !== "undefined" && window.__SPUR_BUILD_V ? String(window.__SPUR_BUILD_V) : "";
const V = BUILD_V ? "?v=" + encodeURIComponent(BUILD_V) : "";

const THEME_META_COLOR = Object.freeze({ dark: "#171b20", light: "#f8f7f4" });
const BACKEND_DISPLAY = Object.freeze({ webgpu: "WebGPU", webgl2: "WebGL2" });

function readCurrentTheme() {
  const root = document.documentElement;
  const raw = root.getAttribute("data-spur-theme") || root.dataset.theme || "dark";
  return raw === "light" ? "light" : "dark";
}

function syncThemeAttributes() {
  const root = document.documentElement;
  const theme = readCurrentTheme();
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

let detectedBackendLabel = "";
function applyBackendBadge(appRoot) {
  const key = (detectedBackendLabel || document.documentElement.dataset.spurGfxBackend || "").toLowerCase();
  const label = BACKEND_DISPLAY[key] || (key ? key.toUpperCase() : "");
  if (!label) return;
  const el = appRoot?.querySelector('[data-spur-id="gpu-backend-label"]');
  if (el && el.textContent !== label) {
    el.textContent = label;
  }
}

// Register early so we never miss spur-gfx-ready even when GPU boots faster than app.wasm.
window.addEventListener("spur-gfx-ready", (ev) => {
  detectedBackendLabel = String(ev?.detail?.backend ?? "").toLowerCase();
  applyBackendBadge(document.querySelector("#app"));
});

// 1. Boot the persistent 3D GPU backdrop IMMEDIATELY at top-level (parallel with app.wasm).
initThemeObserver();
const initialTheme = readCurrentTheme();
const gfxRoot = document.getElementById("spur-gfx-root");
let bgStage = null;
let pendingStageNode = null;

if (gfxRoot) {
  import("./spur_gfx_stage.mjs" + V)
    .then(({ mountSpurGfxStage }) =>
      mountSpurGfxStage(gfxRoot, {
        chunk: JSON.stringify({ theme: initialTheme, mode: 0 }),
        buildVersion: BUILD_V,
      }),
    )
    .then((stage) => {
      bgStage = stage;
      if (pendingStageNode !== null) {
        stage.update?.(pendingStageNode);
        pendingStageNode = null;
      }
      applyBackendBadge(document.querySelector("#app"));
    })
    .catch((err) => {
      console.error("[spur-gfx-stage]", err);
    });
}

function parseModeOnly(rawChunk) {
  if (typeof rawChunk !== "string") return null;
  try {
    const parsed = JSON.parse(rawChunk);
    if (parsed && typeof parsed === "object" && parsed.mode !== undefined) {
      return { mode: parsed.mode };
    }
  } catch {
    // Ignore malformed chunk JSON.
  }
  return null;
}

// Zero-DOM controller bridge: forwards state updates to the single persistent bgStage.
function mountGfxStageBridge(_el, ctx) {
  const forward = (payload) => {
    if (!payload) return;
    if (bgStage) bgStage.update?.(payload);
    else pendingStageNode = payload;
  };

  // On initial mount, preserve pre-paint theme until KV load-theme / user toggle settles.
  const modeOnly = parseModeOnly(ctx?.chunk);
  if (modeOnly) forward({ props: modeOnly });

  return {
    update(node) {
      forward(node);
    },
    unmount() {
      // Never tear down the persistent #spur-gfx-root GPU pipeline on hydration/re-render.
    },
  };
}

function initBackendBadgeSync(appRoot) {
  applyBackendBadge(appRoot);
  if (appRoot && typeof MutationObserver === "function") {
    const badgeObserver = new MutationObserver(() => applyBackendBadge(appRoot));
    badgeObserver.observe(appRoot, { childList: true, subtree: true, characterData: true });
  }
}

async function boot() {
  const root = document.querySelector("#app");
  if (!root) throw new Error("spur-lang.org: missing #app mount root");
  initBackendBadgeSync(root);

  const wasmRel = "./app.wasm" + V;
  const wasmUrl = new URL(wasmRel, document.baseURI).href;
  const [{ mountSpurApp }, { instantiateSpur }, resp] = await Promise.all([
    import("./spur-ui-web/app.mjs" + V),
    import("./app.wasm.mjs" + V),
    fetch(wasmUrl, { credentials: "same-origin" }),
  ]);
  if (!resp.ok) {
    throw new Error(`spur-lang.org: failed to fetch app.wasm (HTTP ${resp.status})`);
  }
  const wasmBytes = new Uint8Array(await resp.arrayBuffer());
  const loaded = await instantiateSpur(wasmBytes);

  await mountSpurApp({
    root,
    spur: loaded,
    wasmUrl: wasmRel,
    manifestUrl: new URL("./web-manifest.json" + V, document.baseURI).href,
    islands: {
      "spur-gfx-stage": mountGfxStageBridge,
    },
    cmdOptions: {
      kvPrefix: "",
    },
  });
}

boot().catch((err) => {
  console.error("[spur-lang.org]", err);
});
