#!/usr/bin/env bash
# Reproducible static site build for https://spur-lang.org.
# Compiles website/app/*.spur -> website/dist/spur_site.wasm, optionally runs
# wasm-opt -Oz with Node RC verification, runs `spur doc` for stdlib API docs,
# renders PACKAGES.md & BACKEND_MATRIX.md, and copies assets.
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

verify_wasm_in_node() {
  local wasm_path="$1"
  node --input-type=module - "$wasm_path" <<'NODE_EOF'
import fs from "node:fs";

const wasmPath = process.argv[2];
const bytes = fs.readFileSync(wasmPath);
const decoder = new TextDecoder("utf-8");
let raw = null;
const env = {
  print_text: (s, n) => raw && console.log(decoder.decode(new Uint8Array(raw.memory.buffer, s, n))),
  print_int: (v) => console.log(String(v)),
};
const { instance } = await WebAssembly.instantiate(bytes, { env });
raw = instance.exports;
const call = (name, ...args) => raw["website::app::" + name](...args);
const readStr = (handle) => {
  if (!handle) return "";
  const view = new DataView(raw.memory.buffer);
  const len = view.getUint32(handle + 12, true);
  const text = decoder.decode(new Uint8Array(raw.memory.buffer, handle + 16, len));
  if (typeof raw.spur_release === "function") raw.spur_release(handle);
  return text;
};
const assertNonEmpty = (label, text) => {
  if (typeof text !== "string" || text.length === 0) {
    throw new Error(`Expected non-empty output for ${label}`);
  }
};

let state = call("createSiteState", BigInt(bytes.byteLength));
const transition = (name, ...args) => {
  const next = call(name, state, ...args);
  if (typeof raw.spur_release === "function") raw.spur_release(state);
  state = next;
};

assertNonEmpty("badge", readStr(call("renderWasmLiveBadge", state)));
assertNonEmpty("proof", readStr(call("renderProofWalkthrough", state)));
assertNonEmpty("target", readStr(call("renderTargetInspector", state)));
assertNonEmpty("package", readStr(call("renderPackageExplorer", state)));

transition("selectProofStep", 1n);
assertNonEmpty("proof[1]", readStr(call("renderProofWalkthrough", state)));
assertNonEmpty("proofCopy", readStr(call("proofCopyText", call("currentProofStep", state))));

transition("selectTarget", 1n);
assertNonEmpty("target[1]", readStr(call("renderTargetInspector", state)));

transition("selectPackage", 2n);
assertNonEmpty("package[2]", readStr(call("renderPackageExplorer", state)));
const pkgIdx = call("currentPackageIndex", state);
assertNonEmpty("manifestCopy", readStr(call("packageManifestCopyText", pkgIdx)));
assertNonEmpty("commandsCopy", readStr(call("packageCommandsCopyText", pkgIdx)));

transition("pingLiveBadge");
assertNonEmpty("ping", readStr(call("renderWasmLiveBadge", state)));

transition("resetSite");
assertNonEmpty("reset", readStr(call("renderWasmLiveBadge", state)));

if (typeof raw.spur_release === "function") raw.spur_release(state);
const liveBlocks = typeof raw.spur_live_blocks === "function" ? raw.spur_live_blocks() : 0n;
if (liveBlocks !== 0n) {
  throw new Error(`Expected liveBlocks === 0n after release, got ${liveBlocks}`);
}
NODE_EOF
}

SPUR3_BIN="$(resolve_spur3 || true)"
if [[ -z "$SPUR3_BIN" ]]; then
  echo "error: spur3 compiler not found (set SPUR3=/path/to/spur3 or put spur3 on PATH)" >&2
  exit 1
fi

echo "==> Building spur-lang.org into $DIST_DIR using $SPUR3_BIN"
rm -rf "$DIST_DIR"
mkdir -p "$DIST_DIR/assets" "$DIST_DIR/docs"

