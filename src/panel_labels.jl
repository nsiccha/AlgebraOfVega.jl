# Per-panel axis titles: `config(facet = (; ylabels = :quantity, xlabels = :col))`.
#
# A faceted figure whose panels show different quantities on unlinked axes titles
# each panel's own axis with that panel's value of a column: the facet column
# itself (its header text, and the header is then left out because it would
# repeat the title) or any other column holding one value per panel, such as a
# quantity with its unit beside an output's name in the header.
#
# Vega-Lite (5.23) accepts an expression as an axis title and hands it to each
# facet cell's own axis as a Vega signal. Inside a cell, `parent[field]` is the
# panel's facet value, and `data('facet')` the panel's rows (`concat_<k>_facet`
# in the k-th child of a per-column-Y `hconcat`), so the title is read when Vega
# draws the panel and follows `update_spec`, `replace_data` and rows the browser
# computes. Rows a summary computed in Julia lack the column, so they get it from
# the panel's own rows here. The browser runtime names the tooltip's estimate row,
# a plain mark's value row and the readout's series by the same title
# (`_panelTooltipValue`, `_panelTitle` in vendor/aov-runtime.js), from the
# `_aov.panelLabels` record this pass writes. Design: decision
# `AlgebraOfVega:snag.facet-panels-can-13c4e53c/decisions/2026-11-19T13-20-11-057-08wsvrj`.

const _PANEL_LABEL_KEYS = (:xlabels => "x", :ylabels => "y")

# The columns a figure asks to title its panels' axes with, by channel.
_panel_label_opts(_) = Dict{String,String}()
_panel_label_opts(v::VegaSpec) = isnothing(v.config) ? Dict{String,String}() :
    _panel_label_opts(get(v.config.properties, :facet, nothing))
function _panel_label_opts(nt::NamedTuple)
    out = Dict{String,String}()
    for (key, ch) in _PANEL_LABEL_KEYS
        col = get(nt, key, nothing)
        isnothing(col) && continue
        col isa Union{Symbol,AbstractString} && !isempty(string(col)) || throw(ArgumentError(
            "AlgebraOfVega: `config(facet=(; $key=…))` names the column whose value titles each " *
            "facet panel's $ch axis, as a Symbol or String (for example `$key=:quantity`); got $(repr(col))."))
        out[ch] = string(col)
    end
    out
end

# The facet keys AlgebraOfGraphics does not know, which `sdraw` takes out of
# `config(facet=…)` before it calls AoG's `draw`.
_without_panel_label_keys(nt::NamedTuple) =
    NamedTuple(k => v for (k, v) in pairs(nt) if !(k in first.(_PANEL_LABEL_KEYS)))

# The facet fields one facet view partitions its rows by: the facet operator's
# wrap field or row/column fields, or a single view's facet encodings.
function _view_facet_defs(view::Dict)
    defs = Pair{Symbol,Dict}[]
    facet = _as_dict(get(view, "facet", nothing))
    if !isnothing(facet)
        haskey(facet, "field") && push!(defs, :wrap => facet)
        for ch in ("row", "column")
            d = _as_dict(get(facet, ch, nothing))
            !isnothing(d) && haskey(d, "field") && push!(defs, :grid => d)
        end
        return defs
    end
    enc = _as_dict(get(view, "encoding", nothing))
    isnothing(enc) && return defs
    for ch in _FACET_ENCODING_CHANNELS
        d = _as_dict(get(enc, ch, nothing))
        !isnothing(d) && haskey(d, "field") && push!(defs, (ch == "facet" ? :wrap : :grid) => d)
    end
    defs
end
_view_facet_fields(view::Dict) = unique!([_vl_field_name(d["field"]) for (_, d) in _view_facet_defs(view)])

# Every inline row set of a lowered spec: `data.values` here and in its layers,
# inner spec and concat children.
function _inline_row_sets(spec)
    out = Any[]
    _each_view(spec) do view
        data = get(view, "data", nothing)
        vals = data isa AbstractDict ? get(data, "values", nothing) : nothing
        vals isa AbstractVector && push!(out, vals)
    end
    out
