# Analyses

## AlgebraOfGraphics transforms

| Names | Task |
| --- | --- |
| `density`, `histogram` | Summarize a distribution. |
| `frequency`, `expectation` | Count rows or summarize conditional values. |
| `linear`, `smooth` | Fit a trend. |

AlgebraOfVega provides these analyses itself, with AlgebraOfGraphics' names and options; with AlgebraOfGraphics and Makie loaded, `sdraw` hands them to AlgebraOfGraphics. The [interval example](../examples/intervals.md) uses empirical quantiles and checks their interpretation against the source values.

```@docs
density
histogram
frequency
expectation
linear
smooth
```

## Intervals

```@docs
pointinterval
gradient_interval
dotinterval
lineribbon
ribbon
ribbon_view
intervals_switch
```

## Geography and comparisons

```@docs
geoshape
geobox
ecdf_grid
ppc_overlay
ppc_histogram
```

### Compare observed and simulated counts

Give each simulated dataset its own vector. In this example the first bin
contains two observations. The simulations put one and two samples there,
so its predictive median is 1.5. All three datasets leave the last bin empty.

```@example predictive_histogram
using AlgebraOfVega
using Main.DocsPlots # hide

observed = [0.1, 0.2, 1.4]
replicated = [[0.2, 1.3, 1.4], [0.2, 0.4, 1.4]]
fig = ppc_histogram(observed, replicated; bins=0:1:3)
vdraw(fig);
DocsPlots.figure(fig, "predictive-histogram"; caption="The solid line shows observed counts of 2, 1 and 0. The dashed line shows predictive medians of 1.5, 1.5 and 0.") # hide
```

Hover over a bin to see its boundaries, observed count, predictive median
and both intervals. The light shading covers the central 95% and the darker
shading the central 50%. The same figure works with `to_html(fig)`.
