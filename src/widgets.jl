# --- High-level widgets and recipes ---

"""
    ecdf_grid(table, columns; group=nothing, width=250, height=180)

Render a grid of ECDF plots, one per column, colored by `group`.
Returns an HTMX `h.div` node with flex-wrap layout.

- `table`: any Tables.jl-compatible table (DataFrame, NamedTuple, etc.)
- `columns`: vector of column names (Symbols) to plot
- `group`: optional column name for color grouping (e.g. `:chain`, `:model`)
- `width`, `height`: per-plot dimensions
"""
function ecdf_grid(table, columns; group=nothing, width=250, height=180)
    table = Tables.columns(table)
    plots = map(columns) do col
        vals = Tables.getcolumn(table, col)
        if !isnothing(group)
            grp = string.(Tables.getcolumn(table, group))
            plot_tbl = (; value=vals, _group=grp)
            spec = data(plot_tbl) * mapping(:value; color=:_group) *
                visual(ECDFPlot) * config(width=width, height=height)
        else
            plot_tbl = (; value=vals)
            spec = data(plot_tbl) * mapping(:value) *
                visual(ECDFPlot) * config(width=width, height=height)
        end
        (string(col), vdraw(spec))
    end
    h.div(; class="u-flex-wide u-flex-wrap")(
        [h.div(h.h5(name), node) for (name, node) in plots]...
    )
end

"""
    ppc_overlay(obs, pred; x, y, col=nothing, row=nothing, group=nothing,
                color=nothing, truth=nothing, obs_mark=Scatter, obs_size=30,
                truth_color="red", truth_strokeWidth=2, truth_strokeDash=[4,4])

Overlay observations and optional ground truth on the predictive median
and the 95% and 50% intervals from [`lineribbon`](@ref).
Returns composable AoG layers — combine with `* config(...)` and pipe to `|> vdraw`.

- `obs`: observation data table
- `pred`: prediction draws table (one row per draw × observation)
- `x`, `y`: column names for the axes
- `col`, `row`: optional faceting columns
- `group`: draw identifier column (e.g. `:draw_id`) for prediction ribbons
- `color`: optional color column for predictions (e.g. `:model` for comparisons)
- `truth`: optional ground-truth data table (rendered as dashed lines)
"""
function ppc_overlay(obs, pred; x, y, col=nothing, row=nothing, group=nothing,
                     color=nothing, truth=nothing, obs_mark=Scatter, obs_size=30,
                     truth_color="red", truth_strokeWidth=2, truth_strokeDash=[4,4])
    facet_kw = Dict{Symbol,Any}()
    !isnothing(col) && (facet_kw[:col] = col)
    !isnothing(row) && (facet_kw[:row] = row)

    obs_layer = data(obs) * mapping(x, y; facet_kw...) * visual(obs_mark; size=obs_size)

    pred_kw = copy(facet_kw)
    !isnothing(group) && (pred_kw[:group] = group)
    !isnothing(color) && (pred_kw[:color] = color)
    pred_layer = data(pred) * mapping(x, y; pred_kw...) * lineribbon()

    layers = pred_layer + obs_layer

    if !isnothing(truth)
        truth_layer = data(truth) * mapping(x, y; facet_kw...) *
            visual(Lines; color=truth_color, strokeWidth=truth_strokeWidth, strokeDash=truth_strokeDash)
        layers = layers + truth_layer
    end

    layers
end

"""
    ppc_histogram(observed, replicated; bins, probs=[0.95, 0.5])

Compare observed bin counts with counts from replicated datasets. Give
`observed` as a vector of finite real samples and `replicated` as a vector of
such vectors, one per simulation. Supply at least two strictly increasing
finite bin edges. An interior edge belongs to the bin on its right. The last
bin includes its right edge. Samples outside the edges are ignored.

The solid step shows observed counts. The dashed step and shaded bands show
the median and central intervals across simulations, **including zero counts**.
These are counts per bin, even for unequal widths or dataset sizes. Give
interval masses in `probs` as distinct numbers between zero and one.

The axes are titled "Value" and "Count" unless the plot sets its own,
`config(axis=(; xlabel="Dose (mg)"))`. With [`locale_config`](@ref)`(:de)` they
and the tooltip and legend are in German.

The result is a composable layer for [`vdraw`](@ref), [`to_html`](@ref) and
[`vsave`](@ref). For predictions already indexed by x, see [`ppc_overlay`](@ref).
"""
function ppc_histogram(observed::AbstractVector, replicated::AbstractVector; bins, probs=_DEFAULT_PROBS)
    bins isa AbstractVector && length(bins) >= 2 && all(x -> x isa Real && isfinite(x), bins) &&
        all(i -> bins[i] < bins[i+1], firstindex(bins):lastindex(bins)-1) ||
        throw(ArgumentError("ppc_histogram needs at least two strictly increasing finite bin edges"))
    masses = sort!(Float64[p for p in probs]; rev=true)
    !isempty(masses) && allunique(masses) && all(p -> 0 < p < 1, masses) ||
        throw(ArgumentError("ppc_histogram needs distinct interval probabilities between 0 and 1"))
    bands = _ribbon_bands(masses)
    table = _predictive_histogram(observed, replicated, collect(bins), bands)
    columns = [Symbol(lo) => Symbol(hi) for (lo, hi, _) in bands]
    data(table) * mapping(:left => _LocaleText("value"), :median => _LocaleText("count")) *
        Layer(transformation=PredictiveHistogramAnalysis(columns, masses))
end
