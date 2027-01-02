# Scales

Set category order, colors, and axis transforms while retaining the original values and units in the table.

## Categories

```@example scales
using AlgebraOfVega
using Main.DocsPlots # hide
values = (time=repeat([1, 2, 3], 2), concentration=[1, 10, 100, 2, 20, 200],
          group=repeat(["A", "B"], inner=3))
plot = data(values) *
    mapping(:time => "Time (h)", :concentration => "Concentration (mg/L)"; color=:group => "Group") *
    visual(ScatterLines) * config(height=240,
        scales=scales(Color=(categories=["A", "B"], palette=["#2a78d6", "#eb6834"]),
                      Y=(scale=log10,)))
vdraw(plot);
DocsPlots.figure(plot, "scales"; caption="Equal vertical steps indicate equal concentration ratios on the logarithmic axis. Labels and tooltips retain concentration in mg/L.") # hide
```

`categories` pins the meaning of each palette entry. Use the same category list when comparing several figures. For a continuous color mapping, choose `colormap` and, when required, `colorrange` instead of a categorical palette.

`scales` is the AlgebraOfGraphics scale API. Pass it through `config(scales=...)`, or as the second positional argument to `vdraw` or `to_vegalite`. It is not a term multiplied into the expression.

For a categorical X or Y axis, `categories` lists the values in display order,
including values with no data. Use `value => label` pairs to set the tick text
separately from the value that identifies each category. Distinct values keep
separate slots even when their labels match. Give each blank spacer its own
value and an empty label:

```@example scales
steps = (id=["A", "A  B"], duration=[2, 4])
rows = ["A" => "A  B  C", "gap1" => "", "gap2" => "", "A  B" => "A  B  C"]
schedule = data(steps) * mapping(:id => "Step", :duration => "Duration (h)") *
    visual(BarPlot; direction=:x) *
    config(height=200, scales=scales(Y=(; categories=rows)))
vdraw(schedule);
DocsPlots.figure(schedule, "category-labels"; caption="Two steps share a display label but keep distinct rows, with two blank spacer rows between them.") # hide
```

The labels agree in `vdraw`, `to_vegalite`, and `vsave`; tooltips and linked
selections keep the original IDs. Plain values may be mixed with pairs and
retain their usual labels. Include every data value in `categories` and leave
out a `sorter` on the same mapping: `categories` already supplies the order.
An explicit `encoding` axis `labelExpr` overrides these labels, and `axis=nothing`
hides the axis. This behavior requires AlgebraOfVega 0.2.97 or later.

## Numeric axes

The generated y scale is logarithmic; the original concentrations remain unchanged.

```@example scales
__docs_output__ = begin # hide
spec = to_vegalite(plot; interactive=false)
(scale_type=spec["encoding"]["y"]["scale"]["type"],
 source_concentration_mg_per_L=values.concentration)
end # hide
show(stdout, MIME"text/plain"(), __docs_output__) # hide
println() # hide
```

Use a log axis for strictly positive quantities spanning multiplicative ranges. Transforming the values beforehand would change the numbers shown in tooltips. When genuine zeros must remain visible across a wide range, `symlog` provides a linear region around zero and logarithmic behavior farther away. Choose the scale based on the quantity being compared; do not use a log axis to conceal invalid nonpositive data.

Facet panels that show different quantities can take different y scale types in one figure. Key the scale by the facet value: on a figure faceted by `row=`, `scales(Y=(scale=Dict("Cmax (ng/mL)" => log10),))` draws the Cmax row on a log axis and the other rows on the shared linear one, on one x axis. With a `col=` facet the same `Dict` keys the columns, and with a wrapped `layout=` facet the panels: each keeps its own x and y axes, and the panels still wrap to the plot's width.

Axis options also include `zero`, `nice`, `domain`, and `clamp`. AoV's quantitative axes do not force zero into the domain, as AlgebraOfGraphics does not for points and lines. A bar's value axis is the exception: bars, `frequency()`, `expectation()` and `histogram()` start at zero, as AlgebraOfGraphics draws them, unless the bars have a base of their own (`fillto`) or stand on a log axis. `zero=false` on that axis starts the bars at the axis edge instead, which makes their lengths unreadable.

