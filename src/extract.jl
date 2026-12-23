# --- Extract components from AoG Layer ---

# A layer's `visual(...)` terms, combined as AoG applies them to its processed
# layer (`Visual(::ProcessedLayer)`, in chain order): a specific plot type replaces
# the default `Plot{plot}`, and a later term's attributes win. So a library can add
# `visual(; clip=true)` to an app's `visual(Scatter)` layer. A single term is
# returned as it is; `nothing` when the layer has none.
function extract_visual(layer::Layer)
    visuals = _chain_parts(Visual, layer.transformation)
    isempty(visuals) && return nothing
    length(visuals) == 1 && return only(visuals)
    _combine_visuals(visuals)
end

# Every `T` in a transformation chain, in the order AoG applies them
# (`l * l′` composes `l′.transformation ∘ l.transformation`, so inner first).
_chain_parts(::Type{T}, t::T) where {T} = T[t]
_chain_parts(::Type{T}, t::ComposedFunction) where {T} =
    vcat(_chain_parts(T, t.inner), _chain_parts(T, t.outer))
_chain_parts(::Type{T}, _) where {T} = T[]

_unwrap_columns(cols::Columns) = cols.columns
_unwrap_columns(cols) = cols

function extract_data(layer::Layer)
    isnothing(layer.data) && return nothing
    _unwrap_columns(layer.data)
end

is_pregrouped(layer::Layer) = _layer_pregrouped(layer.data)
_layer_pregrouped(::Nothing) = false
_layer_pregrouped(data) = _columns_pregrouped(_unwrap_columns(data))
_columns_pregrouped(::Pregrouped) = true
_columns_pregrouped(_) = false

# AoG interprets an integer selector as a position in the table's column names.
# Resolve it before any reader derives fields, including analyses and pickers.
# Keep the caller's layer, table and selector modifiers untouched.
_has_column_index(_) = false
_has_column_index(::Integer) = true
_has_column_index(sel::Pair) = _has_column_index(first(sel))
_has_column_index(sel::Union{Tuple,AbstractArray}) = any(_has_column_index, sel)
_has_column_index(layer::Layer) =
    !isnothing(layer.data) && !is_pregrouped(layer) &&
    (any(_has_column_index, layer.positional) || any(_has_column_index, values(layer.named)))

_resolve_column_selector(sel, names) = sel
_resolve_column_selector(sel::Integer, names) = Symbol(names[sel])
_resolve_column_selector(sel::Pair, names) = _resolve_column_selector(first(sel), names) => last(sel)
_resolve_column_selector(sel::Union{Tuple,AbstractArray}, names) = map(s -> _resolve_column_selector(s, names), sel)

function _resolve_column_indices(layer::Layer)
    _has_column_index(layer) || return layer
    names = Tables.columnnames(extract_data(layer))
    Layer(layer.transformation, layer.data,
        Any[_resolve_column_selector(sel, names) for sel in layer.positional],
        NamedArguments(collect(keys(layer.named)),
            Any[_resolve_column_selector(sel, names) for sel in values(layer.named)]))
end

_resolve_column_indices(layers::Layers) = any(_has_column_index, layers.layers) ?
    Layers(map(_resolve_column_indices, layers.layers)) : layers

# Every selector as readers take it: a column of the layer's table by its name.
# A function becomes the column it computes and a column's own label its title
# (src/computed_columns.jl). For a `page`, a list of columns becomes one long table
# (src/wide_columns.jl), and a table whose rows the page brings is refused; `sdraw`
# has every table's rows, and AoG draws lists itself.
_resolve_column_selectors(x::Union{Layer,Layers}; page::Bool=true) =
    _label_selectors(_widen_selectors(_compute_selectors(_resolve_column_indices(x); page); page))

# `spec` with its selectors resolved, so that a function runs once per figure
# however many passes read the layers.
_resolved_figure(x; page::Bool=true) = x
_resolved_figure(x::Union{Layer,Layers}; page::Bool=true) = _resolve_column_selectors(x; page)
function _resolved_figure(v::VegaSpec; page::Bool=true)
    v.drawable isa Union{Layer,Layers} || return v
    drawable = _resolve_column_selectors(v.drawable; page)
    drawable === v.drawable ? v :
        VegaSpec(drawable, v.config, v.layer_encodings, v.layer_transforms, v.layer_options)
end

