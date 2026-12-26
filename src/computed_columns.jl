# computed_columns.jl — a function in a mapping, as a column of the table
#
# AlgebraOfGraphics draws `mapping(:x => f)` from `f` of each row's `x`, and
# `mapping((:a, :b) => f)` from `f(a, b)`. Vega-Lite reads columns, so the values
# are computed here, before anything reads a selector, and join the layer's table
# as a column of their own (`x_computed`). The selector then names that column
# and keeps its label; without one it takes AoG's, the source column's name (none
# for several columns). Everything after this step sees an ordinary column:
# analyses, panels, the picker, tables and CSV.
#
# A page cannot run a Julia function on rows it brings itself, so a table read
# from an address or named for `AoV.updateData` is refused (`_refuse_by_url`), and
# so is one the browser computes, when `to_node` draws it. On any other figure
# `AoV.updateData` refuses rows that lack a computed column which places a mark
# (`_refuseRawRows`, vendor/aov-runtime.js).

# Both computed and long tables add columns. Remember the last suffix for each
# base so that adding many versions of one column never restarts the search.
_column_names(table) = Dict{Symbol,Int}(Symbol(n) => 1 for n in Tables.columnnames(table))
function _new_column!(used, base)
    root = name = Symbol(base)
    n = get(used, root, 0)
    while haskey(used, name)
        name = Symbol(root, "_", n += 1)
    end
    used[name] = 1
    name === root || (used[root] = n)
    name
end

struct ComputedColumns{C} <: AnnotatedColumns
    columns::C
    used::Dict{Symbol,Int}
    # Keep display order, and the source of each column for labels and lists.
    computed::OrderedDict{Symbol,Tuple{AbstractVector,Any}}
    # Functions match by identity, selectors by value.
    recipes::IdDict{Any,Dict{Any,Tuple{Symbol,Any}}}
end
ComputedColumns(columns) = ComputedColumns(columns, _column_names(columns),
    OrderedDict{Symbol,Tuple{AbstractVector,Any}}(), IdDict{Any,Dict{Any,Tuple{Symbol,Any}}}())

_computed(c::ComputedColumns) = getfield(c, :computed)

Tables.columnnames(c::ComputedColumns) = Symbol[Tables.columnnames(_inner_columns(c))..., keys(_computed(c))...]
function Tables.getcolumn(c::ComputedColumns, name::Symbol)
    entry = get(_computed(c), name, nothing)
    isnothing(entry) ? Tables.getcolumn(_inner_columns(c), name) : first(entry)
end
Tables.getcolumn(c::ComputedColumns, i::Int) = Tables.getcolumn(c, Tables.columnnames(c)[i])
Tables.getcolumn(c::ComputedColumns, ::Type{T}, i::Int, name::Symbol) where {T} = Tables.getcolumn(c, name)
Tables.schema(c::ComputedColumns) = (names = Tables.columnnames(c);
    Tables.Schema(names, [eltype(Tables.getcolumn(c, n)) for n in names]))
Base.show(io::IO, c::ComputedColumns) = print(io, "ComputedColumns(", join(keys(_computed(c)), ", "), "; ", _inner_columns(c), ")")

# The browser's columns lack the computed ones, so these rows are not recorded as
# bound, and `to_node` refuses the figure (`_bound_dataset`).
_bound_binding(c::ComputedColumns) = _bound_binding(_inner_columns(c))
_note_bound_rows!(::AbstractVector, ::ComputedColumns) = nothing
_table_name(c::ComputedColumns) = _table_name(_inner_columns(c))

# --- Which part of a selector is a function ---

# A selector's source and what follows it, in order:
# `:x => f => "Label"` is `(:x, [f, "Label"])`.
_selector_parts(sel) = (sel, Any[])
function _selector_parts(sel::Pair)
    source, mods = _selector_parts(first(sel))
    (source, Any[mods; _modifier_list(last(sel))])
end
_modifier_list(m) = Any[m]
_modifier_list(m::Pair) = Any[_modifier_list(first(m)); _modifier_list(last(m))]
_selector_from(source, mods) = isempty(mods) ? source : source => foldr(Pair, mods)

# As in AoG, what follows a column and is neither a label nor a scale id is a
# function. AoV gives `nonnumeric`, `presorted`, `sorter` and `renamer` a
# meaning of their own on the column as it is, and `verbatim` changes nothing.
_is_label(_) = false
_is_label(::AbstractString) = true
_is_computation(f) = !_is_label(f) && !isempty(methods(f))
_is_computation(::Union{Function,Type}) = true
_is_computation(::Union{AbstractString,Symbol,Number,Renamer,ScaleID}) = false
_is_computation(::Union{typeof(nonnumeric),typeof(presorted),typeof(verbatim),typeof(identity)}) = false

_has_computation(sel) = _is_computed_source(sel)
_has_computation(sel::AbstractArray) = any(_has_computation, sel)
_has_computation(sel::Pair) = ((source, mods) = _selector_parts(sel);
    _is_computed_source(source) || any(_is_computation, mods))
