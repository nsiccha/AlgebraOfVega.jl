# named_tables.jl — a figure's tables a page addresses by name
# (snag `aov-figure-table-ddcf1230`, design decision `06ko147`).
#
# `data(table; name="losses")` writes the table into the lowered Vega-Lite as
# `{"name": "losses", "values": [...]}` wherever it lands: the figure's top
# level, a layer, a `vconcat` panel, both the rule and the label layer of a
# labelled `VLines`/`HLines`. Vega-Lite reads every copy as one dataset of that
# name, so `AoV.updateData(id, rows, "losses")` (and `update_data(id, rows;
# name="losses")`) replaces exactly that table's rows in every layer that draws
# it. Without a name, only the figure's top-level table has a name a page can
# know (`source_0`), and the others are anonymous `{"values": [...]}`.
#
# The name rides on the table (`NamedColumns`, a Tables.jl table, like
# `by_url`'s `AddressedColumns`) to `data_to_vl`, the one writer of a layer's
# raw rows, which adds it. A path that writes rows AoV computes in Julia
# refuses a named table (`_refuse_named`, through `_refuse_by_url`'s callers),
# and so does a faceted figure that merges different tables into one dataset
# (`_facet_address`): the name would not label the rows the figure draws.
#
# Vega-Lite merges inline tables whose rows are equal into one dataset (its
# `findSource`), also a named table into an earlier unnamed one, which then
# takes the name. Two typed-empty tables, a figure's state before a page fills
# it, are equal. So `_name_tables!` gives an unnamed table whose rows equal a
# named one's a name of its own, and checks that one name labels one table.

struct NamedColumns{C} <: Tables.AbstractColumns
    columns::C
    name::String
end

# Field access goes through `getfield`: `Tables.AbstractColumns` turns
# `getproperty` into column lookups.
_named_inner(c::NamedColumns) = getfield(c, :columns)
_table_name(c::NamedColumns) = getfield(c, :name)
_table_name(_) = nothing

Tables.istable(::Type{<:NamedColumns}) = true
Tables.columnaccess(::Type{<:NamedColumns}) = true
Tables.columns(c::NamedColumns) = c
Tables.columnnames(c::NamedColumns) = Tables.columnnames(_named_inner(c))
Tables.getcolumn(c::NamedColumns, i::Int) = Tables.getcolumn(_named_inner(c), i)
Tables.getcolumn(c::NamedColumns, nm::Symbol) = Tables.getcolumn(_named_inner(c), nm)
Tables.getcolumn(c::NamedColumns, ::Type{T}, i::Int, nm::Symbol) where {T} =
    Tables.getcolumn(_named_inner(c), T, i, nm)
Tables.schema(c::NamedColumns) = Tables.schema(_named_inner(c))

Base.show(io::IO, c::NamedColumns) = print(io, "NamedColumns(\"", _table_name(c), "\", ", _named_inner(c), ")")

# What the named table is besides its name: read from an address, or rows a
# page computes in the browser.
_is_by_url(c::NamedColumns) = _is_by_url(_named_inner(c))
_by_url_address(c::NamedColumns) = _by_url_address(_named_inner(c))
_by_url_columns(c::NamedColumns) = _by_url_columns(_named_inner(c))
_bound_binding(c::NamedColumns) = _bound_binding(_named_inner(c))

data_to_vl(c::NamedColumns) = (d = data_to_vl(_named_inner(c)); d["name"] = _table_name(c); d)

# A name lands in the page's script as a quoted JavaScript string
# (`update_data`'s `AoV.updateData(…, '<name>')`) and names a Vega dataset
# beside the ones Vega-Lite and AoV name themselves.
const _TABLE_NAME = r"^[A-Za-z][A-Za-z0-9_-]*$"
const _RESERVED_TABLE_NAME = r"^(source|data)_[0-9]+$"

_check_table_name(name::Symbol) = _check_table_name(String(name))
function _check_table_name(name::AbstractString)
    occursin(_TABLE_NAME, name) || throw(ArgumentError("data(table; name): the name \"$name\" is not a dataset " *
        "name a page can address. Start it with a letter and use letters, digits, `_` and `-` only, " *
        "for example `name=\"losses\"`."))
    (occursin(_RESERVED_TABLE_NAME, name) || startswith(name, "aov_")) && throw(ArgumentError(
        "data(table; name): \"$name\" is a dataset name Vega-Lite or AoV gives tables itself " *
        "(`source_<n>`, `data_<n>`, `aov_…`). Choose another, for example `name=\"losses\"`."))
    String(name)
end
_check_table_name(name) = throw(ArgumentError(
    "data(table; name): the name must be a string, got $(typeof(name)); for example `name=\"losses\"`."))

_named_table(cols, ::Nothing) = cols
_named_table(cols, name) = NamedColumns(cols, _check_table_name(name))

# A path that writes rows AoV computes in Julia refuses a named table: the
# name would label rows the page cannot send (`_refuse_by_url` calls it).
function _refuse_named(table, why::AbstractString)
    name = _table_name(table)
    isnothing(name) && return table
    throw(ArgumentError("$why, so the dataset holds rows AoV computed, not the rows of the table named " *
        "\"$name\", and a page cannot fill it with that table's rows. Refresh this figure with " *
        "`update_spec(id, spec)`, or leave the table unnamed (`data(table)`)."))
end

# Every inline `data` object of a lowered spec (`{"values": [...]}`, with its
# `name` if it has one), the other drawing of a ribbon view (`_aov`) included:
# it reads the same datasets.
_each_inline_data(f, x) = nothing
_each_inline_data(f, v::AbstractVector) = foreach(e -> _each_inline_data(f, e), v)
function _each_inline_data(f, d::AbstractDict)
    for (k, x) in d
        k == "_aovSummary" && continue
        if k == "data" && x isa AbstractDict && get(x, "values", nothing) isa AbstractVector
            f(x)
        else
            _each_inline_data(f, x)
        end
    end
end

# The name an unnamed table gets when its rows equal a named table's: one per
# distinct rows, so equal unnamed tables stay one dataset (as Vega-Lite would
# draw them) and a `vconcat` stack, whose panels were each named alone, gives
# equal rows the same name in every panel.
_unnamed_table_name(values) = "aov_table_" * bytes2hex(sha256(_vl_json(values)))[1:12]

"""
Give every unnamed inline table of `spec` whose rows equal a named table's a
dataset name of its own (`_unnamed_table_name`), so Vega-Lite never draws the
one from the other's rows, and refuse one name on two different tables. Figures
with no named table are left as they are. Returns `spec`.
"""
function _name_tables!(spec)
    named = Dict{String,Any}()   # name => the rows it labels
    unnamed = Any[]
    _each_inline_data(spec) do d
        name = get(d, "name", nothing)
        if name isa AbstractString
            rows = get!(named, name, d["values"])
            rows === d["values"] || isequal(rows, d["values"]) || startswith(name, "aov_") ||
                throw(ArgumentError("Two different tables are named \"$name\" in one figure; a name labels one table, " *
                    "the rows `AoV.updateData(id, rows, \"$name\")` replaces. Give each table its own name."))
        else
            push!(unnamed, d)
        end
    end
    # The names a page gave; AoV's own (`aov_bound`, `aov_keyed_<i>`) keep
    # the datasets they always had.
    given = [rows for (name, rows) in named if !startswith(name, "aov_")]
    isempty(given) && return spec
    for d in unnamed
        vals = d["values"]
        any(rows -> length(rows) == length(vals) && isequal(rows, vals), given) || continue
        d["name"] = _unnamed_table_name(vals)
    end
    spec
end
