#!/usr/bin/env bash
# Reproducible static site build for https://spur-lang.org.
# Compiles website/app/*.spur on spur-ui -> app.wasm (tree-shaken with --release --size --entry),
# runs Zero-FOUC SSR + RC=0 verification via website/build_ssr.mjs, compiles live WGSL & GLSL
# shaders via spur3 emit, generates stdlib API docs + responsive Markdown reference pages.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SITE_DIR="$REPO_ROOT/website"
DIST_DIR="${SPUR_SITE_DIST:-$SITE_DIR/dist}"

resolve_spur3() {
  if [[ -n "${SPUR3:-}" && -x "${SPUR3}" ]]; then
    printf '%s\n' "$SPUR3"
    return 0
  fi
  for candidate in "$REPO_ROOT/build/spur3" "$REPO_ROOT/seed/spur3"; do
    if [[ -x "$candidate" ]]; then
      printf '%s\n' "$candidate"
      return 0
    fi
  done
  for cmd in spur3 spur; do
    if command -v "$cmd" >/dev/null 2>&1; then
      command -v "$cmd"
      return 0
    fi
  done
  return 1
}

resolve_spur_ui() {
  if [[ -n "${SPUR_UI_DIR:-}" && -d "${SPUR_UI_DIR}/src/ui" ]]; then
    printf '%s\n' "$SPUR_UI_DIR"
    return 0
  fi
  for candidate in "$REPO_ROOT/spur-ui" "$REPO_ROOT/../spur-ui"; do
    if [[ -d "$candidate/src/ui" ]]; then
      (cd "$candidate" && pwd)
      return 0
    fi
  done
  return 1
}

file_bytes() {
  wc -c < "$1" | tr -d ' '
}

gzip_bytes() {
  if command -v gzip >/dev/null 2>&1; then
    gzip -n -c -9 "$1" | wc -c | tr -d ' '
  else
    printf 'n/a\n'
  fi
}

SPUR3_BIN="$(resolve_spur3 || true)"
if [[ -z "$SPUR3_BIN" ]]; then
  echo "error: spur3 compiler not found (set SPUR3=/path/to/spur3 or put spur3 on PATH)" >&2
  exit 1
fi

SPUR_UI_ROOT="$(resolve_spur_ui || true)"
if [[ -z "$SPUR_UI_ROOT" ]]; then
  echo "error: spur-ui repo not found (set SPUR_UI_DIR=/path/to/spur-ui)" >&2
  exit 1
fi

if ! command -v node >/dev/null 2>&1; then
  echo "error: node (22+) is required for Zero-FOUC SSR staging" >&2
  exit 1
fi

echo "==> Building spur-lang.org into $DIST_DIR"
echo "    spur3:   $SPUR3_BIN"
echo "    spur-ui: $SPUR_UI_ROOT"

BUILD_TMP="$(mktemp -d "${TMPDIR:-/tmp}/spur-site-build.XXXXXX")"
trap 'rm -rf "$BUILD_TMP"' EXIT

