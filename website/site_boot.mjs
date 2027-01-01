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
let cachedAppRoot = null;
let cachedBackendEl = null;
let cachedSceneStatusPrimary = null;
let cachedSceneStatusNodes = [];
let lastChapterSig = "";
let chapterBadgeTimer = 0;
let lastScrollActivityMs = 0;

const CHAPTER_BADGE_DEBOUNCE_MS = 120;
const PANEL_CONTROL_SELECTOR =
  '[role="tab"], [data-spur-id^="btn-proof-"], [data-spur-id^="btn-shader-"], [data-spur-id^="btn-install-"]';

const liveControlsState = {
  lensing: UNIFORM_DEFAULTS.lensing,
  doppler: UNIFORM_DEFAULTS.doppler,
  exposure: UNIFORM_DEFAULTS.exposure,
};

const UNIFORM_MATCH_META = Object.freeze({
  lensStrength: Object.freeze({ idx: 0, swizzle: "x" }),
  doppler: Object.freeze({ idx: 1, swizzle: "y" }),
  exposure: Object.freeze({ idx: 2, swizzle: "z" }),
});

const TABLIST_SPECS = Object.freeze([
  Object.freeze({
    prefix: "btn-proof-",
    label: "Formal verification proof scenarios",
    panelSpurId: "proof-panel",
  }),
  Object.freeze({
    prefix: "btn-shader-",
    label: "GPU shader compilation targets",
    panelSpurId: "gpu-code-panel",
  }),
  Object.freeze({
    prefix: "btn-install-",
    label: "Installation platforms",
    panelSpurId: "install-cmd-panel",
  }),
]);

let observedDrawerEl = null;
let drawerObserver = null;

function refreshStatusElementCache(appRoot) {
  cachedAppRoot = appRoot || null;
  if (!appRoot) {
    cachedBackendEl = null;
    cachedSceneStatusPrimary = null;
    cachedSceneStatusNodes = [];
    return;
  }
  cachedBackendEl = appRoot.querySelector('[data-spur-id="gpu-backend-label"]');
  cachedSceneStatusPrimary = appRoot.querySelector('[data-spur-id="gpu-scene-status"], #gpu-scene-status');
  cachedSceneStatusNodes = Array.from(
    appRoot.querySelectorAll('[data-spur-id="gpu-scene-status"], [data-spur-id="gpu-scene-status-card"]'),
  );
  ensureLiveRegionAttributes(appRoot);
}

function applyBackendBadge(appRoot) {
  const key = (detectedBackendLabel || document.documentElement.dataset.spurGfxBackend || "").toLowerCase();
  const label = BACKEND_DISPLAY[key] || (key ? key.toUpperCase() : "");
  if (!label) return;
  if (appRoot && (appRoot !== cachedAppRoot || !cachedBackendEl || !cachedBackendEl.isConnected)) {
    cachedBackendEl = appRoot.querySelector('[data-spur-id="gpu-backend-label"]');
  }
  if (cachedBackendEl && cachedBackendEl.textContent !== label) {
    cachedBackendEl.textContent = label;
  }
}

function ensureLiveRegionAttributes(appRoot) {
  if (!appRoot) return;
  if (appRoot !== cachedAppRoot || !cachedSceneStatusPrimary || !cachedSceneStatusPrimary.isConnected) {
    cachedSceneStatusPrimary = appRoot.querySelector('[data-spur-id="gpu-scene-status"], #gpu-scene-status');
  }
  if (cachedSceneStatusPrimary) {
    if (cachedSceneStatusPrimary.getAttribute("aria-live") !== "polite") {
      cachedSceneStatusPrimary.setAttribute("aria-live", "polite");
    }
    if (cachedSceneStatusPrimary.getAttribute("aria-atomic") !== "true") {
      cachedSceneStatusPrimary.setAttribute("aria-atomic", "true");
    }
  }
}

