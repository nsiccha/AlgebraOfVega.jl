# --- Shared helpers for interval analysis → VL ---

# The interval analyses reduce the value column with `quantile`, so it must hold
# real numbers. A categorical column here almost always means the positional
# mappings were written in the OTHER orientation's order: `:horizontal`
# summarizes positional 1 and takes its group from `y=` (positional 2 is not
# consumed), while `:vertical` expects `mapping(category, value)` and summarizes
# positional 2. Without this guard that mistake surfaces as
# `MethodError: no method matching isfinite(::String)` from inside Statistics,
# which names neither the column nor the fix.
function _check_interval_value_column(table, value_field::String, orientation::Symbol)
    Symbol(value_field) in Tables.columnnames(table) || return nothing
    col = Tables.getcolumn(table, Symbol(value_field))
    eltype(col) <: Union{Real,Missing} && return nothing
    any(x -> x isa Real, col) && return nothing
    hint = orientation === :horizontal ?
        "with orientation=:horizontal the value column is the FIRST positional mapping and the category comes from `y=` — write `mapping(<value>, y=:$value_field)`, or keep `mapping(:$value_field, <value>)` and pass `orientation=:vertical`" :
        "with orientation=:vertical the value column is the SECOND positional mapping — write `mapping(:$value_field, <value>)`"
    error("interval analysis: value column \"$value_field\" has non-numeric eltype $(eltype(col)) and cannot be reduced with `quantile`; $hint.")
end

function _extract_interval_fields(layer, orientation::Symbol=:horizontal; default_value="value")
    table = extract_data(layer)
    if orientation === :horizontal
        value_sel = length(layer.positional) >= 1 ? layer.positional[1] : nothing
        value_field = isnothing(value_sel) ? default_value : _field_name(value_sel)
        value_label = isnothing(value_sel) ? default_value : _field_label(value_sel)
        group_field = haskey(layer.named, :y) ? _field_name(layer.named[:y]) : nothing
        group_label = haskey(layer.named, :y) ? _field_label(layer.named[:y]) : nothing
        group_sort = haskey(layer.named, :y) ? _encoding_sort(layer.named[:y]) : nothing
    elseif orientation === :vertical
        length(layer.positional) >= 2 || error("interval analysis with orientation=:vertical expects `mapping(category, value)` — two positional mappings; got $(length(layer.positional))")
        group_field = _field_name(layer.positional[1])
        group_label = _field_label(layer.positional[1])
        group_sort = _encoding_sort(layer.positional[1])
        value_field = _field_name(layer.positional[2])
        value_label = _field_label(layer.positional[2])
    else
        error("orientation must be :horizontal or :vertical, got :$orientation")
    end
    _check_interval_value_column(table, value_field, orientation)
    color_field = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
    color_label = haskey(layer.named, :color) ? _field_label(layer.named[:color]) : nothing
    color_sort = haskey(layer.named, :color) ? _encoding_sort(layer.named[:color]) : nothing
    dodge_key = orientation === :vertical ? :dodge_x : :dodge_y
    dodge_field = haskey(layer.named, dodge_key) ? _field_name(layer.named[dodge_key]) : nothing
    dodge_sort = haskey(layer.named, dodge_key) ? _encoding_sort(layer.named[dodge_key]) : nothing
    marker_field = haskey(layer.named, :marker) ? _field_name(layer.named[:marker]) : nothing
    marker_label = haskey(layer.named, :marker) ? _field_label(layer.named[:marker]) : nothing
    marker_sort = haskey(layer.named, :marker) ? _encoding_sort(layer.named[:marker]) : nothing
    facet, facet_fields = _extract_facet_info(layer)
    (; table, value_field, value_label, group_field, group_label, group_sort,
       color_field, color_label, color_sort, dodge_field, dodge_sort,
       marker_field, marker_label, marker_sort, facet, facet_fields, orientation)
end

_interval_axes(orientation::Symbol) = orientation === :vertical ?
    (value_axis="y", value2_axis="y2", group_axis="x", offset_key="xOffset") :
    (value_axis="x", value2_axis="x2", group_axis="y", offset_key="yOffset")

# Keep generated offsets identifiable until scales and raw overrides have been
# applied. The finalizer removes this private key before handing the spec to VL.
const _AOV_INTERVAL_OFFSET = "_aovIntervalOffset"
function _interval_offset_encoding(field, sort)
    enc = Dict{String,Any}("field" => field, "type" => "nominal", _AOV_INTERVAL_OFFSET => true)
    _set_sort!(enc, sort)
    enc
end

# Without a colour mapping each group is coloured by its group field (legend
# hidden); `group_color=false` (a fixed analysis colour) leaves the colour to the
# mark, since an encoding would beat a mark property.
function _add_group_color_encoding!(enc, group_field, color_field, group_axis::String, offset_key::String;
                                      group_label=nothing, color_label=nothing, show_axis_title=true,
                                      group_sort=nothing, color_sort=nothing,
                                      offset_field=nothing, offset_sort=nothing, group_color::Bool=true)
    if !isnothing(group_field)
        g_enc = Dict{String,Any}("field" => group_field, "type" => "nominal")
        !show_axis_title && (g_enc["axis"] = Dict{String,Any}("title" => nothing))
        !isnothing(group_label) && group_label != group_field && (g_enc["title"] = group_label)
        _set_sort!(g_enc, group_sort)
        enc[group_axis] = g_enc
    end
    if !isnothing(color_field)
        color_enc = Dict{String,Any}("field" => color_field, "type" => "nominal")
        !isnothing(color_label) && color_label != color_field && (color_enc["title"] = color_label)
        _set_sort!(color_enc, color_sort)
        enc["color"] = color_enc
    elseif group_color && !isnothing(group_field)
        c_enc = Dict{String,Any}("field" => group_field, "type" => "nominal", "legend" => nothing)
        _set_sort!(c_enc, group_sort)
        enc["color"] = c_enc
    end
    if !isnothing(group_field) && !isnothing(offset_field)
        enc[offset_key] = _interval_offset_encoding(offset_field, offset_sort)
    end
    enc
end

# A fixed `visual(; color=…)` on an interval analysis colours its rules (and
# `dotinterval`'s dots) instead of the per-group fallback colour; the median
# point keeps its white fill and dark ring. A colour mapping wins, as it does for
# plain marks and ribbons (`_ribbon_to_vl`). `point_size=true` lets
# `visual(; markersize)` size the median point (`_interval_point_size`).
function _interval_fixed_mark(layer::Layer, analysis::AbstractString, color_field;
                              point_size::Bool=false)
    fixed_color = _analysis_fixed_color(layer, analysis; point_size)
    isnothing(color_field) ? _fixed_color_mark_props(fixed_color) : Dict{String,Any}()
end

function _interval_point_layer(group_field, group_axis::String, offset_key::String;
                                 point_field::String="__point__", value_axis::String="x",
                                 group_sort=nothing, offset_field=nothing, offset_sort=nothing,
                                 marker_field=nothing, marker_label=nothing, marker_sort=nothing, mark_opts...)
    pt_enc = Dict{String,Any}(
        value_axis => Dict{String,Any}("field" => point_field, "type" => "quantitative"),
    )
    if !isnothing(group_field)
        g_enc = Dict{String,Any}("field" => group_field, "type" => "nominal")
        _set_sort!(g_enc, group_sort)
        pt_enc[group_axis] = g_enc
    end
    if !isnothing(offset_field) && !isnothing(group_field)
        pt_enc[offset_key] = _interval_offset_encoding(offset_field, offset_sort)
    end
    if !isnothing(marker_field)
        shape = Dict{String,Any}("field" => marker_field, "type" => "nominal")
        !isnothing(marker_label) && (shape["title"] = marker_label)
        _set_sort!(shape, marker_sort)
        pt_enc["shape"] = shape
    end
    # White-filled median dot with a dark stroke. The stroke is load-bearing, not
    # cosmetic: the interval `rule` behind this dot collapses to nothing when its
    # width is ~0 (lo==hi — a near-constant series, or one degenerate group inside
    # a wide shared domain), leaving the dot on vega's default WHITE background. A
    # bare white dot then vanishes. white-fill + dark-ring stays visible on ANY
    # background (fill covers dark, ring covers light). Callers may override via
    # mark_opts (splatted last).
    mark = Dict{String,Any}("type" => "point", "filled" => true,
        "stroke" => "#333", "strokeWidth" => 1.5,
        (string(k) => v for (k,v) in pairs(mark_opts))...)
    Dict{String,Any}("mark" => mark, "encoding" => pt_enc)
end

function _add_interval_detail_fields!(detail_fields, group_field, color_field, facet_fields, fields...)
    grouping_fields = [group_field, color_field, facet_fields..., detail_fields...]
    for field in fields
        if !isnothing(field) && !(field in grouping_fields)
            push!(detail_fields, field)
            push!(grouping_fields, field)
        end
    end
    detail_fields
end

# A color mapping identifies visual groups, but it does not necessarily request
# dodging. Only auto-dodge when multiple color levels would otherwise occupy the
# same group/facet position. A relevant `dodge_x`/`dodge_y` mapping is an
# explicit override and always wins.
function _interval_offset(rows, group_field, color_field, facet_fields,
                          dodge_field, dodge_sort, color_sort)
    isnothing(group_field) && return nothing, nothing
    !isnothing(dodge_field) && return dodge_field, dodge_sort
    isnothing(color_field) && return nothing, nothing

    position_fields = [group_field, facet_fields...]
    colors_by_position = Dict{Tuple,Set{Any}}()
    for row in rows
        position = Tuple(row[field] for field in position_fields)
        colors = get!(Set{Any}, colors_by_position, position)
        push!(colors, row[color_field])
        length(colors) > 1 && return color_field, color_sort
    end
    nothing, nothing
end

# An estimate and its interval as one tooltip row, `139.2 (134.8–144.4)`: all
# three rounded at the second significant digit of the interval's width (the
# rule of HTMXObjects' `IntervalEstimate` and of the readout), in the plot's
# number locale (`locale_config`). A Vega-Lite `calculate` writes it on each
# layer that shows the tooltip, so it follows the rows the plot holds after
# `update_data`. A bound below zero is set off by a spaced dash, `−0.2 (−0.9 – 0.4)`.
# That digit's place is 10^e, e the width's decade less one, at any magnitude:
# a width of 586,019 rounds to ten thousands, `2,240,000 (1,960,000–2,550,000)`,
# halves away from zero; a place below 1 is that many decimals (at most 10).
# `+ 1e-12` keeps an exact power of ten in its own decade (`log(1000) / LN10` is
# 2.9999999999999996).
#
# Where no width sets the digits, a number keeps three significant digits and
# every whole unit (`_short_expr`: `12.3`, `1,235`), as HTMXObjects'
# `_DEFAULT_DIGITS` from 0.1.297 on. A number the rounding changed keeps its
# zeros, 1.0004 is `1.00`; one that three digits state exactly stays short,
# `7`, `12.5` (HTMXObjects from 0.1.300 on). That is each of the three
# numbers of an interval of zero width, `65.9 (65.9–65.9)`, also one that is only
# rounding error (at most 10⁻¹² of its bounds), and an estimate without both
# bounds.
#
# From 10,000 on, counted once rounded, the three numbers are written in the
# unit of the largest, thousands to trillions, in the words of the plot's
# locale: `2.24M (1.96–2.55M)`, German `2,24 Mio. (1,96–2,55 Mio.)`, the unit
# once on the estimate and once after the upper bound. The unit only moves the
# decimal point: the digits are those the place above keeps. This is
# HTMXObjects' `format_interval` default (user decision `028wwxo`).
#
# An estimate whose bounds are missing at that row is written as
# `format_interval` writes one: from 10,000 on, in its unit at two significant
# digits that never cut a whole unit (`1.4M`, `263k`, German `1,4 Mio.`); a
# rounding that reaches the next unit takes it (999,700 is `1.0M`); below, at the
# three digits above (decision `0n8bisj`, prong estimate).
#
# Vega expressions bind no names, so four calculates build it, each reading the
# one before: the place's exponent e, the largest number rounded at it, the unit
# (`[power, before, after]`, `[0, '', '']` in full) and the text. Only the unit
# depends on the locale; `_apply_estimate_units!` writes it once the spec's
# config is final, the English words standing until then.
# LOCKSTEP: `_readoutText` in vendor/aov-runtime.js (the same arithmetic).
const _ESTIMATE_FIELD = "__aov_estimate"
const _ESTIMATE_PLACE = "__aov_estimate_place"
const _ESTIMATE_SIZE = "__aov_estimate_size"
const _ESTIMATE_UNIT = "__aov_estimate_unit"
_datum_expr(f) = "datum[" * _vl_json(string(f)) * "]"
_valid_expr(f) = "isValid(" * _datum_expr(f) * ")"
# Whether the width sets the digits: finite and more than rounding error.
function _sets_digits_expr(lo, hi)
    l, h = _datum_expr(lo), _datum_expr(hi)
    "(isFinite($h - $l) && $h - $l > 1e-12 * max(abs($l), abs($h)))"
end
# The number `x` at three significant digits that never cut a whole unit. Vega's
# `r` rounds the binary value, so `12.35` (12.3499…) would read `12.3`: a few
# units in the last place more make a decimal half round up, as it does in a
# table. A half of a whole number is exact, and from 10¹⁵ up there are no more
# digits to keep.
# `r` writes every zero, `~r` none. Only a number that three digits state exactly
# drops them: the one that reads the same at twelve, what is left beyond them
# being rounding error (0.1 + 0.2 is `0.3`; HTMXObjects' `_NOISE_DIGITS`).
function _short_expr(x)
    y = "$x * 1.000000000000001"
    "(abs($x) >= 100 && abs($x) < 1e15 ? format($x, ',.0f') : " *
        "format($y, format($y, '.12~r') == format($y, '.3~r') ? ',.3~r' : ',.3r'))"
