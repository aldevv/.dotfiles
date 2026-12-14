#!/usr/bin/env bash
# Renders the HTML report to a PDF next to it. Photos are downloaded first and embedded,
# because car sites often refuse hotlinked images.
set -euo pipefail
html=$(realpath "$1")
pdf=${html%.html}.pdf
chrome=$(command -v google-chrome || command -v chromium || echo /opt/google/chrome/chrome)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

python3 -I - "$html" "$work/report.html" <<'PY'
import base64, re, sys, urllib.request
src, dest = sys.argv[1:]
UA = "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131 Safari/537.36"

def embed(match):
    url = match.group(2)
    try:
        req = urllib.request.Request(url, headers={"User-Agent": UA, "Referer": url})
        with urllib.request.urlopen(req, timeout=20) as resp:
            kind = resp.headers.get_content_type()
            data = resp.read()
        return f'{match.group(1)}data:{kind};base64,{base64.b64encode(data).decode()}"'
    except Exception as e:
        print(f"photo not loaded: {url[:100]} ({e})", file=sys.stderr)
        return match.group(0)

html = open(src, encoding="utf-8").read()
open(dest, "w", encoding="utf-8").write(re.sub(r'(<img[^>]*?src=")(https?://[^"]+)"', embed, html))
PY

"$chrome" --headless=new --user-data-dir="$work/profile" --no-pdf-header-footer --virtual-time-budget=10000 \
	--print-to-pdf="$pdf" "file://$work/report.html" >/dev/null 2>&1
[ -s "$pdf" ] && echo "$pdf"
