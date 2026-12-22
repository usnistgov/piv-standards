# PIV Standards and Guidelines — PQC Working Drafts

This repository contains working drafts of proposed updates to the Personal Identity Verification (PIV) specifications to support NIST's [post-quantum cryptography (PQC) standards](https://csrc.nist.gov/projects/post-quantum-cryptography).

**View the working drafts at: <https://pages.nist.gov/piv-standards>**

## Draft Documents

- **SP 800-73 Part 1** — PIV Card Application Namespace, Data Model, and Representation
- **SP 800-73 Part 2** — PIV Card Application Card Command Interface
- **SP 800-78** — Cryptographic Algorithms and Key Sizes for PIV

These materials are intended to support the development and evaluation of potential specification changes associated with the use of PQC algorithms, including ML-DSA and ML-KEM, in the PIV environment. Topics addressed may include cryptographic algorithm identifiers, key references, key and data object formats, command behavior, certificate and container definitions, and related authentication or secure messaging mechanisms.

The contents of this repository are preliminary working materials provided to facilitate technical discussion and draft development.

## How to Contribute

We welcome feedback throughout the development process.

### Mailing List

Join the public mailing list to discuss the PIV standards development:

- **List address:** [piv-standards@list.nist.gov](mailto:piv-standards@list.nist.gov)
- **Subscribe:** Send an email to [piv-standards+subscribe@list.nist.gov](mailto:piv-standards+subscribe@list.nist.gov)
- **Archive:** [Browse past messages](https://groups.google.com/a/list.nist.gov/g/piv-standards)

### GitHub

You can file issues, comment on existing issues, or submit pull requests:

- <https://github.com/usnistgov/piv-standards>

## Building the Documentation

The documents are written in [MyST Markdown](https://mystmd.org/guide), using an
extended syntax to support NIST publication formatting, so a
[forked MyST toolchain](https://github.com/regenscheid/mystmd) is required. Two
build scripts wrap it:

| Script | Output |
|---|---|
| `./build.sh` | the static site, into `_build/html` |
| `./build-pdf.sh` | one PDF per publication, into `_build/pdf/<pub>/` |

Both resolve the toolchain through `scripts/myst-toolchain.sh`, which uses a
sibling `mystmd` checkout when one is already built, and otherwise clones and
builds the fork into `./mystmd` (git-ignored).

### Dependencies

- [Node.js](https://nodejs.org/) (v22 or later recommended)
- [Bun](https://bun.sh/) — used to build the MyST toolchain; the scripts install
  it into `$BUN_INSTALL` (default `~/.bun`) when it is missing
- [Git](https://git-scm.com/)
- For the site: [ImageMagick](https://imagemagick.org/),
  [webp](https://developers.google.com/speed/webp/), and
  [Ghostscript](https://www.ghostscript.com/)
- For the PDFs: [Inkscape](https://inkscape.org/), which converts the SVG
  figures to PDF (without it, Parts 1 and 2 fail to compile), and
  [Docker](https://docs.docker.com/get-docker/). A local
  `latexmk` is used as a fallback, but it must come from a 2025-or-later TeX
  Live: older LaTeX kernels reject `\tagpdfsetup{float/here}`.

### Building the site

```bash
git clone https://github.com/usnistgov/piv-standards.git
cd piv-standards
./build.sh                     # _build/html
BASE_URL=/piv-standards ./build.sh   # for a subpath deployment
```

For an interactive preview with live reload, run the forked CLI directly:

```bash
export PROJECT_DIR="$PWD"
source scripts/myst-toolchain.sh
npm ci
node "$MYST_CJS" start
```

### Building the PDFs

```bash
./build-pdf.sh                        # all three publications
./build-pdf.sh 800-78/SP800-78.md     # just one
```

The LaTeX export comes from the MyST fork and the
[NIST tech pubs template](https://github.com/regenscheid/myst-nist-tech-pubs);
each PDF is then compiled in the pinned
`ghcr.io/regenscheid/texlive-slim` container, whose `texbuild` installs the TeX
packages the template needs. Each publication exports into its own directory
because Part 1 and Part 2 share figure file names.

The export itself is `scripts/export-tex.sh`, shared with both CI pipelines. It
downloads the template once before the parallel exports (otherwise they race to
unpack it and one can fail), runs Inkscape one conversion at a time on Linux
(concurrent instances have crashed on CI runners), and lists the `.tex` files it
should have produced, so a publication whose export failed is reported instead
of silently missing from the PDFs.

Each publication declares its PDF as a site download, and the home page links
all three, so once the PDFs exist `./build.sh` links them. The PDF is optional —
without it the site still builds, just without the download links.

Each PDF is published at a stable URL at the site root, under the name it was
exported with, for example `/Draft-SP.800-73pt2-6.pdf`. mystmd itself would give
it a content-hashed name under `build/` that changes with every build, so
`./build.sh` finishes with `scripts/stable-pdf-links.mjs`, which copies each PDF
to the root and points every link at that copy.

### Continuous integration

| | GitLab (`.gitlab-ci.yml`) | GitHub (`.github/workflows/deploy.yml`) |
|---|---|---|
| Trigger | every push; deploys on the default branch | push to `main`, or run it by hand |
| Stages | `tex` → `pdf` → `site` → `deploy` | `build-tex` → `build-pdf` → `build-site` |
| PDF compile | the TeX Live image as the job image | the same image as the job `container:` |
| Publishes | GitLab Pages | the `nist-pages` branch |

A failed PDF never blocks the site: it is published without that download link.

#### CI builds are marked as such

Before exporting, CI runs `scripts/ci-stamp.sh`, which writes the commit and
build date into each publication's template options so a CI-built PDF cannot be
mistaken for a release:

- `internal_header_text` — red text at the top of the cover
- `draft_stage` — `(Working Draft - CI build <sha>)` under the cover title
- `short_title_two` — `CI build <sha> - <date>` as a second line in the running
  header of **every** page
- `publication_month` / `publication_year` — the header date line

It rewrites the working tree of a throwaway CI checkout and is idempotent;
nothing is committed, and the site is built from a fresh, unstamped checkout.
Run it locally to see what a CI build looks like — `--dry-run` shows the
frontmatter it would write, and `git checkout` reverts it:

```bash
./scripts/ci-stamp.sh --dry-run
./scripts/ci-stamp.sh && ./build-pdf.sh && git checkout -- '*.md'
```
