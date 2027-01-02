# --- Vega-Lite constants and helpers ---

"""Vega-Lite v6 JSON schema URL, injected at top level of every spec."""
VL_SCHEMA = "https://vega.github.io/schema/vega-lite/v6.json"

"""
    _vl_json(x; kwargs...) -> String

AoV's single JSON writer for everything it hands to the browser. Every non-finite
float (`NaN`, `Inf`, `-Inf`) is written as `null`, which Vega-Lite reads as a
missing value — a line/area gap or a dropped point/rule — instead of the
`ArgumentError` JSON.jl ≥ 1 raises by default. `kwargs` pass through to `JSON.json`.
"""
_vl_json(x; kwargs...) = JSON.json(x; allownan=true, nan="null", inf="null", ninf="null", kwargs...)

"""Build a VL encoding channel dict. Filters out `nothing` values."""
function vl_enc(field; type=nothing, title=nothing, kwargs...)
    d = Dict{String,Any}("field" => string(field))
    !isnothing(type) && (d["type"] = type)
    !isnothing(title) && (d["title"] = title)
    for (k, v) in pairs(kwargs)
        !isnothing(v) && (d[string(k)] = v)
    end
    d
end

"""Build a VL mark dict. If no extra props, returns just the type string."""
function vl_mark(type; kwargs...)
    isempty(kwargs) && return type
    d = Dict{String,Any}("type" => type)
    for (k, v) in pairs(kwargs)
        d[string(k)] = v
    end
    d
end

# Type-narrowing helpers — return the value as the requested type or `nothing`.
# Used by Vega-Lite spec walkers that previously tested `x isa Dict` / `x isa AbstractString`.
_as_dict(d::Dict) = d
_as_dict(_) = nothing
# A row of `data.values`: any `AbstractDict`, as a given table's rows are
# `_Row`s (`data_to_vl`), not `Dict`s; `_as_dict` would skip them.
_as_row(r::AbstractDict) = r
_as_row(_) = nothing
_as_str(s::AbstractString) = s
_as_str(_) = nothing

# The views directly inside a Vega-Lite view: its layers, its concatenated views
# and the `spec` of a facet. Every walk over a figure steps through these, so
# data, config and AoV's own metadata, which can hold spec-shaped dictionaries
# too, are never taken for views.
function _child_views(node::AbstractDict, keys=("layer", "spec", "hconcat", "vconcat", "concat"))
    views = Any[]
    for key in keys
        inside = get(node, key, nothing)
        append!(views, Iterators.filter(v -> v isa AbstractDict, inside isa AbstractVector ? inside : (inside,)))
    end
    views
end

# The plots a view puts beside each other, each with the name Vega-Lite gives it
# inside the plot `plot` ("" for the figure itself): `concat_0`,
# `concat_1_concat_0`, … LOCKSTEP: `_plotsBeside` (vendor/aov-runtime.js).
_plots_beside(node::AbstractDict, plot) =
    [(view, string(isempty(plot) ? "" : plot * "_", "concat_", k - 1))
     for (k, view) in enumerate(_child_views(node, ("hconcat", "vconcat", "concat")))]

# `f(view)` for `node` and every view inside it, each before its own children.
_each_view(f, _) = nothing
function _each_view(f, node::AbstractDict)
    f(node)
    foreach(v -> _each_view(f, v), _child_views(node))
end
# Whether `test(view)` holds for `node` or a view inside it.
_any_view(test, _) = false
_any_view(test, node::AbstractDict) = test(node) || any(v -> _any_view(test, v), _child_views(node))

# Encoding-faceted? A single view faceted through its encoding — `encoding.row` /
# `encoding.column` (single-layer `row=`/`col=`) or the wrap channel
# `encoding.facet` (single-layer `layout=`) — has NO top-level `facet` operator
# and NO nested `spec`. `to_node` (fit_width sizing), `plot_size` and the
# auto-remap resolve scrubber must agree on this — a single source of truth so an
# encoding-faceted spec is never misclassified as a flat single view by one site
# but not the other.
function _has_encoding_facet(vl::Dict)
    enc = _as_dict(get(vl, "encoding", nothing))
    !isnothing(enc) && (haskey(enc, "row") || haskey(enc, "column") || haskey(enc, "facet"))
