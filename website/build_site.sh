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

# 6. Render docs/PACKAGES.md & docs/BACKEND_MATRIX.md with responsive mobile nav + shared spur-theme toggle
render_md_page() {
  local src_md="$1" out_html="$2" page_title="$3"
  [[ -f "$src_md" ]] || return 0
  cp "$src_md" "$DIST_DIR/docs/$(basename "$src_md")"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$src_md" "$out_html" "$page_title" <<'PY_EOF'
import html, posixpath, re, sys
src_path, out_path, title = sys.argv[1], sys.argv[2], sys.argv[3]
lines = open(src_path, encoding="utf-8").read().splitlines()
doc_css = (
    "<style>"
    ".doc-nav-row{display:flex;flex-wrap:wrap;align-items:center;justify-content:space-between;gap:0.65rem;padding-top:0.7rem;padding-bottom:0.7rem;min-height:var(--header-h)}"
    ".doc-nav-links{display:flex;flex-wrap:wrap;align-items:center;gap:0.4rem 1rem;font-size:0.9rem}"
    ".doc-nav-links a{color:var(--muted);font-weight:550;white-space:nowrap;padding:0.25rem 0}"
    ".doc-nav-links a:hover{color:var(--text);text-decoration:none}"
    ".doc-nav-right{display:flex;align-items:center;gap:0.65rem;flex-wrap:wrap}"
    ".doc-main{padding:clamp(1.75rem,4vw,3rem) 0 4rem;overflow-wrap:anywhere}"
    ".doc-main h1{font-size:clamp(1.75rem,5vw,2.5rem);margin-bottom:0.85rem}"
    ".doc-main h2{margin-top:2rem;margin-bottom:0.6rem}"
    ".doc-main hr{border:0;border-top:1px solid var(--border);margin:1.75rem 0}"
    ".doc-main pre.code-block{border:1px solid var(--border);border-radius:var(--radius-sm);margin:1rem 0}"
    "@media(max-width:640px){.doc-nav-row{gap:0.5rem;padding:0.6rem 16px}.doc-nav-links{width:100%;order:3;padding-top:0.45rem;border-top:1px solid var(--border);gap:0.35rem 0.9rem;font-size:0.86rem}}"
    "</style>"
)
theme_init = (
    "<script>(function(){try{var t=localStorage.getItem('spur-theme');"
    "if(t==='light'||t==='dark'){document.documentElement.dataset.theme=t;document.documentElement.setAttribute('data-spur-theme',t);}"
    "}catch(e){}})();</script>"
)
theme_toggle_js = (
    "<script>(function(){var b=document.getElementById('doc-theme-btn');if(!b)return;"
    "var sync=function(){var light=document.documentElement.dataset.theme==='light';"
    "b.setAttribute('aria-label',light?'Switch to dark theme':'Switch to light theme');"
    "b.textContent=light?'Dark':'Light';};sync();"
    "b.addEventListener('click',function(){var next=document.documentElement.dataset.theme==='light'?'dark':'light';"
    "document.documentElement.dataset.theme=next;document.documentElement.setAttribute('data-spur-theme',next);"
    "try{localStorage.setItem('spur-theme',next);}catch(e){}sync();});})();</script>"
)
out = [
    "<!doctype html><html lang='en'><head><meta charset='utf-8'>",
    "<meta name='viewport' content='width=device-width,initial-scale=1'>",
    f"<title>{html.escape(title)} | Spur Docs</title>",
    "<link rel='icon' href='../assets/favicon.svg' type='image/svg+xml'>",
    theme_init,
    "<link rel='stylesheet' href='../tokens.css'><link rel='stylesheet' href='../styles.css'>",
    doc_css,
    "</head><body>",
    "<header class='site-header'><div class='container doc-nav-row'>",
    "<a class='brand' href='../' aria-label='Spur home'><img class='brand-lockup brand-lockup-dark' src='../assets/spur-lockup-dark.svg' alt='Spur' height='28'><img class='brand-lockup brand-lockup-light' src='../assets/spur-lockup-light.svg' alt='Spur' height='28'></a>",
    "<nav class='doc-nav-links' aria-label='Documentation'><a href='../'>Home</a><a href='index.html'>Stdlib API</a><a href='packages.html'>Packages</a><a href='backend-matrix.html'>Backend Matrix</a></nav>",
    "<div class='doc-nav-right'><button id='doc-theme-btn' type='button' class='copy-btn'>Light</button></div>",
    "</div></header><main class='doc-main'><div class='container'>",
]
def resolve_link(m):
    label, href = m.group(1), m.group(2)
    if re.match(r"^https?://", href):
        return f"<a href='{href}' target='_blank' rel='noopener noreferrer'>{label}</a>"
    if href.startswith("#"):
        return f"<a href='{href}'>{label}</a>"
    repo_rel = posixpath.normpath(posixpath.join("docs", href))
    gh_url = f"https://github.com/Spur-lang/spur/blob/main/{repo_rel}"
    return f"<a href='{gh_url}' target='_blank' rel='noopener noreferrer'>{label}</a>"

def inline_fmt(s):
    s = s.replace(" \u2014 ", ": ").replace("\u2014", " - ")
    s = html.escape(s)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"\[([^\]]+)\]\(([^)\s]+)\)", resolve_link, s)
    return s
in_code = False
in_table = False
for line in lines:
    if line.startswith("```"):
        if in_table:
            out.append("</tbody></table></div>"); in_table = False
        out.append("</code></pre>" if in_code else "<pre class='code-block'><code>")
        in_code = not in_code
        continue
    if in_code:
        out.append(html.escape(line))
        continue
    if line.startswith("|") and line.endswith("|"):
        cells = [c.strip() for c in line.strip("|").split("|")]
        if all(re.fullmatch(r":?-{2,}:?", c) for c in cells):
            continue
        if not in_table:
            out.append("<div class='table-scroll table-wrap'><table><thead><tr>" + "".join(f"<th>{inline_fmt(c)}</th>" for c in cells) + "</tr></thead><tbody>")
            in_table = True
        else:
            out.append("<tr>" + "".join(f"<td>{inline_fmt(c)}</td>" for c in cells) + "</tr>")
        continue
    if in_table:
        out.append("</tbody></table></div>"); in_table = False
    if re.fullmatch(r"\s*-{3,}\s*", line): out.append("<hr>")
    elif line.startswith("### "): out.append(f"<h3>{inline_fmt(line[4:])}</h3>")
    elif line.startswith("## "): out.append(f"<h2>{inline_fmt(line[3:])}</h2>")
    elif line.startswith("# "): out.append(f"<h1>{inline_fmt(line[2:])}</h1>")
    elif line.startswith("- "): out.append(f"<p>&bull; {inline_fmt(line[2:])}</p>")
    elif line.startswith("> "): out.append(f"<p class='install-note'>{inline_fmt(line[2:])}</p>")
    elif line.strip(): out.append(f"<p>{inline_fmt(line)}</p>")
if in_code: out.append("</code></pre>")
if in_table: out.append("</tbody></table></div>")
out.append(f"</div></main>{theme_toggle_js}</body></html>")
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
