// Single-mount parallel browser boot for spur-lang.org.
// Boots the persistent #spur-gfx-root 3D GPU stage IMMEDIATELY in parallel with app.wasm,
// wires the zero-DOM "spur-gfx-stage" controller bridge, and mounts the zero-WASM 60 FPS
// "spur-gfx-controls" live shader uniform instrument.

const BUILD_V = typeof window !== "undefined" && window.__SPUR_BUILD_V ? String(window.__SPUR_BUILD_V) : "";
const V = BUILD_V ? "?v=" + encodeURIComponent(BUILD_V) : "";

const THEME_META_COLOR = Object.freeze({ dark: "#0e131a", light: "#f8f6f0" });
const BACKEND_DISPLAY = Object.freeze({ webgpu: "WebGPU", webgl2: "WebGL2" });

const UNIFORM_DEFAULTS = Object.freeze({
  lensing: 0.385,
  doppler: 0.73,
  exposure: 1.0,
});

const SLIDER_SPECS = Object.freeze([
  Object.freeze({
    key: "lensing",
    id: "gpu-slider-lensing",
    label: "Lensing",
    token: "lensStrength",
    min: 0.05,
    max: 0.75,
    step: 0.005,
    defaultValue: UNIFORM_DEFAULTS.lensing,
    format: (v) => v.toFixed(3),
  }),
  Object.freeze({
    key: "doppler",
    id: "gpu-slider-doppler",
    label: "Doppler",
    token: "doppler",
    min: -0.9,
    max: 0.9,
    step: 0.01,
    defaultValue: UNIFORM_DEFAULTS.doppler,
    format: (v) => (v >= 0 ? "+" : "") + v.toFixed(3),
  }),
  Object.freeze({
    key: "exposure",
    id: "gpu-slider-exposure",
    label: "Exposure",
    token: "exposure",
    min: 0.35,
    max: 2.0,
    step: 0.01,
    defaultValue: UNIFORM_DEFAULTS.exposure,
    format: (v) => v.toFixed(2),
  }),
]);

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
let latestChapterDetail = null;
let activeUniformToken = "";

function applyBackendBadge(appRoot) {
  const key = (detectedBackendLabel || document.documentElement.dataset.spurGfxBackend || "").toLowerCase();
  const label = BACKEND_DISPLAY[key] || (key ? key.toUpperCase() : "");
  if (!label) return;
  const el = appRoot?.querySelector('[data-spur-id="gpu-backend-label"]');
  if (el && el.textContent !== label) {
    el.textContent = label;
  }
}

function applyChapterStatusBadge(appRoot) {
  if (!latestChapterDetail || !appRoot) return;
  const scene = String(latestChapterDetail.activeScene || "Accretion");
  const prefix = latestChapterDetail.autoMode ? "Auto" : "Locked";
  const text = `${prefix} · ${scene}`;
  const nodes = appRoot.querySelectorAll('[data-spur-id="gpu-scene-status"], [data-spur-id="gpu-scene-status-card"]');
  for (const el of nodes) {
    if (el.textContent !== text) el.textContent = text;
  }
}