end

# Faceted? The facet operator (`facet` + nested `spec`) or an encoding-faceted single
# view. Only there does `resolve.scale.<axis> = "independent"` mean "per facet panel":
# beside a plain `layer` Vega-Lite gives every layer its own scale and axis instead.
# The AoG-drawable methods (`row`/`col`/`layout` mappings) are in src/sdraw.jl.
_is_faceted(vl::Dict) = haskey(vl, "facet") || !isnothing(_as_dict(get(vl, "spec", nothing))) ||
    _has_encoding_facet(vl)

# The wrap facet of a spec (`layout=`): the facet operator's single-field form
# (`facet: {field}`, analysis and multi-layer figures) or a single view's
# `encoding.facet` channel. Returns that field def, or `nothing` for any other spec
# (a `row`/`column` grid does not wrap).
_wrap_facet(_) = nothing
function _wrap_facet(vl::Dict)
    facet = _as_dict(get(vl, "facet", nothing))
    isnothing(facet) || return haskey(facet, "field") ? facet : nothing
    enc = _as_dict(get(vl, "encoding", nothing))
    f = isnothing(enc) ? nothing : _as_dict(get(enc, "facet", nothing))
    (!isnothing(f) && haskey(f, "field")) ? f : nothing
end

# The column count a wrap facet already carries: the spec's top-level `columns`, or
# the facet channel's own `columns`. Vega-Lite reads either; `nothing` when neither
# is set (Vega-Lite then lays every panel out in one row).
function _wrap_columns(vl::Dict, facet::Dict)
    n = _as_number(get(vl, "columns", nothing))
    isnothing(n) && (n = _as_number(get(facet, "columns", nothing)))
    isnothing(n) ? nothing : max(1, round(Int, n))
end

# How many distinct values `field` takes in the spec's inline `data.values`:
# the number of facet panels. 0 when the spec carries no inline rows.
function _facet_levels(vl::Dict, field)
    vals = _as_vec(get(something(_as_dict(get(vl, "data", nothing)), Dict()), "values", nothing))
    isnothing(vals) ? 0 : _size_field_cardinality(vals, field)
end

# A generated tooltip names each mapped column by the mapping's label, the
# name its axis, legend or facet header shows, so the tooltip agrees with the
# figure it sits on (`mapping(:east => "East (km)")` reads "East (km)", not
# "east"). An unlabelled column keeps its own name, and so does one labelled
# "": a header hidden with `row=:time => ""` would otherwise give a tooltip row
# with no name. Before this, every generated tooltip listed raw column names
# (snag `hover-a-cell-of-a723ea83`).
_is_tooltip_label(label, field) = label isa AbstractString && !isempty(label) && label != string(field)

"""A generated tooltip row for `field`, titled with `label` when that is a label (`_is_tooltip_label`)."""
function _tooltip_entry(field, type=nothing, label=nothing)
    entry = Dict{String,Any}("field" => field)
    isnothing(type) || (entry["type"] = type)
    if _is_tooltip_label(label, field)
        entry["title"] = label
    elseif _vl_field(field) != string(field)
        # The reader sees the table's column name, not its access-path syntax.
        entry["title"] = string(field)
    end
    entry
end

_vl_tooltip_entry!(args...) = nothing
function _vl_tooltip_entry!(tt, enc::Dict)
    haskey(enc, "field") || return
    # One row per column: `color=:g, strokecolor=:g` maps one column twice. The
    # row takes the label of whichever mapping gives one, so `color=:g => "Group",
    # dodge=:g` reads "Group" although the offset channel comes first.
    i = findfirst(t -> t["field"] == enc["field"], tt)
    if !isnothing(i)
        label = get(enc, "title", nothing)
        !haskey(tt[i], "title") && _is_tooltip_label(label, enc["field"]) && (tt[i]["title"] = label)
        return
    end
    push!(tt, _tooltip_entry(enc["field"], get(enc, "type", nothing), get(enc, "title", nothing)))
end

