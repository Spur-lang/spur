#!/usr/bin/env bash
# Reproducible static site build for https://spur-lang.org.
# Compiles website/app/*.spur -> website/dist/spur_site.wasm, runs `spur doc`
# for stdlib API docs, renders PACKAGES.md & BACKEND_MATRIX.md, and copies assets.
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

"$SPUR3_BIN" build --target wasm --dts -o "$DIST_DIR/spur_site.wasm" "${app_sources[@]}"
wasm_bytes="$(wc -c < "$DIST_DIR/spur_site.wasm" | tr -d ' ')"
echo "    compiled spur_site.wasm (${wasm_bytes} bytes)"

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

echo "==> Done: $DIST_DIR ready ($(find "$DIST_DIR" -type f | wc -l | tr -d ' ') files, spur_site.wasm=${wasm_bytes} B)"
