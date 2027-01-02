# --- Tidybayes-style analysis types ---

abstract type TidybayesAnalysis end

# How `pointinterval` draws its intervals: `continuous`, on an axis of numbers or
# dates in place of evenly spaced categories, and `linewidth`, one stroke width
# per interval, widest interval first (`nothing`: AoV's own).
struct IntervalLook
    continuous::Bool
    linewidth::Union{Nothing,Vector{Float64}}
end
IntervalLook() = IntervalLook(false, nothing)

struct PointIntervalAnalysis <: TidybayesAnalysis
    probs::Vector{Float64}
    point::Symbol
    detail_fields::Vector{Symbol}
    orientation::Symbol
    look::IntervalLook
end

struct GradientIntervalAnalysis <: TidybayesAnalysis
    probs::Vector{Float64}
    point::Symbol
    detail_fields::Vector{Symbol}
    orientation::Symbol
end

# Which view a ribbon with few x values starts in (`intervals=`): `:auto`
# picks point-intervals when its colour groups' bands overlap by more than
# `threshold` of the y range (one group, as without a colour mapping, overlaps
# nothing); `:ribbons`/`:intervals` always start there.
struct RibbonIntervals
    start::Symbol
    threshold::Float64
end

# The `:auto` threshold (share of the y range), and the most distinct x values
# a ribbon may have to be offered as point-intervals.
const _RIBBON_OVERLAP_THRESHOLD = 0.1
const _RIBBON_INTERVAL_MAX_X = 12

_ribbon_intervals(start::Bool) = RibbonIntervals(start ? :intervals : :ribbons, _RIBBON_OVERLAP_THRESHOLD)
function _ribbon_intervals(threshold::Real)
    0 <= threshold <= 1 || throw(ArgumentError(
        "intervals=$threshold: a threshold is a share of the y range, between 0 and 1"))
    RibbonIntervals(:auto, Float64(threshold))
end
function _ribbon_intervals(start::Symbol)
    start === :auto || throw(ArgumentError(
        "intervals=:$start: pass :auto, a threshold between 0 and 1, or true/false"))
    RibbonIntervals(:auto, _RIBBON_OVERLAP_THRESHOLD)
end
_ribbon_intervals(x) = throw(ArgumentError(
    "intervals=$(repr(x)): pass :auto, a threshold between 0 and 1, or true/false"))

struct LineRibbonAnalysis <: TidybayesAnalysis
    probs::Vector{Float64}
    show_line::Bool
    detail_fields::Vector{Symbol}
    single_x_glyph::Bool
    intervals::RibbonIntervals
end

# A `bands=` figure states what its columns hold, or leaves it unstated
# (`nothing`): `probs`, the central mass of each band in the bands' order
# (widest first), and `point`, the statistic its centre column holds
# (`_bands_statistic` when unstated). They name
# the summary caption's width and point and the tooltip's; no number depends on them.
struct PrecomputedRibbonAnalysis <: TidybayesAnalysis
    bands::Vector{Pair{Symbol,Symbol}}
    show_line::Bool
    detail_fields::Vector{Symbol}
    single_x_glyph::Bool
    intervals::RibbonIntervals
    probs::Union{Nothing,Vector{Float64}}
    point::Union{Nothing,Symbol}
end

# The recipe stores one summary row per bin. A bin has two edges, even
# when it is the only one, so it never needs a ribbon's single-x glyph.
struct PredictiveHistogramAnalysis <: TidybayesAnalysis
    bands::Vector{Pair{Symbol,Symbol}}
    probs::Vector{Float64}
end

struct PrecomputedIntervalAnalysis <: TidybayesAnalysis
    bands::Vector{Pair{Symbol,Symbol}}
    detail_fields::Vector{Symbol}
    orientation::Symbol
    probs::Union{Nothing,Vector{Float64}}
    point::Union{Nothing,Symbol}
    look::IntervalLook
end

# The point statistics a summary can show: what `point=` computes on raw draws,
# and what it names on a `bands=` figure.
const _POINT_STATISTICS = (:median, :mean)

function _point_statistic(point, name)
    p = Symbol(point)
    p in _POINT_STATISTICS || throw(ArgumentError(string(name, "(point=", repr(point),
        "): the point is :median or :mean")))
    p
end
_bands_point(::Nothing, name) = nothing
_bands_point(point, name) = _point_statistic(point, name)

# The statistic a `bands=` figure's words name, in the tooltip and the summary
# caption: the stated `point`, or else the median, as for raw draws. A column
# itself called `mean` is never called a median.
_bands_statistic(point, point_col) = something(point, string(point_col) == "mean" ? :mean : :median)

# `probs=` beside `bands=`: one central mass per band, widest first.
_bands_probs(::Nothing, bands, name) = nothing
function _bands_probs(probs, bands, name)
    p = Float64[Float64(x) for x in probs]
    length(p) == length(bands) || throw(ArgumentError(string(name, "(bands=…, probs=…): give one probability ",
        "per band, in the bands' order: ", length(bands), " bands, ", length(p), " probabilities")))
    all(x -> 0 < x < 1, p) || throw(ArgumentError(string(name, "(bands=…, probs=", p, "): each probability ",
        "is a band's central mass, between 0 and 1")))
    all(i -> p[i] > p[i+1], 1:length(p)-1) || throw(ArgumentError(string(name, "(bands=…, probs=", p, "): ",
        "the bands go widest first, so each probability must be smaller than the one before")))
    p