# Channels are listed in this order when present; anything else follows
# alphabetically. Generated tooltips and plot summaries sort by it rather than
# iterating an encoding `Dict`, whose order is its hash order and differs
# between Julia versions (1.10 lists `x` before `y`, 1.13 `y` before `x`).
const _CHANNEL_ORDER = ("x", "y", "x2", "y2", "longitude", "latitude",
    "longitude2", "latitude2", "xOffset", "yOffset",
    "theta", "theta2", "radius", "radius2", "color", "fill", "stroke",
    "opacity", "fillOpacity", "strokeOpacity", "strokeWidth", "strokeDash",
    "size", "shape", "angle", "detail", "order", "row", "column", "facet",
    "text", "tooltip", "href", "key", "url")

_channel_sort_key(ch) = let name = string(ch)
    (something(findfirst(==(name), _CHANNEL_ORDER), length(_CHANNEL_ORDER) + 1), name)
end

"""Collect tooltip fields from an encoding dict (all channels that have a "field" key), in channel order,
each column once and titled with its channel's label."""
function vl_tooltips(encoding)
    tt = Dict{String,Any}[]
    for ch in sort!(collect(keys(encoding)); by=_channel_sort_key)
        _vl_tooltip_entry!(tt, encoding[ch])
    end
    tt
end

# Vega-Lite keys the tooltip and accessible description by title. Distinguish
# equal titles before compilation or the first row hides all later ones.
# Encode the repeat number in binary, with a WORD JOINER for its leading bit
# and zeroes, and a ZERO WIDTH NON-JOINER for other ones. This keeps suffixes
# invisible and logarithmic in length even for a long list of equal titles.
# LOCKSTEP with _tooltipSuffixes, _tooltipKey and _plainTooltipTitle in aov-runtime.js.
_tooltip_suffix(n) = "\u2060" * replace(string(n; base=2)[2:end], '0' => '\u2060', '1' => '\u200c')

# The key Vega-Lite gives tooltip row `e`: its title (a multi-line one joined
# by ", "), else, untitled, its column's name. `nothing` where AoV cannot tell:
# a title that is no text, or the default title of an aggregate, bin or time
# unit, which Vega-Lite words itself.
function _tooltip_key(e)
    e isa AbstractDict || return nothing
    t = get(e, "title", nothing)
    t isa AbstractString && !isempty(t) && return String(t)
    t isa AbstractVector && return join((string(x) for x in t), ", ")
    # Untitled, as Vega-Lite reads `title || …`: absent, null, "" or false.
    (isnothing(t) || t === false || t == "") || return nothing
    f = get(e, "field", nothing)
    f isa AbstractString || return nothing
    any(k -> get(e, k, nothing) ∉ (nothing, false, ""), ("aggregate", "bin", "timeUnit")) && return nothing
    String(f)
end

# Row `e` (left as it is) shown under its key followed by `mark`.
function _with_tooltip_mark(e::AbstractDict, mark)
    out = Dict{String,Any}(string(k) => v for (k, v) in e)
    t = get(out, "title", nothing)
    if t isa AbstractVector && !isempty(t)
        t = collect(Any, t)
        t[end] = string(t[end]) * mark
        out["title"] = t
    else
        out["title"] = _tooltip_key(e) * mark
    end
    out
end

"""Tooltip rows with distinct keys for repeated titles:
`tt` itself when no title repeats, else a new list with new rows where they changed."""
function _distinct_tooltip_titles(tt::AbstractVector)
    ks = map(_tooltip_key, tt)
    # Reserve even later keys. A caller may already have used a suffix.
    counts = Dict{String,Int}(k => 0 for k in ks if !isnothing(k))
    length(counts) == length(tt) && return tt
    out = nothing
    for (i, k) in enumerate(ks)
        isnothing(k) && continue
        n = counts[k]
        if n > 0
            mark = _tooltip_suffix(n)
            while haskey(counts, k * mark)
                n += 1
                mark = _tooltip_suffix(n)
            end
            isnothing(out) && (out = collect(Any, tt))
            out[i] = _with_tooltip_mark(tt[i], mark)
            counts[k * mark] = 1
        end
        counts[k] = n + 1
    end
    something(out, tt)
end

# --- Vega-specific types ---

struct Config
    properties::Dict{Symbol, Any}
end

