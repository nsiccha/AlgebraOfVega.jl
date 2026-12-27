# Vendored Vega / Vega-Lite / Vega-Embed builds

Exact-pinned browser builds served by `vega_head(; source=:vendor|:inline)`
and `to_html(...; source=:inline)` so AoV plots render with no CDN access.
`:cdn` (the default) serves these same builds from jsDelivr with
subresource-integrity hashes; the three modes render identical output.

| File              | Package    | Version | sha256                                                           |
|-------------------|------------|---------|------------------------------------------------------------------|
| vega.min.js       | vega       | 6.4.0   | 8f6a3587cf8d4f42c7e08120e3eb05d067e746d554e39d2dcf52acc0bd5ba28f |
| vega-lite.min.js  | vega-lite  | 6.5.0   | f9d7040d2a13858b9d4392b3691aa6c08d64cc1f4ed750bcbcb26f1f47fa49e7 |
| vega-embed.min.js | vega-embed | 7.4.0   | ce2af3455101e8c854181c62547064904b4c1f2ad5350c1dee9d7aff8119c4de |

Vega and Vega-Embed provenance: `https://cdn.jsdelivr.net/npm/<pkg>@<version>/build/<file>`,
byte-identical to their bare npm URLs at these versions (verified 2026-12-02).

Vega-Lite comes from `nsiccha/vega-lite`, source commit
`a01ac3d4e12480d7bf79f9cb928b276e81f16de1`
(upstream main `3b5f5d4c3f084420d8abbbfc7a8dd5bdbf7b1adc`, version 6.5.0).
The distribution commit is `3d42f2072195af3d6a6c054fe22795175739395c`.
Its `build/vega-lite.min.js` is served by the commit-pinned jsDelivr GitHub URL
in `src/js_runtime.jl`. Reproduce with Node 26.14.0 / npm 11.21.3:
`npm ci --no-audit --no-fund --ignore-scripts`, then `npm run build`.

