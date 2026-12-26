"""
    _layer_array(vl::Dict)

Return the mutable layer array of a (possibly faceted) Vega-Lite spec, or `nothing`
if the spec is single-view. Faceted specs nest layers under `spec.spec.layer`; flat
specs use `spec.layer`.
"""
function _layer_array(vl::Dict)
    inner = _as_dict(get(vl, "spec", nothing))
    if !isnothing(inner) && haskey(inner, "layer")
        return inner["layer"]
    elseif haskey(vl, "layer")
        return vl["layer"]
    end
    return nothing
end

"""
    _facet_fields(vl::Dict)

Return the list of partition field names declared on a Vega-Lite spec via
`facet.row/column`, top-level `encoding.row/column`, or sublayer `encoding.row/column`,
and a wrapped `layout=` facet's field (the operator's `facet.field`, or an
`encoding.facet` channel).
"""
# Push the `field` key from a Dict-shaped channel encoding, if present.
_push_field!(args...) = nothing
function _push_field!(fields, ch_enc::Dict)
    haskey(ch_enc, "field") && push!(fields, ch_enc["field"])
end

function _push_channel_fields!(fields, container, channels)
    d = _as_dict(container)
    isnothing(d) && return
    for ch in channels
        _push_field!(fields, _as_dict(get(d, ch, nothing)))
    end
end

function _facet_fields(vl::Dict)
    fields = String[]
    _push_channel_fields!(fields, get(vl, "facet", nothing), ("row", "column"))
    _push_channel_fields!(fields, get(vl, "encoding", nothing), ("row", "column"))
    # A wrap facet partitions by one field: rows without it (a reference
    # `VLines` that has no panel column) went into an "undefined" panel of
    # their own and were drawn in none of the others (snag
    # `a-wrapped-facet-b4224030`).
    wrap = _wrap_facet(vl)
    isnothing(wrap) || _push_field!(fields, wrap)
    # Per-column-Y concat: every child facet view carries the headerless
    # column facet (beside its column filter) and any row facet, and its
    # sublayers the encodings, so collect each child's fields too — a layer
    # missing any of them must still broadcast across every facet value or
    # the child filters drop its rows.
    children = _as_vec(get(vl, "hconcat", nothing))
    if children !== nothing
        for child in children
            cd = _as_dict(child)
            isnothing(cd) && continue
            _push_channel_fields!(fields, get(cd, "facet", nothing), ("row", "column"))
            clayers = _as_dict(get(cd, "spec", nothing))
            if !isnothing(clayers)
                # A facet can contain a single unit instead of a layer list.
                for l in get(clayers, "layer", ())
                    _push_channel_fields!(fields, get(l, "encoding", nothing), ("row", "column"))
                end
            end
        end
    end
    layers = _layer_array(vl)
    if layers !== nothing
        for l in layers
            # Deliberately NOT "color": a missing color value renders as one
            # null group, never an "undefined" panel, so replicating rows
            # across color values only overpaints identical geometry.
            _push_channel_fields!(fields, get(l, "encoding", nothing), ("row", "column", "facet"))
        end
    end
    unique(fields)
end

"""
    _broadcast_cross_source_layers!(vl::Dict)

ggplot-style "broadcast across all facet panels". AoV merges layered data into a
single `spec.data.values` with a `__src` discriminator column when outer faceting
is needed (see `layers_to_vl`). When a facet field is absent from some rows
(typically annotation/overlay layers like dose VLines that have no health/vessel
columns), Vega-Lite renders them in an "undefined" facet panel.

This pass replicates each row that lacks the facet field across the unique values
of that field, so every cross-source row appears in every facet panel. Layer-level
`__src` filters still route rows to the correct mark, so replication is safe.

Idempotent: rows that already contain the field are untouched, so caller-side
replication keeps working unchanged.
"""
function _broadcast_cross_source_layers!(vl::Dict)
    fields = _vl_field_name.(_facet_fields(vl))
    isempty(fields) && return vl

    # Find the data object whose `values` carry the merged rows. May be at the
    # outer spec or, for faceted layouts, at `spec.spec.data`.
    owner = vl
    data_obj = _data_with_values(_as_dict(get(vl, "data", nothing)))
    if isnothing(data_obj)
        inner = _as_dict(get(vl, "spec", nothing))
        isnothing(inner) || (owner = inner; data_obj = _data_with_values(_as_dict(get(inner, "data", nothing))))
    end
    isnothing(data_obj) && return vl
    vals = _as_vec(data_obj["values"])
    isnothing(vals) && return vl
    given = vals

    for field in fields
        # Collect unique values from rows that already have this field
        uniques = Any[]
        seen = Set{Any}()
        for v in vals
            _collect_field_value!(uniques, seen, v, field)
        end
        isempty(uniques) && continue

        new_vals = Vector{Any}()
        for v in vals
            _replicate_or_keep!(new_vals, v, field, uniques)
        end
        vals = new_vals
    end
    # Every row already had every facet field: the rows stay the ones given,
    # the very vector, which is how `to_node` recognizes a bound table's rows.
    length(vals) == length(given) && all(i -> vals[i] === given[i], eachindex(vals, given)) && return vl
    # `vl` is `_embed_spec`'s shallow copy, so its nested `data`/`spec` dicts may
    # still be the caller's: replace them with written copies, never write in place.
    data_obj = copy(data_obj)
    data_obj["values"] = vals
    if owner === vl
        vl["data"] = data_obj
    else
        owner = copy(owner)
        owner["data"] = data_obj
        vl["spec"] = owner
    end
    vl
end

_data_with_values(d::Dict) = haskey(d, "values") ? d : nothing
_data_with_values(_) = nothing

_as_vec(v::AbstractVector) = v
_as_vec(_) = nothing

_norm_string_list(v::AbstractVector) = string.(v)
_norm_string_list(::Nothing) = String[]
_norm_string_list(s::AbstractString) = isempty(s) ? String[] : [string(s)]
_norm_string_list(v) = [string(v)]

_to_string_vec(v::AbstractVector) = string.(v)
_to_string_vec(v) = [string(v)]

# A picker dimension as `field => label`. One given by its name alone takes the
# label `labels` has for it (the figure's mapping, `_mapping_labels`), else its
# name made readable: `dose_group` reads "Dose Group".
_dim_pair(d::Pair, labels) = string(first(d)) => string(last(d))
_dim_pair(d, labels) = string(d) => _dim_label(labels, string(d))
_dim_label(labels, f) = get(() -> join(uppercasefirst.(split(f, "_")), " "), labels, f)

_dim_first(d::Pair) = string(first(d))
_dim_first(d) = string(d)

_collect_field_value!(args...) = nothing
function _collect_field_value!(uniques, seen, v::AbstractDict, field)
    haskey(v, field) || return
    u = v[field]
    if !(u in seen)
        push!(seen, u)
        push!(uniques, u)
    end
end

# When `v` lacks the facet field, replicate it across `uniques`. Otherwise keep as-is.
_replicate_or_keep!(new_vals, v, args...) = (push!(new_vals, v); nothing)
function _replicate_or_keep!(new_vals, v::AbstractDict, field, uniques)
    if haskey(v, field)
        push!(new_vals, v)
    else
        for u in uniques
            nv = copy(v)
            nv[field] = u
            push!(new_vals, nv)
        end
    end
end

_as_vl_dict(d::Dict) = copy(d)
# The rows of the tables a figure is given stay their columns (`_TableRows`):
# every caller serializes the result before it returns.
_as_vl_dict(s) = _keep_columns(() -> to_vegalite(s))

_as_number(n::Number) = n
_as_number(_) = nothing

# Build the `_aov` responsive-sizing hint for `to_node`, preserving keys the
# spec already carries (e.g. `maxWidth` from `config(max_width=)`) and adding
# the given pairs. Always returns a fresh Dict: the input `vl` may share its
# nested `_aov` Dict with the caller (`_as_vl_dict` is a shallow copy).
function _aov_hint_with(vl::Dict, pairs::Pair...)
    prev = _as_dict(get(vl, "_aov", nothing))
    aov = Dict{String,Any}()
    !isnothing(prev) && merge!(aov, prev)
    for (k, v) in pairs
        aov[k] = v
    end
    aov
end

# --- The markdown (`?plain`) view of a plot node ----------------------------
#
# A plot node is an EMPTY `<div>` plus a `<script>` that embeds the spec at
# runtime. HTMX's markdown renderer recurses transparently through `<div>` and
# skips `<script>` outright, so a `text/markdown` render of a plot node used to
# be zero bytes — a figure-only route served an empty body, making "renders a
# correct figure" byte-indistinguishable from "renders nothing" for every
# non-browser consumer (agents, CI gates, crawlers) on the `?plain` channel.
#
# `PlotSummary` closes that: a markdown-only child carrying a short, bounded
# structural description of the spec. It emits NOTHING under `text/html`, so
# the rendered page is byte-identical to before.

