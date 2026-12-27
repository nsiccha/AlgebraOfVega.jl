# --- A ribbon's point-interval view (`lineribbon(...; intervals=…)`) ---
#
# A ribbon over a handful of numeric x values (a dose ladder), coloured by group
# or not, is lowered a second time as the vertical `pointinterval` of the same
# rows: at each x one interval per colour group, dodged by colour (one interval,
# at the x itself, without a colour mapping). The x axis stays the
# ribbon's (a log scale included), each group's intervals sitting a small
# step from the true x (`_true_x_axis!`), including unevenly spaced values.
# Scales other than linear or log still use evenly spaced x slots instead
# (`_slot_x_axis!`).
# Both drawings go to the browser, where a "Ribbons | Intervals" control swaps
# them (`AoV.setRibbonView`, vendor/aov-runtime.js); the figure starts in the
# one `intervals=` picks from the overlap of the groups' outer bands.
#
# Both drawings are whole Vega-Lite specs from the same lowering, so every pass
# after it (positional scales, the picker's layer tags, `_embed_spec`'s sizing)
# must reach both. Until `_finish_ribbon_views!` decides, the interval lowering
# rides along as `_aov.ribbonView.pending` and `_each_ribbon_view!` applies a
# pass to both; finished, the spec is the starting view and carries the other
# as `_aov.ribbonView.alt`.

# The ribbon a figure's interval view is drawn from: the figure has exactly one
# ribbon layer, with no `detail`, and its x is numeric and has at most
# `_RIBBON_INTERVAL_MAX_X` distinct values. `color_field` is its colour mapping,
# `nothing` without one (one group). `cells` are the outer band of each (facet
# panel, colour group, x), which the overlap score reads; `slots` the x values
# in ascending order. A figure that misses one of these gets the condition it
# misses, as the Symbol `ribbon_view` reports.
function _ribbon_view_source(v; prepare_empty=false)
    layers = _spec_layers_or_nothing(_spec_drawable(v))
    isnothing(layers) && return :no_ribbon
    found = [(i, l, a) for (i, l) in enumerate(layers)
             for a in (extract_transformation(l, LineRibbonAnalysis),
                       extract_transformation(l, PrecomputedRibbonAnalysis))
             if !isnothing(a)]
    isempty(found) && return :no_ribbon
    length(found) == 1 || return :several_ribbons
    index, layer, a = only(found)
    isempty(a.detail_fields) || return :detail
    # A ribbon without data or a y does not lower at all.
    table = length(layer.positional) >= 2 ? extract_data(layer) : nothing
    isnothing(table) && return :no_ribbon
    x_field = _field_name(layer.positional[1])
    x_col = Tables.getcolumn(table, Symbol(x_field))
    _ribbon_x_type(x_col) == "quantitative" || return :not_numeric_x
    color_field = haskey(layer.named, :color) ? _field_name(layer.named[:color]) : nothing
    _, facet_fields = _extract_facet_info(layer)
    outer = _ribbon_outer_rows(a, layer, table, x_field, x_col, color_field, facet_fields; prepare_empty)
    outer isa Symbol && return outer
    rows, lo, hi, slots = outer
    cells = NamedTuple{(:panel, :color, :x, :lo, :hi),Tuple{Tuple,Any,Float64,Float64,Float64}}[]
    for row in rows
        x = get(row, x_field, nothing)
        _finite_number(x) || continue
        l, h = get(row, lo, nothing), get(row, hi, nothing)
        (_finite_number(l) && _finite_number(h)) || continue
        push!(cells, (; panel=Tuple(get(row, f, nothing) for f in facet_fields),
                        color=get(row, color_field, nothing), x=Float64(x),
                        lo=Float64(min(l, h)), hi=Float64(max(l, h))))
    end
    (; index, analysis=a, x_field, color_field, lo, hi, cells,
       facet_fields=Tuple(facet_fields), slots)
end

_finite_number(x) = x isa Real && !(x isa Bool) && isfinite(x)

# Count across panels, even where an outer band is missing. Keep the first
# original value for each Float64 position, in the order the axis draws them.
function _ribbon_slots(xs, x_col=xs)
    slots = Dict{Float64,Any}()
    for x in xs
        _finite_number(x) || continue
        get!(slots, Float64(x), x)
        length(slots) > _RIBBON_INTERVAL_MAX_X && return :too_many_x
    end
    isempty(slots) && return any(x -> !(isnothing(x) || ismissing(x) || (x isa Real && !(x isa Bool))), x_col) ?
        :not_numeric_x : :no_x_values
    Any[slots[k] for k in sort!(collect(keys(slots)))]
end

# With bands= the column already holds the summary x values. Reject a dense
# grid before copying its rows for the interval view. Raw draws instead use
# the x values in their grouped summary, as before.
function _ribbon_outer_rows(a::PrecomputedRibbonAnalysis, layer, table, x_field, x_col, color_field, facet_fields;
                            prepare_empty=false)
    slots = _ribbon_slots(x_col)
    # A browser can fill a typed bands= table directly. Keep the empty
    # slot list distinct from a populated table with no usable positions.
    T = Base.nonmissingtype(eltype(x_col))
    if prepare_empty && slots === :no_x_values && isempty(x_col) && T <: Real && T !== Bool && T !== Union{}
        slots = Any[]
    end
    slots isa Symbol && return slots
    table_to_rows(table), string(first(a.bands[1])), string(last(a.bands[1])), slots