end

# The width a summary caption names for a central mass: `95%`. The runtime
# writes a raw-draws summary's widths the same way (`Math.round`).
_width_label(p::Real) = string(floor(Int, p * 100 + 0.5), "%")

# A predictive histogram names every band in its legend and tooltip. Keep
# fractional percentages distinct there and in its summary caption.
function _ppc_width_label(p)
    pct = round(100p; sigdigits=12)
    isinteger(pct) ? _width_label(p) : string(pct, "%")
end

struct DotIntervalAnalysis <: TidybayesAnalysis
    probs::Vector{Float64}
    n_dots::Int
    point::Symbol
    detail_fields::Vector{Symbol}
    orientation::Symbol
end

# Widest first. Each analysis copies these masses into its own vector.
const _DEFAULT_PROBS = [0.95, 0.5]

"""
    pointinterval(; probs=[0.95, 0.5], point=:median, orientation=:horizontal, continuous=false, linewidth=nothing)
    pointinterval(; bands=[:q025 => :q975, :q25 => :q75], probs=nothing, point=nothing, orientation=:horizontal,
                  continuous=false, linewidth=nothing)

Draw nested empirical intervals and a central point. With `probs`, summarize
raw values using quantiles in Julia, and `point` (`:median` or `:mean`) picks
the central point. With `bands`, read precomputed lower/upper column pairs,
widest first; the first positional mapping is the center column. Beside
`bands`, `probs` states each band's central mass (`[0.95, 0.5]`, one per band,
in the same order) and `point` what the center column holds, so the summary
caption and tooltip read "Mean (95% credible interval)" as for raw draws.
With `probs` alone the point is the median, or the mean when the center column
is itself called `mean`; state `point=:mean` for a mean under any other name.
Without `probs` the caption names the bound columns, and without either the
tooltip names the center column too.

The default horizontal orientation maps values to x and categories through
`y`. Vertical orientation requires positional mappings `(category, value)`.
Color groups at the same category are dodged automatically; `dodge_y` or
`dodge_x` selects the dodge field explicitly. `detail` preserves extra grouping
columns.

Categories are evenly spaced, also when they are numbers or dates.
`continuous=true` draws each interval at its number or date instead, on an
axis like a scatter's: it can be zoomed and take a log scale, and other layers over
the same column share it. Intervals of several colors at one position lie over
each other there, so `dodge_x` and `dodge_y` are refused.

`linewidth` sets the width of the interval lines in px: one number for all, or one
per interval, widest interval first (`linewidth=(1.5, 4)`).

A fixed `visual(; color=...)` colors interval rules; `color=:ink`
follows the page foreground. A fixed `visual(; markersize=...)` sizes the
central point, in px as on `visual(Scatter; markersize)`, so it can be drawn
smaller than short intervals. Other visual attributes are not applied.

Intervals describe the supplied distribution. They are credible intervals only
when that distribution consists of appropriate posterior draws.
"""
function pointinterval(; probs=nothing, point=nothing, bands=nothing,
                        detail=Symbol[], orientation::Symbol=:horizontal,
                        continuous::Bool=false, linewidth=nothing)
    look(n) = IntervalLook(continuous, _interval_linewidth(linewidth, n))
    if !isnothing(bands)
        parsed = Pair{Symbol,Symbol}[Symbol(first(b)) => Symbol(last(b)) for b in bands]
        return Layer(transformation=PrecomputedIntervalAnalysis(parsed, Symbol.(detail), orientation,
            _bands_probs(probs, parsed, "pointinterval"), _bands_point(point, "pointinterval"), look(length(parsed))))
    end
    masses = Float64.(something(probs, _DEFAULT_PROBS))
    Layer(transformation=PointIntervalAnalysis(masses,
        _point_statistic(something(point, :median), "pointinterval"), Symbol.(detail), orientation, look(length(masses))))
end

_interval_linewidth(::Nothing, n) = nothing
_interval_linewidth(width::Real, n) = _interval_linewidth(fill(width, n), n)
function _interval_linewidth(widths, n)
    w = Float64[x for x in widths]
    length(w) == n || throw(ArgumentError("pointinterval(linewidth=$(repr(widths))): give one number, or one per interval, " *
        "widest interval first: $n intervals, $(length(w)) widths"))
    all(x -> isfinite(x) && x > 0, w) || throw(ArgumentError("pointinterval(linewidth=$(repr(widths))): a width is a positive number of px"))
    w
end

"""
    gradient_interval(; probs=[0.95, 0.5], point=:median, orientation=:horizontal)

Draw nested quantile intervals with uniform stroke width and varying opacity,
plus a central point. Orientation, grouping, color, and dodge mappings, and a
fixed `visual(; color, markersize)`, follow `pointinterval`. Supply raw values;
`probs` specifies central interval masses.
"""
gradient_interval(; probs=_DEFAULT_PROBS, point=:median, detail=Symbol[], orientation::Symbol=:horizontal) =
    Layer(transformation=GradientIntervalAnalysis(Float64.(probs), _point_statistic(point, "gradient_interval"),
        Symbol.(detail), orientation))