# Several columns (AoG's default for them is `tuple`) and a vector of values that
# is no column of the table become a column with or without a function.
_is_computed_source(_) = false
_is_computed_source(::Tuple) = true
_is_computed_source(::DirectData{<:AbstractVector}) = true
_default_computation(_) = identity
_default_computation(::Tuple) = tuple
_has_computation(layer::Layer) = !isnothing(layer.data) && !is_pregrouped(layer) &&
    (any(_has_computation, layer.positional) || any(_has_computation, values(layer.named)))

# --- Computing ---

_source_text(s) = string(s)
_source_text(s::DirectData) = "direct(…)"
_source_text(s::Tuple) = join(map(_source_text, s), "_")

_source_column(cols::ComputedColumns, name::Union{Symbol,AbstractString}) = haskey(getfield(cols, :used), Symbol(name)) ?
    Tables.getcolumn(cols, Symbol(name)) : throw(ArgumentError(
        "mapping: a function is mapped over the column `$name`, which the table does not have. " *
        "Its columns are $(join(("`$n`" for n in Tables.columnnames(cols)), ", "))."))
_source_column(_, d::DirectData{<:AbstractVector}) = d.data
_source_column(cols, d::DirectData) = fill(d.data, Tables.rowcount(cols))
_source_column(_, s) = throw(ArgumentError(
    "mapping: a function takes a column, several columns `(:a, :b) => f` or `direct(values)`; got $(repr(s))."))
_source_columns(cols, s) = (_source_column(cols, s),)
_source_columns(cols, s::Tuple) = map(n -> _source_column(cols, n), s)

# The values as a column holds them, with the modifier that says what they are.
# `f` can end in one of AoV's own (`nonnumeric ∘ f`), whose values are wrappers.
_computed_column(v::AbstractVector) = _computed_column(nonmissingtype(eltype(v)), v)
_computed_column(::Type, v) = (v, nothing)
_computed_column(::Type{Union{}}, v) = (v, nothing)
_computed_column(::Type{<:Tuple}, v) = (map(_or_missing(string), v), nothing)
_computed_column(::Type{<:Verbatim}, v) = (map(_or_missing(x -> x.x), v), verbatim)
_computed_column(::Type{<:NonNumeric}, v) = (map(_or_missing(x -> x.x), v), nonnumeric)
_computed_column(::Type{<:Presorted}, v) = (map(_or_missing(x -> x.x), v), presorted)
_computed_column(::Type{<:Sorted}, v) =
    (map(_or_missing(x -> x.value), v), sorter([s.value for s in sort!(unique(skipmissing(v)))]))
_or_missing(f) = x -> ismissing(x) ? missing : f(x)

# The name of the column that holds `f` of `source` in `cols`, computed once.
function _computed_name!(cols::ComputedColumns, source, f)
    recipes = get!(Dict{Any,Tuple{Symbol,Any}}, getfield(cols, :recipes), f)
    get!(recipes, source) do
        values, modifier = _computed_column(collect(map(f, _source_columns(cols, source)...)))
        base = (source isa DirectData ? "direct" : _source_text(source)) * "_computed"
        name = _new_column!(getfield(cols, :used), base)
        _computed(cols)[name] = (values, source)
        name, modifier
    end
end

_computed_selector!(cols::ComputedColumns, sel) = _has_computation(sel) ? _compute_selector!(cols, sel) : sel
_compute_selector!(cols::ComputedColumns, list::AbstractArray) = map(s -> _computed_selector!(cols, s), list)
function _compute_selector!(cols::ComputedColumns, sel)
    source, mods = _selector_parts(sel)
    at = findall(_is_computation, mods)
    (length(at) > 1 || at == [1] || isempty(at)) || throw(ArgumentError(
        "mapping: a function comes right after its column, `:x => f => \"Label\"`; in $(repr(sel)) it follows " *
        "$(repr(mods[first(at) - 1])). Compose the two, for example `:x => (g ∘ f)`."))
    length(at) > 1 && throw(ArgumentError(
        "mapping: a column takes one function, `:x => f => \"Label\"`; `$(_source_text(source))` has $(length(at)). " *
        "Compose them, `:x => (g ∘ f)`."))
    f, rest = isempty(at) ? (_default_computation(source), mods) : (mods[1], mods[2:end])
    # A single value repeated for every row stays one.
    source isa DirectData && !(source.data isa AbstractVector) && return _selector_from(DirectData(f(source.data)), rest)
    name, modifier = _computed_name!(cols, source, f)
    # The title the column itself has.
    any(_is_label, rest) || _insert_label!(rest, source isa Union{Symbol,AbstractString} ?
        something(_column_label(cols, source), string(source)) : "")
    _selector_from(name, isnothing(modifier) ? rest : Any[modifier; rest])
end