"""
    config(; kwargs...)

Attach Vega-Lite configuration to a drawable with `spec * config(...)`.
Use `width`, `height`, and `title` for the figure; `axis=(; ...)` for
AlgebraOfGraphics' axis attributes (`limits`, `aspect`, and the tick labels'
rotation `xticklabelrotation`/`yticklabelrotation`, in radians as in Makie); and
`scales=scales(...)` for scale configuration using AlgebraOfGraphics names. The same `scales(...)` object can be the second argument to `vdraw` or
`to_vegalite`.

`params`, `transform`, and other Vega-Lite properties provide an escape hatch.
With `vdraw`, `share_params=(; scope="review", names=[:viewMode], links=["B.html"])`
carries the listed dropdown or radio values on links to those pages. The
destination opts in with the same scope and names and its own outgoing links.
`links` may also name the open page: a link to a place in it, such as `#notes`,
still moves within the page.
`description` is the plot's accessible name in the browser, which a screen
reader announces; a captioned figure (`with_plot_caption`) gives its plot one
from the caption unless the spec sets it. `select` adds filter controls (`select=:field`), or follows a link group's click
selection (`select=(; field, group, initial)`); `frame` selects an animation
coordinate; `link` connects hover identity across figures (`on=:click` also
selects on click); `readout` turns the box that lists every series' value at the
pointer's x off (`false`) or on (`true`), or says how it reads
(`readout=(; hold=true, stops=[10, 60, 300], focus=60, note=:count)`): `hold` lists
the value a step line keeps between its rows, `stops` are the x values the arrow
keys stop at, `focus` is the x it opens at when the keyboard reaches the plot, and
`note` is a column whose text follows a series' value; `legend_zoom=true` makes a colour
legend selection also zoom each panel's axes to the selected entries' marks.
`intervals=false` leaves out the "Show intervals" switch of a figure whose
intervals are part of its message; they stay drawn ([`intervals_switch`](@ref)).
`max_sigdigits=4` limits an estimate and its interval to that many significant
digits (1 to 15) in the tooltip, the readout and the summary, as it does for
HTMXObjects' `format_interval`. Without it, only an interval narrower than 1/100,000
of its largest number is limited, to four digits, `1.000 (1.000–1.000)`; a higher
number shows more of such a width. An estimate without an interval is not limited.
`data_export=false` keeps a layer's rows out of a captioned figure's ⬇ CSV and
"Show data" (context such as a reference line): `data(ref) * mapping(:y) *
visual(HLines) * config(data_export=false) + spec`.
Per-layer configuration stays with its
layer. Configuration applied to a combined figure applies to the combined result.

Use a configured drawable with `vdraw` for a browser or `sdraw` for Makie.
Browser-only settings need not have a static-rendering equivalent.
"""
function config(; kwargs...)
    props = Dict{Symbol,Any}(pairs(kwargs)...)
    for key in _VL_OBJECT_PROPS
        haskey(props, key) && (props[key] = _lower_vl_object(key, props[key]))
    end
    haskey(props, :transform) && (props[:transform] = _transform_list(props[:transform]))
    haskey(props, :frame) && (props[:frame] = _frame_options(props[:frame]))
    haskey(props, :link) && (props[:link] = _link_options(props[:link]))
    haskey(props, :share_params) && (props[:share_params] = _share_params_options(props[:share_params]))
    haskey(props, :select) && (props[:select] = _select_option(props[:select]))
    haskey(props, :readout) && (props[:readout] = _readout_option(props[:readout]))
    haskey(props, :intervals) && (props[:intervals] = _intervals_option(props[:intervals]))
    haskey(props, :legend_zoom) && (props[:legend_zoom] = _legend_zoom_option(props[:legend_zoom]))
    haskey(props, :max_sigdigits) && (props[:max_sigdigits] = _max_sigdigits_option(props[:max_sigdigits]))
    haskey(props, :data_export) && (props[:data_export] = _data_export_option(props[:data_export]))
    Config(props)
end

function _check_config_keys(nt, context, allowed)
    unknown = [k for k in keys(nt) if k ∉ allowed]
    isempty(unknown) || throw(ArgumentError(
        "$context: unknown option$(length(unknown) > 1 ? "s" : "") $(join(repr.(unknown), ", ")); the options are $(join(allowed, ", "))."))