"""
    lineribbon(; probs=[0.95, 0.5])
    lineribbon(; bands=[:q025 => :q975, :q25 => :q75], probs=nothing, point=nothing)

Summarize y at each x with a median line and nested quantile ribbons.
Use raw values with `probs` and a `group` mapping for draw identity, or
precomputed lower/upper column pairs with `bands`. The two positional mappings
are x and the value or median. Beside `bands`, `probs` and `point` (`:median`
or `:mean`) state what the columns hold, as for `pointinterval(bands=…)`; a
lineribbon of raw draws always draws the median and takes no `point`. `detail` preserves grouping columns. A color mapping identifies
separate series; fixed `visual(; color=...)` colors a series without grouping.

A group with a single x position has no line or band to draw.
`single_x_glyph=true` draws it as an interval glyph, also when a page sends
such rows to a `bands` table it fills (`AoV.updateData`).
Over at most 12 numeric x values (a dose ladder), coloured or not, the figure
can also be drawn as point-intervals, and the `intervals` option picks the
drawing it starts in. Use `ribbon_view` to inspect that choice before rendering.
"""
function lineribbon(; probs=nothing, bands=nothing, point=nothing, detail=Symbol[], single_x_glyph=true,
                    intervals=:auto)
    _ribbon_layer("lineribbon", true; probs, bands, point, detail, single_x_glyph, intervals)
end

function _ribbon_layer(name, show_line; probs, bands, point, detail, single_x_glyph, intervals)
    iv = _ribbon_intervals(intervals)
    if !isnothing(bands)
        parsed = Pair{Symbol,Symbol}[Symbol(first(b)) => Symbol(last(b)) for b in bands]
        return Layer(transformation=PrecomputedRibbonAnalysis(parsed, show_line, Symbol.(detail), single_x_glyph, iv,
            _bands_probs(probs, parsed, name), _bands_point(point, name)))
    end
    isnothing(point) || throw(ArgumentError(string(name, "(point=", repr(point), "): `point` states what a ",
        "`bands=` ribbon's centre column holds; a ", name, " of raw draws always draws the median")))
    Layer(transformation=LineRibbonAnalysis(Float64.(something(probs, _DEFAULT_PROBS)), show_line,
        Symbol.(detail), single_x_glyph, iv))
end

"""
    ribbon(; probs=[0.95, 0.5])
    ribbon(; bands=[:q025 => :q975, :q25 => :q75], probs=nothing, point=nothing)

Draw nested quantile bands without the median line. Inputs, grouping, and
precomputed `bands` follow `lineribbon`. `single_x_glyph` controls the display
when a series has only one x coordinate.
"""
ribbon(; probs=nothing, bands=nothing, point=nothing, detail=Symbol[], single_x_glyph=true, intervals=:auto) =
    _ribbon_layer("ribbon", false; probs, bands, point, detail, single_x_glyph, intervals)

"""
    dotinterval(; probs=[0.95, 0.5], n_dots=50, point=:median, orientation=:horizontal)

Represent a distribution with quantile dots, nested intervals, and a point.
`n_dots` sets the quantile-dot count; `probs` chooses interval masses.
Orientation, grouping, and fixed colors follow `pointinterval`; a fixed
`markersize` is not applied. The dots are a distribution summary, not
individual source observations.
"""
dotinterval(; probs=_DEFAULT_PROBS, n_dots=50, point=:median, detail=Symbol[], orientation::Symbol=:horizontal) =
    Layer(transformation=DotIntervalAnalysis(Float64.(probs), n_dots, _point_statistic(point, "dotinterval"),
        Symbol.(detail), orientation))

# --- Geoshape / choropleth ---

# A map's area terms: each table row draws the area its key names, through the
# map's one projection. `geoshape` draws a GeoJSON polygon, `geobox` a
# longitude/latitude box. A figure holding one is a map (`layers_to_vl`).
abstract type MapAreaAnalysis end

struct GeoShapeAnalysis <: MapAreaAnalysis
    geometry::Any
    key::Any
    projection::Any
end

"""
    geoshape(geometry; key=nothing, projection=automatic)

Join mapped table values to GeoJSON geometry and draw geographic shapes.
`geometry` accepts a GeoJSON URL, a FeatureCollection dictionary, or a vector
of Feature dictionaries. `key` is a shared column/property name or a
`data_column => geo_property` pair; when omitted, the positional mapping
supplies the shared name. Unmatched rows and features are not drawn.
Use the `color` mapping for a numeric or categorical attribute and `projection`
for the geographic projection. All layers in a map share one projection;
the default is Mercator when no layer specifies another. Added point and line
layers map longitude and latitude in degrees. Regions larger than half the
globe are not supported.

This is a browser/Vega-Lite analysis. `vsave` can export it; the Makie `sdraw`
path does not implement it. Use `visual(; fill=nothing, stroke=:ink)` when
only a theme-aware boundary should be drawn.
"""
function geoshape(geometry; key=nothing, projection=automatic)
    _check_geoshape_geometry(geometry)
    _check_map_key(key, "geoshape", "geo_property")
    _check_projection(projection, "geoshape")
    Layer(transformation=GeoShapeAnalysis(geometry, key, projection))
