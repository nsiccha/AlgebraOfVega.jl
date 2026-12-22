# --- Core translation: dispatch-based layer_to_vl ---

"""Analysis types to check in `_layer_handler`, in priority order."""
_ANALYSIS_TYPES = Type[
    TidybayesAnalysis,
    DensityAnalysis,
    FrequencyAnalysis,
    ExpectationAnalysis,
    LinearAnalysis,
    SmoothAnalysis,
    HistogramAnalysis,
    GeoShapeAnalysis,
    GeoBoxAnalysis,
]

"""Find the dispatch key for a layer: an analysis object, Val(:ecdf), or nothing (plain layer)."""
function _layer_handler(layer::Layer)
    for T in _ANALYSIS_TYPES
        a = extract_transformation(layer, T)
        !isnothing(a) && return a
    end
    _ecdf_dispatch_value(layer)
end

# Dispatch: each handler type → its *_to_vl function. A tidybayes analysis of
# draws summarises them in Julia, so its table is refused an address and a name
# (`_refuse_by_url`); a `bands=` one draws the table's own rows, written by
# `data_to_vl` like a plain layer's, so its table takes both (snag
# `aov-pointinterva-686fb49a`).
_layer_to_vl(a::TidybayesAnalysis, layer; kw...) =
    (_refuse_by_url(extract_data(layer), "$(_tidybayes_name(a)) computes the rows it draws in Julia");
     analysis_to_vl(a, layer; kw...))
_layer_to_vl(a::Union{PrecomputedIntervalAnalysis,PrecomputedRibbonAnalysis,LinearAnalysis,SmoothAnalysis}, layer; kw...) =
    analysis_to_vl(a, layer; kw...)
_layer_to_vl(::DensityAnalysis, layer; kw...) = density_to_vl(layer; kw...)
_layer_to_vl(::FrequencyAnalysis, layer; kw...) = frequency_to_vl(layer; kw...)
_layer_to_vl(::ExpectationAnalysis, layer; kw...) = expectation_to_vl(layer; kw...)
_layer_to_vl(::HistogramAnalysis, layer; kw...) = histogram_to_vl(layer; kw...)
_layer_to_vl(::Val{:ecdf}, layer; kw...) = ecdf_to_vl(layer; kw...)
_layer_to_vl(::GeoShapeAnalysis, layer; kw...) = geoshape_to_vl(layer; kw...)
_layer_to_vl(::GeoBoxAnalysis, layer; kw...) = geobox_to_vl(layer; kw...)
_layer_to_vl(::Nothing, layer; kw...) = _plain_layer_to_vl(layer; kw...)

function layer_to_vl(layer::Layer; is_sublayer=false)
    layer = _resolve_column_selectors(layer)
    if is_pregrouped(layer)
        spec = pregrouped_to_vl(layer; is_sublayer)
    else
        handler = _layer_handler(layer)
        spec = _layer_to_vl(handler, layer; is_sublayer)
    end
    !is_sublayer && (spec["\$schema"] = VL_SCHEMA)
    _literal_fields!(spec)
end

# Resolve the default only after composing all the visual terms. A styling
# term like visual(; color=:red) leaves the plot type unspecified.
_plain_visual(::Nothing) = Visual(Scatter)
_plain_visual(vis::Visual) = vis.plottype === Plot{:plot} ?
    Visual(Scatter, vis.attributes, vis.target) : vis

# Analyses and pregrouped layers have their own defaults.
_only_visuals(::Visual) = true
_only_visuals(t::ComposedFunction) = _only_visuals(t.outer) && _only_visuals(t.inner)
_only_visuals(t) = t === identity

function _resolved_visual(layer::Layer)
    vis = extract_visual(layer)
    _only_visuals(layer.transformation) && !is_pregrouped(layer) ? _plain_visual(vis) : vis
end

"""Translate a plain (non-analysis, non-pregrouped) AoG layer to VL.

`positional_channels` names the channels the layer's positionals lower to;
by default they follow the plot type (`x`/`y`, `y` for `HLines`, …). A layer
drawn on a map passes `["longitude", "latitude"]` (`_map_layer_to_vl`)."""
function _plain_layer_to_vl(layer::Layer; is_sublayer=false,
        positional_channels=nothing)
    spec = Dict{String,Any}()

    table = extract_data(layer)
    !isnothing(table) && (spec["data"] = data_to_vl(table))

    vis = _plain_visual(extract_visual(layer))
    plot_type = vis.plottype
    # A bar's `direction`, `fillto`, `width` and `gap` place its positionals,
    # its base and its edges, so they are lowered here, as encodings, rather
    # than as mark properties.
    bar = plot_type <: BarPlot
    interval = plot_type <: Union{Errorbars, Rangebars}
    horizontal = bar && _bar_direction(vis) === :x
    bar_size = bar ? _bar_size(vis) : nothing
    encoded_attrs = bar ? _bar_encoded_attrs(vis) : interval ? (:direction,) : ()
    spec["mark"] = _visual_mark(_without_attributes(vis, encoded_attrs))
    horizontal && (spec["mark"] = _with_mark_property(spec["mark"], "orient", "horizontal"))

    # Encoding from positional + named
    encoding = Dict{String,Any}()

    positional_channels = if !isnothing(positional_channels)
        positional_channels
    elseif horizontal
        # AoG's `aesthetic_mapping(BarPlot, N)`: with `direction = :x` the
        # first of two positionals (where the bar stands) is the y axis and the
        # second (how far it reaches) the x axis; a lone positional is the
        # bars' length, on x.
        length(layer.positional) == 1 ? ["x"] : ["y", "x"]
    elseif plot_type <: HLines
        ["y"]
    elseif plot_type <: VLines
        ["x"]
    elseif plot_type <: VSpan
        # AoG's `aesthetic_mapping(VSpan, 2)`: both positionals are x, the
        # band's low and high edges. With no y encoding Vega-Lite draws the rect
        # over the whole plot height, also on a nominal (band) y scale.
        ["x", "x2"]
    elseif plot_type <: HSpan
        ["y", "y2"]
    elseif interval
        _interval_channels(plot_type, vis, length(layer.positional))
    elseif plot_type <: Band
        ["x", "y", "y2"]
    elseif plot_type <: Heatmap
        # AoG's `aesthetic_mapping(Heatmap, 3)`: the third positional is the
        # cells' value, drawn as their colour.
        ["x", "y", "color"]
    else
        ["x", "y"]
    end
    for (i, sel) in enumerate(layer.positional)
        i <= length(positional_channels) || break
        encoding[positional_channels[i]] = selector_to_field(sel)
    end

    # A bar reaches from its base (`fillto`, AoG's AesY or AesX by direction)
    # to its value: Vega-Lite's secondary channel on the value axis.
    base_channel = horizontal ? "x2" : "y2"
    _named_encodings!(encoding, layer.named, plot_type, spec["mark"], table;
        base_channel=bar ? base_channel : nothing)
    horizontal && length(layer.positional) >= 2 && haskey(encoding, "x") &&
        _check_bar_length(encoding["x"], layer.positional)
    bar && _bar_fixed_base!(encoding, vis, base_channel)

    # A Makie `Band` is an absolute `[lower, upper]` region. Vega-Lite's `area`
    # mark stacks a colour/detail series by default, however, so the first band
    # rests on zero and every later band rests on the one below it. Explicitly
    # disable stacking on both range endpoints so coloured bands overlay exactly
    # as they do in Makie/AlgebraOfGraphics. This is the same rule `_unstack_area!`
    # applies to density areas (user decision `1ceow72`).
    if plot_type <: Band
        for channel in ("y", "y2")
            haskey(encoding, channel) && (encoding[channel]["stack"] = nothing)
        end
    end

    # Auto-tooltip
    if !isempty(encoding) && !haskey(encoding, "tooltip")
        tt = vl_tooltips(encoding)
        !isempty(tt) && (encoding["tooltip"] = tt)
    end

    # After the tooltip, which names each cell's (bar's) centre, not its edges.
    plot_type <: Heatmap && _heatmap_cells!(spec, encoding)
    bar && _bar_edges!(spec, encoding, bar_size)
    _errorbar_offsets!(spec, encoding, plot_type, table)

    !isempty(encoding) && (spec["encoding"] = encoding)
    spec
end