"""
    pregrouped_to_vl(layer; is_sublayer=false)

Translate a pregrouped AoG layer to Vega-Lite. Flattens grouped vectors
into long-form inline data with "x" (nominal) and "y" (quantitative) columns.
Handles renamer labels on the x axis.
"""
function pregrouped_to_vl(layer::Layer; is_sublayer=false)
    pos = layer.positional

    # Extract x and y grouped data from positional args
    x_arg = pos[1]
    y_arg = length(pos) >= 2 ? pos[2] : nothing

    # Unwrap x: may be Pair(data, renamer) or raw data
    x_data, x_rename = _unwrap_x_arg(x_arg)

    # Collect ordered labels from renamer for sort order
    x_sort = _renamer_sort(x_rename)

    # Flatten grouped vectors into long-form rows
    # `_Row`s, so ⬇ CSV and "Show data" list `x` before `y` (`compute_interval_summary`).
    rows = _Row[]
    n_groups = length(x_data)
    for i in 1:n_groups
        x_vals = x_data[i]
        for j in eachindex(x_vals)
            x_raw = x_vals[j]
            x_label = _apply_rename(x_rename, x_raw)
            row = _Row("x" => x_label)
            if !isnothing(y_arg)
                yval = y_arg[i][j]
                # Skip NaN/Inf values — they produce "infinite extent" VL warnings
                isnothing(_vl_safe(yval)) && continue
                row["y"] = yval
            end
            push!(rows, row)
        end
    end

    # Visual / mark
    vis = extract_visual(layer)
    mark = isnothing(vis) ? "boxplot" : _visual_mark(vis)

    # Encoding
    encoding = Dict{String,Any}()
    x_enc = Dict{String,Any}("field" => "x", "type" => "nominal")
    if !isnothing(x_sort)
        x_enc["sort"] = x_sort
    end
    encoding["x"] = x_enc
    if !isnothing(y_arg)
        encoding["y"] = Dict{String,Any}("field" => "y", "type" => "quantitative")
    end

    # Named mappings (color, etc.); without a `visual`, pregrouped data draws box plots.
    _named_encodings!(encoding, layer.named, isnothing(vis) ? BoxPlot : vis.plottype, mark, nothing)

    # Auto tooltip
    tt = vl_tooltips(encoding)
    !isempty(tt) && (encoding["tooltip"] = tt)

    spec = Dict{String,Any}(
        "data" => Dict{String,Any}("values" => rows),
        "mark" => mark,
        "encoding" => encoding,
    )

    spec
end

_vl_safe(v) = v
_vl_safe(v::Number) = isfinite(v) ? v : nothing

# Pregrouped x-arg may arrive as `data => renamer` or as raw data
_unwrap_x_arg(x) = (x, nothing)
_unwrap_x_arg(x::Pair) = (first(x), last(x))

# Sort labels from a renamer (only AoG.Renamer carries an explicit order)
_renamer_sort(_) = nothing
_renamer_sort(r::Renamer) = [string(l) for l in r.labels]

# Map a raw x-tick value through the optional renamer before stringifying
_apply_rename(::Nothing, x_raw) = string(x_raw)
_apply_rename(r::Renamer, x_raw) = string(r(x_raw).value)
_apply_rename(f::Function, x_raw) = string(f(x_raw))

# Histogram bin spec: integer → maxbins; vector of edges → step + extent
_apply_bins!(_, _) = nothing
_apply_bins!(bp::Dict{String,Any}, n::Integer) = (bp["maxbins"] = Int(n); nothing)
function _apply_bins!(bp::Dict{String,Any}, edges::AbstractVector)
    length(edges) >= 2 || return nothing
    e = collect(float.(edges))
    bp["step"] = e[2] - e[1]
    bp["extent"] = [first(e), last(e)]
    nothing
end

# datalimits: only 2-tuple of Reals is meaningful
_apply_datalimits!(args...) = nothing
function _apply_datalimits!(bp::Dict{String,Any}, dl::Tuple{<:Real,<:Real})
    bp["extent"] = [float(dl[1]), float(dl[2])]
    nothing
end

# One row of a table a figure was given, as `data_to_vl` writes it into the spec
# (`data.values`). Its columns keep the table's order: the browser lists them as
# they come, in "Show data" and in ⬇ CSV (`AoV._rowColumns`), where a `Dict`
# gave hash order, which changes with the set of columns and between Julia
# versions (§R8 of the primer). Code that walks, copies or pads rows takes any
# `AbstractDict` (`_as_row`), never only a `Dict`, or it skips these rows.
const _Row = OrderedDict{String,Any}

function data_to_vl(table)
    isnothing(table) && return nothing
    vals = _table_rows(table)
    _note_bound_rows!(vals, table)
    Dict{String,Any}("values" => vals)
end

# The table's rows as `_Row`s, one per row, holding its columns in order.
# A table read column by column (every `data(df)` table is `Tables.columns(df)`)
# with at least one column becomes a `_TableRows` (below): while `to_node`,
# `vdraw` or `update_spec` lower a figure (`_keeping_columns`), the rows stay
# the table's columns until something reads them as rows, and the columnar
# wire writes them from the columns. Otherwise, as in `to_vegalite`'s result,
# they are built at once, a column at a time (`_TableRows`' `_rows!`). A table
# read row by row, or one with no columns, is converted row by row.
function _table_rows(table)
    Tables.columnaccess(table) || return _rows_by_row(table)
    cols = Tables.columns(table)
    names = Tables.columnnames(cols)
    isempty(names) && return _rows_by_row(table)
    columns = AbstractVector[Tables.getcolumn(cols, name) for name in names]
    n = length(first(columns))
    for (name, col) in zip(names, columns)
        length(col) == n || throw(DimensionMismatch(
            "column \"$name\" holds $(length(col)) values, but the table's first column holds $n"))
    end
    t = _TableRows(String[string(k) for k in names], columns, n)
    _keeping_columns() ? t : _rows!(t)
end

_rows_by_row(table) =
    _Row[_Row(string(k) => _vl_safe(v) for (k, v) in pairs(nt)) for nt in Tables.rowtable(table)]

function _set_column!(rows, key, col)
    length(col) == length(rows) || throw(DimensionMismatch(
        "column \"$key\" holds $(length(col)) values, but the table's first column holds $(length(rows))"))
    for (row, v) in zip(rows, col)
        row[key] = _vl_safe(v)
    end
    rows
end

