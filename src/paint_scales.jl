# paint_scales.jl — a stroke that paints what its fill paints reads the fill's
# scale domain (snag `heatmap-seam-str-266612f1`).
#
# Vega-Lite gives `color` and `stroke` a scale each. A stroke that copies its
# unit's colour encoding (the heatmap seam stroke, `_heatmap_seams!`, or a
# `strokecolor=` on the `color=` column) therefore paints what the fill paints
# only while both scales read the same rows. Another layer's continuous colour
# on another column joins the fill's scale and never the stroke's: the fill's
# domain became about −4…100 and the stroke's stayed −4…4, and every cell drew
# a darker lattice of strokes. `_tie_paint_scales!` gives such a stroke's scale
# the fill scale's domain as its raw domain, `domainRaw: domain('<fill scale>')`,
# naming the scale as the vendored Vega-Lite compiles it (`_vl_scales`). The browser runtime points a
# tie at the fill scale its compiled mark uses, should a rearranged spec name it
# otherwise (`_paintTiePatch`, vendor/aov-runtime.js).

"""A Vega scale that Vega-Lite compiles for one channel: its `name`, the `scope` it is
defined in (1 is the top level; a facet's cells open one of their own), its scale `type`, and
the `units` whose channel it draws."""
mutable struct _VLScale
    name::String
    scope::Int
    type::String
    units::Vector{Any}
end

# A spec this model does not cover: `_vl_scales` answers `nothing` for it.
struct _VLScaleUnknown <: Exception end

"""
    _vl_scales(spec, ch) -> (; scales, parents) or nothing

The scale each unit of the Vega-Lite `spec` draws its `ch` channel on, as Vega-Lite 6.5
(the vendored compiler and `vsave`'s) compiles it in `parseScaleCore`: `scales` maps each unit
with a `ch` scale to its `_VLScale`, and `parents[s]` is the scope that scope `s` sits in (0
above the top). A layer, a facet and a concatenation merge their children's scales unless
`resolve.scale.<ch>` keeps them apart; a concatenation keeps `x`, `y`, `theta` and `radius`
apart by default; and children whose scale types cannot share a scale (a categorical colour
beside a continuous one) each keep their own, as Vega-Lite resolves them. A scale merged into
a view is named for that view (`color`, `layer_0_color`, `concat_1_color`, `child_color`);
a facet's own scales are defined beside it, its child's unmerged ones in its cells. Returns
`nothing` for a spec it does not model (`repeat`, a layer faceted through its encoding, an
untyped encoding).
"""
function _vl_scales(spec::AbstractDict, ch::AbstractString)
    scales, parents = IdDict{Any,_VLScale}(), Int[0]
    try
        _vl_scale_model!(scales, parents, spec, "", 1, String(ch), nothing)
    catch e
        e isa _VLScaleUnknown || rethrow()
        return nothing
    end
    (; scales, parents)
end

# Vega-Lite's `model.getName(s)`: `s` after the view's name, as a Vega identifier.
function _vl_name(view::AbstractString, s::AbstractString)
    n = isempty(view) ? String(s) : string(view, "_", s)
    (occursin(r"^\d", n) ? "_" : "") * replace(n, r"[^A-Za-z0-9_]" => "_")
end

const _VL_FACET_CHANNELS = ("row", "column", "facet")
const _VL_SEPARATE_SCALES = ("x", "y", "theta", "radius")