# Makie's Errorbars keeps x/y as the centre in either direction and takes
# positive lower/upper distances. Rangebars instead takes a position on the
# other axis followed by two absolute endpoints.
function _interval_direction(vis::Visual)
    d = get(vis.attributes, :direction, :y)
    d in (:x, :y) || throw(ArgumentError(
        "$(_visual_name(vis)): invalid direction $(repr(d)); the options are :x and :y, as in Makie."))
    string(d)
end
function _interval_channels(::Type{<:Rangebars}, vis, n)
    ch = _interval_direction(vis)
    [ch == "x" ? "y" : "x", ch, ch * "2"]
end
function _interval_channels(::Type{<:Errorbars}, vis, n)
    ch = _interval_direction(vis)
    n in (3, 4) || throw(ArgumentError(
        "visual(Errorbars) needs x, y and either one symmetric error or lower and upper error distances."))
    n == 3 ? ["x", "y", ch * "Error"] : ["x", "y", ch * "Error2", ch * "Error"]
end

_errorbar_offsets!(spec, encoding, plot_type, table) = nothing
function _errorbar_offsets!(spec, encoding, ::Type{<:Errorbars}, table)
    # Vega-Lite's asymmetric lower error is a signed offset, unlike Makie's
    # distance. Keep the tooltip and source rows in the caller's units; a
    # dataflow calculation follows fetched rows and subsequent live updates.
    for ch in ("xError2", "yError2")
        haskey(encoding, ch) || continue
        e = encoding[ch]
        field = e["field"]
        used = Set(isnothing(table) ? String[] : string.(Tables.columnnames(table)))
        union!(used, [v["field"] for v in values(encoding) if v isa Dict && haskey(v, "field")])
        name = "__aov_error_lower"
        while name in used
            name *= "_"
        end
        value = "datum[" * _vl_json(field) * "]"
        push!(get!(spec, "transform", Any[]), Dict{String,Any}(
            "calculate" => "isValid($value) ? -$value : null", "as" => name))
        encoding[ch] = merge(e, Dict{String,Any}("field" => name))
    end
    nothing
end

# --- Heatmap cells ---

# Makie's `heatmap(x, y, z)` from three columns (AoG's
# `mapping(:x, :y, :z) * visual(Heatmap)`) draws one cell per row on the grid
# of the sorted distinct x and y values: each cell reaches halfway to its
# neighbours, the first and last half a step beyond their value, and a lone
# value ±0.5 (`Makie.edges`). A Vega-Lite `rect` placed by a continuous x
# alone instead reaches from the axis origin to the value, so every cell
# overlapped the others and the figure was one block of colour (snag
# `heatmap-position-0f5b34fc`).
#
# So on a numeric axis the rect is placed by the cell's edges, `x`/`x2`
# (`y`/`y2`), which the dataflow computes from the rows: a `window` gives each
# row the values before and after it in sorted order, a `joinaggregate` over
# the rows of one value the nearest distinct neighbours, and a `calculate`
# Makie's edges. Being dataflow, they follow `update_data`/`append_data`, rows
# fetched `by_url`, and the shown frame of `config(frame=…)`, and the rows
# themselves (the CSV download, `source_0`) stay as given: Vega's `window`
# derives new tuples. Each facet panel has its own grid, as AoG draws each
# panel with its own `heatmap`: a unit faceted through its own encoding names
# its facet fields here, and Vega-Lite adds a facet operator's to `groupby`.
#
# A heatmap whose colour comes from the rows, the third positional or a
# `color=` mapping, is placed this way; one coloured by `config(encoding=…)`,
# such as a 2D histogram that bins x and y there, is left as written. A
# categorical axis keeps its band scale, which already gives each value a
# cell, and a date axis is left as before.
#
# Every such heatmap's mark carries the `aov-heatmap` style, so the finish pass
# can stroke its cells in their own colour once the colour encoding is final
# (`_heatmap_seams!`, snag `draw-a-numeric-h-450a4bc9`).
const _HEATMAP_CELL_FIELDS = Dict(ch => (lo="__aov_$(ch)0", hi="__aov_$(ch)1",
    lag="__aov_$(ch)_lag", lead="__aov_$(ch)_lead", prev="__aov_$(ch)_prev", next="__aov_$(ch)_next")
    for ch in ("x", "y"))

function _heatmap_cells!(spec::Dict, encoding::Dict)
    get(encoding, "color", nothing) isa Dict && haskey(encoding["color"], "field") || return spec
    spec["mark"] = _mark_with_style(spec["mark"], _AOV_HEATMAP)
    panels = Any[encoding[f]["field"] for f in ("row", "column", "facet")
        if get(encoding, f, nothing) isa Dict && haskey(encoding[f], "field")]
    transforms = Any[]
    for ch in ("x", "y")
        e = get(encoding, ch, nothing)
        _vl_measure(e) && haskey(e, "field") && !_vl_agg(e) && !haskey(encoding, ch * "2") || continue
        f, n = e["field"], _HEATMAP_CELL_FIELDS[ch]
        v = "datum[" * _vl_json(f) * "]"
        prev, next = "datum.$(n.prev)", "datum.$(n.next)"
        has_prev = "isValid($prev) && $prev < $v"
        has_next = "isValid($next) && $next > $v"
        append!(transforms, Any[
            Dict{String,Any}("window" => Any[
                    Dict{String,Any}("op" => "lag", "field" => f, "as" => n.lag),
                    Dict{String,Any}("op" => "lead", "field" => f, "as" => n.lead)],
                "sort" => Any[Dict{String,Any}("field" => f, "order" => "ascending")],
                "groupby" => copy(panels)),
            # Among the rows of one value, only the first in sorted order has
            # the previous value as its `lag` (the others have their own), and
            # only the last the next value as its `lead`.
            Dict{String,Any}("joinaggregate" => Any[
                    Dict{String,Any}("op" => "min", "field" => n.lag, "as" => n.prev),
                    Dict{String,Any}("op" => "max", "field" => n.lead, "as" => n.next)],
                "groupby" => Any[panels..., f]),
            Dict{String,Any}("calculate" => "!isValid($v) ? null : $has_prev ? ($prev + $v) / 2 : " *
                "$has_next ? $v - ($next - $v) / 2 : $v - 0.5", "as" => n.lo),
            Dict{String,Any}("calculate" => "!isValid($v) ? null : $has_next ? ($v + $next) / 2 : " *
                "$has_prev ? $v + ($v - $prev) / 2 : $v + 0.5", "as" => n.hi),
        ])
        # The axis keeps the column's title, not the edge field's name.
        encoding[ch] = merge(e, Dict{String,Any}("field" => n.lo, "title" => get(e, "title", f)))
        encoding[ch * "2"] = Dict{String,Any}("field" => n.hi)
    end
    isempty(transforms) ||
        (spec["transform"] = Any[something(_as_vec(get(spec, "transform", nothing)), Any[])...; transforms...])
    # Makie cuts a heatmap at its axis. The axis covers every cell unless
    # limits are authored (`config(axis=(; limits))`) inside the outer cells'
    # edges; those cells then end at the frame instead of over the axis labels.
    # The cells' own-colour stroke reaches half its width past the outer cells,
    # on a categorical axis too, and ends at the frame the same way. An
    # authored `visual(Heatmap; clip=false)` is kept.
    spec["mark"] = _with_mark_property(spec["mark"], "clip", true)
    spec
end

# --- Bars: direction, base and width ---

# The `visual(BarPlot)` attributes `_plain_layer_to_vl` lowers as encodings:
# `direction` places the positionals (and the mark's `orient`), `fillto` the
# base, and Makie's `width` and `gap` the edges (`_bar_edges!`). A `width` that
# is not Makie's (a Vega-Lite `{band: …}` object) stays the mark's.
_bar_encoded_attrs(vis::Visual) =
    _makie_bar_width(get(vis.attributes, :width, automatic)) ?
        (:direction, :fillto, :width, :gap) : (:direction, :fillto, :gap)

_makie_bar_width(w) = w === automatic || w isa Real || w isa Dates.Period

