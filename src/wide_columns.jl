# wide_columns.jl — a list of columns in a mapping, as one long table
#
# AlgebraOfGraphics draws `mapping([:a, :b], :y)` once per column, and
# `color=dims(1)` tells the columns apart; `sdraw` leaves both to it. Vega-Lite
# reads one column per channel, so for a page the layer gets a long table here,
# before anything reads a selector: its rows once per entry of the lists' common
# shape, a column with each list's values, and one with the entry's label for each
# `dims(…)`. Every entry is a group of its own, as in AoG, so a line never joins two.

struct LongColumns{C,S} <: AnnotatedColumns
    columns::C
    # The table it was made from.
    source::S
end
Base.show(io::IO, c::LongColumns) = print(io, "LongColumns(", getfield(c, :source), ")")

# As for a computed column (src/computed_columns.jl), the browser's rows are not
# these, so `to_node` refuses a bound table.
_bound_binding(c::LongColumns) = _bound_binding(getfield(c, :source))
_column_label(c::LongColumns, name) = _column_label(getfield(c, :source), name)
_holds_labels(c::LongColumns) = _holds_labels(getfield(c, :source))
_note_bound_rows!(::AbstractVector, ::LongColumns) = nothing

_is_list(_) = false
_is_list(::AbstractArray) = true
_dims_of(_) = nothing
_dims_of(d::DimsSelector) = d
_dims_of(sel::Pair) = _dims_of(first(sel))
_is_wide_selector(sel) = _is_list(sel) || !isnothing(_dims_of(sel))
_is_wide(layer::Layer) = !isnothing(layer.data) && !is_pregrouped(layer) &&
    (any(_is_wide_selector, layer.positional) || any(_is_wide_selector, values(layer.named)))

const _WIDE_HELP = "Put the columns into one long table instead: one column with the values, one that names them."

# An entry of a list, computed already: its column, its label and what else it says.
function _list_entry(table, sel)
    source, mods = _selector_parts(sel)
    source isa Union{Symbol,AbstractString} || throw(ArgumentError(
        "mapping: a list of columns holds columns, each with a function or a label if you like; got $(repr(sel)). $_WIDE_HELP"))
    i = findfirst(_is_label, mods)
    own = _own_label(table, Symbol(source))
    # Vega-Lite has no rich text, and the lowering shows the column's name for it.
    (; name=Symbol(source), own, label=!isnothing(i) && mods[i] isa AbstractString ? mods[i] : own, rest=Any[m for m in mods if !_is_label(m)])
end
# What a column is called without a label in the mapping; a computed one by its source.
_own_label(table, name) = something(_column_label(table, name), string(name))
function _own_label(cols::ComputedColumns, name)
    entry = get(_computed(cols), name, nothing)
    isnothing(entry) && return _own_label(_inner_columns(cols), name)
    source = last(entry)
    source isa Union{Symbol,AbstractString} ? _own_label(_inner_columns(cols), Symbol(source)) : _source_text(source)
end

# The index of entry `at` along the dimensions `d` selects, 1 along the others.
_dims_index(d::DimsSelector, at::CartesianIndex) =
    CartesianIndex(ntuple(n -> n in d.dims ? at[n] : 1, length(at)))

# The label of an entry along `d`: those of the positional lists that have the
# whole length of a selected dimension, joined as in AoG.
function _dims_label(d::DimsSelector, at, lists, shape, field)
    parts = String[]
    for n in d.dims, l in lists
        size(l, n) == size(shape, n) || continue
        push!(parts, string(getfield(l[ntuple(k -> k == n ? at[n] : 1, ndims(l))...], field)))
    end
    join(parts, ", ")
end

# The long table of `table` for the lists `lists` (arrays of `_list_entry`), and
# the names of the columns that hold their values; `columns` are those it adds to
# the table's own. Layers with the same lists share it. A tooltip shows these
# names, since such a column has no title.
struct _Long
    table::Any
    lists::Vector{Any}
    shape::Any
    names::Vector{Symbol}
    used::Dict{Symbol,Int}
    keep::Set{Symbol}
    columns::OrderedDict{Symbol,AbstractVector}
    dims::Dict{Any,Any}
end
function _Long(table, lists::Vector{Any}, bases::Vector{String})
    shape = try
        CartesianIndices(Broadcast.combine_axes(lists...))
    catch e
        e isa DimensionMismatch || rethrow()
        throw(ArgumentError("mapping: the lists of columns do not fit together: $(join(map(size, lists), " and ")). " *
            "A second list is a row, `[:y1 :y2]`, to draw every combination, or as long as the first."))
    end
    cols = Tables.columns(table)
    # Validate against the input before reserving any output names.
    used = _column_names(cols)
    for l in lists, e in l
        haskey(used, e.name) || throw(ArgumentError("mapping: the table has no column `$(e.name)`; " *
            "its columns are $(join(("`$c`" for c in Tables.columnnames(cols)), ", "))."))
    end
    long = _Long(table, lists, shape, Symbol[], used, Set{Symbol}(), OrderedDict{Symbol,AbstractVector}(), Dict{Any,Any}())
    for (b, l) in zip(bases, lists)
        push!(long.names, _add_long!(long, b, _list_values(cols, l, shape)))
    end
    long