# The scale `node` gives its parent for `ch`: its unit's own, the one its children
# share, or `nothing` (no `ch` scale, or each child keeps its own).
function _vl_scale_model!(scales, parents, node::AbstractDict, given, scope, ch, inherited)
    name = (n = get(node, "name", nothing); n isa AbstractString ? String(n) : given)
    haskey(node, "repeat") && throw(_VLScaleUnknown())
    if haskey(node, "facet") && haskey(node, "spec")
        cell = (push!(parents, scope); length(parents))
        inner = node["spec"]
        inner isa AbstractDict || throw(_VLScaleUnknown())
        kid = _vl_scale_model!(scales, parents, inner, _vl_name(name, "child"), cell, ch, nothing)
        return _vl_merge_scales!(scales, node, name, scope, ch, "shared", Any[kid])
    end
    layers = get(node, "layer", nothing)
    if layers isa AbstractVector
        enc = _vl_inherited(inherited, get(node, "encoding", nothing))
        any(f -> haskey(enc, f), _VL_FACET_CHANNELS) && throw(_VLScaleUnknown())
        kids = Any[l isa AbstractDict ? _vl_scale_model!(scales, parents, l, _vl_name(name, "layer_$(i - 1)"), scope, ch, enc) :
            throw(_VLScaleUnknown()) for (i, l) in enumerate(layers)]
        return _vl_merge_scales!(scales, node, name, scope, ch, "shared", kids)
    end
    for key in ("hconcat", "vconcat", "concat")
        views = get(node, key, nothing)
        views isa AbstractVector || continue
        kids = Any[v isa AbstractDict ? _vl_scale_model!(scales, parents, v, _vl_name(name, "concat_$(i - 1)"), scope, ch, nothing) :
            throw(_VLScaleUnknown()) for (i, v) in enumerate(views)]
        return _vl_merge_scales!(scales, node, name, scope, ch, ch in _VL_SEPARATE_SCALES ? "independent" : "shared", kids)
    end
    haskey(node, "mark") || throw(_VLScaleUnknown())
    enc = _vl_inherited(inherited, get(node, "encoding", nothing))
    any(f -> haskey(enc, f), _VL_FACET_CHANNELS) || return _vl_unit_scale!(scales, node, enc, name, scope, ch)
    # A unit faceted through its encoding is a facet of that unit.
    cell = (push!(parents, scope); length(parents))
    kid = _vl_unit_scale!(scales, node, enc, _vl_name(name, "child"), cell, ch)
    _vl_merge_scales!(scales, node, name, scope, ch, "shared", Any[kid])
end

# A layer's encoding reaches each of its views, whose own channels win.
_vl_inherited(inherited, own) = merge(something(inherited, Dict{String,Any}()), something(_as_dict(own), Dict{String,Any}()))

function _vl_unit_scale!(scales, unit, enc, name, scope, ch)
    def = _vl_field_or_datum(get(enc, ch, nothing))
    isnothing(def) && return nothing
    haskey(def, "scale") && (isnothing(def["scale"]) || def["scale"] === false) && return nothing
    s = _VLScale(_vl_name(name, ch), scope, _vl_scale_type(def, _as_dict(get(def, "scale", nothing))), Any[unit])
    scales[unit] = s
    s
end

# Vega-Lite's `getFieldOrDatumDef`: the definition a channel's scale reads, its
# condition's when only that names a field.
function _vl_field_or_datum(d::AbstractDict)
    f = get(d, "field", nothing)
    (!isnothing(f) && f != "" || get(d, "aggregate", nothing) == "count" || haskey(d, "datum")) && return d
    c = get(d, "condition", nothing)
    c isa AbstractDict && (haskey(c, "field") || haskey(c, "datum")) ? c : nothing
end
_vl_field_or_datum(_) = nothing

# The scale type Vega-Lite gives a colour channel's definition: the written one,
# else `ordinal` for a category, `time` for a time, `bin-ordinal` for binned
# numbers and `linear` for numbers.
function _vl_scale_type(def::AbstractDict, scale)
    t = isnothing(scale) ? nothing : get(scale, "type", nothing)
    t isa AbstractString && return String(t)
    type = get(def, "type", nothing)
    if isnothing(type) && !haskey(def, "datum")
        type = haskey(def, "timeUnit") ? "temporal" :
            any(k -> haskey(def, k), ("aggregate", "bin")) ? "quantitative" : "nominal"
    end
    type in ("nominal", "ordinal") && return "ordinal"
    type == "temporal" && return "time"
    if type == "quantitative"
        bin = get(def, "bin", nothing)
        binned = bin === true || bin isa AbstractDict && get(bin, "binned", false) !== true
        return binned ? "bin-ordinal" : "linear"
    end
    throw(_VLScaleUnknown())
