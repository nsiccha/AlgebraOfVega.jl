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

# What an interval analysis reads from its layer: the table, the mapped
# selectors (`_mapped`) and the axes its orientation puts them on.
function _extract_interval_fields(layer, orientation::Symbol=:horizontal; default_value="value", continuous::Bool=false)
    table = extract_data(layer)
    if orientation === :horizontal
        value, group = _mapped(layer, 1, default_value), _mapped(layer, :y)
        axes = (; value="x", value2="x2", group="y", offset="yOffset")
    elseif orientation === :vertical
        length(layer.positional) >= 2 || error("interval analysis with orientation=:vertical expects `mapping(category, value)` — two positional mappings; got $(length(layer.positional))")
        group, value = _mapped(layer, 1), _mapped(layer, 2)
        axes = (; value="y", value2="y2", group="x", offset="xOffset")
    else
        error("orientation must be :horizontal or :vertical, got :$orientation")
    end
    _check_interval_value_column(table, value.field, orientation)
    facet, facet_fields = _extract_facet_info(layer)
    dodge = orientation === :vertical ? :dodge_x : :dodge_y
    group_type = continuous ? _continuous_interval_type(table, orientation === :vertical ? first(layer.positional) :
        get(layer.named, :y, nothing), haskey(layer.named, dodge) ? dodge : nothing) : "nominal"
    (; table, value, group, group_type, color=_mapped(layer, :color), marker=_mapped(layer, :marker),
       dodge=_mapped(layer, dodge), facet, facet_fields, axes)
end

# The type of the axis `pointinterval(continuous=true)` draws at the values of
# `sel`, as a plain mark types it. Vega-Lite offsets marks on a category axis
# only, so a dodge would be dropped.
function _continuous_interval_type(table, sel, dodge)
    wrong(what) = throw(ArgumentError("pointinterval(continuous=true) $what"))
    isnothing(sel) && wrong("draws at the numbers or dates of `y=`, which this mapping lacks; with " *
        "`orientation=:vertical` they are the first positional mapping.")
    isnothing(dodge) || wrong("has no categories to dodge within: leave out `$dodge`, or `continuous`.")
    field = selector_to_field(sel)
    _infer_enc_type!(field, table)
    type = get(field, "type", "nominal")
    type in ("quantitative", "temporal") || wrong("needs numbers or dates on that axis; `$(_field_name(sel))` holds categories.")
    type
end

# The axis an interval stands on: its category, or its number or date, titled by
# the mapping's label. Without one, numbers and dates show their column's name,
# as on a plain mark, and category names say themselves what the axis holds. That
# default is the encoding's own `title: null`, which every title a figure sets
# later replaces (`_apply_axis_title!`, a raw `config(encoding=…)`); Vega-Lite
# puts an `axis.title: null` before them all. All interval layers take this
# encoding, since Vega-Lite joins the differing titles of one axis.
function _interval_group_enc(f)
    enc = _nominal_enc(f.group)
    if f.group_type == "nominal"
        get!(enc, "title", nothing)
    else
        enc["type"] = f.group_type
        delete!(enc, "sort")   # numbers and dates stand in their own order
    end
    enc
end

# Keep generated offsets identifiable until scales and raw overrides have been
# applied. The finalizer removes this private key before handing the spec to VL.
const _AOV_INTERVAL_OFFSET = "_aovIntervalOffset"
function _add_interval_offset!(enc, f, offset)
    (isnothing(f.group.field) || isnothing(offset.field)) && return enc
    enc[f.axes.offset] = _set_sort!(Dict{String,Any}(
        "field" => offset.field, "type" => "nominal", _AOV_INTERVAL_OFFSET => true), offset.sort)
    enc
end

# Without a colour mapping each group is coloured by its group field (legend
# hidden); `group_color=false` (a fixed analysis colour) leaves the colour to the
# mark, since an encoding would beat a mark property.
function _add_group_color_encoding!(enc, f, offset; group_color::Bool=true)
    isnothing(f.group.field) || (enc[f.axes.group] = _interval_group_enc(f))
    if !isnothing(f.color.field)
        enc["color"] = _nominal_enc(f.color)
    elseif group_color && !isnothing(f.group.field)
        enc["color"] = _set_sort!(Dict{String,Any}(
            "field" => f.group.field, "type" => "nominal", "legend" => nothing), f.group.sort)
    end
    _add_interval_offset!(enc, f, offset)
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

function _interval_point_layer(f, offset; point_field::String, mark_opts...)
    pt_enc = Dict{String,Any}(
        f.axes.value => Dict{String,Any}("field" => point_field, "type" => "quantitative"),
    )
    isnothing(f.group.field) || (pt_enc[f.axes.group] = _interval_group_enc(f))
    _add_interval_offset!(pt_enc, f, offset)
    if !isnothing(f.marker.field)
        pt_enc["shape"] = _set_sort!(Dict{String,Any}(
            "field" => f.marker.field, "type" => "nominal", "title" => f.marker.label), f.marker.sort)
    end
    # White-filled median dot with a dark stroke. The stroke is load-bearing, not
    # cosmetic: the interval `rule` behind this dot collapses to nothing when its
    # width is ~0 (lo==hi — a near-constant series, or one degenerate group inside
    # a wide shared domain), leaving the dot on vega's default WHITE background. A
    # bare white dot then vanishes. white-fill + dark-ring stays visible on ANY
    # background (fill covers dark, ring covers light). Callers may override via
    # mark_opts (splatted last).
    mark = Dict{String,Any}("type" => "point", "filled" => true, "color" => "white",
        "stroke" => "#333", "strokeWidth" => 1.5,
        (string(k) => v for (k,v) in pairs(mark_opts))...)
    Dict{String,Any}("mark" => mark, "encoding" => pt_enc)
end

# The drawing every interval analysis shares: one rule per band, widest first,
# then the point over them. `bands` are the rows' `(lo, hi)` column pairs, each
# with its style (`_interval_styles`). `titled=false` leaves the axis titles to
# the marks the intervals lie on (`dotinterval()`'s dots).
function _interval_layers(f, offset, bands, styles, fixed_mark; titled::Bool=true, rule_mark=fixed_mark,
                          point_field::String="__point__", point_mark...)
    layers = Dict{String,Any}[]
    for ((lo, hi), style) in zip(bands, styles)
        value = Dict{String,Any}("field" => lo, "type" => "quantitative")
        titled && (value["title"] = f.value.label)
        enc = Dict{String,Any}(f.axes.value => value, f.axes.value2 => Dict{String,Any}("field" => hi))
        _apply_opacity!(enc, style.opacity)
        _add_group_color_encoding!(enc, f, offset; group_color=isempty(fixed_mark))
        push!(layers, Dict{String,Any}(
            "mark" => merge(Dict{String,Any}("type" => "rule", "strokeWidth" => style.stroke_width), rule_mark),
            "encoding" => enc, _AOV_INTERVAL => true,
        ))
    end
    push!(layers, _interval_point_layer(f, offset; point_field, point_mark...))
end

# The summary rows of raw draws. They keep every field that splits or moves an
# interval, so a marker shape or an explicit dodge survives the summary; the
# fields no other key holds are returned with them.
function _interval_summary(a, f)
    details = string.(a.detail_fields)
    keys = [f.group.field, f.color.field, f.facet_fields..., details...]
    for field in (f.marker.field, f.dodge.field)
        (isnothing(field) || field in keys) && continue
        push!(details, field)
        push!(keys, field)
    end
    rows = compute_interval_summary(f.table, f.value.field, f.group.field, a.probs, a.point;
        color_field=f.color.field, f.facet_fields, detail_fields=details)
    rows, details
end