# Makie's `barplot` draws each bar `width * (1 - gap)` wide, centred on its
# position, in data units: `width` defaults to the smallest gap between the
# distinct positions (AlgebraOfGraphics computes it over the whole layer,
# `compute_plot_dependent_attributes!`, 1 for a single position) and `gap` to
# 0.2. `width` is `nothing` here for that default, else the authored width (a
# `Dates.Period` for a time axis, as milliseconds). An authored Vega-Lite
# `width` object is `vl_width=true`: the author sized the bars in pixels.
function _bar_size(vis::Visual)
    w = get(vis.attributes, :width, automatic)
    g = get(vis.attributes, :gap, 0.2)
    authored = haskey(vis.attributes, :width) || haskey(vis.attributes, :gap)
    g isa Real && isfinite(g) && 0 <= g < 1 || throw(ArgumentError(
        "visual(BarPlot): gap=$(repr(g)) is not a share of the bar's width; give a number from 0 (bars touch) up to, not including, 1, as in Makie (default 0.2)."))
    _makie_bar_width(w) || return (; width=nothing, gap=Float64(g), period=false, authored, vl_width=true)
    period = w isa Dates.Period
    if period
        w isa Dates.FixedPeriod || throw(ArgumentError(
            "visual(BarPlot): width=$(repr(w)) has no fixed length; give a time span such as `Hour(1)` or `Day(1)`."))
        w = Dates.toms(w)
    end
    w === automatic || (w isa Real && isfinite(w) && w > 0) || throw(ArgumentError(
        "visual(BarPlot): width=$(repr(w)) is not a bar width; give a positive number in the position axis's data units (a time span such as `Hour(1)` on a time axis), as in Makie."))
    (; width=w === automatic ? nothing : Float64(w), gap=Float64(g), period, authored, vl_width=false)
end

# A Vega-Lite bar on a continuous position axis is `continuousBandSize` (5 px)
# wide whatever the axis, so hourly bars 27 px apart read as separate sticks
# while Makie draws them `width * (1 - gap)` wide in data units (snag
# `draw-hourly-amou-2b963e4e`). So on a continuous (numeric or time) position
# axis the bar is placed by its edges, `x`/`x2` (`y`/`y2` for `direction=:x`),
# which the dataflow computes from the rows, as `_heatmap_cells!` does for
# heatmap cells: a `window` gives each row the position before it in sorted
# order, a `joinaggregate` the smallest positive step between them, and two
# `calculate`s the edges. Being dataflow, they follow
# `update_data`/`append_data`, rows a page computes (`bound`), rows fetched
# `by_url` and each frame of `config(frame=…)`, and follow the plot's width
# and zoom, since they are data units. The window comes first, so the rows the
# dataset holds (the CSV download) stay as given.
#
# The step is the layer's, over all its rows, as in AlgebraOfGraphics; in a
# facet operator (a faceted figure of several layers) Vega-Lite adds the facet
# fields to the window and join, so each panel takes its own. The unit carries
# `_aov_edges`, naming the bars' own column, so the runtime's readout (and its
# link group) reads the bar's position, not its left edge. The mark's orient is
# stated, because Vega-Lite reads a bar ranged on x and not on y as horizontal.
#
# Left as Vega-Lite draws them: bars on a categorical axis (band scale), binned,
# aggregated or dodged bars (`xOffset`, which Vega-Lite drops on a continuous
# axis), bars ranged by an authored `x2`, and bars whose thickness the author
# gave in Vega-Lite's terms (`continuousBandSize` in pixels, a `width` object,
# or `height` on horizontal bars).
const _BAR_STEP_FIELDS = (lag="__aov_bar_lag", gap="__aov_bar_gap", step="__aov_bar_step")

function _bar_edges!(spec::Dict, encoding::Dict, bs)
    # The axis a bar stands on is the one Vega-Lite does not stretch it along:
    # `direction=:x` states it, and without one Vega-Lite reads it from the
    # column types (`mapping(:seconds, :method)` draws horizontal bars, §4).
    horizontal = _vl_bar_orient(spec["mark"], encoding) == "horizontal"
    ch = horizontal ? "y" : "x"
    e = get(encoding, ch, nothing)
    continuous = e isa Dict && haskey(e, "field") && get(e, "type", nothing) in ("quantitative", "temporal") &&
        !_vl_binning(e) && !_vl_binned(e) && !_vl_agg(e) && !haskey(e, "timeUnit")
    mark = spec["mark"]
    vl_thickness = bs.vl_width || mark isa AbstractDict &&
        (haskey(mark, "continuousBandSize") || horizontal && haskey(mark, "height"))
    if !continuous || haskey(encoding, ch * "2") || haskey(encoding, ch * "Offset") || vl_thickness
        bs.authored && !bs.vl_width &&
            @warn "AlgebraOfVega: `visual(BarPlot)` sets `width`/`gap`; vdraw and vsave apply them to undodged bars on a continuous (numeric or time) position axis, and these bars stand on a $(continuous ? "dodged or ranged" : "categorical") axis, so they keep Vega-Lite's bar width." _id=(:aov_bar_width, continuous) maxlog=1
        return spec
    end
    temporal = e["type"] == "temporal"
    bs.period && !temporal && throw(ArgumentError(
        "visual(BarPlot): width is a time span (a `Dates.Period`), but the bars stand on a numeric axis; give the width as a number in that axis's units."))
    f, n, (lo, hi) = e["field"], _BAR_STEP_FIELDS, (_HEATMAP_CELL_FIELDS[ch].lo, _HEATMAP_CELL_FIELDS[ch].hi)
    # A time is read as epoch milliseconds, whether Vega-Lite parsed the
    # column into dates or left the written text.
    num(x) = temporal ? "time($x)" : x
    v, lag = "datum[" * _vl_json(f) * "]", "datum.$(n.lag)"
    full = isnothing(bs.width) ? "(isValid(datum.$(n.step)) ? datum.$(n.step) : 1)" : _vl_json(bs.width)
    half = "$full * $(_vl_json((1 - bs.gap) / 2))"
    transforms = Any[
        Dict{String,Any}("window" => Any[Dict{String,Any}("op" => "lag", "field" => f, "as" => n.lag)],
            "sort" => Any[Dict{String,Any}("field" => f, "order" => "ascending")], "groupby" => Any[]),
        Dict{String,Any}("calculate" => "isValid($v) && isValid($lag) && $(num(v)) > $(num(lag)) ? " *
            "$(num(v)) - $(num(lag)) : null", "as" => n.gap),
        Dict{String,Any}("joinaggregate" => Any[
            Dict{String,Any}("op" => "min", "field" => n.gap, "as" => n.step)], "groupby" => Any[]),
        Dict{String,Any}("calculate" => "!isValid($v) ? null : $(num(v)) - $half", "as" => lo),
        Dict{String,Any}("calculate" => "!isValid($v) ? null : $(num(v)) + $half", "as" => hi),
    ]
    spec["transform"] = Any[something(_as_vec(get(spec, "transform", nothing)), Any[])...; transforms...]
    # The axis keeps the column's title, not the edge field's name.
    encoding[ch] = merge(e, Dict{String,Any}("field" => lo, "title" => get(e, "title", f)))
    encoding[ch * "2"] = Dict{String,Any}("field" => hi)
    spec["mark"] = _with_mark_property(mark, "orient", horizontal ? "horizontal" : "vertical")
    spec["_aov_edges"] = Dict{String,Any}("channel" => ch, "field" => f, "lo" => lo, "hi" => hi)
    spec
end

# Makie's `barplot` reads `direction` as `:y` (vertical bars, the default) or
# `:x` (horizontal) and refuses anything else.
function _bar_direction(vis::Visual)
    d = get(vis.attributes, :direction, :y)
    d === :x || d === :y || throw(ArgumentError(
        "visual(BarPlot): invalid direction $(repr(d)); the options are :x (horizontal bars) and :y (vertical bars), as in Makie."))
    d
end

# `vis` without the attributes `ks`; `vis` itself when it sets none of them.
function _without_attributes(vis::Visual, ks)
    any(k -> haskey(vis.attributes, k), ks) || return vis
    attrs = Dict(k => v for (k, v) in pairs(vis.attributes) if !(k in ks))
    Visual(vis.plottype, NamedArguments(attrs), vis.target)
end

# How far a horizontal bar reaches (its second positional) is a number. Text
# there means the two columns were written the other way round: AlgebraOfGraphics
# then stands the bars at the first column's values on y and gives them the
# categories' positions 1, 2, … as lengths (measured with AoG 0.13.2), which is
# no bar chart of either column, and Vega-Lite would draw yet another figure. So
# it is refused, naming the spelling that draws the bars.
function _check_bar_length(x::Dict, positional)
    get(x, "type", "quantitative") in ("nominal", "ordinal") || return
    stand, reach = _field_name(positional[1]), _field_name(positional[2])
    throw(ArgumentError(
        "visual(BarPlot; direction=:x): the second positional is how far each bar reaches along x, " *
        "so it must hold numbers, but `$reach` holds text. As in AlgebraOfGraphics, write where each " *
        "bar stands first and its length second: `mapping(:$reach, :$stand) * visual(BarPlot; direction=:x)`."))