function highlightUniformLine(token) {
  activeUniformToken = token || "";
  const panel = document.querySelector('[data-spur-id="gpu-code-panel"]');
  if (!panel) return;
  const codeEl = panel.querySelector(".spur-code");
  if (!codeEl) return;

  if (!activeUniformToken) {
    panel.removeAttribute("data-active-uniform");
    codeEl.style.setProperty("--spur-hl-on", "0");
    return;
  }

  const fullText = codeEl.textContent || "";
  const lines = fullText.split("\n");
  let matchLineIdx = -1;
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (line.includes(activeUniformToken) && !line.trimStart().startsWith("--") && !line.trimStart().startsWith("//")) {
      matchLineIdx = i;
      break;
    }
  }
  if (matchLineIdx < 0) {
    matchLineIdx = lines.findIndex((line) => line.includes(activeUniformToken));
  }
  if (matchLineIdx < 0) {
    panel.removeAttribute("data-active-uniform");
    codeEl.style.setProperty("--spur-hl-on", "0");
    return;
  }

  const cs = getComputedStyle(codeEl);
  const padTop = Number.parseFloat(cs.paddingTop) || 14;
  const fontSize = Number.parseFloat(cs.fontSize) || 13;
  let lineHeight = Number.parseFloat(cs.lineHeight);
  if (!Number.isFinite(lineHeight) || lineHeight <= 0) {
    lineHeight = fontSize * 1.55;
  }

  let topPx = padTop + matchLineIdx * lineHeight;
  let heightPx = lineHeight;

  // Measure pixel-exact line rect with Range when text node is visible.
  const lineStartOffset = lines.slice(0, matchLineIdx).reduce((acc, s) => acc + s.length + 1, 0);
  const tokenPos = lines[matchLineIdx].indexOf(activeUniformToken);
  const targetOffset = lineStartOffset + Math.max(0, tokenPos);
  const walker = document.createTreeWalker(codeEl, NodeFilter.SHOW_TEXT);
  let seen = 0;
  let node = walker.nextNode();
  while (node) {
    const len = node.nodeValue ? node.nodeValue.length : 0;
    if (seen + len > targetOffset) {
      try {
        const range = document.createRange();
        const startInNode = Math.max(0, targetOffset - seen);
        const endInNode = Math.min(len, startInNode + Math.max(1, activeUniformToken.length));
        range.setStart(node, startInNode);
        range.setEnd(node, endInNode);
        const rRect = range.getBoundingClientRect();
        const cRect = codeEl.getBoundingClientRect();
        if (rRect.height > 0 && cRect.height > 0) {
          topPx = rRect.top - cRect.top + codeEl.scrollTop - 2;
          heightPx = Math.max(lineHeight, rRect.height + 4);
        }
      } catch {
        // Fallback to computed line-height geometry.
      }
      break;
    }
    seen += len;
    node = walker.nextNode();
  }

  panel.setAttribute("data-active-uniform", activeUniformToken);
  codeEl.style.setProperty("--spur-hl-top", `${Math.max(0, Math.round(topPx))}px`);
  codeEl.style.setProperty("--spur-hl-h", `${Math.round(heightPx)}px`);
  codeEl.style.setProperty("--spur-hl-on", "1");

  const viewTop = codeEl.scrollTop;
  const viewBottom = viewTop + codeEl.clientHeight;
  if (codeEl.clientHeight > 0 && (topPx < viewTop || topPx + heightPx > viewBottom)) {
    codeEl.scrollTop = Math.max(0, topPx - codeEl.clientHeight * 0.35);
  }
}

// Register early so we never miss GPU lifecycle events even when GPU boots faster than app.wasm.
window.addEventListener("spur-gfx-ready", (ev) => {
  detectedBackendLabel = String(ev?.detail?.backend ?? "").toLowerCase();
  applyBackendBadge(document.querySelector("#app"));
});

window.addEventListener("spur-gfx-chapter", (ev) => {
  const detail = ev?.detail;
  if (!detail || typeof detail !== "object") return;
  latestChapterDetail = {
    chapter: detail.chapter,
    autoMode: Boolean(detail.autoMode),
    activeScene: String(detail.activeScene || "Accretion"),
  };
  applyChapterStatusBadge(document.querySelector("#app"));
});

// 1. Boot the persistent 3D GPU backdrop IMMEDIATELY at top-level (parallel with app.wasm).
initThemeObserver();
const initialTheme = readCurrentTheme();
const gfxRoot = document.getElementById("spur-gfx-root");
let bgStage = null;
let pendingStageNode = null;
let pendingLiveUniforms = null;

