# --- Labels of reference lines and periods: `mapping(:t; text=:name) * visual(VLines)` ---
#
# A reference line or period (an issue time, a forecast window, a threshold)
# names itself through AoG's `text` mapping on its own layer:
#
#     data(events) * mapping(:t; text=:name) * visual(VLines; linestyle=:dash)
#     data(periods) * mapping(:from, :to; text=:name) * visual(VSpan; alpha=0.1)
#     data(limits) * mapping(:level; text=:name) * visual(HLines)
#
# The label of a vertical reference (VLines, VSpan) stands just above the plot
# area at its line (a span's start), left-aligned. Labels close together go into
# rows, as AP4's results page stacks them, so they never overprint: the runtime
# measures the drawn labels and gives each the first row where it clears the
# label before it (`_layoutRefLabels`, vendor/aov-runtime.js), through the
# `aov_ref_rows` parameter the labels' height reads. A label whose line is zoomed
# out of view is hidden. A horizontal reference (HLines, HSpan) is labelled at
# the plot's right end (each panel's, in a facet), just above its line. Labels let the pointer through
# (`aov-passive`) and take the line's colour, or the page ink.
#
# `visual(VLines; text_position=:inside)` (and VSpan) stands the labels inside
# the plot area instead, as the caesium pictures place a detection limit's name
# clear of a y title drawn level above the plot (snag
# `in-portfolio-s-c-b28f2fc6`, decision `12r59n2`): the baseline 12 px below
# the top edge and the text 4 px right of the line, with rows stepping down.
# A label that would run past the plot's right edge stands left of its line,
# through the `aov_ref_left` parameter the runtime sets. `:above` is the
# default, so a figure that does not ask keeps its labels above the plot.
#
# Makie's `vlines`/`vspan` have no text, so `sdraw` leaves these labels out, with
# a warning, and drops `text_position` with them (`_without_ref_text`,
# src/static_prep.jl).

const _REF_ROWS_PARAM = "aov_ref_rows"
const _REF_LEFT_PARAM = "aov_ref_left"
const _REF_ROW_HEIGHT = 14
const _REF_KEY = "__aov_ref_key"
const _REF_Y = "__aov_ref_y"
const _REF_INSIDE = "__aov_ref_inside"
# The tag a `text_position=:inside` layer's units carry from their lowering
# (`_apply_layer_text_position!`) to `_ref_label_unit!`, which removes it.
const _REF_POSITION_TAG = "_aov_ref_position"
# An inside label's baseline below the plot's top edge and its gap from the line,
# as in the original pictures (`x: a + 4, y: margin.top + 12`).
const _REF_INSIDE_BASELINE = 12
const _REF_INSIDE_GAP = 4

# The reference types whose labels `text_position` places.
const _RefPositioned = Union{VLines,VSpan}

# `text_position` as its lowered name: `:above` (the default) or `:inside`, as a
# Symbol or a String; anything else is refused, since a misspelt placement
# would otherwise leave the label where the author asked it not to be.
function _ref_text_position(v)
    p = v isa Union{Symbol,AbstractString} ? string(v) : nothing
    p in ("above", "inside") && return p
    throw(ArgumentError("AlgebraOfVega: `text_position` places a reference line's or period's " *
        "label and takes `:above` (the default, just above the plot area) or `:inside` " *
        "(inside the plot area, below its top edge); got $(repr(v))."))
end

# Each unit a `visual(VLines/VSpan; text_position=:inside)` layer with a `text`
# mapping draws is tagged for `_ref_label_unit!`. `units` holds each layer's
# lowered units, as for `_apply_layer_transforms!`.
function _apply_layer_text_position!(units::AbstractVector, layers::AbstractVector)
    for (us, layer) in zip(units, layers)
        vis = extract_visual(layer)
        (isnothing(vis) || !(vis.plottype <: _RefPositioned) || !haskey(vis.attributes, :text_position)) && continue
        _ref_text_position(vis.attributes[:text_position]) == "inside" || continue
        haskey(layer.named, :text) || continue
        _foreach_mark_unit(u -> (u[_REF_POSITION_TAG] = "inside"), us)
    end
end

_apply_ref_labels!(spec) = spec
function _apply_ref_labels!(spec::Dict)
    found = Ref(false)
    inside = Ref(false)
    _ref_label_node!(spec, found, inside)
    if found[]
        params = get!(spec, "params", Any[])
        names = (_REF_ROWS_PARAM, (inside[] ? (_REF_LEFT_PARAM,) : ())...)
        for name in names
            any(p -> p isa AbstractDict && get(p, "name", nothing) == name, params) ||
                push!(params, Dict{String,Any}("name" => name, "value" => Dict{String,Any}()))
        end
    end
    spec
end

# The kind of reference a unit draws, with the channel its label stands on:
# `(:vertical, "x")` for a VLines rule or a VSpan rect, `(:horizontal, "y")` for
# HLines/HSpan; `nothing` for any other unit or one without mapped text.
function _ref_kind(unit::AbstractDict)
    enc = get(unit, "encoding", nothing)
    enc isa AbstractDict || return nothing
    text = get(enc, "text", nothing)
    text isa AbstractDict && (haskey(text, "field") || haskey(text, "datum")) || return nothing
    t = _mark_type(get(unit, "mark", nothing))
    has(ch) = get(enc, ch, nothing) isa AbstractDict && haskey(enc[ch], "field")
    if t == "rule"
        has("x") && !has("y") && return (:vertical, "x")
        has("y") && !has("x") && return (:horizontal, "y")
    elseif t == "rect"
        has("x") && has("x2") && !has("y") && return (:vertical, "x")
        has("y") && has("y2") && !has("x") && return (:horizontal, "y")
    end
    nothing
