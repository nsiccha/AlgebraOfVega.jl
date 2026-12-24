# A figure's automatic summary as a table, for a consumer that renders its own:
# the rows and labels a captioned plot's "Show summary" pane shows.
#
# The pane is written in the browser from the live view's rows
# (`renderPrettySummary` / `_buildPrettyRows` in vendor/aov-runtime.js), because
# those rows change with the channel picker and `update_spec`. This file is the
# same computation for a lowered Vega-Lite spec, which is all a consumer may hold.
# LOCKSTEP with the runtime: test/plot_summary_table.jl compares the two, row by
# row, in Chrome.

# What the lowered rows alone cannot say: the value column's name (a raw-draws
# summary replaces it by `__point__`/`__median__`), which statistic the point is
# (`"point" => "mean"`; absent for the median), whether it counts things
# (`"counts"`, a predictive histogram's), and which columns hold a
# pre-aggregated figure's estimate and bands, each `[lo, hi, width]` plus its
# central mass when the figure states it (`probs=`). `nothing` for a figure
# without an automatic summary. Recorded as `_aovSummary`, not under `_aov`: the runtime
# sizes a plot that carries `_aov` differently from one that does not.
function _summary_meta(spec)
    args = _auto_summary_args(spec)
    isnothing(args) && return nothing
    meta = Dict{String,Any}("value_label" => string(args.value))
    args.point === :mean && (meta["point"] = "mean")
    get(args, :counts, false) && (meta["counts"] = true)
    if args.kind === :precomputed_ribbon
        meta["point_col"] = args.point_col
        meta["bands"] = Any[isnothing(p) ? Any[lo, hi, width] : Any[lo, hi, width, p]
                            for (lo, hi, width, p) in args.bands]
    end
    meta
end

function _record_summary!(vl::AbstractDict, spec)
    meta = _summary_meta(spec)
    isnothing(meta) || (vl["_aovSummary"] = meta)
    vl
end

"""
    plot_summary_table(vl; ci=:outer, sigfigs=nothing, texts, labels=nothing)
    plot_summary_table(spec; kwargs...)

Return summary data for a figure containing interval or ribbon analyses.
The result is a vector of named tuples with `table`, `caption`, `label` and
`columns` fields, or `nothing` when the figure has no supported summary. Each
`table` is a Tables.jl column table under the data's column names, ready for a
separate table renderer; `columns` pairs each name with its heading in the
figure, as `HTMXObjects.render_table(t.table; t.columns)` takes them. The key
columns are those the figure draws or names in a tooltip, and any other that
rows would otherwise share.

Rows follow the key columns, each in the order the figure states for its values
(`sorter`, `presorted`, `scales(…=(; categories))` or a Vega-Lite `sort`), else
by number or text.

An estimate and its interval are one cell, written as the figure's tooltip
writes them: `22 (13–34)`, and in the figure's own language (`locale_config`),
`−0,079 (−0,120 – −0,038)`. The interval's width sets the digits; `sigfigs` gives
every number that many significant digits instead. Numeric row keys retain their
values.

`ci` selects the outer, inner, or nearest requested probability interval.
`texts` supplies caption words (left out, in the page's language); `labels` maps source names to headings, the
`label` of a table (`nothing` for a figure's only summary without one). The
input may be a drawable or the dictionary returned by `to_vegalite`.
"""
function plot_summary_table(vl::AbstractDict; ci=:outer, sigfigs::Union{Nothing,Integer}=nothing,
                            texts::PlotTexts=_page_texts(), labels=nothing)
    isnothing(sigfigs) || 1 <= sigfigs <= 100 ||
        throw(ArgumentError("plot_summary_table: `sigfigs` must be between 1 and 100, got $sigfigs"))
    ci isa Real || string(ci) in ("outer", "inner") ||
        throw(ArgumentError("plot_summary_table: `ci` must be :outer, :inner or a probability, got $(repr(ci))"))
    meta = get(vl, "_aovSummary", nothing)
    meta isa AbstractDict || return nothing
    figure = (; facts=_column_facts(vl), locale=_spec_number_locale(vl), words=_spec_compact_words(vl), sigfigs, texts)
    for rows in _inline_datasets(vl)
        tables = _summary_tables(rows, meta, ci, figure, labels)
        isempty(tables) || return tables
    end
    nothing
