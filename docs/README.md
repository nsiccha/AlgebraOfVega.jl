# Documentation

The site has four groups. Each page has one purpose.

| Group | Page | Purpose |
| --- | --- | --- |
| Start | `index.md` | Install the package and draw a complete first figure. |
| Guides | `guides/composition.md` | Combine data, mappings, marks, and layers. |
| Guides | `guides/scales.md` | Set units, category order, palettes, and axis scales. |
| Guides | `guides/output.md` | Choose browser nodes, specifications, and saved files. |
| Examples | `examples/measurements.md` | Compare repeated measurements with a reference line. |
| Examples | `examples/intervals.md` | Display distributions and inspect their empirical intervals. |
| Reference | `reference/construction.md` | Composition, mappings, marks, and configuration. |
| Reference | `reference/analyses.md` | Statistical summaries and geographic marks. |
| Reference | `reference/rendering.md` | Rendering, browser updates, captions, and exports. |
| Reference | `reference/data.md` | Tables, sample datasets, and explorer helpers. |

`make.jl` executes examples with strict Documenter checks. Figures are lowered
by the checked-out package and written below `docs/build/`. The existing
`VegaPlot` component uses the package's vendored browser runtime. No live
application or CDN is needed, and no generated figure is tracked.

The build uses Julia, the paired Node 26/npm runtime supplied by the pinned
DocumenterVitepress and NodeJS packages, and Python 3 for a standard-library
link/asset check. Instantiate the committed docs environment and install its
JavaScript lockfile before running `julia --project=docs docs/make.jl`:

```sh
julia --project=docs -e 'using Pkg; Pkg.instantiate()'
julia --project=docs -e 'using DocumenterVitepress; cd("docs") do; run(`$(DocumenterVitepress.npm_cmd()) ci --engine-strict --strict-peer-deps`); end'
```

On a managed KB worktree, use the normal compute admission wrapper around
`kb-run-compact kb-docs-build`. The committed Manifest keeps the same package
revisions in local builds and CI; update its pins with `pin-deps.sh`.
`install.jl` is the public installer copied into the site; it supplies the
unregistered dependency closure in one Pkg transaction.

The helper supplies the temporary source-link remote and bootstraps missing
JavaScript dependencies. CI owns deployment. The VitePress 2 template, MathJax
adapter and version picker come from the same pinned DocumenterVitepress
revision; the package's styles and `VegaPlot` component remain local additions.
The VitePress Git pin supplies the maintained DocSearch 5 compatibility release;
the template's existing custom MathJax adapter and stylesheet stay in use.

The former Getting Started, Translation Guide, FAQ, Gallery, and API pages
are replaced by this inventory. The separate generated gallery is removed.
The build emits redirects for the previous public URLs without retaining
duplicate content or navigation entries.

Local lint checks runnable fences, prose, navigation, and example lengths
until DocsKit supplies shared checks. A shared VitePress figure adapter is
also needed; the package's existing component is maintained here meanwhile.

`check_site.py` checks local links and writes a generated manifest. After a dev
deployment, CI waits for that revision and verifies every published file by
SHA-256, including figures and browser libraries. A 5xx or network error on a
file is retried every 10 s until the `--wait` deadline, because GitHub Pages
can answer 503 briefly after a deploy; a 404 or a content mismatch fails at
once.

Standalone builds require every referenced asset, including `siteinfo.js`.
Versioned builds record only the exact root `/AlgebraOfVega.jl/versions.js`
script as pending publication: Documenter creates that shared catalogue from
the assembled deployment tree. The deployment check then requires its real
version list, the expected released base and working destinations. All other
outside-base links and missing assets still fail. Preview bases use that
catalogue without being listed as released versions.