# 1. Compile Spur interactive site UI -> website/dist/spur_site.wasm (exclude *_tests.spur)
app_sources=()
for f in "$SITE_DIR"/app/*.spur; do
  case "$(basename "$f")" in
    *_tests.spur|*_test.spur|tests.spur) continue ;;
  esac
  app_sources+=("$f")
done
if [[ "${#app_sources[@]}" -eq 0 ]]; then
  echo "error: no Spur app sources found under $SITE_DIR/app/" >&2
  exit 1
fi

# Exact website/app/site_exports.spur roots invoked by website/spur_site_host.mjs.
site_entries=(
  website::app::createSiteState
  website::app::selectProofStep
  website::app::selectTarget
  website::app::selectPackage
  website::app::pingLiveBadge
  website::app::resetSite
  website::app::currentProofStep
  website::app::currentPackageIndex
  website::app::renderWasmLiveBadge
  website::app::renderProofWalkthrough
  website::app::renderTargetInspector
  website::app::renderPackageExplorer
  website::app::proofCopyText
  website::app::packageManifestCopyText
  website::app::packageCommandsCopyText
)
entry_args=()
for entry in "${site_entries[@]}"; do
  entry_args+=(--entry "$entry")
done

"$SPUR3_BIN" build --target wasm --release --size --dts "${entry_args[@]}" -o "$DIST_DIR/spur_site.wasm" "${app_sources[@]}"
compiled_bytes="$(file_bytes "$DIST_DIR/spur_site.wasm")"
echo "    compiled spur_site.wasm (${compiled_bytes} B)"

if [[ "${SPUR_SKIP_WASM_OPT:-0}" != "1" ]] && command -v wasm-opt >/dev/null 2>&1; then
  opt_tmp="$DIST_DIR/spur_site.opt.wasm"
  if wasm-opt -Oz "$DIST_DIR/spur_site.wasm" -o "$opt_tmp"; then
    if command -v node >/dev/null 2>&1; then
      if verify_wasm_in_node "$opt_tmp"; then
        mv "$opt_tmp" "$DIST_DIR/spur_site.wasm"
        opt_bytes="$(file_bytes "$DIST_DIR/spur_site.wasm")"
        echo "    wasm-opt -Oz: ${compiled_bytes} B -> ${opt_bytes} B (verified in Node: liveBlocks === 0n)"
      else
        rm -f "$opt_tmp"
        echo "    warning: wasm-opt -Oz failed Node verification; keeping unoptimized spur_site.wasm" >&2
      fi
    else
      mv "$opt_tmp" "$DIST_DIR/spur_site.wasm"
      opt_bytes="$(file_bytes "$DIST_DIR/spur_site.wasm")"
      echo "    wasm-opt -Oz: ${compiled_bytes} B -> ${opt_bytes} B (node not found; skipped RC verification)"
    fi
  else
    rm -f "$opt_tmp"
    echo "    warning: wasm-opt -Oz failed; keeping unoptimized spur_site.wasm" >&2
  fi
else
  echo "    wasm-opt not found on PATH; skipping optional -Oz pass"
fi

# 2. Generate API docs with `spur doc` across pure-Spur stdlib modules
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

# 3. Render docs/PACKAGES.md & docs/BACKEND_MATRIX.md into website/dist/docs/
render_md_page() {
  local src_md="$1" out_html="$2" page_title="$3"
  [[ -f "$src_md" ]] || return 0
  cp "$src_md" "$DIST_DIR/docs/$(basename "$src_md")"
  if command -v python3 >/dev/null 2>&1; then
    python3 - "$src_md" "$out_html" "$page_title" <<'PY_EOF'
import html, re, sys
src_path, out_path, title = sys.argv[1], sys.argv[2], sys.argv[3]
lines = open(src_path, encoding="utf-8").read().splitlines()
out = [
    "<!doctype html><html lang='en'><head><meta charset='utf-8'>",
    "<meta name='viewport' content='width=device-width,initial-scale=1'>",
    f"<title>{html.escape(title)} — Spur Docs</title>",
    "<link rel='icon' href='../assets/favicon.svg' type='image/svg+xml'>",
    "<script>(function(){try{var t=localStorage.getItem('spur-theme');if(t==='light'||t==='dark'){document.documentElement.dataset.theme=t;}}catch(e){}})();</script>",
    "<link rel='stylesheet' href='../tokens.css'><link rel='stylesheet' href='../styles.css'></head><body>",
    "<header class='site-header'><div class='container nav-row'>",
    "<a class='brand' href='../' aria-label='Spur home'><img class='brand-lockup brand-lockup-dark' src='../assets/spur-lockup-dark.svg' alt='Spur' height='28'><img class='brand-lockup brand-lockup-light' src='../assets/spur-lockup-light.svg' alt='Spur' height='28'></a>",
    "<nav class='nav-desktop'><a href='../'>Home</a><a href='index.html'>Stdlib API</a><a href='packages.html'>Packages</a><a href='backend-matrix.html'>Backend Matrix</a></nav>",
    "</div></header><main class='section'><div class='container'>",
]
def inline_fmt(s):
    s = html.escape(s)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"\*\*([^*]+)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"\[([^\]]+)\]\((https?://[^)]+)\)", r"<a href='\2'>\1</a>", s)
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
    if line.startswith("### "): out.append(f"<h3>{inline_fmt(line[4:])}</h3>")
    elif line.startswith("## "): out.append(f"<h2>{inline_fmt(line[3:])}</h2>")
    elif line.startswith("# "): out.append(f"<h1>{inline_fmt(line[2:])}</h1>")
    elif line.startswith("- "): out.append(f"<p>&bull; {inline_fmt(line[2:])}</p>")
    elif line.startswith("> "): out.append(f"<p class='install-note'>{inline_fmt(line[2:])}</p>")
    elif line.strip(): out.append(f"<p>{inline_fmt(line)}</p>")
if in_code: out.append("</code></pre>")
if in_table: out.append("</tbody></table></div>")
out.append("</div></main></body></html>")
open(out_path, "w", encoding="utf-8").write("\n".join(out) + "\n")
PY_EOF
  fi
}

render_md_page "$REPO_ROOT/docs/PACKAGES.md" "$DIST_DIR/docs/packages.html" "Spur Packages Reference"
render_md_page "$REPO_ROOT/docs/BACKEND_MATRIX.md" "$DIST_DIR/docs/backend-matrix.html" "Spur Backend Capability Matrix"
if [[ "$docgen_ok" -eq 0 && -f "$DIST_DIR/docs/packages.html" ]]; then
  cp "$DIST_DIR/docs/packages.html" "$DIST_DIR/docs/index.html"
fi

# 4. Copy static site files, Apollo tokens, assets, installers, and GitHub Pages metadata
for file in index.html styles.css spur_app.css spur_site_host.mjs install.sh install.ps1; do
  cp "$SITE_DIR/$file" "$DIST_DIR/$file"
done
if [[ -f "$SITE_DIR/tokens.css" ]]; then
  cp "$SITE_DIR/tokens.css" "$DIST_DIR/tokens.css"
fi
cp -R "$SITE_DIR/assets/." "$DIST_DIR/assets/"
printf 'spur-lang.org\n' > "$DIST_DIR/CNAME"
: > "$DIST_DIR/.nojekyll"

wasm_bytes="$(file_bytes "$DIST_DIR/spur_site.wasm")"
wasm_gz="$(gzip_bytes "$DIST_DIR/spur_site.wasm")"
echo "    spur_site.wasm:     ${wasm_bytes} B raw / ${wasm_gz} B gzip"
if [[ -f "$DIST_DIR/spur_site.wasm.mjs" ]]; then
  mjs_bytes="$(file_bytes "$DIST_DIR/spur_site.wasm.mjs")"
  mjs_gz="$(gzip_bytes "$DIST_DIR/spur_site.wasm.mjs")"
  echo "    spur_site.wasm.mjs: ${mjs_bytes} B raw / ${mjs_gz} B gzip"
fi
echo "==> Done: $DIST_DIR ready ($(find "$DIST_DIR" -type f | wc -l | tr -d ' ') files, spur_site.wasm=${wasm_bytes} B raw / ${wasm_gz} B gzip)"