"""
    PlotSummary(text)

A figure summary that renders as Markdown and contributes no HTML.
Use when a host's text view needs a description beside an interactive figure.
"""
struct PlotSummary
    text::String
end

Base.show(::IO, ::MIME"text/html", ::PlotSummary) = nothing
Base.show(io::IO, ::MIME"text/markdown", s::PlotSummary) = print(io, s.text)

# Bounds: a summary must stay short enough to read at a glance, and must mark
# every elision so it never reads as the complete value.
const _MD_MAX_CHANNELS = 12
const _MD_MAX_MARKS = 6
const _MD_MAX_FIELDS = 6
const _MD_MAX_CELL = 60

_md_trunc(s) = length(s) <= _MD_MAX_CELL ? s : first(s, _MD_MAX_CELL - 1) * "…"
# Neutralize the characters that would break a markdown table row.
_md_cell(x) = _md_trunc(replace(strip(string(x)), '|' => "\\|", '\n' => ' ', '\r' => ' '))

_md_mark_name(m::AbstractString) = String(m)
_md_mark_name(m::Dict) = string(get(m, "type", "mark"))
_md_mark_name(_) = "mark"

# The `field` of one entry in a multi-field channel def, or its own rendering.
_md_field_name(e) = let d = _as_dict(e)
    isnothing(d) ? string(e) : string(haskey(d, "field") ? _vl_field_name(d["field"]) : get(d, "value", "—"))
end

# Walk a Vega-Lite spec tree, collecting the views that declare a mark, every
# encoding-like block (outermost first, so inherited channels win), and every
# data block. Handles layer / concat / hconcat / vconcat / facet-spec nesting.
function _md_walk!(views, encs, datas, d::Dict)
    enc = _as_dict(get(d, "encoding", nothing))
    isnothing(enc) || push!(encs, enc)
    fct = _as_dict(get(d, "facet", nothing))
    isnothing(fct) || push!(encs, fct)
    dat = _as_dict(get(d, "data", nothing))
    isnothing(dat) || push!(datas, dat)
    haskey(d, "mark") && push!(views, d)
    foreach(v -> _md_walk!(views, encs, datas, v), _child_views(d))
    return views, encs, datas
end

# Render one channel definition as (field, type) table cells. Never emits data
# values beyond an explicit `value:` / `datum:` constant, which is spec, not data.
function _md_channel_cells(def)
    # Multi-field channels (`tooltip` is normally a vector of field defs) list
    # their field names rather than the raw Julia container.
    if def isa AbstractVector
        names = map(_md_field_name, def)
        label = join(first(names, _MD_MAX_FIELDS), ", ")
        length(names) > _MD_MAX_FIELDS && (label *= " … ($(length(names) - _MD_MAX_FIELDS) more)")
        return (_md_cell(label), "")
    end
    d = _as_dict(def)
    isnothing(d) && return (_md_cell(def), "")
    field = _vl_field_name(get(d, "field", nothing))
    agg = get(d, "aggregate", nothing)
    label = if !isnothing(agg)
        isnothing(field) ? "$(agg)()" : "$(agg)($(field))"
    elseif !isnothing(field)
        string(field)
    elseif haskey(d, "value")
        "constant $(d["value"])"
    elseif haskey(d, "datum")
        "datum $(d["datum"])"
    else
        "—"
    end
    tu = get(d, "timeUnit", nothing)
    isnothing(tu) || (label = "$(tu)($(label))")
    # `bin` may be `true` or a binparams Dict; only an explicit `false` is "not binned".
    haskey(d, "bin") && d["bin"] !== false && (label *= " (binned)")
    (_md_cell(label), _md_cell(get(d, "type", "")))
end

_md_title(vl::Dict) = let t = get(vl, "title", nothing)
    t isa AbstractString ? t : (td = _as_dict(t); isnothing(td) ? nothing : get(td, "text", nothing))
end

_md_size(vl::Dict, key) = let v = get(vl, key, nothing)
    isnothing(v) ? (inner = _as_dict(get(vl, "spec", nothing));
                    isnothing(inner) ? nothing : get(inner, key, nothing)) : v
end

"""
    plot_summary_md(vl::Dict; id=nothing)

Return a Markdown description of the figure's mapped data and summaries.
Accepts a drawable or a lowered Vega-Lite dictionary. This describes the figure;
it is not a substitute for model diagnostics or a scientific caption.
"""
function plot_summary_md(vl::Dict; id=nothing)
    views, encs, datas = _md_walk!(Dict[], Dict[], Dict[], vl)

    marks = unique(_md_mark_name(get(v, "mark", nothing)) for v in views)
    n_marks = length(marks)
    n_marks > _MD_MAX_MARKS && (marks = marks[1:_MD_MAX_MARKS])
    mark_str = isempty(marks) ? "(none)" : join(("`" * m * "`" for m in marks), " + ")
    n_marks > _MD_MAX_MARKS && (mark_str *= " … ($(n_marks - _MD_MAX_MARKS) more)")

    # Outermost encoding wins for a channel that several levels declare.
    channels = Pair{String,Any}[]
    seen = Set{String}()
    for enc in encs, (ch, def) in enc
        key = string(ch)
        key in seen && continue
        push!(seen, key)
        push!(channels, key => def)
    end
    # Channel order (`_CHANNEL_ORDER`), so the summary table is stable across runs.
    sort!(channels; by=p -> _channel_sort_key(p.first))

    rows = sum(d -> get(d, "values", nothing) isa AbstractVector ? length(d["values"]) : 0, datas; init=0)
    cols = 0
    for d in datas
        vals = get(d, "values", nothing)
        # Any row (`_as_row`): a table's rows and a computed summary's are `_Row`s.
        vals isa AbstractVector && (cols = max(cols, _row_width(vals)))
    end
    url = nothing
    for d in datas
        u = get(d, "url", nothing)
        if u isa AbstractString
            url = u
            break
        end
    end

    io = IOBuffer()
    println(io)
    print(io, "**Vega-Lite figure**")
    isnothing(id) || print(io, " `", _md_cell(id), "`")
    title = _md_title(vl)
    isnothing(title) || print(io, " — ", _md_cell(title))
    println(io)
    println(io)

    println(io, "- mark: ", mark_str, length(views) > 1 ? " ($(length(views)) layers)" : "")
    if rows > 0
        println(io, "- data: ", rows, " rows", cols > 0 ? " × $cols columns" : "", " (inline)")
    elseif !isnothing(url)
        println(io, "- data: `", _md_cell(url), "`")
    else
        println(io, "- data: (none inline)")
    end
    w, hgt = _md_size(vl, "width"), _md_size(vl, "height")
    (isnothing(w) && isnothing(hgt)) ||
        println(io, "- size: ", isnothing(w) ? "auto" : _md_cell(w), " × ", isnothing(hgt) ? "auto" : _md_cell(hgt))
    # Only the genuine partition channels — deliberately NOT `_facet_fields`,
    # which returns bare field names without the channel context this needs.
    facets = [_md_cell(_vl_field_name(get(_as_dict(def), "field", ch)))
              for (ch, def) in channels if ch in ("row", "column", "facet") && !isnothing(_as_dict(def))]
    isempty(facets) || println(io, "- facet: ", join(("`" * f * "`" for f in facets), ", "))
    println(io)

    if isempty(channels)
        println(io, "_(no encoding channels)_")
    else
        println(io, "| channel | field | type |")
        println(io, "| --- | --- | --- |")
        for (ch, def) in first(channels, _MD_MAX_CHANNELS)
            field, typ = _md_channel_cells(def)
            println(io, "| ", _md_cell(ch), " | ", field, " | ", typ, " |")
        end
        length(channels) > _MD_MAX_CHANNELS &&
            println(io, "| … | _", length(channels) - _MD_MAX_CHANNELS, " more channels elided_ |  |")
    end
    println(io)
    String(take!(io))
end

plot_summary_md(spec; kwargs...) = plot_summary_md(_as_vl_dict(spec); kwargs...)

# --- A figure's static image with alt text ----------------------------------
#
# An accessible (PDF/UA) report is built from a page's markdown view, and every
# figure in it needs alt text: Typst's `pdf-standard: ua-1` refuses an image
# without one. `sdraw(...; alt)` and `with_plot_caption(...; static_image, alt)`
# build that image here.