end
# The place: with both bounds, the width's decade less one, or where the width
# sets none, the third digit of the largest number; without them, the
# place HTMXObjects' compact rounding (`_compact_round(v, ::_CompactDigits, u)`)
# writes a lone estimate at: one below its decade, but no finer than its unit
# 10^u0, and one place up after a carry (9,996,000 is `10M`); a carry into the
# next unit (999,700) rounds at its own decade and is written with one decimal.
function _estimate_place_expr(point, lo, hi)
    w = "(" * _datum_expr(hi) * " - " * _datum_expr(lo) * ")"
    m = "max(abs(" * _datum_expr(point) * "), abs(" * _datum_expr(lo) * "), abs(" * _datum_expr(hi) * "))"
    a = "abs(" * _datum_expr(point) * ")"
    d = "floor(log(" * a * ") / LN10 + 1e-12)"
    u0 = "(" * d * " < 3 ? 0 : min(3 * floor(" * d * " / 3), 12))"
    p0 = "min(" * d * " - 1, " * u0 * ")"
    carry = "round(" * a * " / pow(10, " * p0 * ")) * pow(10, " * p0 * ") >= pow(10, " * d * " + 1)"
    lone = "(" * carry * " && (" * d * " + 1) % 3 == 0 && " * d * " + 1 <= 12 ? " * d * " : " * carry * " && " *
        p0 * " < " * u0 * " ? " * p0 * " + 1 : " * p0 * ")"
    "(" * _valid_expr(lo) * " && " * _valid_expr(hi) * " ? (" * _sets_digits_expr(lo, hi) *
        " ? max(-10, floor(log(" * w * ") / LN10 + 1e-12) - 1) : " * m * " > 0 && isFinite(" * m * ") ? floor(log(" *
        m * ") / LN10 + 1e-12) - 2 : -2) : " * _valid_expr(point) * " && " * a * " > 0 && isFinite(" * a * ") ? " *
        lone * " : -2)"
end
function _estimate_size_expr(point, lo, hi)
    e = _datum_expr(_ESTIMATE_PLACE)
    a = "(" * _valid_expr(lo) * " && " * _valid_expr(hi) * " ? max(abs(" * _datum_expr(point) * "), abs(" *
        _datum_expr(lo) * "), abs(" * _datum_expr(hi) * ")) : abs(" * _datum_expr(point) * "))"
    "(" * e * " > 0 ? round(" * a * " / pow(10, " * e * ")) * pow(10, " * e * ") : round(" * a *
        " * pow(10, -" * e * ")) / pow(10, -" * e * "))"
end
function _estimate_unit_expr(words)
    full = "[0, '', '']"
    isnothing(words) && return full
    s = _datum_expr(_ESTIMATE_SIZE)
    k = "floor(log(" * s * ") / LN10 + 1e-12)"
    # Thousands innermost, so the test for trillions comes first.
    picks = foldl(_COMPACT_UNITS; init=full) do rest, (power, key)
        before, after = _compact_template(words, key)
        k * " >= " * string(power) * " ? [" * string(power) * ", " * _vl_json(before) * ", " * _vl_json(after) *
            "] : " * rest
    end
    from = get(words, "from", nothing)
    from isa Real || throw(ArgumentError("config.locale.compact.from must be a number, such as 10000; got $(repr(from))"))
    "isFinite(" * s * ") && " * s * " >= " * _vl_json(from) * " && " * s * " < 1e15 ? (" * picks * ") : " * full
end
function _estimate_expr(point, lo, hi; count_bounds=false)
    d = _datum_expr
    e, u = d(_ESTIMATE_PLACE), d(_ESTIMATE_UNIT)
    power, before, after = u * "[0]", u * "[1]", u * "[2]"
    # Count quantiles can be fractional. Trim padding after rounding, as
    # for the predictive median, without changing continuous estimates.
    fmt = count_bounds ? "~f" : "f"
    # In full: rounded at the place, with its decimals.
    rounded(f) = "(" * e * " > 0 ? (" * d(f) * " < 0 ? -1 : 1) * round(abs(" * d(f) * ") / pow(10, " * e *
        ")) * pow(10, " * e * ") : " * d(f) * ")"
    full(f) = "format(" * rounded(f) * ", ',.' + max(0, min(10, -" * e * ")) + '$fmt')"
    # In the unit 10^power: the digits down to the place, the point moved.
    digits(f) = "(" * e * " > 0 ? round(abs(" * d(f) * ") / pow(10, " * e * ")) : round(abs(" * d(f) *
        ") * pow(10, -" * e * ")))"
    unit(f) = "format((" * d(f) * " < 0 ? -1 : 1) * " * digits(f) * " * pow(10, " * e * " - " * power *
        "), ',.' + max(0, " * power * " - " * e * ") + '$fmt')"
    # Without a width that sets digits, in the unit or (10^0) in full.
    short(f) = _short_expr("(" * d(f) * " / pow(10, " * power * "))")
    worded(f, text=unit) = before * " + " * text(f) * " + " * after
    sep = "(" * d(lo) * " < 0 || " * d(hi) * " < 0 ? ' – ' : '–')"
    sets = _sets_digits_expr(lo, hi)
    short_range = short(lo) * " + " * sep * " + " * worded(hi, short)
    if count_bounds
        return "!" * sets * " ? " * short_range * " : " * power * " > 0 ? " * unit(lo) * " + " * sep * " + " * worded(hi) *
            " : " * full(lo) * " + " * sep * " + " * full(hi)
    end
    ok(f) = "isValid(" * d(f) * ")"
    ok(point) * " && " * ok(lo) * " && " * ok(hi) * " ? (!" * sets * " ? " * worded(point, short) *
        " + ' (' + " * short_range * " + ')' : " * power * " > 0 ? " * worded(point) * " + ' (' + " *
        unit(lo) * " + " * sep * " + " * worded(hi) * " + ')' : " * full(point) * " + ' (' + " * full(lo) *
        " + " * sep * " + " * full(hi) * " + ')') : " * ok(point) * " ? (" * power * " > 0 ? " * worded(point) *
        " : " * short(point) * ") : ''"
end
_estimate_tooltip(title) = Dict{String,Any}("field" => _ESTIMATE_FIELD, "type" => "nominal", "title" => title)
# First among the layer's transforms, in order: a coloured ribbon's group filter
# stays last (the runtime finds it there, `_regroupRibbons`), and a facet merge's
# `__src` filter goes in front.
function _push_estimate!(layer::Dict, point, lo, hi; field=_ESTIMATE_FIELD, count_bounds=false)
    t = get(layer, "transform", nothing)
    calcs = Any[Dict{String,Any}("calculate" => expr, "as" => as) for (expr, as) in (
        (_estimate_place_expr(point, lo, hi), _ESTIMATE_PLACE), (_estimate_size_expr(point, lo, hi), _ESTIMATE_SIZE),
        (_estimate_unit_expr(_COMPACT_WORDS[:en]), _ESTIMATE_UNIT), (_estimate_expr(point, lo, hi; count_bounds), field))]
    t isa AbstractVector ? prepend!(t, calcs) : (layer["transform"] = calcs)
    layer
end

# The tooltip row's unit in the words of the spec's locale (`_spec_compact_words`),
# on every layer that writes one; a finishing pass, since a locale composed onto
# the figure (`locale_config`) is only in the spec's config once it is lowered.
# Each ribbon drawing reads its own config (`_each_ribbon_view!`), so the walk
# leaves `_aov` alone.
function _apply_estimate_units!(spec::Dict)
    words = _spec_compact_words(spec)
    words == _COMPACT_WORDS[:en] && return spec
    expr = _estimate_unit_expr(words)
    walk(n::AbstractDict) = if get(n, "as", nothing) == _ESTIMATE_UNIT && haskey(n, "calculate")
        n["calculate"] = expr
    else
        for (k, v) in n
            k == "_aov" || walk(v)
        end
    end
    walk(v::AbstractVector) = foreach(walk, v)
    walk(_) = nothing
    walk(spec)
    spec
end
_apply_estimate_units!(spec) = spec
_interval_estimate(point_field, probs) =
    (point_field, _vl_prob_field("lo", maximum(probs)), _vl_prob_field("hi", maximum(probs)))

# The group and colour rows of an interval tooltip, titled with their mapping labels.
function _interval_group_tooltips!(tt, group_field, color_field, group_label, color_label)
    !isnothing(group_field) && push!(tt, _tooltip_entry(group_field, "nominal", group_label))
    !isnothing(color_field) && color_field != group_field && push!(tt, _tooltip_entry(color_field, "nominal", color_label))
    tt
end

# The group and colour rows, then the estimate with its widest interval as one row
# titled `Change (%/yr): median (95% interval)` (`_push_estimate!` writes the text).
function _interval_tooltips(value_label, group_field, color_field, probs;
                              point_field::String="__point__", group_label=nothing, color_label=nothing,
                              point::Symbol=:median)
    tt = Dict{String,Any}[]
    _interval_group_tooltips!(tt, group_field, color_field, group_label, color_label)
    push!(tt, _estimate_tooltip("$value_label: $point ($(round(Int, maximum(probs)*100))% interval)"))
    tt
end

# --- Analysis → Vega-Lite spec ---

function analysis_to_vl(a::PointIntervalAnalysis, layer::Layer; is_sublayer=false)
    (; table, value_field, value_label, group_field, group_label, group_sort,
       color_field, color_label, color_sort, dodge_field, dodge_sort,
       marker_field, marker_label, marker_sort, facet, facet_fields) = _extract_interval_fields(layer, a.orientation)
    ax = _interval_axes(a.orientation)
    detail_strs = string.(a.detail_fields)
    _add_interval_detail_fields!(detail_strs, group_field, color_field, facet_fields,
                                 marker_field, dodge_field)
    summary = compute_interval_summary(table, value_field, group_field, a.probs, a.point; color_field, facet_fields, detail_fields=detail_strs)
    offset_field, offset_sort = _interval_offset(summary, group_field, color_field, facet_fields,
                                                 dodge_field, dodge_sort, color_sort)
    fixed_mark = _interval_fixed_mark(layer, "pointinterval()", color_field; point_size=true)

    sorted_probs = sort(a.probs, rev=true)
    stroke_widths = length(sorted_probs) == 1 ? [8.0] : range(1.5, 8, length=length(sorted_probs))

    layers = Dict{String,Any}[]
    for (i, prob) in enumerate(sorted_probs)
        enc = Dict{String,Any}(
            ax.value_axis => Dict{String,Any}("field" => _vl_prob_field("lo", prob), "type" => "quantitative", "title" => value_label),
            ax.value2_axis => Dict{String,Any}("field" => _vl_prob_field("hi", prob)),
        )
        _add_group_color_encoding!(enc, group_field, color_field, ax.group_axis, ax.offset_key;
                                    group_label, color_label, show_axis_title=false,
                                    group_sort, color_sort, offset_field, offset_sort,
                                    group_color=isempty(fixed_mark))
        push!(layers, Dict{String,Any}(
            "mark" => merge(Dict{String,Any}("type" => "rule", "strokeWidth" => stroke_widths[i]), fixed_mark),
            "encoding" => enc, _AOV_INTERVAL => true,
        ))
    end

    push!(layers, _interval_point_layer(group_field, ax.group_axis, ax.offset_key;
                                         value_axis=ax.value_axis, group_sort, offset_field, offset_sort,
                                         marker_field, marker_label, marker_sort,
                                         _interval_point_size(layer, "pointinterval()", 80)..., color="white"))
    _add_analysis_tooltips!(layers, _interval_tooltips(value_label, group_field, color_field, a.probs;
        group_label, color_label, point=a.point); estimate=_interval_estimate("__point__", a.probs))

    spec = Dict{String,Any}("data" => Dict{String,Any}("values" => summary), "layer" => layers)
    if !is_sublayer
        spec["\$schema"] = VL_SCHEMA
    end
    _wrap_with_facet!(spec, facet)
    spec
end

function analysis_to_vl(a::PrecomputedIntervalAnalysis, layer::Layer; is_sublayer=false)
    (; table, value_field, value_label, group_field, group_label, group_sort,
       color_field, color_label, color_sort, dodge_field, dodge_sort,
       marker_field, marker_label, marker_sort, facet, facet_fields) = _extract_interval_fields(layer, a.orientation)
    ax = _interval_axes(a.orientation)

    col_names = Set(string.(Tables.columnnames(table)))
    value_field in col_names || error("Pre-aggregated pointinterval: point column \"$value_field\" not found in table. Available: $(sort(collect(col_names)))")
    for (lo, hi) in a.bands
        los, his = string(lo), string(hi)
        los in col_names || error("Pre-aggregated pointinterval: band column \"$los\" not found in table. Available: $(sort(collect(col_names)))")
        his in col_names || error("Pre-aggregated pointinterval: band column \"$his\" not found in table. Available: $(sort(collect(col_names)))")
    end

    # The dataset is the table's own rows, written as a plain layer's
    # (`data_to_vl`): a page fills it by name, reads it from an address or binds
    # it to the browser's columns. Julia reads the same rows for the dodge.
    rows = data_to_vl(table)
    offset_field, offset_sort = _interval_offset(table_to_rows(table), group_field, color_field, facet_fields,
                                                 dodge_field, dodge_sort, color_sort)
    fixed_mark = _interval_fixed_mark(layer, "pointinterval()", color_field; point_size=true)
    stroke_widths = length(a.bands) == 1 ? [8.0] : range(1.5, 8, length=length(a.bands))

    layers = Dict{String,Any}[]
    for (i, (lo, hi)) in enumerate(a.bands)
        lo_col, hi_col = string(lo), string(hi)
        enc = Dict{String,Any}(
            ax.value_axis => Dict{String,Any}("field" => lo_col, "type" => "quantitative", "title" => value_label),
            ax.value2_axis => Dict{String,Any}("field" => hi_col),
        )
        _add_group_color_encoding!(enc, group_field, color_field, ax.group_axis, ax.offset_key;
                                    group_label, color_label, show_axis_title=false,
                                    group_sort, color_sort, offset_field, offset_sort,
                                    group_color=isempty(fixed_mark))
        push!(layers, Dict{String,Any}(
            "mark" => merge(Dict{String,Any}("type" => "rule", "strokeWidth" => stroke_widths[i]), fixed_mark),
            "encoding" => enc, _AOV_INTERVAL => true,
        ))
    end

    push!(layers, _interval_point_layer(group_field, ax.group_axis, ax.offset_key;
                                         point_field=value_field, value_axis=ax.value_axis,
                                         group_sort, offset_field, offset_sort,
                                         marker_field, marker_label, marker_sort,
                                         _interval_point_size(layer, "pointinterval()", 80)..., color="white"))

    widest_lo = string(first(a.bands[1]))
    widest_hi = string(last(a.bands[1]))
    tt = Dict{String,Any}[]
    _interval_group_tooltips!(tt, group_field, color_field, group_label, color_label)
    # The columns name the estimate and its bounds, `Change (%/yr): q50 (q025–q975)`,
    # unless the figure states them: `Change (%/yr): mean (95% interval)`.
    push!(tt, _estimate_tooltip(_bands_estimate_title(value_label, value_field, widest_lo, widest_hi, a.probs, a.point)))
    _add_analysis_tooltips!(layers, tt; estimate=(value_field, widest_lo, widest_hi))

    spec = Dict{String,Any}("data" => rows, "layer" => layers)
    if !is_sublayer
        spec["\$schema"] = VL_SCHEMA
    end
    _wrap_with_facet!(spec, facet)
    spec