end

# A mark with property `k` set to `v`, unless the caller wrote it (a Vega-Lite
# spelling such as `visual(BarPlot; orient="vertical")` passes as written).
_with_mark_property(mark::AbstractString, k, v) = Dict{String,Any}("type" => mark, k => v)
_with_mark_property(mark::AbstractDict, k, v) = (haskey(mark, k) || (mark[k] = v); mark)

# A fixed `visual(BarPlot; fillto=b)` starts every bar at `b` (data units, on
# the value axis), as Makie's `barplot` does: Vega-Lite's `x2`/`y2` datum. A
# mapped `fillto=` wins, as a mapping wins over a fixed colour. Makie also takes
# a vector, one base per bar; that has no spelling here, so it is reported.
function _bar_fixed_base!(encoding::Dict, vis::Visual, channel)
    haskey(vis.attributes, :fillto) || return encoding
    v = vis.attributes[:fillto]
    (v === automatic || haskey(encoding, channel)) && return encoding
    if v isa Real && isfinite(v)
        encoding[channel] = Dict{String,Any}("datum" => v)
    else
        @warn "AlgebraOfVega: `visual(BarPlot)` sets `fillto` to $(v isa AbstractArray ? "an array" : repr(v)); vdraw and vsave take one finite number as every bar's base, so they ignore it. Map a column of bases instead: `mapping(...; fillto=:base)`." _id=(:aov_bar_fillto, typeof(v)) maxlog=1
    end
    encoding
end

# --- Layers drawn on a map (a figure with a geoshape or geobox layer) ---

# A map's area layer: a `geoshape` or a `geobox`. A figure with one is a map.
_is_map_area_layer(layer) = !isnothing(extract_transformation(layer, MapAreaAnalysis))

# Vega-Lite marks that can stand at a longitude/latitude.
const _MAP_MARKS = ("point", "circle", "square", "text", "line", "trail")

_map_layer_kind(a) = "the $(nameof(typeof(a))) analysis"
_map_layer_kind(::Val{:ecdf}) = "visual(ECDFPlot)"

"""
On a map figure (a `+` sum holding a `geoshape` or `geobox` layer) every other layer is
drawn at geographic positions, as on an AlgebraOfGraphics/GeoMakie `GeoAxis`:
its two positionals are longitude and latitude, and they lower to Vega-Lite's
`longitude`/`latitude` channels instead of Cartesian `x`/`y`, which a map does
not have. Only plain marks that can stand at a point qualify.
"""
function _map_layer_to_vl(layer::Layer)
    is_pregrouped(layer) && throw(ArgumentError(
        "geoshape: a layer drawn on a map needs a `data(...)` table with longitude/latitude columns; pregrouped data has none."))
    handler = _layer_handler(layer)
    isnothing(handler) || throw(ArgumentError(
        "geoshape: a layer drawn on a map places its marks at longitude/latitude, so it must be a plain mark such as `visual(Scatter)`; $(_map_layer_kind(handler)) has no map form."))
    n = length(layer.positional)
    n in (0, 2) || throw(ArgumentError(
        "geoshape: a layer drawn on a map takes two positionals, longitude then latitude — `mapping(:lon, :lat)`; got $n."))
    spec = _plain_layer_to_vl(layer; is_sublayer=true, positional_channels=["longitude", "latitude"])
    mark = _mark_type(spec["mark"])
    mark in _MAP_MARKS || throw(ArgumentError(
        "geoshape: a `$mark` mark cannot stand at a longitude/latitude on a map; use `visual(Scatter)`, `visual(Lines)` or `visual(Text)`."))
    enc = get(spec, "encoding", Dict{String,Any}())
    for ch in ("x", "y", "x2", "y2")
        haskey(enc, ch) && throw(ArgumentError(
            "geoshape: a map has no x/y axes, so a layer drawn on it cannot map `$ch`; place its marks with `mapping(:lon, :lat)`."))
    end
    for ch in ("longitude", "latitude")
        e = get(enc, ch, nothing)
        isnothing(e) && throw(ArgumentError(
            "geoshape: a layer drawn on a map needs both coordinates — `mapping(:lon, :lat)`, longitude then latitude."))
        get(e, "type", "quantitative") == "quantitative" || throw(ArgumentError(
            "geoshape: the $ch column \"$(get(e, "field", ""))\" must hold numbers (degrees); it lowers to Vega-Lite type \"$(e["type"])\"."))
    end
    spec
end

# Every unit of a map figure draws through one projection, which Vega-Lite then
# fits to the areas and the points together, as on an AlgebraOfGraphics
# `GeoAxis`. An area layer (geoshape or geobox) that sets `projection=` sets the
# map's, and every other layer draws through it, an area layer that left it out
# included (else through the default such a layer lowered with). Two area
# layers that set different projections cannot share one map.
function _share_map_projection!(layers, units)
    sets = unique((i, u["projection"]) for (i, (l, us)) in enumerate(zip(layers, units))
        if _sets_projection(l) for u in us if haskey(u, "projection"))
    projs = unique(last.(sets))
    length(projs) > 1 && throw(ArgumentError(_projection_conflict_message(sets)))
    shared = isempty(projs) ? [u["projection"] for (l, us) in zip(layers, units)
        if _is_map_area_layer(l) for u in us if haskey(u, "projection")] : projs
    isempty(shared) && return
    for (l, us) in zip(layers, units)
        _sets_projection(l) && continue
        for u in us
            u["projection"] = _owned_copy(first(shared))
        end
    end
end

# Whether a layer sets the map's projection: an area layer given `projection=`
# (`nothing` included, which emits none).
_sets_projection(layer::Layer) =
    _sets_projection(extract_transformation(layer, MapAreaAnalysis))
_sets_projection(::Nothing) = false
_sets_projection(a::MapAreaAnalysis) = !(a.projection isa Automatic)

# Names the projection properties two area layers disagree on, then each
# layer's projection, so that two projections of one type read apart.
function _projection_conflict_message(sets)
    props = unique(Iterators.flatten(keys(p) for (_, p) in sets))
    differ = sort!([k for k in props if !allequal(get(p, k, missing) for (_, p) in sets)];
        by=k -> (k != "type", k))
    "geoshape: one map draws through one projection, but its geoshape/geobox layers set different ones, " *
        "which differ in $(join(("`$k`" for k in differ), ", ", " and ")):\n" *
        join(("  layer $i of the sum: projection = $(_projection_text(p))" for (i, p) in sets), "\n") *
        "\nSet `projection=` on one geoshape/geobox layer and leave it out on the others, which then draw " *
        "through it, or give every such layer the same `projection=`."
end

_projection_text(p::AbstractDict) = "{" * join(("$k: $(_projection_value_text(p[k]))"
    for k in sort!(collect(keys(p)); by=k -> (k != "type", k))), ", ") * "}"

# A GeoJSON value (a `fit`) can hold thousands of coordinates, so it is named
# by its GeoJSON type instead of printed.
const _GEOJSON_TYPES = ("Feature", "FeatureCollection", "GeometryCollection", "Point",
    "MultiPoint", "LineString", "MultiLineString", "Polygon", "MultiPolygon")
_is_geojson(v) = v isa AbstractDict && get(v, "type", nothing) in _GEOJSON_TYPES
_projection_value_text(v) = JSON.json(v)
_projection_value_text(v::AbstractDict) = _is_geojson(v) ? "a GeoJSON $(v["type"])" : JSON.json(v)
_projection_value_text(v::AbstractVector) =
    !isempty(v) && all(_is_geojson, v) ? "$(length(v)) GeoJSON objects" : JSON.json(v)

