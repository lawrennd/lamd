# Directory paths in LaMD builds

LaMD projects declare several directory fields in `_lamd.yml`. They look interchangeable
(`slidesdir`, `diagramsdir`, …) but each answers a different question and is resolved
relative to a **different anchor**. Mixing them up is the usual cause of “the file was
built but pandoc cannot find it” failures.

This guide documents **current field semantics**. Since CIP-0010, diagram path
resolution lives in one place — `lamd/paths.py` — and is used by `mdpp`,
`dependencies`, the makefiles, and `copy_web_diagrams.sh`. The key change from the
older behaviour is that **filesystem paths and web URLs are resolved separately**:

* `diagramsdir` is **filesystem-only**. It never becomes a URL by concatenation.
* The web prefix for published HTML is resolved on its own
  (`resolve_diagrams_web` in `lamd/paths.py`), from `diagramsurl`,
  `diagramswebpath`, or the position of `diagramsdir` relative to the repo —
  see [How `\diagramsDir` is resolved](#how-diagramsdir-is-resolved).

Further background is in [CIP-0010: Unified Diagram Path Resolution](../../cip/cip0010.md).

Authoring uses the gpp macro `\diagramsDir` (set at preprocess time). Content refers to
diagrams as `\diagramsDir/ml/foo000`, which becomes a path in generated markdown
(for example `../slides/diagrams//ml/foo000.emf` for PPTX).

| Consumer | What it needs | Typical anchor |
|----------|---------------|----------------|
| **Inkscape / make** | Build `foo.emf` from `foo.svg` | cwd when `make` runs (usually `_lamd/`) |
| **pandoc** | Open the path embedded in markdown | `--resource-path` plus paths relative to cwd |
| **dependencies** | List files for makefile prerequisites | Same as make (relative to cwd) |
| **Published HTML** | Browser URL for `<img src="…">` | Web prefix resolved by `resolve_diagrams_web` (site `url` + `baseurl` plus `diagramsurl` / `diagramswebpath` / inferred path), not the filesystem |

For local builds (pptx, docx, tex, …), paths resolve from the build cwd. The web
resolution below applies only when `mdpp --to html` or `mdpp --to ipynb`.

---

## Anchor: where is the build?

Most course/talk repos use this layout:

```
project/
├── _lamd/              ← maketalk / make run here (cwd)
│   ├── _lamd.yml
│   ├── talk.md
│   └── makefile        ← generated
├── slides/             ← slide HTML outputs + diagram sources
│   └── diagrams/
│       └── ml/
│           └── foo000.svg
└── _lectures/          ← published lecture HTML (posts)
```

**Rule of thumb:** paths in `_lamd.yml` are usually written **relative to `_lamd/`**
(the build cwd), not relative to the repository root and not relative to `baseurl`.

For the layout above:

```yaml
slidesdir: ../slides/
diagramsdir: ../slides/diagrams/
```

Using `./slides/diagrams/` is wrong here: that resolves to `_lamd/slides/diagrams/`,
which is not where SVG sources live.

---

## How `\diagramsDir` is resolved

`mdpp` sets the gpp macro `-DdiagramsDir=…` from `lamd/paths.py`. Which resolver
runs depends on the output format.

**Filesystem resolution** (`resolve_diagrams_filesystem`) — used for local formats
(pptx, docx, tex, …), by `dependencies`, and by `copy_web_diagrams.sh`:

1. `--diagrams-dir` on the command line, if given (makefiles always pass
   `--diagrams-dir $(DIAGRAMSDIR)`, which therefore wins).
2. Otherwise `diagramsdir` from `_lamd.yml`, with environment variables expanded
   and the result normalised against the build cwd.

**Web resolution** (`resolve_diagrams_web`) — used for `--to html` and
`--to ipynb` only. The first match wins:

1. `--diagrams-web-dir` on the command line, if given.
2. `--diagrams-dir`, if given: the filesystem path is used as-is.
3. `diagramsurl`, if set: used **verbatim** as the full URL prefix.
   `diagramsdir` is *not* appended to it.
4. `diagramswebpath`, if set: appended to `url` + `baseurl`.
5. If `diagramsdir` resolves to a directory **inside the repo**, its path
   relative to the repo root is appended to `url` + `baseurl`
   (e.g. `slides/diagrams`).
6. Otherwise, only the **basename** of `diagramsdir` is appended to
   `url` + `baseurl` (e.g. `diagrams`).

Note the asymmetry the last two steps create: the web prefix is inferred from
where `diagramsdir` sits, but the files themselves are always copied to
`${SLIDESDIR}/diagrams/` (see `slidesdir` below). When `diagramsdir` points
outside the repo, step 6 usually guesses wrong — set `diagramswebpath` or
`diagramsurl` explicitly in that case.

---

## Field reference

### `diagramsdir`

**Purpose:** Directory containing diagram **sources and converted assets** (SVG, EMF,
PDF, PNG) that macros reference via `\diagramsDir`. It is a **filesystem path
only** — since CIP-0010 it is never treated as, or concatenated into, a URL
(`lamd/paths.py` warns if it looks like one).

**Used by:**

| Tool | How |
|------|-----|
| `mdpp` | Sets gpp `-DdiagramsDir=…`: filesystem resolution for local formats; an input to web resolution for html/ipynb (see above) |
| `dependencies` | Substitutes `\diagramsDir` when scanning `\includediagram{…}` |
| Make (`PPTXDEPS`, `DOCXDEPS`, …) | Inkscape rules build `$(DIAGRAMSDIR)/…/*.emf` from `.svg` |
| `copy_web_diagrams.sh` | The copy **source**: locates source files to copy into publish trees |

**Not the same as:** `slidesdir` (outputs, resource-path, and copy **destination**
parent), `writediagramsdir` (generated diagrams), or `baseurl` alone.

---

### `diagramsurl` (optional)

**Purpose:** Override the URL prefix used for `\diagramsDir` in HTML/ipynb.
When set, it is used **verbatim** — nothing is appended to it, and in
particular `diagramsdir` is *not* a suffix of it. Set it to the full prefix,
including the diagrams directory itself.

**Example:** site at `https://example.org/course/` with diagrams served at
`https://example.org/course/slides/diagrams/`:

```yaml
url: https://example.org/
baseurl: course/
diagramsurl: https://example.org/course/slides/diagrams/
diagramsdir: ../slides/diagrams/    # filesystem path for local builds; not part of the URL
```

If unset, the web prefix is inferred from `diagramswebpath` or from
`diagramsdir` (steps 4–6 of web resolution above).

---

### `diagramswebpath` (optional)

**Purpose:** The path segment appended to `url` + `baseurl` to form the web
prefix for `\diagramsDir`, when `diagramsurl` is not set. Use it when the
published location of the diagrams differs from what would be inferred from
`diagramsdir` — in particular when `diagramsdir` is a shared library outside
the repo.

**Example:** diagrams live in a shared library, but are published (copied)
under the course site's `slides/diagrams/`:

```yaml
url: https://example.org/
baseurl: course/
diagramsdir: $HOME/lawrennd/slides/diagrams/
diagramswebpath: slides/diagrams/
```

The web prefix becomes `https://example.org/course/slides/diagrams`, matching
the copy destination, even though the sources live outside the repo.

> **Warning:** with `diagramsdir: $HOME/…/diagrams/` and **neither**
> `diagramswebpath` **nor** `diagramsurl` set, web resolution falls back to
> the basename only. Published pages then reference
> `https://example.org/course/diagrams/…` while `copy_web_diagrams.sh` has
> copied the files to `slides/diagrams/` — the images 404. This is the most
> common cause of “diagrams missing from the published site”.

---

### `slidesdir`

**Purpose:** Where **built slide HTML** is copied (`cp … ${SLIDESDIR}/…`) and a root
for pandoc `--resource-path` (with `.` and `includes`). It is also the
**destination parent for published diagrams**: `copy_web_diagrams.sh` always
copies diagram files **to** `${SLIDESDIR}/diagrams/`, independent of how the
HTML URL prefix is inferred. (`diagramsdir`, by contrast, is the copy
**source**.)

**Used by:**

| Tool | How |
|------|-----|
| `make-slides.mk` | `cp ${BASE}.slides.html ${SLIDESDIR}/${OUT}.slides.html` |
| `make-talk-flags.mk` | `PPTXFLAGS=… --resource-path .:$(INCLUDESDIR):$(SLIDESDIR)` |
| `copy_web_diagrams.sh` | Copy destination: publish target `${SLIDESDIR}/diagrams/` under the slides tree |

**Relationship to diagrams:** In many projects, `diagramsdir` is **`slidesdir` +
`diagrams/`** (e.g. `../slides/` + `diagrams/` → `../slides/diagrams/`). That keeps
diagram assets next to slide outputs. They are still **separate keys** with separate
roles; duplicating the path in config is intentional.

**Not combined with `baseurl` for local file lookup.** `baseurl` does not appear in
makefile diagram rules or `dependencies`.

---

### `writediagramsdir`

**Purpose:** Where **generated** diagrams are written (e.g. manim, dynamic figures),
via gpp `-DwriteDiagramsDir=…`.

**Default:** `.` (often `_lamd/` itself).

**Distinct from `diagramsdir`:** `diagramsdir` is for checked-in SVG/EMF assets;
`writediagramsdir` is for outputs produced during build.

---

### `url` and `baseurl`

**Purpose:** Jekyll/GitHub Pages **site** location for published lecture pages.

**Used by:**

| Tool | How |
|------|-----|
| `mdpp` | Combined with `diagramswebpath` (or the inferred diagrams path) to form the web prefix for `\diagramsDir` when `--to html` or `--to ipynb`, unless `diagramsurl` overrides it |
| `flags post` | `edit_url` metadata for GitHub edit links |

**Not used by:** pptx/docx build, inkscape conversion, or `dependencies batch` (local
paths only).

Example from a course site:

```yaml
url: "https://mlatcl.github.io/"
baseurl: mlfc/
```

Published pages live under `https://mlatcl.github.io/mlfc/…`. That is unrelated to
`../slides/diagrams/` on disk except that you usually **copy** diagrams into the tree
that GitHub Pages serves (`copy_web_diagrams.sh` → `${SLIDESDIR}/diagrams/`).

---

### Other output directories

| Field | Role |
|-------|------|
| `postsdir` / `practicalsdir` | Destination for compiled lecture/practical HTML |
| `notesdir` | PDF notes output |
| `notebooksdir` | Jupyter notebook output |
| `snippetsdir` | `\include{…}` search path (often absolute or `$HOME/…`) |
| `bibdir` | Bibliography files |
| `macrosdir` | gpp macro definitions |

These do not substitute for `diagramsdir`.

---

## End-to-end flow (PPTX example)

1. **Authoring:** `\includediagram{\diagramsDir/ml/quadratic_basis000}{…}` in snippets.
2. **dependencies batch** (with `--diagrams-dir $(DIAGRAMSDIR)`): lists
   `../slides/diagrams//ml/quadratic_basis000.emf` as `pptxdiagrams` prerequisite.
3. **make-figures.mk:** `../slides/diagrams//ml/quadratic_basis000.emf` built from
   `.svg` via Inkscape.
4. **mdpp** (`--diagrams-dir ../slides/diagrams/`): markdown contains
   `![](../slides/diagrams//ml/quadratic_basis000.emf)`.
5. **pandoc** (`--resource-path .:includes:../slides/`): resolves path from `_lamd/`
   cwd; EMF must exist at that relative path.

All five steps must agree on the same filesystem path for `\diagramsDir`.

---

## Configuration checklist

When diagram paths fail, verify in order:

1. **cwd:** Are you building from `_lamd/` (where `_lamd.yml` and generated makefile live)?
2. **`diagramsdir`:** From `_lamd/`, does `ls $(diagramsdir)/ml/*.svg` show sources?
3. **Consistency:** Does `dependencies batch … --diagrams-dir $(diagramsdir)` list the
   same `.emf` paths that appear in `*.slides.pptx.markdown`?
4. **Regenerate:** After changing `_lamd.yml`, run `maketalk` again so the makefile
   picks up new `DIAGRAMSDIR` / `PPTXDEPS`.
5. **HTML only:** If slides render locally but not on the site, work through the
   web resolution order: is `diagramsurl` set (it is used verbatim)? Is
   `diagramsdir` inside the repo (its repo-relative path is used) or outside
   it (only its basename is used — set `diagramswebpath` to match the copy
   destination under `slidesdir`)?

---

## Related

- [Slides context](../contexts/slides.md) — `\includediagram` and reveal.js
- [CIP-0010: Unified Diagram Path Resolution](../../cip/cip0010.md)