end

# How a value reads as a panel key: a facet field holds the same value in the
# Julia table and, written by `_vl_safe`, in the lowered rows.
_panel_key_part(v) = string(v)
_panel_key_part(v::AbstractString) = String(v)
_panel_value(v) = v === nothing || v === missing || (v isa AbstractFloat && isnan(v)) ? nothing : v

# Each panel's label, keyed by its facet values: from the figure's tables (which
# hold the column also where a summary dropped it) and from the lowered rows
# (which hold the picker's combined facet columns). A panel whose rows give two
# labels is an error: its axis takes one title.
function _panel_label_map(tables, row_sets, fields, col, key_name)
    seen = Dict{Vector{String},Any}()
    function note!(key, label)
        label = _panel_value(label)
        isnothing(label) && return
        prev = get(seen, key, nothing)
        if isnothing(prev)
            seen[key] = label
        elseif string(prev) != string(label)
            panel = join(("$f = $(repr(k))" for (f, k) in zip(fields, key)), ", ")
            throw(ArgumentError("AlgebraOfVega: `config(facet=(; $key_name=:$col))` titles each facet panel's axis " *
                "with the panel's value of `$col`, but the panel $panel has rows with $(repr(string(prev))) and " *
                "$(repr(string(label))). Give `$col` one value per panel, or name another column."))
        end
    end
    for t in tables
        names = Set(string.(Tables.columnnames(t)))
        (col in names && all(in(names), fields)) || continue
        cols = [Tables.getcolumn(t, Symbol(f)) for f in fields]
        labels = Tables.getcolumn(t, Symbol(col))
        for i in eachindex(labels)
            note!([_panel_key_part(c[i]) for c in cols], labels[i])
        end
    end
    for rows in row_sets, r in rows
        r isa AbstractDict && all(f -> haskey(r, f), fields) || continue
        note!([_panel_key_part(r[f]) for f in fields], get(r, col, nothing))
    end
    seen
end

# Whether any of the figure's tables or rows has the column at all.
function _has_column(tables, row_sets, col)
    any(t -> col in string.(Tables.columnnames(t)), tables) && return true
    any(rows -> any(r -> r isa AbstractDict && haskey(r, col), rows), row_sets)
end

# The tables of the figure's layers (pregrouped data is not a table).
function _panel_label_tables(v)
    out = Any[]
    for l in something(_spec_layers_or_nothing(_spec_drawable(v)), [])
        l isa Layer || continue
        is_pregrouped(l) && continue
        t = extract_data(l)
        isnothing(t) || !Tables.istable(t) || push!(out, Tables.columns(t))
    end
    out
end

# A Vega expression text for a JavaScript string.
_js_string(s) = _vl_json(string(s))

# The panel's title, or the encoding's own title where the panel has none.
function _panel_title_expr(col, fields, dataset, fallback)
    pick = col in fields ? "parent[$(_js_string(col))]" :
        "extent(pluck(data($(_js_string(dataset))), $(_js_string(col))))[0]"
    "isValid($pick) && $pick !== '' ? '' + $pick : $(_js_string(fallback))"
end

# The title an encoding shows without per-panel labels.
_static_title(enc::Dict) = let t = get(enc, "title", :absent)
    t === :absent ? _vl_field_name(get(enc, "field", "")) : t === nothing ? "" : string(t)
end

# Hide the header of the facet channel that holds the label column: each axis
# already says it. A wrap facet's labels are its cells' titles, which Vega-Lite
# 5.23 keeps under `labels: false`, so they are emptied and take no room.
function _hide_panel_header!(kind::Symbol, def::Dict)
    haskey(def, "header") && isnothing(def["header"]) && return
    header = something(_as_dict(get(def, "header", nothing)), Dict{String,Any}())
    if kind === :wrap
        merge!(header, Dict{String,Any}("labelExpr" => "''", "labelFontSize" => 0, "labelPadding" => 0, "title" => nothing))
    else
        merge!(header, Dict{String,Any}("labels" => false, "title" => nothing))
    end
    def["header"] = header
end