end
_entry_names(l) = join(("`$(e.name)`" for e in l), ", ")
function _list_values(cols, l, shape)
    allequal(e.rest for e in l) || throw(ArgumentError(
        "mapping: the columns of one list take the same modifiers, such as `nonnumeric` or `scale(:id)`; " *
        "those of $(_entry_names(l)) differ. $_WIDE_HELP"))
    allequal(nonmissingtype(eltype(Tables.getcolumn(cols, e.name))) <: Number for e in l) || throw(ArgumentError(
        "mapping: a list of columns shares one scale, but $(_entry_names(l)) hold numbers and categories. $_WIDE_HELP"))
    # Use the vector-of-vectors reduction also for multidimensional broadcasts.
    reduce(vcat, vec([Tables.getcolumn(cols, _entry_at(l, at).name) for at in shape]))
end
# As broadcasting reads it: a list of length one along a dimension serves all of it.
_entry_at(l, at::CartesianIndex) = l[ntuple(n -> size(l, n) == 1 ? 1 : at[n], ndims(l))...]
function _add_long!(long, base, values)
    name = _new_column!(long.used, base)
    long.columns[name] = values
    name
end
# The finished table: the rows of the table's own columns once per entry, without
# those in `dropped`, and the added ones.
function _finished(long::_Long)
    # Omit columns already stacked, unless some layer also reads them directly.
    listed = _note_computed_from!(Set{Symbol}(e.name for l in long.lists for e in l), long.table)
    dropped = setdiff!(listed, long.keep)
    own = (name => repeat(Tables.getcolumn(long.table, name), length(long.shape))
        for name in Tables.columnnames(long.table) if !(name in dropped))
    LongColumns(NamedTuple(Iterators.flatten((own, pairs(long.columns)))), long.table)
end

# Stop at the first set of names that tells the entries apart.
function _dims_labels(long, positional, d, kinds, ::Nothing)
    for (lists, field) in ((positional, :label), (positional, :own), (positional, :name), (long.lists, :name))
        texts = OrderedSet{String}()
        for i in kinds
            t = _dims_label(d, i, lists, long.shape, field)
            t in texts && break
            push!(texts, t)
        end
        length(texts) == length(kinds) && return collect(texts)
    end
    string.(eachindex(kinds))
end
function _dims_labels(long, positional, d, kinds, f::Renamer)
    seen = Set{String}()
    map(kinds) do i
        v = f(i)
        t = string(something(v isa Sorted ? v.value : v))
        t in seen && throw(ArgumentError(
            "mapping: `dims($(join(d.dims, ", ")))` gives two columns the name $(repr(t)). Give each its own with `renamer`."))
        push!(seen, t)
        t
    end
end

# The column that tells the entries apart along `d`, and the order of its
# values; `f` is a `renamer` or `nothing`.
_dims_column!(long::_Long, positional, d::DimsSelector, f) = get!(long.dims, (d.dims, f, positional)) do
    length(d.dims) > 0 && all(n -> 1 <= n <= ndims(long.shape), d.dims) || throw(ArgumentError(
        "mapping: `dims($(join(d.dims, ", ")))` names a dimension that the lists of columns do not have."))
    at = [_dims_index(d, i) for i in long.shape]
    kinds = sort!(unique(vec(at)))
    texts = _dims_labels(long, positional, d, kinds, f)
    text = Dict(zip(kinds, texts))
    n = isempty(long.shape) ? 0 : length(first(values(long.columns))) ÷ length(long.shape)
    name = _add_long!(long, "column", repeat([text[i] for i in vec(at)]; inner=n))
    name => sorter(texts)
end

function _dims_selector(long, positional, sel)
    source, mods = _selector_parts(sel)
    f = nothing
    if !isempty(mods) && first(mods) isa Renamer
        f = popfirst!(mods)
    end
    all(m -> _is_label(m) || m isa ScaleID, mods) || throw(ArgumentError(
        "mapping: `dims(…)` takes a `renamer`, a label and a scale id; got $(repr(sel)). $_WIDE_HELP"))
    any(_is_label, mods) || pushfirst!(mods, "")
    name, order = _dims_column!(long, positional, source, f)
    _selector_from(name, Any[order; mods])
end