end

# Vega-Lite's scale type categories (`SCALE_CATEGORY_INDEX`): children share a
# scale only within one (`scaleCompatible`).
const _VL_SCALE_CATEGORY = Dict(
    "linear" => "numeric", "log" => "numeric", "pow" => "numeric", "sqrt" => "numeric",
    "symlog" => "numeric", "identity" => "numeric", "sequential" => "numeric",
    "time" => "time", "utc" => "time", "ordinal" => "ordinal", "bin-ordinal" => "bin-ordinal",
    "point" => "ordinal-position", "band" => "ordinal-position",
    "quantile" => "discretizing", "quantize" => "discretizing", "threshold" => "discretizing")
function _vl_scales_compatible(a, b)
    ca, cb = get(_VL_SCALE_CATEGORY, a, nothing), get(_VL_SCALE_CATEGORY, b, nothing)
    ca == cb || (ca, cb) in (("ordinal-position", "time"), ("time", "ordinal-position"))
end

# `parseNonUnitScaleCore`: the children's scales merge into one named for this
# view while the resolution is shared and their types can share a scale; the
# first child whose type cannot makes the channel independent, and then each
# child keeps its own.
function _vl_merge_scales!(scales, node, name, scope, ch, default, kids)
    resolve = _as_dict(get(node, "resolve", nothing))
    by_channel = isnothing(resolve) ? nothing : _as_dict(get(resolve, "scale", nothing))
    mode = isnothing(by_channel) ? default : get(by_channel, ch, default)
    type = nothing
    for k in kids
        isnothing(k) && continue
        mode == "shared" || break
        if isnothing(type)
            type = k.type
        elseif !_vl_scales_compatible(type, k.type)
            mode, type = "independent", nothing
        end
    end
    isnothing(type) && return nothing
    merged = _VLScale(_vl_name(name, ch), scope, type, Any[])
    for k in kids
        isnothing(k) && continue
        append!(merged.units, k.units)
        foreach(u -> scales[u] = merged, k.units)
    end
    merged
end

# Whether a scale defined in scope `outer` can be read from scope `inner`.
function _vl_scope_sees(parents, outer, inner)
    s = inner
    while s != 0
        s == outer && return true
        s = parents[s]
    end
    false
end

# The tie `_tie_paint_scales!` writes, `domain('<scale>')`, as a `domainRaw` ExprRef.
# LOCKSTEP: `_PAINT_TIE` and `_paintTiePatch` (vendor/aov-runtime.js).
const _PAINT_TIE = r"^domain\('[A-Za-z0-9_]*'\)$"
_is_paint_tie(d) = d isa AbstractDict && length(d) == 1 &&
    (e = get(d, "expr", nothing); e isa AbstractString && occursin(_PAINT_TIE, e))