end
function _ribbon_outer_rows(a::LineRibbonAnalysis, layer, table, x_field, x_col, color_field, facet_fields;
                            prepare_empty=false)
    p = maximum(a.probs)
    group_field = haskey(layer.named, :group) ? _field_name(layer.named[:group]) : "draw"
    rows = compute_ribbon_summary(table, x_field, _field_name(layer.positional[2]), group_field, [p];
        color_field, facet_fields)
    slots = _ribbon_slots((get(row, x_field, nothing) for row in rows), x_col)
    slots isa Symbol && return slots
    rows, _vl_prob_field("lo", p), _vl_prob_field("hi", p), slots
end

# The ribbon's interval view as a figure: the ribbon layer replaced by the
# vertical point-interval of the same rows (computed ones from the same draws,
# `bands=` ones from the same columns), its `group=` dropped. Of a `visual` on
# the ribbon, the intervals keep `inspectable=false` (a ribbon that lets the
# pointer through does so in both drawings) and, without a colour mapping, the
# fixed colour (a colour mapping wins over it anyway).
#
# Without a colour mapping the interval layers carry no `xOffset` from the
# lowering, which is how `_true_x_axis!` tells them from other layers on the
# ribbon's x (observations, dose `VLines`); they get `_RIBBON_UNDODGED`, an
# offset of nothing, through the drawable's per-layer encoding overrides, which
# reach exactly the units that layer lowers to.
const _RIBBON_UNDODGED = Dict{String,Any}("xOffset" => Dict{String,Any}("value" => 0))
function _ribbon_intervals_spec(v, src)
    layers = collect(_spec_layers_or_nothing(_spec_drawable(v)))
    l = layers[src.index]
    named = Dict(k => s for (k, s) in pairs(l.named) if k !== :group)
    # This alternate view deliberately dodges by colour, including when the
    # groups were sampled at different x values. Request that explicitly:
    # standalone pointinterval only auto-dodges colours sharing a position.
    isnothing(src.color_field) || get!(named, :dodge_x, l.named[:color])
    m = AlgebraOfVega.mapping(l.positional...; named...)
    intervals = Layer(_interval_view_analysis(src.analysis), l.data, m.positional, m.named)
    vis = extract_visual(l)
    kept = isnothing(vis) ? Symbol[] : [k for k in (:color, :inspectable) if haskey(vis.attributes, k) &&
                                        (k === :inspectable ? vis.attributes[k] === false : isnothing(src.color_field))]
    layers[src.index] = isempty(kept) ? intervals :
        intervals * AlgebraOfVega.visual(; (k => vis.attributes[k] for k in kept)...)
    drawable = length(layers) == 1 ? only(layers) : reduce(+, layers)
    isnothing(src.color_field) || return _wrap_with_config(v, drawable)
    encs = _layer_encodings(v)
    encs[src.index] = _merge_vl_objects(encs[src.index], _RIBBON_UNDODGED)
    VegaSpec(drawable, _summand_config(v), encs, _spec_layer_transforms(v), _spec_layer_options(v))
end

_interval_view_analysis(a::LineRibbonAnalysis) = PointIntervalAnalysis(a.probs, :median, a.detail_fields, :vertical, IntervalLook())
_interval_view_analysis(a::PrecomputedRibbonAnalysis) = PrecomputedIntervalAnalysis(a.bands, a.detail_fields, :vertical, a.probs, a.point, IntervalLook())

# `_lower_vegaspec(v)` with, for a figure that has a ribbon interval view, the
# interval lowering pending in `_aov.ribbonView` (see the top of this file).
function _vegaspec_views(v::VegaSpec; interactive::Bool=true)
    vl = _lower_vegaspec(v; interactive)
    src = _ribbon_view_source(v; prepare_empty=true)
    src isa Symbol && return vl
    alt = _lower_vegaspec(_ribbon_intervals_spec(v, src); interactive)
    get!(Dict{String,Any}, vl, "_aov")["ribbonView"] = Dict{String,Any}("pending" => alt, "source" => src)
    vl
end
_vegaspec_views(v::Union{Layer,Layers}; interactive::Bool=true) =
    _vegaspec_views(vlspec(v); interactive)

_ribbon_view_meta(vl::Dict) = let aov = _as_dict(get(vl, "_aov", nothing))
    isnothing(aov) ? nothing : _as_dict(get(aov, "ribbonView", nothing))
end
_ribbon_view_meta(_) = nothing

# `vl` without its other drawing and the control's metadata, for output that
# shows one drawing (`vsave` writes the starting view). Shares the rest with `vl`.
function _without_ribbon_view(vl::Dict)
    isnothing(_ribbon_view_meta(vl)) && return vl
    aov = copy(vl["_aov"])
    delete!(aov, "ribbonView")
    out = copy(vl)
    isempty(aov) ? delete!(out, "_aov") : (out["_aov"] = aov)
    out
end
_without_ribbon_view(x) = x

# Apply the pass `f(spec)` to `vl` and to the other drawing it carries.
function _each_ribbon_view!(f, vl::Dict)
    f(vl)
    rv = _ribbon_view_meta(vl)
    isnothing(rv) && return vl
    for key in ("pending", "alt")
        other = _as_dict(get(rv, key, nothing))
        isnothing(other) || f(other)
    end
    vl
end