# --- A table's rows, held as its columns -----------------------------------
#
# The rows of a given table, as `data_to_vl` writes them into a spec, but kept
# as the table's columns. The columnar wire (`_wire_rows`, `to_node.jl`) sends
# them as columns, so a figure `to_node` draws never builds one dictionary per
# row only to read the rows back into columns: for web-sim's Time course
# (17,289 rows over three panels) that round trip was about 15.8 of the 54 MB
# a redraw allocated and a fifth of its time (snag `inline-data-rows-b948f8e9`,
# after `data-to-vl-build-e5ba7163` had made the rows cheaper).
#
# It is the vector of those rows to everything else: any access as rows
# (`getindex`, iteration, `push!`, `copy`, JSON) builds every row once
# (`_rows!`) and from then on works on them, so a pass that reads, pads, tags or
# appends rows sees and changes the same `_Row`s it always did, and the wire
# writes the rows as they then are. Passes on the path of every drawn figure
# read the columns instead (`_row_width`, `_field_values`,
# `_mark_single_x_groups!`, `_find_bound_data!`), so drawing a figure builds
# no rows unless a pass needs them.
#
# Only `to_node`, `vdraw` and `update_spec` lower with these (`_keep_columns`),
# and they serialize the spec before they return, so the table's columns are
# read while the caller's table is as it was given. `to_vegalite` returns built
# rows (`Vector{_Row}`), as before.
mutable struct _TableRows <: AbstractVector{_Row}
    const names::Vector{String}
    const columns::Vector{AbstractVector}
    const n::Int
    @atomic rows::Union{Nothing,Vector{_Row}}
end
_TableRows(names, columns, n) = _TableRows(names, columns, n, nothing)

_keeping_columns() = get(task_local_storage(), :aov_table_columns, false)::Bool
_keep_columns(f) = task_local_storage(f, :aov_table_columns, true)

# The rows, built at the first access as rows: each starts as a copy of one row
# holding the table's keys, so no row hashes a key to insert it or grows, and
# each column is copied by a loop over its own element type (`_set_column!`).
function _rows!(t::_TableRows)
    r = @atomic :acquire t.rows
    isnothing(r) || return r
    template = _Row(k => nothing for k in t.names)
    built = _Row[copy(template) for _ in 1:t.n]
    for (key, col) in zip(t.names, t.columns)
        _set_column!(built, key, col)
    end
    res = @atomicreplace :acquire_release :acquire t.rows nothing => built
    res.success ? built : res.old
end

# The table's columns, or `nothing` once its rows are built (they then hold
# the values, as a pass may have changed them).
_columns_if_unbuilt(t::_TableRows) = isnothing(@atomic :acquire t.rows) ? t : nothing

Base.size(t::_TableRows) = (length(t),)
Base.length(t::_TableRows) = (r = @atomic :acquire t.rows; isnothing(r) ? t.n : length(r))
Base.IndexStyle(::Type{_TableRows}) = IndexLinear()
Base.getindex(t::_TableRows, i::Int) = _rows!(t)[i]
Base.setindex!(t::_TableRows, v, i::Int) = (_rows!(t)[i] = v; t)
Base.iterate(t::_TableRows, s...) = iterate(_rows!(t), s...)
Base.copy(t::_TableRows) = copy(_rows!(t))
for f in (:push!, :pushfirst!, :append!, :prepend!, :insert!, :deleteat!, :keepat!, :resize!, :empty!,
          :sizehint!, :pop!, :popfirst!, :splice!)
    @eval Base.$f(t::_TableRows, args...) = (r = $f(_rows!(t), args...); r === _rows!(t) ? t : r)
end
# Two lowerings of one table (a named table's copies, `_facet_address`) are
# equal without building their rows.
function Base.isequal(a::_TableRows, b::_TableRows)
    (a === b || (!isnothing(_columns_if_unbuilt(a)) && !isnothing(_columns_if_unbuilt(b)) && a.n == b.n &&
        a.names == b.names && all(((x, y),) -> x === y, zip(a.columns, b.columns)))) && return true
    invoke(isequal, Tuple{AbstractArray,AbstractArray}, a, b)
end
Base.filter!(f, t::_TableRows) = (filter!(f, _rows!(t)); t)
Base.sort!(t::_TableRows; kw...) = (sort!(_rows!(t); kw...); t)

# The table's own column for `key` (its values before `_vl_safe`), or
# `nothing` when the table has no such column.
function _column_values(t::_TableRows, key)
    i = findfirst(==(key), t.names)
    isnothing(i) ? nothing : t.columns[i]
end

# Sets `key` to `values` in every row, at the end of the rows' keys or in its
# place when they have it, as `row[key] = v` does. (Unbuilt, the values become
# a column, read through `_vl_safe` like the table's own: for the `Bool`s this
# writes, the same values.)
function _set_row_values!(t::_TableRows, key::String, values::AbstractVector)
    isnothing(_columns_if_unbuilt(t)) && return _set_row_values!(_rows!(t), key, values)
    length(values) == t.n || throw(DimensionMismatch("$(length(values)) values for $(t.n) rows"))
    i = findfirst(==(key), t.names)
    isnothing(i) ? (push!(t.names, key); push!(t.columns, values)) : (t.columns[i] = values)
    t
end
function _set_row_values!(rows::AbstractVector, key::String, values::AbstractVector)
    for (row, v) in zip(rows, values)
        row[key] = v
    end
    rows
end

# How many keys the first row holds (`plot_summary_md`'s column count).
_row_width(vals) = isempty(vals) ? 0 : (row = _as_row(first(vals)); isnothing(row) ? 0 : length(row))
_row_width(t::_TableRows) = isnothing(_columns_if_unbuilt(t)) ? _row_width(_rows!(t)) : (t.n == 0 ? 0 : length(t.names))