end

# `config(max_sigdigits=N)`: the most significant digits of an interval's numbers in
# every text AoV writes of them. LOCKSTEP: `_estimate_limit_expr`
# (src/analysis_to_vl.jl), `_digit_limit` (src/number_text.jl) and `_digitLimit` in
# vendor/aov-runtime.js.
_max_sigdigits_option(n::Integer) = !(n isa Bool) && 1 <= n <= 15 ? Int(n) : _refuse_max_sigdigits(n)
_max_sigdigits_option(x) = _refuse_max_sigdigits(x)
_refuse_max_sigdigits(x) = throw(ArgumentError(
    "config(max_sigdigits=…) is the most significant digits of an estimate and its interval, a whole number from 1 to 15; got $(repr(x))."))
_spec_max_sigdigits(spec) = _spec_get(_spec_get(spec, "_aov"), "maxSigdigits")

# `config(data_export=false)` keeps a layer's rows out of its figure's ⬇ CSV and
# "Show data": context such as a reference line, which the automatic rule would
# count because it maps a column onto a position (`_apply_layer_options!`).
_data_export_option(x::Bool) = x
_data_export_option(x) = throw(ArgumentError(
    "AlgebraOfVega: `config(data_export=…)` takes `true` or `false`, got $(repr(x)); " *
    "`data_export=false` keeps a layer's rows out of ⬇ CSV and \"Show data\"."))

# `config(transform=…)` lowered to an owned list. Vega-Lite takes only a list, and
# every transform AoV adds later (a dropdown's filter) extends this one in place.
_transform_list(::Nothing) = Any[]
_transform_list(t::AbstractVector) = _owned_copy(t)
_transform_list(t::Union{AbstractDict,NamedTuple}) = Any[_owned_copy(t)]
_transform_list(t) = throw(ArgumentError(
    "AlgebraOfVega: `config(transform=…)` takes a list of Vega-Lite transforms, got $(typeof(t))."))

# The config properties AoV deep-merges into the Vega-Lite object it generated.
# Each is lowered once, here, to an owned `Dict{String,Any}`, so the `*`/`+`
# config merges, summand scoping, `to_vegalite` and `sdraw` all see one shape
# whether the caller wrote a Dict or a NamedTuple. Anything else would replace
# the generated object wholesale, so it fails here instead.
const _VL_OBJECT_PROPS = (:encoding, :config)
_lower_vl_object(_, obj::Union{AbstractDict,NamedTuple}) = _owned_copy(obj)
_lower_vl_object(key, obj) = throw(ArgumentError(
    "AlgebraOfVega: `config($key=…)` takes a Dict or NamedTuple of Vega-Lite properties, got $(typeof(obj))."))

struct VegaSpec
    drawable::Any  # AoG Layer, Layers, or AbstractAlgebraic
    config::Union{Config, Nothing}
    # Per-layer `config(encoding=…)` overrides that summands carried into a `+`
    # sum, aligned with the drawable's layers (`nothing` = no override for that
    # layer). Empty when no summand carried one. See `_summand_parts`.
    layer_encodings::Vector{Any}
    # Per-layer `config(transform=…)` lists, aligned the same way. See `_summand_parts`.
    layer_transforms::Vector{Any}
    # Per-layer options a summand's config gives only its own layers
    # (`_LAYER_OPTIONS`, such as `data_export`), aligned the same way: `nothing`
    # or a `Dict{Symbol,Any}` per layer. See `_summand_parts`.
    layer_options::Vector{Any}
end
VegaSpec(drawable, config) = VegaSpec(drawable, config, Any[], Any[], Any[])

_spec_drawable(s::VegaSpec) = s.drawable
_spec_drawable(s) = s
_spec_layer_encodings(s::VegaSpec) = s.layer_encodings
_spec_layer_encodings(_) = Any[]
_spec_layer_transforms(s::VegaSpec) = s.layer_transforms
_spec_layer_transforms(_) = Any[]
_spec_layer_options(s::VegaSpec) = s.layer_options
_spec_layer_options(_) = Any[]

