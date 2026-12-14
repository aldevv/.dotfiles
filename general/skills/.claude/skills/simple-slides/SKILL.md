---
name: simple-slides
description: Build a single-file local HTML step-by-step guide that slides like a presentation (arrow keys, swipe, Back/Next, progress bar, copy buttons on code, light/dark), opened in the browser. Use for "/simple-slides", "simple slides", "make slides for this", "turn this plan/checklist/runbook into slides", "a guide I can slide through in the browser", or any slides request with no .pptx, hosted/shared, or Figma mention (this is the default). Not for a .pptx file (use pptx), a shared or hosted deck on claude.ai (use the Artifact slides type), or Figma slides (use figma-use-slides).
argument-hint: "[source file or topic] [output dir, default ./slides]"
---

# simple-slides

Turns a plan, checklist, or topic into one self-contained `index.html` deck. No build step, no dependencies, works offline from `file://`.

## Steps

1. **Pick the source.** A file the user named, the conversation's content, or the topic they gave. Read the source fully before writing slides.
2. **Pick the output dir** (`<dir>` below). Default `./slides`; use the dir the user named instead.
3. **Create or reuse the file.**
   - New deck: `mkdir -p <dir> && cp ~/skills/.claude/skills/simple-slides/references/template.html <dir>/index.html`, then replace the `<title>` and delete the 3 sample `<section>` blocks.
   - Existing deck: read it first and edit only its `<section>` blocks.
   - Never edit `<style>`, `<nav>`, or `<script>`.
4. **Write the slides.** Rules:
   - Title slide: `<span class="tag">` (e.g. `Guide`), one `<h1>`, a one-line purpose, and a `<p class="muted">` hint about arrows/swipe.
   - Content slides: `<span class="tag">`, then one `<h2>`, then the body. Tags are short labels like `Overview`, `Step 2`, `Part 1 of 3 &middot; optional`.
   - One idea per slide, 3 to 7 list items. Split a longer step into part 1 / part 2 slides with the same tag; a slide taller than the screen scrolls, which reads badly.
   - Steps go in `<ol>`, facts in `<ul>`, comparisons and decisions in `<table>`. Use `<b>` for the single key word, `<p class="muted">` for side notes.
   - End a step with `<div class="check">` (how to verify it worked) when there is something to verify; use `<div class="warn">` for the one easy mistake. The CSS adds the "Check:" / "Careful:" labels, don't type them.
   - Anything the reader will paste (commands, config lines) goes in its own `<pre><code>` block, which gets a Copy button automatically. Short values that are read, not pasted, go in inline `<code>`. Escape `<`, `>`, `&` in HTML text.
   - Last slide: wrap-up, or what to do if something breaks.
   - Plain, short wording. No emojis. No em-dashes.
5. **Open command.** Used by both the Makefile and step 7, with `<dir>` filled in:
   ```sh
   if command -v xdg-open >/dev/null; then (xdg-open <dir>/index.html >/dev/null 2>&1 &); else open <dir>/index.html; fi
   ```
6. **Makefile (only if asked, or a Makefile already exists).** Add an `open` target whose recipe is `@` plus the open command. Recipe lines need a real tab: write with `printf` and confirm with `cat -A` (tabs show as `^I`).
7. **Verify.** `grep -c '<section>' <dir>/index.html` (each section sits on its own line, so this is the slide count). Then run the open command once. If there is no display (no `$DISPLAY` / `$WAYLAND_DISPLAY` on Linux), skip opening. Report the slide count and the absolute path.

## Template features (already built in, don't re-add)

- Keys: Right / Space / PageDown next, Left / PageUp back, Home / End. Ignored while a button has focus or a modifier key is held.
- Swipe left/right on touch screens.
- Copy button on every `<pre><code>` block (clipboard API, with a fallback for browsers that block it on `file://`).
- URL hash tracks the slide (`#5`), so a reload stays on the same slide.
- Light and dark theme from the OS setting; mobile layout under 560px.

Not supported: images, speaker notes, print/PDF layout.
