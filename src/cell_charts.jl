# --- Cell charts: one small chart per table row (`cell_charts`) ---
#
# A table column of small charts (a breakdown per row: firms per size class,
# floor area per building function) is a small-multiples figure faceted by the
# table's row key, `mapping(:klasse, :n; layout=:vb_nr)`, whose panels sit in the
# table's cells instead of a grid. AoV lowers the figure once, without the facet
# and stepping one frame per key (`config(frame=…)`, src/frame.jl). The runtime
# fixes every scale to what all keys share (its frame plan), parses the column's
# Vega once and gives each cell a light view of its own key's rows
# (`AoV.cellColumn` / `AoV.cell`, vendor/aov-runtime.js). The `<td>`s (total,
# sort value, Markdown text) are built in the HTMXObjects extension, which owns
# the table's number format.

"""
    CellColumn

The lowered column `cell_charts` builds its cells from: the column's id, the key
column, its Vega-Lite (no facet, one frame per key), the cell size, every key in
the order the data first holds it, and per key the rows of the first layer, the
`category => value` parts and the total.
"""
struct CellColumn
    id::String
    field::String
    vl::Dict{String,Any}
    width::Int
    height::Int
    keys::Vector{Any}
    rows::Dict{Any,Vector{Any}}
    parts::Dict{Any,Vector{Pair{Any,Float64}}}
    totals::Dict{Any,Float64}
end

const _CELL_SIZE = (width=120, height=24)

# A cell's size, and what it leaves out: axes, legends, the frame around the
# plot area and the padding. Prepended to the figure's own config, so an
# authored key wins.
_cell_chrome(width, height) = config(; width, height, padding=0, config=Dict{String,Any}(
    "axis" => Dict{String,Any}("disable" => true),
    "legend" => Dict{String,Any}("disable" => true),
    "view" => Dict{String,Any}("stroke" => nothing)))

_cell_layers(l::Layer) = [l]
_cell_layers(ls::Layers) = ls.layers
_cell_layers(x) = throw(ArgumentError(
    "cell_charts: expected a figure (`data(...) * mapping(...) * visual(...)`, optionally `* config(...)`); got $(typeof(x))."))

_cell_drawable(l::Layer, layers) = only(layers)
_cell_drawable(::Layers, layers) = Layers(layers)

# `layer` without its `layout=` mapping (the table's row key).
function _cell_unfacet(layer::Layer)
    haskey(layer.named, :layout) || return layer
    named = [k => v for (k, v) in pairs(layer.named) if k !== :layout]
    m = AlgebraOfVega.mapping(layer.positional...; named...)
    Layer(layer.transformation, layer.data, m.positional, m.named)
end

# The key column: the `layout=` mapping, the same in every layer that has one.
function _cell_key_field(layers)
    fields = unique(_field_name(l.named[:layout]) for l in layers if haskey(l.named, :layout))
    isempty(fields) && throw(ArgumentError(
        "cell_charts: map the table's row key with `layout=`, e.g. `mapping(:klasse, :n; layout=:vb_nr)`: " *
        "each value of it becomes one cell."))
    length(fields) == 1 || throw(ArgumentError(
        "cell_charts: the layers map different row keys with `layout=` ($(join(fields, ", "))); a column has one key."))
    for l in layers, ch in (:row, :col)
        haskey(l.named, ch) && throw(ArgumentError(
            "cell_charts: a cell chart has no `$ch=` facet; its panels are the table's rows (`layout=:$(only(fields))`)."))
    end
    only(fields)
end

_cell_value_missing(v) = ismissing(v) || isnothing(v)
_cell_value_missing(v::Number) = !isfinite(v)

# The categories of the main layer in the order the chart draws them: a
# `sorter`'s order, the rows' own for `presorted` (`"sort": null`), otherwise
# ascending as Vega-Lite sorts a nominal axis.
function _cell_category_order(sel, cats)
    order = _encoding_sort(sel)
    present = unique(c for c in cats if !_cell_value_missing(c))
    order isa _DataOrder && return Any[present...]
    if !isnothing(order)
        present_set, ordered_set = Set(present), Set(order)
        return Any[[c for c in order if c in present_set];
                   [c for c in present if c ∉ ordered_set]]
    end
    try
        sort!(Any[present...])
    catch
        Any[present...]
    end
end