function applyChapterStatusBadge(appRoot) {
  const root = appRoot || cachedAppRoot;
  if (!latestChapterDetail || !root) return;
  if (
    root !== cachedAppRoot ||
    cachedSceneStatusNodes.length === 0 ||
    cachedSceneStatusNodes.some((n) => !n.isConnected)
  ) {
    refreshStatusElementCache(root);
  }
  const scene = String(latestChapterDetail.activeScene || "Accretion");
  const prefix = latestChapterDetail.autoMode ? "Auto" : "Locked";
  const text = `${prefix} · ${scene}`;
  for (const el of cachedSceneStatusNodes) {
    if (el.textContent !== text) el.textContent = text;
  }
}

function flushChapterStatusBadge() {
  chapterBadgeTimer = 0;
  const elapsed = performance.now() - lastScrollActivityMs;
  if (lastScrollActivityMs > 0 && elapsed < CHAPTER_BADGE_DEBOUNCE_MS) {
    chapterBadgeTimer = setTimeout(flushChapterStatusBadge, Math.ceil(CHAPTER_BADGE_DEBOUNCE_MS - elapsed));
    return;
  }
  applyChapterStatusBadge(cachedAppRoot || document.querySelector("#app"));
}

function scheduleChapterStatusBadge(appRoot, immediate = false) {
  if (appRoot) cachedAppRoot = appRoot;
  if (!latestChapterDetail) return;
  if (chapterBadgeTimer) {
    clearTimeout(chapterBadgeTimer);
    chapterBadgeTimer = 0;
  }
  if (immediate || lastScrollActivityMs === 0) {
    applyChapterStatusBadge(cachedAppRoot || document.querySelector("#app"));
    return;
  }
  chapterBadgeTimer = setTimeout(flushChapterStatusBadge, CHAPTER_BADGE_DEBOUNCE_MS);
}

function syncMenuExpanded(appRoot) {
  const scope = appRoot || document;
  const drawer = scope.querySelector('#nav-drawer, [data-spur-id="nav-drawer"]') || document.getElementById("nav-drawer");
  const menuBtn = scope.querySelector('[data-spur-id="btn-menu"], #menuBtn');
  if (menuBtn) {
    const isOpen = Boolean(drawer && (drawer.open || drawer.hasAttribute("open")));
    const expanded = isOpen ? "true" : "false";
    if (menuBtn.getAttribute("aria-expanded") !== expanded) {
      menuBtn.setAttribute("aria-expanded", expanded);
    }
    const drawerId = drawer?.id || "nav-drawer";
    if (menuBtn.getAttribute("aria-controls") !== drawerId) {
      menuBtn.setAttribute("aria-controls", drawerId);
    }
  }
  if (drawer && drawer !== observedDrawerEl) {
    if (drawerObserver) {
      drawerObserver.disconnect();
      drawerObserver = null;
    }
    observedDrawerEl = drawer;
    if (typeof MutationObserver === "function") {
      drawerObserver = new MutationObserver(() => syncMenuExpanded(appRoot));
      drawerObserver.observe(drawer, { attributes: true, attributeFilter: ["open"] });
    }
    drawer.addEventListener("close", () => syncMenuExpanded(appRoot));
    drawer.addEventListener("cancel", () => syncMenuExpanded(appRoot));
  }
}