# Decide a pending interval view and return the spec to use: the starting view,
# carrying the other as `_aov.ribbonView.alt`, with the start, the overlap score
# and the `:auto` threshold for the runtime's control. On slots, the view is
# dropped when another layer's x values miss them (an interval view cannot place
# it); the ribbon spec is then returned without any `ribbonView`.
function _finish_ribbon_views!(vl::Dict)
    rv = _ribbon_view_meta(vl)
    (isnothing(rv) || !haskey(rv, "pending")) && return vl
    alt, src = rv["pending"], rv["source"]
    aov = vl["_aov"]
    delete!(aov, "ribbonView")
    isempty(aov) && delete!(vl, "_aov")
    uncoloured = isnothing(src.color_field)
    uncoloured && _one_colour_intervals!(alt, src)
    y, panels = _ribbon_y_scale(vl, src), _panel_y_scales(vl, src)
    live = src.analysis isa PrecomputedRibbonAnalysis ? _live_ribbon_recipe(vl, alt, src, y, panels) : nothing
    if !_true_x_axis!(alt, vl, src)
        _slot_x_axis!(alt, src) || return vl
        uncoloured && _slot_undodged!(alt, src)
    end
    (; score, pairs) = _ribbon_overlap(src, y, panels)
    iv = src.analysis.intervals
    start = iv.start === :auto ? (score > iv.threshold ? "intervals" : "ribbons") : string(iv.start)
    isempty(src.slots) && (start = "ribbons")
    # `pairs => false`: no two colour groups share an x in a facet panel (one
    # group, as without a colour mapping), so the score compared nothing and
    # the switch's tooltip leaves it out.
    meta(view) = Dict{String,Any}("view" => view, "start" => start, "score" => round(score; digits=3),
        "threshold" => iv.start === :auto ? iv.threshold : nothing, (pairs ? () : ("pairs" => false,))...)
    shown, other = start == "ribbons" ? (vl, alt) : (alt, vl)
    get!(Dict{String,Any}, other, "_aov")["ribbonView"] = meta(start == "ribbons" ? "intervals" : "ribbons")
    shown_meta = meta(start)
    isnothing(live) || (shown_meta["live"] = live)
    shown_meta["alt"] = other
    get!(Dict{String,Any}, shown, "_aov")["ribbonView"] = shown_meta
    shown
end

# Only the summary's field names, scale settings and drawing policy travel
# with the alternate spec. The browser reads the addressed table of the
# finished drawing and derives the cells and slots from each batch of rows.
function _live_ribbon_recipe(vl, alt, src, y, panels)
    scale = _ribbon_x_scale(vl, src)
    kind = _ribbon_dodge_kind(scale)
    live = Dict{String,Any}(
        "empty" => isempty(src.slots), "start" => string(src.analysis.intervals.start),
        "maxX" => _RIBBON_INTERVAL_MAX_X, "span" => _RIBBON_DODGE_SPAN,
        "x" => src.x_field, "color" => src.color_field, "lo" => src.lo, "hi" => src.hi,
        "facets" => src.facet_fields, "y" => y,
        "panels" => [(; key, y=sy) for (key, sy) in panels])
    if !isnothing(kind)
        live["scale"] = _dodged_x_scale(scale, alt, src, kind, 0.0)
        live["as"] = _RIBBON_DODGE_FIELD
        live["title"] = _interval_x_title(alt, src)
    end
    _each_encoded(alt) do d, _
        enc = d["encoding"]
        (_is_interval_x(get(enc, "x", nothing), src) && haskey(enc, "xOffset")) || return
        axis = something(_as_dict(get(enc["x"], "axis", nothing)), Dict{String,Any}())
        live["slotAxis"] = copy(axis)
        _x_label_angle_configured(alt) || get!(live["slotAxis"], "labelAngle", 0)
        if kind === :log && !haskey(axis, "values") && !haskey(axis, "tickCount") && get(scale, "clamp", false) !== true
            live["ticks"] = _LOG_TICKS_125
            xs = src.slots
            live["wide"] = !isempty(xs) && first(xs) > 0 && log10(last(xs)) - log10(first(xs)) > 2
        end
        isnothing(src.color_field) && return
        live["offset"] = enc["xOffset"]
        c = _as_dict(get(enc, "color", nothing))
        !isnothing(c) && haskey(c, "sort") && (live["sort"] = c["sort"])
    end
    live
end

# The interval layers of a ribbon without a colour mapping, in the ribbon's one
# colour. The lowering's fallback colours ungrouped intervals by their x, one
# colour per x: dropped. Without a fixed colour the ribbon's areas and line take
# the default mark colour (`config.mark.color`), but Vega-Lite draws a rule
# black (its `config.rule`), so the rules carry the style `_AOV_MARK_COLOR`,
# whose colour is the spec's mark colour; the runtime's host theme moves it with
# the mark colour on a dark page (`hostThemeConfig`, vendor/aov-runtime.js).
const _AOV_MARK_COLOR = "aov-mark-color"
const _VL_MARK_COLOR = "#4c78a8"  # Vega-Lite's default `config.mark.color`
function _one_colour_intervals!(alt::Dict, src)
    _each_encoded(alt) do d, _
        enc = d["encoding"]
        (_is_interval_x(get(enc, "x", nothing), src) && haskey(enc, "xOffset")) || return
        c = _as_dict(get(enc, "color", nothing))
        !isnothing(c) && get(c, "field", nothing) == _vl_field(src.x_field) && delete!(enc, "color")
        m = _as_dict(get(d, "mark", nothing))
        (isnothing(m) || get(m, "type", nothing) != "rule" || haskey(m, "color") ||
            (haskey(m, "style") && _AOV_INK in _style_list(m["style"]))) && return
        d["mark"] = _mark_with_style(m, _AOV_MARK_COLOR)
    end
    _apply_mark_color_default!(alt)
    alt
end