# `<img src alt>`; `alt=nothing` keeps a bare `<img src>`.
_static_img(src::AbstractString, ::Nothing) = h.img(; src)
_static_img(src::AbstractString, alt::AbstractString) = h.img(; src, alt)

# Shows `node` in the markdown view only: invisible under `text/html`, like
# `PlotSummary`, but written by HTMX's own markdown writer.
struct _MarkdownView
    node
end

Base.show(::IO, ::MIME"text/html", ::_MarkdownView) = nothing
Base.show(io::IO, m::MIME"text/markdown", v::_MarkdownView) = show(io, m, v.node)

# --- A captioned figure's own image in a report ------------------------------
#
# A report built from a page's markdown (HTMXObjects' `pdf_report`) shows each
# captioned figure as an image of the figure, with no file for the app to write
# (snag `plot-markdown-st-242cdfc9`, design decision
# `AlgebraOfVega:snag.plot-markdown-st-242cdfc9/decisions/2026-11-15T09-54-40-583-0wwdtwg`,
# option 1). Every plot node carries a `_FigureSource`: how to lower its figure
# as `vsave` does. It writes nothing in either view, so the page and its
# ordinary markdown are unchanged. `with_plot_caption` finds it and puts a
# `_ReportImage` into the markdown HTMXObjects writes for a report only, so
# vl-convert runs while a report is written and never for a page read.

struct _FigureSource
    lower::Function   # () -> the Vega-Lite Dict `vsave` renders
end

Base.show(::IO, ::MIME"text/html", ::_FigureSource) = nothing
Base.show(::IO, ::MIME"text/markdown", ::_FigureSource) = nothing

# The non-interactive figure `vsave` writes, with `to_node`'s size overrides.
_report_lowering(spec, width, height) =
    _FigureSource(() -> _report_size!(_with_rows_inline(() -> to_vegalite(spec; interactive=false)), width, height))
# An already-lowered Dict is drawn as given.
_report_lowering(spec::Dict, width, height) =
    _FigureSource(() -> _report_size!(copy(spec), width, height))

function _report_size!(vl::Dict, width, height)
    isnothing(width) || (vl["width"] = width)
    isnothing(height) || (vl["height"] = height)
    _resolve_facet_offsets!(vl)
end

# Every figure source in a plot node, in document order.
_figure_sources(x) = _figure_sources!(_FigureSource[], x)
_figure_sources!(out, s::_FigureSource) = push!(out, s)
_figure_sources!(out, n::HTMX.Node) = _figure_sources!(out, HTMX.children(n))
_figure_sources!(out, xs::Union{Tuple,AbstractVector}) = (foreach(x -> _figure_sources!(out, x), xs); out)
_figure_sources!(out, _) = out

# The figure as an SVG image with alt text, rendered when the report's markdown
# is written. `alt` is `nothing` when the caption has no words to describe it.
struct _ReportImage
    source::_FigureSource
    alt::Union{Nothing,String}
end

Base.show(::IO, ::MIME"text/html", ::_ReportImage) = nothing
function Base.show(io::IO, m::MIME"text/markdown", r::_ReportImage)
    isnothing(r.alt) && throw(ArgumentError(
        "with_plot_caption: a report shows this figure as an image, which needs alt text, " *
        "and its caption has no title; pass `alt` describing what the figure shows, " *
        "or `static_image=false` to keep its summary table"))
    show(io, m, _static_img(_svg_data_uri(_vsave_svg(r.source.lower())), r.alt))
end

_svg_data_uri(svg::AbstractString) = "data:image/svg+xml;base64," * base64encode(svg)

# Look up a key in a per-signal entry. NamedTuple uses Symbol keys, Dict uses String.
_sig_get(sig::NamedTuple, key::Symbol) = getproperty(sig, key)
_sig_get(sig, key::Symbol) = sig[string(key)]
_sig_get(sig::NamedTuple, key::Symbol, default) = get(sig, key, default)
_sig_get(sig, key::Symbol, default) = get(sig, string(key), default)

"""
    to_node(spec; id, width, height, actions, signals, fit_width, mount=:eager)

Return an embeddable plot node. `id` gives the plot a stable browser identity;
`width` and `height` override dimensions; `actions` controls export actions.
`signals` wires browser signal changes to host callbacks: each entry
`(signal, url, target, swap="innerHTML", debounce=300)` sends the signal's value
to `url` with HTMX and swaps the answer into `target`. On a page with no HTMX
(a card saved with "⬇ HTML", a `to_html` page) nothing is sent, and a line under
the plot says that a selection there changes only the plot. `fit_width` enables
fitting to the available container width. Include `vega_head()` in the host.

For long scrolling reports, `mount=:viewport` reserves space and draws the
figure only near the viewport. Before the first draw the browser adjusts
the initial `plot_size` estimate for the number of panel rows that fit the
frame width. Give each figure a distinct `id`. Scrolling
far away releases its Vega view and drawing. Returning restores zoom and
selections. The default `mount=:eager` draws every figure on page load.

A layer drawn from HTMXObjects' `bound(p; columns)` (a property an `@htmx`
`semantic_app` page computes in the browser) marks the node, so the page
redraws the plot from the columns the browser computes, with no request, and a
static export accepts it. A figure whose rows AoV computes from such a table in
Julia (an interval or ribbon summary, a faceted `density()`, a faceted figure
whose layers draw different tables, the channel picker's combined columns) is
refused with an `ArgumentError`: refresh it with [`update_spec`](@ref).
"""
function to_node(spec; id=nothing, width=nothing, height=nothing, actions=false, signals=nothing, fit_width=true, mount=:eager)
    spec = _resolved_figure(spec)
    _to_node(spec, _report_lowering(spec, width, height), _bound_tables(spec);
        id, width, height, actions, signals, fit_width, mount)
end

# `to_node` with the figure a report draws for it (`_FigureSource`), for a spec
# whose layers draw the bound tables `bound_tables` (the picker lowers its
# figure first and passes the lowered dict with them).
function _to_node(spec, source::_FigureSource, bound_tables=_bound_tables(spec); id=nothing, width=nothing,
        height=nothing, actions=false, signals=nothing, fit_width=true, mount=:eager)
    mount in (:eager, :viewport) || throw(ArgumentError("mount must be :eager or :viewport"))
    vl = _embed_spec(spec; width, height, fit_width)
    # Rows a page computes in the browser (`bound_columns.jl`): the area that
    # holds the plot and its embed script carries the binding, so a static
    # export reads everything in it, the embedded rows included, as bound.
    bound = _bound_dataset(vl, bound_tables)
    isnothing(bound) || (vl = bound.vl)
    _note_row_names(vl)
    json = _vl_json(_wire_spec(vl))
    id = _sanitize_id(something(id, "vega-" * string(abs(hash(isnothing(bound) ? json : bound.key)), base=16)))
    area = isnothing(bound) ? (; class="aov-plot-area") :
        (; class="aov-plot-area", data_aov_bound_for=id, _bound_attrs(first(bound.bindings)...)...)
    if mount === :viewport
        # Reserve the drawing before the runtime loads, including on an
        # after-paint page. Controls and captions occupy their own space.
        estimate = max(1, ceil(Int, plot_size(vl).height))
        area = (; area..., data_aov_viewport=id, style="min-height: $(estimate)px")
    end
    # A plot that draws several bound tables carries the first binding on its
    # area and each further one on an empty marker inside it. The page raises
    # its event on that marker, which names the plot too (the runtime's
    # `_watchBound`), and the export reads the marker as part of the area.
    markers = isnothing(bound) ? () : Tuple(h.span(; hidden="", data_aov_bound_for=id, _bound_attrs(b...)...)
        for b in bound.bindings[2:end])

    # Queue embed for deferred execution (after layout is computed)
    embed_opts = "{actions: $actions}"
    signal_js = ""
    if !isnothing(signals)
        for sig in signals
            sname = _sig_get(sig, :signal)
            surl = _sig_get(sig, :url)
            starget = _sig_get(sig, :target, "body")
            sswap = _sig_get(sig, :swap, "innerHTML")
            sdebounce = _sig_get(sig, :debounce, 300)
            signal_js *= "AoV.signalToHtmx('$id', '$sname', '$surl', '$starget', '$sswap', $sdebounce);\n"
        end
    end

    h.div(; area...)(
        h.div(; id=id, class="u-w-full"),
        _runtime_script("AoV.embed('$id', $json, $embed_opts).then(function(){$signal_js});"),
        markers...,
        # Markdown-only; emits zero bytes of HTML. Without it a `?plain` read of
        # a figure-only route is an empty body — see `PlotSummary`.
        # Writes nothing: what a captioned figure draws in a report.
        source,
        PlotSummary(plot_summary_md(vl; id=id)),
    )