# The columns `compute_interval_summary` writes, widest band first.
_prob_bands(probs) = [(_vl_prob_field("lo", p), _vl_prob_field("hi", p)) for p in sort(probs; rev=true)]
_band_columns(bands) = Tuple{String,String}[(string(lo), string(hi)) for (lo, hi) in bands]

# The columns a `bands=` layer names must be in its table.
function _check_band_columns(table, name, bands, columns::Pair...)
    available = Set(string.(Tables.columnnames(table)))
    for (role, col) in Iterators.flatten((columns, ("band" => c for b in bands for c in b)))
        col in available || error("Pre-aggregated $name: $role column \"$col\" not found in table. Available: $(sort(collect(available)))")
    end
end

# A color mapping identifies visual groups, but it does not necessarily request
# dodging. Only auto-dodge when multiple color levels would otherwise occupy the
# same group/facet position. A relevant `dodge_x`/`dodge_y` mapping is an
# explicit override and always wins.
function _interval_offset(rows, f)
    centred = _mapped(nothing)
    isnothing(f.group.field) && return centred
    isnothing(f.dodge.field) || return f.dodge
    (isnothing(f.color.field) || f.group_type != "nominal") && return centred

    position_fields = [f.group.field, f.facet_fields...]
    colors_by_position = Dict{Tuple,Set{Any}}()
    for row in rows
        position = Tuple(row[field] for field in position_fields)
        colors = get!(Set{Any}, colors_by_position, position)
        push!(colors, row[f.color.field])
        length(colors) > 1 && return f.color
    end
    centred
end

# An estimate and its interval as one tooltip row, `139.2 (134.8–144.4)`: all
# three rounded at the second significant digit of the interval's width (the
# rule of HTMXObjects' `IntervalEstimate` and of the readout), in the plot's
# number locale (`locale_config`). A Vega-Lite `calculate` writes it on each
# layer that shows the tooltip, so it follows the rows the plot holds after
# `update_data`. A bound below zero is set off by a word, `−0.2 (−0.9 to 0.4)`.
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
# A positive interval whose width would write one of its positive numbers as 0
# is rounded as HTMXObjects' `log = true` rounds: each number at the significant
# digits its ratio `hi / lo` supports, `0.2 (0.02–40)` and not `0 (0–40)`
# (`_estimate_digits_expr`, decided per row; decision `0ozfn8q`). Below 10⁻⁴ such
# a number is a power of ten, `3.1·10⁻¹² (3·10⁻¹²–3.8·10⁻¹²)`. Counts
# (`count_bounds`) keep the width's place.
#
# An interval narrower than 1/100,000 of its largest number is a computation's
# tolerance, no uncertainty: its numbers have at most four significant digits,
# `1.000 (1.000–1.000)` and not `1.00000000 (1.00000000–1.00000010)`. A figure's
# `config(max_sigdigits=N)` is that limit for every interval, as it is for
# HTMXObjects' `format_interval` (decision `0gdrk47`): the place is the last digit
# of the largest number at N or the width's, whichever is coarser, a row with
# digits of its own has no more than N, and one of zero width has N. Counts have
# no limit.
#
# Where a bound is negative a word stands between the two, since a dash beside a
# minus is hard to read: `−3 (−10 to 2)`, German `−3 (−10 bis 2)`.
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
# Vega expressions bind no names, so calculates build it, each reading the ones
# before: the limit of digits, the place's exponent e, the digits of a row the
# width would write a false zero in (0 for any other) with its numbers' powers of
# ten, the largest number rounded, the unit (`[power, before, after]`,
# `[0, '', '']` in full), the word between signed bounds and the text. Only the
# limit, the unit and the word depend on the figure's settings and locale;
# `_apply_estimate_units!` writes them once the spec's config is final, the
# defaults and English words standing until then.
# LOCKSTEP: `_readoutText` in vendor/aov-runtime.js (the same arithmetic).
const _ESTIMATE_FIELD = "__aov_estimate"
const _ESTIMATE_LIMIT = "__aov_estimate_limit"
const _ESTIMATE_PLACE = "__aov_estimate_place"
const _ESTIMATE_DIGITS = "__aov_estimate_digits"
const _ESTIMATE_POWERS = "__aov_estimate_powers"
const _ESTIMATE_SIZE = "__aov_estimate_size"
const _ESTIMATE_UNIT = "__aov_estimate_unit"
const _ESTIMATE_TO = "__aov_estimate_to"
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
# The largest number of an interval whose width sets its digits, an infinite or
# missing estimate left out.
_largest_expr(point, lo, hi) = "max(abs(" * _datum_expr(lo) * "), abs(" * _datum_expr(hi) * "), isFinite(" *
    _datum_expr(point) * ") ? abs(" * _datum_expr(point) * ") : 0)"
# The most significant digits of a row without a limit of its figure's: four in an
# interval of negligible width, more than a number has in any other, and 0 where
# no width sets the digits, which has three (`_short_expr`).
_estimate_limit_expr(point, lo, hi) = _sets_digits_expr(lo, hi) * " ? (" * _datum_expr(hi) * " - " * _datum_expr(lo) *
    " < 1e-5 * " * _largest_expr(point, lo, hi) * " ? 4 : 99) : 0"
# The place: with both bounds, the width's decade less one, or that of the last
# digit the limit leaves the largest number, a carry counted (9.9996 is `10.00` at
# four), if it is coarser; where the width sets none, the third digit of the
# largest number; without them, the
# place HTMXObjects' compact rounding (`_compact_round(v, ::_CompactDigits, u)`)
# writes a lone estimate at: one below its decade, but no finer than its unit
# 10^u0, and one place up after a carry (9,996,000 is `10M`); a carry into the
# next unit (999,700) rounds at its own decade and is written with one decimal.
function _estimate_place_expr(point, lo, hi; count_bounds=false)
    k = _datum_expr(_ESTIMATE_LIMIT)
    limit = count_bounds ? "" : ", floor(log(" * _largest_expr(point, lo, hi) * " / (1 - pow(10, -" * k *
        ") / 2)) / LN10 + 1e-12) - " * k * " + 1"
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
        " ? max(-10, floor(log(" * w * ") / LN10 + 1e-12) - 1" * limit * ") : " * m * " > 0 && isFinite(" * m * ") ? floor(log(" *
        m * ") / LN10 + 1e-12) - 2 : -2) : " * _valid_expr(point) * " && " * a * " > 0 && isFinite(" * a * ") ? " *
        lone * " : -2)"
end
# The significant digits of a positive interval one of whose numbers would read 0
# at the place e, else 0. HTMXObjects' `log = true`: one digit from a ratio of 10
# on, two from 1.26 (a tenth of a decade), and so on, within the limit. A place
# above the units rounds the number itself; below, the text tells, since `f`
# rounds the binary value (5e-7 at six decimals is 0). Where no width sets the
# digits, the figure's own limit, 0 without one. At most 14: a fifteenth would
# show what `_half_up_expr` adds.
function _estimate_digits_expr(point, lo, hi)
    d, e, k = _datum_expr, _datum_expr(_ESTIMATE_PLACE), _datum_expr(_ESTIMATE_LIMIT)
    decimals = "'.' + -" * e * " + 'f'"
    reads_zero(f) = "(" * e * " > 0 ? round(" * d(f) * " / pow(10, " * e * ")) == 0 : format(" * d(f) * ", " * decimals *
        ") == format(0, " * decimals * "))"
    "!(" * _valid_expr(point) * " && " * _valid_expr(lo) * " && " * _valid_expr(hi) * ") ? 0 : !" * _sets_digits_expr(lo, hi) *
        " ? min(14, " * k * ") : " * d(point) * " > 0 && " * d(lo) * " > 0 && (" * reads_zero(lo) * " || " * reads_zero(point) *
        ") ? min(14, " * k * ", max(1, 1 - floor(log(log(" * d(hi) * " / " * d(lo) * ") / LN10) / LN10 + 1e-12))) : 0"