# On slots, the interval layers of a ribbon without a colour mapping trade the
# `_RIBBON_UNDODGED` mark `_ribbon_intervals_spec` gave them (an `xOffset` value
# moves a mark to its band's start on a nominal axis) for the layer tag
# `_undodged`, from which the picker dodges them by a colour a reader adds
# (`_remappedSpec`, vendor/aov-runtime.js).
function _slot_undodged!(alt::Dict, src)
    _each_encoded(alt) do d, _
        enc = d["encoding"]
        get(enc, "xOffset", nothing) == _RIBBON_UNDODGED["xOffset"] || return
        delete!(enc, "xOffset")
        d["_undodged"] = true
    end
    alt
end

# Visit every spec of a Vega-Lite tree that has an encoding, with the chain of
# specs from the root down to it (data and transforms are inherited along it).
function _each_encoded(f, d::Dict, chain=Any[])
    chain = Any[chain..., d]
    haskey(d, "encoding") && f(d, chain)
    foreach(v -> _each_encoded(f, v, chain), _child_views(d))
end

# The rows a spec in `chain` draws: the nearest inline data, narrowed to its
# layer's own rows by the `__src` filters `layers_to_vl` gives each layer of a
# merged dataset, without facet pad rows (`__aov_pad`). `nothing` when the rows
# are not inline.
function _chain_rows(chain)
    rows = nothing
    for d in Iterators.reverse(chain)
        dat = _as_dict(get(d, "data", nothing))
        isnothing(dat) && continue
        vals = get(dat, "values", nothing)
        vals isa AbstractVector || return nothing
        rows = vals
        break
    end
    isnothing(rows) && return nothing
    tags = String[]
    for d in chain
        ts = get(d, "transform", nothing)
        ts isa AbstractVector || continue
        for t in ts
            td = _as_dict(t)
            ft = isnothing(td) ? nothing : _as_str(get(td, "filter", nothing))
            m = isnothing(ft) ? nothing : match(r"^datum\.__src === '([^']*)'$", ft)
            isnothing(m) || push!(tags, m[1])
        end
    end
    [r for r in rows if r isa AbstractDict && get(r, _AOV_PAD_FIELD, false) !== true &&
                        all(t -> get(r, "__src", nothing) == t, tags)]
end

# Whether every x (and x2) of the spec `d` lands on a slot: a field whose rows'
# values are all slots (or missing), or no field at all (a pixel value).
function _x_on_slots(d, chain, slotset)
    enc = d["encoding"]
    for ch in ("x", "x2")
        haskey(enc, ch) || continue
        e = _as_dict(enc[ch])
        (isnothing(e) || haskey(e, "datum")) && return false
        f = _as_str(get(e, "field", nothing))
        isnothing(f) && continue
        any(k -> haskey(e, k), ("aggregate", "bin", "timeUnit")) && return false
        rows = _chain_rows(chain)
        isnothing(rows) && return false
        for r in rows
            x = _vl_field_value(r, f)
            (isnothing(x) || ismissing(x)) && continue
            (_finite_number(x) && Float64(x) in slotset) || return false
        end
    end
    true
end

# The dodge of the interval view on the ribbon's own x axis. Vega-Lite drops an
# `xOffset` on a continuous x, so each interval layer draws `__aov_x`, a
# `calculate` of the true x moved by its colour group's step: added on a linear
# axis, multiplied in (as `exp` of a log step) on a log one. The groups together
# span `_RIBBON_DODGE_SPAN` of the smallest gap between adjacent x values on the
# axis, so neighbouring x values' groups never meet. The recipe rides along as
# `_aov.dodgeX`, from which the runtime rebuilds the expression when the
# picker moves the colour (`_dodgeXExpr`, vendor/aov-runtime.js — the same
# formula as `_ribbon_dodge_expr`).
const _RIBBON_DODGE_FIELD = "__aov_x"
const _RIBBON_DODGE_SPAN = 0.7