# The value of `key` in each row that has it, in row order.
_field_values(rows, key) = (row[key] for row in rows if row isa AbstractDict && haskey(row, key))
function _field_values(t::_TableRows, key)
    isnothing(_columns_if_unbuilt(t)) && return _field_values(_rows!(t), key)
    col = _column_values(t, key)
    isnothing(col) ? () : (_vl_safe(v) for v in col)
end

# Whether any row has `key`.
_rows_have_key(rows, key) = any(row -> row isa AbstractDict && haskey(row, key), rows)
_rows_have_key(t::_TableRows, key) = isnothing(_columns_if_unbuilt(t)) ? _rows_have_key(_rows!(t), key) :
    t.n > 0 && key in t.names

"""Vega-Lite `size` matching a scalar Makie Scatter `markersize`.

Makie `markersize` is a nominal length (px); Vega-Lite point `size` is an area,
and the Vega renderer draws points with diameter √size (SVG-measured: size=8 →
r=1.414, size=25 → r=2.5). Makie's default circle glyph spans 1/√2 of the
nominal box (Bezier radius 0.3525 in Makie `src/conversions.jl`; CairoMakie
render measures diameter ≈ 0.705 × markersize), so equal screen extent on both
sides needs `size = (ms/√2)² = ms²/2` — e.g. `markersize=8` → `32`, which Vega
draws 5.7px across, matching the static 5.6px dot. A VL-spelled `size` is
already in Vega units and passes through untouched.
"""
_markersize_to_vl_size(ms::Real) = float(ms)^2 / 2

"""Makie Scatter `markersize` matching a scalar Vega-Lite point `size`.

Inverse of `_markersize_to_vl_size`, for the static (`sdraw`) remap of
VL-spelled visual attributes. Non-positive input passes through: Makie itself
rejects it, and this remap must not invent a new throw site.
"""
function _vl_size_to_markersize(s::Real)
    f = float(s)
    (isfinite(f) && f > 0) ? sqrt(2 * f) : s
end

# Makie `linestyle` symbols → Vega-Lite `strokeDash` arrays (pixel dash/gap
# patterns). A Makie linestyle symbol is a first-class visual attribute, but
# Vega-Lite's `mark.strokeDash` takes `number[]` — a bare symbol serializes to a
# string ("dash") that Vega ignores, so the line renders solid. The static
# (`sdraw`) path renders these symbols natively through Makie, so converting
# here keeps the interactive (`vdraw`) path visually consistent with it. The
# ratios mirror Makie's own `line_diff_pattern` (dash=gap=3, dot=1), scaled ×2
# for on-screen visibility at a typical line width. A numeric array is already a
# VL dash spec and passes through unchanged; `:solid` (or any `nothing`) ⇒ the
# `strokeDash` property is omitted entirely (a solid line, VL's default).
_LINESTYLE_DASH = Dict{Symbol,Any}(
    :solid      => nothing,
    :dash       => [6, 6],
    :dot        => [2, 4],
    :dashdot    => [6, 6, 2, 6],
    :dashdotdot => [6, 6, 2, 4, 2, 6],
)

_linestyle_to_strokedash(v::Symbol) = get(_LINESTYLE_DASH, v, v)
_linestyle_to_strokedash(v) = v

# Makie `marker` symbols → Vega-Lite `shape` names (point-mark property). A
# fixed Makie marker is a first-class visual attribute, but Vega-Lite's
# `mark.shape` takes its own vocabulary (`"circle"`, `"square"`, `"cross"`,
# `"diamond"`, `"triangle-up"`, ...). Passing the AoG kwarg name through as
# `mark.marker` emits a property Vega-Lite ignores, so every fixed-marker
# layer rendered as a circle — while the static (`sdraw`) path renders the
# symbol natively through Makie, a silent vdraw/sdraw divergence. Symbols
# with a Vega counterpart are renamed; anything else passes through as its
# string form (Vega ignores unknown shapes the same way). A data-driven
# `mapping(...; marker=:field)` is untouched — it already becomes a `shape`
# encoding via `_CHANNEL_MAP`.
_MARKER_SHAPE = Dict{Symbol,String}(
    :circle    => "circle",
    :rect      => "square",
    :diamond   => "diamond",
    :cross     => "cross",
    :+         => "cross",
    :utriangle => "triangle-up",
    :dtriangle => "triangle-down",
    :ltriangle => "triangle-left",
    :rtriangle => "triangle-right",
)

_marker_to_shape(v::Symbol) = get(_MARKER_SHAPE, v, string(v))
_marker_to_shape(v) = v

