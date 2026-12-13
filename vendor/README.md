# Vendored Vega / Vega-Lite / Vega-Embed builds

Exact-pinned browser builds served by `vega_head(; source=:vendor|:inline)`
and `to_html(...; source=:inline)` so AoV plots render with no CDN access.
`:cdn` (the default) serves these same builds from jsDelivr with
subresource-integrity hashes; the three modes render identical output.

| File              | Package    | Version | sha256                                                           |
|-------------------|------------|---------|------------------------------------------------------------------|
| vega.min.js       | vega       | 6.4.0   | 8f6a3587cf8d4f42c7e08120e3eb05d067e746d554e39d2dcf52acc0bd5ba28f |
| vega-lite.min.js  | vega-lite  | 6.5.0   | 8c73a287da15ec1011d7c391a0e2c3ae92df7ce6ccd3734c956d4bf42d306da1 |
| vega-embed.min.js | vega-embed | 7.4.0   | ce2af3455101e8c854181c62547064904b4c1f2ad5350c1dee9d7aff8119c4de |

Vega and Vega-Embed provenance: `https://cdn.jsdelivr.net/npm/<pkg>@<version>/build/<file>`,
byte-identical to their bare npm URLs at these versions (verified 2026-12-02).

Vega-Lite is built from the maintained continuous-legend, literal-field, and
conditional-color legend repairs in `nsiccha/vega-lite`, source commit
`db9e0d106540096830f2af7ec1cc1454439e68f3`
(upstream main `2e892a15c227f72022c2d7c04135e375a1bdae04`, version 6.5.0).
The distribution commit is `19e920df48191c179c54c23184a9816de1e6e8e3`;
its `build/vega-lite.min.js` is served by the commit-pinned jsDelivr GitHub URL
in `src/js_runtime.jl`. Reproduce with Node 24.21.0 / npm 11.19.0:
`npm ci --no-audit --no-fund`, then `npm run build`. The source repair retains
continuous fill/stroke legends, keeps a disabled channel from hiding another
channel's guide, merges identical explicit continuous paint scales, preserves
escaped literal field names, default regression/loess output keys, and quoted
tooltip/ARIA labels, and keeps conditional colour rules (`config.scale.invalid`
and value conditions on field-encoded `color`/`fill`/`stroke`) out of unrelated
symbol legends. The exact source and distribution commits above identify the
matching compiler used by the static converter below.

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

## Static export compiler

`vsave` selects Vega-Lite 6.5.0 in the maintained
[vl-convert release `aov-legend-e2c97a40060d`](https://github.com/nsiccha/vl-convert/releases/tag/aov-legend-e2c97a40060d).
Its source commit is `e2c97a40060d398a33961d7687affa9e573860a6`, based on
upstream `aceea6d5d46b9aeacf3ee824ae2d53a6fd9f9e56` (2.0.0-rc7).
The embedded compiler is built from the same Vega-Lite source commit
`db9e0d106540096830f2af7ec1cc1454439e68f3` as the browser bundle above.
The fork's `vl-convert-vendor/LEGEND-PATCH.md` records the build procedure.

The [native build run](https://github.com/nsiccha/vl-convert/actions/runs/49009779538)
tested each platform before publishing these archives. Each archive contains
`bin/aov-build.json` with source/compiler commits, platform, Rust version and
the executable's SHA-256. Downloaded archives, metadata and executable hashes
were verified on 2026-12-12 against the release's `SHA256SUMS`:

| Archive | SHA-256 |
| --- | --- |
| `vl-convert_linux-64.zip` | `7b186063972e3a73d3f6ea3089064752fae1a508c64b2bec8bb65146fcb86326` |
| `vl-convert_osx-arm64.zip` | `4f52deb45bbd391f7443cb26198dc315d64a06b973d6f6c5bea76b883bb41e8c` |
| `vl-convert_win-64.zip` | `6bf8d04333d207173f21ebad435d498f3937591a6abcca552e3eaf86160822f0` |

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

## Inline elements and closing tags

Inlined bytes are written through `_inline_text` (`src/AlgebraOfVega.jl`):
`</` before `script`, `style`, `head`, `body` or `html` becomes `<\/`. The
first two would end the element early; the document-level three are what
text-substituting proxies key on (nginx `sub_filter '</head>' …` with
`sub_filter_once off`, injected analytics/livereload snippets), and such a
filter rewrites every occurrence, including one inside a script. The vendored
builds stay pristine; only their inline copy differs, at those sites.

## AoV's own runtime and stylesheet

`aov-runtime.js` (the `window.AoV.*` browser runtime) and `aov.css` (the head
stylesheet) are AoV's own sources, not vendored third-party builds: edit them
here directly. They are the single source of both forms `vega_head` emits —
inlined by default (`vega_runtime()` returns the runtime inline), and loaded
by URL under `vega_head(source=:vendor, runtime=:linked)`, so a page carries a
few hundred bytes of tags instead of ~96 KB the browser can cache.

Every `source=:vendor` URL — the trio and, when linked, these two — is
`<base>/<file>?v=<first 16 hex of the file's sha256>`, so the bytes behind one
URL never change and an app may serve this directory with
`Cache-Control: public, max-age=31536000, immutable`. Both files are inlined
by default, byte for byte, so neither may spell a closing `script` / `style` /
`head` / `body` / `html` tag — write `<\/` in string literals (asserted in
`test/items.jl`, "vega script source modes"); they are not hash-locked.