# The interval view on the ribbon's x axis: the interval layers' x (the ones the
# lowering dodges with `xOffset`, or marks `_RIBBON_UNDODGED` without a colour
# mapping) becomes the dodged `__aov_x`, and every other
# x on the ribbon's x field (observations, dose `VLines`, which the lowering made
# nominal to share the category axis) keeps its field; all of them quantitative
# on the ribbon's x scale with room for the dodge (`_dodged_x_scale`), with its
# x title. Returns false, changing nothing, when the
# ribbon's x scale is neither linear nor log, or has no usable gap. Close x
# values shrink the dodge; they must not turn a numeric axis into categories.
# Without a colour mapping there is one group and nothing to dodge: the
# intervals sit at the true x (`__aov_x` is the x itself), and the recipe has no
# `by`, so the picker dodges them when a reader moves a field onto Colour.
function _true_x_axis!(alt::Dict, vl::Dict, src)
    scale = _ribbon_x_scale(vl, src)
    kind = _ribbon_dodge_kind(scale)
    isnothing(kind) && return false
    # A deferred drawing gets the same quantitative axis and observed-x
    # detail as a populated one. No group can move until its rows arrive.
    gap = isempty(src.slots) ? 0.0 : _ribbon_dodge_gap(src.slots, kind)
    isnothing(gap) && return false
    color = Ref{Any}(nothing)
    marked = Ref(false)
    _each_encoded(alt) do d, _
        (_is_interval_x(get(d["encoding"], "x", nothing), src) && haskey(d["encoding"], "xOffset")) || return
        marked[] = true
        isnothing(color[]) || return
        c = _as_dict(get(d["encoding"], "color", nothing))
        isnothing(c) || (color[] = c)
    end
    coloured = !isnothing(src.color_field)
    (marked[] && !(coloured && isnothing(color[]))) || return false
    by = coloured ? _vl_field_name(color[]["field"]) : nothing
    domain = coloured ? _ribbon_dodge_domain(Any[c.color for c in src.cells], _encoded_sort(color[])) : Any[]
    span = _RIBBON_DODGE_SPAN * gap
    expr = _ribbon_dodge_expr(src.x_field, by, domain, span, kind)
    xscale = _dodged_x_scale(scale, alt, src, kind, span)
    title = _interval_x_title(alt, src)
    _each_encoded(alt) do d, _
        enc = d["encoding"]
        e = _as_dict(get(enc, "x", nothing))
        _is_interval_x(e, src) || return
        dodged = haskey(enc, "xOffset")
        delete!(enc, "xOffset")
        x = Dict{String,Any}("field" => dodged ? _RIBBON_DODGE_FIELD : e["field"],
            "type" => "quantitative", "title" => dodged ? nothing : title)
        ax = _as_dict(get(e, "axis", nothing))
        isnothing(ax) || (x["axis"] = Dict{String,Any}(ax))
        x["scale"] = deepcopy(xscale)
        enc["x"] = x
        dodged || return
        # Vega-Lite describes the first field with each title. Title the axis,
        # leave the display coordinate unnamed and carry the observed x as
        # detail, even with no tooltip. Authored descriptions still win.
        axis = get!(Dict{String,Any}, x, "axis")
        get!(axis, "title", title)
        _merge_detail!(enc, Dict{String,Any}("field" => e["field"], "type" => "nominal",
            "title" => title == "" ? src.x_field : title))
        ts = get(d, "transform", nothing)
        d["transform"] = Any[(ts isa AbstractVector ? ts : Any[])...,
            Dict{String,Any}("calculate" => expr, "as" => _RIBBON_DODGE_FIELD)]
    end
    # The lowering zooms only along a quantitative x; the x is one now.
    _add_x_scale_binding!(alt)
    get!(Dict{String,Any}, alt, "_aov")["dodgeX"] = Dict{String,Any}(
        "field" => src.x_field, "title" => title, "by" => by, "domain" => domain, "span" => span,
        "scale" => string(kind), "as" => _RIBBON_DODGE_FIELD)
    true
end

# The interval drawing's x scale: the ribbon's, with room for the dodge. The
# dodged positions widen the data domain, so the outermost groups sit on the
# plot's edges: `padding` keeps their glyphs inside (Vega-Lite widens a
# continuous domain by that many pixels), and a log axis is not made `nice`,
# which would round it out a whole power of ten past the ribbon's. An authored
# domain is widened by the most a dodge can move (half the span), so the
# groups at its ends fit for any number of colour groups (the picker can change
# it). Authored `padding` and `nice` stay as written.
function _dodged_x_scale(scale, alt::Dict, src, kind, span)
    s = isnothing(scale) ? Dict{String,Any}() : deepcopy(scale)
    get!(s, "padding", _interval_glyph_pad(alt, src))
    kind === :log && get!(s, "nice", false)
    dom = get(s, "domain", nothing)
    if dom isa Union{AbstractVector,Tuple} && length(dom) == 2 && all(_finite_number, dom) && dom[1] < dom[2]
        s["domain"] = kind === :log ? Any[dom[1] * exp(-span / 2), dom[2] * exp(span / 2)] :
            Any[dom[1] - span / 2, dom[2] + span / 2]
    end
    s
end

# Pixels an interval glyph reaches either side of its x, plus a small gap: half
# the widest rule, or the median point's radius (its size is an area) plus half
# its ring, over the layers the interval lowering dodges.
const _RIBBON_DODGE_PAD_GAP = 4
function _interval_glyph_pad(alt::Dict, src)
    reach = 0.0
    _each_encoded(alt) do d, _
        enc = d["encoding"]
        (_is_interval_x(get(enc, "x", nothing), src) && haskey(enc, "xOffset")) || return
        m = something(_as_dict(get(d, "mark", nothing)), Dict{String,Any}())
        sw = get(m, "strokeWidth", 1)
        sw = _finite_number(sw) ? Float64(sw) : 1.0
        size = get(m, "size", 30)  # Vega-Lite's default point size
        r = get(m, "type", nothing) == "point" ? sqrt((_finite_number(size) ? size : 30) / π) + sw / 2 : sw / 2
        reach = max(reach, r)
    end
    ceil(Int, reach) + _RIBBON_DODGE_PAD_GAP
end

# An x encoding on the interval lowering's nominal category axis: the ribbon's
# x field, nominal (the lowering makes every layer on that field share it).
_is_interval_x(e, src) = (e = _as_dict(e); !isnothing(e) &&
    get(e, "field", nothing) == _vl_field(src.x_field) && get(e, "type", nothing) == "nominal")

# The title the figure gives the x of the interval layers (the mapping's label, a
# scale's, `config(axis=(; xlabel))`, …); without one the ribbon's x shows its
# column's name, which the interval lowering leaves out on its category axis.
function _interval_x_title(alt::Dict, src)
    title = Ref{Any}(nothing)
    _each_encoded(alt) do d, _
        e = get(d["encoding"], "x", nothing)
        isnothing(title[]) && haskey(d["encoding"], "xOffset") && _is_interval_x(e, src) || return
        title[] = get(e, "title", nothing)
    end
    something(title[], src.x_field)
end