end

# The columns of the rows a figure embeds, for a caller that checks names a page
# gave against them (`with_plot_caption`'s `table_columns`), so that no other
# figure pays for reading them: `(f(), names)`, where `names` is `nothing` when
# Julia does not hold every row the figure draws (a table read from a URL, or
# one still empty).
function _with_row_names(f)
    seen = Ref{Union{Nothing,Vector{String}}}(nothing)
    node = task_local_storage(f, :aov_row_names, seen)
    node, seen[]
end
function _note_row_names(vl)
    seen = get(task_local_storage(), :aov_row_names, nothing)
    isnothing(seen) || (seen[] = _row_names(vl))
    nothing
end
function _row_names(vl)
    names, known = OrderedSet{String}(), true
    _each_view(vl) do view
        data = get(view, "data", nothing)
        isnothing(data) && return
        rows = data isa AbstractDict ? get(data, "values", nothing) : nothing
        known &= rows isa AbstractVector && !isempty(rows)
        known || return
        _each_row_name(k -> push!(names, k), rows)
    end
    known && !isempty(names) ? collect(names) : nothing
end
_each_row_name(f, rows) = foreach(r -> r isa AbstractDict && foreach(k -> f(string(k)), keys(r)), rows)
# A table still held as its columns names them without building its rows.
_each_row_name(f, t::_TableRows) =
    isnothing(_columns_if_unbuilt(t)) ? _each_row_name(f, _rows!(t)) : foreach(f, t.names)

# The Vega-Lite dict `to_node`/`update_spec` embed: `spec` with the width/height
# overrides and the responsive-sizing defaults applied. A spec the runtime should
# size to its container carries `_aov.fitWidth = true`; that key, not the mere
# presence of `_aov` (which also holds legend, theme and ribbon metadata), is
# what the runtime's `_fitSized` reads.
function _embed_spec(spec; width=nothing, height=nothing, fit_width=true)
    vl = _as_vl_dict(spec)
    !isnothing(width) && (vl["width"] = width)
    !isnothing(height) && (vl["height"] = height)
    # Only apply fit_width defaults if no explicit width was set (via config or kwarg)
    has_explicit_width = !isnothing(_as_number(get(vl, "width", nothing)))
    inner_spec = _as_dict(get(vl, "spec", nothing))
    has_explicit_inner_width = !isnothing(inner_spec) && haskey(inner_spec, "width")
    fit = fit_width && !has_explicit_width && !has_explicit_inner_width
    if fit && haskey(vl, "hconcat") && haskey(something(_as_dict(get(vl, "_aov", nothing)), Dict()), "nFacetCols")
        # Per-column-Y concat (`to_vegalite` already stored its column count):
        # the runtime sizes every child from the container.
        vl["_aov"] = _aov_hint_with(vl, "fitWidth" => true)
    elseif fit && (haskey(vl, "vconcat") || haskey(vl, "concat")) &&
            haskey(something(_as_dict(get(vl, "_aov", nothing)), Dict()), "panels")
        # A `vconcat` stack, or a per-wrap-Y `concat`: the runtime sizes every
        # panel from the container (a stack's to its width, a wrap's to its
        # share of a row).
        kids = get(vl, "vconcat", get(vl, "concat", nothing))
        all(p -> !(p isa AbstractDict && haskey(p, "width")), kids) &&
            (vl["_aov"] = _aov_hint_with(vl, "fitWidth" => true))
    elseif fit && !haskey(vl, "hconcat") && !haskey(vl, "vconcat")
        is_faceted = _is_faceted(vl)
        is_layered = haskey(vl, "layer") || is_faceted || haskey(vl, "concat")
        # VL composite marks (boxplot, errorbar, errorband) internally create layers —
        # "width: container" and autosize "fit-x" don't work for them
        is_composite = _is_composite_mark(vl)
        if !is_layered && !is_composite
            # The runtime replaces this container width with a measured plot
            # width. Pad the complete figure so its axes, titles and legends
            # remain measurable; fit-x can clip them inside a fixed canvas.
            # As for layered plots, the authored height stays the plot area's.
            vl["width"] = "container"
            vl["autosize"] = Dict("type" => "pad", "contains" => "padding")
        elseif is_faceted && haskey(vl, "spec")
            # Inject _aov hint for responsive JS resizing, preserving any keys
            # to_vegalite already stored (e.g. maxWidth from config(max_width=)).
            # Copy first: _as_vl_dict is a shallow copy, so the nested Dict (when
            # the caller passed a Dict) is still the caller's.
            n_facet_cols = _count_facet_cols(vl)
            vl["_aov"] = _aov_hint_with(vl, "nFacetCols" => n_facet_cols, "fitWidth" => true)
            if !haskey(vl["spec"], "width")
                # Same for the inner spec: write the fallback into a copy.
                inner = copy(vl["spec"])
                inner["width"] = 400  # fallback, JS overrides
                vl["spec"] = inner
            end
        else
            # Layered/composite: mark for responsive JS resizing (same _aov
            # preservation as above). Encoding-level column facets additionally
            # carry the column count: VL sizes top-level width PER CELL there,
            # so the JS must divide (see _count_encoding_facet_cols).
            n_enc_cols = _count_encoding_facet_cols(vl)
            vl["_aov"] = isnothing(n_enc_cols) ? _aov_hint_with(vl, "fitWidth" => true) :
                _aov_hint_with(vl, "nFacetCols" => n_enc_cols, "fitWidth" => true)
            if !haskey(vl, "width")
                vl["width"] = 400  # fallback, JS overrides
            end
        end
    end
    # Fitting the width can turn a stepped category axis into a fixed one.
    # With a numeric aspect the browser sets the panel height as well.
    panel = something(inner_spec, vl)
    aspect = _spec_get(get(vl, "_aov", nothing), "aspect")
    _resolve_facet_offsets!(vl; fit_aspect=aspect isa Real && (fit || get(panel, "width", nothing) isa Real))
    _broadcast_cross_source_layers!(vl)
    _embed_ribbon_view_alt!(vl; width, height, fit_width)
end

# The other drawing of a ribbon with an interval view (src/ribbon_view.jl) is
# embedded by a view swap, so it is sized like the spec that carries it. Written
# into copies: `_as_vl_dict` shares nested Dicts with the caller.
function _embed_ribbon_view_alt!(vl::Dict; kw...)
    rv = _ribbon_view_meta(vl)
    (isnothing(rv) || !haskey(rv, "alt")) && return vl
    rv = copy(rv)
    rv["alt"] = _embed_spec(rv["alt"]; kw...)
    aov = copy(vl["_aov"])
    aov["ribbonView"] = rv
    vl["_aov"] = aov
    vl
end

"""
    update_data(id, table; name="source_0")

Replace the named raw-row dataset in an existing figure. `id` identifies the
plot; `name` identifies its Vega dataset: the name a table was given with
[`data`](@ref)`(table; name)`, or `"source_0"`, the figure's top-level table
(also when other tables of the figure are named). Returns an HTML update
fragment. `append_data`, `replace_data` and `remove_data` address datasets the
same way.

Use `update_spec` when the browser data were summarized or otherwise lowered
in Julia; replacing those data with raw observations would not recompute the
summary. The runtime retains accepted row updates during responsive re-embeds.
"""
function update_data(id, table; name="source_0")
    id = _sanitize_id(id)
    _runtime_script("AoV.updateData('$id', $(_rows_payload(table)), '$name');")
end

# --- Columnar wire format -------------------------------------------------
# Rows bound for the AoV runtime — `append_data`/`update_data` tables and the
# inline datasets `to_node`/`update_spec` embed — travel column by column,
#
#     {"n": <rows>, "columns": {"<name>": <column>, …}}
#
# where each column is one of
#
#     [v₀, v₁, …]                     the values, one per row;
#     "a" / 1.5 / true / null         one value shared by every row;
#     {"runs": [v…], "lengths": [k…]} v₁ repeated k₁ times, then v₂ …;
#     {"start": a, "step": b, …}      a numeric sequence: row i holds
#                                     ((a + j·b)·scale)/den, j = i mod period
#                                     (`scale`, `den`, `period` optional).
#
# An embedded dataset whose rows do not all have the same keys (a faceted
# figure's merge of several tables) travels as consecutive parts of that form,
#
#     {"n": <rows>, "parts": [{"n": …, "columns": …}, …]}
#
# whose rows, in order, are the dataset's rows (`_wire_rows`).
#
# `AoV._rowsFromColumns` expands it to the row objects the row-wise JSON
# parses to, with the same values: a sequence is chosen only when JavaScript's
# double arithmetic reproduces every value bit for bit, which is checked here
# in the same Float64 operations. So a regular coordinate axis is sent as
# three numbers, a constant label once, and no per-row keys are repeated.