# Title one facet view's `ch` axes with the panels' labels; returns the static
# titles it replaced and the fields it titled, or `nothing` when the view has no
# facet (an unfaceted figure has one panel and keeps its title, as AoG keeps
# `linkyaxes` without effect there).
function _panel_labels_view!(view::Dict, ch, col, dataset, labels, row_sets)
    fields = _view_facet_fields(view)
    isempty(fields) && return nothing
    if !(col in fields)
        # A summary computed in Julia (a ribbon or interval from raw draws, a
        # faceted density) keeps only its key columns: its rows take the
        # panel's label from the others, so `data('facet')` finds it in every
        # panel and the tooltip names the hovered row's panel.
        for rows in row_sets, r in rows
            r isa AbstractDict && all(f -> haskey(r, f), fields) || continue
            isnothing(_panel_value(get(r, col, nothing))) || continue
            label = get(labels, [_panel_key_part(r[f]) for f in fields], nothing)
            isnothing(label) || (r[col] = _vl_safe(label))
        end
    end
    # The encodings whose axis takes the panel's title: not one with `axis: null`
    # (no axis) or an authored (or deliberately empty) axis title.
    encs = Dict[]
    _foreach_encoding(view, ch, enc -> haskey(enc, "field")) do enc
        axis = get(enc, "axis", Dict{String,Any}())
        axis isa Dict && !haskey(axis, "title") && push!(encs, enc)
    end
    isempty(encs) && return nothing
    # One expression on every layer, so Vega-Lite merges one axis title. Where a
    # panel has no label, it reads as the layers' titles read without labels
    # (Vega-Lite joins different layer titles with ", ").
    titles = unique!([_static_title(enc) for enc in encs])
    expr = _panel_title_expr(col, fields, dataset, join(filter(!isempty, titles), ", "))
    for enc in encs
        axis = get(enc, "axis", Dict{String,Any}())
        axis["title"] = Dict{String,Any}("expr" => expr)
        enc["axis"] = axis
    end
    titled = unique!([string(enc["field"]) for enc in encs])
    # Each panel draws its own axis, whether or not its scale is linked.
    resolve = Dict{String,Any}(string(k) => v for (k, v) in pairs(get(view, "resolve", (;))))
    axes = Dict{String,Any}(string(k) => v for (k, v) in pairs(get(resolve, "axis", (;))))
    get!(axes, ch, "independent")
    resolve["axis"] = axes
    view["resolve"] = resolve
    if col in fields
        for (kind, def) in _view_facet_defs(view)
            _vl_field_name(def["field"]) == col && _hide_panel_header!(kind, def)
        end
    end
    (; titles, titled, fields)
end

"""Title each facet panel's own x/y axis with the panel's value of the column
`config(facet=(; xlabels, ylabels))` names (see the top of src/panel_labels.jl).
Runs on both drawings of a ribbon with an interval view, after every lowering
path (`_finish_vegalite!`), so a per-column-Y `hconcat` built by the positional
`to_vegalite(spec, scales(…))` form is titled per child too."""
_apply_panel_labels!(vl, _) = vl
function _apply_panel_labels!(vl::Dict, v::VegaSpec)
    opts = _panel_label_opts(v)
    isempty(opts) && return vl
    tables = _panel_label_tables(v)
    row_sets = _inline_row_sets(vl)
    _is_panel_concat(vl) && return _panel_labels_stack!(vl, opts, tables, row_sets)
    children = get(vl, "hconcat", nothing)
    views = children isa AbstractVector ?
        [(c, "concat_$(k - 1)_facet") for (k, c) in enumerate(children) if c isa Dict] : [(vl, "facet")]
    meta = Dict{String,Any}()
    for ch in sort!(collect(keys(opts)))
        col = opts[ch]
        key_name = ch == "y" ? "ylabels" : "xlabels"
        _has_column(tables, row_sets, col) || throw(ArgumentError(
            "AlgebraOfVega: `config(facet=(; $key_name=:$col))` names no column of the figure's tables. " *
            "Name a column that holds each panel's $ch-axis title, such as the facet column itself."))
        titles, titled, facets = String[], String[], String[]
        for (view, dataset) in views
            fields = _view_facet_fields(view)
            isempty(fields) && continue
            labels = col in fields ? Dict{Vector{String},Any}() :
                _panel_label_map(tables, row_sets, fields, col, key_name)
            done = _panel_labels_view!(view, ch, col, dataset, labels, row_sets)
            isnothing(done) && continue
            append!(titles, done.titles); append!(titled, done.titled); append!(facets, done.fields)
            # A per-column child's title is its column value; the axis says it now.
            children isa AbstractVector && col in fields && delete!(view, "title")
        end
        isempty(titled) && continue
        meta[ch] = Dict{String,Any}("field" => col, "facet" => unique!(facets),
            "titles" => unique!(titles), "fields" => unique!(titled))
    end
    isempty(meta) || (get!(Dict{String,Any}, vl, "_aov")["panelLabels"] = meta)
    vl