# Vega-Lite cannot compile an area layer's `lookup` inside a layered facet:
# the projection the layers share is fitted from outside the facet, and the
# fit then names the lookup's dataset out of scope ("Undefined data set name:
# child_layer_0_lookup_0", vega-lite 5.23). So a faceted map runs each area
# layer's lookup on the merged rows before the facet splits them. Each lookup
# writes fields of its own, so two area layers keep their own areas; rows of
# the other layers match no area, or carry one they never draw.
function _hoist_map_lookup!(spec::Dict, ls::Dict)
    _mark_type(get(ls, "mark", nothing)) in ("geoshape", "rect") || return
    transforms = get(ls, "transform", nothing)
    transforms isa AbstractVector || return
    i = findfirst(_is_map_lookup, transforms)
    isnothing(i) && return
    lookup = popat!(transforms, i)
    hoisted = get!(spec, "transform", Any[])
    n = count(t -> t isa AbstractDict && haskey(t, "lookup"), hoisted) + 1
    _rename_map_lookup!(lookup, lookup["as"], ls["encoding"], n)
    push!(hoisted, lookup)
end

# The lookup an area term wrote (`_map_lookup`), told apart by its output.
_is_map_lookup(t) = t isa AbstractDict && haskey(t, "lookup") && _is_map_output(get(t, "as", nothing))
_is_map_output(as::AbstractString) = as == _GEOSHAPE_FIELD
_is_map_output(as::AbstractVector) = Tuple(as) == _GEOBOX_FIELDS
_is_map_output(_) = false

# A geoshape's Feature lands in `__geometry_<n>__`, a geobox's edges in
# `__west_<n>__` …, and the encoding that places the area follows.
function _rename_map_lookup!(lookup, ::AbstractString, enc, n)
    lookup["as"] = "__geometry_$(n)__"
    enc["shape"]["field"] = lookup["as"]
end
function _rename_map_lookup!(lookup, ::AbstractVector, enc, n)
    lookup["as"] = ["__$(e)_$(n)__" for e in _GEOBOX_EDGES]
    for (ch, f) in zip(("longitude", "latitude", "longitude2", "latitude2"), lookup["as"])
        enc[ch]["field"] = f
    end
end

# Merge each AoG layer's own encoding override (`VegaSpec.layer_encodings`, set
# when a summand of a `+` sum carried `config(encoding=…)`) into the Vega-Lite
# units that layer lowered to — and into no other layer's. `units[i]` lists the
# unit dicts layer `i` contributed. Each unit gets its own owned copy of the
# override, which the later default passes (`_apply_no_zero_default!`, …) extend.
function _apply_layer_encodings!(units::AbstractVector, layer_encodings::AbstractVector)
    isempty(layer_encodings) && return
    length(layer_encodings) == length(units) || error(
        "AlgebraOfVega: $(length(layer_encodings)) per-layer encoding overrides " *
        "for a drawable with $(length(units)) layers.")
    for (us, enc) in zip(units, layer_encodings)
        isnothing(enc) && continue
        for u in us
            _merge_encoding_config!(u, _owned_copy(enc))
        end
    end
end

# The nearest descendants of `node` that carry their own `data`. Vega-Lite runs a
# parent's transforms only on the data a child inherits, so such a child (every
# layer of a map, a layer with another table) needs them itself.
function _with_own_data(node::AbstractDict, out=AbstractDict[])
    for key in ("layer", "spec")
        children = get(node, key, nothing)
        for child in (children isa AbstractVector ? children : (children,))
            child isa AbstractDict || continue
            haskey(child, "data") ? push!(out, child) : _with_own_data(child, out)
        end
    end
    out
end

# Run `transform` first on every row `node` draws, before the transforms AoV
# generated there (a map's lookup, a `density()`), which would otherwise be lost
# or would hide the source rows. Each target gets its own copy: later passes
# extend it, and the same `Config` lowers again on every re-render.
function _prepend_transform!(node::AbstractDict, transform::AbstractVector)
    isempty(transform) && return node
    nested = _with_own_data(node)
    if haskey(node, "data") || isempty(nested)
        rest = something(_as_vec(get(node, "transform", nothing)), Any[])
        node["transform"] = Any[_owned_copy(transform)...; rest...]
    end
    foreach(n -> _prepend_transform!(n, transform), nested)
    node
end

# Run each AoG layer's own transform (`VegaSpec.layer_transforms`, set when a
# summand of a `+` sum carried `config(transform=…)`) on the Vega-Lite units that
# layer lowered to, and on no other layer's. This runs before a facet merges the
# layers' rows, so the `__src` filter that picks a layer's rows stays in front.
function _apply_layer_transforms!(units::AbstractVector, layer_transforms::AbstractVector)
    isempty(layer_transforms) && return
    length(layer_transforms) == length(units) || error(
        "AlgebraOfVega: $(length(layer_transforms)) per-layer transforms " *
        "for a drawable with $(length(units)) layers.")
    for (us, transform) in zip(units, layer_transforms)
        isnothing(transform) && continue
        foreach(u -> _prepend_transform!(u, transform), us)
    end
end

# `visual(...; inspectable=false)` lets the pointer through every mark the layer
# draws, analyses included: hover, tooltips, clicks and taps reach the mark
# beneath it, as Makie's `DataInspector` skips such a plot and shows the one
# beneath (text labels over a map's regions). Each mark gets the style
# `aov-passive`, which the runtime turns into Vega's `interactive: false`
# (`_AOV_PASSIVE`). `units` holds each layer's lowered units, as for
# `_apply_layer_transforms!`.
_layer_passive(layer) = (vis = extract_visual(layer);
    !isnothing(vis) && get(vis.attributes, :inspectable, true) === false)
function _apply_layer_passive!(units::AbstractVector, layers::AbstractVector)
    for (us, layer) in zip(units, layers)
        _layer_passive(layer) && foreach(_mark_passive!, us)
    end
end
# `visual(...; label="Observed")`, AoG's name for a layer without a colour
# mapping: its legend entry and the readout's name for its series. Each unit the
# layer draws is tagged `_aov_label`; `_apply_label_legends!` (src/to_vegalite.jl)
# gives the entry, and the runtime's readout reads the tag.
_layer_label(layer) = (vis = extract_visual(layer);
    isnothing(vis) ? nothing : _label_text(get(vis.attributes, :label, nothing)))
_label_text(::Nothing) = nothing
_label_text(s::AbstractString) = isempty(s) ? nothing : String(s)
_label_text(x) = _label_text(string(x))
function _apply_layer_labels!(units::AbstractVector, layers::AbstractVector)
    for (us, layer) in zip(units, layers)
        label = _layer_label(layer)
        isnothing(label) && continue
        foreach(u -> u isa AbstractDict && (u["_aov_label"] = label), us)
    end
end
# `visual(...; legend=(; markersize=12))`, AoG's overrides for the symbols the layer
# contributes to the legends, a `label` entry's or a mapped scale's: a small point is
# then easy to find in the legend. `visible=false` leaves the layer out of them. Each
# unit is tagged `_aov_legend`, the overrides under AoG's names with Vega-Lite's
# values, which `_apply_label_legends!` and `_apply_legend_swatches!` read
# (src/to_vegalite.jl). An attribute no symbol takes here is reported.
const _LEGEND_OVERRIDES = (:markersize, :linewidth, :strokewidth, :linestyle, :color, :strokecolor, :alpha, :visible)
_layer_legend(layer) = (vis = extract_visual(layer);
    isnothing(vis) ? nothing : _legend_overrides(get(vis.attributes, :legend, nothing)))
_legend_overrides(::Nothing) = nothing
_legend_overrides(x) = throw(ArgumentError(
    "AlgebraOfVega: `visual(...; legend=…)` takes the attributes of the layer's legend symbols, " *
    "such as `legend=(; markersize=12)`; got $(repr(x))."))
function _legend_overrides(legend::Union{NamedTuple,AbstractDict})
    set, ignored = Dict{String,Any}(), Symbol[]
    for (key, v) in pairs(legend)
        k = Symbol(key)
        # `:ink` and `:background` follow the page through a mark's style, which a legend symbol has not.
        token = k in (:color, :strokecolor) && v in (:ink, :background)
        k in _LEGEND_OVERRIDES && !token || (push!(ignored, k); continue)
        set[string(k)] = k === :markersize && v isa Real ? _markersize_to_vl_size(v) :
            k === :linestyle ? something(_linestyle_to_strokedash(v), [1, 0]) :
            k in (:color, :strokecolor) ? _color_to_css(v) : v
    end
    isempty(ignored) || @warn "AlgebraOfVega: `visual(...; legend=…)` sets $(join(("`$k=$(repr(legend[k]))`" for k in ignored), ", ")), which no legend symbol takes in vdraw and vsave; it takes $(join(("`$k`" for k in _LEGEND_OVERRIDES), ", ")), with fixed colours." _id=(:aov_legend_overrides, Tuple(ignored)) maxlog=1
    isempty(set) ? nothing : set