end
# A little more than the number, so that a decimal half rounds up (`_short_expr`).
_half_up_expr(f) = "(" * _datum_expr(f) * " * 1.000000000000001)"
# The `n` of each number's 10^-n once it is rounded at its digits: 9.96e-12 is
# 1·10⁻¹¹ at two. A zero has none.
function _estimate_powers_expr(point, lo, hi)
    k = _datum_expr(_ESTIMATE_DIGITS)
    power(f) = "-floor(log((abs(" * _half_up_expr(f) * ") || 1) / (1 - pow(10, -" * k * ") / 2)) / LN10 + 1e-12)"
    k * " > 0 ? [" * join(map(power, (point, lo, hi)), ", ") * "] : []"
end
# The number `f`, the `i`th of the three, at those digits in the row's unit, or
# in full as a power of ten below 10⁻⁴. The detour over 1e200 keeps the smallest
# numbers' power in range.
function _estimate_digits_text(f, i)
    n, power = _datum_expr(_ESTIMATE_POWERS) * "[$i]", _datum_expr(_ESTIMATE_UNIT) * "[0]"
    digits(x) = "format(" * x * ", ',.' + " * _datum_expr(_ESTIMATE_DIGITS) * " + '~r')"
    superscript(place) = "'" * join(_SUPERSCRIPTS) * "'[" * place * "]"
    "(" * power * " == 0 && " * n * " > 4 ? " * digits(_half_up_expr(f) * " * 1e200 / pow(10, 200 - " * n * ")") *
        " + '·10⁻' + (" * n * " > 99 ? " * superscript("floor(" * n * " / 100)") * " : '') + (" * n * " > 9 ? " *
        superscript("floor(" * n * " / 10) % 10") * " : '') + " * superscript(n * " % 10") * " : " *
        digits(_half_up_expr(f) * " / pow(10, " * power * ")") * ")"
end
# The largest number rounded, which chooses the unit: at the place e, or in a
# row with digits of its own (`count_bounds` has none) at those.
function _estimate_size_expr(point, lo, hi; count_bounds=false)
    e = _datum_expr(_ESTIMATE_PLACE)
    a = "(" * _valid_expr(lo) * " && " * _valid_expr(hi) * " ? max(abs(" * _datum_expr(point) * "), abs(" *
        _datum_expr(lo) * "), abs(" * _datum_expr(hi) * ")) : abs(" * _datum_expr(point) * "))"
    at_place = "(" * e * " > 0 ? round(" * a * " / pow(10, " * e * ")) * pow(10, " * e * ") : round(" * a *
        " * pow(10, -" * e * ")) / pow(10, -" * e * "))"
    count_bounds && return at_place
    k = _datum_expr(_ESTIMATE_DIGITS)
    top = "max(" * join(("abs(" * _half_up_expr(f) * ")" for f in (point, lo, hi)), ", ") * ")"
    last_digit = "pow(10, floor(log(" * top * ") / LN10 + 1e-12) - " * k * " + 1)"
    k * " > 0 ? round(" * top * " / " * last_digit * ") * " * last_digit * " : " * at_place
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
    sep = count_bounds ? "'–'" : "(" * d(lo) * " < 0 || " * d(hi) * " < 0 ? " * d(_ESTIMATE_TO) * " : '–')"
    sets = _sets_digits_expr(lo, hi)
    short_range = short(lo) * " + " * sep * " + " * worded(hi, short)
    if count_bounds
        return "!" * sets * " ? " * short_range * " : " * power * " > 0 ? " * unit(lo) * " + " * sep * " + " * worded(hi) *
            " : " * full(lo) * " + " * sep * " + " * full(hi)
    end
    ok(f) = "isValid(" * d(f) * ")"
    by_digits = before * " + " * _estimate_digits_text(point, 0) * " + " * after * " + ' (' + " * _estimate_digits_text(lo, 1) *
        " + " * sep * " + " * before * " + " * _estimate_digits_text(hi, 2) * " + " * after * " + ')'"
    ok(point) * " && " * ok(lo) * " && " * ok(hi) * " ? (" * d(_ESTIMATE_DIGITS) * " > 0 ? " * by_digits * " : !" *
        sets * " ? " * worded(point, short) *
        " + ' (' + " * short_range * " + ')' : " * power * " > 0 ? " * worded(point) * " + ' (' + " *
        unit(lo) * " + " * sep * " + " * worded(hi) * " + ')' : " * full(point) * " + ' (' + " * full(lo) *
        " + " * sep * " + " * full(hi) * " + ')') : " * ok(point) * " ? (" * power * " > 0 ? " * worded(point) *
        " : " * short(point) * ") : ''"
end
# The estimate's tooltip row, titled `Level (cm): median (95% interval)`: the
# value's label, then what the numbers are. `point` is the statistic (`:median`,
# `:mean`) or, for a `bands=` figure that states neither it nor its widths, its
# column's name; `width` the widest interval's (`95%`) or that figure's pair of
# bound columns, `q50 (q025–q975)`. The parts stay on the row until `_apply_tooltip_titles!`
# words them in the figure's locale, the English title standing until then.
const _AOV_ESTIMATE_PARTS = "_aovEstimate"
_estimate_tooltip(value, point, width) = Dict{String,Any}("field" => _ESTIMATE_FIELD, "type" => "nominal",
    "title" => _estimate_title(_LOCALE_WORDS[:en], value, point, width), _AOV_ESTIMATE_PARTS => (value, point, width))
function _estimate_title(words, value, point, width)
    name = point isa Symbol ? words[string(point)] : point
    numbers = width isa Tuple ? string(name, " (", width[1], "–", width[2], ")") :
        replace(words["interval"], "{point}" => name, "{width}" => width)
    # An axis title left empty (`:q50 => ""`) has nothing to stand before the colon.
    all(isspace, value) ? numbers : string(value, ": ", numbers)
end
# The parts of a `bands=` figure's row. Stated widths (`probs=`) read as for raw
# draws, so the point is a statistic then, as in the summary caption
# (`_bands_statistic`). Unstated, the row names the columns.
_bands_estimate(point_col, widest, probs, point) = isnothing(probs) ?
    (something(point, point_col), widest) : (_bands_statistic(point, point_col), _estimate_width(probs))
_estimate_width(probs) = string(round(Int, maximum(probs) * 100), "%")
# Word the estimate rows of a finished tooltip list.
function _word_estimates!(tooltip::AbstractVector, words)
    for row in tooltip
        parts = row isa AbstractDict ? pop!(row, _AOV_ESTIMATE_PARTS, nothing) : nothing
        isnothing(parts) || (row["title"] = _estimate_title(words, parts...))
    end
end
# First among the layer's transforms, in order: a coloured ribbon's group filter
# stays last (the runtime finds it there, `_regroupRibbons`), and a facet merge's
# `__src` filter goes in front.
function _push_estimate!(layer::Dict, point, lo, hi; field=_ESTIMATE_FIELD, count_bounds=false)
    t = get(layer, "transform", nothing)
    # Counts are never negative, and have no limit and no digits of their own.
    uncounted(calcs...) = count_bounds ? () : calcs
    calcs = Any[Dict{String,Any}("calculate" => expr, "as" => as) for (expr, as) in (
        uncounted((_estimate_limit_expr(point, lo, hi), _ESTIMATE_LIMIT))...,
        (_estimate_place_expr(point, lo, hi; count_bounds), _ESTIMATE_PLACE),
        uncounted((_estimate_digits_expr(point, lo, hi), _ESTIMATE_DIGITS), (_estimate_powers_expr(point, lo, hi), _ESTIMATE_POWERS))...,
        (_estimate_size_expr(point, lo, hi; count_bounds), _ESTIMATE_SIZE),
        (_estimate_unit_expr(_COMPACT_WORDS[:en]), _ESTIMATE_UNIT),
        uncounted((_estimate_to_expr(_LOCALE_WORDS[:en]), _ESTIMATE_TO))...,
        (_estimate_expr(point, lo, hi; count_bounds), field))]
    t isa AbstractVector ? prepend!(t, calcs) : (layer["transform"] = calcs)
    layer
