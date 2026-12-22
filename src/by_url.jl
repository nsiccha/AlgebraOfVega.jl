# by_url.jl — a layer's rows read by the browser from an address
# (snag `odl-s-framed-reg-a3e457ca`, design decision `0wiwrsc`).
#
# `data(by_url(rows, url))` draws `rows`, but the Vega-Lite AoV emits names
# `url` where the rows would stand: `{"url": url, "format": {"type": "json"}}`.
# The browser fetches them once, and every page that draws the same rows
# carries ~100 bytes instead of them (a static export writes one file per
# address). Julia keeps the rows for everything it reads from them: column
# types, the checks AoV runs, `sdraw` and `vsave`.
#
# `by_url` is a Tables.jl table, so AlgebraOfGraphics' own `data(...)` takes it
# unchanged (no AoV method on `data`): `Tables.columns` returns an
# `AddressedColumns`, which AoG keeps in `Layer.data`, and `data_to_vl` — the
# one writer of a layer's raw rows — dispatches on it. A layer whose drawn rows
# AoV computes in Julia (a summary, a merged faceted dataset, the picker's
# combined columns) cannot be read from the address; those paths refuse it
# through `_refuse_by_url`.

struct ByURL{T}
    rows::T
    url::String
    function ByURL(rows::T, url::String) where {T}
        isempty(url) && throw(ArgumentError("by_url: the address is empty; name the URL the rows are served at"))
        new{T}(rows, url)
    end
end

# A layer's table that carries a fact about itself beside its `columns`: the
# address the browser reads them from (`AddressedColumns`, below) or the name a
# page replaces them by (`NamedColumns`, src/named_tables.jl). It reads as those
# columns. Field access goes through `getfield`: `Tables.AbstractColumns` turns
# `getproperty` into column lookups.
abstract type AnnotatedColumns <: Tables.AbstractColumns end
_inner_columns(c::AnnotatedColumns) = getfield(c, :columns)

Tables.columnnames(c::AnnotatedColumns) = Tables.columnnames(_inner_columns(c))
Tables.getcolumn(c::AnnotatedColumns, i::Int) = Tables.getcolumn(_inner_columns(c), i)
Tables.getcolumn(c::AnnotatedColumns, nm::Symbol) = Tables.getcolumn(_inner_columns(c), nm)
Tables.getcolumn(c::AnnotatedColumns, ::Type{T}, i::Int, nm::Symbol) where {T} =
    Tables.getcolumn(_inner_columns(c), T, i, nm)
Tables.schema(c::AnnotatedColumns) = Tables.schema(_inner_columns(c))

# The columns AoG stores in `Layer.data` for a `by_url` table.
struct AddressedColumns{C} <: AnnotatedColumns
    columns::C
    url::String
end

"""
    by_url(rows, url)

Attach a browser data URL to a Tables.jl source. Julia retains access to the
rows for mappings and analyses; a raw-row browser figure can load them from
`url` instead of embedding another copy. Serve `rows_json(rows)` at that URL.

Analyses that calculate new summaries in Julia still need to transmit their
computed result. A URL must be reachable from the final page, including any
site or reverse-proxy prefix.

An address with a `{column}` placeholder, `by_url(rows, "cells/{cell}.json")`,
serves each key's rows at its own address: on a figure that follows a click
selection on that column (`config(select=(; field=:cell, group, initial))`)
the page carries only the initial keys' rows, and the browser fetches a key's
rows (`rows_json` of that key's rows) the first time it is selected.
"""
by_url(rows, url::AbstractString) = ByURL(rows, String(url))
by_url(rows::Union{ByURL,AddressedColumns}, url::AbstractString) = throw(ArgumentError(
    "by_url: these rows are already read from \"$(_by_url_address(rows))\"; give `by_url` the plain table"))
by_url(rows, url) = throw(ArgumentError(
    "by_url: the address must be a string, got $(typeof(url)); for example `by_url(rows, \"/stations.json\")`"))

_by_url_address(b::ByURL) = getfield(b, :url)
_by_url_address(c::AddressedColumns) = getfield(c, :url)
_by_url_columns(c::AddressedColumns) = _inner_columns(c)

Tables.istable(::Type{<:ByURL}) = true
Tables.columnaccess(::Type{<:ByURL}) = true
Tables.columns(b::ByURL) = AddressedColumns(Tables.columns(getfield(b, :rows)), _by_url_address(b))
Tables.schema(b::ByURL) = Tables.schema(Tables.columns(b))

Base.show(io::IO, b::ByURL) = print(io, "by_url(", typeof(getfield(b, :rows)), ", \"", _by_url_address(b), "\")")
Base.show(io::IO, c::AddressedColumns) = print(io, "AddressedColumns(\"", _by_url_address(c), "\")")

# The layer data Vega-Lite reads from the address, in place of `{"values": rows}`.
# While `_with_rows_inline` runs (`vsave`), the rows themselves: a file renders
# with no server to answer the address.
data_to_vl(c::AddressedColumns) = _rows_inline() ? data_to_vl(_by_url_columns(c)) :
    Dict{String,Any}("url" => _by_url_address(c), "format" => Dict{String,Any}("type" => "json"))

# Task-local, so a `vsave` never changes what a concurrent render emits.
_rows_inline() = get(task_local_storage(), :aov_by_url_inline, false)::Bool
_with_rows_inline(f) = task_local_storage(f, :aov_by_url_inline, true)

_is_by_url(t) = t isa AddressedColumns

# A path that writes rows AoV computes in Julia refuses a table read from an
# address: those rows are not the ones the address serves. `why` says what
# computes them; `fix` what to write instead. It refuses a named table too
# (`data(table; name)`, src/named_tables.jl): its name would label those rows.
function _refuse_by_url(table, why::AbstractString;
        fix::AbstractString="Pass this layer its table without `by_url`; its rows are then written into the plot.")
    _refuse_named(table, why)
    _is_by_url(table) || return table
    throw(ArgumentError("$why, so they cannot be read from \"$(_by_url_address(table))\". $fix"))
end

"""
    rows_json(rows) -> String

Serialize a Tables.jl source as the JSON rows expected by `by_url`.
Use the returned string as the response body at the figure's data URL.
"""
rows_json(rows) = _vl_json(_with_rows_inline(() -> data_to_vl(Tables.columns(rows)))["values"])