end

function analysis_to_vl(a::GradientIntervalAnalysis, layer::Layer; is_sublayer=false)
    (; table, value_field, value_label, group_field, group_label, group_sort,
       color_field, color_label, color_sort, dodge_field, dodge_sort,
       marker_field, marker_label, marker_sort, facet, facet_fields) = _extract_interval_fields(layer, a.orientation)
    ax = _interval_axes(a.orientation)
    detail_strs = string.(a.detail_fields)
    _add_interval_detail_fields!(detail_strs, group_field, color_field, facet_fields,
                                 marker_field, dodge_field)
    summary = compute_interval_summary(table, value_field, group_field, a.probs, a.point; color_field, facet_fields, detail_fields=detail_strs)
    offset_field, offset_sort = _interval_offset(summary, group_field, color_field, facet_fields,
                                                 dodge_field, dodge_sort, color_sort)
    fixed_mark = _interval_fixed_mark(layer, "gradient_interval()", color_field; point_size=true)

    sorted_probs = sort(a.probs, rev=true)
    opacities = range(0.2, 0.7, length=length(sorted_probs))

    layers = Dict{String,Any}[]
    for (i, prob) in enumerate(sorted_probs)
        enc = Dict{String,Any}(
            ax.value_axis => Dict{String,Any}("field" => _vl_prob_field("lo", prob), "type" => "quantitative", "title" => value_label),
            ax.value2_axis => Dict{String,Any}("field" => _vl_prob_field("hi", prob)),
            "opacity" => Dict{String,Any}("value" => opacities[i]),
        )
        _add_group_color_encoding!(enc, group_field, color_field, ax.group_axis, ax.offset_key;
                                    group_label, color_label, show_axis_title=false,
                                    group_sort, color_sort, offset_field, offset_sort,
                                    group_color=isempty(fixed_mark))
        push!(layers, Dict{String,Any}(
            "mark" => merge(Dict{String,Any}("type" => "rule", "strokeWidth" => 14), fixed_mark),
            "encoding" => enc, _AOV_INTERVAL => true,
        ))
    end

    push!(layers, _interval_point_layer(group_field, ax.group_axis, ax.offset_key;
                                         value_axis=ax.value_axis, group_sort, offset_field, offset_sort,
                                         marker_field, marker_label, marker_sort,
                                         _interval_point_size(layer, "gradient_interval()", 50)..., color="white"))
    _add_analysis_tooltips!(layers, _interval_tooltips(value_label, group_field, color_field, a.probs;
        group_label, color_label, point=a.point); estimate=_interval_estimate("__point__", a.probs))

    spec = Dict{String,Any}("data" => Dict{String,Any}("values" => summary), "layer" => layers)
    if !is_sublayer
        spec["\$schema"] = VL_SCHEMA
    end
    _wrap_with_facet!(spec, facet)
    spec
end

# A ribbon's x is a continuous axis, since its bands and line are drawn along it:
# temporal for a date/time column (typed by `vl_type`, as on plain marks, so a
# ribbon shares one time axis with a scatter of the same column), quantitative
# otherwise.
_ribbon_x_type(col) = vl_type(col) == "temporal" ? "temporal" : "quantitative"

# A `bands=` figure's estimate row title: the point and the widest band by
# their columns, `Level (cm): q50 (q025–q975)`, or as the figure states them
# (`point=`, `probs=`), `Level (cm): mean (95% interval)`.
_bands_estimate_title(value, point_col, widest_lo, widest_hi, probs, point) =
    string(value, ": ", isnothing(point) ? point_col : string(point), " (",
           isnothing(probs) ? string(widest_lo, "–", widest_hi) : string(round(Int, first(probs) * 100), "% interval"), ")")

# x, colour, then the median with the widest band as one row: titled
# `Level (cm): median (95% interval)` for computed bands, and for `bands=` by
# the columns, `Level (cm): q50 (q025–q975)`, or as the figure states them.
function _ribbon_tooltips(x_field, x_label, median_col, color_field, band_cols, band_labels; x_type::String,
        color_label=nothing, y_label=nothing, stated=nothing)
    widest_lo, widest_hi = band_cols[1]
    value = something(y_label, median_col)
    title = !isnothing(stated) ? _bands_estimate_title(value, median_col, widest_lo, widest_hi, stated.probs, stated.point) :
        isnothing(band_labels) ? "$value: $median_col ($(widest_lo)–$(widest_hi))" :
        "$value: median ($(band_labels[1]) interval)"
    tt = Dict{String,Any}[_tooltip_entry(x_field, x_type, x_label)]
    !isnothing(color_field) && push!(tt, _tooltip_entry(color_field, "nominal", color_label))
    push!(tt, _estimate_tooltip(title))
    tt
end

# Build the "single-x glyph" layers for a lineribbon. An `area` band and the median
# `line` are both interpolated ALONG x, so a group with a single x value has zero
# x-extent and renders nothing. The glyph replaces it with a vertical pointinterval:
# each band → a `rule` (y=lo→y2=hi) with the same widest-thin→narrowest-thick
# strokeWidth ramp as analysis_to_vl(::PointIntervalAnalysis), the median → a stroked
# white `point` (matching _interval_point_layer). Grouped series get an `xOffset` by
# color so they don't stack on the same x. `filter_expr` (a VL predicate string)
# scopes these layers to just the single-x rows when overlaid on a normal ribbon —
# so multi-x groups keep their area/line and only single-x groups get the glyph.
# A fixed ribbon colour (`fixed_mark`) colours the rules; the median point keeps
# its white fill and dark ring. (decisions `1ipps5p`, `1liuv2o`.)
function _ribbon_glyph_layers(x_field, x_label, y_label, median_col, band_cols;
        x_type::String, color_field=nothing, color_label=nothing, color_sort=nothing, filter_expr=nothing,
        fixed_mark::Dict{String,Any}=Dict{String,Any}())
    stroke_widths = length(band_cols) == 1 ? [8.0] : range(1.5, 8, length=length(band_cols))
    x_enc() = let e = Dict{String,Any}("field" => x_field, "type" => x_type)
        x_label != x_field && (e["title"] = x_label); e
    end
    _ft() = Dict{String,Any}[Dict{String,Any}("filter" => filter_expr)]
    layers = Dict{String,Any}[]
    for (i, (lo_col, hi_col)) in enumerate(band_cols)
        enc = Dict{String,Any}(
            "x" => x_enc(),
            "y" => Dict{String,Any}("field" => lo_col, "type" => "quantitative", "title" => y_label),
            "y2" => Dict{String,Any}("field" => hi_col),
        )
        if !isnothing(color_field)
            c = Dict{String,Any}("field" => color_field, "type" => "nominal")
            !isnothing(color_label) && color_label != color_field && (c["title"] = color_label)
            _set_sort!(c, color_sort)
            enc["color"] = c
            enc["xOffset"] = Dict{String,Any}("field" => color_field, "type" => "nominal")
        end
        mark = merge(Dict{String,Any}("type" => "rule", "strokeWidth" => stroke_widths[i]), fixed_mark)
        l = Dict{String,Any}("mark" => mark, "encoding" => enc, _AOV_INTERVAL => true)
        isnothing(filter_expr) || (l["transform"] = _ft())
        push!(layers, l)
    end
    pt_enc = Dict{String,Any}(
        "x" => x_enc(),
        "y" => Dict{String,Any}("field" => median_col, "type" => "quantitative", "title" => y_label),
    )
    !isnothing(color_field) && (pt_enc["xOffset"] = Dict{String,Any}("field" => color_field, "type" => "nominal"))
    pt = Dict{String,Any}(
        "mark" => Dict{String,Any}("type" => "point", "filled" => true, "size" => 60,
            "color" => "white", "stroke" => "#333", "strokeWidth" => 1.5),
        "encoding" => pt_enc,
    )
    isnothing(filter_expr) || (pt["transform"] = _ft())
    push!(layers, pt)
    layers
end

# Tag each summary row with `__single_x__`: does its drawing group (color × facet ×
# detail — the fields that split one line/area) collapse to a single x value? Such
# groups render nothing as area/line, so they get the glyph overlay instead. Returns
# whether ANY group is single-x — only then is tagging applied + the overlay added,
# so plots with no single-x group are emitted byte-identically to before. (`1liuv2o`.)
function _mark_single_x_groups!(summary, x_field, group_fields)
    counts = Dict{Any,Set{Any}}()
    for row in summary
        haskey(row, x_field) || continue
        key = Tuple(get(row, f, nothing) for f in group_fields)
        push!(get!(Set{Any}, counts, key), row[x_field])
    end
    any(length(xs) == 1 for xs in values(counts)) || return false
    for row in summary
        key = Tuple(get(row, f, nothing) for f in group_fields)
        row["__single_x__"] = length(get(counts, key, Set{Any}())) == 1
    end
    true
end
# A `bands=` table's rows still held as its columns: the same groups and marks,
# read from and written as columns (every row has every key).
function _mark_single_x_groups!(t::_TableRows, x_field, group_fields)
    isnothing(_columns_if_unbuilt(t)) && return _mark_single_x_groups!(_rows!(t), x_field, group_fields)
    xs = _column_values(t, x_field)
    isnothing(xs) && return false
    gcols = [_column_values(t, f) for f in group_fields]
    at(c, i) = _vl_safe(c[firstindex(c) + i - 1])
    keyof(i) = Tuple(isnothing(c) ? nothing : at(c, i) for c in gcols)
    counts = Dict{Any,Set{Any}}()
    for i in 1:t.n
        push!(get!(Set{Any}, counts, keyof(i)), at(xs, i))
    end
    any(length(s) == 1 for s in values(counts)) || return false
    _set_row_values!(t, "__single_x__", Bool[length(counts[keyof(i)]) == 1 for i in 1:t.n])
    true
end

function _ribbon_templates(x_field, x_label, y_label, median_col, band_cols;
        x_type, fixed_mark, show_line=true, detail_fields=String[])
    # range(...; length=1) rejects distinct endpoints, so a single band
    # gets a fixed mid-gradient opacity (mirrors the stroke_widths idiom
    # in _interval_to_vl above). Two-or-more bands keep the gradient.
    opacities = length(band_cols) == 1 ? [0.4] : range(0.2, 0.6, length=length(band_cols))

    detail_enc = if !isempty(detail_fields)
        length(detail_fields) == 1 ?
            Dict{String,Any}("field" => detail_fields[1], "type" => "nominal") :
            [Dict{String,Any}("field" => f, "type" => "nominal") for f in detail_fields]
    else
        nothing
    end

    # NOTE: x is emitted continuous (`x_type`: quantitative, or temporal for a date/time
    # column) on every band (area) + line layer below, and we deliberately do NOT sort
    # `summary` by x or set an `order`/`sort` — Vega-Lite orders a line/area mark's vertices
    # by the continuous positional field by default (both types compile to the same x sort).
    # So `summary` row order is immaterial to the lines (compute path = the order the rows
    # bring each group, `_group_indices`; bands= path = native table order). Don't "fix" the unsorted summary or drop this reliance without adding an
    # explicit x `sort`, or lines scribble (verified fleet-wide + the TreeArrays interop, 2026-07).
    template_layers = Dict{String,Any}[]
    for (i, (lo_col, hi_col)) in enumerate(band_cols)
        x_enc = Dict{String,Any}("field" => x_field, "type" => x_type)
        x_label != x_field && (x_enc["title"] = x_label)
        enc = Dict{String,Any}(
            "x" => x_enc,
            "y" => Dict{String,Any}("field" => lo_col, "type" => "quantitative", "title" => y_label),
            "y2" => Dict{String,Any}("field" => hi_col),
        )
        !isnothing(detail_enc) && (enc["detail"] = deepcopy(detail_enc))
        mark = merge(Dict{String,Any}("type" => "area", "opacity" => opacities[i], "line" => false), fixed_mark)
        push!(template_layers, Dict{String,Any}("mark" => mark, "encoding" => enc,
            _AOV_INTERVAL => true))
    end
    if show_line
        line_x_enc = Dict{String,Any}("field" => x_field, "type" => x_type)
        x_label != x_field && (line_x_enc["title"] = x_label)
        line_enc = Dict{String,Any}(
            "x" => line_x_enc,
            "y" => Dict{String,Any}("field" => median_col, "type" => "quantitative", "title" => y_label),
        )
        !isnothing(detail_enc) && (line_enc["detail"] = deepcopy(detail_enc))
        line_mark = merge(Dict{String,Any}("type" => "line", "strokeWidth" => 2), fixed_mark)
        push!(template_layers, Dict{String,Any}("mark" => line_mark, "encoding" => line_enc))
    end

    template_layers
end