end

_estimate_to_expr(words) = _vl_json(" " * words["to"] * " ")

# The tooltip row's unit and range word in the words of the spec's locale
# (`_spec_compact_words`, `_spec_locale_words`) and its limit of digits the
# figure's (`config(max_sigdigits=N)`), on every layer that writes one; a finishing
# pass, since a setting or locale composed onto the figure (`locale_config`) is only
# in the spec once it is lowered.
# Each ribbon drawing reads its own config (`_each_ribbon_view!`), so the walk
# leaves `_aov` alone.
function _apply_estimate_units!(spec::Dict)
    units, words, limit = _spec_compact_words(spec), _spec_locale_words(spec), _spec_max_sigdigits(spec)
    own = Dict{String,String}()
    units == _COMPACT_WORDS[:en] || (own[_ESTIMATE_UNIT] = _estimate_unit_expr(units))
    words["to"] == _LOCALE_WORDS[:en]["to"] || (own[_ESTIMATE_TO] = _estimate_to_expr(words))
    isnothing(limit) || (own[_ESTIMATE_LIMIT] = string(limit))
    isempty(own) && return spec
    walk(n::AbstractDict) = if haskey(n, "calculate") && haskey(own, get(n, "as", nothing))
        n["calculate"] = own[n["as"]]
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
# The group and colour rows of an interval tooltip, titled with their mapping
# labels, then the estimate with its widest interval as one row
# (`_estimate_tooltip`; `_push_estimate!` writes the text).
function _interval_tooltips(f, point, width)
    tt = Dict{String,Any}[]
    !isnothing(f.group.field) && push!(tt, _tooltip_entry(f.group.field, f.group_type, f.group.label))
    !isnothing(f.color.field) && f.color.field != f.group.field &&
        push!(tt, _tooltip_entry(f.color.field, "nominal", f.color.label))
    push!(tt, _estimate_tooltip(f.value.label, point, width))
end

# --- Analysis → Vega-Lite spec ---

_is_continuous(a::Union{PointIntervalAnalysis,PrecomputedIntervalAnalysis}) = a.look.continuous
_is_continuous(::GradientIntervalAnalysis) = false

function analysis_to_vl(a::Union{PointIntervalAnalysis,GradientIntervalAnalysis}, layer::Layer; is_sublayer=false)
    f = _extract_interval_fields(layer, a.orientation; continuous=_is_continuous(a))
    rows, _ = _interval_summary(a, f)
    _intervals_to_vl(a, layer, f, rows, Dict{String,Any}("values" => rows), _prob_bands(a.probs);
        estimate=(a.point, _estimate_width(a.probs)), is_sublayer)
end

function analysis_to_vl(a::PrecomputedIntervalAnalysis, layer::Layer; is_sublayer=false)
    f = _extract_interval_fields(layer, a.orientation; continuous=_is_continuous(a))
    bands = _band_columns(a.bands)
    _check_band_columns(f.table, "pointinterval", bands, "point" => f.value.field)
    # The dataset is the table's own rows, written as a plain layer's
    # (`data_to_vl`): a page fills it by name, reads it from an address or binds
    # it to the browser's columns. Julia reads the same rows for the dodge.
    # The columns name the estimate and its bounds, `Change (%/yr): q50 (q025–q975)`,
    # unless the figure states them: `Change (%/yr): mean (95% interval)`.
    _intervals_to_vl(a, layer, f, table_to_rows(f.table), data_to_vl(f.table), bands; point_field=f.value.field,
        estimate=_bands_estimate(f.value.field, first(bands), a.probs, a.point), is_sublayer)
end

# The median point's area in px², smaller on a gradient's flat bands.
_interval_point_area(_) = 80
_interval_point_area(::Union{GradientIntervalAnalysis,DotIntervalAnalysis}) = 50

function _intervals_to_vl(a, layer, f, rows, data, bands; estimate, is_sublayer, point_field="__point__")
    name = _tidybayes_name(a)
    fixed_mark = _interval_fixed_mark(layer, name, f.color.field; point_size=true)
    # Positions on a continuous axis are no categories to tell apart by colour.
    f.group_type == "nominal" || !isnothing(f.color.field) || !isempty(fixed_mark) ||
        (fixed_mark = Dict{String,Any}("style" => _AOV_MARK_COLOR))
    layers = _interval_layers(f, _interval_offset(rows, f), bands, _interval_styles(a, length(bands)), fixed_mark;
        point_field, _interval_point_size(layer, name, _interval_point_area(a))...)
    _add_analysis_tooltips!(layers, _interval_tooltips(f, estimate...); estimate=(point_field, first(bands)...))
    _analysis_spec(data, layers, f.facet; is_sublayer)
end

# A ribbon's x is a continuous axis, since its bands and line are drawn along it:
# temporal for a date/time column (typed by `vl_type`, as on plain marks, so a
# ribbon shares one time axis with a scatter of the same column), quantitative
# otherwise.
_ribbon_x_type(col) = vl_type(col) == "temporal" ? "temporal" : "quantitative"