"""
    vlspec(drawable; kwargs...)

Wrap an AoG drawable in a `VegaSpec` with optional config properties.
Equivalent to `drawable * config(; kwargs...)`.
"""
vlspec(drawable; kwargs...) = VegaSpec(drawable, isempty(kwargs) ? nothing : config(; kwargs...))

# A copy of a caller's override that AoV owns and may extend in place: every
# nested dict or NamedTuple becomes a fresh `Dict{String,Any}`, every vector a
# fresh `Vector{Any}`, and every Symbol the string JSON writes for it. A
# concretely typed caller dict (`Dict("type" => "log")` is a `Dict{String,String}`)
# could not take the `zero=false` a later pass adds, and the caller's own values
# are never aliased.
_owned_copy(d::Union{AbstractDict,NamedTuple}) =
    Dict{String,Any}(string(k) => _owned_copy(v) for (k, v) in pairs(d))
_owned_copy(v::AbstractVector) = Any[_owned_copy(x) for x in v]
_owned_copy(s::Symbol) = string(s)
_owned_copy(x) = deepcopy(x)

# Merge two Vega-Lite object overrides (`encoding`, raw `config`) into a fresh,
# owned one: key by key, the later (`b`) wins on conflict, nested dicts merge key
# by key (as `_merge_encoding_config!` merges an override into a generated encoding).
_merge_vl_objects(::Nothing, b::Dict) = _owned_copy(b)
_merge_vl_objects(a::Dict, b::Dict) = _deep_merge_dict!(_owned_copy(a), _owned_copy(b))

# The config properties that hold an object, which successive config terms MERGE
# rather than the later replacing the earlier wholesale: the Vega-Lite objects
# (recursively), the AoG `draw(; facet, axis)` keyword NamedTuples (key by key) and
# the AoG `scales(...)` (scale by scale, then key by key). The later term wins on a
# conflicting key. Every other property (`width`, `title`, `params`, `transform`,
# raw Vega-Lite keys, …) takes the later term's value on one view; a `+` moves a
# summand's `transform` onto its own layers first (`_summand_parts`).
const _MERGED_CONFIG_PROPS = (_VL_OBJECT_PROPS..., :facet, :axis, :scales)
_merge_config_value(_, b) = b  # not two objects of one kind: the later term wins
_merge_config_value(a::Dict, b::Dict) = _merge_vl_objects(a, b)
_merge_config_value(a::NamedTuple, b::NamedTuple) = merge(a, b)
function _merge_config_value(a::Scales, b::Scales)
    scale_props(s, id) = haskey(s.dict, id) ? NamedTuple(pairs(s.dict[id])) : (;)
    ids = unique!(Symbol[keys(a.dict)..., keys(b.dict)...])
    AlgebraOfVega.scales(; (id => merge(scale_props(a, id), scale_props(b, id)) for id in ids)...)
end

# Merge two configs, later-wins on key conflict. Shared by `*` and `+` so config
# accumulates the same way under both. Object-valued properties merge instead of
# replacing each other: `spec * config(encoding=Dict(:tooltip => …)) *
# config(encoding=Dict("y" => Dict("sort" => …)))` keeps the tooltip, and
# `spec * config(config=Dict("legend" => …)) * config(config=Dict("locale" => …))`
# keeps the legend settings.
function _merge_configs(a::Union{Config,Nothing}, b::Union{Config,Nothing})
    isnothing(a) && return b
    isnothing(b) && return a
    props = merge(a.properties, b.properties)
    for k in _MERGED_CONFIG_PROPS
        haskey(a.properties, k) && haskey(b.properties, k) &&
            (props[k] = _merge_config_value(a.properties[k], b.properties[k]))
    end
    Config(props)
end

# Composition: AoG drawable * Config → VegaSpec
Base.:*(a::AbstractAlgebraic, c::Config) = VegaSpec(a, c)
Base.:*(c::Config, a::AbstractAlgebraic) = VegaSpec(a, c)
# A second `* config(...)` MERGES into the config already on the spec rather than
# replacing it — an app helper appending e.g. `config(width=…, height=…)` after a
# caller's `config(facet=…, title=…)` used to silently drop every earlier prop,
# with no warning and no error (the deprecation warning for `independent_scales`
# didn't fire either, because the clobbered props never reached `to_vegalite`).
# Later-wins, matching `+`/`merge`. Left operand comes first in the expression,
# so the right one takes precedence.
Base.:*(v::VegaSpec, c::Config) = VegaSpec(v.drawable, _merge_configs(v.config, c), v.layer_encodings,
    v.layer_transforms, v.layer_options)