end

_check_geoshape_geometry(g::AbstractString) =
    isempty(g) && throw(ArgumentError("geoshape: geometry URL must not be empty."))
function _check_geoshape_geometry(g::AbstractDict)
    (haskey(g, "features") || haskey(g, :features)) || throw(ArgumentError(
        "geoshape: a Dict geometry must be a GeoJSON FeatureCollection (no \"features\" key found)."))
end
function _check_geoshape_geometry(g::AbstractVector)
    isempty(g) && throw(ArgumentError("geoshape: geometry feature vector must not be empty."))
    all(f -> f isa AbstractDict, g) || throw(ArgumentError(
        "geoshape: a vector geometry must hold GeoJSON Feature Dicts."))
end
_check_geoshape_geometry(g) = throw(ArgumentError(
    "geoshape: geometry must be a GeoJSON URL string, a FeatureCollection Dict, or a vector of Feature Dicts; got $(typeof(g))."))

_check_map_key(::Nothing, _, _) = nothing
_check_map_key(::Union{Symbol,AbstractString}, _, _) = nothing
_check_map_key(k::Pair, term, side) =
    (first(k) isa Union{Symbol,AbstractString} && last(k) isa Union{Symbol,AbstractString}) ||
    throw(ArgumentError("$term: a pair `key` must be `data_column => $side` with symbol/string sides."))
_check_map_key(k, term, side) = throw(ArgumentError(
    "$term: `key` must be a column name, a `data_column => $side` pair, or omitted; got $(typeof(k))."))

_check_projection(::Union{Nothing,Automatic}, _) = nothing
_check_projection(::Union{Symbol,AbstractString,AbstractDict,NamedTuple}, _) = nothing
_check_projection(p, term) = throw(ArgumentError(
    "$term: `projection` must be a projection type name, a Dict/NamedTuple of Vega-Lite projection properties, or `nothing`; got $(typeof(p))."))

struct GeoBoxAnalysis <: MapAreaAnalysis
    boxes::Any
    key::Any
    projection::Any
end

# The box table's edge columns, in degrees, in the order Vega-Lite's
# `longitude`, `latitude`, `longitude2` and `latitude2` take them.
const _GEOBOX_EDGES = ("west", "south", "east", "north")

"""
    geobox(boxes; key=nothing, projection=automatic)

Draw each table row as the longitude/latitude box its key names, a map's grid
cell. `boxes` is a table with the key column and one box per key in the
columns `west`, `south`, `east` and `north` (degrees): any Tables.jl table,
`by_url(table, url)` for a table the browser loads from an address, or the
URL of such a table as JSON rows (`rows_json(table)`). `key` is the column
both tables share, or a `data_column => box_column` pair; when omitted, the
positional mapping supplies it. Rows whose key has no box, and boxes no row
names, are not drawn.

It takes what `geoshape` takes: `color` and `strokecolor` mappings, `col`,
`row` and `layout` facets, fixed `visual(...)` attributes, `projection`, and
other layers on the map. Each box is drawn as one rectangle between its
projected south-west and north-east corners, which is exact for projections
that keep longitude and latitude lines straight and at right angles, such as
the default Mercator. Through a projection that bends them, such as
`:albers`, the rectangle between those two corners only approximates the box;
draw such cells as polygons with `geoshape`.

This is a browser/Vega-Lite analysis. `vsave` can export it; the Makie `sdraw`
path does not implement it.
"""
function geobox(boxes; key=nothing, projection=automatic)
    _check_geobox_boxes(boxes)
    _check_map_key(key, "geobox", "box_column")
    _check_projection(projection, "geobox")
    Layer(transformation=GeoBoxAnalysis(boxes, key, projection))
end

_check_geobox_boxes(b::AbstractString) =
    isempty(b) && throw(ArgumentError("geobox: the box table's URL must not be empty."))
function _check_geobox_boxes(b)
    _is_geojson_source(b) && throw(ArgumentError(
        "geobox: `boxes` is GeoJSON; draw GeoJSON polygons with `geoshape`, or give `geobox` a table of `west`, `south`, `east` and `north` columns."))
    Tables.istable(b) || throw(ArgumentError(
        "geobox: `boxes` must be a table (with the key and `west`, `south`, `east`, `north` columns), `by_url(table, url)`, or the URL of such a table as JSON rows; got $(typeof(b))."))
    nothing
end
_is_geojson_source(b::AbstractDict) = haskey(b, "features") || haskey(b, :features)
_is_geojson_source(b::AbstractVector) = !isempty(b) && all(f -> f isa AbstractDict && get(f, "type", nothing) == "Feature", b)
_is_geojson_source(_) = false

# Direct hit on `T` — dispatches over the value's type rather than `isa`.
_find_part(::Type, _) = nothing
_find_part(::Type{T}, t::T) where {T} = t

