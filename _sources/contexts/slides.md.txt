# Presentation Context

The slides context is used when creating presentations. Content in this context typically appears in reveal.js slides or PowerPoint presentations.

## Key Macros

### Slide Creation
```markdown
\newslide{title}
    Creates a new slide
    Args:
        title: Title of the slide

\newslide{title}{attrs}
    Creates a new slide with Reveal section attributes (HTML slides).
    Args:
        title: Title of the slide
        attrs: Space-separated attributes, e.g. data-background="…" or .scrollable

\section{title}
    Creates a section-divider slide (title only).
    Args:
        title: Section heading

\section{title}{attrs}
    Section-divider slide with Reveal attributes (HTML slides).
    Args:
        title: Section heading
        attrs: Space-separated attributes, e.g. data-background-color="…" or data-state="…"
    If attrs is empty and sectionSlideBackground is defined, that default is used
    (Trent decks set data-state="trent-section" for a CSS gradient backdrop).
```

### JavaScript: content scripts vs Reveal setup

Two separate concerns (do not mix them):

| Track | Role | Where it runs | Authoring |
|-------|------|---------------|-----------|
| **A — Content scripts** | Interactive widgets in figures / body | All HTML outputs (slides, notes, notebooks) | `\includescript{relpath}` under `scriptsDir` |
| **B — Reveal setup & backgrounds** | Deck chrome and full-bleed backdrops | Reveal HTML slides only | `slide_setup` frontmatter; `\newslide{…}{data-background…}`; `\section{…}{attrs}` |

**Rule of thumb:** if the interaction still makes sense without Reveal, it is Track A. If it is “behind the deck” or “this slide’s backdrop,” it is Track B.

#### Track A — `\includescript`

```markdown
\includescript{ballworld/ballworld.js}
```

Emits `<script src="…/scriptsDir/…">` in HTML formats; no-op in TeX/PPTX. Prefer this over hand-written `<script>` tags in snippets. GPP `\ifndef` once-guards only accept `[A-Za-z0-9_]`, so wrap loaders in alphanumeric defines (e.g. `\ifndef{ballworldJs}`), not path-shaped names.

#### Track B — `slide_setup` and backgrounds

Optional frontmatter (filename under lamd `includes/`):

```yaml
slide_setup: slide-setup-ambient.html
```

When set, the slides makefile passes `--include-after-body` so the fragment runs **after** `Reveal.initialize` (correct place for Reveal API / ambient animation). Leave unset for most decks — default `slidesheader` stays for MathJax / figure-animate only.

Per-slide backgrounds use Reveal `data-background*` on the section:

```markdown
\newslide{Title}{data-background-image="diagrams/bg.svg"}
\includeplotly{plots/myplot}{100%}{100%}
```

Full-bleed class-test countdown (slides HTML only; notes get a short placeholder):

```markdown
\classtimer{10:00}
\classtimer{900}
\classtimer{1:30:00}
\classtimertitled{10:00}{Quiz 2}
```

This loads `\scriptsDir/timer/index.html?duration=…` as an interactive Reveal background iframe (Start / Pause / Reset, flashes when finished).

**Clash policy:** a slide with its own `data-background*` wins; deck ambient from `slide_setup` should yield/pause on that slide. Reference: `lamd/includes/slide-setup-ambient.html`.

**Pitfall:** YAML frontmatter `background:` is a *layout numbering* field, not a visual slide background.

#### Lecture time allocation (compiled plan)

Separate from live countdowns: declare **how long each block should take**, and compile a single plan table. Do **not** use `\classtimer` / `\classtimertitled` as an agenda.

```markdown
\sessionstart{10:05}
\sessionlength{110}

\timeplan

\subsection{Quiz 3}
\blocktime{10}{Quiz 3}{timer}

###{Exponential family}
\blocktime{20}{Exponential family}
```

| Macro | Role |
|-------|------|
| `\sessionstart{HH:MM}` | Optional wall-clock origin for derived Clock column |
| `\sessionlength{minutes}` | Optional budget; build warns if `\blocktime` minutes sum past it |
| `\blocktime{mins}{label}` | Allocation only — no Reveal timer slide |
| `\blocktime{mins}{label}{timer}` | Same, plus emit `\classtimertitled` at the **block start** clock (needs `\sessionstart`) |
| `\timeplan` | **Only** emission anchor for the compiled Clock\|Mins\|Block table |