# The mark properties Vega-Lite reads: the `MarkDef`, `BoxPlotDef`,
# `ErrorBarDef` and `ErrorBandDef` property names of the schema of the vendored
# Vega-Lite (5.23.0). A fixed `visual(...)` attribute under one of these names
# reaches the mark as written (the Vega-Lite spelling). Any other name is either
# translated in `visual_attrs_to_mark_props` or reported there: Vega-Lite drops a
# mark property it does not read without a word, so passing a Makie name such as
# `fontsize` through drew the mark as if it had never been set.
const _VL_MARK_PROPERTIES = Set{Symbol}([
    :align, :angle, :aria, :ariaRole, :ariaRoleDescription, :aspect, :band,
    :bandSize, :baseline, :binSpacing, :blend, :borders, :box, :clip, :color,
    :continuousBandSize, :cornerRadius, :cornerRadiusBottomLeft,
    :cornerRadiusBottomRight, :cornerRadiusEnd, :cornerRadiusTopLeft,
    :cornerRadiusTopRight, :cursor, :description, :dir, :discreteBandSize, :dx,
    :dy, :ellipsis, :extent, :fill, :fillOpacity, :filled, :font, :fontSize,
    :fontStyle, :fontWeight, :height, :href, :innerRadius, :interpolate,
    :invalid, :limit, :line, :lineBreak, :lineHeight, :median, :minBandSize,
    :opacity, :order, :orient, :outerRadius, :outliers, :padAngle, :point,
    :radius, :radius2, :radius2Offset, :radiusOffset, :rule, :shape, :size,
    :smooth, :stroke, :strokeCap, :strokeDash, :strokeDashOffset, :strokeJoin,
    :strokeMiterLimit, :strokeOffset, :strokeOpacity, :strokeWidth, :style,
    :tension, :text, :theta, :theta2, :theta2Offset, :thetaOffset, :thickness,
    :ticks, :time, :timeUnitBandPosition, :timeUnitBandSize, :tooltip, :type,
    :url, :width, :x, :x2, :x2Offset, :xOffset, :y, :y2, :y2Offset, :yOffset,
])

# The properties a Vega-Lite composite mark reads: the `ErrorBarDef`,
# `BoxPlotDef` and `ErrorBandDef` property names of the vendored Vega-Lite
# (5.23.0) schema, plus `style`, which `_style_composite_parts` moves onto the
# drawn parts. A composite builds its parts itself and carries only `color`,
# `opacity` and `clip` over to them, so any other mark property on it
# (`strokeWidth`, `strokeDash`, `stroke`, `width`, …) is dropped without a word,
# although the plain marks read it: `visual(Rangebars; linewidth=3.5)` drew the
# error bars at the default width (snag `aov-rangebars-li-830d8b72`).
const _COMPOSITE_MARK_PROPERTIES = Dict{String,Set{String}}(
    "errorbar" => Set(["clip", "color", "extent", "opacity", "orient", "rule", "size",
        "style", "thickness", "ticks", "type"]),
    "boxplot" => Set(["box", "clip", "color", "extent", "invalid", "median", "opacity",
        "orient", "outliers", "rule", "size", "style", "ticks", "type"]),
    "errorband" => Set(["band", "borders", "clip", "color", "extent", "interpolate",
        "opacity", "orient", "style", "tension", "type"]),
)

# The properties the composite mark of plot type `T` reads, or `nothing` when
# `T` draws a plain mark (or none, such as a bare `visual(; color=…)`).
function _composite_mark_properties(T::Type)
    for (PT, mark) in _MARK_MAP
        T <: PT && return get(_COMPOSITE_MARK_PROPERTIES, mark, nothing)
    end
    nothing
end

# Makie `Errorbars`/`Rangebars` attributes → Vega-Lite `errorbar` properties.
# Makie draws each bar as a line `linewidth` wide and, unless `whiskerwidth` is
# 0 (its default), a `whiskerwidth` × `linewidth` rectangle at both ends.
# Vega-Lite's error bar draws the same two parts, a `rule` and `ticks`, and
# reads their widths from its own properties: `thickness` is the rule's stroke
# width and the ticks' thickness, `size` the ticks' length. Makie dashes the bar
# (`linestyle`) but not the whiskers, so a dash goes onto the `rule` part. A
# method returns the properties, or `nothing` when the value has no Vega-Lite
# counterpart (it is then reported); `missing` means the attribute is not one
# translated here.
const _LINE_WIDTH_ATTRS = Union{Val{:linewidth}, Val{:strokewidth}, Val{:strokeWidth}}
_errorbar_mark_props(::Val, v) = missing
_errorbar_mark_props(::_LINE_WIDTH_ATTRS, v) = nothing
_errorbar_mark_props(::_LINE_WIDTH_ATTRS, v::Real) = Dict{String,Any}("thickness" => v)
_errorbar_mark_props(::Val{:whiskerwidth}, v) = nothing
_errorbar_mark_props(::Val{:whiskerwidth}, v::Real) = iszero(v) ? Dict{String,Any}() :
    Dict{String,Any}("size" => v, "ticks" => Dict{String,Any}())
function _errorbar_mark_props(::Union{Val{:linestyle}, Val{:strokeDash}}, v)
    dash = _linestyle_to_strokedash(v)
    isnothing(dash) ? Dict{String,Any}() : Dict{String,Any}("rule" => Dict{String,Any}("strokeDash" => dash))
end

# Merge one attribute's mark properties into the mark. A composite's part
# (`rule`, `ticks`, …) given as an object by two attributes, such as
# `linestyle` and a Vega-Lite `rule=(; strokeCap="round")`, keeps both.
function _merge_mark_props!(props::Dict{String,Any}, p::Dict{String,Any})
    for (k, v) in p
        old = get(props, k, nothing)
        props[k] = _is_part_object(old) && _is_part_object(v) ? merge(_part_dict(old), _part_dict(v)) : v
    end
    props
end
_is_part_object(x) = x isa AbstractDict || x isa NamedTuple
_part_dict(x) = Dict{String,Any}(string(k) => v for (k, v) in pairs(x))

