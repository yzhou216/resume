<!--
SPDX-FileCopyrightText: 2022-2026 Yiyu Zhou <yiyu@yiyuzhou.io>

SPDX-License-Identifier: GFDL-1.3-no-invariants-or-later
-->

# resume

## Building

```sh
nix build
```

This writes one directory per format:

```
result/
  pdf/resume.pdf
  html/resume.html
  html/resume.css
  gemtext/resume.gmi
  markdown/resume.md
  text/resume.txt
  texinfo/resume.texi
  texinfo/resume.info
```

Each directory is also a package of its own, such as `nix build .#html`.
The PDF is typeset with Tectonic against a local bundle assembled from the
TeX Live in nixpkgs, so the build needs no network access.  The HTML is
produced by make4ht.  Pandoc produces the rest: Gemtext for Gemini capsules,
Markdown in strict CommonMark, plain text for pasting into forms and email, and
Texinfo, which makeinfo compiles to Info for reading in Emacs or `info`.

For local iteration, `nix develop` provides every toolchain.  From the
repository root, these write the same layout under `build/`:

```sh
mkdir -p build/pdf build/gemtext build/markdown build/text build/texinfo
tectonic -X compile --outdir build/pdf src/resume.tex
TEXINPUTS=src: make4ht -B build/tmp -d build/html --lua --utf8 \
  --config src/resume.cfg src/resume.tex

convert() {
  pandoc --from latex --wrap=none --lua-filter src/pandoc.lua \
    src/pandoc.tex src/resume.tex "$@"
}
convert --to src/gemtext.lua --output build/gemtext/resume.gmi
convert --to commonmark --output build/markdown/resume.md
convert --to plain --output build/text/resume.txt
convert --to texinfo --standalone --output build/texinfo/resume.texi
makeinfo --no-split --output build/texinfo/resume.info \
  build/texinfo/resume.texi
```

Outside of Nix, Tectonic fetches its own web bundle, so the result can differ
slightly from `nix build`.

## Sources

All sources live in `src/`:

- `resume.tex` holds the content of the resume.
- `resumelayout.sty` sets the layout and defines `\name`, the `contacts` and
  `entry` environments, and `\license`, which puts a notice in the footer of
  every page.
- `resume.cfg` adapts the layout to HTML for make4ht.
- `pandoc.tex` redefines the layout commands in terms pandoc understands,
  for every pandoc output.
- `pandoc.lua` is a pandoc filter for every pandoc output.  It places the
  name and the license notice and smooths over the quirks of the plain text
  and Texinfo writers.
- `gemtext.lua` is a pandoc writer for Gemtext, which pandoc lacks.

## License

Copyright (C) 2022-2026 Yiyu Zhou.

The resume itself, `src/resume.tex`, and this README are licensed under the
GNU Free Documentation License, Version 1.3 or any later version, with no
Invariant Sections, no Front-Cover Texts, and no Back-Cover Texts.

The code that lays out and builds the resume (the other files in `src/` and
`flake.nix`) is licensed under your choice of 0BSD or CC0-1.0, so the layout
can be reused for another resume without carrying this one's license.  Files
with no creative content, such as `.gitignore` and `flake.lock`, are released
under CC0-1.0.

The full license texts are in [`LICENSES/`](LICENSES).

The repository follows the [REUSE specification](https://reuse.software):
every file states its copyright and license, either in a header or in
`REUSE.toml`.  `nix flake check` runs `reuse lint` to verify this.
