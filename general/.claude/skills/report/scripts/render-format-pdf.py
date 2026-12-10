"""Turn format-example.md into renderable markdown: each fenced example becomes a
boxed div of real markdown, and <placeholders> outside code spans are escaped so
the HTML step keeps them. Usage: render-format-pdf.py <in.md> <out.md>"""
import re
import sys

src, dst = sys.argv[1], sys.argv[2]
text = open(src).read()


def box(match):
    body = re.sub(r"^## ", "### ", match.group(1), flags=re.M)
    return "\n::: {.term}\n" + body + "\n:::\n"


text = re.sub(r"```\n(.*?)\n```", box, text, flags=re.S)
parts = re.split(r"(`[^`\n]*`)", text)
for i in range(0, len(parts), 2):
    parts[i] = re.sub(r"<([^>\n]*)>", r"&lt;\1&gt;", parts[i])
open(dst, "w").write("".join(parts))