# The ribbon drawing's x scale (`scales(X=…)`, a raw `config(encoding=…)`, the
# no-zero default): the first `scale` on an x encoding of the ribbon's x field.
function _ribbon_x_scale(vl::Dict, src)
    found = Ref{Any}(nothing)
    _each_encoded(vl) do d, _
        isnothing(found[]) || return
        e = _as_dict(get(d["encoding"], "x", nothing))
        (isnothing(e) || get(e, "field", nothing) != _vl_field(src.x_field)) && return
        s = _as_dict(get(e, "scale", nothing))
        isnothing(s) || (found[] = s)
    end
    found[]
end

# `:linear` or `:log`, the scales the dodge can move along; `nothing` otherwise.
function _ribbon_dodge_kind(scale)
    t = isnothing(scale) ? nothing : get(scale, "type", nothing)
    (isnothing(t) || t == "linear") && return :linear
    t == "log" && return :log
    nothing
end

# The smallest gap between adjacent x values on the axis (natural-log units on
# a log axis), or `nothing` when there is no gap or log x is nonpositive.
# Even a very small gap is meaningful: using nominal slots instead would
# change distances and replace numeric ticks with every raw x value's label.
function _ribbon_dodge_gap(slots, kind)
    xs = Float64[Float64(s) for s in slots]
    length(xs) >= 2 || return nothing
    if kind === :log
        all(>(0), xs) || return nothing
        xs = log.(xs)
    end
    minimum(diff(xs))
end

# The colour groups in the colour scale's order: a sort array's values first,
# in its order, then the rest ascending (Vega-Lite's order for a nominal field).
# `"sort": null` (`presorted`, `_DataOrder`) keeps the order of the rows.
function _ribbon_dodge_domain(colors, sort)
    present = unique(c for c in colors if !(isnothing(c) || ismissing(c)))
    sort isa _DataOrder && return Any[present...]
    lead = sort isa AbstractVector ? [s for s in sort if s in present] : Any[]
    rest = [c for c in present if !(c in lead)]
    Any[lead..., (all(c -> c isa Real, rest) ? Base.sort(rest) : Base.sort(rest; by=string))...]
end

# The Vega expression for `__aov_x`; kept in step with `_dodgeXExpr` in
# vendor/aov-runtime.js. A row whose colour is not in `domain` stays at its x,
# and so does every row with fewer than two groups (`by === nothing` included).
function _ribbon_dodge_expr(field, by, domain, span, kind)
    f = "datum[" * _vl_json(string(field)) * "]"
    n = length(domain)
    n < 2 && return "isValid($f) ? $f : null"
    k = "indexof(" * _vl_json(domain) * ", datum[" * _vl_json(by) * "])"
    d = "($k < 0 ? 0 : ($k - $((n - 1) / 2)) * $(span / n))"
    "isValid($f) ? " * (kind === :log ? "$f * exp($d)" : "$f + $d") * " : null"
end

# Put every x of the interval view on the ribbon's slots: nominal, the slots as
# its domain in ascending order (a log or other continuous scale, from
# `scales(X=…)` or a raw `config(encoding=…)`, does not apply to slots), the
# ribbon's x title (`_interval_x_title`) and level labels. A
# zoom bound to the x scale is dropped: a nominal axis does not zoom. Returns
# false, changing nothing, when some x value is not a slot.
function _slot_x_axis!(alt::Dict, src)
    slotset = Set{Float64}(Float64(s) for s in src.slots)
    ok = Ref(true)
    _each_encoded(alt) do d, chain
        ok[] &= _x_on_slots(d, chain, slotset)
    end
    ok[] || return false
    title = _interval_x_title(alt, src)
    _each_encoded(alt) do d, _
        e = _as_dict(get(d["encoding"], "x", nothing))
        (isnothing(e) || isnothing(get(e, "field", nothing))) && return
        e["type"] = "nominal"
        e["scale"] = Dict{String,Any}("domain" => copy(src.slots))
        delete!(e, "sort")
        if e["field"] == _vl_field(src.x_field)
            # Vega-Lite turns a nominal x axis's labels upright; the slots are
            # short numbers, read like the ribbon's x labels. An angle the
            # figure gives its x axes (`config(axis=(; xticklabelrotation))`,
            # or `axisX`/`axis` in `config(config=…)`) reaches them instead.
            ax = get!(Dict{String,Any}, e, "axis")
            haskey(ax, "labelAngle") || _x_label_angle_configured(alt) || (ax["labelAngle"] = 0)
            e["title"] = title
        end
    end
    _drop_x_scale_binding!(alt)
    true
end

# Whether the figure's top-level config sets the label angle of its x axes.
function _x_label_angle_configured(spec::Dict)
    cfg = _as_dict(get(spec, "config", nothing))
    isnothing(cfg) && return false
    any(("axisX", "axis")) do k
        ax = _as_dict(get(cfg, k, nothing))
        !isnothing(ax) && haskey(ax, "labelAngle")
    end
end

# The selections of the view `d` that zoom its scales.
_scale_bindings(d::Dict) = [p for p in something(_as_vec(get(d, "params", nothing)), Any[])
    if p isa Dict && get(p, "bind", nothing) == "scales" &&
       get(something(_as_dict(get(p, "select", nothing)), Dict()), "encodings", nothing) isa AbstractVector]

function _add_x_scale_binding!(spec::Dict)
    _each_view(spec) do d
        for p in _scale_bindings(d)
            encs = p["select"]["encodings"]
            "x" in encs || (p["select"]["encodings"] = Any["x", encs...])
        end
    end
    spec
end