# Recurse through ComposedFunction halves looking for a `T`. Non-ComposedFunction
# values fall to the `Any` fallback and return nothing.
_walk_chain(args...) = nothing
function _walk_chain(::Type{T}, f::ComposedFunction) where {T}
    for part in (f.outer, f.inner)
        r = _find_part(T, part)
        isnothing(r) || return r
        r = _walk_chain(T, part)
        isnothing(r) || return r
    end
    nothing
end

# Resolve an analysis's interval into a Bool-friendly Maybe value: returns the
# interval if one is concretely set (e.g. `(0.025, 0.975)`), `nothing` if the
# interval is missing, `Automatic`, or the analysis itself is `nothing`.
# Replaces the old `_is_automatic` Bool predicate; callers compose via
# `isnothing(_resolved_band_interval(analysis))` instead of negating a Bool.
_resolved_band_interval(::Nothing) = nothing
_resolved_band_interval(analysis) = _resolved_interval_value(analysis.interval)
_resolved_interval_value(::Nothing) = nothing
_resolved_interval_value(::Automatic) = nothing
_resolved_interval_value(x) = x

# One style per interval band, widest first. A gradient ramps the opacity of
# wide rules; the others ramp the rules' stroke width.
_interval_styles(::GradientIntervalAnalysis, n) =
    [(; opacity, stroke_width=14) for opacity in _band_ramp(0.2, 0.7, n)]
_interval_styles(a::Union{PointIntervalAnalysis,PrecomputedIntervalAnalysis}, n) = isnothing(a.look.linewidth) ?
    invoke(_interval_styles, Tuple{Any,Any}, a, n) : [(; opacity=nothing, stroke_width) for stroke_width in a.look.linewidth]
_interval_styles(a, n) =
    [(; opacity=nothing, stroke_width) for stroke_width in _band_ramp(1.5, _widest_stroke(a), n)]
_widest_stroke(_) = 8.0
_widest_stroke(::DotIntervalAnalysis) = 5.0
# `range` refuses one step between two ends; a lone band takes the narrowest's
# look unless its analysis gives it another (`lone`).
_band_ramp(lo, hi, n; lone=hi) = n == 1 ? [lone] : range(lo, hi; length=n)

_apply_opacity!(_enc, ::Nothing) = nothing
_apply_opacity!(enc, op) = (enc["opacity"] = Dict{String,Any}("value" => op); nothing)

"""Extract a transformation of type `T` from a layer's transformation chain."""
function extract_transformation(layer::Layer, T::Type)
    t = layer.transformation
    t === identity && return nothing
    r = _find_part(T, t)
    isnothing(r) || return r
    _walk_chain(T, t)
end

"""
    _vl_prob_field(prefix, prob) -> String

Generate a Vega-Lite safe field name for a probability level.
Dots in VL field names are interpreted as nested property access,
so `0.95` becomes `0_95`: e.g. `_vl_prob_field("lo", 0.95)` → `"lo_0_95_"`.
"""
_vl_prob_field(prefix, prob) = "$(prefix)_$(replace(string(prob), "." => "_"))_"

# --- Facet helpers for TidybayesAnalysis ---

"""
Extract `:col`/`:row`/`:layout` from a layer's named mappings, returning a VL facet dict
and the list of facet field names.

`:col`/`:row` lower to the 2-D grid form of the facet operator (`facet: {column, row}`).
`:layout` is AoG's *single-dimension wrap* facet and lowers to the wrap form
(`facet: {field, type}`) — the only form Vega-Lite's `columns: N` actually wraps; on the
`column`/`row` grid channels a sibling `columns` is ignored. When `:layout` is combined
with `:col`/`:row` (VL cannot mix the two operator forms) it takes the free grid channel,
`column` first then `row`.

An explicit `sorter`/`renamer` order on a facet selector is carried into the facet
channel's `sort`, just as it is on plain-mark channels; analyses rebuild their facet
encodings, so this thread must be explicit.

The returned `facet_fields` are the analysis grouping key: without the layout field in
here, preaggregation (`compute_ribbon_summary` / `compute_interval_summary`) pools across
panels and drops the column entirely.
"""
function _extract_facet_info(layer)
    facet = Dict{String,Any}()
    facet_fields = String[]
    for (key, channel) in ((:col, "column"), (:row, "row"))
        m = _mapped(layer, key)
        isnothing(m.field) && continue
        facet[channel] = _nominal_enc(m)
        push!(facet_fields, m.field)
    end
    layout = _mapped(layer, :layout)
    isnothing(layout.field) && return facet, facet_fields
    if isempty(facet)
        merge!(facet, _nominal_enc(layout))     # wrap form: facet: {field, type}
    elseif !haskey(facet, "column")
        facet["column"] = _nominal_enc(layout)
    elseif !haskey(facet, "row")
        facet["row"] = _nominal_enc(layout)
    else
        @warn "AlgebraOfVega: `layout=$(layout.field)` ignored — `col=` and `row=` already occupy both facet dimensions." maxlog=1
        return facet, facet_fields
    end
    push!(facet_fields, layout.field)
    facet, facet_fields
