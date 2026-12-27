# Output

Choose a browser node, a portable specification, or a saved document from the same plot expression.

## Browser nodes

```@example output
using AlgebraOfVega
using Main.DocsPlots # hide
plot = data((time=[0, 1, 2], temperature=[18, 21, 25])) *
    mapping(:time => "Time (min)", :temperature => "Temperature (°C)") *
    visual(Scatter; color="#2a78d6") * config(height=200)
node = vdraw(plot);
DocsPlots.figure(plot, "output"; caption="The browser node draws the three observations from the table.") # hide
```

`vdraw` and `to_node` return HTML nodes. A notebook or web application displays them; terminal printing is not a graphical display. A host page includes `vega_head()` once to load the plotting libraries and the AoV runtime. The runtime handles page themes and browser interactions.

### Input controls

When a plot resizes or the page changes theme, the controls and the marks
they filter keep the reader's choices. For example, a reader who picks a
mode with radio buttons and moves a slider to day 45 still sees that mode
and day after the redraw. Arrow keys keep working in the focused control.

This applies to top-level Vega-Lite variable parameters in `config(params=…)`
with an input binding (`bind.input`) and a scalar value, including controls
placed outside the plot with `bind.element`. It also applies when a viewport
plot scrolls back into view. By default a reload or fresh embed uses the supplied
defaults, even if the plot id is reused. Selections and zoom have separate
reset rules.

When you use **Back** or **Forward**, the browser may restore the controls
you changed on that page. The plot follows those values, even if the
browser rebuilds the page. For example, if you opened a link to **paths**,
chose **forward** and moved the slider to day 2, returning to those controls
shows **forward** for day 2. Links that share the series now carry **forward**.
The day stays local to the page.

### Values under the pointer

A figure with a line over a numeric or time axis lists every series' value at
the row nearest to the pointer. The arrow keys do the same on the focused plot. Lines that step
after their rows also have a value between them. `hold=true` reads it, so
series that change at different times are always listed together:

```@example output
jobs = (; seconds=[1, 3, 10, 1, 8, 30], share=[0, 50, 100, 0, 50, 100],
    event=repeat(["Start", "Result"], inner=3), count=["0/2", "1/2", "2/2", "0/2", "1/2", "2/2"])
turnaround = data(jobs) * mapping(:seconds => "Seconds", :share => "Share (%)"; color=:event) *
    visual(Stairs) * config(height=200, scales=scales(X=(; scale=log10)),
        readout=(; hold=true, stops=[2, 5, 10, 20, 30], focus=10, note=:count))
vdraw(turnaround);
DocsPlots.figure(turnaround, "turnaround"; caption="At 5 seconds the readout says Start: 50 · 1/2 and Result: 0 · 0/2, though neither series has a row there.") # hide
```

- `stops` lists the x values the arrow keys visit. Without it they visit every row.
- `focus` is the x the readout opens at when the keyboard reaches the plot.
- `note` names a column whose text follows a series' value, such as a sample size.

After its last row a line keeps its value. End it earlier with a row whose y is
`missing`. All four options are off by default. This requires AlgebraOfVega 0.2.229 or later.

### Carry a view between reports

Suppose `A.html` and `B.html` both offer a choice of two series. To keep the
same series when a reader follows a link, give both plots the same `scope`
and list the parameters to share. Each page names its outgoing destinations.

```@example output
using AlgebraOfVega
using HTMX: h

function report(id, destination)
    rows = (x=[1, 2, 1, 2], y=[1, 3, 4, 2], mode=["fitted", "fitted", "paths", "paths"])
    mode = Dict("name" => "viewMode", "value" => "fitted",
                "bind" => Dict("input" => "select", "options" => ["fitted", "paths"]))
    spec = data(rows) * mapping(:x, :y) * visual(Lines) * config(
        params=[mode], transform=[Dict("filter" => "datum.mode == viewMode")],
        share_params=(; scope="review", names=[:viewMode], links=[destination]))
    page = h.div(h.a("Other report"; href=destination), vdraw(spec; id))
    to_html(page; source=:inline)
end

mktempdir() do dir # hide
cd(dir) do # hide
write("A.html", report("overview", "B.html"))
write("B.html", report("detail", "A.html"))
nothing # hide
end # hide
end # hide
```