end
plot_summary_table(spec::Union{VegaSpec,Layer,Layers}; kwargs...) =
    plot_summary_table(to_vegalite(spec); kwargs...)

# Every `data.values` of a Vega-Lite tree, in the order Vega-Lite numbers its
# sources (`source_0`, `source_1`, …), which is the order the runtime looks
# through them. `_aov` holds another lowering of the figure, not more data.
_inline_datasets(vl::AbstractDict) = filter!(!isempty, _inline_row_sets(vl))

# A dataset's summary tables, one for each source that has a summary. The
# `__aov_pad` rows are not data: they only keep a sparse facet grid's panels.
#
# A figure's only summary needs no heading, so a merged dataset's own `_s1` is not
# given for one. (The pane heads that summary when it lists another layer's rows
# below it.)
function _summary_tables(rows, meta, ci, figure, labels)
    real = [r for r in rows if r isa AbstractDict && get(r, "__aov_pad", nothing) !== true]
    out = NamedTuple{(:label, :caption, :table, :columns),
        Tuple{Union{Nothing,String},String,NamedTuple,Vector{Pair{Symbol,String}}}}[]
    isempty(real) && return out
    summaries = [source => built for (source, group) in _split_by_source(real)
                 for built in (_summary_rows(group, meta, ci, figure),) if !isnothing(built)]
    for (source, built) in summaries
        given = isnothing(source) || isnothing(labels) ? nothing : get(labels, source, nothing)
        own = length(summaries) == 1 && !isnothing(source) && occursin(r"^_s[0-9]+$", source)
        label = !isnothing(given) ? string(given) : own ? nothing : source
        push!(out, (; label, built.caption, built.table, built.columns))
    end
    out
end

# `_splitBySource`: the rows by their `__src`, sources in order of first appearance.
function _split_by_source(rows)
    any(r -> haskey(r, "__src"), rows) || return Pair{Union{Nothing,String},Vector{Any}}[nothing => collect(Any, rows)]
    order = Union{Nothing,String}[]
    groups = Dict{Union{Nothing,String},Vector{Any}}()
    for r in rows
        source = haskey(r, "__src") ? string(r["__src"]) : nothing
        group = get!(groups, source) do
            push!(order, source)
            Any[]
        end
        push!(group, r)
    end
    Pair{Union{Nothing,String},Vector{Any}}[s => groups[s] for s in order]
end