end

# The panels of a per-row-Y stack or per-wrap-Y concat are not facet cells, so
# each one's axis takes its title as text: the panel's facet value, or its value
# of another column, written as the encodings' title (an authored axis title is
# kept). The panel title (its facet header) leaves when the axis already says it.
function _panel_labels_stack!(vl::Dict, opts, tables, row_sets)
    meta = Dict{String,Any}()
    for ch in sort!(collect(keys(opts)))
        col = opts[ch]
        key_name = ch == "y" ? "ylabels" : "xlabels"
        _has_column(tables, row_sets, col) || throw(ArgumentError(
            "AlgebraOfVega: `config(facet=(; $key_name=:$col))` names no column of the figure's tables. " *
            "Name a column that holds each panel's $ch-axis title, such as the facet column itself."))
        titles, titled, facets = String[], String[], String[]
        labels = nothing    # read once, for the first panel that needs it
        for view in _panel_kids(vl)
            panel = view["_aovPanel"]
            fields = collect(String, keys(panel))
            label = if col in fields
                panel[col]
            else
                isnothing(labels) && (labels = _panel_label_map(tables, row_sets, fields, col, key_name))
                get(labels, [_panel_key_part(panel[f]) for f in fields], nothing)
            end
            encs = Dict[]
            _foreach_encoding(view, ch, enc -> haskey(enc, "field")) do enc
                axis = get(enc, "axis", Dict{String,Any}())
                axis isa Dict && !haskey(axis, "title") && push!(encs, enc)
            end
            isempty(encs) && continue
            append!(titles, _static_title.(encs)); append!(titled, [string(e["field"]) for e in encs])
            append!(facets, fields)
            label = _panel_value(label)
            isnothing(label) && continue
            # The encoding's own title, which its axis shows and the stack's
            # readout heads the panel's series with.
            foreach(enc -> enc["title"] = _vl_header_label(label), encs)
            col in fields && delete!(view, "title")
        end
        isempty(titled) && continue
        meta[ch] = Dict{String,Any}("field" => col, "facet" => unique!(facets),
            "titles" => unique!(titles), "fields" => unique!(titled))
    end
    isempty(meta) || (get!(Dict{String,Any}, vl, "_aov")["panelLabels"] = meta)
    vl
end

# One axis title for all panels: `config(facet=(; singlexlabel, singleylabel))`.
#
# AlgebraOfGraphics draws one x label under a faceted grid, and one y label beside
# it, when every panel's axis has the same label (`singlexlabel`/`singleylabel =
# automatic`, its default), and `sdraw` draws it so. Vega-Lite titles each panel's
# axis instead: a `col=` grid or a `layout=` wrap repeated its x title under every
# column, and the titles of narrow panels ran into each other (snag
# viewed-portfolio-6a804061). The Vega-Lite figure draws AoG's single title as the
# title of the facet header on that side, styled as an axis title: the column (or
# wrap) header's below the grid for x, the row header's left of it for y; the
# panels' axes then go untitled. That header title is free when the facet's own
# title is hidden (`col=:panel => ""`, as AoG draws no facet title); Vega-Lite
# otherwise shows the facet field's name or label there, which stays, and so do
# the panels' titles. Panels also keep their own titles with `header=nothing`,
# when their layers title the axis differently or not at all, with per-panel titles
# (`config(facet=(; xlabels=…))`), with `singlexlabel=false`/`singleylabel=false`
# (AoG's spelling), and for a single panel. A wrap keeps a y title beside each
# row, since Vega-Lite gives a wrap facet the one header its x title takes, and a
# composition of one view per panel (per-panel Y scales, unlinked axes) keeps
# each panel's.
const _SINGLE_LABEL_KEYS = ("x" => :singlexlabel, "y" => :singleylabel)