end
function _apply_layer_legends!(units::AbstractVector, layers::AbstractVector)
    for (us, layer) in zip(units, layers)
        set = _layer_legend(layer)
        isnothing(set) || foreach(u -> _foreach_mark_unit(d -> (d["_aov_legend"] = set), u), us)
    end
end
# `visual(...; clip=true)` cuts every mark the layer draws at the frame,
# analyses included: an interval's rules and median point, a ribbon's bands and
# line, a density's area. A plain layer's mark already carries it
# (`visual_attrs_to_mark_props`); an analysis builds its marks from scratch, so
# without this pass the attribute reached none of them and the page drew a
# zoomed forest's intervals whole (snag `pointinterval-ma-10864d08`). Under
# pan/zoom, `_keep_own_clips!` then styles each clipped mark `aov-own-clip`, so
# the page keeps it cut before the reader zooms, as `vsave` does. The authored
# value is copied as written, so `clip=false` keeps the marks whole even once
# zoomed, as on a plain layer. Reference labels are added later
# (`_apply_ref_labels!`) and keep their own `clip: false`.
_layer_clip(layer) = (vis = extract_visual(layer);
    isnothing(vis) ? nothing : get(vis.attributes, :clip, nothing))
function _apply_layer_clip!(units::AbstractVector, layers::AbstractVector)
    for (us, layer) in zip(units, layers)
        clip = _layer_clip(layer)
        isnothing(clip) && continue
        foreach(u -> _map_marks!(m -> _mark_with_clip(m, clip), u), us)
    end
end
_mark_with_clip(mark::AbstractString, clip) = Dict{String,Any}("type" => mark, "clip" => clip)
_mark_with_clip(mark::AbstractDict, clip) = get(mark, "clip", nothing) == clip ? mark :
    merge(Dict{String,Any}(string(k) => v for (k, v) in pairs(mark)), Dict{String,Any}("clip" => clip))
_mark_with_clip(mark, clip) = mark
# The `visual(...)` attributes that apply to every mark a layer draws, analyses
# included, rather than to one mark property: `inspectable`, `label`, `legend` and `clip`.
# A summand's per-layer options (`VegaSpec.layer_options`, `_LAYER_OPTIONS`) on
# every unit its layers drew. `config(data_export=false)` styles each mark
# `aov-context` (`_AOV_CONTEXT`), and the runtime's export rule counts no such
# mark (`_markDrawsValues`), so ⬇ CSV and "Show data" leave out a table that
# only context marks read: a reference line maps a column onto a position, so
# the rule alone would export it (co-report `e3a4661b` of snag
# `export-column-or-b0b632be`). `units` holds each layer's lowered units, as for
# `_apply_layer_transforms!`.
function _apply_layer_options!(units::AbstractVector, layer_options::AbstractVector)
    isempty(layer_options) && return
    length(layer_options) == length(units) || error(
        "AlgebraOfVega: $(length(layer_options)) per-layer options for $(length(units)) layers.")
    for (us, opts) in zip(units, layer_options)
        isnothing(opts) && continue
        get(opts, :data_export, true) === false && foreach(_mark_context!, us)
    end
end
_mark_context!(x) = _map_marks!(m -> _mark_with_style(m, _AOV_CONTEXT), x)

function _apply_layer_visuals!(units::AbstractVector, layers::AbstractVector)
    _apply_layer_passive!(units, layers)
    _apply_layer_labels!(units, layers)
    _apply_layer_legends!(units, layers)
    _apply_layer_clip!(units, layers)
    _apply_layer_text_position!(units, layers)
    # Not an attribute: a plain Rangebars/Errorbars/Band layer's units are its
    # interval marks (src/interval_switch.jl).
    _apply_layer_intervals!(units, layers)
end

# Visit every node with a mark, through only the composition children. Data,
# config and AoV metadata can contain mark-shaped dictionaries too; they are
# not drawing units. Unlike `_each_frame_unit`, this includes marked parents.
_foreach_mark_unit(f, x) = nothing
_foreach_mark_unit(f, v::AbstractVector) = foreach(u -> _foreach_mark_unit(f, u), v)
function _foreach_mark_unit(f, d::AbstractDict)
    haskey(d, "mark") && f(d)
    for k in ("layer", "spec", "hconcat", "vconcat", "concat")
        haskey(d, k) && _foreach_mark_unit(f, d[k])
    end
end
# Replace each mark with `f(mark)`; the traversal itself does not copy nodes.
_map_marks!(f, x) = _foreach_mark_unit(d -> (d["mark"] = f(d["mark"])), x)
_mark_passive!(x) = _map_marks!(_passive_mark, x)
# A mark with the passive style added after its own.
_passive_mark(mark) = _mark_with_style(mark, _AOV_PASSIVE)
# A copy of `mark` with the style `name` added after its own; a composite mark's
# style moves onto the parts it draws (`_style_composite_parts`).
function _mark_with_style(mark, name)
    m = mark isa AbstractDict ? Dict{String,Any}(string(k) => v for (k, v) in pairs(mark)) :
        Dict{String,Any}("type" => string(mark))
    styles = haskey(m, "style") ? _style_list(m["style"]) : String[]
    name in styles || push!(styles, name)
    m["style"] = length(styles) == 1 ? only(styles) : styles
    _style_composite_parts(m)
end