function _drop_x_scale_binding!(spec::Dict)
    _each_view(spec) do d
        bound = _scale_bindings(d)
        isempty(bound) && return
        foreach(p -> p["select"]["encodings"] = filter(!=("x"), p["select"]["encodings"]), bound)
        filter!(p -> !any(b -> b === p && isempty(b["select"]["encodings"]), bound), d["params"])
        isempty(d["params"]) && delete!(d, "params")
    end
    spec
end

# How far the colour groups' outer bands overlap, as a share of the y range: in
# each facet panel, for each pair of groups, the mean over their shared x of the
# overlap of their outer bands; the largest over panels and pairs. The y range
# is the axis domain when the spec fixes one, else the bands' extent (each
# panel's own under independent y scales); a log y axis is measured in log10.
# A panel with a Y scale of its own (per-panel Y scales) is measured on it: its
# type and its fixed domain. A clamped fixed domain draws every value beyond it
# at its edge, so the bands are measured as drawn, cut to the domain.
# `pairs`: whether some pair of groups shared an x in a panel; without one (one
# group, as without a colour mapping) the score is 0.0 and compared nothing.
function _ribbon_overlap(src, y, panels)
    scale_of(panel) = get(panels, panel, y)
    tr(v, panel) = scale_of(panel).log ? (v > 0 ? log10(v) : NaN) : v
    function cut(v, panel)
        s = scale_of(panel)
        (s.clamp && !isnothing(s.domain)) || return v
        clamp(v, minimum(s.domain), maximum(s.domain))
    end
    cells = [(; c.panel, c.color, c.x, lo=tr(cut(c.lo, c.panel), c.panel), hi=tr(cut(c.hi, c.panel), c.panel))
             for c in src.cells]
    filter!(c -> isfinite(c.lo) && isfinite(c.hi), cells)
    isempty(cells) && return (; score=0.0, pairs=false)
    extent(cs) = maximum(c -> c.hi, cs) - minimum(c -> c.lo, cs)
    fixed(panel) = (s = scale_of(panel); isnothing(s.domain) ? nothing : tr(s.domain[2], panel) - tr(s.domain[1], panel))
    shared = extent(cells)
    score = 0.0
    pairs = false
    for panel in unique(c.panel for c in cells)
        pcells = filter(c -> isequal(c.panel, panel), cells)
        range = something(fixed(panel), y.per_panel ? extent(pcells) : shared)
        (isfinite(range) && range > 0) || continue
        bands = Dict{Any,Dict{Float64,Tuple{Float64,Float64}}}()
        for c in pcells
            get!(Dict{Float64,Tuple{Float64,Float64}}, bands, c.color)[c.x] = (c.lo, c.hi)
        end
        groups = collect(values(bands))
        for i in eachindex(groups), j in (i+1):lastindex(groups)
            xs = intersect(keys(groups[i]), keys(groups[j]))
            isempty(xs) && continue
            pairs = true
            overlap = sum(xs) do x
                (lo1, hi1), (lo2, hi2) = groups[i][x], groups[j][x]
                max(0.0, min(hi1, hi2) - max(lo1, lo2)) / range
            end
            score = max(score, overlap / length(xs))
        end
    end
    (; score, pairs)
end

# The y scale each facet panel draws the ribbon on (`_ribbon_y_scale` of its
# own view), keyed as the ribbon's cells key their panel, for a figure lowered
# to one view per panel by per-panel Y scales: the panels' types and domains
# differ, so one figure-wide reading would measure the linear panels in log
# units and every panel against the first one's domain. A per-row-Y stack
# (`_per_row_y_vconcat!`) or per-wrap-Y concat (`_per_wrap_y_concat!`) names
# each panel's value (`_aovPanel`); a per-column-Y `hconcat`
# (`_per_column_y_hconcat!`) filters each child to its column value, and every
# panel of that column (one per row value) takes the child's scale. Empty for
# any other figure.
function _panel_y_scales(vl::Dict, src)
    out = Dict{Tuple,Any}()
    kids = _panel_kids(vl)
    if !isnothing(kids)
        for kid in kids
            panel = kid isa Dict ? _as_dict(get(kid, "_aovPanel", nothing)) : nothing
            (isnothing(panel) || length(panel) != 1) && continue
            out[(only(values(panel)),)] = _ribbon_y_scale(kid, src)
        end
        return out
    end
    children = get(vl, "hconcat", nothing)
    children isa AbstractVector || return out
    for child in children
        cd = _as_dict(child)
        facet = isnothing(cd) ? nothing : _as_dict(get(cd, "facet", nothing))
        coldef = isnothing(facet) ? nothing : _as_dict(get(facet, "column", nothing))
        field = isnothing(coldef) ? nothing : _vl_field_name(get(coldef, "field", nothing))
        field isa AbstractString || continue
        i = findfirst(==(field), src.facet_fields)
        isnothing(i) && continue
        ts = _as_vec(get(cd, "transform", nothing))
        filt = isnothing(ts) || isempty(ts) ? nothing : get(something(_as_dict(first(ts)), Dict()), "filter", nothing)
        filt isa AbstractString || continue
        scale = nothing
        for panel in unique(c.panel for c in src.cells)
            filt == "$(_vl_key_expr(field)) === $(_vl_filter_literal(panel[i]))" || continue
            scale = something(scale, _ribbon_y_scale(cd, src))
            out[panel] = scale
        end
    end
    out
end

# Whether each panel draws the ribbon on a log y axis (`_panel_y_scales`).
_stack_panel_logs(vl::Dict, src) = Dict{Tuple,Bool}(k => s.log for (k, s) in _panel_y_scales(vl, src))