function _wire_table(table)
    cols = Tables.columns(table)
    names = Tables.columnnames(cols)
    n = isempty(names) ? 0 : length(Tables.getcolumn(cols, first(names)))
    _wire_columns(n, (string(k) => Tables.getcolumn(cols, k) for k in names))
end

function _wire_columns(n, named_columns)
    columns = JSON.Object{String,Any}()
    for (name, col) in named_columns
        columns[name] = _wire_column(col)
    end
    JSON.Object{String,Any}("n" => n, "columns" => columns)
end

_wire_column(col) = _wire_column(collect(col))
function _wire_column(col::AbstractVector)
    length(col) == 0 && return col
    starts = _run_starts(col)
    !isnothing(starts) && length(starts) == 1 && _wire_scalar(first(col)) && return first(col)
    seq = _wire_sequence(col)
    !isnothing(seq) && return seq
    isnothing(starts) && return col
    JSON.Object{String,Any}("runs" => [col[firstindex(col) + s - 1] for s in starts],
        "lengths" => diff([starts; length(col) + 1]))
end

# Start (1-based position) of each run of equal values, or `nothing` once
# runs would not halve the column. Equal means same type too: `1` and `true`
# are `isequal` but serialize differently.
function _run_starts(col)
    n = length(col)
    starts = [1]
    i0 = firstindex(col)
    prev = col[i0]
    for k in 2:n
        v = col[i0 + k - 1]
        if !(typeof(v) === typeof(prev) && isequal(v, prev))
            push!(starts, k)
            2 * length(starts) > n && return nothing
        end
        prev = v
    end
    starts
end

# Values JSON writes as a scalar, so a constant column cannot be mistaken
# for an encoded one.
_wire_scalar(v) = v isa Union{AbstractString, Symbol, AbstractChar, Real, Nothing, Missing, TimeType}

# The Float64 JavaScript parses from the value's JSON, or `nothing` when that
# is not a finite number held exactly.
_js_number(x::Float64) = isfinite(x) ? x : nothing
_js_number(x::Bool) = nothing
_js_number(x::Integer) = -maxintfloat(Float64) <= x <= maxintfloat(Float64) ? Float64(x) : nothing
_js_number(x) = nothing

function _wire_sequence(col)
    n = length(col)
    n >= 3 || return nothing
    u = Vector{Float64}(undef, n)
    for (k, x) in enumerate(col)
        v = _js_number(x)
        isnothing(v) && return nothing
        u[k] = v
    end
    # A coordinate repeated per series (a long table) restarts at its first value.
    period = something(findnext(==(u[1]), u, 2), n + 1) - 1
    period == n || (period >= 3 && all(k -> u[k] === u[k - period], period+1:n)) || return nothing
    seq = _affine_sequence(view(u, 1:period))
    isnothing(seq) && return nothing
    period < n && (seq["period"] = period)
    seq
end

# ((a + j·b)·scale)/den, j = 0, 1, …: the forms Julia grids take.
function _affine_sequence(u)
    a, b = u[1], u[2] - u[1]
    # t0 .+ (0:n-1) .* dt
    _reproduces(u, a, b, nothing, nothing) && return _sequence(a, b)
    # (o:o+n-1) .* dt
    o = a / b
    if isfinite(o) && isinteger(o) && abs(o) <= maxintfloat(Float64) && _reproduces(u, o, 1.0, b, nothing)
        return _sequence(o, 1.0; scale=b)
    end
    # range(lo, hi, length=n) / lo:step:hi: correctly rounded (p + j·q)/d
    pqd = _rational_steps(first(u), last(u), length(u))
    isnothing(pqd) && return nothing
    p, q, d = pqd
    _reproduces(u, p, q, nothing, d) ? _sequence(p, q; den=d) : nothing
end

function _reproduces(u, a, b, scale, den)
    for (j, x) in enumerate(u)
        v = a + (j - 1) * b
        isnothing(scale) || (v *= scale)
        isnothing(den) || (v /= den)
        v === x || return false
    end
    true
end

function _sequence(a, b; scale=nothing, den=nothing)
    seq = JSON.Object{String,Any}("start" => a, "step" => b)
    isnothing(scale) || (seq["scale"] = scale)
    isnothing(den) || (seq["den"] = den)
    seq
end

# Integers p, q, d (as exact Float64s) with lo == p/d and hi == (p + (m-1)·q)/d,
# where lo and hi read as the simplest fractions they round from, or `nothing`.
function _rational_steps(lo, hi, m)
    _exact_rational(x) = isinteger(x) ? Rational{BigInt}(BigInt(x)) : rationalize(BigInt, x)
    rlo, rhi = _exact_rational(lo), _exact_rational(hi)
    step = (rhi - rlo) / (m - 1)
    d = lcm(denominator(rlo), denominator(step))
    p, q = numerator(rlo * d), numerator(step * d)
    limit = BigInt(maxintfloat(Float64))
    (d <= limit && abs(p) + (m - 1) * abs(q) <= limit) || return nothing
    (Float64(p), Float64(q), Float64(d))
end

# The runtime-bound copy of a Vega-Lite spec: every inline dataset (`data.values`
# rows, `datasets` entries) in the columnar form above. `spec` is not modified.
_wire_spec(x) = x
_wire_spec(v::AbstractVector) = Any[_wire_spec(e) for e in v]
function _wire_spec(d::AbstractDict)
    out = Dict{keytype(d),Any}()
    for (k, x) in d
        out[k] = k == "data" && x isa AbstractDict ? _wire_data(x) :
            k == "datasets" && x isa AbstractDict ?
                Dict{keytype(x),Any}(name => something(_wire_rows(rows), rows) for (name, rows) in x) :
            _wire_spec(x)
    end
    out
end
function _wire_data(d::AbstractDict)
    wire = _wire_rows(get(d, "values", nothing))
    isnothing(wire) && return d
    out = Dict{keytype(d),Any}(d)
    out["values"] = wire
    out
end

# Inline rows as columns. A column cannot say that a row lacks a key, so rows
# go column by column in parts: each run of consecutive rows with the same keys
# is one `{n, columns}`. Rows that all share their keys are a single part, sent
# as it is; rows whose keys change (a faceted figure's `__src` merge of its
# layers' tables, `layers_to_vl`) go as `{n, parts: [{n, columns}, …]}` in row
# order, so each table's keys are written once and its `__src` tag is one
# scalar. When the parts would not halve the row count, the rows stay rows.
_wire_rows(rows) = nothing
function _wire_rows(rows::AbstractVector)
    (isempty(rows) || !all(r -> r isa AbstractDict, rows)) && return nothing
    starts = _key_run_starts(rows)
    isnothing(starts) && return nothing
    i0 = firstindex(rows)
    parts = [_wire_part(view(rows, i0 + a - 1:i0 + b - 2))
             for (a, b) in zip(starts, [starts[2:end]; length(rows) + 1])]
    length(parts) == 1 && return only(parts)
    JSON.Object{String,Any}("n" => length(rows), "parts" => parts)
end

function _wire_part(rows)
    ks = collect(keys(first(rows)))
    _wire_columns(length(rows), (string(k) => c for (k, c) in zip(ks, _row_columns(rows, ks))))
end

# A table's rows still held as its columns (`_TableRows`) are one part, written
# from the columns: each through `_vl_safe` as its rows hold it, then the same
# encoding, so the wire is the one its built rows would give. Built rows (a
# pass read or changed them) are written as rows.
function _wire_rows(t::_TableRows)
    isnothing(_columns_if_unbuilt(t)) && return _wire_rows(_rows!(t))
    t.n == 0 && return nothing
    _wire_columns(t.n, (name => _safe_column(col) for (name, col) in zip(t.names, t.columns)))
end

# A column's values as the rows hold them (non-finite numbers as `nothing`).
_safe_column(col::AbstractVector{<:Union{AbstractString,Symbol,Bool}}) = col
_safe_column(col::AbstractVector) = map(_vl_safe, col)