Contract: allocations are data; the plan appears only where you put `\timeplan`; live timers are opt-in via `{timer}`. Without `\sessionstart`, a `timer` flag warns and skips the overlay.

Full guide: {doc}`../guides/lecture-time-plans`.

#### Typography (font size)

Deck-wide and per-slide text size for **Reveal HTML** (CIP-0014). Notes / notebooks / PPTX ignore these settings in v1.

**Deck-wide** (parallel to `talktheme`):

```yaml
talkfontsize: small   # medium (default) | smaller/xs | small/sm | large/lg | larger/xl
```

Unset defaults to `medium` (no change from Reveal’s usual base). Lamd always attaches package CSS (`slide-fonts.css` + a scale override) alongside `talkcss`.

**Per-slide** (parallel to `.scrollable`), on `\newslide` / `\section` attrs:

```markdown
\newslide{ELBO derivation}{.font-sm}
\newslide{Key takeaway}{.font-lg}
\newslide{References}{.scrollable .font-sm}
\section{Appendix}{.font-xs}
\newslide{Sparse}{\slidefont{lg}}
```

| Class / token | Scale vs current deck base |
|---------------|----------------------------|
| `.font-xs` / `xs` / `smaller` | 0.70 |
| `.font-sm` / `sm` / `small` | 0.85 |
| `.font-md` / `md` / `medium` | 1.00 |
| `.font-lg` / `lg` / `large` | 1.15 |
| `.font-xl` / `xl` / `larger` | 1.30 |

**Precedence:** per-slide `.font-*` overrides deck `talkfontsize`; otherwise the deck token applies; otherwise `medium`. Use one size class per slide. `\subsection` does not take attrs in v1 — put size on `\newslide` or `\section`.

Demo: `demos/cip0014-slide-fonts.html`.

### Content Control
```markdown
\slides{content}
    Specifies content that only appears in slides
    Args:
        content: Slide-specific content, often bullet points
```

### Animation Control
```markdown
\fragment{text}{type}
    Creates animated elements in reveal.js
    Args:
        text: Content to animate
        type: Animation type (e.g., 'fade-in', 'grow')

\fragmentindex{text}{type}{index}
    As above, with an explicit step number. Use this one inside a table cell.

\fragmentdiv{contents}{number}{style}
    A block that appears at a step. Not for table cells.
```

Outside Reveal and manim, fragments show their contents straight away.

### Presenter Notes
```markdown
\speakernotes{text}
    Adds notes visible only to the presenter
    Args:
        text: Notes for the presenter
```

### Frame Animations (`\startanimation`, `\newframe`, `\endanimation`)

The frame animation system creates multi-step figure sequences in HTML slides: a range
slider and previous/next buttons let the audience step through frames. Other output formats
show all frames without interactive controls.

This is distinct from reveal.js `\fragment{}` animations (bullet-by-bullet reveal on a
single slide).

#### Macro reference

```markdown
\startanimation{group}{start}{finish}{name}
    Opens an animation sequence and renders interactive controls (HTML only).
    Args:
        group: Unique identifier shared by all frames in this sequence. Must match
               the `name` argument of every `\newframe` in the sequence — JavaScript
               uses this value as the CSS class to find frames.
        start: Minimum slider value (typically 0 or 1).
        finish: Maximum slider value. Should equal start + (number of frames − 1)
                when using consecutive numbering.
        name: Human-readable title shown beside the controls and used as the
              container's ARIA label. May be empty if you use the three-argument form
              via `\startslides{group}{start}{finish}`.

\newframe{contents}{name}{style}
    Adds one frame to the current animation sequence.
    Args:
        contents: Frame content (diagrams, text, etc.).
        name: CSS class for this frame — must equal `group` from `\startanimation`.
        style: Optional inline CSS appended to the frame div (e.g. `margin-top:1em`).

\endanimation
    Closes the animation container opened by `\startanimation`.
```

#### Worked example

The pattern below matches real talk content: eight frames numbered 0–7, all sharing the
same `group` class:

```markdown
\startanimation{correlated_velocities}{0}{7}{Correlated velocity samples}

\newframe{\includediagram{\diagramsDir/ml/correlated_velocities000}{\width}}{correlated_velocities}{}
\newframe{\includediagram{\diagramsDir/ml/correlated_velocities001}{\width}}{correlated_velocities}{}
\newframe{\includediagram{\diagramsDir/ml/correlated_velocities002}{\width}}{correlated_velocities}{}
\newframe{\includediagram{\diagramsDir/ml/correlated_velocities003}{\width}}{correlated_velocities}{}
\newframe{\includediagram{\diagramsDir/ml/correlated_velocities004}{\width}}{correlated_velocities}{}
\newframe{\includediagram{\diagramsDir/ml/correlated_velocities005}{\width}}{correlated_velocities}{}
\newframe{\includediagram{\diagramsDir/ml/correlated_velocities006}{\width}}{correlated_velocities}{}
\newframe{\includediagram{\diagramsDir/ml/correlated_velocities007}{\width}}{correlated_velocities}{}

\endanimation
```

#### JavaScript dependency

HTML slide builds load `figure-animate.js` from the slides header template
(`lamd/includes/slides-header.html`):

```html
<script src="https://inverseprobability.com/assets/js/figure-animate.js"></script>
<script>
  /* lamdFrameIndex, lamdSetDivs, lamdPlusDivs — see slides-header.html */
</script>
```