# `_buildPrettyRows`. `nothing` when these rows hold no summary.
function _summary_rows(rows, meta, ci, figure)
    first_row = first(rows)
    point_col = let explicit = get(meta, "point_col", nothing)
        !isnothing(explicit) ? String(explicit) :
            haskey(first_row, "__point__") ? "__point__" :
            haskey(first_row, "__median__") ? "__median__" : nothing
    end
    (isnothing(point_col) || !haskey(first_row, point_col)) && return nothing

    bands = _summary_bands(first_row, get(meta, "bands", nothing))
    isempty(bands) && return nothing
    pick = _summary_pick(bands, ci)

    (; facts, texts) = figure
    hidden = Set{String}([point_col, "__src"])
    for b in bands
        push!(hidden, b.lo, b.hi)
    end
    label = String(get(meta, "value_label", texts.value))
    visible = String[string(c) for c in keys(first_row)
                     if !(string(c) in hidden) && !startswith(string(c), "__") && string(c) != label]
    numeric = Dict(c => _summary_numeric_column(rows, c) for c in visible)
    allkeys = vcat(sort!(filter(c -> !numeric[c], visible)), sort!(filter(c -> numeric[c], visible)))
    keycols = _summary_keys(rows, allkeys, facts.drawn)

    # Rows read along the columns shown, then along the others, each in the
    # order the figure states for it.
    along = vcat(keycols, setdiff(allkeys, keycols))
    places = Dict(c => _summary_places(facts.orders[c], rows, c) for c in along if haskey(facts.orders, c))
    sorted = rows[sort(collect(eachindex(rows)); alg=MergeSort, lt=(i, j) -> _summary_row_less(rows, i, j, along, places))]
    cell(r, c) = _summary_value(get(r, c, nothing))
    names = (Symbol.(keycols)..., Symbol(label))
    columns = ([_summary_key_cell(cell(r, c)) for r in sorted] for c in keycols)
    counts = get(meta, "counts", false) === true
    values = String[_summary_cell(figure.locale, figure.words, cell(r, point_col), cell(r, pick.lo), cell(r, pick.hi);
                                  figure.sigfigs, counts) for r in sorted]
    said(name, source, value=nothing) = (; name, title=something(get(facts.titles, source, nothing), Some(value)),
        tip=get(facts.tips, source, nothing), axis=get(facts.axes, source, nothing))
    headings = _distinct_headings([(said(c, c) for c in keycols)..., said(label, point_col, facts.value)])
    point = get(meta, "point", "median") == "mean" ? texts.mean : texts.median
    caption = replace(texts.interval, "{point}" => point, "{width}" => pick.label)
    (; caption, table=NamedTuple{names}((columns..., values)), columns=Pair{Symbol,String}[names .=> headings;])
end

# --- What a figure says about its data's columns ------------------------------

const _COMPUTED_COLUMN = r"^(?:__point__|__median__|(?:lo|hi)_[0-9]+(?:_[0-9]+)?_)$"

# `_columnFacts` (vendor/aov-runtime.js), which says what each part is and why
# an interval's channel names no column: `titles`, `tips`, `axes` and `orders` by
# column name, the `drawn` columns, and the estimate's label `value`.
function _column_facts(vl::AbstractDict)
    titles, tips, axes = Dict{String,String}(), Dict{String,String}(), Dict{String,String}()
    orders, axis_orders = Dict{String,Any}(), Dict{String,Any}()
    drawn, transforms = Set{String}(), Any[]
    value = Ref{Union{Nothing,String}}(nothing)
    bands = _spec_get(_spec_get(vl, "_aovSummary"), "bands")
    lower = Set{String}(bands isa AbstractVector ? (string(first(b)) for b in bands) : ())
    words(t::AbstractString) = all(isspace, t) ? nothing : String(t)
    words(t::AbstractVector) = words(join(t, " "))
    words(_) = nothing
    function note!(into, name, t)
        t = words(t)
        isnothing(t) || t == name || get!(into, name, t)
    end
    parts(x) = isnothing(x) ? () : x isa AbstractVector ? x : (x,)
    names(x) = sort!(String[string(k) for k in keys(x)])
    function channel(enc, ch, def)
        foreach(c -> channel(nothing, ch, c), parts(_spec_get(def, "condition")))
        field = _spec_get(def, "field")
        field isa AbstractString || return
        name = _vl_field_name(field)
        push!(drawn, name)
        isnothing(_spec_get(def, "aggregate")) || return
        order = _stated_order(def)
        isnothing(order) || get!(ch in ("x", "y") ? axis_orders : orders, name, order)
        pair, title = _spec_get(enc, ch * "2"), _spec_get(def, "title")
        if _spec_get(pair, "field") isa AbstractString && isnothing(words(_spec_get(pair, "title")))
            isnothing(value[]) && (name in lower || occursin(_COMPUTED_COLUMN, name)) && (value[] = words(title))
            return
        end
        note!(titles, name, title)
        foreach(k -> note!(axes, name, _spec_get(_spec_get(def, k), "title")), ("axis", "legend", "header"))
    end
    _each_view(vl) do view
        facet, enc = get(view, "facet", nothing), get(view, "encoding", nothing)
        if _spec_get(facet, "field") isa AbstractString
            channel(nothing, "facet", facet)
        elseif facet isa Union{AbstractDict,NamedTuple}
            foreach(k -> channel(nothing, k, _spec_get(facet, k)), names(facet))
        end
        for ch in (enc isa Union{AbstractDict,NamedTuple} ? names(enc) : String[])
            def = _spec_get(enc, ch)
            if ch != "tooltip"
                channel(enc, ch, def)
                continue
            end
            for t in parts(def)
                field = _spec_get(t, "field")
                field isa AbstractString || continue
                name = _vl_field_name(field)
                push!(drawn, name)
                isnothing(_spec_get(t, "aggregate")) && note!(tips, name, _spec_get(t, "title"))
            end
        end
        append!(transforms, parts(get(view, "transform", nothing)))
    end
    panel_order = _spec_get(_spec_get(vl, "_aov"), "panelOrder")
    panel_order isa AbstractDict && foreach(((name, vals),) -> get!(orders, string(name), vals), pairs(panel_order))
    panels = _spec_get(_spec_get(vl, "_aov"), "panelLabels")
    panels isa AbstractDict && for p in values(panels)
        field = _spec_get(p, "field")
        field isa AbstractString && push!(drawn, field)
    end
    # A drawn column a transform computes shows the columns it reads.
    flows, more = _transform_columns.(transforms), true
    while more
        more = false
        for (; as, reads) in flows
            any(in(drawn), as) && !issubset(reads, drawn) || continue
            union!(drawn, reads)
            more = true
        end
    end
    (; titles, tips, axes, orders=merge(orders, axis_orders), drawn, value=value[])