# A `bands=` summary draws its bands from columns of their own, which a function
# on the centre would not reach: the line would leave its bands.
_check_computed_bands(layer::Layer) = _check_computed_bands(extract_transformation(layer, TidybayesAnalysis), layer)
_check_computed_bands(_, layer) = nothing
_check_computed_bands(a::PrecomputedRibbonAnalysis, layer) = _check_computed_bands(a.bands, layer, 2)
_check_computed_bands(a::PrecomputedIntervalAnalysis, layer) =
    _check_computed_bands(a.bands, layer, a.orientation === :vertical ? 2 : 1)
function _check_computed_bands(bands::AbstractVector, layer, i::Int)
    length(layer.positional) >= i && _has_computation(layer.positional[i]) || return
    throw(ArgumentError("mapping: the function on `$(_source_text(first(_selector_parts(layer.positional[i]))))` " *
        "would change the centre of a `bands=` summary and leave its bands, which are the columns " *
        "$(join(("`$lo`–`$hi`" for (lo, hi) in bands), ", ")), as they are. Transform all of them in the table."))
end

"""
    _compute_selectors(layers; page=true)

`layers` with every function in a mapping replaced by the column it computes, in a
table that adds these columns to the layer's own. Layers that draw one table go on
drawing one. With `page`, a table whose rows a page brings is refused.
"""
function _compute_selectors(layers::Vector{Layer}; page::Bool=true)
    any(_has_computation, layers) || return layers
    tables = IdDict{Any,ComputedColumns}()
    # Compute every layer's columns first, so that layers sharing a table share the
    # finished one, also a layer that maps no function itself.
    selectors = map(layers) do layer
        _has_computation(layer) || return nothing
        table = extract_data(layer)
        page && _refuse_by_url(table, "This mapping computes a column in Julia (a function `:x => f`, " *
            "several columns `(:a, :b)` or `direct(values)`)";
            fix="Compute the column in the table, or pass this layer its table without `by_url`.")
        _check_computed_bands(layer)
        cols = get!(() -> ComputedColumns(table), tables, table)
        (Any[_computed_selector!(cols, s) for s in layer.positional],
            NamedArguments(collect(keys(layer.named)), Any[_computed_selector!(cols, s) for s in values(layer.named)]))
    end
    map(layers, selectors) do layer, selector
        cols = get(tables, extract_data(layer), nothing)
        isnothing(cols) && return layer
        positional, named = something(selector, (layer.positional, layer.named))
        Layer(layer.transformation, Columns(cols), positional, named)
    end
end
_compute_selectors(l::Layer; kw...) = only(_compute_selectors(Layer[l]; kw...))
_compute_selectors(l::Layers; kw...) = any(_has_computation, l.layers) ? Layers(_compute_selectors(l.layers; kw...)) : l

# --- A column's own label ---
#
# AoG titles a column by its table's `label` metadata, which a DataFrame holds
# (`colmetadata!(df, :x, "label", "Dose (mg)")`). A selector without a label is
# given it here, so `vdraw` and `sdraw` title the column alike.

const _DataAPI = Tables.DataAPI

# The label of column `name`, `nothing` without one. A wrapper answers for the
# table it holds, which lacks the columns a mapping computed.
_column_label(c::AnnotatedColumns, name) = _column_label(_inner_columns(c), name)
_column_label(table, name) = _holds_labels(table) && Symbol(name) in Tables.columnnames(table) &&
    "label" in _DataAPI.colmetadatakeys(table, Symbol(name)) ?
    string(_DataAPI.colmetadata(table, Symbol(name), "label")) : nothing
_holds_labels(c::AnnotatedColumns) = _holds_labels(_inner_columns(c))
_holds_labels(table) = _DataAPI.colmetadatasupport(typeof(table)).read

# As in AoG, a scale id follows the label.
_insert_label!(mods, label) = insert!(mods, something(findfirst(m -> m isa ScaleID, mods), length(mods) + 1), label)

function _labelled_selector(table, list::AbstractArray)
    labelled = map(s -> _labelled_selector(table, s), list)
    all(splat(===), zip(labelled, list)) ? list : labelled
end
function _labelled_selector(table, sel)
    source, mods = _selector_parts(sel)
    source isa Union{Symbol,AbstractString} || return sel
    # A Symbol names another column (the channel picker's combined one).
    any(m -> _is_label(m) || m isa Symbol, mods) && return sel
    label = _column_label(table, source)
    isnothing(label) ? sel : _selector_from(source, _insert_label!(mods, label))
end
function _label_selectors(layer::Layer)
    (isnothing(layer.data) || is_pregrouped(layer) || !_holds_labels(extract_data(layer))) && return layer
    table = extract_data(layer)
    positional = Any[_labelled_selector(table, s) for s in layer.positional]
    named = Any[_labelled_selector(table, s) for s in values(layer.named)]
    all(splat(===), zip(positional, layer.positional)) && all(splat(===), zip(named, values(layer.named))) && return layer
    Layer(layer.transformation, layer.data, positional, NamedArguments(collect(keys(layer.named)), named))
end
function _label_selectors(layers::Layers)
    labelled = map(_label_selectors, layers.layers)
    all(splat(===), zip(labelled, layers.layers)) ? layers : Layers(labelled)
end