end

# Vega-Lite's facet splits only the data a layer inherits: a layer's own `data`
# is drawn whole in every panel, and with no outer data the facet draws no
# panel at all. So a faceted figure merges its layers' inline tables into one
# outer dataset (`layers_to_vl`, and `dotinterval()`'s dots beside its
# summary): each table's rows are tagged once, by identity, with a `__src`
# naming the table, and every layer that drew it gets a filter on that tag.
# The runtime, `plot_summary_table` and `to_node` read the same tag.
# `_facet_source!` returns the tag of `vals`, appending its rows to `merged`
# the first time it sees them.
function _facet_source!(merged::AbstractVector, seen::AbstractDict{UInt,String}, vals)
    oid = objectid(vals)
    tag = get(seen, oid, nothing)
    isnothing(tag) || return tag
    tag = "_s$(length(seen) + 1)"
    seen[oid] = tag
    for row in vals
        row["__src"] = tag
    end
    append!(merged, vals)
    tag
end
# The tag's filter goes in front of the layer's own transforms.
function _facet_source_filter!(layer::AbstractDict, tag)
    transforms = get(layer, "transform", Dict{String,Any}[])
    pushfirst!(transforms, Dict{String,Any}("filter" => "datum.__src === '$(tag)'"))
    layer["transform"] = transforms
    layer
end

"""Wrap a VL spec with a `facet` operator, moving layer/mark/encoding into inner `spec`. Data stays at outer level."""
function _wrap_with_facet!(spec, facet)
    isempty(facet) && return spec
    inner = Dict{String,Any}()
    for k in keys(spec)
        k == "\$schema" && continue
        k == "data" && continue  # data stays at outer level for VL facet
        inner[k] = spec[k]
    end
    for k in keys(inner)
        delete!(spec, k)
    end
    spec["facet"] = facet
    spec["spec"] = inner
    spec
end

# An analysis' finished spec: its layers over the rows they draw, faceted.
function _analysis_spec(data, layers, facet; is_sublayer)
    spec = Dict{String,Any}("data" => data, "layer" => layers)
    is_sublayer || (spec["\$schema"] = VL_SCHEMA)
    _wrap_with_facet!(spec, facet)
end

"""Add tooltip encoding to each sublayer in `layers`, built from the given fields."""
# `estimate = (point, lo, hi)` also gives each layer that takes the tooltip the
# calculated `median (lo–hi)` text its estimate row shows (`_push_estimate!`).
function _add_analysis_tooltips!(layers::Vector{Dict{String,Any}}, tooltip_fields::Vector{Dict{String,Any}};
        estimate=nothing)
    isempty(tooltip_fields) && return
    for sl in layers
        enc = get(sl, "encoding", nothing)
        isnothing(enc) && continue
        haskey(enc, "tooltip") && continue
        enc["tooltip"] = copy(tooltip_fields)
        isnothing(estimate) || _push_estimate!(sl, estimate...)
    end
end

# --- Grouping helper + summary computation ---

# Single-pass O(n) grouping by key columns → `key => row indices` pairs, in the
# order the rows bring each key. Never in `Dict` order (§R8): a summary's rows
# are the order a `presorted` selector draws (`"sort": null`), and hash order
# differs between Julia versions.
# Function barrier: `_group_indices_impl` sees a concrete `Tuple` of columns,
# so the key `map` and dict ops specialize on actual eltypes instead of `Any`.
#
# With NO key columns the whole table is ONE group keyed by `()`. Returning no
# group here instead silently drops every row: the interval summaries then
# produce zero rows and the spec serializes as `data.values: []`, so an
# ungrouped `pointinterval()` renders a blank plot with no error anywhere.
function _group_indices(columns::Vector{<:AbstractVector}, nrows::Int; group_hint=min(nrows, 1 << 16))
    isempty(columns) && return Pair{Tuple{}, Vector{Int}}[() => collect(1:nrows)]
    _group_indices_impl(Tuple(columns), group_hint)
end

function _group_indices_impl(tcols::Tuple, group_hint)
    n = length(first(tcols))
    K = Tuple{map(eltype, tcols)...}
    groups = Dict{K, Vector{Int}}()
    ordered = Pair{K, Vector{Int}}[]
    n == 0 && return ordered
    sizehint!(groups, group_hint)
    # Cache the last seen (key, vector) so contiguous runs of identical keys
    # (common in time-series / draw-indexed data) skip the dict lookup entirely.
    @inbounds begin
        last_key = map(c -> c[1], tcols)
        last_vec = Int[1]
        groups[last_key] = last_vec
        push!(ordered, last_key => last_vec)
        for i in 2:n
            key = map(c -> c[i], tcols)
            # As the `Dict` compares them: `==` is `missing` for a missing key.
            if isequal(key, last_key)
                push!(last_vec, i)
            else
                vec = get(groups, key, nothing)
                if vec === nothing
                    vec = Int[]
                    groups[key] = vec
                    push!(ordered, key => vec)
                end
                push!(vec, i)
                last_key = key
                last_vec = vec
            end
        end
    end
    ordered
end