Base.:*(c::Config, v::VegaSpec) = VegaSpec(v.drawable, _merge_configs(c, v.config), v.layer_encodings,
    v.layer_transforms, v.layer_options)
# Two configs compose into the one config `spec * a * b` applies, so
# `spec * (a * b) == spec * a * b`: an app extends a shared config with its own
# settings once (`const GERMAN = SHARED * config(config=…)`) and uses the result
# wherever it used the shared one, instead of copying it or changing every call site.
Base.:*(a::Config, b::Config) = _merge_configs(a, b)

# Facet channels configure the one facet operator every layer shares, so a
# summand's override of them stays spec-level.
const _FACET_ENCODING_CHANNELS = ("row", "column", "facet")
_summand_scoped_channel(ch::AbstractString) = !(ch in _FACET_ENCODING_CHANNELS)

_n_layers(::Layer) = 1
_n_layers(l::Layers) = length(l.layers)

_layer_encodings(v::VegaSpec) = isempty(v.layer_encodings) ?
    Any[nothing for _ in 1:_n_layers(v.drawable)] : copy(v.layer_encodings)
_layer_encodings(a) = Any[nothing for _ in 1:_n_layers(a)]
_layer_transforms(v::VegaSpec) = isempty(v.layer_transforms) ?
    Any[nothing for _ in 1:_n_layers(v.drawable)] : copy(v.layer_transforms)
_layer_transforms(a) = Any[nothing for _ in 1:_n_layers(a)]
_layer_options(v::VegaSpec) = isempty(v.layer_options) ?
    Any[nothing for _ in 1:_n_layers(v.drawable)] : copy(v.layer_options)
_layer_options(a) = Any[nothing for _ in 1:_n_layers(a)]

# The config properties a summand gives only its own layers (`_summand_parts`);
# on a whole figure they apply to every layer (`_lower_vegaspec`).
const _LAYER_OPTIONS = (:data_export,)
# One layer's options with `opts` added; a key it already has from its own
# summand is overridden, as an outer `config(encoding=…)` overrides an inner one.
_with_layer_options(::Nothing, opts) = copy(opts)
_with_layer_options(own::AbstractDict, opts) = merge(own, opts)

_summand_config(v::VegaSpec) = v.config
_summand_config(_) = nothing

"""
    _summand_parts(summand) -> (config, layer_encodings, layer_transforms, layer_options)

Split one summand of a `+` sum. `a * config(encoding=E, transform=T) + b` scopes `E`
and `T` to `a`: `*` binds tighter than `+`, exactly as `a * visual(...) + b` styles
only `a`. The summand's `encoding` channels become per-layer overrides of ITS layers
(on top of any it already carried), and its `transform` runs before any its layers
already carried, as a figure's transform runs before a layer's. Its per-layer
options (`_LAYER_OPTIONS`, such as `data_export`) go onto each of its layers.
Facet channels and every other config property (`width`, `title`, `scales`,
`params`, …) describe the whole view and stay on the sum's spec-level config.
`(a + b) * config(encoding=E, transform=T)` still applies `E` and `T` to every layer.
"""
function _summand_parts(s)
    encs = _layer_encodings(s)
    transforms = _layer_transforms(s)
    options = _layer_options(s)
    cfg = _summand_config(s)
    isnothing(cfg) && return (cfg, encs, transforms, options)
    props = copy(cfg.properties)
    own = Dict{Symbol,Any}(k => pop!(props, k) for k in _LAYER_OPTIONS if haskey(props, k))
    isempty(own) || (options = Any[_with_layer_options(o, own) for o in options])
    transform = pop!(props, :transform, nothing)
    if !isnothing(transform) && !isempty(transform)
        transforms = Any[isnothing(t) ? transform : vcat(transform, t) for t in transforms]
    end
    enc = _as_dict(get(props, :encoding, nothing))
    if !isnothing(enc)
        scoped = Dict{String,Any}()
        shared = Dict{String,Any}()
        for (k, val) in enc
            ch = string(k)
            (_summand_scoped_channel(ch) ? scoped : shared)[ch] = val
        end
        if !isempty(scoped)
            isempty(shared) ? delete!(props, :encoding) : (props[:encoding] = shared)
            encs = Any[_merge_vl_objects(e, scoped) for e in encs]
        end
    end
    (Config(props), encs, transforms, options)