# Makie `Text` attributes → Vega-Lite text-mark properties. A method returns the
# properties, or `nothing` when the value has no Vega-Lite counterpart (it is
# then reported); `missing` means the attribute is not one translated here.
_text_mark_props(::Val, v) = missing
_text_mark_props(::Val{:fontsize}, v) = nothing
_text_mark_props(::Val{:fontsize}, v::Real) = Dict{String,Any}("fontSize" => v)
# Makie turns text counter-clockwise by `rotation` radians; Vega turns it
# clockwise by `angle` degrees.
_text_mark_props(::Val{:rotation}, v) = nothing
_text_mark_props(::Val{:rotation}, v::Real) = Dict{String,Any}("angle" => -rad2deg(v))
# Makie's pixel `offset` points up; Vega's `dy` points down.
_text_mark_props(::Val{:offset}, v) = nothing
_text_mark_props(::Val{:offset}, v::Union{Tuple{Real,Real},AbstractVector{<:Real}}) =
    length(v) == 2 ? Dict{String,Any}("dx" => v[1], "dy" => -v[2]) : nothing
# Makie's `align = (horizontal, vertical)` anchors the text at its position;
# Vega-Lite splits it into `align` and `baseline`. A string is the Vega-Lite
# spelling of the horizontal half and passes as written.
const _TEXT_HALIGN = Dict{Symbol,String}(:left => "left", :center => "center", :right => "right")
const _TEXT_VALIGN = Dict{Symbol,String}(
    :top => "top", :center => "middle", :bottom => "bottom", :baseline => "alphabetic")
_text_mark_props(::Val{:align}, v) = nothing
_text_mark_props(::Val{:align}, v::AbstractString) = Dict{String,Any}("align" => v)
function _text_mark_props(::Val{:align}, v::Tuple{Symbol,Symbol})
    h, b = get(_TEXT_HALIGN, v[1], nothing), get(_TEXT_VALIGN, v[2], nothing)
    (isnothing(h) || isnothing(b)) ? nothing : Dict{String,Any}("align" => h, "baseline" => b)
end
# A font name is a family in both; a Makie font symbol names one of the theme's
# `fonts`, whose default set differs only in weight and style.
const _TEXT_FONT_STYLE = Dict{Symbol,Dict{String,Any}}(
    :regular     => Dict{String,Any}(),
    :bold        => Dict{String,Any}("fontWeight" => "bold"),
    :italic      => Dict{String,Any}("fontStyle" => "italic"),
    :bold_italic => Dict{String,Any}("fontWeight" => "bold", "fontStyle" => "italic"),
)
_text_mark_props(::Val{:font}, v) = nothing
_text_mark_props(::Val{:font}, v::AbstractString) = Dict{String,Any}("font" => v)
_text_mark_props(::Val{:font}, v::Symbol) =
    haskey(_TEXT_FONT_STYLE, v) ? copy(_TEXT_FONT_STYLE[v]) : nothing

# Makie draws a `VLines` rule or a `VSpan` band from `ymin` to `ymax`, and an
# `HLines` rule or an `HSpan` band from `xmin` to `xmax`: fractions of the axis
# (0 its start, 1 its end), with their whole-axis defaults. With the defaults the
# Vega-Lite rule or rect needs nothing, since a mark with no encoding on that axis
# spans the whole plot.
_axis_fraction_attrs(::Type) = (;)
_axis_fraction_attrs(::Type{<:Union{VLines,VSpan}}) = (; ymin=0, ymax=1)
_axis_fraction_attrs(::Type{<:Union{HLines,HSpan}}) = (; xmin=0, xmax=1)

# Any other fraction lowers to the mark's own `y`/`y2` (`x`/`x2`), an expression
# on the size of the group the mark is drawn in, `item.mark.group`: the plot, or
# its facet or concat cell. Vega's y runs down the plot and Makie's fractions run
# up the axis. The `height`/`width` signals are the whole view's, so on them the
# line or band collapses to nothing in a facet cell (measured on Vega-Lite
# 5.23.0; snags `aov-vspan-hspan-3522a3cf`, `vlines-ymin-ymax-d2819705`).
function _axis_fraction_mark_props(fractions::AbstractDict{Symbol}, defaults::NamedTuple)
    lo_k, hi_k = keys(defaults)
    lo, hi = get(fractions, lo_k, defaults[lo_k]), get(fractions, hi_k, defaults[hi_k])
    lo == defaults[lo_k] && hi == defaults[hi_k] && return Dict{String,Any}()
    lo, hi = Float64(lo), Float64(hi)
    expr(e) = Dict{String,Any}("expr" => e)
    lo_k === :ymin ? Dict{String,Any}(
            "y" => expr("item.mark.group.height * (1 - $hi)"),
            "y2" => expr("item.mark.group.height * (1 - $lo)")) :
        Dict{String,Any}(
            "x" => expr("item.mark.group.width * $lo"),
            "x2" => expr("item.mark.group.width * $hi"))
end

_visual_name(vis::Visual) =
    vis.plottype === Plot{:plot} ? "visual(...)" : "visual($(_plotsym(vis.plottype)))"

# Colour values as Makie reads them (`Makie.to_color`, mirrored here so the
# Vega-Lite path needs no Makie): a colour type converts to `RGBA{Float32}`, a
# name or CSS string parses, and a `(colour, alpha)` tuple scales the alpha.
const _RGBAf = Colors.RGBA{Float32}
const _RGBf = Colors.RGB{Float32}
_to_rgba(c::Colors.Colorant) = convert(_RGBAf, c)
_to_rgba(c::Symbol) = _to_rgba(string(c))
_to_rgba(c::AbstractString) = parse(_RGBAf, c)
_to_rgba(c::NTuple{3,Real}) = _RGBAf(c[1], c[2], c[3], 1)
_to_rgba(c::NTuple{4,Real}) = _RGBAf(c[1], c[2], c[3], c[4])
function _to_rgba(c::Tuple{Any,Real})
    col = _to_rgba(c[1])
    _RGBAf(Colors.color(col), Colors.alpha(col) * c[2])