if (gfxRoot) {
  import("./spur_gfx_stage.mjs" + V)
    .then(({ mountSpurGfxStage }) =>
      mountSpurGfxStage(gfxRoot, {
        chunk: JSON.stringify({ theme: initialTheme, mode: "auto" }),
        buildVersion: BUILD_V,
      }),
    )
    .then((stage) => {
      bgStage = stage;
      if (typeof window !== "undefined") window.__SPUR_GFX_STAGE__ = stage;
      if (pendingStageNode !== null) {
        stage.update?.(pendingStageNode);
        pendingStageNode = null;
      }
      if (pendingLiveUniforms !== null) {
        stage.setLiveUniforms?.(pendingLiveUniforms);
        pendingLiveUniforms = null;
      }
      const appRoot = document.querySelector("#app");
      applyBackendBadge(appRoot);
      applyChapterStatusBadge(appRoot);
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

// Zero-WASM 60 FPS Live Uniform Instrument mounted into [data-spur-island="spur-gfx-controls"].
function mountGfxControlsIsland(el) {
  const state = {
    lensing: UNIFORM_DEFAULTS.lensing,
    doppler: UNIFORM_DEFAULTS.doppler,
    exposure: UNIFORM_DEFAULTS.exposure,
  };

  const panel = document.createElement("div");
  panel.className = "spur-gfx-controls-panel";
  panel.setAttribute("role", "group");
  panel.setAttribute("aria-label", "Live GPU shader uniform controls");

  const head = document.createElement("div");
  head.className = "spur-gfx-controls-head";

  const titleWrap = document.createElement("div");
  titleWrap.className = "spur-gfx-controls-title-wrap";
  const titleEl = document.createElement("span");
  titleEl.className = "spur-gfx-controls-title";
  titleEl.textContent = "Live Uniform Instrument";
  const subEl = document.createElement("span");
  subEl.className = "spur-gfx-controls-sub";
  subEl.textContent = "Zero WASM calls · 60 FPS";
  titleWrap.appendChild(titleEl);
  titleWrap.appendChild(subEl);

  const resetBtn = document.createElement("button");
  resetBtn.type = "button";
  resetBtn.className = "spur-gfx-reset-btn";
  resetBtn.setAttribute("data-spur-id", "btn-gpu-reset");
  resetBtn.textContent = "Reset";

  head.appendChild(titleWrap);
  head.appendChild(resetBtn);

  const grid = document.createElement("div");
  grid.className = "spur-gfx-sliders-grid";

  const controls = new Map();

  function pushLiveUniforms() {
    const payload = {
      lensing: state.lensing,
      doppler: state.doppler,
      exposure: state.exposure,
    };
    if (bgStage?.setLiveUniforms) {
      bgStage.setLiveUniforms(payload);
    } else {
      pendingLiveUniforms = payload;
    }
  }

  for (const spec of SLIDER_SPECS) {
    const item = document.createElement("div");
    item.className = "spur-gfx-slider-item";

    const meta = document.createElement("div");
    meta.className = "spur-gfx-slider-meta";

    const label = document.createElement("label");
    label.className = "spur-gfx-slider-label";
    label.setAttribute("for", spec.id);
    label.textContent = spec.label;

    const sym = document.createElement("span");
    sym.className = "spur-gfx-slider-sym";
    sym.textContent = spec.token;
    label.appendChild(sym);

    const out = document.createElement("output");
    out.className = "spur-gfx-slider-val";
    out.setAttribute("for", spec.id);
    out.setAttribute("data-spur-id", `gpu-val-${spec.key}`);
    out.textContent = spec.format(spec.defaultValue);

    meta.appendChild(label);
    meta.appendChild(out);

    const input = document.createElement("input");
    input.type = "range";
    input.id = spec.id;
    input.className = "spur-gfx-range";
    input.min = String(spec.min);
    input.max = String(spec.max);
    input.step = String(spec.step);
    input.value = String(spec.defaultValue);
    input.setAttribute("aria-label", `${spec.label} (${spec.token})`);
    input.setAttribute("aria-valuetext", spec.format(spec.defaultValue));

    input.addEventListener("input", () => {
      const val = Number.parseFloat(input.value);
      if (!Number.isFinite(val)) return;
      state[spec.key] = val;
      const formatted = spec.format(val);
      out.textContent = formatted;
      input.setAttribute("aria-valuetext", formatted);
      pushLiveUniforms();
      highlightUniformLine(spec.token);
    });

    input.addEventListener("focus", () => {
      highlightUniformLine(spec.token);
    });

    input.addEventListener("pointerdown", () => {
      highlightUniformLine(spec.token);
    });

    item.appendChild(meta);
    item.appendChild(input);
    grid.appendChild(item);
    controls.set(spec.key, { spec, input, out });
  }

  resetBtn.addEventListener("click", () => {
    state.lensing = UNIFORM_DEFAULTS.lensing;
    state.doppler = UNIFORM_DEFAULTS.doppler;
    state.exposure = UNIFORM_DEFAULTS.exposure;
    for (const { spec, input, out } of controls.values()) {
      input.value = String(spec.defaultValue);
      const formatted = spec.format(spec.defaultValue);
      out.textContent = formatted;
      input.setAttribute("aria-valuetext", formatted);
    }
    pendingLiveUniforms = null;
    bgStage?.resetLiveUniforms?.();
    highlightUniformLine("");
  });

  panel.appendChild(head);
  panel.appendChild(grid);
  el.replaceChildren(panel);

  return {
    update() {
      // Uniform slider values remain local for zero-WASM 60 FPS interaction.
    },
    unmount() {
      el.replaceChildren();
    },
  };
}

function initSectionScrollReveal(appRoot) {
  if (!appRoot || typeof IntersectionObserver !== "function") return;
  if (window.matchMedia?.("(prefers-reduced-motion: reduce)")?.matches) return;
  const ids = ["ai", "proof", "gpu", "ecosystem", "install"];
  const vh = window.innerHeight || document.documentElement?.clientHeight || 900;
  const pending = [];
  for (const id of ids) {
    const el = appRoot.querySelector(`[data-spur-id="${id}"]`);
    if (!el) continue;
    const rect = el.getBoundingClientRect();
    // Only tag below-the-fold sections not yet visible so SSR first-paint and mobile top never flash.
    if (rect.top >= vh * 0.96) {
      el.classList.add("spur-reveal-init");
      pending.push(el);
    }
  }
  if (pending.length === 0) return;
  let remaining = pending.length;
  const io = new IntersectionObserver(
    (entries) => {
      for (const entry of entries) {
        if (!entry.isIntersecting) continue;
        const target = entry.target;
        target.classList.remove("spur-reveal-init");
        target.classList.add("spur-reveal-in");
        io.unobserve(target);
        remaining -= 1;
        if (remaining <= 0) io.disconnect();
      }
    },
    { rootMargin: "0px 0px -6% 0px", threshold: 0.01 },
  );
  for (const el of pending) io.observe(el);
}

function initUiDomSync(appRoot) {
  applyBackendBadge(appRoot);
  applyChapterStatusBadge(appRoot);
  if (appRoot && typeof MutationObserver === "function") {
    const syncObserver = new MutationObserver(() => {
      applyBackendBadge(appRoot);
      applyChapterStatusBadge(appRoot);
      if (activeUniformToken) {
        highlightUniformLine(activeUniformToken);
      }
    });
    syncObserver.observe(appRoot, { childList: true, subtree: true, characterData: true });
  }
}

async function boot() {
  const root = document.querySelector("#app");
  if (!root) throw new Error("spur-lang.org: missing #app mount root");
  initUiDomSync(root);

  const assetMap =
    typeof window !== "undefined" &&
    window.__SPUR_ASSETS__ &&
    typeof window.__SPUR_ASSETS__ === "object"
      ? window.__SPUR_ASSETS__
      : null;
  const runtimeJsRel = assetMap?.["spur-ui.min.mjs"] || ("./spur-ui-web/app.mjs" + V);
  const loaderRel = assetMap?.["app.wasm.mjs"] || ("./app.wasm.mjs" + V);
  const wasmRel = assetMap?.["app.wasm"] || ("./app.wasm" + V);
  const wasmUrl = new URL(wasmRel, document.baseURI).href;
  const [{ mountSpurApp }, { instantiateSpur }, resp] = await Promise.all([
    import(runtimeJsRel),
    import(loaderRel),
    fetch(wasmUrl, { credentials: "same-origin" }),
  ]);
  if (!resp.ok) {
    throw new Error(`spur-lang.org: failed to fetch ${wasmRel} (HTTP ${resp.status})`);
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
      "spur-gfx-controls": mountGfxControlsIsland,
    },
    cmdOptions: {
      kvPrefix: "",
    },
  });

  initSectionScrollReveal(root);
}

boot().catch((err) => {
  console.error("[spur-lang.org]", err);
});
