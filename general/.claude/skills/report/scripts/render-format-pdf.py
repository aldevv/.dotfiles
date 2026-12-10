"""Turn format-example.md into renderable markdown and escape <placeholders> outside
code spans so the HTML step keeps them.
  pdf mode (default): each fenced example becomes a boxed pandoc div (`.term`), for the PDF.
  --mdp: each example is unfenced between horizontal rules, for plain renderers like mdp.
Usage: render-format-pdf.py [--mdp] <in.md> <out.md>"""
import re
import sys

args = sys.argv[1:]
mdp = args[0] == "--mdp"
src, dst = args[-2], args[-1]
text = open(src).read()


def box(match):
    body = re.sub(r"^## ", "### ", match.group(1), flags=re.M)
    if mdp:
        return "\n---\n\n" + body + "\n\n---\n"
    return "\n::: {.term}\n" + body + "\n:::\n"


text = re.sub(r"```\n(.*?)\n```", box, text, flags=re.S)
parts = re.split(r"(`[^`\n]*`)", text)
for i in range(0, len(parts), 2):
    parts[i] = re.sub(r"<([^>\n]*)>", r"&lt;\1&gt;", parts[i])
open(dst, "w").write("".join(parts))