end

# Keep CSS names and expressions as authored. Colour values and (colour, alpha)
# tuples need CSS rather than Julia's printed representation. Resolve them as
# Makie does so non-RGB colour spaces and tuple alpha agree with sdraw; keep
# alpha in the colour, independently of the mark's opacity.
_color_to_css(c) = c
_color_to_css(c::Union{AbstractString,Symbol}) = string(c)
function _color_to_css(c::Union{Colors.Colorant,Tuple{Any,Real}})
    rgba = _to_rgba(c)
    "rgba($(255 * Colors.red(rgba)), $(255 * Colors.green(rgba)), $(255 * Colors.blue(rgba)), $(Colors.alpha(rgba)))"
end

function visual_attrs_to_mark_props(vis::Visual)
    props = Dict{String,Any}()
    # Only a true Scatter becomes a Vega point mark, where `size` is an area.
    # (ScatterLines lowers to a line mark, where `size` is a stroke width.)
    scatter = vis.plottype <: Scatter
    text = vis.plottype <: PlotTypes.Text
    errorbars = vis.plottype <: Union{Errorbars, Rangebars}
    # A composite mark reads only its own properties (`_COMPOSITE_MARK_PROPERTIES`).
    composite = _composite_mark_properties(vis.plottype)
    fraction_defaults = _axis_fraction_attrs(vis.plottype)
    fractions = Dict{Symbol,Real}()
    inks = String[]
    ignored = Symbol[]
    for (k, v) in pairs(vis.attributes)
        sk = string(k)
        text_props = text ? _text_mark_props(Val(k), v) : missing
        errorbar_props = errorbars ? _errorbar_mark_props(Val(k), v) : missing
        p = Dict{String,Any}()  # this attribute's mark properties
        # Map Makie attribute names to Vega mark properties
        if v === :ink && haskey(_AOV_INK_ATTRS, k)
            push!(inks, _AOV_INK_ATTRS[k])
        elseif v === :background && haskey(_AOV_BACKGROUND_ATTRS, k)
            push!(inks, _AOV_BACKGROUND_ATTRS[k])
        elseif k === :inspectable && v isa Bool
            # Not a mark property: the layer's lowering styles every mark it
            # draws (`_apply_layer_passive!`).
        elseif k === :label
            # Not a mark property: the layer's legend entry and readout name
            # (`_apply_layer_labels!`, `_apply_label_legends!`).
        elseif k === :legend
            # Not a mark property: the look of the layer's legend symbols
            # (`_apply_layer_legends!`).
        elseif k === :text_position && vis.plottype <: _RefPositioned
            # Not a mark property: where the layer's `text` labels stand
            # (`_apply_layer_text_position!`, src/ref_labels.jl). A value other
            # than `:above` or `:inside` is refused here.
            _ref_text_position(v)
        elseif !ismissing(errorbar_props)
            isnothing(errorbar_props) ? push!(ignored, k) : merge!(p, errorbar_props)
        elseif k === :opacity || k === :alpha
            # Makie's `alpha` fades the whole plot, a bar's or polygon's outline
            # with its fill, as Vega-Lite's `opacity` does. The Vega-Lite
            # `fillOpacity` and `strokeOpacity` fade one side only and pass as
            # written below: folding `fillOpacity` in here hid the outline of
            # `visual(BarPlot; fillOpacity=0, stroke="red")` with its fill
            # (snag `aov-fillopacity-893e8d27`).
            p["opacity"] = v
        elseif k === :color
            p["color"] = _color_to_css(v)
        elseif k === :strokecolor
            p["stroke"] = _color_to_css(v)
        elseif k === :stroke || k === :fill
            p[sk] = _color_to_css(v)
        elseif k === :strokeDash || k === :linestyle
            dash = _linestyle_to_strokedash(v)
            isnothing(dash) || (p["strokeDash"] = dash)
        elseif k === :marker
            p["shape"] = _marker_to_shape(v)
        elseif k === :markersize
            p["size"] = (scatter && v isa Real) ? _markersize_to_vl_size(v) : v
        elseif k === :size
            p["size"] = v
        elseif k === :strokeWidth || k === :linewidth || k === :strokewidth
            p["strokeWidth"] = v
        elseif !ismissing(text_props)
            isnothing(text_props) ? push!(ignored, k) : merge!(p, text_props)
        elseif haskey(fraction_defaults, k)
            # Both ends are lowered together, after the loop.
            v isa Real && isfinite(v) ? (fractions[k] = v) : push!(ignored, k)
        elseif k in _VL_MARK_PROPERTIES
            p[sk] = v
        else
            push!(ignored, k)
        end
        # A property the composite mark does not read would be dropped by
        # Vega-Lite without a word, so it is reported with the rest.
        if !isnothing(composite) && any(!in(composite), keys(p))
            filter!(kv -> first(kv) in composite, p)
            k in ignored || push!(ignored, k)
        end
        _merge_mark_props!(props, p)
    end
    # Makie draws the whiskers in the bar's colour and opacity. Vega-Lite gives
    # an error bar's ticks its default mark colour at 0.7 opacity, while the
    # rule is black (`config.rule`), so the caps get the rule's look, as
    # Vega-Lite's own box-plot whisker ticks do (`color: "black", opacity: 1`).
    # A colour mapping still wins (an encoding beats a mark property), and a
    # fixed `color` or opacity on the mark reaches the ticks, so neither is set
    # over one.
    if errorbars && haskey(vis.attributes, :whiskerwidth) && get(props, "ticks", nothing) isa AbstractDict
        caps = Dict{String,Any}()
        haskey(props, "opacity") || (caps["opacity"] = 1)
        haskey(vis.attributes, :color) || (caps["color"] = "black")
        props["ticks"] = merge(caps, _part_dict(props["ticks"]))
    end
    isempty(fractions) || merge!(props, _axis_fraction_mark_props(fractions, fraction_defaults))
    mark_name =isnothing(composite) ? "no Vega-Lite mark counterpart" :
        "no counterpart on the Vega-Lite `$(plottype_to_mark(vis.plottype))` mark it draws"
    isempty(ignored) || @warn "AlgebraOfVega: `$(_visual_name(vis))` sets $(join(("`$k`" for k in ignored), ", ")) with $mark_name; vdraw and vsave ignore $(length(ignored) == 1 ? "it" : "them")." _id=(:aov_unread_visual_attrs, vis.plottype, Tuple(ignored)) maxlog=1
    if !isempty(inks)
        # Named styles let the runtime resolve foreground/background paint at
        # embed time. Keep caller styles first, so the semantic paint wins
        # over their colour defaults.
        styles = get(props, "style", nothing)
        unique!(inks)
        props["style"] = isnothing(styles) && length(inks) == 1 ? only(inks) :
            vcat(isnothing(styles) ? String[] : _style_list(styles), inks)
    end
    props