function syncAriaTablists(appRoot) {
  if (!appRoot) return;
  const tablists = appRoot.querySelectorAll('[role="tablist"]');
  for (const tablist of tablists) {
    const tabs = Array.from(tablist.querySelectorAll('[role="tab"]'));
    if (tabs.length === 0) continue;

    const firstId = tabs[0].getAttribute("data-spur-id") || tabs[0].id || "";
    const spec = TABLIST_SPECS.find((s) => firstId.startsWith(s.prefix)) || null;
    if (!tablist.getAttribute("aria-label")) {
      tablist.setAttribute("aria-label", spec ? spec.label : "Options");
    }

    let selectedTab = tabs.find((t) => t.getAttribute("aria-selected") === "true") || tabs[0];
    const panelEl = spec ? appRoot.querySelector(`[data-spur-id="${spec.panelSpurId}"]`) : null;
    const panelId = spec ? spec.panelSpurId : "";

    if (panelEl && panelId) {
      if (panelEl.id !== panelId) panelEl.id = panelId;
      if (panelEl.getAttribute("role") !== "tabpanel") panelEl.setAttribute("role", "tabpanel");
      const activeTabId = selectedTab.id || selectedTab.getAttribute("data-spur-id") || "";
      if (activeTabId) {
        if (!selectedTab.id) selectedTab.id = activeTabId;
        if (panelEl.getAttribute("aria-labelledby") !== activeTabId) {
          panelEl.setAttribute("aria-labelledby", activeTabId);
        }
      }
    }

    for (const tab of tabs) {
      const isSelected = tab === selectedTab;
      const desiredTabIndex = isSelected ? "0" : "-1";
      if (tab.getAttribute("tabindex") !== desiredTabIndex) {
        tab.setAttribute("tabindex", desiredTabIndex);
      }
      if (panelId && tab.getAttribute("aria-controls") !== panelId) {
        tab.setAttribute("aria-controls", panelId);
      }
    }
  }
}

function syncAccessibilityAttributes(appRoot) {
  ensureLiveRegionAttributes(appRoot);
  syncAriaTablists(appRoot);
  syncMenuExpanded(appRoot);
}

function isCommentLine(line) {
  const trimmed = line.trimStart();
  return trimmed.startsWith("--") || trimmed.startsWith("//") || trimmed.startsWith("/*") || trimmed.startsWith("*");
}

function findFragmentEntryStart(lines) {
  let mainIdx = -1;
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (isCommentLine(line)) continue;
    if (
      /^\s*gpu\s+fragment\s+function\b/.test(line) ||
      /^\s*@fragment\b/.test(line) ||
      /\b(?:fn|vec4)\s+[A-Za-z0-9_]*backdropFragment\s*\(/.test(line)
    ) {
      return i;
    }
    if (mainIdx < 0 && /^\s*void\s+main\s*\(\s*\)/.test(line)) {
      mainIdx = i;
    }
  }
  return mainIdx;
}

function buildFilterPlasmaLineMask(lines) {
  const excluded = new Uint8Array(lines.length);
  let inHelper = false;
  let braceDepth = 0;
  let spurMode = false;
  for (let i = 0; i < lines.length; i += 1) {
    const line = lines[i];
    if (!inHelper) {
      if (/\b(?:private\s+function|fn|float)\s+[A-Za-z0-9_]*filterPlasma\b/.test(line)) {
        inHelper = true;
        spurMode = /\bfunction\b/.test(line) && !line.includes("{");
        braceDepth = (line.match(/\{/g) || []).length - (line.match(/\}/g) || []).length;
        excluded[i] = 1;
        continue;
      }
      if (/\bfilterPlasma\b/.test(line)) {
        excluded[i] = 1;
      }
      continue;
    }
    excluded[i] = 1;
    if (spurMode) {
      if (/^\s*end\s*$/.test(line)) {
        inHelper = false;
      }
    } else {
      braceDepth += (line.match(/\{/g) || []).length - (line.match(/\}/g) || []).length;
      if (braceDepth <= 0 && line.includes("}")) {
        inHelper = false;
      }
    }
  }
  return excluded;
}