"""A stroke that paints what its unit's fill paints draws on the fill's scale domain: the
heatmap seam stroke (`_heatmap_seams!`) and a `strokecolor=` on the `color=` column, a
continuous colour equal to the stroke in every key but `legend` (`_paints_alike`). Vega-Lite
gives the stroke a scale of its own, which reads only the rows of the units stroked on it, while
the fill's scale also reads every other continuous colour it shares a scale with (another
layer's `color=` on another column, in a layer, facet or `vconcat`). So the stroke's scale takes
the fill's domain as its raw domain, `domainRaw: domain('<fill scale>')`, wherever the two
scales read different units (snag `heatmap-seam-str-266612f1`). A raw domain is the fill
scale's final one, after its `zero`, `nice` and `domainMid`, and overrides the stroke's own,
which stays as copied. The scales are named as `_vl_scales` models Vega-Lite's resolution.

Left as written: a fill with a written domain (`colorrange`), which the stroke copies; scales
that read the same units, whose domains are equal; a stroke scale shared with a stroke that
paints anything else, whose domain the tie would change too; a fill scale the stroke's scale
cannot read (defined in a facet's cells while the stroke's is not); and a spec `_vl_scales`
does not model. Ties from an earlier pass are taken off first, so the pass can run again on a
spec rearranged since (a `vconcat` of lowered panels)."""
_tie_paint_scales!(spec) = spec
function _tie_paint_scales!(spec::Dict)
    tied = Any[]
    _each_paint_unit(spec) do unit
        enc = _as_dict(get(unit, "encoding", nothing))
        stroke = isnothing(enc) ? nothing : _as_dict(get(enc, "stroke", nothing))
        isnothing(stroke) && return
        scale = _as_dict(get(stroke, "scale", nothing))
        if !isnothing(scale) && _is_paint_tie(get(scale, "domainRaw", nothing))
            # The tie's own Dicts are replaced, never edited: the encoding's
            # other values may be shared with the colour's.
            enc["stroke"] = stroke = copy(stroke)
            rest = Dict{String,Any}(k => v for (k, v) in scale if k != "domainRaw")
            isempty(rest) ? delete!(stroke, "scale") : (stroke["scale"] = rest)
        end
        color = _as_dict(get(enc, "color", nothing))
        (isnothing(color) || !haskey(color, "field") || _color_kind(color) !== :continuous) && return
        _paints_alike(color, stroke) || return
        written = _as_dict(get(color, "scale", nothing))
        !isnothing(written) && (get(written, "domain", nothing) isa AbstractVector || haskey(written, "domainRaw")) && return
        mark = get(unit, "mark", nothing)
        _mark_type(mark) in _COMPOSITE_MARKS && return
        mark isa AbstractDict && any(k -> get(mark, k, false) ∉ (false, nothing), ("point", "line")) && return
        push!(tied, unit)
    end
    isempty(tied) && return spec
    fills, strokes = _vl_scales(spec, "color"), _vl_scales(spec, "stroke")
    (isnothing(fills) || isnothing(strokes)) && return spec
    # Sets by identity, so the pass stays linear in the units.
    candidates = IdDict{Any,Nothing}(u => nothing for u in tied)
    seen = IdDict{Any,Nothing}()
    for unit in tied
        s, f = get(strokes.scales, unit, nothing), get(fills.scales, unit, nothing)
        (isnothing(s) || isnothing(f) || haskey(seen, s)) && continue
        seen[s] = nothing
        all(u -> haskey(candidates, u) && get(fills.scales, u, nothing) === f, s.units) || continue
        # Every unit of the stroke's scale draws on the fill's, so equal counts are equal sets.
        length(f.units) == length(s.units) && continue
        _vl_scope_sees(fills.parents, f.scope, s.scope) || continue
        for u in s.units
            enc = u["encoding"]
            enc["stroke"] = stroke = copy(enc["stroke"])
            stroke["scale"] = merge(Dict{String,Any}(), something(_as_dict(get(stroke, "scale", nothing)), Dict{String,Any}()),
                Dict{String,Any}("domainRaw" => Dict{String,Any}("expr" => "domain('$(f.name)')")))
        end
    end
    spec
end

# Each unit (a view with a `mark`) of `node`, depth first.
function _each_paint_unit(f, node)
    node isa AbstractDict || return
    haskey(node, "mark") && f(node)
    for key in ("layer", "hconcat", "vconcat", "concat")
        views = get(node, key, nothing)
        views isa AbstractVector && foreach(v -> _each_paint_unit(f, v), views)
    end
    _each_paint_unit(f, get(node, "spec", nothing))
end