# The channels whose panels keep their own axis titles.
function _single_label_off(v::VegaSpec)
    off = Set{String}(keys(_panel_label_opts(v)))
    nt = isnothing(v.config) ? nothing : _as_nt(get(v.config.properties, :facet, nothing))
    isnothing(nt) && return off
    for (ch, key) in _SINGLE_LABEL_KEYS
        get(nt, key, automatic) === false && push!(off, ch)
    end
    off
end

_apply_single_axis_titles!(vl, _) = vl
function _apply_single_axis_titles!(vl::Dict, v::VegaSpec)
    slots = _single_label_slots(vl)
    isnothing(slots) && return vl
    view, defs = slots
    off = _single_label_off(v)
    for (ch, orient) in (("x", "bottom"), ("y", "left"))
        def = get(defs, ch, nothing)
        def isa Dict && !(ch in off) && _span_axis_title!(vl, view, ch, def, orient)
    end
    vl
end

# The view whose encodings every panel draws, and the facet field defs whose
# headers can carry a channel's single title: a facet operator's inner spec, or an
# encoding-faceted view itself.
function _single_label_slots(vl::Dict)
    facet = get(vl, "facet", nothing)
    inner = get(vl, "spec", nothing)
    if facet isa Dict && inner isa Dict
        haskey(facet, "field") && return (inner, Dict{String,Any}("x" => facet))
        return (inner, Dict{String,Any}("x" => get(facet, "column", nothing), "y" => get(facet, "row", nothing)))
    end
    enc = get(vl, "encoding", nothing)
    enc isa Dict || return nothing
    wrap = get(enc, "facet", nothing)
    wrap isa Dict && return (vl, Dict{String,Any}("x" => wrap))
    haskey(enc, "column") || haskey(enc, "row") || return nothing
    (vl, Dict{String,Any}("x" => get(enc, "column", nothing), "y" => get(enc, "row", nothing)))
end

function _span_axis_title!(vl::Dict, view::Dict, ch::String, def::Dict, orient::String)
    haskey(def, "field") || return
    title = get(def, "title", :absent)
    (title === nothing || title == "") || return
    header = get(def, "header", Dict{String,Any}())
    header isa Dict && !haskey(header, "title") && !haskey(header, "titleOrient") || return
    _facet_levels(vl, def["field"]) == 1 && return
    text = _shared_axis_title(view, ch)
    isnothing(text) && return
    _foreach_encoding(view, ch, _reads_scale) do enc
        axis = get(enc, "axis", nothing)
        # The readout names a panel's y series by its axis title, then its
        # encoding's: an axis-only title stays with the encoding.
        axis isa Dict && haskey(axis, "title") && !haskey(enc, "title") && (enc["title"] = text)
        axis isa Dict || (axis = enc["axis"] = Dict{String,Any}())
        axis["title"] = nothing
    end
    def["title"] = text
    cfg = something(_as_dict(get(vl, "config", nothing)), Dict{String,Any}())
    for key in ("titleFontSize", "titleFontWeight", "titleFont", "titleColor")
        val = _axis_title_config(cfg, ch, key)
        isnothing(val) || get!(header, key, val)
    end
    header["titleOrient"] = orient
    get!(header, "titlePadding", 4)
    def["header"] = header
    return
end