end

function _ref_label_node!(node::Dict, found, inside)
    sub = get(node, "layer", nothing)
    if sub isa AbstractVector
        out = Any[]
        for u in sub
            push!(out, u)
            u isa Dict || continue
            if haskey(u, "mark")
                label = _ref_label_unit!(u)
                isnothing(label) || (push!(out, label); found[] = true; _ref_inside(label) && (inside[] = true))
            else
                _ref_label_node!(u, found, inside)
            end
        end
        node["layer"] = out
    elseif haskey(node, "mark") && !isnothing(_ref_kind(node))
        # A figure of one reference layer: its unit becomes the first of two layers.
        # Vega-Lite draws no panels for a facet inside a layer, so a figure split
        # into panels takes the facet operator, as a figure of several layers does.
        position = pop!(node, _REF_POSITION_TAG, nothing)
        faceted = !isnothing(_operator_facet_form!(node))
        faceted || (node["layer"] = Any[Dict{String,Any}(k => pop!(node, k) for k in ("mark", "encoding", "transform", "params") if haskey(node, k))])
        unit = only((faceted ? node["spec"] : node)["layer"])
        isnothing(position) || (unit[_REF_POSITION_TAG] = position)
        return _ref_label_node!(node, found, inside)
    end
    inner = get(node, "spec", nothing)
    inner isa Dict && _ref_label_node!(inner, found, inside)
    for key in ("hconcat", "vconcat", "concat")
        subs = get(node, key, nothing)
        subs isa AbstractVector && foreach(s -> s isa Dict && _ref_label_node!(s, found, inside), subs)
    end
    nothing
end
# Whether label unit `l` stands inside the plot (it computes `__aov_ref_inside`).
_ref_inside(l::AbstractDict) = any(t -> t isa AbstractDict && get(t, "as", nothing) == _REF_INSIDE, get(l, "transform", Any[]))

# The label unit of reference unit `u` (its `text` channel moves there), or
# `nothing` when `u` draws no labelled reference.
function _ref_label_unit!(u::Dict)
    position = pop!(u, _REF_POSITION_TAG, "above")
    kind = _ref_kind(u)
    isnothing(kind) && return nothing
    dir, ch = kind
    enc = u["encoding"]
    text = pop!(enc, "text")
    mark = get(u, "mark", nothing)
    m = mark isa AbstractDict ? mark : Dict{String,Any}()
    styles = String["aov-passive", "aov-ref-label"]
    haskey(m, "style") && _AOV_INK in _style_list(m["style"]) && pushfirst!(styles, _AOV_INK)
    label_mark = Dict{String,Any}("type" => "text", "fontSize" => 11, "clip" => false, "style" => styles)
    c = get(m, "color", nothing)
    c isa AbstractString && (label_mark["color"] = c)
    transform = Any[deepcopy(t) for t in get(u, "transform", Any[])]
    at = deepcopy(enc[ch])
    delete!(at, "axis")
    label_enc = Dict{String,Any}("text" => text, ch => at)
    if dir === :vertical
        f = "datum[" * _vl_json(at["field"]) * "]"
        n = haskey(text, "field") ? "datum[" * _vl_json(text["field"]) * "]" : _vl_json(text["datum"])
        row = "$(_REF_ROWS_PARAM)[datum.$(_REF_KEY)]"
        steps = "$(_REF_ROW_HEIGHT) * max(0, isValid($row) ? $row : 0)"
        push!(transform, Dict{String,Any}("calculate" => "$f + '|' + $n", "as" => _REF_KEY))
        if position == "inside"
            # Rows step down into the plot; the runtime reads `__aov_ref_inside`
            # to pack these labels apart from those above the plot.
            push!(transform,
                Dict{String,Any}("calculate" => "$(_REF_INSIDE_BASELINE) + $steps", "as" => _REF_Y),
                Dict{String,Any}("calculate" => "true", "as" => _REF_INSIDE))
            left = "$(_REF_LEFT_PARAM)[datum.$(_REF_KEY)] === true"
            merge!(label_mark, Dict{String,Any}("baseline" => "alphabetic",
                "align" => Dict{String,Any}("expr" => "$left ? 'right' : 'left'"),
                "dx" => Dict{String,Any}("expr" => "$left ? -$(_REF_INSIDE_GAP) : $(_REF_INSIDE_GAP)")))
        else
            push!(transform, Dict{String,Any}("calculate" => "-4 - $steps", "as" => _REF_Y))
            merge!(label_mark, Dict{String,Any}("align" => "left", "baseline" => "bottom", "dx" => 3))
        end
        label_enc["y"] = Dict{String,Any}("field" => _REF_Y, "type" => "quantitative", "scale" => nothing, "axis" => nothing)
        # A label whose line is zoomed out of view (row -1) is hidden.
        label_enc["opacity"] = Dict{String,Any}("condition" => Dict{String,Any}(
            "test" => "$row === -1", "value" => 0), "value" => 1)
    else
        # Vega-Lite's own "width" is the width of the panel the label is drawn in, as
        # for the line itself. The expression `width` is the whole view's signal,
        # which is 0 in a facet (snag `hlines-label-lef-58f3ecea`).
        label_enc["x"] = Dict{String,Any}("value" => "width")
        merge!(label_mark, Dict{String,Any}("align" => "right", "baseline" => "bottom", "dx" => -3, "dy" => -2))
    end
    label = Dict{String,Any}("mark" => label_mark, "encoding" => label_enc)
    haskey(u, "data") && (label["data"] = u["data"])
    isempty(transform) || (label["transform"] = transform)
    label
end