# 1. Collect spur-ui library sources + website app sources (exclude *_tests.spur)
ui_sources=()
for f in "$SPUR_UI_ROOT"/src/ui/*.spur; do
  case "$(basename "$f")" in
    *_tests.spur|*_test.spur|tests.spur) continue ;;
  esac
  ui_sources+=("$f")
done

app_sources=()
for f in "$SITE_DIR"/app/*.spur; do
  case "$(basename "$f")" in
    *_tests.spur|*_test.spur|tests.spur) continue ;;
  esac
  app_sources+=("$f")
done

if [[ "${#ui_sources[@]}" -eq 0 || "${#app_sources[@]}" -eq 0 ]]; then
  echo "error: missing spur-ui or website/app Spur sources" >&2
  exit 1
fi

# 2. Compile tree-shaken Spur WASM app -> $BUILD_TMP/app.wasm (+ .wasm.mjs + .wasm.d.mts)
"$SPUR3_BIN" build \
  --target wasm \
  --release \
  --size \
  --stdlib="$REPO_ROOT/stdlib" \
  --dts \
  --entry website::app::spurAppInit \
  --entry website::app::spurAppEvent \
  -o "$BUILD_TMP/app.wasm" \
  "${ui_sources[@]}" \
  "${app_sources[@]}"

compiled_bytes="$(file_bytes "$BUILD_TMP/app.wasm")"
echo "    compiled app.wasm (${compiled_bytes} B)"

if [[ "${SPUR_SKIP_WASM_OPT:-0}" != "1" ]] && command -v wasm-opt >/dev/null 2>&1; then
  opt_tmp="$BUILD_TMP/app.opt.wasm"
  if wasm-opt -Oz "$BUILD_TMP/app.wasm" -o "$opt_tmp"; then
    mv "$opt_tmp" "$BUILD_TMP/app.wasm"
    opt_bytes="$(file_bytes "$BUILD_TMP/app.wasm")"
    echo "    wasm-opt -Oz: ${compiled_bytes} B -> ${opt_bytes} B"
  else
    rm -f "$opt_tmp"
    echo "    warning: wasm-opt -Oz failed; keeping unoptimized app.wasm" >&2
  fi
fi

# 3. Emit live WGSL & GLSL ES 300 shaders directly from pure Spur shader sources before SSR hashing
mkdir -p "$BUILD_TMP/shaders"
"$SPUR3_BIN" emit wgsl --no-fault "$SITE_DIR/shaders/spur_backdrop_frag.spur" -o "$BUILD_TMP/shaders/spur_backdrop_frag.wgsl"
"$SPUR3_BIN" emit glsl --es300 --no-fault "$SITE_DIR/shaders/spur_backdrop_frag.spur" -o "$BUILD_TMP/shaders/spur_backdrop_frag.glsl"
"$SPUR3_BIN" emit glsl --es300 --no-fault "$SITE_DIR/shaders/spur_backdrop_vert.spur" -o "$BUILD_TMP/shaders/spur_backdrop_vert.glsl"
echo "    emitted shaders: wgsl=$(file_bytes "$BUILD_TMP/shaders/spur_backdrop_frag.wgsl") B, glsl_frag=$(file_bytes "$BUILD_TMP/shaders/spur_backdrop_frag.glsl") B, glsl_vert=$(file_bytes "$BUILD_TMP/shaders/spur_backdrop_vert.glsl") B"

# 4. Stage SPA bundle + Zero-FOUC SSR + RC=0 verification + atomic build-hash wiring
rm -rf "$DIST_DIR"
SITE_DIR="$SITE_DIR" DIST_DIR="$DIST_DIR" SPUR_UI_DIR="$SPUR_UI_ROOT" WASM_PATH="$BUILD_TMP/app.wasm" SHADERS_DIR="$BUILD_TMP/shaders" \
  node "$SITE_DIR/build_ssr.mjs"

# Copy emitted shaders and generated TypeScript declarations alongside app.wasm.mjs
mkdir -p "$DIST_DIR/shaders" "$DIST_DIR/docs"
cp "$BUILD_TMP/shaders/"* "$DIST_DIR/shaders/"
if [[ -f "$BUILD_TMP/app.wasm.d.mts" ]]; then
  cp "$BUILD_TMP/app.wasm.d.mts" "$DIST_DIR/app.wasm.d.mts"
fi

# 5. Generate API docs with `spur doc` across pure-Spur stdlib modules
doc_sources=()
for mod in args bytes encoding hash json math path platform rand regex text url utf8 uuid; do
  [[ -d "$REPO_ROOT/stdlib/$mod" ]] || continue
  for f in "$REPO_ROOT/stdlib/$mod"/*.spur; do
    [[ -f "$f" ]] || continue
    case "$(basename "$f")" in
      *_tests.spur|*_test.spur|tests.spur|tests_*.spur|leak.spur) continue ;;
    esac
    doc_sources+=("$f")
  done
done

docgen_ok=0
if [[ "${#doc_sources[@]}" -gt 0 ]]; then
  if "$SPUR3_BIN" doc --format html --exclude-tests --title "Spur Standard Library" -o "$DIST_DIR/docs" "${doc_sources[@]}"; then
    docgen_ok=1
  else
    echo "    warning: spur doc returned non-zero; falling back to Markdown reference pages" >&2
  fi
fi

# 6. Render docs/PACKAGES.md & docs/BACKEND_MATRIX.md with Apollo /docs/ shell + responsive tables
render_md_page() {
  local src_md="$1" out_html="$2" page_title="$3"
  [[ -f "$src_md" ]] || return 0
  cp "$src_md" "$DIST_DIR/docs/$(basename "$src_md")"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$src_md" "$out_html" "$page_title" <<'PY_EOF'
import html, os, posixpath, re, sys

src_path, out_path, title = sys.argv[1], sys.argv[2], sys.argv[3]
active_name = os.path.basename(out_path)
lines = open(src_path, encoding="utf-8").read().splitlines()

apollo_emblem = (
    "<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32' width='24' height='24' aria-hidden='true'>"
    "<g transform='translate(16 16) scale(0.10460526) translate(-178 -205)'>"
    "<circle cx='178' cy='205' r='152' fill='#171B20'/>"
    "<defs><clipPath id='s4b-md-bands'><circle cx='178' cy='205' r='152'/></clipPath></defs>"
    "<g clip-path='url(#s4b-md-bands)'><g transform='translate(178 205) rotate(-25)'>"
    "<path fill='#D86036' d='M-250 -244.5 H250 V-76.5 H-250 Z'/>"
    "<path fill='#DCA54A' d='M-250 -65.5 H250 V3.5 H-250 Z'/>"
    "<path fill='#477F91' d='M-250 14.5 H250 V244.5 H-250 Z'/>"
    "</g></g>"
    "<g transform='translate(178 205) scale(1.103 1.06) translate(-178 -205)'>"
    "<path fill='#F4EBD9' stroke='#171B20' stroke-width='28' paint-order='stroke fill' stroke-linejoin='round' "
    "d='M259 161.1 H214.8 C216.6 143.3 207.6 134.1 188.9 134.1 C171.4 134.1 160 144.8 160 159.6 "
    "C160 192.2 248.9 178 248.9 240.8 C248.9 281.3 216.3 310.8 165.4 310.8 C117.8 310.8 92.7 288.8 96.8 246.8 "
    "H140.3 C139.3 263.5 149.3 273.2 169.9 273.2 C188.5 273.2 202.9 262.2 202.9 247.8 C202.9 212.5 114 229.6 "
    "114 165.3 C114 126.7 146.7 98.7 192.4 98.7 C237.8 98.7 263.3 121.7 259 161.1 Z'/>"
    "<path fill='#D86036' stroke='#171B20' stroke-width='16' paint-order='stroke fill' stroke-linejoin='round' "
    "d='M173 200.4 185.455 225.8273 213.7032 223.9 197.91 247.4 213.7032 270.9 185.455 268.9727 173 294.4 "
    "160.545 268.9727 132.2968 270.9 148.09 247.4 132.2968 223.9 160.545 225.8273Z'/>"
    "</g></g></svg>"
)

doc_css = """<style>
:root{color-scheme:dark;--sans:'Inter',system-ui,-apple-system,'Segoe UI',Roboto,sans-serif;--mono:'JetBrains Mono',ui-monospace,'SFMono-Regular',Menlo,Consolas,monospace;--bg:#171B20;--sidebar:#13171C;--card:#1E242B;--card-hover:#232A33;--code-bg:#11151A;--border:#2B343E;--border-strong:#3C4754;--fg:#F4EBD9;--muted:#A9A194;--terracotta:#D86036;--ochre:#DCA54A;--teal:#477F91;--link:#66A3B8;--code:#EFE7D6;--hover:rgba(244,235,217,.06);--shadow:0 1px 2px rgba(0,0,0,.3);--note-bg:rgba(71,127,145,.15);--note-bd:#66A3B8;--note-fg:#8CC6D8;--imp-bg:rgba(216,96,54,.14);--imp-bd:#D86036;--imp-fg:#F28B66;--warn-bg:rgba(220,165,74,.14);--warn-bd:#DCA54A;--warn-fg:#E8BC6B;--ok-bg:rgba(111,163,107,.13);--ok-bd:#6FA36B;--ok-fg:#8FD08B}
@media (prefers-color-scheme: light){:root{color-scheme:light;--bg:#F8F7F4;--sidebar:#EFECE4;--card:#FFFFFF;--card-hover:#FAF8F4;--code-bg:#F2EFE8;--border:#D9D2C5;--border-strong:#BFB6A6;--fg:#171B20;--muted:#545E69;--terracotta:#D86036;--ochre:#C99536;--teal:#356878;--link:#2E6A7D;--code:#171B20;--hover:rgba(23,27,32,.05);--shadow:0 1px 2px rgba(23,27,32,.06);--note-bg:rgba(46,106,125,.09);--note-bd:#2E6A7D;--note-fg:#265260;--imp-bg:rgba(216,96,54,.1);--imp-bd:#C4532B;--imp-fg:#B2441E;--warn-bg:rgba(201,149,54,.13);--warn-bd:#C99536;--warn-fg:#8B6215;--ok-bg:rgba(46,125,82,.09);--ok-bd:#2E7D52;--ok-fg:#1F6640}}
:root[data-theme="dark"],body[data-theme="dark"]{color-scheme:dark;--bg:#171B20;--sidebar:#13171C;--card:#1E242B;--card-hover:#232A33;--code-bg:#11151A;--border:#2B343E;--border-strong:#3C4754;--fg:#F4EBD9;--muted:#A9A194;--terracotta:#D86036;--ochre:#DCA54A;--teal:#477F91;--link:#66A3B8;--code:#EFE7D6;--hover:rgba(244,235,217,.06);--shadow:0 1px 2px rgba(0,0,0,.3);--note-bg:rgba(71,127,145,.15);--note-bd:#66A3B8;--note-fg:#8CC6D8;--imp-bg:rgba(216,96,54,.14);--imp-bd:#D86036;--imp-fg:#F28B66;--warn-bg:rgba(220,165,74,.14);--warn-bd:#DCA54A;--warn-fg:#E8BC6B;--ok-bg:rgba(111,163,107,.13);--ok-bd:#6FA36B;--ok-fg:#8FD08B}
:root[data-theme="light"],body[data-theme="light"]{color-scheme:light;--bg:#F8F7F4;--sidebar:#EFECE4;--card:#FFFFFF;--card-hover:#FAF8F4;--code-bg:#F2EFE8;--border:#D9D2C5;--border-strong:#BFB6A6;--fg:#171B20;--muted:#545E69;--terracotta:#D86036;--ochre:#C99536;--teal:#356878;--link:#2E6A7D;--code:#171B20;--hover:rgba(23,27,32,.05);--shadow:0 1px 2px rgba(23,27,32,.06);--note-bg:rgba(46,106,125,.09);--note-bd:#2E6A7D;--note-fg:#265260;--imp-bg:rgba(216,96,54,.1);--imp-bd:#C4532B;--imp-fg:#B2441E;--warn-bg:rgba(201,149,54,.13);--warn-bd:#C99536;--warn-fg:#8B6215;--ok-bg:rgba(46,125,82,.09);--ok-bd:#2E7D52;--ok-fg:#1F6640}
*,*::before,*::after{box-sizing:border-box}
html,body{margin:0;padding:0;max-width:100%;overflow-x:clip;background:var(--bg);color:var(--fg);font-family:var(--sans);line-height:1.62;-webkit-text-size-adjust:100%}
html{scroll-behavior:smooth;scroll-padding-top:76px}
a{color:var(--link);text-decoration:none}
a:hover{text-decoration:underline;text-underline-offset:3px}
:focus-visible{outline:2px solid var(--terracotta);outline-offset:2px;border-radius:4px}
code,pre{font-family:var(--mono)}
.topbar{position:sticky;top:0;z-index:40;background:var(--sidebar);border-bottom:1px solid var(--border)}
.topbar-inner{width:100%;max-width:1120px;margin:0 auto;padding:0 1.25rem;min-height:56px;display:flex;align-items:center;justify-content:space-between;gap:1rem}
.brand{display:inline-flex;align-items:center;gap:.5rem;color:var(--fg);font-weight:700;font-size:.96rem;letter-spacing:-.01em;white-space:nowrap;flex-shrink:0}
.brand:hover{color:var(--terracotta);text-decoration:none}
.brand svg{width:24px;height:24px;flex-shrink:0;display:block}
.doc-nav{display:flex;align-items:center;gap:.22rem;min-width:0;flex-wrap:wrap}
.doc-nav a{padding:.34rem .62rem;border-radius:7px;color:var(--muted);font-size:.86rem;font-weight:550;white-space:nowrap;transition:color .14s ease,background .14s ease}
.doc-nav a:hover{color:var(--fg);background:var(--hover);text-decoration:none}
.doc-nav a.is-active{color:var(--terracotta);background:var(--imp-bg);font-weight:650}
.theme-btn{display:inline-flex;align-items:center;justify-content:center;height:34px;padding:0 .72rem;border-radius:8px;border:1px solid var(--border);background:var(--card);color:var(--fg);font:inherit;font-size:.82rem;font-weight:550;cursor:pointer;white-space:nowrap;flex-shrink:0;transition:border-color .15s ease}
.theme-btn:hover{border-color:var(--terracotta)}
.doc-main{width:100%;max-width:1040px;margin:0 auto;padding:clamp(1.6rem,4vw,2.75rem) clamp(1rem,3.5vw,2rem) 4rem;overflow-wrap:anywhere}
.doc-main h1{margin:0 0 1rem;font-size:clamp(1.65rem,4vw,2.35rem);line-height:1.18;letter-spacing:-.025em}
.doc-main h2{margin:2.2rem 0 .7rem;padding-bottom:.4rem;border-bottom:1px solid var(--border);font-size:clamp(1.25rem,2.6vw,1.6rem);line-height:1.25;letter-spacing:-.018em}
.doc-main h3{margin:1.5rem 0 .5rem;font-size:1.06rem;line-height:1.35}
.doc-main p{margin:.65rem 0}
.doc-main hr{border:0;border-top:1px solid var(--border);margin:2rem 0}
.doc-main ul,.doc-main ol{margin:.6rem 0 1rem;padding-left:1.5rem}
.doc-main li{margin:.35rem 0}
.doc-main li>ul,.doc-main li>ol{margin:.3rem 0 .4rem}
.doc-main p code,.doc-main li code,.doc-main td code,.doc-main th code,.doc-main h1 code,.doc-main h2 code,.doc-main h3 code{padding:.1em .38em;border-radius:5px;border:1px solid var(--border);background:var(--code-bg);color:var(--code);font-size:.85em;overflow-wrap:anywhere}
.doc-main pre.code-block{margin:1rem 0;padding:.95rem 1.1rem;border-radius:10px;border:1px solid var(--border);background:var(--code-bg);color:var(--code);overflow-x:auto;font-size:.85rem;line-height:1.55;max-width:100%;-webkit-overflow-scrolling:touch}
.doc-main pre.code-block code{border:0;background:transparent;padding:0;font-size:inherit}
.md-quote{margin:1rem 0;padding:.85rem 1.05rem;border-radius:10px;border:1px solid var(--border);border-left:3px solid var(--teal);background:var(--card);color:var(--fg)}
.md-quote p:first-child{margin-top:0}
.md-quote p:last-child{margin-bottom:0}
.md-callout{margin:1.15rem 0;padding:.9rem 1.05rem;border-radius:10px;border:1px solid var(--border);border-left:4px solid var(--note-bd);background:var(--note-bg)}
.md-callout-title{font-family:var(--mono);font-size:.74rem;font-weight:700;letter-spacing:.08em;text-transform:uppercase;margin:0 0 .4rem;color:var(--note-fg)}
.md-callout p:first-of-type{margin-top:0}
.md-callout p:last-child{margin-bottom:0}
.md-callout-important{border-left-color:var(--imp-bd);background:var(--imp-bg)}
.md-callout-important .md-callout-title{color:var(--imp-fg)}
.md-callout-warning,.md-callout-caution{border-left-color:var(--warn-bd);background:var(--warn-bg)}
.md-callout-warning .md-callout-title,.md-callout-caution .md-callout-title{color:var(--warn-fg)}
.md-callout-tip{border-left-color:var(--ok-bd);background:var(--ok-bg)}
.md-callout-tip .md-callout-title{color:var(--ok-fg)}
.table-scroll{position:relative;width:100%;max-width:100%;overflow-x:auto;-webkit-overflow-scrolling:touch;margin:1rem 0 1.4rem;border:1px solid var(--border);border-radius:10px;background:var(--card);box-shadow:var(--shadow)}
.table-scroll table{width:100%;border-collapse:separate;border-spacing:0;font-size:.875rem}
.table-scroll th,.table-scroll td{text-align:left;padding:.72rem .9rem;border-bottom:1px solid var(--border);vertical-align:top}
.table-scroll tbody tr:last-child td{border-bottom:0}
.table-scroll tbody tr:hover td{background:var(--hover)}
.table-scroll th{background:var(--sidebar);color:var(--muted);font-family:var(--mono);font-size:.72rem;font-weight:700;text-transform:uppercase;letter-spacing:.06em;white-space:nowrap}
.table-scroll th.col-center,.table-scroll td.col-center{text-align:center}
.table-scroll th.col-right,.table-scroll td.col-right{text-align:right}
@media (max-width: 860px){
  .topbar-inner{flex-wrap:wrap;padding:.55rem .9rem;gap:.5rem}
  .doc-nav{order:3;width:100%;padding-top:.45rem;border-top:1px solid var(--border);gap:.2rem .3rem;overflow-x:auto;flex-wrap:nowrap;-webkit-overflow-scrolling:touch}
  html{scroll-padding-top:108px}
}
@media (max-width: 768px){
  .table-scroll table{min-width:max-content}
  .table-scroll th,.table-scroll td{max-width:300px;white-space:normal}
  .table-scroll th{white-space:nowrap}
  .table-scroll th:first-child,.table-scroll td:first-child{position:sticky;left:0;z-index:2;background:var(--card);border-right:1px solid var(--border-strong);box-shadow:4px 0 10px rgba(0,0,0,.18);max-width:44vw}
  .table-scroll th:first-child{z-index:3;background:var(--sidebar)}
  .table-scroll tbody tr:hover td:first-child{background:var(--card-hover)}
}
</style>"""

theme_init = (
    "<script>(function(){try{var t=localStorage.getItem('spur-theme');"
    "if(t==='light'||t==='dark'){document.documentElement.dataset.theme=t;document.documentElement.setAttribute('data-spur-theme',t);}"
    "}catch(e){}})();</script>"
)
theme_toggle_js = (
    "<script>(function(){var r=document.documentElement,b=document.body,btn=document.getElementById('theme-toggle');if(!btn)return;"
    "var active=function(){return r.dataset.theme||b.dataset.theme||(matchMedia('(prefers-color-scheme: light)').matches?'light':'dark');};"
    "var apply=function(mode){r.dataset.theme=mode;r.setAttribute('data-spur-theme',mode);b.dataset.theme=mode;"
    "btn.textContent=mode==='dark'?'Light':'Dark';"
    "btn.setAttribute('aria-label',mode==='dark'?'Switch to light theme':'Switch to dark theme');"
    "try{localStorage.setItem('spur-theme',mode);}catch(e){}};"
    "try{var saved=localStorage.getItem('spur-theme');if(saved==='light'||saved==='dark'){apply(saved);}else{btn.textContent=active()==='dark'?'Light':'Dark';}}catch(e){}"
    "btn.addEventListener('click',function(){apply(active()==='dark'?'light':'dark');});})();</script>"
)

nav_items = [
    ("Home", "/", False, False),
    ("Docs", "/docs/", False, False),
    ("Quickstart", "/docs/quickstart.html", False, False),
    ("Language", "/docs/language.html", False, False),
    ("Packages", "/docs/packages.html", active_name == "packages.html", False),
    ("Targets", "/docs/backend-matrix.html", active_name == "backend-matrix.html", False),
    ("GitHub", "https://github.com/Spur-lang/spur", False, True),
]
nav_html_parts = []
for label, href, is_active, is_ext in nav_items:
    attrs = [f"href='{href}'"]
    if is_active:
        attrs.append("class='is-active' aria-current='page'")
    if is_ext:
        attrs.append("target='_blank' rel='noopener noreferrer'")
    nav_html_parts.append(f"<a {' '.join(attrs)}>{label}</a>")

out = [
    "<!doctype html><html lang='en'><head><meta charset='utf-8'>",
    "<meta name='viewport' content='width=device-width,initial-scale=1,viewport-fit=cover'>",
    f"<title>{html.escape(title)} | Spur Docs</title>",
    "<link rel='icon' href='/assets/favicon.svg' type='image/svg+xml'>",
    theme_init,
    doc_css,
    "</head><body>",
    "<header class='topbar'><div class='topbar-inner'>",
    f"<a class='brand' href='/docs/' aria-label='Spur Docs home'>{apollo_emblem}<span>Spur Docs</span></a>",
    f"<nav class='doc-nav' aria-label='Documentation navigation'>{''.join(nav_html_parts)}</nav>",
    "<button id='theme-toggle' class='theme-btn' type='button' aria-label='Toggle light or dark theme'>Light</button>",
    "</div></header>",
    "<main class='doc-main'>",
]

def slugify(text):
    plain = re.sub(r"`([^`]*)`", r"\1", text)
    plain = re.sub(r"\[([^\]]+)\]\([^)]+\)", r"\1", plain)
    slug = re.sub(r"[^a-z0-9]+", "-", plain.lower()).strip("-")
    return slug or "section"

def resolve_link_href(href):
    if re.match(r"^https?://", href):
        return href, True
    if href.startswith("#"):
        return href, False
    repo_rel = posixpath.normpath(posixpath.join("docs", href))
    return f"https://github.com/Spur-lang/spur/blob/main/{repo_rel}", True

def format_emphasis(s):
    s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"(?<!\*)\*(?!\s)([^*\n]+?)(?<!\s)\*(?!\*)", r"<em>\1</em>", s)
    return s

def inline_fmt(s):
    s = s.replace(" \u2014 ", ": ").replace("\u2014", " - ")
    s = html.escape(s)
    code_tokens = []
    def stash_code(m):
        idx = len(code_tokens)
        code_tokens.append(f"<code>{m.group(1)}</code>")
        return f"\x00CODE{idx}\x00"
    s = re.sub(r"`([^`]+)`", stash_code, s)

    link_tokens = []
    def stash_link(m):
        idx = len(link_tokens)
        label_html = format_emphasis(m.group(1))
        href, is_ext = resolve_link_href(m.group(2))
        if is_ext:
            link_tokens.append(f"<a href='{href}' target='_blank' rel='noopener noreferrer'>{label_html}</a>")
        else:
            link_tokens.append(f"<a href='{href}'>{label_html}</a>")
        return f"\x00LINK{idx}\x00"
    s = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", stash_link, s)

    s = format_emphasis(s)
    for idx, tok in enumerate(link_tokens):
        s = s.replace(f"\x00LINK{idx}\x00", tok)
    for idx, tok in enumerate(code_tokens):
        s = s.replace(f"\x00CODE{idx}\x00", tok)
    return s

def split_table_row(line):
    s = line.strip()
    if s.startswith("|"):
        s = s[1:]
    if s.endswith("|"):
        bs = 0
        j = len(s) - 2
        while j >= 0 and s[j] == "\\":
            bs += 1
            j -= 1
        if bs % 2 == 0:
            s = s[:-1]
    cells = []
    buf = []
    i = 0
    n = len(s)
    while i < n:
        ch = s[i]
        if ch == "\\" and i + 1 < n and s[i + 1] == "|":
            buf.append("|")
            i += 2
            continue
        if ch == "|":
            cells.append("".join(buf).strip())
            buf = []
            i += 1
            continue
        buf.append(ch)
        i += 1
    cells.append("".join(buf).strip())
    return cells

def is_table_line(line):
    s = line.strip()
    return len(s) >= 2 and s.startswith("|") and s.endswith("|")

def is_separator_cells(cells):
    return len(cells) > 0 and all(re.fullmatch(r":?-{2,}:?", c) for c in cells)

def cell_align_class(spec):
    if spec.startswith(":") and spec.endswith(":"):
        return " class='col-center'"
    if spec.endswith(":"):
        return " class='col-right'"
    return ""

CALLOUT_LABELS = {
    "NOTE": ("note", "Note"),
    "TIP": ("tip", "Tip"),
    "IMPORTANT": ("important", "Important"),
    "WARNING": ("warning", "Warning"),
    "CAUTION": ("caution", "Caution"),
}

in_code = False
in_table = False
table_aligns = []
list_stack = []
quote_lines = []

def flush_lists():
    while list_stack:
        _, tag = list_stack.pop()
        out.append(f"</li></{tag}>")

def flush_table():
    global in_table, table_aligns
    if in_table:
        out.append("</tbody></table></div>")
        in_table = False
        table_aligns = []

def flush_quote():
    if not quote_lines:
        return
    raw = list(quote_lines)
    quote_lines.clear()
    first_idx = 0
    while first_idx < len(raw) and not raw[first_idx].strip():
        first_idx += 1
    if first_idx >= len(raw):
        return
    m = re.fullmatch(r"\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\]", raw[first_idx].strip())
    callout_kind = None
    callout_label = None
    body_lines = raw[first_idx:]
    if m:
        callout_kind, callout_label = CALLOUT_LABELS[m.group(1)]
        body_lines = raw[first_idx + 1:]
    paragraphs = []
    cur = []
    for ql in body_lines:
        if ql.strip():
            cur.append(ql.strip())
        elif cur:
            paragraphs.append(" ".join(cur))
            cur = []
    if cur:
        paragraphs.append(" ".join(cur))
    if not paragraphs:
        return
    inner = "".join(f"<p>{inline_fmt(p)}</p>" for p in paragraphs)
    if callout_kind:
        out.append(
            f"<aside class='md-callout md-callout-{callout_kind}' role='note'>"
            f"<div class='md-callout-title'>{callout_label}</div>{inner}</aside>"
        )
    else:
        out.append(f"<blockquote class='md-quote'>{inner}</blockquote>")

idx = 0
total_lines = len(lines)
while idx < total_lines:
    line = lines[idx]
    if line.startswith("```"):
        flush_quote()
        flush_lists()
        flush_table()
        out.append("</code></pre>" if in_code else "<pre class='code-block'><code>")
        in_code = not in_code
        idx += 1
        continue
    if in_code:
        out.append(html.escape(line))
        idx += 1
        continue

    qm = re.match(r"^\s*>\s?(.*)$", line)
    if qm:
        flush_lists()
        flush_table()
        quote_lines.append(qm.group(1))
        idx += 1
        continue
    flush_quote()

    if is_table_line(line):
        flush_lists()
        cells = split_table_row(line)
        if is_separator_cells(cells):
            idx += 1
            continue
        if not in_table:
            table_aligns = []
            if idx + 1 < total_lines and is_table_line(lines[idx + 1]):
                next_cells = split_table_row(lines[idx + 1])
                if is_separator_cells(next_cells):
                    table_aligns = [cell_align_class(c) for c in next_cells]
            th_html = []
            for ci, c in enumerate(cells):
                al = table_aligns[ci] if ci < len(table_aligns) else ""
                th_html.append(f"<th{al}>{inline_fmt(c)}</th>")
            out.append(
                "<div class='table-scroll table-wrap' role='region' tabindex='0'>"
                "<table><thead><tr>" + "".join(th_html) + "</tr></thead><tbody>"
            )
            in_table = True
        else:
            td_html = []
            for ci, c in enumerate(cells):
                al = table_aligns[ci] if ci < len(table_aligns) else ""
                td_html.append(f"<td{al}>{inline_fmt(c)}</td>")
            out.append("<tr>" + "".join(td_html) + "</tr>")
        idx += 1
        continue
    flush_table()

    lm = re.match(r"^(\s*)([-*]|\d+\.)\s+(.*)$", line)
    if lm:
        indent = len(lm.group(1).expandtabs(2))
        tag = "ol" if lm.group(2).endswith(".") else "ul"
        item_html = inline_fmt(lm.group(3))
        if not list_stack or indent > list_stack[-1][0]:
            out.append(f"<{tag}><li>{item_html}")
            list_stack.append((indent, tag))
        else:
            while list_stack and list_stack[-1][0] > indent:
                _, prev_tag = list_stack.pop()
                out.append(f"</li></{prev_tag}>")
            if list_stack and list_stack[-1][1] != tag:
                _, prev_tag = list_stack.pop()
                out.append(f"</li></{prev_tag}>")
                out.append(f"<{tag}><li>{item_html}")
                list_stack.append((indent, tag))
            elif list_stack:
                out.append(f"</li><li>{item_html}")
            else:
                out.append(f"<{tag}><li>{item_html}")
                list_stack.append((indent, tag))
        idx += 1
        continue
    flush_lists()

    if re.fullmatch(r"\s*-{3,}\s*", line):
        out.append("<hr>")
    elif line.startswith("### "):
        h_text = line[4:]
        out.append(f"<h3 id='{slugify(h_text)}'>{inline_fmt(h_text)}</h3>")
    elif line.startswith("## "):
        h_text = line[3:]
        out.append(f"<h2 id='{slugify(h_text)}'>{inline_fmt(h_text)}</h2>")
    elif line.startswith("# "):
        out.append(f"<h1>{inline_fmt(line[2:])}</h1>")
    elif line.strip():
        out.append(f"<p>{inline_fmt(line)}</p>")
    idx += 1

flush_quote()
flush_lists()
flush_table()
if in_code:
    out.append("</code></pre>")
out.append(f"</main>{theme_toggle_js}</body></html>")
open(out_path, "w", encoding="utf-8").write("\n".join(out) + "\n")
PY_EOF
  fi
}

render_md_page "$REPO_ROOT/docs/PACKAGES.md" "$DIST_DIR/docs/packages.html" "Spur Packages Reference"
render_md_page "$REPO_ROOT/docs/BACKEND_MATRIX.md" "$DIST_DIR/docs/backend-matrix.html" "Spur Backend Capability Matrix"
if [[ "$docgen_ok" -eq 0 && -f "$DIST_DIR/docs/packages.html" ]]; then
  cp "$DIST_DIR/docs/packages.html" "$DIST_DIR/docs/index.html"
fi

# 7. GitHub Pages metadata
printf 'spur-lang.org\n' > "$DIST_DIR/CNAME"
: > "$DIST_DIR/.nojekyll"

# 8. Verify manifest + fingerprinted bundle artifacts and report sizes
node - "$DIST_DIR" <<'NODE_EOF'
import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import zlib from "node:zlib";

const distDir = process.argv[2];
const manifestPath = path.join(distDir, "web-manifest.json");
assert.ok(fs.existsSync(manifestPath), "Missing dist/web-manifest.json");
const manifest = JSON.parse(fs.readFileSync(manifestPath, "utf8"));
const map = manifest.asset_map || {};

const resolveRel = (key, fallback) => {
  const val = map[key] || fallback;
  return val.replace(/^\.\//, "");
};

const targets = [
  ["app.wasm", resolveRel("app.wasm", manifest.app?.wasm || "app.wasm")],
  ["app.wasm.mjs", resolveRel("app.wasm.mjs", manifest.app?.loader || "app.wasm.mjs")],
  ["spur-ui.min.mjs", resolveRel("spur-ui.min.mjs", "spur-ui-web/spur-ui.min.mjs")],
  ["spur-ui.min.css", resolveRel("spur-ui.min.css", "spur-ui-web/spur-ui.min.css")],
];

let wasmSummary = "";
for (const [label, rel] of targets) {
  const abs = path.join(distDir, rel);
  assert.ok(fs.existsSync(abs), `Missing manifest asset ${label} -> ${rel}`);
  const buf = fs.readFileSync(abs);
  assert.ok(buf.length > 0, `Empty manifest asset ${label} -> ${rel}`);
  const gz = zlib.gzipSync(buf, { level: 9 }).length;
  console.log(`    ${label.padEnd(16)} ${rel} (${buf.length} B raw / ${gz} B gzip)`);
  if (label === "app.wasm") {
    wasmSummary = `${rel}=${buf.length} B raw / ${gz} B gzip`;
  }
}
const countFiles = (dir) => {
  let n = 0;
  for (const ent of fs.readdirSync(dir, { withFileTypes: true })) {
    n += ent.isDirectory() ? countFiles(path.join(dir, ent.name)) : 1;
  }
  return n;
};
console.log(`==> Done: ${distDir} ready (${countFiles(distDir)} files, ${wasmSummary})`);
NODE_EOF