# The y scale the ribbon's outer band is drawn on: a fixed two-value domain or
# `nothing`, whether it is a log scale, whether it clamps values to that
# domain, and whether each facet panel has its own.
function _ribbon_y_scale(vl::Dict, src)
    found = Ref{Any}(nothing)
    _each_encoded(vl) do d, chain
        isnothing(found[]) || return
        enc = d["encoding"]
        y, y2 = _as_dict(get(enc, "y", nothing)), _as_dict(get(enc, "y2", nothing))
        (isnothing(y) || isnothing(y2)) && return
        (get(y, "field", nothing) == _vl_field(src.lo) && get(y2, "field", nothing) == _vl_field(src.hi)) || return
        found[] = (y, chain)
    end
    isnothing(found[]) && return (; domain=nothing, log=false, clamp=false, per_panel=false)
    y, chain = found[]
    scale = something(_as_dict(get(y, "scale", nothing)), Dict{String,Any}())
    dom = get(scale, "domain", nothing)
    domain = dom isa Union{AbstractVector,Tuple} && length(dom) == 2 && all(_finite_number, dom) ?
        Float64[dom...] : nothing
    independent = haskey(vl, "hconcat") || haskey(vl, "vconcat") || haskey(vl, "concat") || any(chain) do d
        res = _as_dict(get(d, "resolve", nothing))
        sc = isnothing(res) ? nothing : _as_dict(get(res, "scale", nothing))
        !isnothing(sc) && get(sc, "y", nothing) == "independent"
    end
    (; domain, log=get(scale, "type", nothing) == "log", clamp=get(scale, "clamp", false) === true,
       per_panel=independent)
end

# --- Public API: ribbon_view ---

"""
    ribbon_view(spec; auto_remap=nothing) -> NamedTuple
    ribbon_view(spec, scales(...); auto_remap=nothing) -> NamedTuple

Whether a `lineribbon`/`ribbon` figure gets the "Ribbons | Intervals" switch,
and which drawing it starts in: the facts the switch's tooltip shows,
read from the figure `to_vegalite` lowers from the same arguments (pass the
picker's keywords as `auto_remap` for a figure drawn through the channel
picker). Returns `(; offered, why_not, start, score, threshold)`:

- `offered`: whether the figure carries the switch.
- `why_not`: `nothing` when it does; otherwise the condition the figure misses.
  `:no_ribbon` (no `lineribbon`/`ribbon` layer), `:several_ribbons` (more than
  one), `:detail` (a `detail=` split), `:not_numeric_x` (a date or text x),
  `:no_x_values` (no rows with an x value yet), `:too_many_x` (more than
  $(_RIBBON_INTERVAL_MAX_X) distinct x values across the figure) or
  `:x_off_slots` (the point-interval drawing puts the x values on evenly spaced
  slots, and another layer's x cannot sit on one: a value that is not one of the
  ribbon's x values, or a binned, aggregated or `datum` x).
- `start`: `:ribbons` or `:intervals`, the drawing the figure starts in.
- `score`: the overlap score the tooltip shows (to three decimals): how far the
  colour groups' outer bands overlap, as a share of the y range. It is measured
  whatever `intervals=` says, so a fixed start can be calibrated too. It is
  `0.0` when no two colour groups share an x in a panel, as for a ribbon without
  a `color=` mapping (one group), which therefore starts as ribbons under
  `:auto`; the tooltip then leaves the score out.
- `threshold`: the share `intervals=:auto` compared `score` against;
  `nothing` when `intervals=true`/`false` fixes the start.

`start`, `score` and `threshold` are `nothing` when the switch is not offered.
An empty numeric `bands=` table reports `:no_x_values` at export. In the
browser, filling it can enable the switch. Row updates recalculate spacing
and overlap and apply the starting rule until the reader chooses a drawing.
While there are no usable x values or more than $(_RIBBON_INTERVAL_MAX_X),
only ribbons are available. The reader's choice resumes when the switch returns.
"""
ribbon_view(spec::Union{Layer,Layers,VegaSpec};
            auto_remap::Union{Nothing,NamedTuple}=nothing) =
    _ribbon_view_facts(to_vegalite(spec; auto_remap), spec, auto_remap)
ribbon_view(spec::Union{Layer,Layers,VegaSpec}, sc::Scales;
            auto_remap::Union{Nothing,NamedTuple}=nothing) =
    _ribbon_view_facts(to_vegalite(spec, sc; auto_remap), spec, auto_remap)

# The facts of the finished spec `vl`. Without a switch, the reason comes from
# the figure the lowering drew (the picker's resolved figure under `auto_remap`):
# the condition it misses, or, when it has none, the one `_finish_ribbon_views!`
# checks last — another layer's x values miss the slots.
function _ribbon_view_facts(vl, spec, auto_remap)
    rv = _ribbon_view_meta(vl)
    if !isnothing(rv) && !get(get(rv, "live", Dict()), "empty", false)
        threshold = rv["threshold"]
        return (; offered=true, why_not=nothing, start=Symbol(rv["start"]), score=Float64(rv["score"]),
                  threshold=isnothing(threshold) ? nothing : Float64(threshold))
    end
    drawn = isnothing(auto_remap) ? spec : _auto_remap_lowering(spec; finish=false, auto_remap...).new_spec
    src = _ribbon_view_source(drawn)
    (; offered=false, why_not=src isa Symbol ? src : :x_off_slots, start=nothing, score=nothing, threshold=nothing)
end