# One vector per key of `ks`: the value each of `rows` holds under it. A row
# is read in its own order, which for the rows of one table is the order of
# `ks` (`data_to_vl` writes each of them in the table's column order), so a
# value is taken by its position instead of by hashing its key; that lookup
# was most of the time this wire took (snag `data-to-vl-build-e5ba7163`). A
# row in another order is read by key.
function _row_columns(rows, ks)
    cols = [Vector{Any}(undef, length(rows)) for _ in ks]
    for (i, r) in enumerate(rows)
        _read_row_in_order!(cols, i, r, ks) && continue
        for (j, k) in enumerate(ks)
            cols[j][i] = r[k]
        end
    end
    cols
end

# Whether `r` holds exactly the keys `ks` in that order; its values are then
# in `cols[j][i]`.
function _read_row_in_order!(cols, i, r, ks)
    j = 0
    for (k, v) in r
        j += 1
        (j <= length(ks) && isequal(k, ks[j])) || return false
        cols[j][i] = v
    end
    j == length(ks)
end

# Start (1-based position) of each run of rows with the same keys, or `nothing`
# once the runs would not halve the row count (as `_run_starts` does for values).
function _key_run_starts(rows)
    n = length(rows)
    starts = [1]
    i0 = firstindex(rows)
    prev = rows[i0]
    for k in 2:n
        r = rows[i0 + k - 1]
        if !(length(r) == length(prev) && all(key -> haskey(r, key), keys(prev)))
            push!(starts, k)
            2 * length(starts) > n && return nothing
            prev = r
        end
    end
    starts
end

# The wire read back in Julia (`embedded_spec`): `_rows_from_wire` expands it
# to the rows `AoV._rowsFromColumns` does, a sequence with the same Float64
# operations, and `_expand_spec_data!` walks a spec as `AoV._expandSpecData`
# does. A change to the wire changes the encoder above, the runtime and this
# reading together: `test/columnar_wire.jl` checks this reading against the
# row-wise JSON of every case it sends, `test/embedded_spec.jl` whole specs.
_wire_count(n) = n isa Real && !(n isa Bool)
_is_wire(x) = false
_is_wire(d::AbstractDict) = _wire_count(get(d, "n", nothing)) &&
    (get(d, "parts", nothing) isa AbstractVector || get(d, "columns", nothing) isa AbstractDict)

_rows_from_wire(x) = x
function _rows_from_wire(d::AbstractDict)
    _is_wire(d) || return d
    n = Int(d["n"])
    parts = get(d, "parts", nothing)
    if parts isa AbstractVector
        rows = Any[]
        for part in parts
            r = _rows_from_wire(part)
            r isa AbstractVector || throw(ArgumentError("a part of a $n-row dataset is not a row table"))
            append!(rows, r)
        end
        length(rows) == n ||
            throw(ArgumentError("a dataset of $n rows arrived in parts holding $(length(rows))"))
        return rows
    end
    cols = d["columns"]
    names = collect(keys(cols))
    colvals = [_wire_values(string(k), cols[k], n) for k in names]
    rows = Vector{Any}(undef, n)
    for i in 1:n
        row = JSON.Object{String,Any}()
        for (k, v) in zip(names, colvals)
            row[string(k)] = v[i]
        end
        rows[i] = row
    end
    rows
end

function _wire_values(name, c, n)
    if c isa AbstractVector
        length(c) == n || throw(ArgumentError("column \"$name\" holds $(length(c)) values for $n rows"))
        return c
    end
    c isa AbstractDict || return fill(c, n)
    runs = get(c, "runs", nothing)
    if runs isa AbstractVector
        out = Vector{Any}(undef, n)
        k = 0
        for (v, m) in zip(runs, c["lengths"]), _ in 1:m
            k += 1
            k <= n && (out[k] = v)
        end
        k == n || throw(ArgumentError("column \"$name\" holds runs of $k values for $n rows"))
        return out
    end
    a, b = get(c, "start", nothing), get(c, "step", nothing)
    if _wire_count(a) && _wire_count(b)
        p = get(c, "period", nothing)
        p = isnothing(p) || p == 0 ? n : Int(p)
        scale, den = get(c, "scale", nothing), get(c, "den", nothing)
        return [_wire_term(Float64(a), Float64(b), (i - 1) % p, scale, den) for i in 1:n]
    end
    throw(ArgumentError("column \"$name\" has an unknown encoding with keys " * join(keys(c), ", ")))
end

function _wire_term(a, b, j, scale, den)
    v = a + j * b
    isnothing(scale) || (v *= Float64(scale))
    isnothing(den) || (v /= Float64(den))
    v
end

function _expand_spec_data!(v)
    if v isa AbstractVector
        foreach(_expand_spec_data!, v)
    elseif v isa AbstractDict
        for k in collect(keys(v))
            x = v[k]
            if k == "data" && x isa AbstractDict
                rows = get(x, "values", nothing)
                if _is_wire(rows)
                    x["values"] = _rows_from_wire(rows)
                elseif !(rows isa AbstractVector)
                    _expand_spec_data!(x)
                end
            elseif k == "datasets" && x isa AbstractDict
                for name in collect(keys(x))
                    _is_wire(x[name]) && (x[name] = _rows_from_wire(x[name]))
                end
            else
                _expand_spec_data!(x)
            end
        end
    end
    v
end

# Each `AoV.embed(id, spec, …)` / `AoV.updateSpec(id, spec, …)` call in `html`
# whose spec is written inline, as `id => spec JSON text`, in page order.
const _SPEC_CALL = r"AoV\.(?:embed|updateSpec)\('([^']*)',\s*\{"
function _embedded_spec_texts(html::String)
    found = Pair{String,String}[]
    for m in eachmatch(_SPEC_CALL, html)
        i = m.offset + ncodeunits(m.match) - 1      # the spec's opening brace
        push!(found, String(m.captures[1]) => html[i:_json_value_end(html, i)])
    end
    found
end

# Index of the brace or bracket that closes the JSON value opening at `i`.
function _json_value_end(s::String, i::Int)
    depth, in_string, escaped = 0, false, false
    for j in i:ncodeunits(s)
        c = codeunit(s, j)
        if in_string
            if escaped
                escaped = false
            elseif c == UInt8('\\')
                escaped = true
            elseif c == UInt8('"')
                in_string = false
            end
        elseif c == UInt8('"')
            in_string = true
        elseif c == UInt8('{') || c == UInt8('[')
            depth += 1
        elseif c == UInt8('}') || c == UInt8(']')
            depth -= 1
            depth == 0 && return j
        end
    end
    throw(ArgumentError("an AoV plot spec in the HTML is not terminated"))
end

"""
    embedded_spec(html, plot_id=nothing)

The Vega-Lite spec that `html` hands AlgebraOfVega's browser runtime for the
plot `plot_id`, with every inline dataset (`data.values` and `datasets`
entries) as the row objects the runtime draws from: what the browser receives.

`html` is an HTML string, or any value with a `text/html` `show` (a
`vdraw`/`to_node` node, a `with_plot_caption` figure, an `update_spec`
fragment, a page), which is rendered first. `plot_id` is the id the plot was
given (`id=`, `plot_id=`); leave it out when `html` holds a single AoV plot.

The spec is the one `to_node` or `update_spec` wrote into the page. Its rows
equal the rows of `to_json` for the same figure and `auto_remap` options,
parsed with `JSON.parse`; the rest of it also carries the page's sizing and
runtime keys. The page sends inline rows in a compact column form that is
internal and may change, so read them through this function rather than from
the page text. Numbers that a column sends as a regular sequence come back as
`Float64`, as the browser reads them: compare rows with `==`.

Throws an `ArgumentError` when `html` holds no spec for `plot_id`, or more
than one (a plot and an `update_spec` for it in one string).

```julia
fig = with_plot_caption(spec, "Predictions"; plot_id="ppc", auto_remap=remap)
rows = embedded_spec(fig, "ppc")["data"]["values"]
@test rows == JSON.parse(to_json(spec; auto_remap=remap))["data"]["values"]
```
"""
embedded_spec(x, plot_id=nothing) = embedded_spec(repr(MIME"text/html"(), x), plot_id)
function embedded_spec(html::AbstractString, plot_id=nothing)
    texts = _embedded_spec_texts(String(html))
    id = isnothing(plot_id) ? nothing : _sanitize_id(plot_id)
    hits = isnothing(id) ? texts : filter(t -> first(t) == id, texts)
    if length(hits) != 1
        held = isempty(texts) ? "no AoV plot spec" :
            join(("$(count(t -> first(t) == i, texts)) for $(repr(i))" for i in unique(first.(texts))), ", ")
        target = isnothing(id) ? "a single AoV plot spec" : "one spec for plot id $(repr(id))"
        hint = isnothing(id) && length(unique(first.(texts))) > 1 ? "; pass the plot id" : ""
        throw(ArgumentError("embedded_spec: expected $target, but the HTML holds $held$hint."))
    end
    _expand_spec_data!(JSON.parse(last(only(hits))))