end

# `_statedOrder`: the order a categorical channel states for its column, as
# Vega-Lite reads it. A scale's list of values comes before `sort`, which is a
# list, `null` (`presorted`: the rows' own order), `"descending"` or a measure
# (`{field, op, order}`). `nothing` for any other, which is drawn ascending.
function _stated_order(def)
    string(_spec_get(def, "type")) in ("quantitative", "temporal") && return nothing
    domain, sort = _spec_get(_spec_get(def, "scale"), "domain"), _spec_get(def, "sort")
    domain isa AbstractVector && return domain
    isnothing(sort) && return _spec_has(def, "sort") ? _DataOrder() : nothing
    sort isa AbstractVector && return sort
    sort isa Union{AbstractString,Symbol} && return string(sort) == "descending" ? "descending" : nothing
    field, op = _spec_get(sort, "field"), string(something(_spec_get(sort, "op"), "min"))
    field isa Union{AbstractString,Symbol} && haskey(_SORT_MEASURES, op) || return nothing
    (; field=_vl_field_name(string(field)), measure=_SORT_MEASURES[op], descending=string(_spec_get(sort, "order")) == "descending")
end
_spec_has(d::AbstractDict, key) = haskey(d, key)
_spec_has(d::NamedTuple, key) = haskey(d, Symbol(key))
const _SORT_MEASURES = Dict{String,Function}("min" => minimum, "max" => maximum, "sum" => sum,
    "mean" => mean, "average" => mean, "median" => median)

# `_statedPlaces`: each row's place in the order stated for column `c`. Values the
# order does not list follow those it does, in the rows' order, as in the chart.
function _summary_places(order, rows, c)
    values = Any[_summary_value(get(r, c, nothing)) for r in rows]
    present = unique(_summary_identity, filter(!isnothing, values))
    listed = order isa AbstractVector ? Any[_summary_value(v) for v in order] : copy(present)
    if order == "descending"
        sort!(listed; alg=MergeSort, lt=(x, y) -> _summary_compare(x, y) > 0)
    elseif order isa NamedTuple
        measured = Dict{Any,Vector{Float64}}()
        for (r, v) in zip(rows, values)
            m = _summary_value(get(r, order.field, nothing))
            _summary_is_number(m) && push!(get!(measured, _summary_identity(v), Float64[]), _js_float(m))
        end
        filter!(v -> haskey(measured, _summary_identity(v)), listed)
        by = Dict(k => (order.descending ? -1 : 1) * order.measure(ms) for (k, ms) in measured)
        sort!(listed; alg=MergeSort, by=v -> by[_summary_identity(v)])
    end
    place = Dict{Any,Int}()
    foreach(v -> get!(place, _summary_identity(v), length(place)), vcat(listed, present))
    Int[get(place, _summary_identity(v), -1) for v in values]       # an empty value has none