function layers_to_vl(layers::Layers; layer_encodings::AbstractVector=Any[],
        layer_transforms::AbstractVector=Any[], layer_options::AbstractVector=Any[])
    layers = _resolve_column_selectors(layers)
    # Check if any layer is faceted density (density with y group) — needs special handling
    has_faceted_density = false
    facet_field = nothing
    shared_table = nothing
    shared_data = nothing

    for l in layers.layers
        is_pregrouped(l) && continue
        table = extract_data(l)
        if !isnothing(table) && isnothing(shared_table)
            shared_data = data_to_vl(table)
            shared_table = table
        end
        dens = extract_transformation(l, DensityAnalysis)
        if !isnothing(dens) && haskey(l.named, :y)
            has_faceted_density = true
            facet_field = string(l.named[:y])
        end
    end

    if has_faceted_density && !isnothing(facet_field)
        return _faceted_layers_to_vl(layers, facet_field, shared_table, shared_data;
            layer_encodings, layer_transforms, layer_options)
    end

    # Check if any layer is an analysis type (produces own summarized data)
    # or a map area (carries its own table, joined to its areas by lookup)
    map_figure = any(_is_map_area_layer, layers.layers)
    has_analysis = map_figure ||
        any(l -> !isnothing(extract_transformation(l, TidybayesAnalysis)), layers.layers)

    spec = Dict{String,Any}("\$schema" => VL_SCHEMA)
    # Only share data at top level when no analysis layers are present
    if !has_analysis && !isnothing(shared_data)
        spec["data"] = shared_data
    end

    outer_facet = Dict{String,Any}()
    layer_specs = Dict{String,Any}[]
    units = Vector{Dict{String,Any}}[]

    for layer in layers.layers
        ls = map_figure && !_is_map_area_layer(layer) ? _literal_fields!(_map_layer_to_vl(layer)) :
            layer_to_vl(layer; is_sublayer=true)
        n_before = length(layer_specs)

        if haskey(ls, "facet")
            # Faceted analysis spec — lift facet, flatten inner sublayers with their data
            merge!(outer_facet, ls["facet"])
            inner = ls["spec"]
            inner_data = get(ls, "data", get(inner, "data", nothing))
            for sl in get(inner, "layer", [inner])
                if !isnothing(inner_data) && !haskey(sl, "data")
                    sl["data"] = inner_data
                end
                push!(layer_specs, sl)
            end
        elseif haskey(ls, "layer")
            # Multi-layer (unfaceted analysis) — flatten sublayers with attached data
            sub_data = get(ls, "data", nothing)
            for sl in ls["layer"]
                if !isnothing(sub_data) && !haskey(sl, "data")
                    sl["data"] = sub_data
                end
                push!(layer_specs, sl)
            end
        else
            # Single layer
            if has_analysis && !haskey(ls, "data")
                # Mixed mode — ensure each layer carries its own data
                table = extract_data(layer)
                !isnothing(table) && (ls["data"] = data_to_vl(table))
            elseif !has_analysis
                table = extract_data(layer)
                if !isnothing(table) && table === shared_table
                    delete!(ls, "data")
                end
            end
            push!(layer_specs, ls)
        end
        push!(units, layer_specs[n_before+1:end])
    end
    map_figure && _share_map_projection!(layers.layers, units)
    _apply_layer_transforms!(units, layer_transforms)
    _apply_layer_visuals!(units, layers.layers)
    _apply_layer_options!(units, layer_options)

    # Also collect facet from regular layer encodings (col=/row= → column/row channels,
    # layout= → the single-field `facet` wrap channel). VL compiles a `facet` channel
    # left inside a `layer` array without complaint but SILENTLY DROPS it (verified by
    # headless compile: no `layout` in the emitted Vega spec, no warning), so a plain
    # layer's layout= has to be lifted to the operator here or the panels never appear.
    # Only lift it when no grid channel claimed the operator first — VL cannot mix the
    # wrap and grid forms.
    for ls in layer_specs
        enc = get(ls, "encoding", nothing)
        isnothing(enc) && continue
        haskey(enc, "column") && !haskey(outer_facet, "column") && (outer_facet["column"] = enc["column"])
        haskey(enc, "row") && !haskey(outer_facet, "row") && (outer_facet["row"] = enc["row"])
        haskey(enc, "facet") && isempty(outer_facet) && merge!(outer_facet, enc["facet"])
    end

    addressed = isempty(outer_facet) ? nothing : _facet_address(shared_data, layer_specs)
    if !isnothing(addressed)
        # Every layer draws the one table a `by_url` address serves: the facet
        # partitions it as it does inline rows, with no merge.
        for ls in layer_specs
            delete!(ls, "data")
            map_figure && _hoist_map_lookup!(spec, ls)
        end
        for ls in layer_specs
            enc = get(ls, "encoding", nothing)
            isnothing(enc) && continue
            delete!(enc, "column")
            delete!(enc, "row")
            delete!(enc, "facet")
        end
        _harmonize_axis_types!(layer_specs)
        spec["data"] = addressed
        spec["facet"] = outer_facet
        spec["spec"] = Dict{String,Any}("layer" => layer_specs)
    elseif !isempty(outer_facet)
        # VL facet only filters inherited (outer) data — per-sublayer data is NOT filtered.
        # Fix: merge all sublayer data into one outer dataset tagged with __source__,
        # then add filter transforms to each sublayer so they only see their own rows.
        # Rows go in as they are: a `Dict{String,Any}[]` would turn a given
        # table's ordered rows (`_Row`) back into hash-ordered copies.
        merged_values = AbstractDict{String,Any}[]
        seen_data = Dict{UInt,String}()  # objectid(values) → source tag

        # Re-include hoisted shared_data for sublayers that had their data removed
        hoisted_layers = filter(ls -> !haskey(ls, "data"), layer_specs)
        if !isnothing(shared_data) && !isempty(hoisted_layers)
            vals = get(shared_data, "values", nothing)
            if !isnothing(vals)
                tag = _facet_source!(merged_values, seen_data, vals)
                foreach(ls -> _facet_source_filter!(ls, tag), hoisted_layers)
            end
        end

        for ls in layer_specs
            data = get(ls, "data", nothing)
            isnothing(data) && continue
            vals = get(data, "values", nothing)
            isnothing(vals) && continue
            # Replace per-sublayer data with a filter transform
            delete!(ls, "data")
            _facet_source_filter!(ls, _facet_source!(merged_values, seen_data, vals))
            map_figure && _hoist_map_lookup!(spec, ls)
        end
        # Strip column/row/facet from sublayer encodings — facet is at top level
        for ls in layer_specs
            enc = get(ls, "encoding", nothing)
            isnothing(enc) && continue
            delete!(enc, "column")
            delete!(enc, "row")
            delete!(enc, "facet")
        end
        _harmonize_axis_types!(layer_specs)
        spec["data"] = Dict{String,Any}("values" => merged_values)
        spec["facet"] = outer_facet
        spec["spec"] = Dict{String,Any}("layer" => layer_specs)
    else
        _harmonize_axis_types!(layer_specs)
        haskey(spec, "data") || _hoist_shared_data!(spec, layer_specs)
        spec["layer"] = layer_specs
    end
    _apply_layer_encodings!(units, layer_encodings)

    spec
end

# A table several layers of an unfaceted figure draw is written once, as the
# figure's top-level `data`, which those layers inherit. An analysis lowers to
# several Vega-Lite layers over one summary (a ribbon's bands and median line,
# per colour group), and `layers_to_vl` flattens them into the figure, giving
# each its own `data`: the same Dict, but written out once per layer. One
# reference line beside a three-colour ribbon (9 layers) made the JSON 8.4 times
# larger (snag `one-extra-layer-dfa741c3`). Vega-Lite merged the copies into one
# source at compile time, so they only cost bytes, and inheriting the table
# keeps that one source as `source_0`, the shape the ribbon has when drawn alone
# (the runtime's data operations, ribbon groups and picker read the top-level
# rows).
#
# Hoisted: the inline table the most layers draw (by identity; ties: more rows,
# then the first), when at least two do. Only when every layer has `data` of
# its own, since a layer without would start drawing the hoisted rows. A second
# shared table keeps a copy per layer.
function _hoist_shared_data!(spec::Dict, layer_specs::AbstractVector)
    uses = IdDict{Any,Int}()
    for ls in layer_specs
        d = get(ls, "data", nothing)
        d isa AbstractDict || return spec
        uses[d] = get(uses, d, 0) + 1
    end
    best, rank = nothing, (0, -1)
    for ls in layer_specs
        d = ls["data"]
        vals = get(d, "values", nothing)
        (uses[d] >= 2 && vals isa AbstractVector) || continue
        r = (uses[d], length(vals))
        r > rank && ((best, rank) = (d, r))
    end
    isnothing(best) && return spec
    for ls in layer_specs
        ls["data"] === best && delete!(ls, "data")
    end
    spec["data"] = best
    spec
end

# A faceted figure merges its layers' rows into one `__src`-tagged dataset
# (`layers_to_vl`), because Vega-Lite's facet partitions only the data a layer
# inherits. Rows read from a `by_url` address cannot be merged in Julia. When
# every layer draws the same address, that address is the facet's data and the
# layers inherit it (returned here); when the layers draw an address and
# anything else, the figure is refused. `nothing`: no layer reads an address.
#
# Rows a page computes in the browser (`bound(p; columns)`, `bound_columns.jl`)
# are likewise not merged when every layer draws them: the merged rows would
# carry a `__src` the browser's columns lack. The shared dataset is the
# facet's data, as an address is.
#
# A table a page names (`data(table; name)`, src/named_tables.jl) is the same:
# the facet's data when every layer draws it, and refused beside layers with
# other rows, since the merge would leave no dataset of that name.
_url_data(d) = d isa AbstractDict && haskey(d, "url") && !haskey(d, "values")
_bound_data(d) = d isa AbstractDict && !isnothing(_bound_record(get(d, "values", nothing)))
_named_data(d) = d isa AbstractDict && haskey(d, "name")
function _facet_address(shared_data, layer_specs)
    datasets = Any[get(ls, "data", shared_data) for ls in layer_specs]
    _bound_data(shared_data) && all(d -> d === shared_data, datasets) && return shared_data
    if !any(_url_data, datasets) && any(_named_data, datasets)
        _named_data(shared_data) && all(d -> d === shared_data || isequal(d, shared_data), datasets) &&
            return shared_data
        names = unique(d["name"] for d in datasets if _named_data(d))
        throw(ArgumentError("A faceted figure draws all its layers from one dataset, so AoV merges its layers' " *
            "tables into one in Julia, and the table named $(join(("\"$n\"" for n in names), " and ")) would " *
            "no longer be a dataset a page can fill. Give every layer that one named table, or leave the " *
            "tables unnamed and refresh the figure with `update_spec(id, spec)`."))
    end
    any(_url_data, datasets) || return nothing
    first_url = datasets[findfirst(_url_data, datasets)]
    all(d -> _url_data(d) && d == first_url, datasets) && return first_url
    urls = unique(d["url"] for d in datasets if _url_data(d))
    throw(ArgumentError("A faceted figure draws all its layers from one dataset, so a layer read from " *
        "$(join(("\"$u\"" for u in urls), " and ")) cannot be faceted beside layers with other rows. " *
        "Give every layer the same `by_url` table, or pass these layers their tables without `by_url`."))