function _key_columns(table; fields::Vector{String})
    cols = AbstractVector[]
    for f in fields
        push!(cols, Tables.getcolumn(table, Symbol(f)))
    end
    cols
end

# The rows of a computed summary (`compute_interval_summary`,
# `compute_ribbon_summary`, `compute_density_summary`, the quantile dots and the
# `linear()`/`smooth()` bands) are `_Row`s written in a reader's column order:
# the keys as mapped (position, colour, facets, details), then the estimate,
# then each interval's lower and upper bound. ⬇ CSV and "Show data" list a dataset's
# columns in its rows' order (`AoV._rowColumns`), and a `Dict` row's order is
# its hash order, which changes with the set of columns and between Julia
# versions (§R8 of the primer).
_key_row(fields, key) = _Row(f => k for (f, k) in zip(fields, key))

function compute_interval_summary(table, x_field::String, group_field::Union{String,Nothing}, probs::Vector{Float64}, point::Symbol; color_field::Union{String,Nothing}=nothing, facet_fields::Vector{String}=String[], detail_fields::Vector{String}=String[])
    vals = Tables.getcolumn(table, Symbol(x_field))
    key_fields = String[f for f in [group_field, color_field, facet_fields..., detail_fields...] if !isnothing(f)]
    idx_groups = _group_indices(_key_columns(table; fields=key_fields), length(vals))

    rows = _Row[]
    sizehint!(rows, length(idx_groups))
    for (key, idxs) in idx_groups
        v = sort!(vals[idxs])
        n = length(v)
        n == 0 && continue
        pt = point === :mean ? sum(v) / n : quantile(v, 0.5; sorted=true)
        row = _key_row(key_fields, key)
        row["__point__"] = pt
        for prob in probs
            lo = (1 - prob) / 2
            row[_vl_prob_field("lo", prob)] = quantile(v, lo; sorted=true)
            row[_vl_prob_field("hi", prob)] = quantile(v, 1 - lo; sorted=true)
        end
        push!(rows, row)
    end
    rows
end

# Both summaries sort a private buffer per group. Prepare field names and
# quantile levels once, outside that loop.
_ribbon_bands(probs) = [(_vl_prob_field("lo", p), _vl_prob_field("hi", p), (1 - p) / 2) for p in probs]

function _ribbon_quantiles!(row, sorted, bands, point)
    row[point] = quantile(sorted, 0.5; sorted=true)
    for (lo, hi, tail) in bands
        row[lo] = quantile(sorted, tail; sorted=true)
        row[hi] = quantile(sorted, 1 - tail; sorted=true)
    end
    row
end

function _ppc_counts(samples, edges)
    samples isa AbstractVector && all(x -> x isa Real && isfinite(x), samples) ||
        throw(ArgumentError("ppc_histogram expects a vector of finite real samples for each dataset"))
    counts = StatsBase.fit(StatsBase.Histogram, samples, edges; closed=:left).weights
    # StatsBase excludes the last edge of a left-closed histogram.
    counts[end] += count(==(last(edges)), samples)
    counts
end

function _predictive_histogram(observed, replicated, edges, bands)
    isempty(replicated) && throw(ArgumentError("ppc_histogram needs at least one replicated dataset"))
    obs = _ppc_counts(observed, edges)
    # Rows are bins, columns are datasets. No long table of repeated
    # coordinates or draw ids, and a zero contributes like every other count.
    counts = stack(draw -> _ppc_counts(draw, edges), replicated)
    rows = _Row[]
    for (i, values) in enumerate(eachrow(counts))
        row = _Row("left" => edges[i], "right" => edges[i+1], "observed" => obs[i])
        push!(rows, _ribbon_quantiles!(row, sort!(values), bands, "median"))
    end
    _rows_to_columntable(rows)
end

function compute_ribbon_summary(table, x_field::String, y_field::String, group_field::String, probs::Vector{Float64}; color_field::Union{String,Nothing}=nothing, facet_fields::Vector{String}=String[], detail_fields::Vector{String}=String[])
    xs = Tables.getcolumn(table, Symbol(x_field))
    ys = Tables.getcolumn(table, Symbol(y_field))
    key_fields = String[f for f in [x_field, color_field, facet_fields..., detail_fields...] if !isnothing(f)]
    kc = _key_columns(table; fields=key_fields)
    idx_groups = _group_indices(kc, length(xs))

    bands = _ribbon_bands(probs)
    row_size = 2 + (color_field === nothing ? 0 : 1) +
               length(facet_fields) + length(detail_fields) + 2 * length(probs)

    Y = eltype(ys)
    buf = Vector{Y}(undef, 0)

    rows = _Row[]
    sizehint!(rows, length(idx_groups))
    for (key, idxs) in idx_groups
        ng = length(idxs)
        ng == 0 && continue
        # Gather + sort into a reusable buffer (avoids allocating ys[idxs] per group).
        resize!(buf, ng)
        @inbounds for k in 1:ng
            buf[k] = ys[idxs[k]]
        end
        sort!(buf)

        row = _key_row(key_fields, key)
        sizehint!(row, row_size)
        push!(rows, _ribbon_quantiles!(row, buf, bands, "__median__"))
    end
    rows