end

const _DATUM_COLUMN = r"""\bdatum(?:\.([A-Za-z_$][A-Za-z0-9_$]*)|\["((?:[^"\\]|\\.)*)"\]|\['((?:[^'\\]|\\.)*)'\])"""
# `_transformColumns`: the columns a transform writes and those it reads.
function _transform_columns(t)
    as, reads = String[], String[]
    walk(x::Union{AbstractDict,NamedTuple}, _) = foreach(((k, v),) -> walk(v, string(k)), pairs(x))
    walk(x::Union{AbstractVector,Tuple}, key) = foreach(e -> walk(e, key), x)
    walk(_, key) = nothing
    function walk(x::AbstractString, key)
        key == "as" && return push!(as, x)
        key == "field" && return push!(reads, _vl_field_name(x))
        for m in eachmatch(_DATUM_COLUMN, x)
            push!(reads, isnothing(m[1]) ? replace(something(m[2], m[3]), r"\\(.)" => s"\1") : m[1])
        end
    end
    walk(t, "")
    (; as, reads)
end

# `_distinctHeadings`: the figure's label for each column, the tooltip's, the
# axis' or its name; two that would read alike take their tooltip's label, then
# their name in brackets.
function _distinct_headings(cols)
    heads = String[something(c.title, c.tip, c.axis, c.name) for c in cols]
    for other in ((c, h) -> something(c.tip, h), (c, h) -> h == c.name ? h : "$h ($(c.name))")
        alike = [count(==(h), heads) > 1 for h in heads]
        heads = String[a ? other(c, h) : h for (a, c, h) in zip(alike, cols, heads)]
    end
    heads
end

# `_summaryKeys`: the key columns the figure draws, and an undrawn one where rows
# would otherwise read as the same.
function _summary_keys(rows, keycols, drawn)
    shown = filter(in(drawn), keycols)
    length(shown) == length(keycols) && return keycols
    combinations(cols) = length(Set([_summary_identity(_summary_value(get(r, c, nothing))) for c in cols] for r in rows))
    all_of_them = combinations(keycols)
    combinations(shown) == all_of_them && return shown
    foldl(reverse(keycols); init=keycols) do kept, c
        c in drawn && return kept
        less = filter(!=(c), kept)
        combinations(less) == all_of_them ? less : kept
    end
end
# A key as JSON tells it from another: `true` is not `1`, and `-0.0` is `0`.
_summary_identity(::Nothing) = nothing
_summary_identity(v::Bool) = (:bool, v)
_summary_identity(v::Real) = iszero(v) ? 0.0 : _js_float(v)
_summary_identity(v::AbstractString) = String(v)
_summary_identity(v) = (:json, _vl_json(v))

# The bands, inner to outer: as given (outermost first, `bands=`, with a stated
# central mass as a fourth entry), or read off the `lo_<prob>_`/`hi_<prob>_`
# columns of a raw-draws summary.
function _summary_bands(first_row, explicit)
    T = NamedTuple{(:lo, :hi, :label, :prob),Tuple{String,String,String,Union{Nothing,Float64}}}
    if explicit isa AbstractVector && !isempty(explicit)
        return T[(; lo=String(b[1]), hi=String(b[2]), label=String(b[3]),
                  prob=length(b) >= 4 && b[4] isa Real ? Float64(b[4]) : nothing) for b in Iterators.reverse(explicit)]
    end
    bands = T[]
    for c in keys(first_row)
        m = match(r"^lo_(\d+(?:_\d+)?)_$", string(c))
        (isnothing(m) || !haskey(first_row, "hi_$(m[1])_")) && continue
        prob = parse(Float64, replace(m[1], '_' => '.'))
        push!(bands, (; lo="lo_$(m[1])_", hi="hi_$(m[1])_", label="$(floor(Int, prob * 100 + 0.5))%", prob))
    end
    sort!(bands; by=b -> b.prob)