end

# For sibling sublayers that encode the same `field` on the same axis
# (x / y) but disagree on `type`, coerce all to the most conservative
# (nominal) type. Fixes the "Unrecognized scale name: child_layer_N_x"
# compile failure when e.g. a vertical pointinterval (group axis hardcoded
# nominal) is overlaid with a `visual(Scatter)` whose Int-column positional
# gets inferred as quantitative: VL emits per-layer band+linear scales that
# don't cross-reference.
#
# Nominal is the safe coercion: any value can be treated as a category,
# while quantitative requires numeric values — string categories can't be
# widened without data loss.
# Get `ls.encoding[axis]` as a Dict, or nothing if any step doesn't fit.
_axis_enc(ls::Dict, axis) = let enc = _as_dict(get(ls, "encoding", nothing))
    isnothing(enc) ? nothing : _as_dict(get(enc, axis, nothing))
end
_axis_enc(_, _) = nothing

function _harmonize_axis_types!(layer_specs::Vector{Dict{String,Any}})
    for axis in ("x", "y")
        # field → any sublayer has `type=nominal` for it
        nominal_fields = Set{String}()
        for ls in layer_specs
            ae = _axis_enc(ls, axis)
            isnothing(ae) && continue
            f = _as_str(get(ae, "field", nothing))
            isnothing(f) && continue
            get(ae, "type", nothing) == "nominal" && push!(nominal_fields, f)
        end
        isempty(nominal_fields) && continue
        for ls in layer_specs
            ae = _axis_enc(ls, axis)
            isnothing(ae) && continue
            f = _as_str(get(ae, "field", nothing))
            (!isnothing(f) && f in nominal_fields) || continue
            get(ae, "type", nothing) == "nominal" && continue
            ae["type"] = "nominal"
            # Drop scale config that's meaningless for nominal axes
            sc = _as_dict(get(ae, "scale", nothing))
            if !isnothing(sc)
                st = _as_str(get(sc, "type", nothing))
                if !isnothing(st) && st in ("log", "sqrt", "pow", "symlog")
                    delete!(sc, "type")
                end
                isempty(sc) && delete!(ae, "scale")
            end
        end
    end
    layer_specs
end

function _faceted_layers_to_vl(layers, facet_field, shared_table, shared_data;
        layer_encodings::AbstractVector=Any[], layer_transforms::AbstractVector=Any[],
        layer_options::AbstractVector=Any[])
    # For density + pointinterval combos: facet by group field, inner spec has layers
    inner_layers = Dict{String,Any}[]
    units = Vector{Dict{String,Any}}[]

    # Check if we have visual layers alongside density (raincloud-style) — need range scaling
    has_visual_layers = any(l -> begin
        isnothing(extract_transformation(l, DensityAnalysis)) && isnothing(extract_transformation(l, TidybayesAnalysis)) && !isnothing(_resolved_visual(l))
    end, layers.layers)

    for layer in layers.layers
        n_before = length(inner_layers)
        dens = extract_transformation(layer, DensityAnalysis)
        if !isnothing(dens)
            # Density sublayer (unfaceted version)
            x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "value"
            x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "value"
            vis = extract_visual(layer)
            opacity = 0.4
            if !isnothing(vis) && haskey(vis.attributes, :opacity)
                opacity = vis.attributes[:opacity]
            end
            y_enc = Dict{String,Any}("field" => "dens", "type" => "quantitative", "title" => nothing, "axis" => nothing)
            if has_visual_layers
                y_enc["scale"] = Dict{String,Any}("range" => [0, 40])
            end
            push!(inner_layers, Dict{String,Any}(
                "mark" => Dict{String,Any}("type" => "area", "orient" => "vertical", "opacity" => opacity),
                "transform" => [Dict{String,Any}("density" => x_field, "as" => ["val", "dens"])],
                "encoding" => Dict{String,Any}(
                    "x" => Dict{String,Any}("field" => "val", "type" => "quantitative", "title" => x_label),
                    "y" => y_enc,
                ),
            ))
        else
            analysis = extract_transformation(layer, TidybayesAnalysis)
            if !isnothing(analysis)
                # Compute interval summary per-group using VL transforms instead
                x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "value"
                probs = _analysis_probs(analysis)
                point_sym = hasproperty(analysis, :point) ? analysis.point : :median

                # Use VL quantile transforms for intervals within facet
                sorted_probs = sort(probs, rev=true)
                styles = _interval_styles(analysis, sorted_probs)

                for (i, prob) in enumerate(sorted_probs)
                    lo_p = (1 - prob) / 2
                    hi_p = 1 - lo_p
                    enc = Dict{String,Any}(
                        "x" => Dict{String,Any}("aggregate" => "min", "field" => "val", "type" => "quantitative"),
                        "x2" => Dict{String,Any}("aggregate" => "max", "field" => "val"),
                    )
                    style = styles[i]
                    _apply_opacity!(enc, style.opacity)
                    mark = Dict{String,Any}("type" => "rule", "strokeWidth" => style.stroke_width)
                    push!(inner_layers, Dict{String,Any}(
                        "mark" => mark,
                        "transform" => [
                            Dict{String,Any}("quantile" => x_field, "probs" => [lo_p, hi_p], "as" => ["prob", "val"]),
                            Dict{String,Any}("fold" => ["val"]),
                        ],
                        "encoding" => enc,
                    ))
                end

                # Median point, sized by `visual(; markersize)` as in the plain emitters
                point_mark = Dict{String,Any}("type" => "point", "filled" => true, "size" => 60, "color" => "white", "stroke" => "#333", "strokeWidth" => 1.5)
                if analysis isa Union{PointIntervalAnalysis,GradientIntervalAnalysis}
                    name = analysis isa GradientIntervalAnalysis ? "gradient_interval()" : "pointinterval()"
                    merge!(point_mark, Dict{String,Any}(string(k) => v for (k, v) in pairs(_interval_point_size(layer, name, 60))))
                end
                push!(inner_layers, Dict{String,Any}(
                    "mark" => point_mark,
                    "transform" => [Dict{String,Any}("quantile" => x_field, "probs" => [0.5], "as" => ["prob", "val"])],
                    "encoding" => Dict{String,Any}(
                        "x" => Dict{String,Any}("field" => "val", "type" => "quantitative"),
                    ),
                ))
            else
                # Standard layer (e.g. visual(Scatter, BoxPlot)) inside facet
                # Strip the facet field from encoding — it's handled by facet, not y axis
                x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "value"
                vis = _resolved_visual(layer)
                if !isnothing(vis)
                    mark = _visual_mark(vis)

                    enc = Dict{String,Any}(
                        "x" => Dict{String,Any}("field" => x_field, "type" => "quantitative"),
                    )

                    if vis.plottype <: Scatter
                        # Add jitter for scatter inside facet (like original raincloud)
                        push!(inner_layers, Dict{String,Any}(
                            "mark" => mark,
                            "transform" => [Dict{String,Any}("calculate" => "-random() * 15 - 2", "as" => "jitter")],
                            "encoding" => merge(enc, Dict{String,Any}(
                                "y" => Dict{String,Any}("field" => "jitter", "type" => "quantitative",
                                                         "axis" => nothing, "scale" => Dict{String,Any}("range" => [0, 40])),
                            )),
                        ))
                    else
                        push!(inner_layers, Dict{String,Any}("mark" => mark, "encoding" => enc))
                    end
                end
            end
        end
        push!(units, inner_layers[n_before+1:end])
    end
    foreach(_literal_fields!, inner_layers)
    _apply_layer_encodings!(units, layer_encodings)
    _apply_layer_transforms!(units, layer_transforms)
    _apply_layer_visuals!(units, layers.layers)
    _apply_layer_options!(units, layer_options)

    spec = Dict{String,Any}(
        "\$schema" => VL_SCHEMA,
        "data" => shared_data,
        "facet" => Dict{String,Any}("field" => _vl_field(facet_field), "type" => "nominal",
                                     "header" => Dict{String,Any}("title" => nothing, "labelFontSize" => 14)),
        "columns" => 1,
        "spec" => Dict{String,Any}(
            "width" => 500, "height" => (has_visual_layers ? 70 : 60),
            "layer" => inner_layers,
        ),
    )
    spec
end