# `layers` with every list of columns replaced (`_is_wide`). Labels and
# functions of the lists' entries are resolved before, integer columns too.
function _widen_selectors(layers::Vector{Layer}; page::Bool=true)
    page && any(_is_wide, layers) || return layers
    longs = IdDict{Any,Dict{Any,_Long}}()
    wide = map(l -> _is_wide(l) ? _widen!(longs, l) : nothing, layers)
    # Every layer's columns first: layers of one long table share the finished one.
    tables = IdDict{_Long,LongColumns}()
    map(layers, wide) do layer, w
        isnothing(w) && return layer
        table = get!(() -> _finished(w.long), tables, w.long)
        Layer(layer.transformation, Columns(table), w.positional, w.named)
    end
end
_widen_selectors(l::Layer; kw...) = only(_widen_selectors(Layer[l]; kw...))
_widen_selectors(l::Layers; kw...) = any(_is_wide, l.layers) ? Layers(_widen_selectors(l.layers; kw...)) : l

# A listed function's column stands for the ones it was computed from, too.
_note_computed_from!(listed, _) = listed
function _note_computed_from!(listed, cols::ComputedColumns)
    for (name, (_, source)) in _computed(cols)
        name in listed || continue
        for s in (source isa Tuple ? source : (source,))
            s isa Union{Symbol,AbstractString} && push!(listed, Symbol(s))
        end
    end
    listed
end
function _note_names!(used, w)
    for sel in Iterators.flatten((w.positional, values(w.named)))
        source, mods = _selector_parts(sel)
        for s in (source, mods...)
            s isa Union{Symbol,AbstractString} && push!(used, Symbol(s))
        end
    end
end

function _widen!(longs, layer)
    table = extract_data(layer)
    selectors = Any[layer.positional; collect(Any, values(layer.named))]
    any(_is_list, selectors) || throw(ArgumentError(
        "mapping: `dims(…)` tells the columns of a list apart, as in `mapping([:a, :b], :y; color=dims(1))`; this mapping has no list."))
    _refuse_by_url(table, "A list of columns in a mapping is drawn from a long table made in Julia"; fix=_WIDE_HELP)
    isnothing(extract_transformation(layer, Union{PrecomputedRibbonAnalysis,PrecomputedIntervalAnalysis})) || throw(ArgumentError(
        "mapping: a `bands=` summary has one centre column, not a list; its bands are columns of their own. $_WIDE_HELP"))
    any(l -> _is_list(l) && isempty(l), selectors) && throw(ArgumentError("mapping: a list of columns is empty."))
    lists = Any[map(s -> _list_entry(table, s), l) for l in selectors if _is_list(l)]
    positional = lists[1:count(_is_list, layer.positional)]
    channels = [[get(("x", "y"), i, "z") for i in eachindex(layer.positional)]; string.(keys(layer.named))]
    bases = length(lists) == 1 ? ["value"] : String["$c value" for (c, s) in zip(channels, selectors) if _is_list(s)]
    by_list = get!(Dict{Any,_Long}, longs, table)
    long = get!(() -> _Long(table, lists, bases), by_list, (lists, bases))
    i = 0
    function widened(sel)
        isnothing(_dims_of(sel)) || return _dims_selector(long, positional, sel)
        _is_list(sel) || return sel
        entries = lists[i += 1]
        # As in AoG, entries with different labels leave the axis without a title.
        label = allequal(e.label for e in entries) ? first(entries).label : ""
        _selector_from(long.names[i], _insert_label!(copy(first(entries).rest), label))
    end
    newpos = Any[widened(s) for s in layer.positional]
    named = Pair{Symbol,Any}[key => widened(s) for (key, s) in zip(keys(layer.named), values(layer.named))]
    _group_entries!(named, long, positional, layer)
    w = (; long, positional=newpos, named=NamedArguments(first.(named), Any[last(p) for p in named]))
    _note_names!(long.keep, w)
    w
end

# Entries that no `dims(…)` tells apart are still groups of their own.
function _group_entries!(named, long, positional, layer)
    splitting = Tuple(n for n in 1:ndims(long.shape) if size(long.shape, n) > 1)
    told(selectors) = Set(n for s in selectors for n in something(_dims_of(s), DimsSelector(())).dims)
    issubset(splitting, told(values(layer.named))) && return named
    # A summary also keeps the places of an axis apart.
    summary = !isnothing(_layer_handler(layer))
    summary && issubset(splitting, told([layer.positional; collect(Any, values(layer.named))])) && return named
    summary && throw(ArgumentError(
        "mapping: this summary would mix the columns of the list. Tell them apart, for example with `color=dims(1)` or `col=dims(1)`."))
    any(p -> first(p) in (:group, :detail), named) && throw(ArgumentError(
        "mapping: a list of columns beside `group=` needs `dims(…)` on another channel, such as `color=dims(1)`. $_WIDE_HELP"))
    push!(named, :group => first(_dims_column!(long, long.lists, DimsSelector(splitting), nothing)) => "")
end