end

# The per-layer overrides of a sum or product, or none when no layer has one.
_layer_overrides(xs) = all(isnothing, xs) ? Any[] : xs

function _sum_specs(a, b)
    ca, ea, ta, oa = _summand_parts(a)
    cb, eb, tb, ob = _summand_parts(b)
    VegaSpec(_spec_drawable(a) + _spec_drawable(b), _merge_configs(ca, cb),
        _layer_overrides(vcat(ea, eb)), _layer_overrides(vcat(ta, tb)), _layer_overrides(vcat(oa, ob)))
end

# Combine VegaSpecs: unwrap drawables, merge view-level configs, keep each
# summand's encoding and transform overrides on its own layers.
Base.:+(a::VegaSpec, b::VegaSpec) = _sum_specs(a, b)
Base.:+(a::VegaSpec, b::AbstractAlgebraic) = _sum_specs(a, b)
Base.:+(a::AbstractAlgebraic, b::VegaSpec) = _sum_specs(a, b)

# A further algebra term reaches a configured spec's layers as an unconfigured
# one's: AoG distributes `*` over `+`, so `(a * config(encoding=E) + b) * v`
# lowers like `a * v * config(encoding=E) + b * v`. Product layer (i, j) keeps
# the per-layer overrides of the left factor's layer i and then the right
# factor's layer j, in AoG's product order (the left factor's layers outer), and
# the view-level configs merge left to right. When the right factor carries
# per-layer overrides, the left factor's own encoding and transform move onto its
# layers first (`_summand_parts`), so a right-hand override still comes later and
# wins a conflicting key, as in the expanded expression; a right-hand transform
# takes the place of a left-hand one, as `spec * config(transform=T)` does.
function _mul_specs(a, b)
    ca, ea, ta, oa = isempty(_spec_layer_encodings(b)) && isempty(_spec_layer_transforms(b)) &&
        isempty(_spec_layer_options(b)) ?
        (_summand_config(a), _layer_encodings(a), _layer_transforms(a), _layer_options(a)) : _summand_parts(a)
    eb = _layer_encodings(b)
    tb = _layer_transforms(b)
    ob = _layer_options(b)
    encs = Any[isnothing(e′) ? e : _merge_vl_objects(e, e′) for e in ea for e′ in eb]
    transforms = Any[isnothing(t′) ? t : t′ for t in ta for t′ in tb]
    options = Any[isnothing(o′) ? o : _with_layer_options(o, o′) for o in oa for o′ in ob]
    VegaSpec(_spec_drawable(a) * _spec_drawable(b), _merge_configs(ca, _summand_config(b)),
        _layer_overrides(encs), _layer_overrides(transforms), _layer_overrides(options))
end

Base.:*(a::VegaSpec, b::VegaSpec) = _mul_specs(a, b)
Base.:*(a::VegaSpec, b::AbstractAlgebraic) = _mul_specs(a, b)
Base.:*(a::AbstractAlgebraic, b::VegaSpec) = _mul_specs(a, b)

# A facet given per-panel Y scales is a concat of panels, each recording the facet
# value it was filtered to (`_aovPanel`): a `vconcat` stack for a row facet
# (`_per_row_y_vconcat!`), a wrapped `concat` for a `layout=` facet
# (`_per_wrap_y_concat!`). Its panels, or `nothing` for any other spec.
function _panel_kids(vl::Dict)
    for key in ("vconcat", "concat")
        kids = get(vl, key, nothing)
        kids isa AbstractVector && !isempty(kids) &&
            all(k -> k isa Dict && haskey(k, "_aovPanel"), kids) && return kids
    end
    nothing
end
_panel_kids(_) = nothing
_is_panel_concat(vl) = !isnothing(_panel_kids(vl))