end

"""
    _kde_bandwidth(sorted) -> Float64

Gaussian-KDE bandwidth by the normal reference rule, byte-for-byte the formula
vega-statistics' `bandwidthNRD` uses (`1.06 · min(σ, IQR/1.34) · n^(-1/5)`, with
σ the *sample* standard deviation and the quartiles interpolated R-7 style —
Julia's `std` and `quantile` defaults on both counts). Matching it is the whole
point: `compute_density_summary` replaces a Vega `density` transform for faceted
specs only, so an unfaceted and a faceted density of the same column must not
draw visibly different curves.

`sorted` must already be sorted (the quantiles are taken with `sorted=true`).
Returns a non-positive or non-finite value for a degenerate group — `n < 2`, or
every value identical — which callers must treat as "no KDE exists here".
"""
function _kde_bandwidth(sorted::AbstractVector{<:Real})
    n = length(sorted)
    n < 2 && return NaN
    iqr = quantile(sorted, 0.75; sorted=true) - quantile(sorted, 0.25; sorted=true)
    1.06 * min(std(sorted), iqr / 1.34) * n^(-0.2)
end

# A value a fit can use.
_is_known(v) = !ismissing(v) && isfinite(v)

"""
    compute_density_summary(table, x_field; group_fields=String[], npoints=200, bandwidth=nothing, limits=extrema)

Per-group Gaussian KDE evaluated on a **per-group** grid, emitted as plain rows
`{<each group field>, "val", "dens"}`, in that order — the `compute_ribbon_summary` pattern
applied to `density()`.

This exists because a Vega-Lite `density` transform computes ONE extent for the
whole dataset even when it carries a `groupby`. Measured (headless Vega, two
groups on `N(0,1)` and `N(1000,50)`): both panels' curves span the pooled
`[-2.62, 1136.16]`, so the tight group occupies a fraction of a percent of its
own panel, and `resolve.scale.x = independent` cannot fix it because the *data*
extent, not the scale, is what is shared. Computing the curves here gives each
group its own `[min, max]` and a full `npoints` grid inside it.

`npoints` is 200 to match both ends of the convention it replaces:
AlgebraOfGraphics' `DensityAnalysis` default and Vega's `maxsteps`. The extent is
the group's observed `[min, max]` — again the same convention as the transform's
default, just applied per group, so a KDE's tails stay truncated at the data
limits exactly as before. `limits` sets another one: `(lo, hi)`, or a function of a
group's sorted values that returns it. `bandwidth=nothing` is `_kde_bandwidth`. A
`missing`, `NaN` or infinite value is left out, as Vega does.

A degenerate group (a single row, or every value identical) has no bandwidth and
contributes no rows; its panel renders empty and a warning names how many groups
were dropped. Cost is `O(npoints × nrows)` exponentials in total — the Gaussian
sum is not truncated, so the curve matches vega-statistics to floating point.
"""
function compute_density_summary(table, x_field::String; group_fields::Vector{String}=String[], npoints::Int=200,
                                 bandwidth=nothing, limits=extrema)
    npoints >= 2 || throw(ArgumentError("compute_density_summary: npoints must be >= 2, got $npoints"))
    vals = Tables.getcolumn(table, Symbol(x_field))
    idx_groups = _group_indices(_key_columns(table; fields=group_fields), length(vals))

    rows = _Row[]
    sizehint!(rows, length(idx_groups) * npoints)
    buf = Float64[]
    degenerate = Any[]
    for (key, idxs) in idx_groups
        empty!(buf)
        for i in idxs
            _is_known(vals[i]) && push!(buf, vals[i])
        end
        n = length(buf)
        n == 0 && continue
        sort!(buf)
        lo, hi = limits isa Tuple ? limits : limits(buf)
        h = something(bandwidth, _kde_bandwidth(buf))
        if !isfinite(h) || h <= 0 || !(hi > lo)
            push!(degenerate, key)
            continue
        end
        inv_h = 1 / h
        scale = inv_h / (n * sqrt(2 * pi))
        step = (hi - lo) / (npoints - 1)
        for j in 0:(npoints - 1)
            # Pin the last sample to `hi` exactly — `lo + (npoints-1)*step` can
            # land a rounding step short, which shows up as a sliver of missing
            # area at the right edge of every panel.
            x = j == npoints - 1 ? hi : lo + j * step
            acc = 0.0
            @inbounds for k in 1:n
                z = (x - buf[k]) * inv_h
                acc += exp(-0.5 * z * z)
            end
            row = _key_row(group_fields, key)
            row["val"] = x
            row["dens"] = acc * scale
            push!(rows, row)
        end
    end
    if !isempty(degenerate)
        # No `maxlog` here on purpose: this is one summary line per CALL, not per
        # dropped group, and it is data-dependent — a `maxlog=1` would silence it
        # for every later plot in the same session (and make it untestable once
        # any earlier test had tripped it).
        @warn "AlgebraOfVega: density() dropped $(length(degenerate)) group(s) with no computable KDE (a single row, or every value identical) — those panels render empty. First: $(first(degenerate))"
    end
    rows
end