end

# The rows of `table` as the runtime's data operations receive them.
_rows_payload(table) = _vl_json(_wire_table(table))

"""
    append_data(id, table; name="source_0", max_rows=nothing)

Append raw rows to a rendered dataset. `max_rows` optionally retains only the
most recent rows. `id` is the stable plot id and `name` the dataset name.
Use `update_spec` for Julia-computed summaries or a changed layer structure.
"""
function append_data(id, table; name="source_0", max_rows=nothing)
    id = _sanitize_id(id)
    _runtime_script("AoV.appendData('$id', $(_rows_payload(table)), '$name', $(something(max_rows, "null")));")
end

"""
    replace_data(id, table; key, name="source_0")

Replace rows belonging to the groups present in `table`, retaining other
groups. `key` is a column or vector of columns defining group identity.
`name` selects the dataset. Returns an HTML update fragment for plot `id`.
Use `update_spec` when refreshing summaries computed in Julia.
"""
function replace_data(id, table; key, name="source_0")
    id = _sanitize_id(id)
    fields = _replace_key(key)
    columns = string.(Tables.columnnames(Tables.columns(table)))
    absent = setdiff(fields, columns)
    isempty(absent) || throw(ArgumentError("replace_data: key column(s) $(join(absent, ", ")) " *
        "not in the table; it has $(join(columns, ", "))"))
    _runtime_script("AoV.replaceData('$id', $(_rows_payload(table)), $(_vl_json(fields)), '$name');")
end

_replace_key(key::Union{Symbol,AbstractString}) = [string(key)]
function _replace_key(key::AbstractVector)
    isempty(key) && throw(ArgumentError("replace_data: `key` names no column"))
    string.(key)
end

"""
    remove_data(id, value; key, name="source_0")

Remove rows whose `key` matches `value` from the named dataset of plot `id`.
`key` can identify one or several columns. Returns an HTML update fragment;
the page needs the AoV runtime, which queues updates until the view is ready.
"""
function remove_data(id, value; key, name="source_0")
    id = _sanitize_id(id)
    fields = _replace_key(key)
    values = if length(fields) == 1
        value isa Tuple && throw(ArgumentError("remove_data: a single-column `key` needs one value, not a tuple"))
        [value]
    elseif value isa Tuple && length(value) == length(fields)
        collect(value)
    else
        throw(ArgumentError("remove_data: a composite `key` needs a tuple of $(length(fields)) values"))
    end
    _runtime_script("AoV.removeData('$id', $(_vl_json(values)), $(_vl_json(fields)), '$name');")
end

"""
    update_spec(id, spec; auto_remap=nothing, width, height, actions, fit_width)

Refresh a rendered figure by lowering a new drawable, including its data,
analyses, and layers. For a remappable plot, pass the same `auto_remap` options
used to create its controls. The reader's current assignment is reapplied.

A data-only refresh can retain the live view and zoom. Structural changes
re-embed the figure. Optional size and action settings override the refreshed
figure's display settings.
"""
function update_spec(id, spec; auto_remap::Union{Nothing,NamedTuple}=nothing,
                     width=nothing, height=nothing, actions=false, fit_width=true)
    id = _sanitize_id(id)
    lowered = isnothing(auto_remap) ? spec : _auto_remap_lowering(spec; auto_remap...).vl
    json = _vl_json(_wire_spec(_embed_spec(lowered; width, height, fit_width)))
    _runtime_script("AoV.updateSpec('$id', $json, {actions: $actions});")
end

"""
    resolve_channels(dimensions; color_default, row_default, column_default, detail_default, pinned, fixed, channels, labels)

Resolve named dimensions into color, row, column, and detail assignments.
A dimension is a `field => label` pair or a field name alone. A name alone, and
a `fixed` field not among the dimensions, takes its label from `labels` (field
name to label), else reads as its name does: `dose_group` as "Dose Group".
Defaults suggest assignments; `fixed` pins selected channels; `pinned` collects
unassigned dimensions. `channels` selects the available channels. Returns the
resolved assignment used by remapping controls.
"""
function resolve_channels(dimensions;
    color_default=String[], row_default=String[], column_default=String[], detail_default=String[],
    off_default=String[],
    x_default=String[], y_default=String[],
    channels=[:color, :row, :column, :detail],
    pinned::Symbol=:color,
    fixed=Dict{Symbol,Any}(),
    extra_assigned::AbstractVector=String[],
    labels=Dict{String,String}())

    color_default = _norm_string_list(color_default)
    row_default = _norm_string_list(row_default)
    column_default = _norm_string_list(column_default)
    detail_default = _norm_string_list(detail_default)
    # `off` (label "Pooled") is a picker channel that maps to NO encoding: its
    # dims are removed from the mark so their values pool. Tracked in `defaults`
    # so the generic pinned-absorb loop excludes off-dims from the catch-all.
    off_default = _norm_string_list(off_default)
    x_default = _norm_string_list(x_default)
    y_default = _norm_string_list(y_default)
    # x/y are single-select; keep only the first field if multiple are passed.
    length(x_default) > 1 && (x_default = x_default[1:1])
    length(y_default) > 1 && (y_default = y_default[1:1])
    defaults = Dict("color" => color_default, "row" => row_default,
                     "column" => column_default, "detail" => detail_default,
                     "off" => off_default,
                     "x" => x_default, "y" => y_default)
    extra_assigned_norm = String[string(f) for f in extra_assigned]

    dims = [_dim_pair(d, labels) for d in dimensions]

    # Normalize fixed
    fixed_norm = Dict{String,Vector{String}}()
    for (k, v) in fixed
        fixed_norm[string(k)] = _to_string_vec(v)
    end

    # Auto-add fixed fields to dims if not already present
    dim_fields = Set(first.(dims))
    for fs in values(fixed_norm)
        for f in fs
            if !(f in dim_fields)
                push!(dims, _dim_pair(f, labels))
                push!(dim_fields, f)
            end
        end
    end

    # Editable channels (not fixed)
    editable = [ch for ch in channels if !haskey(fixed_norm, string(ch))]

    # Label lookup
    dim_label_map = Dict(first(d) => last(d) for d in dims)
    _pretty(f) = get(() -> _dim_label(labels, f), dim_label_map, f)

    # Pinned channel absorbs all unassigned dims
    pinned_str = string(pinned)
    assigned_elsewhere = Set{String}()
    for ch in editable
        ch_str = string(ch)
        ch_str == pinned_str && continue
        for f in get(defaults, ch_str, String[])
            push!(assigned_elsewhere, f)
        end
    end
    for fs in values(fixed_norm)
        for f in fs; push!(assigned_elsewhere, f); end
    end
    # Positional (x/y) and any other fields the caller flags as "already used"
    # elsewhere in the plot. Even when :x/:y are not picker channels, their
    # positional fields should not get absorbed into the pinned catch-all.
    for f in extra_assigned_norm
        push!(assigned_elsewhere, f)
    end
    defaults[pinned_str] = [first(d) for d in dims if !(first(d) in assigned_elsewhere)]

    # Build kwargs for a channel's field list.
    # AoG mapping() uses :col (not :column) for column faceting.
    # x/y are positional in AoG — they aren't re-composed here; the JS
    # remapEncoding path rewrites encoding.x.field / encoding.y.field on
    # the VL spec directly when the user swaps them via the picker.
    _aog_key(ch) = ch == :column ? :col : ch
    function _channel_kw(ch_sym, fields)
        isempty(fields) && return (;)
        ch_sym in (:x, :y) && return (;)
        k = _aog_key(ch_sym)
        if length(fields) == 1
            return (; k => Symbol(fields[1]) => _pretty(fields[1]))
        end
        combo = Symbol("__aov_$(ch_sym)")
        combo_label = join([_pretty(f) for f in fields], " / ")
        return (; k => combo => combo_label)
    end

    color_fields = get(defaults, "color", String[])
    row_fields = get(defaults, "row", String[])
    column_fields = get(defaults, "column", String[])
    detail_fields = get(defaults, "detail", String[])
    off_fields = get(defaults, "off", String[])
    x_fields = get(defaults, "x", String[])
    y_fields = get(defaults, "y", String[])

    color_kw = _channel_kw(:color, color_fields)
    row_kw = _channel_kw(:row, row_fields)
    column_kw = _channel_kw(:column, column_fields)
    detail = Symbol.(detail_fields)

    # When a channel uses a combo (2+ fields), the individual fields must also
    # appear in detail so they survive the AoG summary into the VL spec data.
    # (The combo column carries the visual encoding; detail preserves the components.)
    for fields in (color_fields, row_fields, column_fields)
        length(fields) > 1 && for f in fields
            s = Symbol(f)
            s in detail || push!(detail, s)
        end
    end

    # Fixed channels → kwargs
    fixed_kw_parts = NamedTuple[]
    for (ch_str, fs) in fixed_norm
        ch_sym = Symbol(ch_str)
        ch_sym in (:color, :row, :column) || continue  # detail handled differently
        kw = _channel_kw(ch_sym, fs)
        push!(fixed_kw_parts, kw)
    end
    # Also add fixed detail fields
    if haskey(fixed_norm, "detail")
        append!(detail, Symbol.(fixed_norm["detail"]))
    end
    fixed_kw = isempty(fixed_kw_parts) ? (;) : merge(fixed_kw_parts...)

    (; color_kw, row_kw, column_kw, fixed_kw, detail,
       color_fields, row_fields, column_fields, detail_fields, off_fields,
       x_fields, y_fields,
       dim_label_map, dims, defaults, fixed=fixed_norm, pinned, channels,
       extra_assigned=extra_assigned_norm)