Every one of these Y options can also be given per panel, keyed the same way. `scales(Y=(scale=Dict(p => log10 for p in panels), domain=Dict("Ctrough (ng/mL)" => (0.3, 3e5)), clamp=Dict("Ctrough (ng/mL)" => true)))` puts every panel on a log axis and cuts the Ctrough panel's at 0.3, drawing its lower values on the axis edge, while the other panels fit their own ranges. The values themselves are unchanged, so tooltips, the readout and the CSV download still show them. An option given as a plain value applies to every panel, beside the per-panel ones.

## Numbers in tooltips

A tooltip writes a whole number exactly and any other number at four significant
digits, in a unit from 10,000 on (`22.43k`), in the figure's locale. The data and
the downloads keep the exact values. Set `"format"` on a row of an explicit
`encoding` tooltip to choose another [d3 format](https://d3js.org/d3-format), or
set one for the whole figure with
`config(config=(; tooltipFormat=(; numberFormat=".6~r")))`. An explicit tooltip
row needs `"type" => "quantitative"` to be written as a number. This behavior
requires AlgebraOfVega 0.2.204 or later.

## Estimates with their intervals

The tooltip, the readout and "Show summary" write an estimate and its interval as
one text. The interval's width sets where all three numbers are rounded:
`420.0 (417.1–422.6)`. Where that would write a positive number of a positive
interval as 0, each number in that row is rounded by its own size, to one
significant digit if the upper bound is at least ten times the lower one:

```@example scales
exposure = (drug=["A", "B", "C"], median=[1720, 0.2, 420.03],
            lower=[77.6, 0.02, 417.1], upper=[71900, 40, 422.6])
intervals = data(exposure) * mapping(:median => "Concentration (mg/L)"; y=:drug => "Drug") *
    pointinterval(bands=[:lower => :upper], probs=[0.95])
only(plot_summary_table(intervals)).table.median
```

From 10,000 on the numbers take a unit. A number locale without unit words writes
them in full, here in English:

```@example scales
full_numbers = config(config=(; locale=(; number=(;
    decimal=".", thousands=",", grouping=[3], currency=["\$", ""]))))
only(plot_summary_table(intervals * full_numbers)).table.median
```

An interval narrower than 1/100,000 of its largest number usually shows a
computation's tolerance and no uncertainty, such as a ratio that is 1 by
construction. Its numbers have at most four significant digits. A negative bound is
set off by a word, `to` in English and `bis` with `locale_config(:de)`:

```@example scales
checks = (check=["Ratio", "Change"], median=[1, -3.2], lower=[1, -9.9], upper=[1.0000001, 2.1])
tolerance = data(checks) * mapping(:median => "Value"; y=:check => "Check") *
    pointinterval(bands=[:lower => :upper], probs=[0.95])
only(plot_summary_table(tolerance)).table.median
```

`config(max_sigdigits=N)` sets the most significant digits (1 to 15) for every
interval of a figure. A number above four also shows more of a very narrow one:

```@example scales
[only(plot_summary_table(tolerance * config(max_sigdigits=n))).table.median for n in (2, 9)]
```

Intervals with a zero or negative bound, and a predictive histogram's counts,
always follow the width, so a small estimate can still read 0 there. Counts and
estimates without an interval are not limited.
`summary_sigfigs` on `with_plot_caption` sets fixed significant digits for the
summary alone. Data and downloads keep the exact values. Rounding by each number's
own size requires AlgebraOfVega 0.2.237 or later; the limit, `max_sigdigits` and the
word before a negative bound require 0.2.238.

## Axis titles

An axis is titled with its mapping's label, `mapping(:time => "Time (h)")`. A scale's `label` titles it instead: `scales(Y=(label="Draws",))` names the count axis of a `histogram()` or `frequency()`, which no mapping labels, and replaces the mapping's label on a mapped axis. The axis attributes `config(axis=(ylabel="Draws",))` and `xlabel=` do the same and win over a scale's `label`, as in AlgebraOfGraphics. An empty label hides the title. A generated tooltip names the column by the same title. This requires AlgebraOfVega 0.2.159 or later.

An axis without any label shows the name of its column. The category axis of `pointinterval()`, `gradient_interval()` and `dotinterval()` is the exception: without a label it has no title, since category names usually say what they are. Give it a label when they do not, for example when the categories are numbers: `mapping(:dose => "Dose (mg)", :response)`. Before AlgebraOfVega 0.2.209 that axis had no title even with a label.

In `vdraw` and `vsave`, one label is enough when several layers share an axis: a layer without a label adds nothing to the title. A point mapped with `:mid => "Difference (%)"` titles the axis on its own, and the columns of the `Rangebars` drawn behind it stay out of the title. Layers with different labels have them joined with a comma. For `Rangebars`, `Errorbars` and `BoxPlot` this requires AlgebraOfVega 0.2.215 or later.

## Legend titles

For a plot with `color=:group`, use `scales(Color=(label="Cohort",))` to title
the legend “Cohort”. This also titles a continuous color bar. Pass the scales
as the second argument to `vdraw`, `to_vegalite` or `vsave`, or use
`config(scales=scales(Color=(label="Cohort",)))`.

The same rule applies to `Marker` and `LineStyle`. A scale label replaces the
mapping's title. Omit it or use `nothing` to keep that title. Use `""` to hide
just the title. If you map both color and marker to the same group, give them
the same title to share a legend, for example
`scales(Color=(label="Cohort",), Marker=(label="Cohort",))`. Different titles
give the two scales separate legends. Scale labels on legends require
AlgebraOfVega 0.2.161 or later.

## Legend symbols and position

A small point or a faint line can be hard to find in the legend. The `legend`
attribute of `visual` changes the symbol without changing the marks, as in
AlgebraOfGraphics. Here the point is small in the plot and large in the legend:

```@example scales
curve = (; x=collect(0.0:0.1:6), y=exp.(-(collect(0.0:0.1:6) .- 2.5) .^ 2 ./ 2))
axes = mapping(:x => "Value", :y => "Density")
prior = data(curve) * axes * visual(Lines; color=:gray, linewidth=2, label="Prior")
chosen = data((; x=[2.5], y=[1.0])) * axes *
    visual(Scatter; markersize=7, label="Chosen setting", legend=(; markersize=14))
key = (prior + chosen) * config(height=180,
    config=(; legend=(; orient="top")))
vdraw(key);
DocsPlots.figure(key, "legend-symbols"; caption="The point is 5 pixels across in the plot and 10 in the legend, which starts at the figure's left edge.") # hide
```

`legend` applies to the entry of a `label` and to the legends of mapped colors,
markers and line styles. It takes `markersize`, `linewidth`, `strokewidth`,
`linestyle`, `color`, `strokecolor` and `alpha`. Each symbol uses the ones its
mark has: a line has no `markersize`. `legend=(; visible=false)` leaves a layer
out of the legend.

In the browser and in `vsave` files an entry has one symbol. When several layers
share an entry, the layer that sets `legend` draws it. `sdraw` draws one symbol
for each layer. This requires AlgebraOfVega 0.2.189 or later.

The example also moves the legend above the plot with `orient="top"`;
`orient="bottom"` puts it below. Either starts at the figure's left edge, in line
with the y labels or a level y title. To start it at the plot's left edge instead,
set `layout=(; top=(; frame="group"))` beside `orient`, or `bottom` for a legend
below the plot.

## Appearance

The browser runtime follows the page's foreground color for axes and text. With dark text it deepens the default orange and red so small groups stand out on white. With light text it brightens the first blue. Bars and legend symbols use the same colors.

To keep Vega's original colors in both themes, set `config(scales=scales(Color=(; palette=:tableau10)))`. For two groups, `palette=:set1` starts with red and blue and `palette=:dark2` starts with green and orange. A page can set its own defaults with `--aov-category`. An explicit palette takes precedence.

Use `color=:ink` for reference rules that should follow the foreground, instead of a fixed black mark that could disappear on a dark page.

A palette entry can be `:ink` too: `palette=[:ink, "#e03131"]` draws the first category in the foreground color, its legend entry included, while the other entries keep their colors. Use it for a reference series that belongs in the color legend.

The [measurement comparison](../examples/measurements.md) uses a fixed category order and a theme-aware reference rule in one figure.