# The axis title style the figure's config gives the channel's axes, with AoV's
# type defaults (`_TYPE_DEFAULTS`) for size and weight.
function _axis_title_config(cfg::Dict, ch::String, key::String)
    for guide in ("axis" * uppercase(ch), "axis")
        g = _as_dict(get(cfg, guide, nothing))
        !isnothing(g) && haskey(g, key) && return g[key]
    end
    key in ("titleFontSize", "titleFontWeight") ? _type_default("axis", key) : nothing
end

# The one title every layer gives the channel's axis, or `nothing` when they
# differ, one hides it, or Vega-Lite would derive one that is not a plain field
# name (an aggregate, a bin, a time unit). A layer positioned by a `datum` alone
# (a reference line) adds no title, as in Vega-Lite; an untitled field on the
# second channel (`x2`) would join its name to the title.
function _shared_axis_title(view::Dict, ch::String)
    titles = Set{String}()
    ok = true
    _foreach_encoding(view, ch, _reads_scale) do enc
        axis = get(enc, "axis", :absent)
        axis === nothing && (ok = false; return)
        t = axis isa Dict && haskey(axis, "title") ? axis["title"] : get(enc, "title", :absent)
        if t === :absent
            haskey(enc, "field") || return
            any(k -> haskey(enc, k), ("aggregate", "bin", "timeUnit")) && (ok = false; return)
            t = _vl_field_name(enc["field"])
        end
        t isa AbstractString && !isempty(t) ? push!(titles, String(t)) : (ok = false)
    end
    _foreach_encoding(view, ch * "2", enc -> haskey(enc, "field")) do enc
        t = get(enc, "title", :absent)
        t === nothing && return
        t isa AbstractString ? push!(titles, String(t)) : (ok = false)
    end
    ok && length(titles) == 1 ? only(titles) : nothing
end

# Where layers share an axis, Vega-Lite titles it with the labels they state and
# leaves out the column name of a layer that states none. A composite mark
# (`errorbar`, `errorband`, `boxplot`) breaks that rule: Vega-Lite expands it
# with its column's name as a stated title, so unlabelled `Rangebars` under a
# point labelled "Difference (%)" gave the axis title "Difference (%), lo" (snag
# `layer-a-labelled-978a5924`). An empty title adds nothing to the joined one,
# so such a layer's axis gets one where another layer states a title. Only the
# axis: the encoding stays untitled, since a boxplot's hover text ("Max of lo")
# names the column by it.
_drop_composite_axis_names!(spec) = spec
function _drop_composite_axis_names!(spec::Dict)
    _each_view(spec) do view
        for ch in ("x", "y")
            units = _axis_units!(Dict[], view, ch)
            any(u -> _states_axis_title(u, ch), units) || continue
            for u in units
                _unit_is_composite(u) && !_states_axis_title(u, ch) || continue
                col = u["encoding"][ch]
                # `axis=nothing` draws no axis from this layer.
                axis = get!(() -> Dict{String,Any}(), col, "axis")
                axis isa Dict && (axis["title"] = "")
            end
        end
    end
    spec
end

# The units of a view that draw the one `ch` axis, down through its layers.
# Layers with independent scales or axes each title their own.
_axis_units!(units, _, ch) = units
function _axis_units!(units, node::Dict, ch)
    haskey(node, "mark") && _spec_get(get(node, "encoding", nothing), ch) isa Dict && push!(units, node)
    resolve = get(node, "resolve", nothing)
    any(k -> _spec_get(_spec_get(resolve, k), ch) == "independent", ("scale", "axis")) && return units
    layers = get(node, "layer", nothing)
    layers isa AbstractVector && foreach(l -> _axis_units!(units, l, ch), layers)
    units
end

# Whether Vega-Lite reads a stated title for the unit's `ch` axis: the axis's
# own, else the encoding's, else its second channel's (`x2`), which a composite
# mark does not read. A `datum` has only its axis's title.
function _states_axis_title(unit, ch)
    enc = unit["encoding"]
    titled(col) = col isa Dict && haskey(col, "title") && !haskey(col, "datum")
    axis = get(enc[ch], "axis", nothing)
    axis isa Dict && haskey(axis, "title") || titled(enc[ch]) ||
        !_unit_is_composite(unit) && titled(get(enc, ch * "2", nothing))
end