end

# The fields channel `ch` (`:color`, `:row` or `:column`) of a resolved figure
# encodes: the picker's assignment, else the `fixed=` one. `color_fields` /
# `row_fields` / `column_fields` hold only the former, so a fixed facet field
# read from them alone is never broadcast or combined. `_rebuild_layer` merges
# the picker kws over `fixed_kw`, so where both exist the picker's wins here too.
function _encoded_fields(resolved, ch::Symbol)
    fields = getproperty(resolved, Symbol(ch, :_fields))
    isempty(fields) ? get(resolved.fixed, string(ch), String[]) : fields
end

"""
    apply_combo!(df, fields, combo_col=:__aov_combo)

Build a synthetic combo column on `df` by joining values of `fields` with " / ".
No-op if `length(fields) <= 1`. **Silently skips entirely if any field is
missing from `df`** — leaving the combo column unset on this layer so the
downstream cross-source broadcast pass can replicate the layer across every
unique combo value (this is how secondary layers like dose VLines or
observation scatters fan out across model facets). Returns `df`.
"""
function apply_combo!(df, fields, combo_col=:__aov_combo)
    length(fields) <= 1 && return df
    syms = Symbol.(fields)
    all(s -> hasproperty(df, s), syms) || return df
    df[!, combo_col] = [join([string(r[s]) for s in syms], " / ") for r in eachrow(df)]
    df
end

"""
    apply_combos!(df, resolved)

Build all synthetic combo columns (`__aov_color`, `__aov_row`, `__aov_column`)
on `df` for the channels in `resolved`. Per-layer: each channel's combo column
is built only if `df` has every component field; otherwise it's silently
skipped so the broadcast pass replicates the layer.

Returns `df`. **Does not refine `resolved`** — for global stripping of
absent / single-valued dims (which fixes static-render labels and the picker
catch-all), call `refine_channels(resolved, dfs...)` before building the
spec instead.
"""
function apply_combos!(df, resolved)
    apply_combo!(df, _encoded_fields(resolved, :color), :__aov_color)
    apply_combo!(df, _encoded_fields(resolved, :row), :__aov_row)
    apply_combo!(df, _encoded_fields(resolved, :column), :__aov_column)
    df
end

"""
    refine_channels(resolved, tables...)

Remove dimensions that are absent from every table, or have at most one
distinct value in every table containing them. This also filters fixed
assignments. Pass the result of `resolve_channels` and the tables the figure
actually uses.
"""
function refine_channels(resolved::NamedTuple, tables...)
    isempty(tables) && return resolved
    # A field is "useful" iff some table has it with >1 unique value.
    cols_per = [Set(Symbol.(Tables.columnnames(t))) for t in tables]
    _useful = function(field)
        sym = Symbol(field)
        for (i, t) in enumerate(tables)
            sym in cols_per[i] || continue
            length(unique(Tables.getcolumn(t, sym))) > 1 && return true
        end
        false
    end
    useful_dims = filter(d -> _useful(first(d)), resolved.dims)
    useful_fixed = Dict{String,Vector{String}}()
    for (ch, fs) in resolved.fixed
        kept = filter(_useful, fs)
        isempty(kept) || (useful_fixed[ch] = kept)
    end
    # Validate: a `fixed=` facet/colour assignment must not collide with a
    # DIFFERENT field the base `mapping(...)` already put on the same channel.
    # When it does (e.g. base `col=:assay` + `fixed=Dict(:column=>"outcome")`),
    # both a default channel kw and a fixed channel kw target the same AoG key;
    # the `_rebuild_layer` merge lets the base default win, silently dropping the
    # pinned field and mis-faceting the plot with no signal to the reader. We
    # only check fixed fields that survived the `_useful` cardinality filter
    # above, so a single-valued fixed field — which produces no facet anyway —
    # never trips this. A fixed field absent from the base mapping (the
    # documented legitimate `fixed=` use, e.g. the `auto_remap_node` docstring)
    # has an empty base default for its channel and passes.
    _flabel(f) = get(resolved.dim_label_map, f, f)
    _flabels(fs) = join(("`$f`" * (_flabel(f) == f ? "" : " ($(_flabel(f)))") for f in fs), ", ")
    for (ch, kept_fixed) in useful_fixed
        ch in ("color", "row", "column") || continue
        ch == string(resolved.pinned) && continue
        conflicting = filter(f -> !(f in kept_fixed), get(resolved.defaults, ch, String[]))
        isempty(conflicting) && continue
        error("""
        auto_remap: the :$ch channel is pinned via `fixed=` to $(_flabels(kept_fixed)), but the \
        base `mapping(...)` already assigns $(_flabels(conflicting)) to the same channel. Two \
        different fields cannot share the :$ch facet — the `fixed=` assignment is silently \
        overridden by the base mapping's, dropping the pinned field and mis-faceting the plot. \
        Fix it by ONE of:
          • remove $(_flabels(conflicting)) from :$ch in the base `mapping(...)` (assign it another \
        channel or drop it) so `fixed=` owns :$ch; or
          • drop the `fixed=Dict(:$ch => …)` entry and set the field on :$ch directly in `mapping(...)`; or
          • move $(_flabels(conflicting)) into `dims` and let the reader pick its channel at runtime \
        instead of pinning one.""")
    end
    unchanged = length(useful_dims) == length(resolved.dims) &&
                length(useful_fixed) == length(resolved.fixed) &&
                all(length(useful_fixed[k]) == length(resolved.fixed[k]) for k in keys(resolved.fixed))
    unchanged && return resolved
    resolve_channels(useful_dims;
        color_default=get(resolved.defaults, "color", String[]),
        row_default=get(resolved.defaults, "row", String[]),
        column_default=get(resolved.defaults, "column", String[]),
        detail_default=resolved.detail_fields,
        off_default=get(resolved.defaults, "off", String[]),
        x_default=get(resolved.defaults, "x", String[]),
        y_default=get(resolved.defaults, "y", String[]),
        channels=resolved.channels,
        pinned=resolved.pinned,
        fixed=useful_fixed,
        extra_assigned=get(resolved, :extra_assigned, String[]))
end

"""
    _source_tables_from_spec(spec)

Return a `Vector` of all layer source tables in `spec`. Walks `VegaSpec` →
AoG drawable → layers and collects each layer's unwrapped `.data`. Skips
`nothing` and `Pregrouped` layers. Multi-layer specs (e.g. `dose_layer + spec`)
all contribute — uniqueness of a dim is taken across any layer that has it.
"""
# `drawable` must have the same layers, in the same order, as `spec`'s own
# drawable (the picker rebuilds layers one-for-one), so per-layer overrides stay
# attached to the layer they were authored on.
_wrap_with_config(spec::VegaSpec, drawable) =
    VegaSpec(drawable, spec.config, spec.layer_encodings, spec.layer_transforms, spec.layer_options)
_wrap_with_config(_, drawable) = drawable

_layer_iter(d::Layers) = d.layers
_layer_iter(d::Layer) = (d,)
_layer_iter(_) = ()

_drop_pregrouped(::Pregrouped) = nothing
_drop_pregrouped(t) = t

_source_tables_from_spec(::Nothing) = Any[]
_source_tables_from_spec(::Dict) = Any[]
function _source_tables_from_spec(spec)
    out = Any[]
    for layer in _layer_iter(_spec_drawable(spec))
        t = _drop_pregrouped(extract_data(layer))
        isnothing(t) || push!(out, t)
    end
    out
end