Reference implementation:
[figure-animate.js](https://github.com/lawrennd/jekyll-theme/blob/main/assets/js/figure-animate.js)

The library exposes `showDivs(n, group)` with **1-based** frame indices. LaMD slide
content typically uses **0-based** slider ranges (`\startanimation{group}{0}{4}` for five
frames). The header shim maps slider values to frame indices:

`frameIndex = sliderValue - min + 1`

| Function | Called from | Purpose |
|----------|-------------|---------|
| `showDivs(n, group)` | Init script | Show frame *n* (1-based), hide others with class `group` |
| `lamdSetDivs(group)` | Range slider | Read slider value, map to 1-based index, call `showDivs` |
| `lamdPlusDivs(delta, group)` | Prev/next buttons | Step slider within min/max, then call `showDivs` |

Initialization runs on `DOMContentLoaded` and calls `showDivs(1, group)` so the first
frame matches the slider at its minimum value.
If the script fails to load, lamd degrades gracefully: controls are hidden, the first
frame is shown, and a `[lamd] figure-animate.js not loaded` warning appears in the browser
console.

#### HTML output structure

Each animation sequence renders a container with stable attributes for styling, testing,
and scripting:

| Attribute / element | Purpose |
|---------------------|---------|
| `id="animation-{group}"` | Unique container id |
| `class="lamd-animation"` | Shared class for all animation containers |
| `data-animation-group="{group}"` | Programmatic lookup |
| `role="region"` + `aria-label` | Landmark for assistive technology |
| `.animation-controls` | Wrapper around slider and buttons |
| `data-animation-frame` on each frame | Per-frame identification |

#### Format-specific behaviour

| Format | `\startanimation` | `\newframe` | `\endanimation` |
|--------|-------------------|-------------|-----------------|
| **HTML slides** | Full interactive controls + JS init | Frame div with show/hide class | Closes container |
| **Notes** | Prints `**Animation sequence: {name}**` | Emits frame content | No-op |
| **IPynb** | No-op (HTML macros included, then overridden) | Emits frame content | No-op |
| **TeX / PDF slides** | No-op | Emits frame content (each Beamer frame) | No-op |
| **PPTX** | No-op | Emits frame content | No-op |

In non-HTML formats every frame appears in document order. Authors should write frames
so they read sensibly when shown sequentially (e.g. with diagram captions or brief labels).

#### Accessibility

HTML animations follow [WCAG 2.1](https://www.w3.org/TR/WCAG21/) guidance for interactive
controls:

- **Container**: `role="region"` with `aria-label` set from the `\startanimation` title.
- **Slider**: `aria-label`, `aria-valuemin`, `aria-valuemax`, and `aria-valuenow`.
- **Buttons**: `aria-label="Previous frame"` / `"Next frame"`.
- **Frames**: `role="img"` with `aria-label` from the frame `name` parameter.

Keyboard access uses native control behaviour: Tab to reach the slider and buttons; arrow
keys adjust the range input when it has focus. Provide a descriptive `\startanimation`
title so screen-reader users understand the sequence purpose.

Because every frame currently shares the same `name` class (and thus the same
`aria-label`), put the meaningful description in the visible frame content where possible.

#### Troubleshooting

| Symptom | Likely cause | What to check |
|---------|--------------|---------------|
| Controls appear but frames do not change | `\newframe` `name` ≠ `\startanimation` `group` | Use the same identifier on every frame |
| Slider at left/right shows wrong frame | 0-based slider passed directly to 1-based `showDivs` | Rebuild with current lamd (uses `lamdSetDivs` shim in `slides-header.html`) |
| `[lamd] figure-animate.js not loaded` in console | Script blocked or offline build | Confirm `slides-header.html` is included; check network tab |
| Only first frame visible, no controls | Expected degradation without JS | Enable JavaScript, or rely on noscript/fallback (first frame only) |
| Empty animation area | No `\newframe` calls before `\endanimation` | Add at least one frame between start and end |
| Top slider stops before last frame (nested animations) | `\startanimation` `{finish}` smaller than outer frame count | Set `{finish}` to last index (e.g. six outer frames → `{0}{5}`); count only frames with the outer `group` class |
| Frames flash all at once briefly | Race before `DOMContentLoaded` init | Normal; init hides non-active frames once JS runs |

#### Related macros

```markdown
\fragment{text}{type}
    Reveal.js fragment animation on a single slide (fade-in, grow, etc.) — not frame sequences.

\startslides{group}{start}{finish}
    Shorthand for `\startanimation{group}{start}{finish}` without a display title.
```

### Additional Display Controls

```markdown
\slidesmall{block}
    Makes content smaller in slides only
    Args:
        block: Content to reduce in size

\slidenotes{slidetext}{notetext}
    Different content for slides vs notes
    Args:
        slidetext: Content for slides
        notetext: Content for notes
```

## Example Usage

```markdown
\ifndef{machineLearningIntro}
\define{machineLearningIntro}

\newslide{Introduction to Machine Learning}

\slides{
* Supervised Learning
* Unsupervised Learning
* Reinforcement Learning
}

\fragment{Deep Learning}{fade-in}

\speakernotes{
Remember to mention real-world applications for each type
}

\endif
```

## Output Formats

- reveal.js presentations (HTML)
- PowerPoint (PPTX)
- Beamer PDF (`slidespdf: True`, or `maketalk talk.md --format slides --to pdf`)

### Slides PDF (CIP-0017)

Frontmatter `slidespdf: True` includes `${BASE}.slides.pdf` in `make all` once lynguine `extract_all` knows the flag. Until then, build it explicitly:

```bash
maketalk talk.md --format slides --to pdf
```

`maketalk talk.md --to pdf` builds both the notes PDF and the slides PDF.

The slides PDF is Beamer, one frame per `\newslide`. Reveal attributes (`.scrollable`, `.font-sm`, `data-background*`) are ignored. Notes-only `\notes{}` content is dropped. The PDF is copied to `slidesdir` as `{prefix}{base}.slides.pdf`. `flags post` also emits Jekyll `pdfslides` metadata so lecture pages can link the file.

FoilTeX is not a LaMD engine. Compare reconstructed courses on content, not 2006 chrome.

## Tips

1. Keep slide content concise
2. Use fragments for building complex ideas
3. Include speaker notes for important points
4. Consider both HTML and PPTX output when formatting
5. For multi-frame diagrams, use `\startanimation`/`\newframe`/`\endanimation` and repeat
   the same `group` class on every frame (see Frame Animations above)
6. Put figure widgets behind `\includescript`; put Reveal chrome / ambient animation in
   `slide_setup` (see JavaScript tracks above) — do not put deck setup in `slidesheader`

### How PPTX arranges a slide

PowerPoint decks follow the Reveal slides: what sits under one title in Reveal stays under that title, and what Reveal puts in the speaker notes goes in the PowerPoint notes. Pandoc would otherwise start an untitled slide after every picture or table, so `includes/pptx-slide-layout.lua` rearranges each slide first (CIP-001D).

| On the slide | In PowerPoint |
|---|---|
| Text, then a figure | Text on the left, figure on the right |
| A picture, then one paragraph | The paragraph goes underneath the picture |
| A figure with other text after it | Text on the left, figure on the right |
| Two figures | Side by side |
| `\columns` | Two columns; text before or after joins a column that has no figure |
| `\threeColumns` | Two columns, then the third on a second slide |
| `\newframe` animation frames | One slide per frame, with any other text repeated |
| Anything else with several figures | One slide per figure |

Where one slide becomes several, each has the title. `\figure` and `\table` captions, `\speakernotes` and `\narration` go in the speaker notes, where maths shows as its LaTeX source.

Maths in a table shows as plain text (`λ`, `x²`, `a/b`), because pandoc writes a file PowerPoint cannot open cleanly if it is left as an equation. The same applies to maths in a slide title with pandoc older than 3.5.

Equation environments such as `align` work with or without `$$` around them. An equation pandoc cannot convert shows as its LaTeX source.

Any `.potx` used as a template must hold at least one slide, and needs layouts named "Title Slide" (with subtitle and date placeholders), "Section Header", "Title and Content", "Two Content", "Comparison", "Content with Caption" and "Blank". It must have one slide master and no handout master, tags, comments or custom data: pandoc leaves broken links to them, and PowerPoint will not open the deck. `scripts/repair_reference_potx.py` shows how the bundled Cambridge and Judge exec templates were brought into line.

Pictures inside a list item or `\slidesincremental` are dropped by pandoc. Leave a blank line and no indent before a figure that follows a list.

### Tables

Write tables as markdown pipe tables, inside `\table{contents}{caption}{label}`. They then work in Reveal, slide PDFs, PowerPoint, notes, Word and notebooks. A raw HTML `<table>` works only in HTML.

```markdown
\table{\include{_ai/includes/embodiment-factors-computer-human-table.md}}{The caption.}{embodiment-factors-table}
```

In Reveal and PowerPoint the caption goes in the speaker notes. In a slide PDF it is printed under the table, as `\figure` captions are.

Rules that hold for pandoc 2.19 to 3.9:

| Do | Because |
|---|---|
| Leave a blank line before the table, or put it in `\table` | Straight after a line of text it is read as part of the paragraph |
| Keep each row on one source line | A newline starts a new row. That rules out `\linebreak` and `\includejpg` in a cell |
| Use `\includediagram`, or `\includeimg{file.jpg}{width}`, for pictures | `\includejpg`, `\includepng` and `\aligncenter` write a block, and pandoc empties a cell that holds one |
| Use `\fragmentindex`, not `\fragmentdiv`, in a cell | The same: the cell comes out empty in Reveal |
| Put pictures in the header row | In a slide PDF, widths are a share of the column there, but of the whole slide in other rows |
| Put a word beside each picture | PowerPoint tables cannot hold pictures, so pandoc drops them |
| Set the number of dashes under each heading to the column widths you want | Once any expanded row is longer than 72 characters, pandoc uses the dashes as relative widths |

In a notes PDF, use `\table` rather than `\figure` around a pipe table.

### Colored math in PPTX

PowerPoint output converts display math through pandoc's TeX→OMML converter. That path
does not support LaTeX `\color{...}{...}` inside `$$...$$` blocks. If color commands
reach pandoc unchanged, the build emits a warning such as:

```text
[WARNING] Could not convert TeX math '... {\color{red}{w_0}} ...', rendering as TeX
```

and the equation may not render correctly in PowerPoint.

For PPTX builds, `talk-macros-pptx.gpp` therefore no-ops color at the gpp stage:

- `\color{name}{text}` → `text`
- `\colorred{...}`, `\colorblue{...}`, and the other `\color*` wrapper macros → content only

Colored math is preserved in HTML slides (MathJax), PDF/LaTeX, and notes. Authors who
need color emphasis in PowerPoint should rely on diagram colors or surrounding slide
text rather than math-mode `\color`.

The same no-op pattern applies when `blackAndWhite` is set in `color-scheme.gpp` for
other formats; PPTX always strips math color regardless of that flag.

