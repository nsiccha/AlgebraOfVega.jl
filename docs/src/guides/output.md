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

## Documents

A standalone document can contain the libraries it needs.

```@example output
__docs_output__ = begin # hide
html = to_html(to_node(plot; id="saved-plot"); source=:inline)
write("saved-plot.html", html)
(starts_with_doctype=startswith(lstrip(html), "<!DOCTYPE html>"),
 has_plot=occursin("saved-plot", html))
end # hide
show(stdout, MIME"text/plain"(), __docs_output__) # hide
println() # hide
```

Open the generated HTML in a browser. `source=:inline` avoids external script requests; `source=:cdn` uses the package's pinned CDN scripts. For a site that serves its own assets, use `source=:vendor`, mount `vega_vendor_dir()`, and set `base` to that mount's browser URL. `runtime=:linked` then loads the package runtime as a separate cacheable file.

The node form above uses the AoV runtime. The bare `to_html(plot)` form uses Vega-Embed directly and retains Vega's default appearance. Use the node form when the figure should follow its host page's theme.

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

For `vsave`, install the [maintained vl-convert build](https://github.com/nsiccha/vl-convert/releases/tag/aov-legend-e2c97a40060d).
It includes the same continuous fill/stroke legend repair, escaped literal
column-name handling, and conditional-colour legend isolation as AoV's browser
renderer, so matching fill and stroke mappings share one colour bar, punctuation
and backslashes in column names survive static export, and `nan_color`,
`lowclip`, and `highclip` stay off unrelated symbol legends (`marker`,
`markersize`, `opacity`, `linestyle`, `linewidth`). AoV 0.2.150 uses this
matching compiler in the browser and in static exports.
Download the archive for your platform, verify its checksum against the release's
`SHA256SUMS`, and extract it. Add the extracted `bin` directory to `PATH`, or set
`ENV["AOV_VL_CONVERT"]` to the executable's full path. AoV explicitly selects
Vega-Lite 6.5.0; older converters that lack this compiler report an error.

The Makie functions come from the `AlgebraOfVegaMakieExt` extension, which loads once AlgebraOfGraphics and Makie are loaded: `import AlgebraOfGraphics, CairoMakie`. Import them rather than `using` them, because both export names that AlgebraOfVega also exports (`data`, `mapping`, `Scatter`, …); `using CairoMakie: Figure, save` brings in what a script needs.

These tools are separate rendering paths. The Makie path supports line and precomputed ribbons, but does not support point, gradient, or dot intervals or geographic marks. It also translates some Vega-Lite spellings to their AlgebraOfGraphics form. A heatmap value given as `color=` becomes the third positional argument. A `Band` with only x and y becomes an area filled from Vega-Lite's baseline. `y=` on `density()` becomes one `row=` panel per level. `visual(Scatter; filled=false)` becomes a hollow marker. A stacked area, a heatmap without a value column, and a ridgeline layered with other marks are refused with an error that points to `vdraw` and `vsave`. The documentation environment does not install a static backend or vl-convert, so this guide demonstrates browser and JSON exports and lists image calls without an unevaluated code block.

A figure that updates after insertion needs a stable HTML id. `update_data` replaces raw rows, `append_data` adds rows, and `update_spec` lowers a new object. Use `update_spec` for summaries calculated in Julia; inserting raw observations into an already summarized browser dataset would not recompute its quantiles. A figure drawn from several tables names each one the page fills, `data(losses; name="losses")`, and the page addresses it by that name: `update_data(id, rows; name="losses")`, or `AoV.updateData(id, rows, "losses")` in the browser. Without a name, only the figure's top-level table can be addressed, as `"source_0"`.

The [measurements example](../examples/measurements.md) saves a complete figure. The [interval example](../examples/intervals.md) shows a summary whose refreshed data require a new lowering.