# Per key: the main layer's rows, and its `category => value` parts. With a value
# positional (`mapping(:klasse, :n)`) a category's value is the sum of its rows'
# values; with only a category (`mapping(:klasse) * frequency()`) it is the number
# of rows. A cell's total is the sum of its parts.
function _cell_parts(layer, field::String)
    t = _refuse_by_url(extract_data(layer), "cell_charts splits the rows into one chart per table row in Julia";
        fix="Pass `cell_charts` the table without `by_url`.")
    rows = Dict{Any,Vector{Any}}()
    order = Any[]
    for r in Tables.rowtable(t)
        k = getproperty(r, Symbol(field))
        _cell_value_missing(k) && continue
        haskey(rows, k) || push!(order, k)
        push!(get!(rows, k, Any[]), r)
    end
    pos = layer.positional
    parts = Dict{Any,Vector{Pair{Any,Float64}}}()
    if isempty(pos)
        for (k, rs) in rows
            parts[k] = Pair{Any,Float64}[]
        end
        return order, rows, parts, Dict{Any,Float64}(k => Float64(length(rs)) for (k, rs) in rows)
    end
    cat = Symbol(_field_name(first(pos)))
    val = length(pos) >= 2 ? Symbol(_field_name(pos[2])) : nothing
    cols = Tables.columnnames(t)
    cat in cols || throw(ArgumentError("cell_charts: the data has no column $(repr(cat))."))
    isnothing(val) || val in cols || throw(ArgumentError("cell_charts: the data has no column $(repr(val))."))
    numeric = !isnothing(val) && Base.nonmissingtype(eltype(Tables.getcolumn(t, val))) <: Real
    cats = _cell_category_order(first(pos), Tables.getcolumn(t, cat))
    # Index the shared order once, then visit only categories present in a cell.
    # Keep repeated authored entries too, matching the order above exactly.
    cat_indices = Dict{Any,Vector{Int}}()
    for (i, c) in enumerate(cats)
        push!(get!(cat_indices, c, Int[]), i)
    end
    for (k, rs) in rows
        sums = Dict{Any,Float64}()
        for r in rs
            c = getproperty(r, cat)
            _cell_value_missing(c) && continue
            v = numeric ? getproperty(r, val) : 1
            _cell_value_missing(v) && continue
            sums[c] = get(sums, c, 0.0) + Float64(v)
        end
        indices = Int[]
        for c in keys(sums)
            append!(indices, cat_indices[c])
        end
        sort!(indices)
        parts[k] = Pair{Any,Float64}[cats[i] => sums[cats[i]] for i in indices]
    end
    totals = Dict{Any,Float64}(k => sum(last, p; init=0.0) for (k, p) in parts)
    order, rows, parts, totals
end

# The position axes on which the figure's own config sets `zero`.
function _cell_authored_zero(cfg)
    out = Set{String}()
    isnothing(cfg) && return out
    props = cfg.properties
    sc = _as_scales(get(props, :scales, nothing))
    if !isnothing(sc)
        for (name, ch) in ((:X, "x"), (:Y, "y"))
            p = get(sc.dict, name, nothing)
            !isnothing(p) && haskey(p, :zero) && push!(out, ch)
        end
    end
    enc = _as_dict(get(props, :encoding, nothing))
    if !isnothing(enc)
        for ch in ("x", "y")
            e = _as_dict(get(enc, ch, nothing))
            s = isnothing(e) ? nothing : _as_dict(get(e, "scale", nothing))
            !isnothing(s) && haskey(s, "zero") && push!(out, ch)
        end
    end
    out
end

_cell_mark_type(m::AbstractString) = m
_cell_mark_type(m::AbstractDict) = string(get(m, "type", ""))
_cell_mark_type(_) = ""

# A breakdown's bars start at zero, so bar lengths compare across cells: the
# value axis of every bar takes `zero=true` (with the scale it shares), unless
# the figure sets `zero` itself. AoV's no-zero default exists for scatter-like
# figures, where Makie draws no zero either.
function _cell_bars_from_zero!(vl::Dict, authored::Set{String})
    for ch in ("x", "y")
        ch in authored && continue
        bars = IdDict{Any,Bool}()
        _each_frame_unit(vl) do unit
            _cell_mark_type(get(unit, "mark", nothing)) == "bar" || return
            enc = _as_dict(get(unit, "encoding", nothing))
            e = isnothing(enc) ? nothing : _as_dict(get(enc, ch, nothing))
            isnothing(e) || (bars[e] = true)
        end
        isempty(bars) && continue
        for group in _shared_scale_groups(vl, ch)
            any(e -> haskey(bars, e), group) || continue
            for e in group
                scale = get!(e, "scale", Dict{String,Any}())
                scale isa Dict && get(scale, "zero", nothing) === false && (scale["zero"] = true)
            end
        end
    end
    vl
end