function _ribbon_to_vl(
    summary::AbstractVector{<:AbstractDict{String}},
    x_field::String, x_label::String, y_label::String,
    median_col::String,
    band_cols::Vector{Tuple{String,String}};
    x_type::String,
    color_field::Union{String,Nothing}=nothing,
    color_label::Union{String,Nothing}=nothing,
    color_sort=nothing,
    detail_fields::Vector{String}=String[],
    facet=nothing, show_line::Bool=true, is_sublayer::Bool=false,
    band_labels::Union{Vector{String},Nothing}=nothing,
    stated=nothing,
    single_x_glyph::Bool=true, facet_fields::Vector{String}=String[],
    fixed_color=nothing, data=nothing, on_marked_rows=nothing
)
    # `data`: the dataset when it is not `summary` itself (a `bands=` table's
    # own rows, `data_to_vl`), and `on_marked_rows` is called when the single-x
    # glyph below marks `summary`'s rows in Julia.
    summary_data = something(data, Dict{String,Any}("values" => summary))
    # A fixed `visual(; color=…)` colours every ribbon mark. A colour mapping
    # wins, as it does for plain marks (Vega-Lite encoding over mark property,
    # AoG mapping over visual attribute), so a coloured ribbon is unchanged.
    fixed_mark = isnothing(color_field) ? _fixed_color_mark_props(fixed_color) : Dict{String,Any}()
    template_layers = _ribbon_templates(x_field, x_label, y_label, median_col, band_cols;
        x_type, fixed_mark, show_line, detail_fields)
    for unit in template_layers
        unit["_lr_layer"] = true
    end

    layers = Dict{String,Any}[]
    if !isnothing(color_field)
        color_enc = Dict{String,Any}("field" => color_field, "type" => "nominal")
        !isnothing(color_label) && color_label != color_field && (color_enc["title"] = color_label)
        # A sorter on the colour selector orders the legend and palette, as on
        # the interval analyses (whose drawing a ribbon's interval view is).
        _set_sort!(color_enc, color_sort)
        # A `presorted` colour keeps the groups in the order the rows bring them;
        # its `"sort": null` follows the order of these layers.
        color_vals = unique(_field_values(summary, color_field))
        color_sort isa _DataOrder || sort!(color_vals)
        # Each group's layers carry `_lr_group`, so the runtime can add the
        # layers of a group that rows sent later bring (`AoV._regroupRibbons`).
        # With no group yet (an incremental plot's empty first render) the
        # template layers stand in, unfiltered and tagged `_lr_proto`: they
        # give the plot its dataset and are what the first groups copy.
        # The layers paint by kind: every group's outer band, then each
        # narrower band, then every median line, so no group's band covers
        # another group's line, and every group's narrower band sits above
        # every wider one. Within a kind the groups paint in colour order (one
        # filtered layer per group, `87465a0`). This is the order `sdraw`'s
        # Band/Lines layers paint, and the runtime's `_ribbonGroupLayers`
        # keeps it (snag `coloured-linerib-16df559b`, decision `05w7kaw`).
        for tl in template_layers
            for gval in color_vals
                filter_expr = "datum[$(_vl_json(color_field))] === $(_vl_json(gval))"
                gl = deepcopy(tl)
                gl["transform"] = [Dict{String,Any}("filter" => filter_expr)]
                gl["encoding"]["color"] = copy(color_enc)
                gl["_lr_group"] = gval
                push!(layers, gl)
            end
        end
        if isempty(color_vals)
            for tl in template_layers
                gl = deepcopy(tl)
                gl["encoding"]["color"] = copy(color_enc)
                gl["_lr_proto"] = true
                push!(layers, gl)
            end
        end
    else
        append!(layers, template_layers)
    end

    # M2 single-x overlay: any group (color × facet × detail) that collapses to one x
    # renders nothing as area/line, so overlay a pointinterval glyph scoped to just
    # those rows via a `__single_x__` filter. Multi-x groups keep their ribbon; only
    # single-x groups become visible. Opt out with `single_x_glyph=false`. Subsumes the
    # old whole-plot fallback: an all-single-x plot is every group being single-x. The
    # glyph layers are intentionally NOT `_lr_layer`-tagged, so the interactive legend
    # rebuild (js_runtime `_aov.lineribbon`) preserves them untouched. (`1liuv2o`.)
    if single_x_glyph
        group_fields = String[]
        !isnothing(color_field) && push!(group_fields, color_field)
        append!(group_fields, facet_fields)
        append!(group_fields, detail_fields)
        if _mark_single_x_groups!(summary, x_field, group_fields)
            isnothing(on_marked_rows) || on_marked_rows()
            append!(layers, _ribbon_glyph_layers(x_field, x_label, y_label, median_col, band_cols;
                x_type, color_field, color_label, color_sort, filter_expr="datum.__single_x__", fixed_mark))
        end
    end

    _add_analysis_tooltips!(layers, _ribbon_tooltips(x_field, x_label, median_col, color_field, band_cols, band_labels;
        x_type, color_label, y_label, stated); estimate=(median_col, band_cols[1]...))

    spec = Dict{String,Any}("data" => summary_data, "layer" => layers)
    if !isnothing(color_field)
        aov = get!(Dict{String,Any}, spec, "_aov")
        aov["lineribbon"] = Dict{String,Any}("templateLayers" => template_layers)
    end
    if !is_sublayer
        spec["\$schema"] = VL_SCHEMA
    end
    _wrap_with_facet!(spec, facet)
    spec
end

# The user-facing constructor name, for messages about a ribbon layer.
_ribbon_name(a) = a.show_line ? "lineribbon()" : "ribbon()"

# The analysis as a consumer spells it, for messages.
_tidybayes_name(::PointIntervalAnalysis) = "pointinterval()"
_tidybayes_name(::PrecomputedIntervalAnalysis) = "pointinterval(bands=…)"
_tidybayes_name(::GradientIntervalAnalysis) = "gradient_interval()"
_tidybayes_name(::DotIntervalAnalysis) = "dotinterval()"
_tidybayes_name(a::LineRibbonAnalysis) = _ribbon_name(a)
_tidybayes_name(::PredictiveHistogramAnalysis) = "ppc_histogram()"
_tidybayes_name(a::PrecomputedRibbonAnalysis) = (a.show_line ? "lineribbon" : "ribbon") * "(bands=…)"
_tidybayes_name(a::TidybayesAnalysis) = string(nameof(typeof(a)))

# One target spans the whole bin, including when every count is zero.
# Keep the median exact (integer or half-integer) and round each interval
# independently using the same precision and locale as other ribbons.
function _histogram_hover(x_label, bands, labels, last_edge)
    tips = Dict{String,Any}[
        _tooltip_entry("bin", "nominal", "Bin"),
        Dict("field" => "observed", "type" => "quantitative", "title" => "Observed", "format" => ",.0f"),
        Dict("field" => "median", "type" => "quantitative", "title" => "Predictive median", "format" => ",.1~f")]
    enc = Dict{String,Any}(
        "x" => Dict{String,Any}("field" => "left", "type" => "quantitative", "title" => x_label),
        "x2" => Dict{String,Any}("field" => "right"), "tooltip" => tips, "opacity" => Dict{String,Any}("value" => 0))
    bin = "'[' + datum.left + ', ' + datum.right + (datum.right === $last_edge ? ']' : ')')"
    hover = Dict{String,Any}("mark" => "rect", "encoding" => enc,
        "transform" => Any[Dict("calculate" => bin, "as" => "bin")])
    for (i, ((lo, hi), label)) in enumerate(zip(bands, labels))
        field = "__aov_interval_$i"
        _push_estimate!(hover, "median", lo, hi; field, count_bounds=true)
        push!(tips, _tooltip_entry(field, "nominal", label))
    end
    hover
end