Open `A.html` offline and choose **paths**. This updates the **Other report**
link. Following it or copying it opens B with **paths** selected
and drawn. Opening plain `B.html` starts with **fitted**. Following a link
to B starts its slider at B's own value.

- Use relative page paths in `links`, omitting the query and fragment.
  Existing query values and fragments stay on the links. Use `links=[]`
  on a page that only receives choices.
- Every page can use the same `links`, naming the whole report family. A link
  to a place in the open page, such as `#notes`, moves within the page and
  leaves its controls as they are.
- Share top-level dropdown or radio variables with a default from their
  list of string, boolean or finite numeric options. Each destination checks
  the value and its type. Missing, invalid or repeated values use its default.
- The values are visible in the link address. Use a distinct scope for each
  report family and one source per scope and parameter on a page. The current
  page address stays unchanged.

### Long, scrolling reports

Use `mount=:viewport` to draw just the figures near the reader. Include
`vega_head(; source=:inline)` once in the page head for an offline report.
Give every figure a different id, even when two figures use the same data.

```@example output
plots = [vdraw(plot; id="reading-$i", mount=:viewport) for i in 1:63];
nothing # hide
```

With HTMXObjects, pass the same option to a captioned figure.

```@example output
import HTMXObjects
figure = with_plot_caption(plot, "Temperature over time"; plot_id="temperature", mount=:viewport);
nothing # hide
```

The page reserves an estimated height for each drawing. A hidden section
waits until it opens and comes near the viewport. After the first draw,
scrolling far away releases the Vega view and drawing while keeping their
measured space, caption and controls. Scrolling back restores zoom, legend
selections and interval visibility at the current width and theme.
Double-click to reset the zoom to the original axes.

The page still includes each figure's data. For whole-page printing or code
that needs every view at once, keep the default `mount=:eager`. Browsers
without `IntersectionObserver` draw all figures eagerly.

## Documents

A standalone document can contain the libraries it needs. This example adds
a lasso to the scatter plot above. The opacity condition highlights the
enclosed points. Setting `"empty" => false` keeps every point dim until you
make a selection.

```@example output
__docs_output__ = begin # hide
brush = Dict("name" => "brush", "select" => "region")
selected = Dict("param" => "brush", "empty" => false, "value" => 1)
lasso = plot * config(params=[brush],
    encoding=Dict("opacity" => Dict("condition" => selected, "value" => 0.3)))
html = to_html(to_node(lasso; id="saved-plot"); source=:inline)
write("saved-plot.html", html)
(starts_with_doctype=startswith(lstrip(html), "<!DOCTYPE html>"),
 has_plot=occursin("saved-plot", html))
end # hide
show(stdout, MIME"text/plain"(), __docs_output__) # hide
println() # hide
```

Open the generated HTML in a browser. Drag around the middle point to
highlight it and double-click to clear the selection. This works offline
because `source=:inline` includes the scripts in the file.

`source=:cdn` uses the package's pinned CDN scripts. For a site that serves its own assets, use `source=:vendor`, mount `vega_vendor_dir()`, and set `base` to that mount's browser URL. In an HTMXObjects app, `vegafiles()` mounts it and `vega_base(assets)` gives that URL. `runtime=:linked` then loads the package runtime as a separate cacheable file.

The node form above uses the AoV runtime. The bare `to_html(plot)` form uses Vega-Embed directly and retains Vega's default appearance. Use the node form when the figure should follow its host page's theme.

## Documentation sites

A VitePress site, such as one built with DocumenterVitepress, loads the same
scripts through the `head` list of its `config.mts`. `write_vitepress_head`
copies the runtime and stylesheet into the site's public folder and writes a
module with the list entries. Call it in `docs/make.jl` before `makedocs`; the
temporary folder here stands for `docs/src`.

```@example output
site = mktempdir()
written = write_vitepress_head(joinpath(site, ".vitepress", "vega-head.mts"), joinpath(site, "public"))
print(read(written.head, String))
```

Add the entries in `config.mts`, with the site's base path:

```ts
import vegaHead from './vega-head.mts'

export default defineConfig({
  base: '/Package.jl/dev/',
  head: [...vegaHead('/Package.jl/dev/')],
})
```

`source=:vendor` copies the Vega scripts too, for a site that loads nothing
from a CDN. This site uses it.

## Specifications

```@example output
__docs_output__ = begin # hide
specification = to_vegalite(plot; interactive=false)
json = to_json(plot; interactive=false)
write("saved-plot.json", json)
(schema=specification["\$schema"], mark=specification["mark"]["type"])
end # hide
show(stdout, MIME"text/plain"(), __docs_output__) # hide
println() # hide
```

`to_vegalite` returns a Julia dictionary; `to_json` serializes it. These are useful for inspection and integration with a Vega-Lite renderer. `interactive=false` removes automatic interaction parameters; it does not remove explicitly requested selections.

## Images

| Task | Function | Runtime requirement |
| --- | --- | --- |
| Save the Vega-rendered figure as SVG, PNG, or PDF | `vsave(plot, path)` | The maintained vl-convert build on `PATH`, or `AOV_VL_CONVERT` |
| Save with Makie and return an image node | `sdraw(plot, path)` | AlgebraOfGraphics and a Makie backend loaded |
| Add to a Makie layout | `sdraw!(position, plot)` | AlgebraOfGraphics and a Makie backend loaded |
| Save through Makie | `sdraw_file(plot, path)` | AlgebraOfGraphics and a Makie backend loaded |

For `vsave` with AoV 0.2.221, install
[vl-convert `aov-legend-35501b45e807`](https://github.com/nsiccha/vl-convert/releases/tag/aov-legend-35501b45e807).
Download the archive for your platform, verify its checksum against the release's
`SHA256SUMS`, and extract it. Add the extracted `bin` directory to `PATH`, or set
`ENV["AOV_VL_CONVERT"]` to the executable's full path. AoV selects Vega-Lite
6.5.0 explicitly. Earlier builds can report the same version, so check the
release tag or the source commit in `bin/aov-build.json` when upgrading.

For the example above, `vsave(lasso, "points.svg")` renders the initial state
with an empty brush, even if you have selected points in a browser.

Both renderers preserve punctuation and backslashes in column names. Matching
fill and stroke mappings share one colour bar, and `nan_color`, `lowclip` and
`highclip` stay off unrelated symbol legends (`marker`, `markersize`, `opacity`,
`linestyle`, `linewidth`).

The Makie functions come from the `AlgebraOfVegaMakieExt` extension, which loads once AlgebraOfGraphics and Makie are loaded: `import AlgebraOfGraphics, CairoMakie`. Import them rather than `using` them, because both export names that AlgebraOfVega also exports (`data`, `mapping`, `Scatter`, …); `using CairoMakie: Figure, save` brings in what a script needs.

These tools are separate rendering paths. The Makie path supports line and precomputed ribbons, but does not support point, gradient, or dot intervals or geographic marks. It also translates some Vega-Lite spellings to their AlgebraOfGraphics form. A heatmap value given as `color=` becomes the third positional argument. A `Band` with only x and y becomes an area filled from Vega-Lite's baseline. `y=` on `density()` becomes one `row=` panel per level. `visual(Scatter; filled=false)` becomes a hollow marker. A stacked area, a heatmap without a value column, and a ridgeline layered with other marks are refused with an error that points to `vdraw` and `vsave`. The documentation environment does not install a static backend or vl-convert, so this guide demonstrates browser and JSON exports and lists image calls without an unevaluated code block.

A figure that updates after insertion needs a stable HTML id. `update_data` replaces raw rows, `append_data` adds rows, and `update_spec` lowers a new object. Use `update_spec` for summaries calculated in Julia; inserting raw observations into an already summarized browser dataset would not recompute its quantiles. A figure drawn from several tables names each one the page fills, `data(losses; name="losses")`, and the page addresses it by that name: `update_data(id, rows; name="losses")`, or `AoV.updateData(id, rows, "losses")` in the browser. Without a name, only the figure's top-level table can be addressed, as `"source_0"`.

The [measurements example](../examples/measurements.md) saves a complete figure. The [interval example](../examples/intervals.md) shows a summary whose refreshed data require a new lowering.