function findUniformMatch(lines, token) {
  const meta = UNIFORM_MATCH_META[token] || null;
  const escaped = token.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const tokenRe = new RegExp(`\\b${escaped}(?:_spur\\d+)?\\b`);
  const bindRe = new RegExp(`^\\s*(?:let|var|const|float|f32)\\s+${escaped}(?:_spur\\d+)?\\b[^=]*=`);
  const liveCtrlRe = meta
    ? new RegExp(`liveControls\\s*(?:\\.${meta.swizzle}\\b|\\[\\s*${meta.idx}[iu]?\\s*\\]|,\\s*${meta.idx}\\s*\\))`)
    : null;

  const entryStart = findFragmentEntryStart(lines);
  const searchStart = entryStart >= 0 ? entryStart : 0;
  const excluded = buildFilterPlasmaLineMask(lines);

  const scan = (from, to, predicate) => {
    for (let i = from; i < to; i += 1) {
      if (excluded[i]) continue;
      const line = lines[i];
      if (isCommentLine(line)) continue;
      if (predicate(line)) return i;
    }
    return -1;
  };

  // Pass 1: Direct local binding or liveControls component unpack inside the fragment entry.
  let idx = scan(searchStart, lines.length, (line) => bindRe.test(line) || (liveCtrlRe ? liveCtrlRe.test(line) : false));
  // Pass 2: Calculation/assignment line using the uniform variable inside the fragment entry.
  if (idx < 0) {
    idx = scan(searchStart, lines.length, (line) => tokenRe.test(line) && line.includes("="));
  }
  // Pass 3: Any non-comment usage of the uniform variable inside the fragment entry.
  if (idx < 0) {
    idx = scan(searchStart, lines.length, (line) => tokenRe.test(line));
  }
  // Pass 4: Fallback before fragment entry (excluding filterPlasma and comments).
  if (idx < 0 && searchStart > 0) {
    idx = scan(0, searchStart, (line) => (liveCtrlRe ? liveCtrlRe.test(line) : false) || tokenRe.test(line));
  }
  if (idx < 0) return null;

  const matchedLine = lines[idx];
  const tokenHit = tokenRe.exec(matchedLine);
  const ctrlHit = !tokenHit && liveCtrlRe ? liveCtrlRe.exec(matchedLine) : null;
  const hit = tokenHit || ctrlHit;
  return {
    lineIdx: idx,
    col: hit ? hit.index : 0,
    length: hit ? hit[0].length : Math.max(1, token.length),
  };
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
  const match = findUniformMatch(lines, activeUniformToken);
  if (!match) {
    panel.removeAttribute("data-active-uniform");
    codeEl.style.setProperty("--spur-hl-on", "0");
    return;
  }

  const matchLineIdx = match.lineIdx;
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
  const targetOffset = lineStartOffset + Math.max(0, match.col);
  const walker = document.createTreeWalker(codeEl, NodeFilter.SHOW_TEXT);
  let seen = 0;
  let node = walker.nextNode();
  while (node) {
    const len = node.nodeValue ? node.nodeValue.length : 0;
    if (seen + len > targetOffset) {
      try {
        const range = document.createRange();
        const startInNode = Math.max(0, targetOffset - seen);
        const endInNode = Math.min(len, startInNode + Math.max(1, match.length));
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

window.addEventListener(
  "scroll",
  () => {
    lastScrollActivityMs = performance.now();
    if (chapterBadgeTimer) {
      clearTimeout(chapterBadgeTimer);
      chapterBadgeTimer = setTimeout(flushChapterStatusBadge, CHAPTER_BADGE_DEBOUNCE_MS);
    }
  },
  { passive: true },
);

// Register early so we never miss GPU lifecycle events even when GPU boots faster than app.wasm.
window.addEventListener("spur-gfx-ready", (ev) => {
  detectedBackendLabel = String(ev?.detail?.backend ?? "").toLowerCase();
  applyBackendBadge(cachedAppRoot || document.querySelector("#app"));
});

window.addEventListener("spur-gfx-chapter", (ev) => {
  const detail = ev?.detail;
  if (!detail || typeof detail !== "object") return;
  const autoMode = Boolean(detail.autoMode);
  const activeScene = String(detail.activeScene || "Accretion");
  const sig = `${autoMode ? 1 : 0}|${activeScene}`;
  latestChapterDetail = {
    chapter: detail.chapter,
    autoMode,
    activeScene,
  };
  if (sig === lastChapterSig) return;
  lastChapterSig = sig;
  scheduleChapterStatusBadge(cachedAppRoot || document.querySelector("#app"), !autoMode);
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
      const appRoot = cachedAppRoot || document.querySelector("#app");
      applyBackendBadge(appRoot);
      scheduleChapterStatusBadge(appRoot, true);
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
  if (!el) {
    return { update() {}, unmount() {} };
  }
  if (el.__spurGfxControlsMounted && el.querySelector(".spur-gfx-controls-panel")) {
    return {
      update() {
        // Uniform slider values remain local for zero-WASM 60 FPS interaction.
      },
      unmount() {
        el.__spurGfxControlsMounted = false;
        el.replaceChildren();
      },
    };
  }

  const state = liveControlsState;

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
    const initialVal = state[spec.key];
    out.textContent = spec.format(initialVal);

    meta.appendChild(label);
    meta.appendChild(out);

    const input = document.createElement("input");
    input.type = "range";
    input.id = spec.id;
    input.className = "spur-gfx-range";
    input.min = String(spec.min);
    input.max = String(spec.max);
    input.step = String(spec.step);
    input.value = String(initialVal);
    input.setAttribute("aria-label", `${spec.label} (${spec.token})`);
    input.setAttribute("aria-valuetext", spec.format(initialVal));

    input.addEventListener("input", () => {
      const val = Number.parseFloat(input.value);
      if (!Number.isFinite(val)) return;
      state[spec.key] = val;
      const formatted = spec.format(val);
      if (out.textContent !== formatted) out.textContent = formatted;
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
      if (out.textContent !== formatted) out.textContent = formatted;
      input.setAttribute("aria-valuetext", formatted);
    }
    pendingLiveUniforms = null;
    bgStage?.resetLiveUniforms?.();
    highlightUniformLine("");
  });

  panel.appendChild(head);
  panel.appendChild(grid);
  el.replaceChildren(panel);
  el.__spurGfxControlsMounted = true;

  return {
    update() {
      // Uniform slider values remain local for zero-WASM 60 FPS interaction.
    },
    unmount() {
      el.__spurGfxControlsMounted = false;
      el.replaceChildren();
    },
  };
}

function initUiDomSync(appRoot) {
  refreshStatusElementCache(appRoot);
  applyBackendBadge(appRoot);
  scheduleChapterStatusBadge(appRoot, true);
  syncAccessibilityAttributes(appRoot);
  if (!appRoot) return;
  const markInteractedOnClick = (ev) => {
    if (appRoot.dataset.spurInteracted === "1") {
      appRoot.removeEventListener("click", markInteractedOnClick);
      appRoot.removeEventListener("keydown", markInteractedOnKeydown);
      return;
    }
    if (!ev.target?.closest?.(PANEL_CONTROL_SELECTOR)) return;
    appRoot.dataset.spurInteracted = "1";
    appRoot.removeEventListener("click", markInteractedOnClick);
    appRoot.removeEventListener("keydown", markInteractedOnKeydown);
  };
  const markInteractedOnKeydown = (ev) => {
    if (appRoot.dataset.spurInteracted === "1") {
      appRoot.removeEventListener("click", markInteractedOnClick);
      appRoot.removeEventListener("keydown", markInteractedOnKeydown);
      return;
    }
    if (ev.key !== "Enter" && ev.key !== " " && ev.key !== "Spacebar") return;
    if (!ev.target?.closest?.(PANEL_CONTROL_SELECTOR)) return;
    appRoot.dataset.spurInteracted = "1";
    appRoot.removeEventListener("click", markInteractedOnClick);
    appRoot.removeEventListener("keydown", markInteractedOnKeydown);
  };
  appRoot.addEventListener("click", markInteractedOnClick, { passive: true });
  appRoot.addEventListener("keydown", markInteractedOnKeydown, { passive: true });
  if (typeof MutationObserver === "function") {
    // Observe direct childList only (zero subtree/characterData churn during scroll or badge updates).
    const syncObserver = new MutationObserver(() => {
      refreshStatusElementCache(appRoot);
      applyBackendBadge(appRoot);
      applyChapterStatusBadge(appRoot);
      syncAccessibilityAttributes(appRoot);
    });
    syncObserver.observe(appRoot, { childList: true });
  }
  appRoot.addEventListener("keydown", (ev) => {
    const tab = ev.target?.closest?.('[role="tab"]');
    if (!tab) return;
    const tablist = tab.closest('[role="tablist"]');
    if (!tablist) return;
    const key = ev.key;
    if (key !== "ArrowLeft" && key !== "ArrowRight" && key !== "Home" && key !== "End") return;
    const tabs = Array.from(tablist.querySelectorAll('[role="tab"]'));
    if (tabs.length === 0) return;
    const curIdx = tabs.indexOf(tab);
    if (curIdx < 0) return;

    let nextIdx = curIdx;
    if (key === "ArrowRight") nextIdx = (curIdx + 1) % tabs.length;
    else if (key === "ArrowLeft") nextIdx = (curIdx - 1 + tabs.length) % tabs.length;
    else if (key === "Home") nextIdx = 0;
    else if (key === "End") nextIdx = tabs.length - 1;

    ev.preventDefault();
    const nextTab = tabs[nextIdx];
    const nextSpurId = nextTab.getAttribute("data-spur-id") || "";
    for (const t of tabs) {
      t.setAttribute("tabindex", t === nextTab ? "0" : "-1");
    }
    nextTab.focus();
    nextTab.click();
    requestAnimationFrame(() => {
      syncAccessibilityAttributes(appRoot);
      if (nextSpurId) {
        const refreshed = appRoot.querySelector(`[data-spur-id="${nextSpurId}"]`);
        if (refreshed && document.activeElement !== refreshed) {
          refreshed.focus();
        }
      }
      if (nextSpurId.startsWith("btn-shader-") && activeUniformToken) {
        highlightUniformLine(activeUniformToken);
      }
    });
  });
  appRoot.addEventListener("click", (ev) => {
    const target = ev.target?.closest?.("[data-spur-id]");
    const id = target?.getAttribute?.("data-spur-id") || "";
    if (!id) return;
    if (id.startsWith("btn-shader-")) {
      requestAnimationFrame(() => {
        applyBackendBadge(appRoot);
        applyChapterStatusBadge(appRoot);
        syncAccessibilityAttributes(appRoot);
        if (activeUniformToken) highlightUniformLine(activeUniformToken);
      });
    } else if (
      id === "btn-theme" ||
      id.startsWith("btn-gpu-") ||
      id.startsWith("btn-proof-") ||
      id.startsWith("btn-install-") ||
      id === "btn-menu" ||
      id === "nav-drawer-close" ||
      id.startsWith("drawer-link-")
    ) {
      requestAnimationFrame(() => {
        applyBackendBadge(appRoot);
        applyChapterStatusBadge(appRoot);
        syncAccessibilityAttributes(appRoot);
      });
    }
  });
}

async function boot() {
  const root = document.querySelector("#app");
  if (!root) throw new Error("spur-lang.org: missing #app mount root");
  // Pre-mount Live Uniform Instrument synchronously on SSR host before app.wasm loads.
  const ssrControlsHost = root.querySelector('[data-spur-id="spur-gfx-controls-host"]');
  if (ssrControlsHost) {
    mountGfxControlsIsland(ssrControlsHost);
  }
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

  const hydratedControlsHost = root.querySelector('[data-spur-id="spur-gfx-controls-host"]');
  if (hydratedControlsHost && !hydratedControlsHost.__spurGfxControlsMounted) {
    mountGfxControlsIsland(hydratedControlsHost);
  }
  refreshStatusElementCache(root);
  applyBackendBadge(root);
  scheduleChapterStatusBadge(root, true);
  syncAccessibilityAttributes(root);
}

boot().catch((err) => {
  console.error("[spur-lang.org]", err);
});