# x, colour, then the median with the widest band as one row (`_estimate_tooltip`).
function _ribbon_tooltips(x_field, x_label, y_label, color, estimate; x_type::String)
    tt = Dict{String,Any}[_tooltip_entry(x_field, x_type, x_label)]
    !isnothing(color.field) && push!(tt, _tooltip_entry(color.field, "nominal", color.label))
    push!(tt, _estimate_tooltip(y_label, estimate...))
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
        x_type::String, color=_mapped(nothing), filter_expr=nothing,
        fixed_mark::Dict{String,Any}=Dict{String,Any}())
    stroke_widths = _band_ramp(1.5, 8.0, length(band_cols))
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
        if !isnothing(color.field)
            enc["color"] = _nominal_enc(color)
            enc["xOffset"] = Dict{String,Any}("field" => color.field, "type" => "nominal")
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
    !isnothing(color.field) && (pt_enc["xOffset"] = Dict{String,Any}("field" => color.field, "type" => "nominal"))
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
    # A single band gets the middle of the gradient.
    opacities = _band_ramp(0.2, 0.6, length(band_cols); lone=0.4)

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
    color=_mapped(nothing),
    detail_fields::Vector{String}=String[],
    facet=nothing, show_line::Bool=true, is_sublayer::Bool=false,
    estimate,
    single_x_glyph::Bool=true, facet_fields::Vector{String}=String[],
    fixed_color=nothing, data=nothing, on_marked_rows=nothing
)
    # `estimate`: what the tooltip says the line and the widest band are
    # (`_estimate_tooltip`'s point and width).
    # `data`: the dataset when it is not `summary` itself (a `bands=` table's
    # own rows, `data_to_vl`), and `on_marked_rows` is called when the single-x
    # glyph below marks `summary`'s rows in Julia.
    summary_data = something(data, Dict{String,Any}("values" => summary))
    # A fixed `visual(; color=…)` colours every ribbon mark. A colour mapping
    # wins, as it does for plain marks (Vega-Lite encoding over mark property,
    # AoG mapping over visual attribute), so a coloured ribbon is unchanged.
    fixed_mark = isnothing(color.field) ? _fixed_color_mark_props(fixed_color) : Dict{String,Any}()
    template_layers = _ribbon_templates(x_field, x_label, y_label, median_col, band_cols;
        x_type, fixed_mark, show_line, detail_fields)
    for unit in template_layers
        unit["_lr_layer"] = true
    end

    layers = Dict{String,Any}[]
    if !isnothing(color.field)
        # A sorter on the colour selector orders the legend and palette, as on
        # the interval analyses (whose drawing a ribbon's interval view is).
        color_enc = _nominal_enc(color)
        # A `presorted` colour keeps the groups in the order the rows bring them;
        # its `"sort": null` follows the order of these layers.
        color_vals = unique(_field_values(summary, color.field))
        color.sort isa _DataOrder || sort!(color_vals)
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
                filter_expr = "datum[$(_vl_json(color.field))] === $(_vl_json(gval))"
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
        !isnothing(color.field) && push!(group_fields, color.field)
        append!(group_fields, facet_fields)
        append!(group_fields, detail_fields)
        if _mark_single_x_groups!(summary, x_field, group_fields)
            isnothing(on_marked_rows) || on_marked_rows()
            append!(layers, _ribbon_glyph_layers(x_field, x_label, y_label, median_col, band_cols;
                x_type, color, filter_expr="datum.__single_x__", fixed_mark))
        end
    end

    _add_analysis_tooltips!(layers, _ribbon_tooltips(x_field, x_label, y_label, color, estimate; x_type);
        estimate=(median_col, band_cols[1]...))

    spec = Dict{String,Any}("data" => summary_data, "layer" => layers)
    if !isnothing(color.field)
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
function _histogram_hover(x_label, bands, widths, last_edge)
    tips = Dict{String,Any}[
        _tooltip_entry("bin", "nominal", _LocaleText("bin")),
        Dict("field" => "observed", "type" => "quantitative", "title" => _LocaleText("observed"), "format" => ",.0f"),
        Dict("field" => "median", "type" => "quantitative", "title" => _LocaleText("predictive_median"), "format" => ",.1~f")]
    enc = Dict{String,Any}(
        "x" => Dict{String,Any}("field" => "left", "type" => "quantitative", "title" => x_label),
        "x2" => Dict{String,Any}("field" => "right"), "tooltip" => tips, "opacity" => Dict{String,Any}("value" => 0))
    hover = Dict{String,Any}("mark" => "rect", "encoding" => enc, _AOV_BINS => last_edge,
        "transform" => Any[Dict("calculate" => _bin_range(last_edge), "as" => "bin")])
    for (i, ((lo, hi), width)) in enumerate(zip(bands, widths))
        field = "__aov_interval_$i"
        _push_estimate!(hover, "median", lo, hi; field, count_bounds=true)
        push!(tips, _tooltip_entry(field, "nominal", _LocaleText("band", width)))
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
    # visible through the gaps. Use the same legends as visual(label=…), in the
    # words of the tooltip rows (`_LOCALE_WORDS`).
    prediction = pop!(layers)
    widths = _ppc_width_label.(a.probs)
    for (band, width) in zip(layers, widths)
        band["_aov_label"] = _LocaleText("band", width)
        # Keep the short dashes visible over the overlapping fills.
        band["mark"]["opacity"] *= 0.4
    end
    observed = deepcopy(prediction)
    observed["encoding"]["y"]["field"] = "observed"
    observed["mark"] = Dict{String,Any}("type" => "line", "strokeWidth" => 2, "style" => _AOV_INK)
    observed["_aov_label"] = _LocaleText("observed")
    prediction["mark"]["strokeDash"] = [6, 4]
    prediction["_aov_label"] = _LocaleText("predictive_median")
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
    push!(layers, _histogram_hover(x_label, bands, widths, last_edge))
    Dict{String,Any}("data" => data_to_vl(table), "layer" => layers)
end