function analysis_to_vl(a::PredictiveHistogramAnalysis, layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_label, y_label = _field_label.(layer.positional)
    last_edge = _vl_json(last(Tables.getcolumn(table, :right)))
    bands = [(string(lo), string(hi)) for (lo, hi) in a.bands]
    fixed_mark = _fixed_color_mark_props(_analysis_fixed_color(layer, "ppc_histogram()"))
    layers = _ribbon_templates("edge", x_label, y_label, "median", bands;
        x_type="quantitative", fixed_mark)

    # Draw the dashed median last so a coincident observation remains
    # visible through the gaps. Use the same legends as visual(label=…).
    prediction = pop!(layers)
    labels = [string(_ppc_width_label(p), " interval") for p in a.probs]
    for (band, label) in zip(layers, labels)
        band["_aov_label"] = label
        # Keep the short dashes visible over the overlapping fills.
        band["mark"]["opacity"] *= 0.4
    end
    observed = deepcopy(prediction)
    observed["encoding"]["y"]["field"] = "observed"
    observed["mark"] = Dict{String,Any}("type" => "line", "strokeWidth" => 2, "style" => _AOV_INK)
    observed["_aov_label"] = "Observed"
    prediction["mark"]["strokeDash"] = [6, 4]
    prediction["_aov_label"] = "Predictive median"
    push!(layers, observed, prediction)

    # Step after each left edge. Only the last bin contributes its right
    # edge too, closing the path without a synthetic row in the exported data.
    for unit in layers
        unit["mark"]["interpolate"] = "step-after"
        unit["encoding"]["y"]["scale"] = Dict{String,Any}("zero" => true)
        # A nearest-vertex readout would report the next bin for half
        # of every step. Only the bin targets below own the pointer.
        _mark_passive!(unit)
        unit["transform"] = Any[
            Dict("fold" => ["left", "right"], "as" => ["side", "edge"]),
            Dict("filter" => "datum.side === 'left' || datum.right === $last_edge")]
    end
    push!(layers, _histogram_hover(x_label, bands, labels, last_edge))
    Dict{String,Any}("data" => data_to_vl(table), "layer" => layers)
end

function analysis_to_vl(a::LineRibbonAnalysis, layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "x"
    x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "x"
    y_field = length(layer.positional) >= 2 ? _field_name(layer.positional[2]) : "y"
    y_label = length(layer.positional) >= 2 ? _field_label(layer.positional[2]) : "y"
    group_field = haskey(layer.named, :group) ? _field_name(layer.named[:group]) : "draw"
    color_field = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
    color_label = haskey(layer.named, :color) ? _field_label(layer.named[:color]) : nothing
    color_sort = haskey(layer.named, :color) ? _encoding_sort(layer.named[:color]) : nothing
    facet, facet_fields = _extract_facet_info(layer)

    detail_strs = string.(a.detail_fields)
    summary = compute_ribbon_summary(table, x_field, y_field, group_field, a.probs; color_field, facet_fields, detail_fields=detail_strs)

    sorted_probs = sort(a.probs, rev=true)
    band_cols = Tuple{String,String}[(_vl_prob_field("lo", p), _vl_prob_field("hi", p)) for p in sorted_probs]
    band_labels = String["$(round(Int, p*100))%" for p in sorted_probs]

    _ribbon_to_vl(summary, x_field, x_label, y_label, "__median__", band_cols;
        x_type=_ribbon_x_type(Tables.getcolumn(table, Symbol(x_field))),
        color_field, color_label, color_sort, detail_fields=detail_strs,
        facet, show_line=a.show_line, is_sublayer, band_labels,
        single_x_glyph=a.single_x_glyph, facet_fields,
        fixed_color=_analysis_fixed_color(layer, _ribbon_name(a)))
end

function analysis_to_vl(a::PrecomputedRibbonAnalysis, layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : error("Pre-aggregated lineribbon requires at least one positional mapping (x)")
    x_label = _field_label(layer.positional[1])
    length(layer.positional) >= 2 || error("Pre-aggregated lineribbon requires a second positional mapping (median column)")
    median_col = _field_name(layer.positional[2])
    y_label = _field_label(layer.positional[2])
    haskey(layer.named, :group) && error("Pre-aggregated lineribbon (bands=...) should not have group= in mapping — data is already aggregated")
    color_field = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
    color_label = haskey(layer.named, :color) ? _field_label(layer.named[:color]) : nothing
    color_sort = haskey(layer.named, :color) ? _encoding_sort(layer.named[:color]) : nothing
    facet, facet_fields = _extract_facet_info(layer)
    detail_strs = string.(a.detail_fields)

    col_names = Set(string.(Tables.columnnames(table)))
    x_field in col_names || error("Pre-aggregated lineribbon: x column \"$x_field\" not found in table. Available: $(sort(collect(col_names)))")
    median_col in col_names || error("Pre-aggregated lineribbon: median column \"$median_col\" not found in table. Available: $(sort(collect(col_names)))")
    for (lo, hi) in a.bands
        los, his = string(lo), string(hi)
        los in col_names || error("Pre-aggregated lineribbon: band column \"$los\" not found in table. Available: $(sort(collect(col_names)))")
        his in col_names || error("Pre-aggregated lineribbon: band column \"$his\" not found in table. Available: $(sort(collect(col_names)))")
    end

    # The dataset is the table's own rows, written as a plain layer's
    # (`data_to_vl`): a page fills it by name, reads it from an address or binds
    # it to the browser's columns. The single-x glyph marks these rows in Julia
    # (`__single_x__`), which rows a page sends lack, so a named or addressed
    # table is refused then; a bound one is refused at render (`_bound_dataset`).
    rows = data_to_vl(table)
    values = get(rows, "values", nothing)
    summary = values isa AbstractVector{<:AbstractDict{String}} ? values : table_to_rows(table)
    band_cols = Tuple{String,String}[(string(first(b)), string(last(b))) for b in a.bands]
    marked() = _refuse_by_url(table, "$(_tidybayes_name(a)) marks its rows in Julia (`__single_x__`) when a " *
        "group sits at a single x, for that group's point-and-interval glyph (`single_x_glyph=false` leaves " *
        "them as given)")

    _ribbon_to_vl(summary, x_field, x_label, y_label, median_col, band_cols;
        x_type=_ribbon_x_type(Tables.getcolumn(table, Symbol(x_field))),
        color_field, color_label, color_sort, detail_fields=detail_strs,
        facet, show_line=a.show_line, is_sublayer,
        stated=(; a.probs, a.point),
        single_x_glyph=a.single_x_glyph, facet_fields,
        fixed_color=_analysis_fixed_color(layer, _ribbon_name(a)),
        data=rows, on_marked_rows=marked)
end

function analysis_to_vl(a::DotIntervalAnalysis, layer::Layer; is_sublayer=false)
    (; table, value_field, value_label, group_field, group_label, group_sort,
       color_field, color_label, color_sort, dodge_field, dodge_sort,
       marker_field, marker_label, marker_sort, facet, facet_fields) = _extract_interval_fields(layer, a.orientation)
    ax = _interval_axes(a.orientation)
    detail_strs = string.(a.detail_fields)
    _add_interval_detail_fields!(detail_strs, group_field, color_field, facet_fields,
                                 marker_field, dodge_field)

    vals = Tables.getcolumn(table, Symbol(value_field))
    key_fields = String[f for f in [group_field, color_field, facet_fields..., detail_strs...] if !isnothing(f)]
    idx_groups = _group_indices(_key_columns(table; fields=key_fields), length(vals))

    # Quantile dots, each row its keys and then its quantile (`compute_interval_summary`)
    dot_rows = _Row[]
    for (key, idxs) in idx_groups
        v = sort!(vals[idxs])
        n = length(v)
        ki_base = 0
        gk = isnothing(group_field) ? nothing : key[ki_base += 1]
        ck = isnothing(color_field) ? nothing : key[ki_base += 1]
        for i in 1:a.n_dots
            q = quantile(v, (i - 0.5) / a.n_dots; sorted=true)
            row = _Row()
            !isnothing(gk) && (row[group_field] = gk)
            !isnothing(ck) && (row[color_field] = ck)
            ki = ki_base
            for ff in facet_fields
                row[ff] = key[ki += 1]
            end
            for ff in detail_strs
                row[ff] = key[ki += 1]
            end
            row["quantile"] = q
            push!(dot_rows, row)
        end
    end

    summary = compute_interval_summary(table, value_field, group_field, a.probs, a.point; color_field, facet_fields, detail_fields=detail_strs)
    offset_field, offset_sort = _interval_offset(summary, group_field, color_field, facet_fields,
                                                 dodge_field, dodge_sort, color_sort)
    # A fixed colour paints the dots and the rules, replacing the rules' default ink.
    fixed_mark = _interval_fixed_mark(layer, "dotinterval()", color_field)

    # Dot layer
    dot_enc = Dict{String,Any}(
        ax.value_axis => Dict{String,Any}("field" => "quantile", "type" => "quantitative", "title" => value_label,
                                           "bin" => Dict{String,Any}("maxbins" => 40)),
        "size" => Dict{String,Any}("aggregate" => "count", "legend" => nothing),
    )
    _add_group_color_encoding!(dot_enc, group_field, color_field, ax.group_axis, ax.offset_key;
                                group_label, color_label, show_axis_title=false,
                                group_sort, color_sort, offset_field, offset_sort,
                                group_color=isempty(fixed_mark))

    layers = Dict{String,Any}[
        Dict{String,Any}(
            "data" => Dict{String,Any}("values" => dot_rows),
            "mark" => merge(Dict{String,Any}("type" => "circle", "opacity" => 0.6, "size" => 30), fixed_mark),
            "encoding" => dot_enc,
        )
    ]

    # Interval sublayers
    sorted_probs = sort(a.probs, rev=true)
    stroke_widths = length(sorted_probs) == 1 ? [5.0] : range(1.5, 5, length=length(sorted_probs))
    interval_layers = Dict{String,Any}[]
    for (i, prob) in enumerate(sorted_probs)
        enc = Dict{String,Any}(
            ax.value_axis => Dict{String,Any}("field" => _vl_prob_field("lo", prob), "type" => "quantitative"),
            ax.value2_axis => Dict{String,Any}("field" => _vl_prob_field("hi", prob)),
        )
        _add_group_color_encoding!(enc, group_field, color_field, ax.group_axis, ax.offset_key;
                                    group_label, color_label, group_sort, color_sort,
                                    offset_field, offset_sort, group_color=isempty(fixed_mark))
        rule_color = isempty(fixed_mark) ? Dict{String,Any}("style" => _AOV_INK) : fixed_mark
        push!(interval_layers, Dict{String,Any}(
            "mark" => merge(Dict{String,Any}("type" => "rule", "strokeWidth" => stroke_widths[i]), rule_color),
            "encoding" => enc, _AOV_INTERVAL => true,
        ))
    end

    push!(interval_layers, _interval_point_layer(group_field, ax.group_axis, ax.offset_key;
                                                   value_axis=ax.value_axis,
                                                   group_sort, offset_field, offset_sort,
                                                   marker_field, marker_label, marker_sort,
                                                   size=50, color="white"))
    _add_analysis_tooltips!(interval_layers, _interval_tooltips(value_label, group_field, color_field, a.probs;
        group_label, color_label, point=a.point); estimate=_interval_estimate("__point__", a.probs))

    push!(layers, Dict{String,Any}(
        "data" => Dict{String,Any}("values" => summary),
        "layer" => interval_layers,
    ))

    spec = Dict{String,Any}("layer" => layers)
    if !is_sublayer
        spec["\$schema"] = VL_SCHEMA
        # The dots and the summary are two tables, each on its own layer, and a
        # facet splits only the data its layers inherit: merge them into the
        # facet's one table (`_facet_source!`). A sublayer keeps them, since
        # `layers_to_vl` merges them with its sibling layers' tables.
        if !isempty(facet)
            merged, seen = AbstractDict{String,Any}[], Dict{UInt,String}()
            for l in layers
                vals = pop!(l, "data")["values"]
                _facet_source_filter!(l, _facet_source!(merged, seen, vals))
            end
            spec["data"] = Dict{String,Any}("values" => merged)
        end
    end
    _wrap_with_facet!(spec, facet)
    spec
end

"""
    _unstack_area!(encoding)

Set `stack: null` on a density area's `y` encoding. Applied to **every** density
area — faceted, unfaceted, ridgeline — for two independent reasons.

**Densities overlay, they do not stack.** A Vega-Lite `area` mark with a
quantitative `y` and a nominal `color` stacks by default, so a colour-grouped
`density()` drew each group resting on the one below it. AlgebraOfGraphics and
Makie overlay them, and AoV's own `opacity: 0.4` on the mark only means anything
if the curves are expected to overlap. User decision `1ceow72` — *unstack, match
AlgebraOfGraphics/Makie*.

**Stacking also silently globalizes a preaggregated grid** — measured, not
defensive. Stacking pulls in an **impute** step that pads every series out to the
UNION of all series' x values, and that impute runs in the main dataflow, i.e.
before the facet split. So each panel came back with its own 200 real points plus
200 zero-density points covering every other panel's range: per-group extents
computed in Julia, then thrown away by Vega-Lite one step later. With
`stack: null` the panels measure 200 points over exactly their own `[min, max]`.

The second reason makes this **mandatory** on the preaggregated path; the first
makes it correct everywhere else.
"""
_unstack_area!(encoding::Dict{String,Any}) = (encoding["y"]["stack"] = nothing; encoding)

# Ridgeline: `y=` on `density()` already claims the facet operator (one panel per
# level). Vega-Lite cannot nest two facet operators, so a sibling col=/row=/layout=
# has nowhere to go; say so instead of dropping it silently. The static path
# (`_ridgeline_rows`) draws the same panels and drops the same facets.
function _warn_ridgeline_facets(layer::Layer)
    dropped = [k for k in (:col, :row, :layout) if haskey(layer.named, k)]
    isempty(dropped) && return nothing
    @warn "AlgebraOfVega: density() ignores $(join(("`$k=`" for k in dropped), ", ")) when `y=$(_field_name(layer.named[:y]))` is given — `y=` already claims the facet operator (one panel per level) and Vega-Lite cannot nest two. Drop `y=` to facet by the other channel instead." maxlog=1
end

function density_to_vl(layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "value"
    x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "value"
    y_field = haskey(layer.named, :y) ? _field_name(layer.named[:y]) : nothing

    # `col=`/`row=`/`layout=` — the same facet operator every other analysis uses.
    # Leaving these unread emitted a FLAT spec with a groupby-less density
    # transform, i.e. one KDE pooled over every panel's rows: a plausible-looking
    # wrong plot rather than an empty or failing one.
    facet, facet_fields = _extract_facet_info(layer)

    vis = extract_visual(layer)
    opacity = 0.4
    if !isnothing(vis)
        attrs = vis.attributes
        if haskey(attrs, :opacity)
            opacity = attrs[:opacity]
        end
    end

    if !isnothing(y_field)
        _warn_ridgeline_facets(layer)
        # Julia-side KDE, one curve per ridgeline level. The VL `density` transform
        # this replaces was NOT merely coarse here — it was wrong: with a single
        # inner sublayer Vega-Lite hoists the transform above the facet split, and
        # since it also drops every field not in `groupby`, the level field was gone
        # by the time the facet wanted to partition on it. Measured (headless Vega,
        # two levels): ONE panel, carrying one KDE pooled over both levels. The
        # halfeye/raincloud gallery entries escape this only because
        # `_faceted_layers_to_vl` gives them several inner sublayers, which forces
        # Vega-Lite to scope the transform per panel instead.
        dens_layer = Dict{String,Any}(
            "mark" => Dict{String,Any}("type" => "area", "orient" => "vertical", "opacity" => opacity),
            "encoding" => Dict{String,Any}(
                "x" => Dict{String,Any}("field" => "val", "type" => "quantitative", "title" => x_label),
                "y" => Dict{String,Any}("field" => "dens", "type" => "quantitative", "title" => nothing, "axis" => nothing),
            ),
        )
        _unstack_area!(dens_layer["encoding"])
        if isnothing(table)
            # No data to preaggregate from — leave the transform in so the spec is
            # still a valid density against whatever data is supplied downstream.
            dens_layer["transform"] = [Dict{String,Any}("density" => x_field, "as" => ["val", "dens"])]
            outer_data = nothing
        else
            _refuse_by_url(table, "density() with `y=` computes its curves in Julia")
            outer_data = Dict{String,Any}("values" =>
                compute_density_summary(table, x_field; group_fields=[y_field]))
        end
        spec = Dict{String,Any}(
            "facet" => Dict{String,Any}("field" => y_field, "type" => "nominal",
                                         "header" => Dict{String,Any}("title" => nothing, "labelFontSize" => 14)),
            "columns" => 1,
            "spec" => Dict{String,Any}(
                "width" => 500, "height" => 60,
                "layer" => [dens_layer],
            ),
        )
        !isnothing(outer_data) && (spec["data"] = outer_data)
        if !is_sublayer
            spec["\$schema"] = VL_SCHEMA
        end
        return spec
    else
        # Check for color grouping
        color_field = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
        color_label = haskey(layer.named, :color) ? _field_label(layer.named[:color]) : nothing
        # Grouping key: colour first, then the facet fields, deduped —
        # `mapping(:v; col=:p, color=:p)` is a normal spelling and VL rejects a
        # repeated `groupby` field.
        groupby = String[]
        !isnothing(color_field) && push!(groupby, color_field)
        for ff in facet_fields
            ff in groupby || push!(groupby, ff)
        end

        encoding = Dict{String,Any}(
            "x" => Dict{String,Any}("field" => "val", "type" => "quantitative", "title" => x_label),
            "y" => Dict{String,Any}("field" => "dens", "type" => "quantitative", "title" => nothing, "axis" => nothing),
        )
        if !isnothing(color_field)
            color_enc = Dict{String,Any}("field" => color_field, "type" => "nominal")
            !isnothing(color_label) && color_label != color_field && (color_enc["title"] = color_label)
            encoding["color"] = color_enc
        end
        _unstack_area!(encoding)

        spec = Dict{String,Any}(
            "mark" => Dict{String,Any}("type" => "area", "orient" => "vertical", "opacity" => opacity),
            "encoding" => encoding,
        )
        # FACETED → preaggregate in Julia; UNFACETED → keep the VL transform.
        #
        # The transform's `groupby` splits the KDEs correctly but the *extent* is
        # computed once over the whole dataset, so every panel samples one shared
        # grid. On a shared axis that is only coarse; on panels it is the bug the
        # facet was for — measured, two groups on `N(0,1)` and `N(1000,50)` both
        # span `[-2.62, 1136.16]`, and `resolve.scale.x = independent` does not help
        # because the extent lives in the data, not the scale.
        #
        # Unfaceted stays on the transform deliberately: one shared axis wants one
        # shared extent, and the curve keeps recomputing live under a brush
        # selection or `update_data`, which precomputed rows cannot do.
        if !isempty(facet) && !isnothing(table)
            _refuse_by_url(table, "A faceted density() computes its curves in Julia")
            spec["data"] = Dict{String,Any}("values" =>
                compute_density_summary(table, x_field; group_fields=groupby))
        else
            density_transform = Dict{String,Any}("density" => x_field, "as" => ["val", "dens"])
            !isempty(groupby) && (density_transform["groupby"] = groupby)
            spec["transform"] = [density_transform]
            !isnothing(table) && (spec["data"] = data_to_vl(table))
        end
        if !is_sublayer
            spec["\$schema"] = VL_SCHEMA
        end
        _wrap_with_facet!(spec, facet)
        return spec
    end
end

# A band's rows for one colour: the colour first, as the key it is, then the
# band's own columns (`compute_interval_summary`); the colour's value wins a
# column of the same name. Without a colour, the rows as they are.
_keyed_rows(rows, _, ::Nothing) = rows
_keyed_rows(rows, field, value) = [_Row(field => value, (k => v for (k, v) in row if k != field)...) for row in rows]

"""
    compute_linear_ci(xs, ys; npoints=200, interval=:confidence, level=0.95,
                      dropcollinear=false)

Adapt GLM's linear fit and Student-t confidence or prediction intervals to
Vega-Lite rows with fields x, y_hat, y_lo, y_hi.
"""
function compute_linear_ci(xs::AbstractVector, ys::AbstractVector;
                           npoints=200, interval=:confidence, level=0.95,
                           dropcollinear=false)
    npoints >= 2 || throw(ArgumentError("linear() bands require npoints ≥ 2"))
    0 < level < 1 || throw(ArgumentError("linear() bands require 0 < level < 1"))
    model = GLM.lm(hcat(ones(length(xs)), xs), ys; dropcollinear)
    GLM.dof_residual(model) > 0 || throw(ArgumentError(
        "linear() bands require positive residual degrees of freedom in every group"))
    xgrid = range(minimum(xs), maximum(xs); length=npoints)
    band = GLM.predict(model, hcat(ones(npoints), xgrid); interval, level)
    [_Row("x" => x, "y_hat" => y, "y_lo" => lo, "y_hi" => hi)
     for (x, y, lo, hi) in zip(xgrid, band.prediction, band.lower, band.upper)]
end

"""
    linear_to_vl(layer; is_sublayer=false)

Translate AoG's `linear()` to Vega-Lite's `regression` transform + line mark.
When `interval` is set, computes GLM intervals in Julia and renders as area+y2.
"""
function linear_to_vl(layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "x"
    x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "x"
    y_field = length(layer.positional) >= 2 ? _field_name(layer.positional[2]) : "y"
    y_label = length(layer.positional) >= 2 ? _field_label(layer.positional[2]) : "y"
    color_field = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
    color_label = haskey(layer.named, :color) ? _field_label(layer.named[:color]) : nothing
    analysis = extract_transformation(layer, LinearAnalysis)
    interval = _resolved_band_interval(analysis)
    has_band = !isnothing(interval)

    reg_transform = Dict{String,Any}(
        "regression" => y_field,
        "on" => x_field,
        "method" => "linear",
    )
    if !isnothing(color_field)
        reg_transform["groupby"] = [color_field]
    end

    x_enc = Dict{String,Any}("field" => x_field, "type" => "quantitative")
    x_label != x_field && (x_enc["title"] = x_label)
    y_enc = Dict{String,Any}("field" => y_field, "type" => "quantitative")
    y_label != y_field && (y_enc["title"] = y_label)
    encoding = Dict{String,Any}("x" => x_enc, "y" => y_enc)
    line_mark = Dict{String,Any}("type" => "line")
    if !isnothing(color_field)
        color_enc = Dict{String,Any}("field" => color_field, "type" => "nominal")
        !isnothing(color_label) && color_label != color_field && (color_enc["title"] = color_label)
        encoding["color"] = color_enc
    else
        line_mark["color"] = "firebrick"
    end

    line_layer = Dict{String,Any}(
        "mark" => line_mark,
        "transform" => [reg_transform],
        "encoding" => encoding,
    )

    if has_band && !isnothing(table)
        xs_all = Tables.getcolumn(table, Symbol(x_field))
        ys_all = Tables.getcolumn(table, Symbol(y_field))
        colors = isnothing(color_field) ? nothing : Tables.getcolumn(table, Symbol(color_field))
        color_keys = isnothing(colors) ? [nothing] : sort(unique(colors))

        ci_rows = _Row[]
        for ck in color_keys
            mask = isnothing(colors) ? trues(length(xs_all)) : [c == ck for c in colors]
            ci = compute_linear_ci(xs_all[mask], ys_all[mask]; interval,
                level=analysis.level, npoints=analysis.npoints,
                dropcollinear=analysis.dropcollinear)
            append!(ci_rows, _keyed_rows(ci, color_field, ck))
        end

        band_x_enc = Dict{String,Any}("field" => "x", "type" => "quantitative")
        x_label != x_field && (band_x_enc["title"] = x_label)
        band_y_enc = Dict{String,Any}("field" => "y_lo", "type" => "quantitative")
        y_label != y_field && (band_y_enc["title"] = y_label)
        band_enc = Dict{String,Any}(
            "x" => band_x_enc,
            "y" => band_y_enc,
            "y2" => Dict{String,Any}("field" => "y_hi"),
        )
        band_mark = Dict{String,Any}("type" => "area", "opacity" => 0.2, "line" => false)
        if !isnothing(color_field)
            color_enc = Dict{String,Any}("field" => color_field, "type" => "nominal")
            !isnothing(color_label) && color_label != color_field && (color_enc["title"] = color_label)
            band_enc["color"] = color_enc
        end
        band_layer = Dict{String,Any}(
            "mark" => band_mark,
            "encoding" => band_enc,
            "data" => Dict{String,Any}("values" => ci_rows),
            _AOV_INTERVAL => true,
        )
        spec = Dict{String,Any}("layer" => [band_layer, line_layer])
    else
        spec = line_layer
    end

    if !isnothing(table)
        spec["data"] = data_to_vl(table)
    end
    spec
end

"""
    compute_smooth_ci(xs, ys; bandwidth=0.75, npoints=100, level=0.95)

Compute a local smoothing confidence band using a moving-window approach.
At each grid point, uses a weighted local mean +/- t*SE within the bandwidth window.
"""
function compute_smooth_ci(xs::AbstractVector, ys::AbstractVector; bandwidth=0.75, npoints=100, level=0.95)
    n = length(xs)
    xmin, xmax = minimum(xs), maximum(xs)
    xrange = xmax - xmin
    half_w = bandwidth * xrange / 2
    xgrid = range(xmin, xmax, length=npoints)
    alpha = 1 - level
    z = alpha < 0.01 ? 2.576 : alpha < 0.05 ? 1.96 : alpha < 0.10 ? 1.645 : 1.28

    rows = _Row[]
    for xp in xgrid
        # Tricube weights
        weights = Float64[]
        vals = Float64[]
        for (xi, yi) in zip(xs, ys)
            u = abs(xi - xp) / half_w
            if u < 1
                w = (1 - u^3)^3
                push!(weights, w)
                push!(vals, yi)
            end
        end
        nw = length(vals)
        if nw < 3
            continue
        end
        tw = sum(weights)
        wmean = sum(w*v for (w,v) in zip(weights, vals)) / tw
        wvar = sum(w*(v - wmean)^2 for (w,v) in zip(weights, vals)) / tw
        se = sqrt(wvar / nw)
        push!(rows, _Row("x" => xp, "y_hat" => wmean, "y_lo" => wmean - z*se, "y_hi" => wmean + z*se))
    end
    rows
end

"""
    smooth_to_vl(layer; is_sublayer=false)

Translate AoG's `smooth()` to Vega-Lite's `loess` transform + line mark.
When `interval` is set, computes smooth CI in Julia and renders as area+y2.
"""
function smooth_to_vl(layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "x"
    x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "x"
    y_field = length(layer.positional) >= 2 ? _field_name(layer.positional[2]) : "y"
    y_label = length(layer.positional) >= 2 ? _field_label(layer.positional[2]) : "y"
    color_field = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
    color_label = haskey(layer.named, :color) ? _field_label(layer.named[:color]) : nothing
    analysis = extract_transformation(layer, SmoothAnalysis)
    bandwidth = !isnothing(analysis) ? analysis.span : 0.75
    has_band = !isnothing(_resolved_band_interval(analysis))

    loess_transform = Dict{String,Any}(
        "loess" => y_field,
        "on" => x_field,
        "bandwidth" => bandwidth,
    )
    if !isnothing(color_field)
        loess_transform["groupby"] = [color_field]
    end

    x_enc = Dict{String,Any}("field" => x_field, "type" => "quantitative")
    x_label != x_field && (x_enc["title"] = x_label)
    y_enc = Dict{String,Any}("field" => y_field, "type" => "quantitative")
    y_label != y_field && (y_enc["title"] = y_label)
    encoding = Dict{String,Any}("x" => x_enc, "y" => y_enc)
    line_mark = Dict{String,Any}("type" => "line")
    if !isnothing(color_field)
        color_enc = Dict{String,Any}("field" => color_field, "type" => "nominal")
        !isnothing(color_label) && color_label != color_field && (color_enc["title"] = color_label)
        encoding["color"] = color_enc
    else
        line_mark["color"] = "firebrick"
    end

    line_layer = Dict{String,Any}(
        "mark" => line_mark,
        "transform" => [loess_transform],
        "encoding" => encoding,
    )

    if has_band && !isnothing(table)
        level = !isnothing(analysis) && hasproperty(analysis, :level) ? analysis.level : 0.95
        xs_all = Tables.getcolumn(table, Symbol(x_field))
        ys_all = Tables.getcolumn(table, Symbol(y_field))
        colors = isnothing(color_field) ? nothing : Tables.getcolumn(table, Symbol(color_field))
        color_keys = isnothing(colors) ? [nothing] : sort(unique(colors))

        ci_rows = _Row[]
        for ck in color_keys
            mask = isnothing(colors) ? trues(length(xs_all)) : [c == ck for c in colors]
            ci = compute_smooth_ci(xs_all[mask], ys_all[mask]; bandwidth, level)
            append!(ci_rows, _keyed_rows(ci, color_field, ck))
        end

        band_x_enc = Dict{String,Any}("field" => "x", "type" => "quantitative")
        x_label != x_field && (band_x_enc["title"] = x_label)
        band_y_enc = Dict{String,Any}("field" => "y_lo", "type" => "quantitative")
        y_label != y_field && (band_y_enc["title"] = y_label)
        band_enc = Dict{String,Any}(
            "x" => band_x_enc,
            "y" => band_y_enc,
            "y2" => Dict{String,Any}("field" => "y_hi"),
        )
        band_mark = Dict{String,Any}("type" => "area", "opacity" => 0.2, "line" => false)
        if !isnothing(color_field)
            color_enc = Dict{String,Any}("field" => color_field, "type" => "nominal")
            !isnothing(color_label) && color_label != color_field && (color_enc["title"] = color_label)
            band_enc["color"] = color_enc
        end
        band_layer = Dict{String,Any}(
            "mark" => band_mark,
            "encoding" => band_enc,
            "data" => Dict{String,Any}("values" => ci_rows),
            _AOV_INTERVAL => true,
        )
        spec = Dict{String,Any}("layer" => [band_layer, line_layer])
    else
        spec = line_layer
    end

    if !isnothing(table)
        spec["data"] = data_to_vl(table)
    end
    spec
end

# The attributes that place and size a `BarPlot`'s bars. A bar analysis
# (`histogram()`, `frequency()`, `expectation()`) computes where its bars stand
# and how wide they are, so these are reported rather than applied.
const _ANALYSIS_BAR_GEOMETRY = (:direction, :fillto, :width, :gap, :dodge_gap)

# The Vega-Lite mark of an analysis AoG draws as a `BarPlot`: `"bar"` carrying
# the layer's fixed `visual(...)` attributes, lowered as a plain
# `visual(BarPlot; …)` layer's are (`_visual_mark`). So a fixed colour,
# `color=:ink` (the theme-following `aov-ink` style), `alpha`, `strokecolor` and
# `strokewidth` reach the bars, as AoG merges a `visual` term's attributes onto
# the analysis's bars (`histogram() * visual(; color, alpha)`). These emitters
# used to build `"bar"` from scratch, which dropped every fixed attribute
# without a word (snag `style-a-histogra-35b2da11`). A colour mapping still
# wins, as in AoG: an encoding beats a mark property. With no visual, or one
# setting only layer-wide attributes (`label`, `inspectable`), the mark stays
# the bare `"bar"`.
function _analysis_bar_mark(layer::Layer, analysis::AbstractString)
    vis = extract_visual(layer)
    isnothing(vis) && return "bar"
    geometry = filter(k -> haskey(vis.attributes, k), _ANALYSIS_BAR_GEOMETRY)
    isempty(geometry) || @warn "AlgebraOfVega: $analysis places and sizes its bars itself; ignoring $(join(("`$k`" for k in geometry), ", ")) from `visual(...)`." _id=(:aov_analysis_bar_geometry, analysis, geometry) maxlog=1
    _visual_mark(_without_attributes(Visual(BarPlot, vis.attributes, vis.target), geometry))
end

# Keep the source name until titles and tooltip overrides are final.
const _AOV_HISTOGRAM = "_aovHistogram"

"""
    histogram_to_vl(layer; is_sublayer=false)

Translate AoG's `histogram()` to Vega-Lite's bar mark with bin + count aggregation.
A fixed `visual(...)` attribute (`color`, `:ink`, `alpha`, …) reaches the bars.
"""
function histogram_to_vl(layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "x"
    x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "x"

    # Read the HistogramAnalysis struct so bins / datalimits / normalization
    # from `histogram(; bins=N, datalimits=…, normalization=…)` actually
    # reach the emitted VL spec.
    ha = extract_transformation(layer, HistogramAnalysis)
    bin_params, count_op = _histogram_bin_config(ha)

    # Collect facet (row/col) and other named channels separately. Row/col
    # land in a `facet` dict that is hoisted via _wrap_with_facet! so
    # `config(facet=(; linkxaxes=:none))`'s `resolve.scale.<axis>` lands in
    # scope.
    facet = Dict{String,Any}()
    other_named = Dict{Symbol,Any}()
    for (name, sel) in pairs(layer.named)
        if name === :row || name === :col
            facet_ch = name === :col ? "column" : "row"
            facet[facet_ch] = selector_to_field(sel)
            haskey(facet[facet_ch], "type") || (facet[facet_ch]["type"] = "nominal")
            continue
        end
        other_named[name] = sel
    end

    # When facet is present, emit bin + aggregate as transforms inside the
    # inner spec. VL runs those per-facet-cell, so each facet row/column
    # gets its own bin extents (matches AoG/Makie behavior under
    # linkxaxes=:none). Without facet, keep the simple encoding.x.bin=true
    # path since there's only one scale.
    color_sel = get(other_named, :color, nothing)
    color_field = isnothing(color_sel) ? nothing : _field_name(color_sel)

    if !isempty(facet)
        groupby = String["__bin_lo__", "__bin_hi__"]
        isnothing(color_field) || push!(groupby, color_field)
        transforms = Dict{String,Any}[
            Dict{String,Any}("bin" => bin_params, "field" => x_field,
                             "as" => ["__bin_lo__", "__bin_hi__"]),
            Dict{String,Any}("aggregate" => [Dict{String,Any}("op" => count_op, "as" => "__count__")],
                             "groupby" => groupby),
        ]
        # Explicit titles keep VL from inferring axis and tooltip labels from
        # the generated bin/count fields, even for an unlabelled source column.
        x_enc = Dict{String,Any}("field" => "__bin_lo__", "bin" => "binned",
                                "type" => "quantitative", "title" => x_label)
        encoding = Dict{String,Any}(
            "x" => x_enc,
            "x2" => Dict{String,Any}("field" => "__bin_hi__"),
            "y" => Dict{String,Any}("field" => "__count__", "type" => "quantitative",
                                    "title" => "Count of Records"),
        )
    else
        # A global bin scale, including the structured step/extent form.
        x_enc = Dict{String,Any}("field" => x_field, "type" => "quantitative", "bin" => bin_params)
        x_label != x_field && (x_enc["title"] = x_label)
        encoding = Dict{String,Any}(
            "x" => x_enc,
            "y" => Dict{String,Any}("aggregate" => count_op, "type" => "quantitative"),
        )
    end
    _named_encodings!(encoding, other_named, BarPlot, "bar", table)
    spec = Dict{String,Any}(
        "mark" => _analysis_bar_mark(layer, "histogram()"),
        "encoding" => encoding,
        _AOV_HISTOGRAM => x_field,
    )
    isempty(facet) || (spec["transform"] = transforms)
    !isnothing(table) && (spec["data"] = data_to_vl(table))
    _wrap_with_facet!(spec, facet)
end

# A raw x field in an encoding tooltip would add it to the group-by, splitting
# a bin into one bar per distinct value. Repeat the bar's bin and count instead.
# The latter is the count of this segment even when Vega-Lite stacks the bars.
function _histogram_tooltip!(unit, source, config)
    enc, mark = unit["encoding"], unit["mark"]
    haskey(enc, "tooltip") && return  # includes an explicit null
    _is_passive_mark(mark) && return
    has_tip(d) = d isa AbstractDict && haskey(d, "tooltip")
    has_tip(mark) && return
    config isa AbstractDict && any(k -> has_tip(get(config, k, nothing)), ("bar", "mark")) && return

    x, y = get(enc, "x", nothing), get(enc, "y", nothing)
    x isa AbstractDict && y isa AbstractDict || return
    color = get(enc, "color", nothing)
    group = color isa AbstractDict ? get(color, "field", nothing) : nothing
    title(e, fallback) = let t = get(e, "title", nothing)
        t isa Union{AbstractString,AbstractVector} && !isempty(t) ? t : fallback
    end
    if _vl_binning(x) && haskey(x, "field") && get(y, "aggregate", nothing) == "count"
        bin = Dict{String,Any}("field" => x["field"], "bin" => _owned_copy(x["bin"]),
            "type" => "quantitative", "title" => title(x, source))
        count = Dict{String,Any}("aggregate" => y["aggregate"])
    elseif _vl_binned(x) && haskey(x, "field") && haskey(y, "field")
        # A pre-binned tooltip channel cannot refer to x2. Format the pair
        # after the facet's aggregate, using the plot's own number locale.
        x2 = get(enc, "x2", nothing)
        x2 isa AbstractDict && haskey(x2, "field") && haskey(unit, "transform") || return
        lo, hi = _vl_field_expr(x["field"]), _vl_field_expr(x2["field"])
        range = "format($lo, '') + ' – ' + format($hi, '')"
        # The aggregate retains just the edges, the count and the grouping field.
        name = group == "__aov_bin_range" ? "__aov_bin_range_" : "__aov_bin_range"
        push!(unit["transform"], Dict{String,Any}("calculate" => range, "as" => name))
        bin = Dict{String,Any}("field" => name, "type" => "ordinal",
            "title" => title(x, source))
        count = Dict{String,Any}("field" => y["field"])
    else
        return
    end
    count["type"] = "quantitative"
    count["title"] = title(y, "Count of Records")
    rows = [bin, count]
    if !isnothing(group)
        push!(rows, Dict{String,Any}("field" => group, "type" => get(color, "type", "nominal"),
            "title" => title(color, _vl_field_name(group))))
    end
    enc["tooltip"] = rows
end

# Translate a HistogramAnalysis's struct config into (bin_params, count_op)
# for use in the VL bin transform / encoding.
#
# - `bins::Integer` → `{"maxbins": N}`
# - `bins::AbstractVector` → `{"step": step, "extent": [first, last]}` —
#   only handles uniformly-spaced vectors; non-uniform bins aren't expressible
#   declaratively in VL, so we fall back to step=first-diff.
# - `datalimits::Tuple{<:Real,<:Real}` → adds `"extent": [lo, hi]` (a
#   function like `extrema` stays automatic — the inner-spec per-facet
#   transform handles per-group extents already).
# - `normalization ∈ (:probability, :pdf, :density, :none)` → maps to the
#   VL aggregate operator (`count` vs VL's built-in `sum` with weights is
#   not sufficient for true density / pdf; emit a warning for those).
function _histogram_bin_config(ha)
    bp = Dict{String,Any}()
    count_op = "count"
    isnothing(ha) && return (true, count_op)

    # bins
    _apply_bins!(bp, ha.bins)

    # datalimits
    _apply_datalimits!(bp, ha.datalimits)

    # normalization: VL's aggregate only supports count/sum natively.
    # Non-count normalizations need a post-aggregate calculate transform;
    # not implemented yet. Emit a one-shot warning so the user knows the
    # y-axis is raw counts instead of the requested normalization.
    norm = hasproperty(ha, :normalization) ? ha.normalization : :none
    if norm !== :none && norm !== :count
        @warn "AlgebraOfVega: histogram(; normalization=$(repr(norm))) not yet wired into VL — rendering as raw counts. Open an issue if you need this." maxlog=1
    end

    bin_params = isempty(bp) ? true : bp
    (bin_params, count_op)
end

"""
    frequency_to_vl(layer; is_sublayer=false)

Translate AoG's `frequency()` to a Vega-Lite bar chart with `aggregate: "count"`.
"""
function frequency_to_vl(layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "x"
    x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "x"

    x_enc = Dict{String,Any}("field" => x_field, "type" => "nominal")
    x_label != x_field && (x_enc["title"] = x_label)
    encoding = Dict{String,Any}(
        "x" => x_enc,
        "y" => Dict{String,Any}("aggregate" => "count", "type" => "quantitative"),
    )

    _named_encodings!(encoding, layer.named, BarPlot, "bar", table)

    spec = Dict{String,Any}("mark" => _analysis_bar_mark(layer, "frequency()"), "encoding" => encoding)
    if !isnothing(table)
        spec["data"] = data_to_vl(table)
    end
    spec
end

"""
    expectation_to_vl(layer; is_sublayer=false)

Translate AoG's `expectation()` to a Vega-Lite bar chart with `aggregate: "mean"`.
"""
function expectation_to_vl(layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "x"
    x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "x"
    y_field = length(layer.positional) >= 2 ? _field_name(layer.positional[2]) : "y"
    y_label = length(layer.positional) >= 2 ? _field_label(layer.positional[2]) : "y"

    x_enc = Dict{String,Any}("field" => x_field, "type" => "nominal")
    x_label != x_field && (x_enc["title"] = x_label)
    y_enc = Dict{String,Any}("field" => y_field, "aggregate" => "mean", "type" => "quantitative")
    y_label != y_field && (y_enc["title"] = y_label)
    encoding = Dict{String,Any}("x" => x_enc, "y" => y_enc)

    _named_encodings!(encoding, layer.named, BarPlot, "bar", table)

    spec = Dict{String,Any}("mark" => _analysis_bar_mark(layer, "expectation()"), "encoding" => encoding)
    if !isnothing(table)
        spec["data"] = data_to_vl(table)
    end
    spec
end

# Returns `Val(:ecdf)` when the layer's visual targets `ECDFPlot`, else
# `nothing`. Replaces the old `_is_ecdf` Bool predicate + `&& return Val(:ecdf)`
# short-circuit; `_layer_handler` now returns the Maybe value directly. Three
# methods peel the wrappers: visual-or-nothing, then plottype-or-nothing.
_ecdf_dispatch_value(layer) = _ecdf_from_visual(extract_visual(layer))
_ecdf_from_visual(::Nothing) = nothing
_ecdf_from_visual(vis) = _ecdf_from_plottype(vis.plottype)
_ecdf_from_plottype(::Type{<:ECDFPlot}) = Val(:ecdf)
_ecdf_from_plottype(::Type) = nothing

"""
    ecdf_to_vl(layer; is_sublayer=false)

Translate AoG's `visual(ECDFPlot)` to a Vega-Lite spec using window transforms
for cumulative distribution. Produces a step line of the empirical CDF.

Supports `color=`, `linestyle=`, `group=`, and `detail=` grouping via
`groupby` on the window transforms (so each group gets its own ECDF
curve). `group=`/`detail=` produce a `detail` encoding so Vega draws
separate lines without coloring them differently -- useful when
overlaying many posterior-draw ECDFs and a per-draw color legend would
just be noise.
"""
function ecdf_to_vl(layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x_field = length(layer.positional) >= 1 ? _field_name(layer.positional[1]) : "x"
    x_label = length(layer.positional) >= 1 ? _field_label(layer.positional[1]) : "x"
    color_field = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
    color_label = haskey(layer.named, :color) ? _field_label(layer.named[:color]) : nothing
    linestyle_field = haskey(layer.named, :linestyle) ? _field_name(layer.named[:linestyle]) : nothing
    linestyle_label = haskey(layer.named, :linestyle) ? _field_label(layer.named[:linestyle]) : nothing
    # `group` and `detail` both partition without a visual channel; treat
    # them interchangeably (AoG accepts `group`, Vega-Lite uses `detail`).
    detail_key = haskey(layer.named, :detail) ? :detail :
                 haskey(layer.named, :group)  ? :group  : nothing
    detail_field = isnothing(detail_key) ? nothing : _field_name(layer.named[detail_key])
    detail_label = isnothing(detail_key) ? nothing : _field_label(layer.named[detail_key])

    # Window transforms for ECDF:
    # 1. Sort by x, count cumulative (per group)
    # 2. Count total (per group)
    # 3. Calculate ecdf = cumulative / total
    groupby_fields = String[]
    !isnothing(color_field) && push!(groupby_fields, color_field)
    !isnothing(linestyle_field) && push!(groupby_fields, linestyle_field)
    !isnothing(detail_field) && push!(groupby_fields, detail_field)

    sort_spec = [Dict{String,Any}("field" => x_field)]

    window1 = Dict{String,Any}(
        "window" => [Dict{String,Any}("op" => "count", "as" => "__cumulative_count__")],
        "sort" => sort_spec,
    )
    window2 = Dict{String,Any}(
        "window" => [Dict{String,Any}("op" => "count", "as" => "__total_count__")],
        "frame" => [nothing, nothing],
    )
    if !isempty(groupby_fields)
        window1["groupby"] = groupby_fields
        window2["groupby"] = groupby_fields
    end

    calc = Dict{String,Any}(
        "calculate" => "datum.__cumulative_count__ / datum.__total_count__",
        "as" => "__ecdf__",
    )

    x_enc = Dict{String,Any}("field" => x_field, "type" => "quantitative", "sort" => "ascending")
    x_label != x_field && (x_enc["title"] = x_label)
    encoding = Dict{String,Any}(
        "x" => x_enc,
        "y" => Dict{String,Any}("field" => "__ecdf__", "type" => "quantitative", "title" => "Cumulative Proportion"),
    )
    if !isnothing(color_field)
        color_enc = Dict{String,Any}("field" => color_field, "type" => "nominal")
        !isnothing(color_label) && color_label != color_field && (color_enc["title"] = color_label)
        encoding["color"] = color_enc
    end
    if !isnothing(linestyle_field)
        ls_enc = Dict{String,Any}("field" => linestyle_field, "type" => "nominal")
        !isnothing(linestyle_label) && linestyle_label != linestyle_field && (ls_enc["title"] = linestyle_label)
        encoding["strokeDash"] = ls_enc
    end
    if !isnothing(detail_field)
        d_enc = Dict{String,Any}("field" => detail_field, "type" => "nominal")
        !isnothing(detail_label) && detail_label != detail_field && (d_enc["title"] = detail_label)
        encoding["detail"] = d_enc
    end

    # Auto tooltip
    tt = vl_tooltips(encoding)
    !isempty(tt) && (encoding["tooltip"] = tt)

    vis = extract_visual(layer)
    mark = Dict{String,Any}("type" => "line", "interpolate" => "step-after")
    if !isnothing(vis)
        merge!(mark, visual_attrs_to_mark_props(vis))
    end

    # Detect per-group x cardinality. A group with only 1 unique x is a
    # point-mass distribution -- the empirical CDF is a vertical jump
    # from 0 to 1 at that x. Vega-Lite's `line` mark with all rows at
    # the same x renders to nothing visible (zero horizontal extent),
    # even with `step-after` interpolation. So for such groups we emit
    # a `rule` mark (true 1D vertical from y=0 to y=1) instead. Bypasses
    # the window transforms entirely -- duplicate rows in the data are
    # harmless because the rule paints the same pixels.
    degen_keys, normal_keys = _ecdf_partition_groups(table, x_field, groupby_fields)
    all_degen   = !isempty(degen_keys) && isempty(normal_keys)
    has_normal  = !isempty(normal_keys)
    has_degen   = !isempty(degen_keys)

    rule_layer = nothing
    if has_degen
        rule_enc = copy(encoding)
        rule_enc["y"]  = Dict{String,Any}("datum" => 0,
                                          "type"  => "quantitative",
                                          "title" => "Cumulative Proportion")
        rule_enc["y2"] = Dict{String,Any}("datum" => 1)
        delete!(rule_enc, "tooltip")  # __ecdf__ doesn't exist on this layer
        # rebuild tooltip from x + groupby only
        rt = vl_tooltips(rule_enc)
        !isempty(rt) && (rule_enc["tooltip"] = rt)
        rule_mark = Dict{String,Any}("type" => "rule")
        !isnothing(vis) && merge!(rule_mark, visual_attrs_to_mark_props(vis))
        rule_layer = Dict{String,Any}(
            "mark"     => rule_mark,
            "encoding" => rule_enc,
        )
        if has_normal
            rule_layer["transform"] = [Dict{String,Any}(
                "filter" => Dict{String,Any}(
                    "field" => "__ecdf_unique__",
                    "equal" => 1,
                ),
            )]
        end
    end

    line_layer = nothing
    if has_normal || !has_degen  # no-data case still gets the line spec
        line_enc = encoding
        line_layer = Dict{String,Any}(
            "mark"      => mark,
            "transform" => [window1, window2, calc],
            "encoding"  => line_enc,
        )
        if has_degen
            pushfirst!(line_layer["transform"], Dict{String,Any}(
                "filter" => Dict{String,Any}(
                    "field" => "__ecdf_unique__",
                    "gt" => 1,
                ),
            ))
        end
    end

    spec = if all_degen
        rule_layer
    elseif !has_degen
        line_layer
    else
        # Partition by the complete mapped key, regardless of its arity.
        # Group aggregation avoids testing every row against every group.
        # Keep it on each child: composition flattens these layers. Vega-Lite
        # can share their identical aggregate in the compiled dataflow.
        partition = Dict{String,Any}(
            "joinaggregate" => [Dict{String,Any}(
                "op" => "distinct", "field" => x_field, "as" => "__ecdf_unique__",
            )],
            "groupby" => groupby_fields,
        )
        pushfirst!(rule_layer["transform"], partition)
        pushfirst!(line_layer["transform"], partition)
        Dict{String,Any}("layer" => [rule_layer, line_layer])
    end

    if !isnothing(table)
        spec["data"] = data_to_vl(table)
        # Infer types on every encoding actually present in the final
        # spec -- when `all_degen`, `encoding` belongs to the discarded
        # line layer and inferring types on it would be a no-op for the
        # rule spec.
        for enc in (haskey(spec, "layer") ?
                    [l["encoding"] for l in spec["layer"]] :
                    [spec["encoding"]])
            infer_types!(enc, table)
        end
    end
    spec
end

# Inspect `table` and return (degenerate_keys, normal_keys) where the
# keys are the unique values of the single-field groupby case (or
# tuples for multi-field). "Degenerate" means the group has only 1
# unique x value -- visually a point-mass and broken for line marks.
# When `groupby_fields` is empty, treats the entire table as one group
# and returns ([nothing], []) if degenerate, ([], [nothing]) if not.
function _ecdf_partition_groups(table, x_field::AbstractString,
                                groupby_fields::Vector{String})
    isnothing(table) && return (Any[], Any[])
    rows = Tables.rows(table)
    xs_per_group = Dict{Any,Set{Any}}()
    if isempty(groupby_fields)
        xs = Set{Any}()
        for r in rows
            push!(xs, getproperty(r, Symbol(x_field)))
        end
        return length(xs) == 1 ? (Any[nothing], Any[]) :
                                 (Any[], Any[nothing])
    end
    one_field = length(groupby_fields) == 1
    f1 = Symbol(groupby_fields[1])
    for r in rows
        key = one_field ? getproperty(r, f1) :
              Tuple(getproperty(r, Symbol(f)) for f in groupby_fields)
        bucket = get!(xs_per_group, key) do; Set{Any}() end
        push!(bucket, getproperty(r, Symbol(x_field)))
    end
    degen, normal = Any[], Any[]
    for (k, xs) in xs_per_group
        push!(length(xs) == 1 ? degen : normal, k)
    end
    degen, normal
end

# --- Geoshape / choropleth emitter ---

# Polygon winding. d3-geo, which draws Vega's geoshapes, reads a ring on the
# sphere: the polygon is the region on the ring's right. A counter-clockwise
# exterior ring — what RFC 7946 §3.1.6 prescribes, and what WFS servers and most
# GIS exporters write — is then the whole globe minus the region, and every
# feature fills the projection in one colour, with no error (snag
# `a-choropleth-of-89e8fdc1`). AoV draws each polygon as the smaller region its
# rings enclose, as AlgebraOfGraphics/Makie (reading polygons in the plane)
# does: an exterior ring that covers more than a hemisphere is reversed, and so
# is a hole that does not. The area is d3-geo's own `geoArea` sum, so the test
# is the one d3 draws by. LOCKSTEP: `_rewindGeoJSON` in vendor/aov-runtime.js,
# which applies the same rule to geometry the browser loads from a URL.

# d3-geo's area of a polygon with this one ring, in steradians (0 to 4π): the
# spherical excess of the triangle each edge forms with the south pole. Like
# d3, it drops the ring's closing position and closes the ring itself.
function _ring_area(ring::AbstractVector)
    m = length(ring) - 1
    p = ring[1]
    λ0 = deg2rad(p[1])
    ψ = deg2rad(p[2]) / 2 + π / 4
    cosψ0, sinψ0 = cos(ψ), sin(ψ)
    s = 0.0
    for i in 2:m+1
        p = i <= m ? ring[i] : ring[1]
        λ = deg2rad(p[1])
        ψ = deg2rad(p[2]) / 2 + π / 4
        dλ = λ - λ0
        sd = dλ >= 0 ? 1 : -1
        cosψ, sinψ = cos(ψ), sin(ψ)
        k = sinψ0 * sinψ
        s += atan(k * sd * sin(sd * dλ), cosψ0 * cosψ + k * cos(sd * dλ))
        λ0, cosψ0, sinψ0 = λ, cosψ, sinψ
    end
    2 * (s < 0 ? 2π + s : s)
end

# Rewind, in place, the polygons of a GeoJSON object AoV owns (a fresh copy of
# the caller's geometry, or a file it just parsed). Points and lines have no
# inside, and objects that are not GeoJSON geometry are left as they are.
_rewind_geojson!(x) = x
_rewind_geojson!(v::AbstractVector) = (foreach(_rewind_geojson!, v); v)
_rewind_geojson!(d::AbstractDict) =
    (_rewind_geojson!(d, Val(Symbol(string(get(d, "type", ""))))); d)
_rewind_geojson!(d, ::Val{:FeatureCollection}) = _rewind_geojson!(get(d, "features", nothing))
_rewind_geojson!(d, ::Val{:Feature}) = _rewind_geojson!(get(d, "geometry", nothing))
_rewind_geojson!(d, ::Val{:GeometryCollection}) = _rewind_geojson!(get(d, "geometries", nothing))
_rewind_geojson!(d, ::Val{:Polygon}) = _rewind_polygon!(get(d, "coordinates", nothing))
_rewind_geojson!(d, ::Val{:MultiPolygon}) = _rewind_polygons!(get(d, "coordinates", nothing))
_rewind_geojson!(d, ::Val) = nothing

_rewind_polygons!(polygons::AbstractVector) = foreach(_rewind_polygon!, polygons)
_rewind_polygons!(_) = nothing
_rewind_polygon!(_) = nothing
function _rewind_polygon!(rings::AbstractVector)
    for (i, ring) in enumerate(rings)
        ring isa AbstractVector && length(ring) >= 4 || continue
        # The exterior ring (the first) must cover less than a hemisphere, a hole more.
        (_ring_area(ring) > 2π) == (i == 1) && reverse!(ring)
    end
end

_geoshape_data(g::AbstractString) = Dict{String,Any}("url" => g,
    "format" => Dict{String,Any}("type" => "json", "property" => "features"))
_geoshape_data(g::AbstractDict) = Dict{String,Any}("values" => _rewind_geojson!(_owned_copy(g)),
    "format" => Dict{String,Any}("property" => "features"))
_geoshape_data(g::AbstractVector) = Dict{String,Any}("values" => _rewind_geojson!(_owned_copy(g)))

# The field a table row's looked-up GeoJSON Feature lands in (the `shape` channel).
const _GEOSHAPE_FIELD = "__geometry__"

_geoshape_projection(::Nothing) = nothing
# Left out: the map's default. On a map with an area layer that sets one,
# `_share_map_projection!` replaces it with that one.
_geoshape_projection(::Automatic) = Dict{String,Any}("type" => "mercator")
_geoshape_projection(p::Union{Symbol,AbstractString}) = Dict{String,Any}("type" => string(p))
_geoshape_projection(p::Union{AbstractDict,NamedTuple}) = _owned_copy(p)

# --- A map's area terms: geoshape (GeoJSON polygons), geobox (lon/lat boxes) ---
#
# Both lower the same way: the table drives the layer, and one `lookup` joins
# each row to its key's area, which the mark then draws through the map's
# projection. Driving it from the table, not the areas, is what lets a
# `col=`/`row=`/`layout=` facet partition rows that carry the facet field (one
# map per level): driving it from the geometry faceted Features that lack the
# field and joined one row per key, a single panel. What differs per term is
# below: its name in messages, the lookup, the encoding that places the area,
# and the mark.

_map_term(::GeoShapeAnalysis) = "geoshape"
_map_term(::GeoBoxAnalysis) = "geobox"
_map_key_example(::GeoShapeAnalysis) = "`geoshape(geo; key=:AGS)`"
_map_key_example(::GeoBoxAnalysis) = "`geobox(boxes; key=:cell)`"
_map_mark(::GeoShapeAnalysis) = "geoshape"
_map_mark(::GeoBoxAnalysis) = "rect"
# A geobox's cells carry a style that tells the runtime's zoom clip they are a
# map's areas (`_AOV_GEOBOX`); a geoshape's are told by their Vega mark type.
_map_mark_style(mark, ::GeoShapeAnalysis) = mark
_map_mark_style(mark, ::GeoBoxAnalysis) = _mark_with_style(mark, _AOV_GEOBOX)

# GeoJSON Feature tuples keep their key under `properties`, so the lookup key
# addresses that path — a bare key matches no feature and paints nothing.
function _map_lookup(a::GeoShapeAnalysis, data_key, geo_key)
    geo_field = startswith(geo_key, "properties.") ? geo_key : "properties." * geo_key
    Dict{String,Any}("lookup" => data_key,
        "from" => Dict{String,Any}("data" => _geoshape_data(a.geometry), "key" => geo_field),
        "as" => _GEOSHAPE_FIELD)
end
function _map_place!(encoding, ::GeoShapeAnalysis)
    encoding["shape"] = Dict{String,Any}("field" => _GEOSHAPE_FIELD, "type" => "geojson")
end

# A box row's edges land in AoV's own fields, so a value column of the table
# that happens to be called `west` keeps its meaning.
const _GEOBOX_FIELDS = Tuple("__$(e)__" for e in _GEOBOX_EDGES)

function _map_lookup(a::GeoBoxAnalysis, data_key, box_key)
    Dict{String,Any}("lookup" => data_key,
        "from" => Dict{String,Any}("data" => _geobox_data(a.boxes, box_key), "key" => _vl_field(box_key),
            "fields" => collect(_GEOBOX_EDGES)),
        "as" => collect(_GEOBOX_FIELDS))
end
# The south-west corner to the north-east one. Vega-Lite projects each corner
# (fitting the map to both) and Vega draws the rectangle between them.
function _map_place!(encoding, ::GeoBoxAnalysis)
    for (ch, f) in zip(("longitude", "latitude", "longitude2", "latitude2"), _GEOBOX_FIELDS)
        encoding[ch] = Dict{String,Any}("field" => f, "type" => "quantitative")
    end
end

# The box table: read from its address (a URL, or a `by_url` table, which
# `vsave` inlines), else written into the plot. A table AoV can read is
# checked here; a URL's rows reach only the browser.
_geobox_data(url::AbstractString, _) =
    Dict{String,Any}("url" => url, "format" => Dict{String,Any}("type" => "json"))
function _geobox_data(boxes, box_key)
    cols = Tables.columns(boxes)
    names = Tables.columnnames(cols)
    missing_cols = [c for c in (box_key, _GEOBOX_EDGES...) if !(Symbol(c) in names)]
    isempty(missing_cols) || throw(ArgumentError(
        "geobox: the box table has no column$(length(missing_cols) == 1 ? "" : "s") $(join(("\"$c\"" for c in missing_cols), ", ")) " *
        "(columns: $(join(names, ", "))); it needs the key \"$box_key\" and one box per key in `west`, `south`, `east`, `north` (degrees)."))
    for e in _GEOBOX_EDGES
        T = nonmissingtype(eltype(Tables.getcolumn(cols, Symbol(e))))
        T <: Real || throw(ArgumentError(
            "geobox: the box table's `$e` column must hold numbers (degrees); its element type is $T."))
    end
    data_to_vl(cols)
end

# Vega joins a lookup on equal values, so a number never matches its digits
# as a string: a key that is text on one side and numbers on the other draws
# nothing. Checked when both tables are known in Julia.
_key_kind(::Type{<:Union{AbstractString,Symbol,AbstractChar}}) = "text"
_key_kind(::Type{<:Real}) = "numbers"
_key_kind(::Type) = nothing
_check_key_kinds(_, _, ::AbstractString, _) = nothing
function _check_key_kinds(table, data_key, boxes, box_key)
    kind(t, k) = _key_kind(nonmissingtype(eltype(Tables.getcolumn(Tables.columns(t), Symbol(k)))))
    d, b = kind(table, data_key), kind(boxes, box_key)
    (isnothing(d) || isnothing(b) || d == b) || throw(ArgumentError(
        "geobox: the key column holds $d in the data table (\"$data_key\") but $b in the box table (\"$box_key\"), so no row would find its box; give both columns the same type."))
    nothing
end
_check_map_keys(::GeoShapeAnalysis, _, _, _) = nothing
_check_map_keys(a::GeoBoxAnalysis, table, data_key, box_key) =
    _check_key_kinds(table, data_key, a.boxes, box_key)

function _map_keys(a::MapAreaAnalysis, layer, table)
    term = _map_term(a)
    data_key, area_key = if isnothing(a.key)
        length(layer.positional) == 1 || throw(ArgumentError(
            "$term: name the join key — either `mapping(<key>; …)` with one positional, or $(_map_key_example(a))."))
        k = _field_name(layer.positional[1])
        (k, k)
    elseif a.key isa Pair
        (string(first(a.key)), string(last(a.key)))
    else
        k = string(a.key)
        (k, k)
    end
    Symbol(data_key) in Tables.columnnames(table) || throw(ArgumentError(
        "$term: the data table has no key column \"$data_key\" (columns: $(join(Tables.columnnames(table), ", ")))."))
    (data_key, area_key)
end

geoshape_to_vl(layer::Layer; is_sublayer::Bool=false) =
    _map_area_to_vl(extract_transformation(layer, GeoShapeAnalysis), layer)
geobox_to_vl(layer::Layer; is_sublayer::Bool=false) =
    _map_area_to_vl(extract_transformation(layer, GeoBoxAnalysis), layer)

function _map_area_to_vl(a::MapAreaAnalysis, layer::Layer)
    term = _map_term(a)
    table = extract_data(layer)
    isnothing(table) && throw(ArgumentError(
        "$term: the layer needs a `data(...)` table holding the join key and the mapped value columns."))
    length(layer.positional) > 1 && throw(ArgumentError(
        "$term: a $term has no x/y channels, so the mapping takes at most one positional (the join key); got $(length(layer.positional))."))
    data_key, area_key = _map_keys(a, layer, table)
    for name in keys(layer.named)
        name in (:color, :strokecolor, :col, :row, :layout) || throw(ArgumentError(
            "$term: mapping channel `$name` is not supported on a $term; use `color=`, `strokecolor=`, or a `col=`/`row=`/`layout=` facet."))
    end

    encoding = Dict{String,Any}()
    fields = String[]
    # Each tooltip row's label: the key's from its positional, a value's from its channel.
    labels = Dict{String,Any}()
    isnothing(a.key) && (labels[data_key] = _field_label(layer.positional[1]))
    for (name, ch) in ((:color, "color"), (:strokecolor, "stroke"))
        haskey(layer.named, name) || continue
        sel = layer.named[name]
        f = _field_name(sel)
        Symbol(f) in Tables.columnnames(table) || throw(ArgumentError(
            "$term: the data table has no column \"$f\" mapped to `$name` (columns: $(join(Tables.columnnames(table), ", ")))."))
        enc = selector_to_field(sel)
        _infer_enc_type!(enc, table)
        encoding[ch] = enc
        f in fields || push!(fields, f)
        _is_tooltip_label(get(labels, f, nothing), f) || (labels[f] = get(enc, "title", nothing))
    end

    spec = Dict{String,Any}("data" => data_to_vl(table),
        "transform" => [_map_lookup(a, data_key, area_key)])
    # After the lookup, which checks the box table has the key column.
    _check_map_keys(a, table, data_key, area_key)
    _map_place!(encoding, a)
    proj = _geoshape_projection(a.projection)
    isnothing(proj) || (spec["projection"] = proj)

    vis = extract_visual(layer)
    props = isnothing(vis) ? Dict{String,Any}() : visual_attrs_to_mark_props(vis)
    if haskey(props, "color")
        props["fill"] = pop!(props, "color")
    end
    spec["mark"] = _map_mark_style(isempty(props) ? _map_mark(a) :
        merge(Dict{String,Any}("type" => _map_mark(a)), props), a)

    tooltip = [_tooltip_entry(f, vl_type(Tables.getcolumn(table, Symbol(f))), get(labels, f, nothing))
        for f in unique!([data_key; fields])]
    encoding["tooltip"] = tooltip
    spec["encoding"] = encoding

    facet, _ = _extract_facet_info(layer)
    _wrap_with_facet!(spec, facet)
    spec
end