_cell_size(props, k::Symbol, default) = (v = get(props, k, nothing); v isa Real ? round(Int, v) : default)

"""
    _cell_column(spec, scales=nothing; id=nothing, axis=true) -> CellColumn

Lower a figure faceted by the table's row key (`layout=:key`) for
`cell_charts`: the same figure without the facet, its axes, legend, frame and
padding left out (an authored `config(config=…)` key wins), bars from zero, at
`config(width=…, height=…)` or 120×24 px, stepping one frame per key. `axis`
(`_aov.cells.axis`) lets the runtime draw the shared continuous x axis once, in
the column's header cell.
"""
function _cell_column(spec, scales=nothing; id=nothing, axis::Bool=true)
    v = spec isa VegaSpec ? spec : vlspec(spec)
    layers = _cell_layers(_resolve_column_selectors(v.drawable))
    field = _cell_key_field(layers)
    props = isnothing(v.config) ? Dict{Symbol,Any}() : v.config.properties
    haskey(props, :frame) && throw(ArgumentError(
        "cell_charts: a cell shows one row key and steps no frames; drop `config(frame=…)`."))
    get(props, :select, nothing) isa SelectGroupOptions && throw(ArgumentError(
        "cell_charts: a cell shows its own row key and follows no click selection; drop `config(select=(; …))`."))
    main = findfirst(l -> !isnothing(_frame_table(l, field)), layers)
    isnothing(main) && throw(ArgumentError(
        "cell_charts(… layout=:$field): no layer's data has a column \"$field\"."))
    # Without its facet, a layer's per-key marks are what one frame shows: an
    # unfaceted density() is a Vega-Lite transform that runs per cell.
    unfaceted = [_cell_unfacet(l) for l in layers]
    for l in unfaceted
        isnothing(_frame_table(l, field)) && continue
        what = _frame_unsupported(l)
        isnothing(what) || throw(ArgumentError(
            "cell_charts(… layout=:$field): one layer is $what, whose marks AoV computes in Julia, so its " *
            "rows carry no $field to put in a cell. Summarise per $field yourself and draw the summary with " *
            "the `bands=` form (`lineribbon(bands=…)`, `pointinterval(bands=…)`)."))
    end
    width = _cell_size(props, :width, _CELL_SIZE.width)
    height = _cell_size(props, :height, _CELL_SIZE.height)
    # `config(facet=(; linkyaxes=:none))` unlinks a facet's panels; here the
    # panels are cells, so each cell fits that axis to its own rows. The figure
    # itself has no facet left to resolve.
    own = sort!(collect(keys(_facet_nt_to_resolve_scale(something(_as_nt(get(props, :facet, nothing)), (;))))))
    cfg = isnothing(v.config) ? nothing : Config(Dict{Symbol,Any}(k => x for (k, x) in props if k !== :facet))
    figure = _cell_chrome(width, height) *
        VegaSpec(_cell_drawable(v.drawable, unfaceted), cfg, v.layer_encodings, v.layer_transforms,
            v.layer_options) *
        config(frame=Symbol(field))
    vl = isnothing(scales) ? to_vegalite(figure; interactive=false) : to_vegalite(figure, scales; interactive=false)
    _cell_bars_from_zero!(vl, _cell_authored_zero(v.config))
    get!(vl, "_aov", Dict{String,Any}())["cells"] = Dict{String,Any}("own" => own, "axis" => axis)
    order, rows, parts, totals = _cell_parts(layers[main], field)
    cid = _sanitize_id(something(id, "aov-cells-" * string(hash(_vl_json(vl)), base=16)))
    CellColumn(cid, field, vl, width, height, order, rows, parts, totals)
end

"""
    cell_charts(spec[, scales]; texts=table_texts(), sigdigits=3, id=nothing,
                total=nothing, label=nothing, text=nothing, axis=true) -> CellCharts

Build a column of small charts from a specification faceted by the table's
row key through `layout`. Index the result with `cells[key]` to obtain the
row's HTML table cell. Cells share scales unless the figure unlinks an axis.
Requires `using HTMXObjects` and a host page with `vega_head()`.

`texts` localizes labels and `sigdigits` controls numeric display. The default
total is the sum of values, or the row count for a frequency plot. `total`,
`label`, and `text` customize that calculation, its label, and its Markdown
representation. Missing row keys produce an empty chart and a zero total.

When the cells share a continuous x axis (a value or a time, not categories, and
not unlinked with `config(facet=(; linkyaxes=…))`), the browser draws that axis
once at the bottom of the column's header cell, on the cells' scale and aligned
with their plot area, so the charts can be read off. `axis=false` leaves it out.
"""
function cell_charts end