end

# The Vega-Lite mark of a plain layer's `visual(...)`: the bare mark string when
# nothing qualifies it, else the mark dict with its plot-type defaults and
# visual attributes (a composite mark's style moved onto its drawn parts).
function _visual_mark(vis::Visual)
    mark_type = plottype_to_mark(vis.plottype)
    props = merge(plottype_to_mark_props(vis.plottype), visual_attrs_to_mark_props(vis))
    isempty(props) && return mark_type
    _style_composite_parts(merge(Dict{String,Any}("type" => mark_type), props))
end

# A fixed `visual(; color=…)` on an analysis that draws several marks of its own
# (`lineribbon`/`ribbon`: band areas, the median line, single-x glyph rules; the
# interval analyses: rules and `dotinterval`'s dots) colours all of them but the
# white median point, on every renderer that supports the analysis. Returns the
# authored colour value (a literal, or `:ink`), or `nothing` when the layer's
# visual sets none. The analysis owns every other mark property (graduated band
# opacities, line and rule widths), so any other visual attribute is reported
# rather than silently dropped. `point_size=true` (the analyses whose only point
# is the median, `pointinterval` and `gradient_interval`) also accepts the
# `markersize` that `_interval_point_size` reads. `static=true` is `sdraw`'s
# lowering, where Makie cuts every plot at its axis: `clip=true` holds there
# by itself, and `clip=false` cannot, so it is reported.
function _analysis_fixed_color(layer::Layer, analysis::AbstractString; point_size::Bool=false,
                               static::Bool=false)
    vis = extract_visual(layer)
    isnothing(vis) && return nothing
    # `inspectable` applies to every mark of the layer (`_apply_layer_passive!`),
    # `label` names it (`_apply_layer_labels!`), `legend` restyles its legend symbols
    # (`_apply_layer_legends!`), and `clip` cuts every mark at the frame
    # (`_apply_layer_clip!`).
    applied = point_size ? (:color, :markersize) : (:color,)
    layer_wide(k) = k === :inspectable || k === :label || k === :legend ||
        (k === :clip && !(static && vis.attributes[:clip] === false))
    ignored = [k for k in keys(vis.attributes) if !(k in applied) && !layer_wide(k)]
    isempty(ignored) || @warn "AlgebraOfVega: $analysis applies only a fixed $(join(("`$k`" for k in applied), " and ")) from `visual(...)`; ignoring $(join(("`$k`" for k in ignored), ", "))." maxlog=1
    haskey(vis.attributes, :color) ? vis.attributes[:color] : nothing
end

# The median point of `pointinterval` / `gradient_interval`: `default` (the
# analysis's own Vega area) unless the layer's `visual(; markersize=ms)` sets it.
# A markersize is a length, as on `visual(Scatter; markersize)`, and lowers the
# same way (`ms²/2`), so the point and a scatter dot of one markersize are drawn
# alike. The dark ring thins with a point smaller than the default (at most a
# sixth of its diameter), so a small point still shows white over its interval.
function _interval_point_size(layer::Layer, analysis::AbstractString, default::Real)
    vis = extract_visual(layer)
    (isnothing(vis) || !haskey(vis.attributes, :markersize)) && return (; size=default)
    ms = vis.attributes[:markersize]
    ms isa Real && isfinite(ms) && ms > 0 || throw(ArgumentError(
        "AlgebraOfVega: $analysis takes one positive number as `visual(...; markersize)`, the median point's size in px; got $(repr(ms))."))
    size = _markersize_to_vl_size(ms)
    (; size, strokeWidth=min(1.5, round(sqrt(size) / 6; digits=3)))
end

# The Vega-Lite mark properties of a fixed analysis colour: the same lowering as
# a plain mark's `visual(...; color=…)` (`:ink` becomes the theme-ink style).
_fixed_color_mark_props(::Nothing) = Dict{String,Any}()
_fixed_color_mark_props(color) =
    visual_attrs_to_mark_props(Visual(; color))