function analysis_to_vl(a::LineRibbonAnalysis, layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    x, y, color = _mapped(layer, 1, "x"), _mapped(layer, 2, "y"), _mapped(layer, :color)
    group_field = something(_mapped(layer, :group).field, "draw")
    facet, facet_fields = _extract_facet_info(layer)

    detail_strs = string.(a.detail_fields)
    summary = compute_ribbon_summary(table, x.field, y.field, group_field, a.probs; color_field=color.field, facet_fields, detail_fields=detail_strs)

    band_cols = _prob_bands(a.probs)

    _ribbon_to_vl(summary, x.field, x.label, y.label, "__median__", band_cols;
        x_type=_ribbon_x_type(Tables.getcolumn(table, Symbol(x.field))),
        color, detail_fields=detail_strs,
        facet, show_line=a.show_line, is_sublayer,
        estimate=(:median, _estimate_width(a.probs)),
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
    facet, facet_fields = _extract_facet_info(layer)
    detail_strs = string.(a.detail_fields)

    band_cols = _band_columns(a.bands)
    _check_band_columns(table, "lineribbon", band_cols, "x" => x_field, "median" => median_col)

    # The dataset is the table's own rows, written as a plain layer's
    # (`data_to_vl`): a page fills it by name, reads it from an address or binds
    # it to the browser's columns. The single-x glyph marks these rows in Julia
    # (`__single_x__`), which rows a page sends lack, so a named or addressed
    # table is refused then; a bound one is refused at render (`_bound_dataset`).
    rows = data_to_vl(table)
    values = get(rows, "values", nothing)
    summary = values isa AbstractVector{<:AbstractDict{String}} ? values : table_to_rows(table)
    marked() = _refuse_by_url(table, "$(_tidybayes_name(a)) marks its rows in Julia (`__single_x__`) when a " *
        "group sits at a single x, for that group's point-and-interval glyph (`single_x_glyph=false` leaves " *
        "them as given)")

    _ribbon_to_vl(summary, x_field, x_label, y_label, median_col, band_cols;
        x_type=_ribbon_x_type(Tables.getcolumn(table, Symbol(x_field))),
        color=_mapped(layer, :color), detail_fields=detail_strs,
        facet, show_line=a.show_line, is_sublayer,
        estimate=_bands_estimate(median_col, first(band_cols), a.probs, a.point),
        single_x_glyph=a.single_x_glyph, facet_fields,
        fixed_color=_analysis_fixed_color(layer, _ribbon_name(a)),
        data=rows, on_marked_rows=marked)
end

function analysis_to_vl(a::DotIntervalAnalysis, layer::Layer; is_sublayer=false)
    f = _extract_interval_fields(layer, a.orientation)
    summary, details = _interval_summary(a, f)
    offset = _interval_offset(summary, f)
    # A fixed colour paints the dots and the rules, replacing the rules' default ink.
    fixed_mark = _interval_fixed_mark(layer, _tidybayes_name(a), f.color.field)

    # Quantile dots, each row its keys and then its quantile (`compute_interval_summary`)
    vals = Tables.getcolumn(f.table, Symbol(f.value.field))
    key_fields = String[k for k in [f.group.field, f.color.field, f.facet_fields..., details...] if !isnothing(k)]
    dot_rows = _Row[]
    for (key, idxs) in _group_indices(_key_columns(f.table; fields=key_fields), length(vals))
        v = sort!(vals[idxs])
        for i in 1:a.n_dots
            row = _key_row(key_fields, key)
            row["quantile"] = quantile(v, (i - 0.5) / a.n_dots; sorted=true)
            push!(dot_rows, row)
        end
    end
    dot_enc = Dict{String,Any}(
        f.axes.value => Dict{String,Any}("field" => "quantile", "type" => "quantitative", "title" => f.value.label,
                                         "bin" => Dict{String,Any}("maxbins" => 40)),
        "size" => Dict{String,Any}("aggregate" => "count", "legend" => nothing),
    )
    _add_group_color_encoding!(dot_enc, f, offset; group_color=isempty(fixed_mark))

    bands = _prob_bands(a.probs)
    interval_layers = _interval_layers(f, offset, bands, _interval_styles(a, length(bands)), fixed_mark;
        titled=false, rule_mark=isempty(fixed_mark) ? Dict{String,Any}("style" => _AOV_INK) : fixed_mark,
        size=_interval_point_area(a))
    _add_analysis_tooltips!(interval_layers, _interval_tooltips(f, a.point, _estimate_width(a.probs));
        estimate=("__point__", first(bands)...))

    layers = Dict{String,Any}[
        Dict{String,Any}(
            "data" => Dict{String,Any}("values" => dot_rows),
            "mark" => merge(Dict{String,Any}("type" => "circle", "opacity" => 0.6, "size" => 30), fixed_mark),
            "encoding" => dot_enc,
        ),
        Dict{String,Any}("data" => Dict{String,Any}("values" => summary), "layer" => interval_layers),
    ]

    spec = Dict{String,Any}("layer" => layers)
    if !is_sublayer
        spec["\$schema"] = VL_SCHEMA
        # The dots and the summary are two tables, each on its own layer, and a
        # facet splits only the data its layers inherit: merge them into the
        # facet's one table (`_facet_source!`). A sublayer keeps them, since
        # `layers_to_vl` merges them with its sibling layers' tables.
        if !isempty(f.facet)
            merged, seen = AbstractDict{String,Any}[], Dict{UInt,String}()
            for l in layers
                vals = pop!(l, "data")["values"]
                _facet_source_filter!(l, _facet_source!(merged, seen, vals))
            end
            spec["data"] = Dict{String,Any}("values" => merged)
        end
    end
    _wrap_with_facet!(spec, f.facet)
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

function _check_ridgeline(layer)
    _refuse_by_url(extract_data(layer), "density() with `y=` computes its curves in Julia")
    _layer_handler(layer).direction === :y && throw(ArgumentError("vdraw: density(direction=:y) with `y=` " *
        "is not supported: the browser stacks its curves over x. Leave `direction` out, or draw the figure with `sdraw`."))
end

# The options of a `density()` for the browser, checked: `bandwidth` and `limits`
# are `nothing` when left out. `limits` is `(lo, hi)`, or a function that gives it
# from one group's values.
function _density_options(a::DensityAnalysis)
    wrong(what) = throw(ArgumentError("vdraw: density() takes $what"))
    a.kernel isa Automatic || a.kernel === GLM.Normal || throw(ArgumentError("vdraw: density(kernel=$(a.kernel)) " *
        "is not supported: the browser draws a normal kernel. Leave `kernel` out, or draw the figure with `sdraw`."))
    a.direction isa Automatic || a.direction in (:x, :y) || wrong("`direction=:x` or `:y`; got $(repr(a.direction)).")
    a.npoints >= 2 || wrong("`npoints` ≥ 2; got $(a.npoints).")
    bandwidth = a.bandwidth isa Automatic ? nothing : a.bandwidth
    isnothing(bandwidth) || bandwidth isa Real && isfinite(bandwidth) && bandwidth > 0 ||
        wrong("a positive number as `bandwidth`; got $(repr(bandwidth)).")
    limits = a.datalimits isa Automatic ? nothing : a.datalimits isa Tuple{Tuple} ? only(a.datalimits) : a.datalimits
    isnothing(limits) || limits isa Function || limits isa Tuple{Real,Real} && limits[1] < limits[2] ||
        wrong("`datalimits=(lowest, highest)` or a function such as `extrema`; got $(repr(a.datalimits)).")
    (; a.npoints, bandwidth, limits)
end

function density_to_vl(layer::Layer; is_sublayer=false)
    level = _ridgeline_level(layer)
    if !isnothing(level)
        _check_ridgeline(layer)
        return _ridgeline_panels!(density_to_vl(_ridgeline_layer(layer, level, :layout); is_sublayer), 60)
    end
    table = extract_data(layer)
    analysis = _layer_handler(layer)
    haskey(layer.named, :weights) && _refuse_weights(analysis)
    options = _density_options(analysis)
    x, color = _mapped(layer, 1, "value"), _mapped(layer, :color)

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

    # Grouping key: colour first, then the facet fields, deduped —
    # `mapping(:v; col=:p, color=:p)` is a normal spelling and VL rejects a
    # repeated `groupby` field.
    groupby = String[]
    !isnothing(color.field) && push!(groupby, color.field)
    for ff in facet_fields
        ff in groupby || push!(groupby, ff)
    end

    encoding = Dict{String,Any}(
        "x" => Dict{String,Any}("field" => "val", "type" => "quantitative", "title" => x.label),
        "y" => Dict{String,Any}("field" => "dens", "type" => "quantitative", "title" => nothing, "axis" => nothing),
    )
    isnothing(color.field) || (encoding["color"] = _nominal_enc(color))
    _unstack_area!(encoding)
    upright = analysis.direction === :y
    upright && ((encoding["x"], encoding["y"]) = (encoding["y"], encoding["x"]))

    spec = Dict{String,Any}(
        "mark" => Dict{String,Any}("type" => "area", "orient" => upright ? "horizontal" : "vertical", "opacity" => opacity),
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
    # selection or `update_data`, which precomputed rows cannot do. A function
    # as `datalimits` gives each group its own extent, so it takes rows too.
    per_group = options.limits isa Function
    if (!isempty(facet) || per_group) && !isnothing(table)
        _refuse_by_url(table, per_group ? "density() with a function as `datalimits` computes its curves in Julia" :
            "A faceted density() computes its curves in Julia")
        spec["data"] = Dict{String,Any}("values" => compute_density_summary(table, x.field; group_fields=groupby,
            options.npoints, options.bandwidth, limits=something(options.limits, extrema)))
    else
        density_transform = Dict{String,Any}("density" => x.field, "as" => ["val", "dens"])
        !isempty(groupby) && (density_transform["groupby"] = groupby)
        isnothing(options.bandwidth) || (density_transform["bandwidth"] = options.bandwidth)
        isnothing(options.limits) || (density_transform["extent"] = collect(options.limits))
        # The default is Vega's own `maxsteps`; it draws one point more than `steps`.
        options.npoints == 200 || (density_transform["steps"] = options.npoints - 1)
        spec["transform"] = [density_transform]
        !isnothing(table) && (spec["data"] = data_to_vl(table))
    end
    if !is_sublayer
        spec["\$schema"] = VL_SCHEMA
    end
    _wrap_with_facet!(spec, facet)
end

# A band's rows for one group: the group's columns first (its panel and colour),
# as the keys they are, then the band's own (`compute_interval_summary`); a
# group's value wins a column of the same name.
_keyed_rows(rows, fields, key) =
    [_Row((f => k for (f, k) in zip(fields, key))..., (k => v for (k, v) in row if !(k in fields))...) for row in rows]

"""
    compute_linear_ci(xs, ys; npoints=200, interval=:confidence, level=0.95,
                      dropcollinear=false)

Adapt GLM's linear fit and Student-t confidence or prediction intervals to
Vega-Lite rows with fields x, y_hat, y_lo, y_hi. Unknown points are left out
(`_known_points`).
"""
function compute_linear_ci(xs::AbstractVector, ys::AbstractVector;
                           npoints=200, interval=:confidence, level=0.95,
                           dropcollinear=false)
    npoints >= 2 || throw(ArgumentError("linear() bands require npoints ≥ 2"))
    0 < level < 1 || throw(ArgumentError("linear() bands require 0 < level < 1"))
    xs, ys = _known_points(xs, ys)
    model = GLM.lm(hcat(ones(length(xs)), xs), ys; dropcollinear)
    GLM.dof_residual(model) > 0 || throw(ArgumentError(
        "linear() bands require positive residual degrees of freedom in every group"))
    xgrid = range(minimum(xs), maximum(xs); length=npoints)
    band = GLM.predict(model, hcat(ones(npoints), xgrid); interval, level)
    [_Row("x" => x, "y_hat" => y, "y_lo" => lo, "y_hi" => hi)
     for (x, y, lo, hi) in zip(xgrid, band.prediction, band.lower, band.upper)]
end

# The points a fit is computed from. Those with a `missing` or `NaN` value are
# left out, as AlgebraOfGraphics does, and so are infinite ones, as Vega does.
function _known_points(xs, ys)
    keep = [_is_known(x) && _is_known(y) for (x, y) in zip(xs, ys)]
    Float64.(xs[keep]), Float64.(ys[keep])
end

"""
    compute_smooth_fit(xs, ys; npoints=200, span=0.75, degree=2, interval=:confidence, level=0.95)

Adapt Loess.jl's fit and its confidence band to Vega-Lite rows with fields x, y_hat, y_lo,
y_hi, or x and y_hat for `interval=nothing`. Unknown points are left out (`_known_points`).
`y_lo` and `y_hi`
are `nothing` for a fit without residual degrees of freedom, whose band is undefined.
"""
function compute_smooth_fit(xs::AbstractVector, ys::AbstractVector;
                            npoints=200, span=0.75, degree=2, interval=:confidence, level=0.95)
    npoints >= 2 || throw(ArgumentError("smooth() requires npoints ≥ 2"))
    x, y = _known_points(xs, ys)
    isempty(x) && return _Row[]
    model = Loess.loess(x, y; span, degree)
    grid = collect(range(extrema(x)...; length=npoints))
    isnothing(interval) && return [_Row("x" => x, "y_hat" => y) for (x, y) in zip(grid, Loess.predict(model, grid))]
    fit = Loess.predict(model, grid; interval, level)
    bound(v) = isfinite(v) ? v : nothing
    [_Row("x" => x, "y_hat" => y, "y_lo" => bound(lo), "y_hi" => bound(hi))
     for (x, y, lo, hi) in zip(grid, fit.predictions, fit.lower, fit.upper)]
end

_fit_transform(::LinearAnalysis, x, y) =
    Dict{String,Any}("regression" => y, "on" => x, "method" => "linear")
_fit_transform(a::SmoothAnalysis, x, y) =
    Dict{String,Any}("loess" => y, "on" => x, "bandwidth" => a.span)

_fit_band(a::LinearAnalysis, xs, ys, interval) =
    compute_linear_ci(xs, ys; interval, level=a.level, npoints=a.npoints,
                      dropcollinear=a.dropcollinear)
_fit_band(a::SmoothAnalysis, xs, ys, interval) =
    compute_smooth_fit(xs, ys; interval, a.npoints, a.span, a.degree, a.level)

# One band per group of `fields`: each colour in each panel, as Vega-Lite fits
# the lines. Its line is in the same rows.
function _fit_rows(a, table, x, y, fields, interval)
    xs = Tables.getcolumn(table, Symbol(x))
    ys = Tables.getcolumn(table, Symbol(y))
    isempty(fields) && return _fit_band(a, xs, ys, interval)

    # Index once, then visit groups in the sorted key order used for export.
    # A fit has many observations per group. Grow the index with the number
    # of fits instead of reserving a dictionary entry for every observation.
    groups = _group_indices(_key_columns(table; fields), length(xs); group_hint=0)
    rows = _Row[]
    for (key, idx) in sort!(groups; by=first)
        band = _fit_band(a, xs[idx], ys[idx], interval)
        append!(rows, _keyed_rows(band, fields, key))
    end
    rows
end

# A position or colour channel of a fit: titled by the source selector's
# explicit label, and a dict of its own per layer.
function _fit_channel(selector, field; type="quantitative")
    label = _field_label(selector)
    vl_enc(field; type, title=label == _field_name(selector) ? nothing : label)
end

# The parts both fits share: the source columns, and a line over them with the
# browser's own fit in its `transform`.
function _fit_parts(a, layer::Layer)
    # The browser's fits know no weights, nor does Loess.jl.
    haskey(layer.named, :weights) && _refuse_weights(a)
    xsel, ysel = get(layer.positional, 1, :x), get(layer.positional, 2, :y)
    x, y = _field_name(xsel), _field_name(ysel)
    color = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
    # `channel` writes one position channel from its selector and field.
    function encoding(xfield, yfield, channel=_fit_channel)
        enc = Dict{String,Any}("x" => channel(xsel, xfield), "y" => channel(ysel, yfield))
        isnothing(color) || (enc["color"] = _fit_channel(layer.named[:color], color; type="nominal"))
        enc
    end
    transform = _fit_transform(a, x, y)
    mark = Dict{String,Any}("type" => "line")
    isnothing(color) && (mark["color"] = "firebrick")
    facet, facet_fields = _extract_facet_info(layer)
    # Vega-Lite may run a fit before it splits the rows into panels, and the fit
    # keeps only the columns it groups by: the panels' too.
    groupby = unique(String[something(color, String[]); facet_fields])
    isempty(groupby) || (transform["groupby"] = groupby)
    line = Dict{String,Any}("mark" => mark, "transform" => [transform], "encoding" => encoding(x, y))
    (; x, y, line, encoding, facet, fields=unique(String[facet_fields; something(color, String[])]))
end

function _fit_band_layer(encoding, rows)
    encoding["y2"] = vl_enc("y_hi")
    Dict{String,Any}("mark" => vl_mark("area"; opacity=0.2, line=false), "encoding" => encoding,
        "data" => rows, _AOV_INTERVAL => true)
end

# A `linear()` without a band is the browser's own regression line.
function analysis_to_vl(a::LinearAnalysis, layer::Layer; is_sublayer=false)
    isnothing(_resolved_band_interval(a)) || return _computed_fit_to_vl(a, layer; is_sublayer)
    table = extract_data(layer)
    fit = _fit_parts(a, layer)
    isnothing(table) || (fit.line["data"] = data_to_vl(table))
    _wrap_with_facet!(fit.line, fit.facet)
end
analysis_to_vl(a::SmoothAnalysis, layer::Layer; is_sublayer=false) = _computed_fit_to_vl(a, layer; is_sublayer)

_computes_fit(_) = false
_computes_fit(::SmoothAnalysis) = true
_computes_fit(a::LinearAnalysis) = !isnothing(_resolved_band_interval(a))

_refuse_weights(analysis) = throw(ArgumentError("vdraw: $(_fit_name(analysis)) cannot weight its rows, so the figure " *
    "would be drawn as if `weights` were not there. Leave `weights` out" *
    (analysis isa SmoothAnalysis ? "." : ", or draw the figure with `sdraw`.")))
_fit_name(::LinearAnalysis) = "linear()"
_fit_name(::SmoothAnalysis) = "smooth()"
_fit_name(::DensityAnalysis) = "density()"

# --- Fits computed in Julia: smooth(), and linear() with a band ---
#
# Loess.jl or GLM.jl computes the line and the band here, as one table both layers
# draw. The page cannot run them, so each layer also carries, as `_aovFit`, the
# browser's own fit of the source rows: the `transform`, which writes the
# columns the line draws, and the source `data` (absent when that is the
# figure's top-level table; a band's holds at most its name).
# `_browser_fits!` here and `_browserFits` in vendor/aov-runtime.js draw
# that fit instead, and drop the layers marked `band`, when the rows of a fit
# are chosen or changed in the browser.
const _AOV_FIT = "_aovFit"

function _computed_fit_to_vl(a, layer::Layer; is_sublayer=false)
    table = extract_data(layer)
    fit = _fit_parts(a, layer)
    only(fit.line["transform"])["as"] = ["x", "y_hat"]
    # The columns are computed, so the source's name or label is their title.
    titled(selector, field) = vl_enc(field; type="quantitative", title=_field_label(selector))
    line = fit.line
    line["encoding"] = fit.encoding("x", "y_hat", titled)
    isnothing(table) && return _wrap_with_facet!(line, fit.facet)
    source = data_to_vl(table)
    if !isnothing(_bound_binding(table))   # rows the page computes
        line["data"] = source
        return _wrap_with_facet!(line, fit.facet)
    end

    interval = _resolved_band_interval(a)
    rows = Dict{String,Any}("values" => _fit_rows(a, table, fit.x, fit.y, fit.fields, interval))
    line["data"] = rows
    line[_AOV_FIT] = Dict{String,Any}("transform" => pop!(line, "transform"), "data" => source)
    layers = Dict{String,Any}[line]
    if !isnothing(interval)
        band = _fit_band_layer(fit.encoding("x", "y_lo", titled), rows)
        band[_AOV_FIT] = Dict{String,Any}("band" => true, "transform" => deepcopy(line[_AOV_FIT]["transform"]),
            "data" => Dict{String,Any}(k => v for (k, v) in source if k == "name"))
        # A line over all rows keeps its colour in the channel picker, so its
        # band does too.
        haskey(line["encoding"], "color") || (band["_keep_color"] = true)
        pushfirst!(layers, band)
    end
    spec = Dict{String,Any}("layer" => layers)
    if !is_sublayer
        spec["data"] = source
        _inherit_fit_source!(spec)
    end
    _wrap_with_facet!(spec, fit.facet)
end

# The source rows of `spec`'s fits are the figure's top-level table.
_inherit_fit_source!(spec) = foreach(get(get(spec, "spec", spec), "layer", ())) do l
    haskey(l, _AOV_FIT) ? delete!(l[_AOV_FIT], "data") : delete!(l, "data")
end

# Name the computed rows of a finished figure, and write them once: the line
# refers to the table its band holds. Vega-Lite calls the first unnamed table a
# mark draws `source_0`, the name a page changes the figure's rows by, which the
# computed rows never are. The runtime keeps a source of the fit's own under a
# name too, for the data tables. `vconcat` numbers its panels' tables again.
function _name_fit_rows!(spec)
    n, name, rows = 0, "", nothing
    _foreach_mark_unit(spec) do unit
        haskey(unit, _AOV_FIT) && haskey(unit, "data") || return
        given = get(unit["data"], "values", rows)
        if given === rows
            unit["data"] = Dict{String,Any}("name" => name)
        else
            n, rows = n + 1, given
            name = unit["data"]["name"] = "aov_fit_$n"
        end
        source = get(unit[_AOV_FIT], "data", nothing)
        isnothing(source) || startswith(get(source, "name", "aov_"), "aov_") && (source["name"] = name * "_source")
    end
    spec
end

# Draw every computed fit of a spec as the browser fits it, without its band.
_browser_fits!(_) = nothing
_is_fit_band(l) = l isa AbstractDict && haskey(get(l, _AOV_FIT, l), "band")
function _browser_fits!(layers::AbstractVector)
    # A band stands right before its line, which takes its legend selection.
    for (band, line) in zip(layers, Iterators.drop(layers, 1))
        _is_fit_band(band) && haskey(band, "params") &&
            (line["params"] = Any[band["params"]..., get(line, "params", ())...])
    end
    filter!(!_is_fit_band, layers)
    foreach(_browser_fits!, layers)
end
function _browser_fits!(node::AbstractDict)
    fit = pop!(node, _AOV_FIT, nothing)
    if !isnothing(fit)
        delete!(node, "data")
        haskey(fit, "data") && (node["data"] = fit["data"])
        # The layer's other transforms read the drawn columns, except the filter
        # that finds the computed rows in a faceted figure's one table.
        node["transform"] = Any[fit["transform"]...;
            [t for t in get(node, "transform", ()) if !startswith(string(get(t, "filter", "")), "datum.__src === ")]]
    end
    foreach(k -> _browser_fits!(get(node, k, nothing)), ("layer", "hconcat", "vconcat", "concat", "spec"))
    # Without its last interval, a finished figure has no switch for them.
    if haskey(get(node, "_aov", node), "intervals")
        left = false
        _foreach_mark_unit(u -> (left |= haskey(u, _AOV_INTERVAL)), node)
        left || delete!(node["_aov"], "intervals")
    end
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
for cumulative distribution. Produces a step line of the empirical CDF, which
rises from 0 at each group's smallest value, as Makie's does. Rows whose value
is `missing`, `NaN` or infinite are left out, as in `linear()` and `smooth()`
(`_known_points`), so the shares are those of the known values.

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

    # Transforms for the ECDF:
    # 1. Keep the rows with a known x; an unknown one arrives as `null`
    # 2. Sort by x, count and number the rows (per group)
    # 3. Count total (per group)
    # 4. Calculate ecdf = cumulative / total, and a 0 for the curve's foot
    # 5. Fold the two into rows of their own, and keep the foot of the group's
    #    first row only, which is then two points: (x, 0) and (x, ecdf)
    # Not a `flatten` of `[0, ecdf]`: Vega-Lite 5.23 leaves a panel's copy of
    # that transform on the rows before it, and the y domain then misses the curve.
    # The browser filters, not Julia, so that this holds for the rows of a
    # `by_url` source and of `update_data` too. Counted, a `null` sorts first
    # and lifts the whole curve.
    # Without the point at 0 a curve starts in mid-air at its first share, and a
    # group with one distinct x has no extent and is not drawn at all.
    groupby_fields = String[]
    !isnothing(color_field) && push!(groupby_fields, color_field)
    !isnothing(linestyle_field) && push!(groupby_fields, linestyle_field)
    !isnothing(detail_field) && push!(groupby_fields, detail_field)

    known = Dict{String,Any}("filter" => _valid_expr(x_field))
    sort_spec = [Dict{String,Any}("field" => x_field)]

    window1 = Dict{String,Any}(
        "window" => [Dict{String,Any}("op" => "count", "as" => "__cumulative_count__"),
                     Dict{String,Any}("op" => "row_number", "as" => "__ecdf_row__")],
        "sort" => sort_spec,
    )
    window2 = Dict{String,Any}(
        "window" => [Dict{String,Any}("op" => "count", "as" => "__total_count__")],
        "frame" => [nothing, nothing],
    )
    # Also when empty: Vega-Lite 5.23 adds a facet's columns to `groupby`, and
    # fails to compile a facet of a window without one.
    window1["groupby"] = groupby_fields
    window2["groupby"] = groupby_fields

    share = "datum.__cumulative_count__ / datum.__total_count__"
    points = [
        Dict{String,Any}("calculate" => share, "as" => "__ecdf__"),
        Dict{String,Any}("calculate" => "0", "as" => "__ecdf_foot__"),
        Dict{String,Any}("fold" => ["__ecdf_foot__", "__ecdf__"], "as" => ["__ecdf_end__", "__ecdf__"]),
        Dict{String,Any}("filter" => "datum.__ecdf_row__ === 1 || datum.__ecdf_end__ === \"__ecdf__\""),
    ]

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

    spec = Dict{String,Any}(
        "mark"      => mark,
        "transform" => [known; window1; window2; points],
        "encoding"  => encoding,
    )
    if !isnothing(table)
        spec["data"] = data_to_vl(table)
        infer_types!(encoding, table)
    end
    facet, _ = _extract_facet_info(layer)
    _wrap_with_facet!(spec, facet)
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