This build supports [region selections](https://github.com/vega/vega-lite/pull/9723)
and gives an empty lasso a valid SVG path. It retains
continuous fill/stroke legends, keeps a disabled channel from hiding another
channel's guide, merges identical explicit continuous paint scales, preserves
escaped literal field names, default regression/loess/flatten output keys, and
quoted tooltip/ARIA labels, and keeps conditional colour rules (`config.scale.invalid`
and value conditions on field-encoded `color`/`fill`/`stroke`) out of unrelated
symbol legends. It writes `argmax` and `argmin` titles without the escapes of a
field name, and makes a facet panel with its own category axis as high (or wide)
as the categories on that axis need. The exact source and distribution commits
above identify the matching compiler used by the static converter below.

Bytes are stored pristine, including trailing `sourceMappingURL` comments
(a missing `.map` fails silently in devtools; no runtime effect).

Update recipe (bump the trio):

1. Download the three `build/*.min.js` files at the new versions and confirm
   each is byte-identical to its bare-URL form.
2. Replace the files here; update the table above.
3. Update `VEGA_VERSION` / `VEGALITE_VERSION` / `VEGA_EMBED_VERSION`, the
   Vega-Lite source/distribution pins and CDN URL, and the
   `*_SRI` (sha384) constants in `src/js_runtime.jl`.
4. Update the sha256 lock in `test/items.jl` ("vendored vega trio" testitem).
5. Re-check the closing tags `source=:inline` rewrites ("inline script bodies
   never spell a closing tag" testitem): every `</script`, `</style`,
   `</head`, `</body` and `</html` in the new builds must sit in a string,
   template literal, regex or comment (never `String.raw`), where `<\/` reads
   the same. 7.4.0's vega-embed has three, in its source-view page template.
   Also check for `<!--`. None of the current builds contain it.

## Static export compiler

`vsave` selects Vega-Lite 6.5.0 in the maintained
[vl-convert release `aov-legend-35501b45e807`](https://github.com/nsiccha/vl-convert/releases/tag/aov-legend-35501b45e807).
Its source commit is `35501b45e80761e5effc8321896578b789b3f8d2`, based on
upstream `aceea6d5d46b9aeacf3ee824ae2d53a6fd9f9e56` (2.0.0-rc7).
The embedded compiler is built from the same Vega-Lite source commit
`a01ac3d4e12480d7bf79f9cb928b276e81f16de1` as the browser bundle above.
The fork's `vl-convert-vendor/LEGEND-PATCH.md` records the build procedure.

The [native build run](https://github.com/nsiccha/vl-convert/actions/runs/51730626058)
tested and packaged the three archives. Each archive contains
`bin/aov-build.json` with source/compiler commits, platform, Rust version and
the executable's SHA-256. The published archives were checked against
[`SHA256SUMS`](https://github.com/nsiccha/vl-convert/releases/download/aov-legend-35501b45e807/SHA256SUMS)
and their metadata and executable hashes verified on 2026-12-25.

| Archive | SHA-256 |
| --- | --- |
| `vl-convert_linux-64.zip` | `83039a361d76e5ed28f6d1b48cb0b19b34691aabac0d0085fdb030307be42634` |
| `vl-convert_osx-arm64.zip` | `cd8e88aa93ecb5cd577226f0b7ba4d055c2312a57e446cbf994b64a0487ed6d3` |
| `vl-convert_win-64.zip` | `c64737b5725c0d822923e8d66ef2ec7d2321203ea8a6fb44101ac5c0cced0d90` |

`.github/workflows/test.yml` pins these URLs and checksums for AoV's test matrix.
When replacing this release, verify its compiler matches the browser repair,
check rendered static exports, and update the CI pins and this provenance together.

## Number and time locales

`locales/d3-format/{de-DE,en-US}.json` and
`locales/d3-time-format/{de-DE,en-US}.json` are the unmodified locale files from
[d3-format v3.1.3](https://github.com/d3/d3-format/tree/v3.1.3/locale) and
[d3-time-format v4.1.1](https://github.com/d3/d3-time-format/tree/v4.1.1/locale).
Each directory includes that release's ISC license. `locale_config` reads
these bundled files; it does not fetch data at runtime. The byte hashes in
`test/locales.jl` pin their provenance. To update, fetch the locale files and
licenses from the new tags, then update the hashes and check rendered formats.

## Inline elements

Inlined bytes are written through `_inline_text` (`src/AlgebraOfVega.jl`):
`</` before `script`, `style`, `head`, `body` or `html` becomes `<\/`. The
first two would end the element early; the document-level three are what
text-substituting proxies key on (nginx `sub_filter '</head>' …` with
`sub_filter_once off`, injected analytics/livereload snippets), and such a
filter rewrites every occurrence, including one inside a script. The vendored
builds stay pristine. Only their inline copy differs at those sites.

In scripts, `<!--` followed by `<script>` can make the browser read the
script's closing tag as text, even when both appear inside a quoted label.
Julia's `_inline_text` and the saved card's `AoV._inlineText` write the opener
as `\u003c!--` in JavaScript. Stylesheets keep the original opener.

## AoV's own runtime and stylesheet

Edit AoV's browser runtime (`window.AoV.*` in `aov-runtime.js`) and stylesheet
(`aov.css`) here directly. By default, `vega_head()` inlines both files once
per page, about 660 KB before compression. `vega_runtime()` returns just the
inline script.
Run `wc -c vendor/aov-runtime.js vendor/aov.css` from the repository root
for the current byte counts.

With `vega_head(source=:vendor, runtime=:linked)`, the page carries only a
few hundred bytes of tags for these files and the browser can cache them.

Every `source=:vendor` URL — the trio and, when linked, these two — is
`<base>/<file>?v=<first 16 hex of the file's sha256>`, so the bytes behind one
URL never change and an app may serve this directory with
`Cache-Control: public, max-age=31536000, immutable`. Both files are inlined
by default, byte for byte, so neither may spell a closing `script` / `style` /
`head` / `body` / `html` tag — write `<\/` in string literals (asserted in
`test/items.jl`, "vega script source modes"); they are not hash-locked.
