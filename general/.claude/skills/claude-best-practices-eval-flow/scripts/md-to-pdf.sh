#!/usr/bin/env bash
# Usage: md-to-pdf.sh <report.md> [--open]
set -euo pipefail

md="$(realpath "$1")"
should_open="${2:-}"
html="${md%.md}.html"
pdf="${md%.md}.pdf"
title="$(grep -m1 '^# ' "$md" | sed 's/^# //')"

css="$(mktemp --suffix=.css)"
trap 'rm -f "$css"' EXIT
cat > "$css" <<'CSS'
body { font-family: "Inter", "Helvetica Neue", Arial, sans-serif; font-size: 10.5pt; line-height: 1.45; color: #1f2328; max-width: 100%; margin: 0; }
h1 { font-size: 20pt; border-bottom: 2px solid #1f6feb; padding-bottom: 4px; }
h2 { font-size: 14pt; margin-top: 22px; border-bottom: 1px solid #d0d7de; padding-bottom: 2px; }
h3 { font-size: 11.5pt; }
table { border-collapse: collapse; width: 100%; margin: 8px 0 14px; font-size: 9pt; page-break-inside: auto; }
tr { page-break-inside: avoid; }
th, td { border: 1px solid #d0d7de; padding: 4px 6px; vertical-align: top; text-align: left; }
th { background: #f6f8fa; }
code { font-size: 8.5pt; background: #f6f8fa; padding: 0 2px; word-break: break-all; }
pre { background: #f6f8fa; padding: 8px; overflow-x: hidden; white-space: pre-wrap; }
pre.mermaid { background: none; text-align: center; page-break-inside: avoid; }
pre.mermaid svg { max-height: 165mm; max-width: 100%; height: auto; }
@page { size: A4 landscape; margin: 12mm 12mm; }
CSS

pandoc "$md" -f gfm -t html5 --standalone --embed-resources \
  --metadata title="$title" --css "$css" \
  -V header-includes='<style>header#title-block-header{display:none}</style>' \
  -o "$html"

# Renders ```mermaid blocks in place; if the CDN is unreachable they stay as plain text.
sed -i 's#</body>#<script type="module">import m from "https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.esm.min.mjs";m.initialize({startOnLoad:false});document.querySelectorAll("pre.mermaid").forEach(e=>{e.textContent=e.textContent});await m.run({querySelector:"pre.mermaid"});</script></body>#' "$html"

chrome="$(command -v google-chrome || command -v chromium || command -v chromium-browser)"
"$chrome" --headless=new --disable-gpu --no-pdf-header-footer \
  --virtual-time-budget=15000 --print-to-pdf="$pdf" "file://$html" 2>/dev/null

echo "$pdf"
if [[ "$should_open" == "--open" ]]; then
  case "$(uname -s)" in
    Darwin) open "$pdf" ;;
    *) xdg-open "$pdf" >/dev/null 2>&1 & ;;
  esac
fi
