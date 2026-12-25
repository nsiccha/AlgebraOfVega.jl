# --- The size of a facet cell on an unlinked category axis, in files ---
#
# On a category axis the figure unlinks (`linkxaxes`/`linkyaxes=:none`) and
# gives no size, Vega-Lite sizes each facet cell by its own categories, but
# leaves that size undefined inside the cell: a layer without a y then fails
# with "Unrecognized signal name: child_height". The browser runtime defines it
# in the compiled Vega (`_facetCellSize`, vendor/aov-runtime.js, which explains
# it), and a bare page embeds that function. `vsave` patches the compiled spec
# in Julia with `_facet_cell_size_patch!`.
# LOCKSTEP: `_facetCellSize`; test/facet_cell_size.jl checks both write the
# same Vega.

const _FACET_CELL_SIZE = r"^bandspace\(datum\[\"(?:[^\"\\]|\\.)*\"\](, .*\) \* (\w+_)([xy])_step)$"

# Any AbstractDict: JSON.parse returns `JSON.Object`s, not `Dict`s.
function _facet_cell_size_patch!(vg::AbstractDict)
    entry(x, k) = x isa AbstractDict ? get(x, k, nothing) : nothing
    list(x) = x isa AbstractVector ? x : ()
    for cell in list(entry(vg, "marks"))
        entry(cell, "type") == "group" || continue
        update = isnothing(entry(entry(cell, "from"), "facet")) ? nothing : entry(entry(cell, "encode"), "update")
        for dim in ("width", "height")
            size = entry(entry(update, dim), "signal")
            m = size isa AbstractString ? match(_FACET_CELL_SIZE, size) : nothing
            isnothing(m) && continue
            rest, prefix, axis = m.captures
            step, name = prefix * axis * "_step", prefix * dim
            scale = findfirst(s -> entry(entry(entry(s, "range"), "step"), "signal") == step, list(entry(cell, "scales")))
            (isnothing(scale) || any(s -> entry(s, "name") == name, list(entry(cell, "signals")))) && continue
            used = Ref(false)
            for part in ("signals", "scales", "axes", "legends", "title", "marks")
                _read_cell_size!(entry(cell, part), size, name, used)
            end
            used[] || continue
            count = "domain($(JSON.json(cell["scales"][scale]["name"]))).length"
            cell["signals"] = Any[Dict{String,Any}("name" => name, "update" => "bandspace($count$rest"),
                list(entry(cell, "signals"))...]
        end
        _facet_cell_size_patch!(cell)
    end
    vg
end

# Writes the signal `name` for the expression `size` in every text of `node`;
# `used` tells whether any text reads that signal.
_read_cell_size!(node, size, name, used) = nothing
function _read_cell_size!(node::Union{AbstractDict,AbstractVector}, size, name, used)
    for (k, v) in collect(pairs(node))
        if v isa AbstractString
            occursin(size, v) && (v = node[k] = replace(v, size => name))
            used[] |= occursin(Regex("\\b$name\\b"), v)
        else
            _read_cell_size!(v, size, name, used)
        end
    end
end