end

function _summary_pick(bands, ci)
    if ci isa Real && !isnothing(first(bands).prob)
        return argmin(b -> abs(b.prob - ci), bands)
    end
    string(ci) == "inner" ? first(bands) : last(bands)
end

# What a row's value is once it is JSON, which is what the browser and a decoded
# spec hold: a non-finite number is `null`, a date is a string.
_summary_value(v::Nothing) = v
_summary_value(v::Bool) = v
_summary_value(v::AbstractString) = v
_summary_value(::Missing) = nothing
_summary_value(v::Real) = isfinite(v) ? v : nothing
_summary_value(v) = JSON.parse(_vl_json(v))

_summary_is_number(v) = v isa Real && !(v isa Bool)

# A column is numeric when its first value that is not empty is a number.
function _summary_numeric_column(rows, c)
    for r in rows
        v = _summary_value(get(r, c, nothing))
        (isnothing(v) || v == "") && continue
        return _summary_is_number(v)
    end
    false
end

# Whether row `i` reads before row `j` along `keycols`: empty values last, then by
# the order the figure states for a column (`places`), then by value.
function _summary_row_less(rows, i, j, keycols, places)
    for c in keycols
        x, y = _summary_value(get(rows[i], c, nothing)), _summary_value(get(rows[j], c, nothing))
        if isnothing(x) || isnothing(y)
            isnothing(x) && isnothing(y) && continue
            return isnothing(y)
        end
        if haskey(places, c) && places[c][i] != places[c][j]
            return places[c][i] < places[c][j]
        end
        d = _summary_compare(x, y)
        d == 0 || return d < 0
    end
    false
end

# `_compareKeys`: numbers by value, anything else by its text.
function _summary_compare(x, y)
    _summary_is_number(x) && _summary_is_number(y) || ((x, y) = (_summary_text(x), _summary_text(y)))
    x == y ? 0 : x < y ? -1 : 1
end

# Row identifiers keep their values; an empty value is `missing`.
_summary_key_cell(::Nothing) = missing
_summary_key_cell(v) = v

# A cell as the browser writes it (`String(v)`).
_summary_text(::Union{Nothing,Missing}) = ""
_summary_text(v) = string(v)
_summary_text(v::Real) = _js_number_string(v)
_summary_text(v::Bool) = string(v)

# `Number.prototype.toString`: the shortest digits that read back as the same
# double (Julia's `string` finds the same ones), in positional notation for
# 1e-6 ≤ |x| < 1e21 and exponent notation outside it.
function _js_number_string(x::Real)
    f = _js_float(x)
    iszero(f) && return "0"
    isnan(f) && return "NaN"
    isinf(f) && return f > 0 ? "Infinity" : "-Infinity"
    mantissa, exponent = let parts = split(string(abs(f)), 'e')
        parts[1], length(parts) == 2 ? parse(Int, parts[2]) : 0
    end
    whole, fraction = split(mantissa, '.')
    digits = whole * fraction
    point = length(whole) + exponent        # value = 0.<digits> × 10^point
    stripped = lstrip(==('0'), digits)
    point -= length(digits) - length(stripped)
    digits = rstrip(==('0'), stripped)
    k = length(digits)
    body = if k <= point <= 21
        digits * "0"^(point - k)
    elseif 0 < point <= 21
        digits[1:point] * "." * digits[point+1:end]
    elseif -6 < point <= 0
        "0." * "0"^(-point) * digits
    else
        e = point - 1
        (k == 1 ? digits : digits[1:1] * "." * digits[2:end]) * "e" * (e >= 0 ? "+" : "-") * string(abs(e))
    end
    (f < 0 ? "-" : "") * body
end
