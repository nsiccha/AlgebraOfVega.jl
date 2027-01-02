# --- Public API: to_vegalite ---

"""
    to_vegalite(spec; interactive=true, auto_remap=nothing) -> Dict{String,Any}

Convert an AoG `Layer`, `Layers`, or `VegaSpec` to a Vega-Lite JSON dictionary.
Handles all translation: mark types, encodings, statistical transforms, config merging,
and, by default, auto-interactivity. Set `interactive=false` to suppress only the
parameters generated automatically by AoV; explicit `config(params=...)` and
`config(select=...)` remain in the output.

For a plot rendered through the channel picker, pass the picker's keywords as
`auto_remap` — the same `(; dims, fixed, pinned, off, …)` given to
[`auto_remap_node`](@ref), `with_plot_caption(...; auto_remap=…)` or
[`update_spec`](@ref). The result is the Vega-Lite that picker embeds before the
reader changes anything (resolved channels, combined facet columns, broadcast
facet fields), without building the picker controls or a plot node — e.g. for a
JSON, markdown or static export of that figure. An already-lowered Vega-Lite
`Dict` cannot be remapped: it no longer carries the layer tables.
"""
function to_vegalite(layer::Layer; interactive::Bool=true,
                     auto_remap::Union{Nothing,NamedTuple}=nothing)
    to_vegalite(vlspec(layer); interactive, auto_remap)
end

function to_vegalite(layers::Layers; interactive::Bool=true,
                     auto_remap::Union{Nothing,NamedTuple}=nothing)
    to_vegalite(vlspec(layers); interactive, auto_remap)
end

# Lower the drawable before config and automatic interaction are applied. Bare
# drawables and configured specs share the same finalization path; adding params
# here would make generated selections look user-authored during config lowering.
#
# `layer_encodings`, `layer_transforms` and `layer_options` are the per-layer
# overrides summands carried into a `+` sum (`VegaSpec.layer_encodings`/
# `.layer_transforms`/`.layer_options`); each is applied to its own layer's units
# here, before the spec-level config, so a whole-spec `config(encoding=…)` still
# wins and a whole-spec `config(transform=…)` still runs first.
_base_vegalite(drawable) = to_vegalite(drawable; interactive=false)
# A Dict wrapped in a VegaSpec goes through the mutating final passes,
# including tooltip disambiguation. Keep the caller's spec intact.
_base_vegalite(drawable::Dict) = deepcopy(drawable)
_base_vegalite(drawable, layer_encodings::AbstractVector, layer_transforms::AbstractVector,
        layer_options::AbstractVector=Any[]) =
    isempty(layer_encodings) && isempty(layer_transforms) && isempty(layer_options) ? _base_vegalite(drawable) :
    throw(ArgumentError("AlgebraOfVega: per-layer overrides need a Layer/Layers drawable, got $(typeof(drawable))."))
function _base_vegalite(layer::Layer, layer_encodings::AbstractVector=Any[],
        layer_transforms::AbstractVector=Any[], layer_options::AbstractVector=Any[])
    spec = layer_to_vl(layer)
    # One layer: its units are the whole spec.
    _apply_layer_encodings!([[spec]], layer_encodings)
    _apply_layer_transforms!([[spec]], layer_transforms)
    _apply_layer_visuals!([[spec]], [layer])
    _apply_layer_options!([[spec]], layer_options)
    _apply_no_truncate_default!(spec)
    _apply_view_default!(spec)
    _apply_type_default!(spec)
    _apply_legend_default!(spec)
    _apply_ink_default!(spec)
    _densify_facet_sort!(spec)
    spec
end

function _base_vegalite(layers::Layers, layer_encodings::AbstractVector=Any[],
        layer_transforms::AbstractVector=Any[], layer_options::AbstractVector=Any[])
    spec = layers_to_vl(layers; layer_encodings, layer_transforms, layer_options)
    _apply_no_truncate_default!(spec)
    _apply_view_default!(spec)
    _apply_type_default!(spec)
    _apply_legend_default!(spec)
    _apply_ink_default!(spec)
    _densify_facet_sort!(spec)
    spec
end

# AoV default: don't auto-include zero on quantitative x/y axes (overrides VL's
# default `scale.zero=true`), as Makie/`sdraw` puts no zero into the limits of
# points, lines or bands. Users opt back in via
# `config(scales=scales(Y=(; zero=true)))` or `encoding=Dict("y"=>Dict("scale"=>Dict("zero"=>true)))`.
#
# Bars are the exception, as in Makie: `barplot` draws each bar from its
# `fillto`, 0 on any axis but a log one, and its limits take that base in. So
# the scale of a bar's value axis takes `zero=true` (with every encoding that
# shares it) when the bar has no base of its own there (`x2`/`y2`: `fillto`, a
# range, the log base). Vega-Lite brings 0 in only through a bar's stack, and it
# stacks no aggregated bar that lacks a stack-by field: `frequency()` and
# `expectation()` without a colour or dodged by it, and `histogram()`. Fitted to
# their tops, the smallest such bar had no length, and equal counts drew no bars
# at all, with no error (snag `drew-counts-with-18a45731`).
#
# It runs once, on the finished spec (`to_vegalite`'s last pass), because it
# depends on each scale's final type: Vega-Lite drops `zero` from a scale type
# that cannot take it and logs one console warning per encoding (`y-scale's
# "zero" is dropped as it does not work with log scale.`). Units that share a
# scale share its type, so a layer whose own `y` sets no type still gets no
# default when a sibling layer makes the shared `y` scale log (snag
# `log-scale-zero-w-7b997a94`). A `zero` the caller wrote is never touched; on a
# bar's scale it is also what the scale's other encodings take, so that
# Vega-Lite never merges two different values.
_apply_no_zero_default!(spec) = spec
function _apply_no_zero_default!(spec::Dict)
    bar_values = IdDict{Any,Bool}()
    _each_frame_unit(spec) do unit
        e = _bar_zero_value(unit)
        isnothing(e) || (bar_values[e] = true)
    end
    for ch in ("x", "y"), group in _shared_scale_groups(spec, ch)
        all(_scale_takes_zero, group) || continue
        zero = any(e -> haskey(bar_values, e), group) ? something(_authored_zero(group), true) : false
        for enc in group
            scale = get!(enc, "scale", Dict{String,Any}())
            scale isa Dict || continue
            haskey(scale, "zero") || (scale["zero"] = zero)
        end
    end
    spec
end

# The value encoding of a bar drawn from zero: the quantitative channel a bar
# mark's length runs along (Vega-Lite's orientation rule, `_vl_bar_orient`),
# aggregated or not, when the bar has no base of its own on that channel.
function _bar_zero_value(unit::AbstractDict)
    mark = get(unit, "mark", nothing)
    _mark_type(mark) == "bar" || return nothing
    enc = get(unit, "encoding", nothing)
    enc isa Dict || return nothing
    ch = _vl_bar_orient(mark, enc) == "horizontal" ? "x" : "y"
    e = get(enc, ch, nothing)
    _vl_measure(e) && !haskey(enc, ch * "2") ? e : nothing
end

# The first `zero` a caller wrote on one of a shared scale's encodings.
function _authored_zero(group)
    for e in group
        scale = get(e, "scale", nothing)
        scale isa Dict && haskey(scale, "zero") && return scale["zero"]
    end
    nothing
end

# The Vega-Lite scale types that take `zero` (vega-lite 5.23
# `scaleTypeSupportProperty`: the continuous types except log, time, utc,
# threshold and quantile). A quantitative x/y scale without a `type` is linear.
const _VL_ZERO_SCALE_TYPES = ("linear", "pow", "sqrt", "symlog", "quantize", "sequential", "identity")
_scale_takes_zero(enc::Dict) = _scale_type_takes_zero(get(enc, "scale", nothing))
_scale_type_takes_zero(scale::Dict) = (t = get(scale, "type", nothing); isnothing(t) || t in _VL_ZERO_SCALE_TYPES)
_scale_type_takes_zero(_) = true

# The quantitative `ch` encodings of a spec tree, grouped by the scale they
# share, following Vega-Lite's default resolution: layer and facet children
# share a scale unless `resolve.scale.<ch>` is "independent", while
# concatenated views each get their own unless it is "shared".
_shared_scale_groups(spec, ch) = [Dict[enc for (enc, _, _) in group] for group in _shared_scale_units(spec, ch)]

# Bars on a log value axis start at half the smallest positive value they draw,
# Makie's `barplot` default there (`smart_log_fillto`, Makie 0.24), so
# `vdraw`/`vsave` draw what `sdraw` draws. Vega-Lite would stack them from zero
# instead: the stack's start 0 enters the log domain and every bar's position
# becomes NaN, so the figure showed axes and no bars, without a warning (snag
# `aov-barplot-on-l-bfd0ef74`). Merely not stacking draws them from the axis
# edge, where the smallest bar has no length at all once the axis starts at its
# value (`nice=false`, or a minimum of exactly 1, 10, …).
#
# The base is computed in the dataflow, after the unit's own transforms (a
# merged dataset's `__src` filter, a frame filter, the caller's), so it follows
# `update_data`/`append_data`, rows fetched `by_url`, and each frame of a
# `config(frame=…)` figure; its scales stay fixed over all frames. Each facet
# panel has its own base, as AoG draws each panel with its own `barplot`: in a
# facet operator Vega-Lite adds the facet fields to the (explicit, empty)
# `groupby` — 5.23 fails to compile a facet child's `joinaggregate` without one
# — and a unit faceted through its own encoding names them itself.
#
# A bar whose value is zero, negative or missing is left out of the bar layer:
# it cannot stand on a log axis, Vega-Lite would put 0 into the axis domain and
# draw every mark at NaN, and Makie clamps it to the base, a bar of no length.
# It reaches only a bar drawn from a raw value field: an authored `x2`/`y2`
# (`fillto`, a range) or `stack` is kept, and an aggregated encoding
# (`frequency()`, an unfaceted `histogram()`) carries no value field a
# transform can read.
const _LOG_BAR_HALF = "__aov_fillto_half"
const _LOG_BAR_BASE = "__aov_fillto"

_apply_log_bar_base!(spec) = spec
function _apply_log_bar_base!(spec::Dict)
    log_encs = Dict[]
    for ch in ("x", "y"), group in _shared_scale_groups(spec, ch)
        any(e -> _vl_scale_type(e) == "log", group) && append!(log_encs, group)
    end
    isempty(log_encs) && return spec
    _each_frame_unit(spec) do unit
        ch = _bar_value_channel(unit)
        isnothing(ch) && return
        enc = unit["encoding"]
        any(e -> e === enc[ch], log_encs) || return
        v = _vl_field_expr(enc[ch]["field"])
        panels = Any[enc[f]["field"] for f in ("row", "column", "facet")
            if get(enc, f, nothing) isa Dict && haskey(enc[f], "field")]
        transforms = Any[something(_as_vec(get(unit, "transform", nothing)), Any[])...]
        push!(transforms,
            Dict{String,Any}("filter" => "isValid($v) && $v > 0"),
            Dict{String,Any}("calculate" => "$v / 2", "as" => _LOG_BAR_HALF),
            Dict{String,Any}("joinaggregate" => Any[Dict{String,Any}(
                "op" => "min", "field" => _LOG_BAR_HALF, "as" => _LOG_BAR_BASE)], "groupby" => panels))
        unit["transform"] = transforms
        enc[ch * "2"] = Dict{String,Any}("field" => _LOG_BAR_BASE)
    end
    spec
end

_vl_scale_type(enc::Dict) = (s = get(enc, "scale", nothing); s isa Dict ? get(s, "type", nothing) : nothing)

# Every raw positional field feeding one logarithmic scale must exclude
# nonpositive values, including fields in sibling layers that inherit its
# type. A zero from a line or text layer otherwise poisons the shared domain
# and hides positive marks in every layer. Keep the original source rows;
# filtering the drawing's dataflow also covers fetched and live rows.
_apply_log_domain_filters!(spec) = spec
function _apply_log_domain_filters!(spec::Dict)
    for ch in ("x", "y"), group in _shared_scale_units(spec, ch)
        any(((e, _, _),) -> _vl_scale_type(e) == "log", group) || continue
        for (e, unit, _) in group
            # Filtering an aggregate's input would change the statistic.
            (_vl_agg(e) || _vl_binned(e)) && continue
            enc = get(unit, "encoding", Dict{String,Any}())
            for fielddef in (e, get(enc, ch * "2", nothing))
                fielddef isa Dict && haskey(fielddef, "field") || continue
                field = fielddef["field"]
                value = _vl_field_expr(field)
                filter = Dict{String,Any}("filter" => "isValid($value) && $value > 0")
                transforms = get!(unit, "transform", Any[])
                filter in transforms || push!(transforms, filter)
            end
        end
    end
    spec
end

# The channel a bar mark's length runs along ("x" for a horizontal bar, "y" for
# a vertical one) when it holds a raw quantitative field and the bar has no base
# or stack of its own; else `nothing`. The orientation is Vega-Lite 5's own rule
# for bars (`orient` in compile/mark/init.ts): a binned or lone aggregated
# position decides it, then the one unbinned quantitative channel, then the
# authored `orient`, else vertical.
function _bar_value_channel(unit::AbstractDict)
    mark = get(unit, "mark", nothing)
    _mark_type(mark) == "bar" || return nothing
    enc = _as_dict(get(unit, "encoding", nothing))
    isnothing(enc) && return nothing
    ch = _vl_bar_orient(mark, enc) == "horizontal" ? "x" : "y"
    e = get(enc, ch, nothing)
    _vl_measure(e) && haskey(e, "field") || return nothing
    if _vl_agg(e) || haskey(e, "stack") || haskey(enc, ch * "2")
        return nothing
    end
    ch
end

_vl_agg(e) = e isa Dict && haskey(e, "aggregate")

function _vl_bar_orient(mark, enc::AbstractDict)
    x, y = get(enc, "x", nothing), get(enc, "y", nothing)
    x isa Dict && (_vl_binned(x) || (_vl_agg(y) && !_vl_agg(x))) && return "vertical"
    y isa Dict && (_vl_binned(y) || (_vl_agg(x) && !_vl_agg(y))) && return "horizontal"
    xm, ym = _vl_measure(x), _vl_measure(y)
    xm && !ym && return "horizontal"
    ym && !xm && return "vertical"
    specified = mark isa AbstractDict ? get(mark, "orient", nothing) : nothing
    specified isa AbstractString ? specified : "vertical"
end

# Vega-Lite's `isBinned` (pre-binned data) and `isBinning` (bins it computes).
_vl_binned(e) = e isa Dict && (b = get(e, "bin", nothing); b == "binned" || (b isa Dict && get(b, "binned", false) === true))
_vl_binning(e) = e isa Dict && (b = get(e, "bin", nothing); b === true || (b isa Dict && get(b, "binned", false) !== true))
# An unbinned quantitative channel (Vega-Lite's `isUnbinnedQuantitative`).
_vl_measure(e) = e isa Dict && get(e, "type", nothing) == "quantitative" && !_vl_binning(e) && !_vl_binned(e)

# AoV's neutral ink: marks AoV draws in a fixed text-like colour (dot-interval
# rules, `visual(...; color=:ink)`) carry `style: "aov-ink"` instead of a literal
# colour, and the top-level config defines that style as `#333`. The JS runtime's
# host theme redraws the style in the page's text colour, so the marks stay
# visible on a dark page; any other renderer gets `#333` exactly as before. A
# spec that sets its own `aov-ink` colour keeps it.
#
# `stroke=:ink` (or `strokecolor=:ink`) and `fill=:ink` paint one side of a mark,
# through styles of their own. Vega-Lite resolves a style's `color` itself but
# leaves its `stroke` and `fill` to Vega, below the colour Vega-Lite gives that
# side (a line's stroke, a filled mark's fill), so the style's colour is also
# written onto each mark that carries it (`_apply_ink_paint!`).
# LOCKSTEP: `hostThemeConfig` and `_hostInk` (vendor/aov-runtime.js).
const _AOV_INK = "aov-ink"
const _AOV_INK_COLOR = "#333"
# Each theme-ink style and the Vega-Lite mark property it sets.
const _AOV_INK_STYLES = (_AOV_INK => "color", "aov-ink-stroke" => "stroke", "aov-ink-fill" => "fill")
# The theme-ink style of each `visual(...)` paint attribute that takes `:ink`.
const _AOV_INK_ATTRS = Dict{Symbol,String}(
    :color => _AOV_INK, :strokecolor => "aov-ink-stroke", :stroke => "aov-ink-stroke",
    :fill => "aov-ink-fill")
const _AOV_BACKGROUND_STYLES = ("aov-background" => "color",
    "aov-background-stroke" => "stroke", "aov-background-fill" => "fill")
const _AOV_BACKGROUND_ATTRS = Dict{Symbol,String}(
    :color => "aov-background", :strokecolor => "aov-background-stroke",
    :stroke => "aov-background-stroke", :fill => "aov-background-fill")

# Semantic background paint is opaque: a translucent outline over a filled
# point would blend with the point, rather than match the drawing surface.
function _opaque_background(color, under=:white)
    c, b = _background_rgba(color), _background_rgba(under)
    a = Colors.alpha(c)
    _RGBf(a * Colors.red(c) + (1 - a) * Colors.red(b),
        a * Colors.green(c) + (1 - a) * Colors.green(b),
        a * Colors.blue(c) + (1 - a) * Colors.blue(b))
end
function _background_rgba(color::AbstractString)
    # Colors' CSS parser rounds functional colours to eight bits, including
    # alpha (.5 becomes 128/255). Preserve these numbers while compositing.
    m = match(r"^\s*rgba?\(([^()]*)\)\s*$"i, color)
    if !isnothing(m)
        parts = split(replace(m[1], ',' => ' ', '/' => ' '))
        if length(parts) in (3, 4)
            values = map(enumerate(parts)) do (i, s)
                percent = endswith(s, '%')
                v = tryparse(Float64, percent ? chop(s) : s)
                isnothing(v) ? nothing : clamp(v / (percent ? 100 : i <= 3 ? 255 : 1), 0, 1)
            end
            all(!isnothing, values) && return _RGBAf(values[1:3]..., length(values) == 4 ? values[4] : 1)
        end
    end
    parse(_RGBAf, color)
end
_background_rgba(color) = _RGBAf(_to_rgba(color))

function _apply_background_default!(spec::Dict)
    used = filter(p -> _uses_style(spec, first(p)), _AOV_BACKGROUND_STYLES)
    isempty(used) && return
    cfg = get!(spec, "config", Dict{String,Any}())
    bg = something(get(spec, "background", get(cfg, "background", "white")), "white")
    surface = _opaque_background(bg)
    view = get(cfg, "view", nothing)
    fill = view isa AbstractDict ? get(view, "fill", nothing) : nothing
    isnothing(fill) || (surface = _opaque_background(fill, surface))
    color = _color_to_css(surface)
    styles = get!(cfg, "style", Dict{String,Any}())
    defaults = get!(get!(spec, "_aov", Dict{String,Any}()), "paintDefaults", Dict{String,Any}())
    for (name, prop) in used
        style = get!(styles, name, Dict{String,Any}())
        haskey(style, prop) || (style[prop] = color)
        defaults[name] = color
    end
end
# The style of every mark a `visual(...; inspectable=false)` layer draws
# (`_apply_layer_passive!`). Vega-Lite has no mark property for Vega's
# `interactive`, so the runtime sets `interactive: false` on each compiled mark
# with this style. LOCKSTEP: `_passiveMarks` (vendor/aov-runtime.js) and
# `_PASSIVE_PATCH_JS` (src/to_html.jl).
const _AOV_PASSIVE = "aov-passive"
# The style of every mark a `config(data_export=false)` layer draws
# (`_apply_layer_options!`): context, such as a reference line, whose rows ⬇ CSV
# and "Show data" leave out. LOCKSTEP: `_isContextStyle` (vendor/aov-runtime.js).
const _AOV_CONTEXT = "aov-context"
_is_passive_mark(mark) = mark isa AbstractDict && _uses_style_name(get(mark, "style", nothing), _AOV_PASSIVE)
# AoV's automatic pan/zoom makes Vega-Lite clip every mark of its view to the
# frame, so the page drew less than the `vsave` file: text outside the frame
# was cut, and Vega reserved no room for it. The runtime's compiled-spec patch
# draws such a mark whole until the reader zooms or pans, and then cuts it at
# the frame only along the zoomed axes (snag `text-marks-above-6e3d5a0b`). A
# layer that authors `visual(...; clip=true)` keeps its clip: its marks carry
# this style, which the patch skips (`_keep_own_clips!`). LOCKSTEP:
# `_panZoomClip` (vendor/aov-runtime.js) and `_PAN_ZOOM_CLIP_JS` (src/to_html.jl).
const _AOV_OWN_CLIP = "aov-own-clip"
# The style of a heatmap's cells (`_heatmap_cells!`), which `_heatmap_seams!`
# strokes in their own colour. LOCKSTEP: `_withHighlight` (vendor/aov-runtime.js).
const _AOV_HEATMAP = "aov-heatmap"
# The style of a `geobox` layer's cells. A map's areas are what tells the
# zoom's clip patch which group is a map: a geoshape's are Vega `shape` marks,
# a geobox's are `rect` marks with this style. LOCKSTEP: `_panZoomClip`
# (vendor/aov-runtime.js) and `_PAN_ZOOM_CLIP_JS` (src/to_html.jl).
const _AOV_GEOBOX = "aov-geobox"
_keep_own_clips!(_) = nothing
_keep_own_clips!(v::AbstractVector) = foreach(_keep_own_clips!, v)
function _keep_own_clips!(d::AbstractDict)
    mark = get(d, "mark", nothing)
    mark isa AbstractDict && get(mark, "clip", nothing) === true &&
        (d["mark"] = _mark_with_style(mark, _AOV_OWN_CLIP))
    for k in ("layer", "spec")
        haskey(d, k) && _keep_own_clips!(d[k])
    end
end
_uses_style(x, name) = false
_uses_style(v::AbstractVector, name) = any(x -> _uses_style(x, name), v)
_uses_style(d::AbstractDict, name) = _uses_style_name(get(d, "style", nothing), name) ||
    any(((k, x),) -> k != "data" && k != "datasets" && _uses_style(x, name), d)
_uses_style_name(style, name) = style == name
_uses_style_name(styles::AbstractVector, name) = name in styles
_apply_ink_default!(_) = nothing
function _apply_ink_default!(spec::Dict)
    for (name, prop) in _AOV_INK_STYLES
        _uses_style(spec, name) && _ink_style_default!(spec, name, prop)
    end
    spec
end
# The colour of the marks styled `_AOV_MARK_COLOR` (src/ribbon_view.jl): the
# spec's default mark colour. A finishing pass, as it reads the caller's config.
_apply_mark_color_default!(_) = nothing
function _apply_mark_color_default!(spec::Dict)
    _uses_style(spec, _AOV_MARK_COLOR) || return
    cfg = get!(Dict{String,Any}, spec, "config")
    mark = _as_dict(get(cfg, "mark", nothing))
    color = isnothing(mark) ? _VL_MARK_COLOR : get(mark, "color", _VL_MARK_COLOR)
    get!(get!(Dict{String,Any}, get!(Dict{String,Any}, cfg, "style"), _AOV_MARK_COLOR), "color", color)
    return
end
function _ink_style_default!(spec::Dict, name, prop)
    cfg = get!(spec, "config", Dict{String,Any}())
    style = get!(get!(cfg, "style", Dict{String,Any}()), name, Dict{String,Any}())
    haskey(style, prop) || (style[prop] = _AOV_INK_COLOR)
    return
end

# The stroke and fill theme colours — the spec's config, which a caller's
# `config(config=…)` may have set — onto each mark (or composite-mark part) that
# carries their style and does not set that side itself, and the `aov-ink`
# colour onto a palette's ink entries (`_record_ink_palette!`). A finishing pass:
# it runs after the caller's config is merged.
_apply_ink_paint!(spec) = spec
function _apply_ink_paint!(spec::Dict)
    _apply_background_default!(spec)
    _apply_mark_color_default!(spec)
    cfg = get(spec, "config", nothing)
    styles = cfg isa AbstractDict ? get(cfg, "style", nothing) : nothing
    styles isa AbstractDict || return spec
    for (name, prop) in (_AOV_INK_STYLES..., _AOV_BACKGROUND_STYLES...)
        prop == "color" && continue
        style = get(styles, name, nothing)
        style isa AbstractDict && haskey(style, prop) && _set_style_paint!(spec, name, prop, style[prop])
    end
    _paint_ink_palette!(spec, styles)
    spec
end

# A caller who set the `aov-ink` colour (`config(config=Dict("style" => Dict("aov-ink" =>
# Dict("color" => c))))`) gets it on a palette's ink entries too, as on `color=:ink`
# marks; the runtime then leaves both alone, as it leaves every ink a spec set.
function _paint_ink_palette!(spec::Dict, styles::AbstractDict)
    pal = _as_dict(get(something(_as_dict(get(spec, "_aov", nothing)), Dict()), "inkPalette", nothing))
    ink_style = _as_dict(get(styles, _AOV_INK, nothing))
    (isnothing(pal) || isnothing(ink_style)) && return
    color = get(ink_style, "color", _AOV_INK_COLOR)
    color == _AOV_INK_COLOR && return
    old = pal["range"]
    new = copy(old)
    for i in pal["ink"]
        new[i + 1] = color
    end
    _foreach_colour_range(spec) do scale
        scale["range"] == old && (scale["range"] = copy(new))
    end
    pal["range"] = new
    return
end

# `f(scale)` for every colour, stroke or fill encoding's scale that has an explicit
# `range` array, in every view of `spec` (layers, facets, concatenations). Data,
# config and AoV's own metadata are not views.
_foreach_colour_range(f, x) = nothing
_foreach_colour_range(f, v::AbstractVector) = foreach(x -> _foreach_colour_range(f, x), v)
function _foreach_colour_range(f, d::AbstractDict)
    enc = _as_dict(get(d, "encoding", nothing))
    if !isnothing(enc)
        for ch in ("color", "stroke", "fill")
            col = _as_dict(get(enc, ch, nothing))
            scale = isnothing(col) ? nothing : _as_dict(get(col, "scale", nothing))
            !isnothing(scale) && get(scale, "range", nothing) isa AbstractVector && f(scale)
        end
    end
    for (k, x) in d
        k in ("data", "datasets", "config", "_aov", "encoding") || _foreach_colour_range(f, x)
    end
end
_set_style_paint!(x, name, prop, color) = nothing
_set_style_paint!(v::AbstractVector, name, prop, color) =
    foreach(x -> _set_style_paint!(x, name, prop, color), v)
function _set_style_paint!(d::AbstractDict, name, prop, color)
    _uses_style_name(get(d, "style", nothing), name) && !haskey(d, prop) && (d[prop] = color)
    for (k, x) in d
        k in ("data", "datasets", "config") || _set_style_paint!(x, name, prop, color)
    end
end

# AoV default: never silently truncate user-read guide text. Vega-Lite clips
# legend / axis / facet-header labels (`labelLimit`: 160 px legend, 180 px axis
# and header) and legend titles (`titleLimit`: 180 px — the only title in Vega
# with a default cap), rendering anything longer with a trailing "…". Makie /
# `sdraw` never truncate, and the ecosystem never-truncate rule (ui layer-root
# primer, section `fe7b91fb`) forbids silently ellipsising text a consumer
# passed in full. So default `labelLimit=0` on every guide and `titleLimit=0`
# on `legend` ("no limit", per Vega's text-mark `limit` semantic:
# https://vega.github.io/vega/docs/marks/text/), unless already present. Set on
# the TOP-LEVEL `config`, so it covers every guide in single / layered / faceted
# specs at once; a per-encoding `legend.{labelLimit,titleLimit}` /
# `axis.labelLimit` still wins, and `config(config=Dict("legend"=>Dict("titleLimit"=>180)))`
# opts a spec back into truncation (snag `continuous-colou-6ebf7c55`, design `14h801u`).
#
# An uncut label can be longer than Vega's default `maxExtent` of 200 px, the
# furthest an axis title may stand from its axis, and the title was then drawn
# through the label. So `axis.maxExtent` gets a value no label reaches. It is only
# an upper bound: Vega places the title at
# `max(minExtent, min(maxExtent, <extent of ticks and labels>))`, so a figure whose
# labels end within 200 px is drawn as before. An authored `maxExtent` wins, on
# `config.axis`, `config.axisX`/`axisY`/… or one encoding's `axis` (snag
# `axis-title-over-441df974`).
const _NO_TRUNCATE_GUIDES = ("legend", "axis", "header")
const _AXIS_MAX_EXTENT = 1_000_000
_apply_no_truncate_default!(_) = nothing
function _apply_no_truncate_default!(spec::Dict)
    cfg = get!(spec, "config", Dict{String,Any}())
    cfg isa Dict || return spec
    for g in _NO_TRUNCATE_GUIDES
        guide = get!(cfg, g, Dict{String,Any}())
        guide isa Dict || continue
        haskey(guide, "labelLimit") || (guide["labelLimit"] = 0)
        g == "legend" && (haskey(guide, "titleLimit") || (guide["titleLimit"] = 0))
        g == "axis" && (haskey(guide, "maxExtent") || (guide["maxExtent"] = _AXIS_MAX_EXTENT))
    end
    return spec
end

# AoV default: draw continuous colour-bar gradients at full colormap opacity.
# Vega-Lite's gradient encoder inherits opacity from the first layer's mark
# (`0.65` on translucent `Lines` beneath `Scatter`, or `0.7` even on a plain
# `Scatter`) unless `legend.gradientOpacity` or `config.legend.gradientOpacity`
# is set, washing out the colour bar so points no longer match it. Makie /
# AlgebraOfGraphics' `Colorbar` always renders the colormap at full opacity.
# Setting `config.legend.gradientOpacity=1` covers continuous `color`/`fill`/
# `stroke` gradients and discrete `quantize`/`quantile`/`threshold` gradient
# bands while letting authored `config(config=(; legend=(; gradientOpacity=…)))`
# and per-encoding `legend.gradientOpacity` overrides win. Categorical symbol
# legends stay on `_apply_legend_swatches!` (snag `continuous-colou-6ebf7c55`,
# design `14h801u`).
_apply_legend_default!(_) = nothing
function _apply_legend_default!(spec::Dict)
    cfg = get!(spec, "config", Dict{String,Any}())
    cfg isa Dict || return spec
    legend = get!(cfg, "legend", Dict{String,Any}())
    legend isa Dict || return spec
    haskey(legend, "gradientOpacity") || (legend["gradientOpacity"] = 1)
    return spec
end

# AoV default: a legend above or below the plot starts at the figure's left edge,
# where the y labels or a level y title start, under a caption's heading. Vega
# starts it at the plot's left edge, indented by the width of the y labels, which
# differs from chart to chart. Only its horizontal start moves: the figure keeps its
# size. A layout that sets its own `frame` or `anchor` stays (a centred legend is
# centred on the plot); `frame="group"` is Vega's default. The runtime does the same
# for other specs where such a legend is cut (`_legendFramePatch`,
# vendor/aov-runtime.js). It reads the finished config, the figure's own keys
# included. Snag `top-key-start-an-755ed1a1`.
_apply_legend_frame_default!(spec) = spec
function _apply_legend_frame_default!(spec::Dict)
    legend = _as_dict(get(something(_as_dict(get(spec, "config", nothing)), Dict()), "legend", nothing))
    isnothing(legend) && return spec
    authored = get(legend, "layout", nothing)
    layout = isnothing(authored) ? Dict{String,Any}() : _as_dict(authored)
    placed(d) = haskey(d, "frame") || haskey(d, "anchor")
    (isnothing(layout) || placed(layout)) && return spec
    layout = Dict{String,Any}(layout)
    for side in ("top", "bottom")
        own = something(_as_dict(get(layout, side, nothing)), Dict{String,Any}())
        placed(own) || (layout[side] = merge(Dict{String,Any}("frame" => "bounds"), own))
    end
    legend["layout"] = layout
    spec
end

# Keep AoV's 200 px continuous view dimensions when lowering with Vega-Lite 6,
# whose own default is 300 px. Authored config and explicit width/height win;
# categorical step sizing remains Vega-Lite's. Raw dictionary specs keep their
# compiler defaults because this runs only on AoV Layer/Layers lowering.
function _apply_view_default!(spec::Dict)
    cfg = get!(spec, "config", Dict{String,Any}())
    cfg isa Dict || return spec
    view = get!(cfg, "view", Dict{String,Any}())
    view isa Dict || return spec
    get!(view, "continuousWidth", 200)
    get!(view, "continuousHeight", 200)
    spec
end

# AoV default type: sizes nearer the page's text than Vega-Lite's 10–11 px,
# normal-weight axis titles (the axes recede behind the data), and a 4 px
# separation that keeps neighbouring axis labels from touching (`90100` on a
# log axis). Set on the top-level `config` before an authored
# `config(config=…)` merges, so every key stays overridable;
# `config(font_scale=…)` scales these sizes.
const _TYPE_DEFAULTS = (
    "axis" => ("labelFontSize" => 11, "titleFontSize" => 12, "titleFontWeight" => "normal", "labelSeparation" => 4),
    "legend" => ("labelFontSize" => 12, "titleFontSize" => 12),
    "header" => ("labelFontSize" => 12, "titleFontSize" => 12),
    "title" => ("fontSize" => 14,))
_type_default(guide, key) = last(only(p for p in last(only(g for g in _TYPE_DEFAULTS if first(g) == guide)) if first(p) == key))
_apply_type_default!(_) = nothing
function _apply_type_default!(spec::Dict)
    cfg = get!(spec, "config", Dict{String,Any}())
    cfg isa Dict || return spec
    for (g, props) in _TYPE_DEFAULTS
        guide = get!(cfg, g, Dict{String,Any}())
        guide isa Dict || continue
        for (k, v) in props
            haskey(guide, k) || (guide[k] = v)
        end
    end
    spec
end

# A log axis is labelled at 1, 2 and 5 times each power of ten when its data
# span at most two decades, else at the powers of ten. Vega labels every
# multiple (25, 30, 40, … 90, 100 on 25–400) and draws a grid line at each.
# Where fewer than three of those values lie on the axis (none on 2.1–4.9), it
# is labelled in even steps of 1, 2 or 5 times a power of ten, at least three.
# The span of a y axis is its scale's fixed domain when it has one
# (`scales(Y=(; domain))`, axis `limits`, or a panel's own domain), since that
# is what the axis shows; otherwise (and on x) the span of the rows the plot
# carries, over every encoding that shares the scale
# (its y2/x2 field too); an authored axis `values` or `tickCount`, or rows read
# from an address with no fixed domain, keep Vega's ticks. Keep the usual
# decades (-15 to 15) for zooming, streamed rows and data-only updates, and
# extend the sequence to cover the drawn axis. Vega draws the values inside
# the scale's domain.
#
# A scale that clamps is the exception. Vega keeps a listed value whose
# position lies on the axis, and a clamped scale puts every value outside its
# domain on the domain's edge, so all 31 values were drawn and the edges were
# labelled with the outermost ones ("1e-15" where a y axis cut at 1 starts;
# snag `clamped-per-pane-8f68fecd`). A clamped scale with a fixed domain (on x
# too) therefore lists only the values inside that domain, widened to whole
# powers of ten when the scale is `nice`. When the domain is computed in Vega,
# no list is safe here. The browser uses the actual domain for these axes and
# after zooming a fixed one (see _clampedLogTicksPatch in aov-runtime.js).
_apply_log_ticks!(spec) = spec
function _apply_log_ticks!(spec::Dict)
    # A ribbon's interval drawing places its marks at a computed, dodged x
    # (`_aov.dodgeX.as`); its rows hold the x it was computed from.
    aov = get(spec, "_aov", nothing)
    dodge = aov isa Dict ? get(aov, "dodgeX", nothing) : nothing
    source(f) = dodge isa Dict && f == get(dodge, "as", nothing) ? _vl_field(get(dodge, "field", f)) : f
    for ch in ("x", "y"), group in _shared_scale_units(spec, ch)
        any(((enc, _, _),) -> _is_log_scale(get(enc, "scale", nothing)), group) || continue
        any(((enc, _, _),) -> (a = get(enc, "axis", nothing); a isa Dict && (haskey(a, "values") || haskey(a, "tickCount"))), group) && continue
        fixed = _fixed_log_domain(group)
        clamped = any(group) do (enc, _, _)
            s = get(enc, "scale", nothing)
            s isa AbstractDict && get(s, "clamp", false) === true
        end
        # On y only: a ribbon's interval drawing widens an authored x domain by
        # its dodge, which could move one drawing's span across two decades.
        if ch == "y" && !isnothing(fixed)
            span = _drawn_log_span(group, fixed...)
            values = _log_tick_values(fixed..., span)
            clamped ? _set_clamped_log_ticks!(group, values, span) : _set_log_tick_values!(group, values)
            continue
        end
        any(((_, _, rows),) -> isnothing(rows), group) && continue
        if clamped && isnothing(fixed)
            _set_log_tick_values!(group, nothing; clamped=true)
            continue
        end
        lo, hi = Inf, -Inf
        for (enc, unit, rows) in group
            fields = [source(f) for f in (get(enc, "field", nothing), _field_of(get(get(unit, "encoding", Dict()), ch * "2", nothing))) if f isa AbstractString]
            for r in rows, f in fields
                v = _vl_field_value(r, f)
                v isa Real && isfinite(v) && v > 0 || continue
                lo = min(lo, v); hi = max(hi, v)
            end
        end
        if clamped
            cut = _drawn_log_span(group, fixed...)
            _set_clamped_log_ticks!(group, _log_tick_values((isfinite(lo) ? (lo, hi) : cut)..., cut), cut)
            continue
        end
        isfinite(lo) || continue
        _set_log_tick_values!(group, _log_tick_values(lo, hi, _drawn_log_span(group, lo, hi)))
    end
    spec
end

# Whether the axis `(lo, hi)` holds the value `v`, with a relative 1e-9 either
# way, so a domain end computed in floating point keeps its own value.
_on_log_axis(v, (lo, hi)) = lo * (1 - 1e-9) <= v <= hi * (1 + 1e-9)

# The values of `values` a clamped scale's domain holds, or none when fewer
# than two do.
function _set_clamped_log_ticks!(group, values, cut)
    inside = filter(v -> _on_log_axis(v, cut), values)
    _set_log_tick_values!(group, length(inside) >= 2 ? inside : nothing; clamped=true)
end

# The span a log scale group draws: its fixed domain, else its rows' span
# `(lo, hi)`. A `nice` scale rounds it out to whole powers of its base; it is
# nice when it says so, and by Vega-Lite's default when it has no domain.
function _drawn_log_span(group, lo, hi)
    fixed = _fixed_log_domain(group)
    setting(key) = for (enc, _, _) in group
        s = get(enc, "scale", nothing)
        s isa AbstractDict && !isnothing(get(s, key, nothing)) && return s[key]
    end
    nice = something(setting("nice"), isnothing(fixed))
    lo, hi = something(fixed, (lo, hi))
    nice === true || (nice isa Real && !(nice isa Bool) && nice > 0) || return (lo, hi)
    base = setting("base")
    base = base isa Real && base > 1 ? Float64(base) : 10.0
    # A power computed in floating point counts as the whole number it is.
    out(round_out, v) = (e = log(v) / log(base); base^(abs(e - round(e)) < 1e-9 ? round(e) : round_out(e)))
    (out(floor, lo), out(ceil, hi))
end

function _set_log_tick_values!(group, values; clamped=false)
    for (enc, _, _) in group
        haskey(enc, "field") || continue
        get(enc, "axis", Dict()) === nothing && continue
        axis = get!(enc, "axis", Dict{String,Any}())
        axis isa Dict || continue
        isnothing(values) || (axis["values"] = copy(values))
        if clamped
            # Vega-Lite carries the signal reference to both grid and label
            # axes. Mark only our own lists, never an author's values/count.
            # Without a browser patch, keep the full fixed list (no cap) or
            # ask Vega for ticks inside its computed log domain.
            axis["tickCount"] = Dict{String,Any}("signal" => isnothing(values) ? "5" : "null", "_aovLogTicks" => true)
        end
    end
end

# The `(lo, hi)` of a fixed two-number positive domain one encoding of a log
# scale group sets (they share one scale, so one domain), or `nothing`.
function _fixed_log_domain(group)
    for (enc, _, _) in group
        s = get(enc, "scale", nothing)
        d = s isa AbstractDict ? get(s, "domain", nothing) : nothing
        d isa Union{AbstractVector,Tuple} && length(d) == 2 || continue
        lo, hi = d
        (lo isa Real && hi isa Real && isfinite(lo) && isfinite(hi) && lo > 0 && hi > 0) || continue
        return (min(lo, hi), max(lo, hi))
    end
    nothing
end
# An axis that lists its tick `values` draws each of them. Vega halves a listed
# set until it fits the axis's tick count (twelve monthly values under a count
# of 7 leave six, every second one), and a count reaches an axis from `config`:
# the cap below, the runtime's for a container-sized plot, a sibling panel's in
# a `vconcat` stack, or an authored `config.axisX`. So a listing axis states the
# count of its own values, which Vega takes before any `config` count. That
# covers the log values above as well as authored ones; a `tickCount` written
# beside the values stays, and thins them as Vega does. A list that a signal
# computes (`values=(; signal="…")`) states its length as a signal, `null`
# (no count) while the signal holds no list. The runtime states the same count
# for a spec that was not lowered here (`_listedTicks`, vendor/aov-runtime.js).
_listed_tick_count(values::AbstractVector) = isempty(values) ? nothing : length(values)
function _listed_tick_count(values::Dict)
    expr = get(values, "signal", nothing)
    expr isa AbstractString || return nothing
    Dict{String,Any}("signal" => "isArray($expr) ? length($expr) : null")
end
_listed_tick_count(_) = nothing
_apply_listed_ticks!(spec) = spec
function _apply_listed_ticks!(node::Dict)
    enc = get(node, "encoding", nothing)
    if enc isa Dict
        for ch in ("x", "y")
            c = get(enc, ch, nothing)
            axis = c isa Dict ? get(c, "axis", nothing) : nothing
            axis isa Dict || continue
            count = haskey(axis, "tickCount") ? nothing : _listed_tick_count(get(axis, "values", nothing))
            isnothing(count) || (axis["tickCount"] = count)
        end
    end
    foreach(_apply_listed_ticks!, _child_views(node))
    node
end
# Vega-Lite asks for one axis tick per 40 px (ceil(size / 40)), so a plot
# 1,400 px wide gets 35 ticks and grid lines. Ask for 7 on x and 5 on y for an
# authored size (Vega rounds to a nice step: 0–100 gets 6), unless the spec sets a tick count (`config.axis`,
# `config.axisX`/`axisY`, set by `config(config=…)`). A binned axis keeps
# Vega-Lite's ticks at its bin edges, and an axis that lists its tick values
# keeps each of them (`_apply_listed_ticks!`).
# This count is the fallback of a renderer that runs none of AoV's patches.
# The runtime, a `vsave` file and a bare `to_html(spec)` page space the ticks
# by the drawn length instead, with the step rounded up (`_tickRulePatch`,
# vendor/aov-runtime.js; src/tick_rule.jl): they drop the counts written here,
# which `_aov.tickCap` records (config key => count), and keep an authored one.
const _TICK_CAP = (x=7, y=5)
_apply_tick_cap!(spec) = spec
function _apply_tick_cap!(spec::Dict)
    any(k -> haskey(spec, k), ("hconcat", "vconcat", "concat")) && return spec
    inner = get(spec, "spec", spec)
    inner isa Dict || return spec
    cfg = get!(spec, "config", Dict{String,Any}())
    cfg isa Dict || return spec
    ax = get(cfg, "axis", nothing)
    ax isa Dict && haskey(ax, "tickCount") && return spec
    layers = get(inner, "layer", nothing)
    units = layers isa AbstractVector ? layers : Any[inner]
    top = get(inner, "encoding", nothing)
    for (ch, key, size) in (("x", "axisX", get(inner, "width", nothing)), ("y", "axisY", get(inner, "height", nothing)))
        size isa Real || continue
        cap = getfield(_TICK_CAP, Symbol(ch))
        ceil(Int, size / 40) <= cap && continue
        binned = any(units) do u
            enc = u isa Dict ? get(u, "encoding", nothing) : nothing
            c = enc isa Dict && haskey(enc, ch) ? enc[ch] : (top isa Dict ? get(top, ch, nothing) : nothing)
            c isa Dict && get(c, "bin", nothing) ∉ (nothing, false)
        end
        binned && continue
        g = get!(cfg, key, Dict{String,Any}())
        if g isa Dict && !haskey(g, "tickCount")
            g["tickCount"] = cap
            aov = get!(spec, "_aov", Dict{String,Any}())
            aov isa Dict && (get!(aov, "tickCap", Dict{String,Any}())[key] = cap)
        end
    end
    spec
end
# A tooltip's date-time keeps its time of day. Vega-Lite writes a temporal
# tooltip with `config.timeFormat` (default `%b %d, %Y`), which drops it, so an
# hourly series read `Mar 15, 2026` at every point. A temporal tooltip field whose
# rows hold a time other than midnight gets that format plus ` %H:%M` (` %H:%M:%S`
# with seconds); a date-only field and an authored `format` are left alone.
_apply_tooltip_time!(spec) = spec
function _apply_tooltip_time!(spec::Dict)
    cfg = get(spec, "config", nothing)
    base = cfg isa Dict && get(cfg, "timeFormat", nothing) isa AbstractString ? cfg["timeFormat"] : "%b %d, %Y"
    _each_unit_rows(spec) do unit, rows
        enc = get(unit, "encoding", nothing)
        tt = enc isa Dict ? get(enc, "tooltip", nothing) : nothing
        (tt isa AbstractVector && rows isa AbstractVector) || return
        for e in tt
            e isa Dict && get(e, "type", nothing) == "temporal" && !haskey(e, "format") || continue
            f = get(e, "field", nothing)
            f isa AbstractString || continue
            res = _time_resolution(rows, f)
            res === :minutes && (e["format"] = base * " %H:%M")
            res === :seconds && (e["format"] = base * " %H:%M:%S")
        end
    end
    spec
end
# :seconds, :minutes or :date: the finest time of day the rows' `f` values hold.
function _time_resolution(rows, f)
    res = :date
    for r in rows
        v = _vl_field_value(r, f)
        h, m, s = if v isa Dates.DateTime
            Dates.hour(v), Dates.minute(v), Dates.second(v) + Dates.millisecond(v)
        elseif v isa AbstractString && (i = findfirst('T', v); !isnothing(i))
            p = split(v[nextind(v, i):end], r"[:.]")
            n(k) = length(p) >= k ? something(tryparse(Int, first(p[k], 2)), 0) : 0
            n(1), n(2), n(3) + (length(p) >= 4 ? something(tryparse(Int, p[4]), 0) : 0)
        else
            continue
        end
        s > 0 && return :seconds
        (h > 0 || m > 0) && (res = :minutes)
    end
    res
end
# Each unit (a node with a `mark`) of a spec tree with the rows it reads: its own
# inline `data.values`, else the nearest ancestor's (`nothing` for rows read
# from an address).
_each_unit_rows(f, node, rows=nothing) = nothing
function _each_unit_rows(f, node::Dict, rows=nothing)
    data = get(node, "data", nothing)
    data isa Dict && (rows = get(data, "values", nothing) isa AbstractVector ? data["values"] : nothing)
    haskey(node, "mark") && f(node, rows)
    foreach(v -> _each_unit_rows(f, v, rows), _child_views(node))
end
# `visual(...; label="Observed")`: as in AoG, each labelled layer gets a legend
# entry drawn in its own style, in an untitled legend after the mapped scales'
# legends, and layers sharing a label share one entry. Vega-Lite draws a legend's
# symbols from the mark of the layer that owns the legend, so the entry rides on
# one unit of the label's layers (`_label_rank`): a `datum` encoding of a channel
# whose scale gives back the mark's own value, so the drawing is unchanged. A
# filled mark (area, rect, bar) carries it on `opacity`, a square at the mark's
# opacity; any other on `strokeDash`, a stroke for a line or rule (its dash and
# width), the mark's own symbol for a point. Each label gets a legend of its own,
# the channel resolved independently on the layers above it, which also places
# these legends after the mapped scales' ones. In a faceted figure that would
# repeat the legend in every panel, so there each label gets a channel of its own
# (`_facet_label_groups`), whose shared legend Vega-Lite draws once. Above or below
# the plot these legends stand side by side, so their rows are made equally tall
# (`_even_label_entries!`). A text layer has no entry. A channel a
# mapping already uses (a `linestyle` or `opacity` mapping) is left to it, with a
# warning where no other can carry the entry. The units are tagged by
# `_apply_layer_labels!`; the runtime's readout names their series by the tag.
# `visual(...; legend=(; markersize=…))` restyles the entry's symbol, not the mark
# (`_legend_mark`). A scale draws its own channel over any legend key, so an entry
# whose dash or opacity is restyled rides on another channel (`_entry_channel`).
_apply_label_legends!(spec) = spec
function _apply_label_legends!(spec::Dict)
    labelled = Tuple{Dict,String,Vector{Dict},Bool}[]
    _collect_labelled!(labelled, spec, nothing, Dict[], false)
    isempty(labelled) && return spec
    # The channels a mapping scales, on the marks (`_each_unit_rows`) or at any level
    # (`_each_encoded`), where a constant's `datum` counts too: its scale would be shared.
    function scaled(each; constants=false)
        used = Set{String}()
        each(spec) do u, _
            enc = get(u, "encoding", nothing)
            enc isa Dict || return
            for ch in ("strokeDash", "opacity", "strokeWidth", "size", "shape", "stroke", "fill")
                e = get(enc, ch, nothing)
                e isa Dict && (haskey(e, "field") || constants && haskey(e, "datum") ||
                    haskey(e, "scale") && !haskey(u, "_aov_label")) && push!(used, ch)
            end
        end
        used
    end
    used, taken = scaled(_each_unit_rows), scaled(_each_encoded; constants=true)
    carriers = Dict{String,Tuple{Int,Dict,Vector{Dict},Bool}}()
    order = String[]
    # Of the layers sharing a label, one that restyles its symbol draws the entry.
    prefer(rank, u) = (isempty(_symbol_props(u)), rank)
    for (u, label, above, faceted) in labelled
        rank = _label_rank(_mark_type(get(u, "mark", nothing)))
        (isnothing(rank) || _hides_legend(u)) && continue
        label in order || push!(order, label)
        cur = get(carriers, label, nothing)
        (isnothing(cur) || prefer(rank, u) < prefer(cur[1], cur[2])) && (carriers[label] = (rank, u, above, faceted))
    end
    config = something(_as_dict(get(spec, "config", nothing)), Dict{String,Any}())
    entries = Tuple{Dict{String,Any},Any}[]
    for own in ("strokeDash", "opacity")
        group = [l => _entry_channel(carriers[l][2], own, used, config) for l in order
            if (carriers[l][1] == 2) == (own == "opacity") && !carriers[l][4]]
        blocked = [l for (l, ch) in group if ch in used]
        isempty(blocked) || @warn "AlgebraOfVega: `visual(...; label=…)` gives $(join(repr.(blocked), ", ")) no legend entry: a mapping already uses the `$own` channel the entry would use." _id=(:aov_label_channel, own) maxlog=1
        for (l, ch) in group
            ch in used && continue
            u = carriers[l][2]
            mark = _legend_mark(u)
            enc = _label_encoding(l, ch, mark, [l], [_label_value(u, ch)])
            get!(u, "encoding", Dict{String,Any}())[ch] = enc
            push!(entries, (enc["legend"], mark))
            for node in carriers[l][3]
                resolve = get!(node, "resolve", Dict{String,Any}())
                get!(resolve, "scale", Dict{String,Any}())[ch] = "independent"
                get!(resolve, "legend", Dict{String,Any}())[ch] = "independent"
            end
        end
    end
    units = Pair{String,Dict}[l => carriers[l][2] for l in order if carriers[l][4]]
    isempty(units) && return (_even_label_entries!(entries); spec)
    groups, left = _facet_label_groups(units, taken, config)
    for (ch, group) in groups
        # The entries of one legend look alike but for what the channel scales; a
        # dash needs the longest one's room.
        marks = [_legend_mark(u) for (_, u) in group]
        lead = marks[argmax([sum(something(_stroke_dash(_mark_dict(m)), 0)) for m in marks])]
        values = [_label_value(u, ch) for (_, u) in group]
        for (l, u) in group
            enc = _label_encoding(l, ch, lead, first.(group), values)
            own = get!(u, "encoding", Dict{String,Any}())
            # A sparse grid's padding rows are hidden by a condition (`_suppress_pad_marks!`),
            # which also makes Vega-Lite forget the mark's opacity on the symbol.
            old = _as_dict(get(own, ch, nothing))
            isnothing(old) || !haskey(old, "condition") || (enc["condition"] = old["condition"])
            ch != "opacity" && haskey(own, "opacity") && get!(enc["legend"], "symbolOpacity", _label_value(u, "opacity"))
            own[ch] = enc
            push!(entries, (enc["legend"], lead))
        end
    end
    isempty(left) || @warn "AlgebraOfVega: `visual(...; label=…)` gives $(join(repr.(left), ", ")) no legend entry: this faceted figure has more label styles than Vega-Lite has channels to draw them with. Map the colour instead (`mapping(...; color=direct($(repr(first(left)))))`), which takes any number." _id=:aov_label_facet maxlog=1
    _even_label_entries!(entries)
    spec
end
# The channels that can carry the entry of a label's unit, best first: each gives a
# legend, and a scale that returns the mark's own value redraws nothing.
function _label_channels(unit)
    t = _mark_type(get(unit, "mark", nothing))
    rank = _label_rank(t)
    rank == 0 ? ("strokeDash", "stroke", "strokeWidth", "opacity") :
    rank == 2 ? ("opacity", "fill", "strokeWidth") :
        ("strokeDash", t == "point" && get(_mark_dict(unit["mark"]), "filled", false) !== true ? "stroke" : "fill",
            "shape", "strokeWidth", "opacity", "size")
end
const _PAINT_CHANNELS = ("stroke", "fill")
# A mark's own value of a label channel, Vega-Lite's default where it sets none.
function _label_value(unit, ch)
    mark = get(unit, "mark", nothing)
    m, t = _mark_dict(mark), _mark_type(mark)
    ch == "strokeDash" && return (d = get(m, "strokeDash", nothing); d isa AbstractVector ? d : [1, 0])
    ch == "strokeWidth" && return get(m, ch, t in ("line", "point", "circle", "square") ? 2 : 1)
    ch == "size" && return get(m, ch, 30)
    ch == "shape" && return get(m, ch, "circle")
    ch in _PAINT_CHANNELS && return get(m, "color", nothing)
    enc = something(_as_dict(get(unit, "encoding", nothing)), Dict{String,Any}())
    something(_unit_opacity(unit, Dict(k => v for (k, v) in enc if k != "opacity")), 1)
end
# Whether `ch` can carry the entry of a faceted label's `unit`: the mark takes it, its
# value is a plain one the spec states (not the figure's `config`), and the unit encodes
# nothing on it but the condition that hides a sparse grid's padding.
function _carries_label(unit, ch, config)
    ch in _label_channels(unit) || return false
    _restyles(unit, ch) && return false
    mark = get(unit, "mark", nothing)
    m, t = _mark_dict(mark), _mark_type(mark)
    enc = something(_as_dict(get(unit, "encoding", nothing)), Dict{String,Any}())
    if ch in _PAINT_CHANNELS
        # One fixed paint, and no mapped one. (Vega-Lite fills a trail.)
        return t != "trail" && get(m, "color", nothing) isa AbstractString &&
            !any(k -> haskey(m, k), _PAINT_CHANNELS) && !any(k -> haskey(enc, k), ("color", _PAINT_CHANNELS...))
    end
    t in ("circle", "square", "tick") && ch in ("size", "shape") && return false
    t in ("circle", "square", "trail") && ch == "strokeDash" && return false
    haskey(m, ch) || any(k -> haskey(something(_as_dict(get(config, k, nothing)), Dict()), ch), ("mark", t)) && return false
    ch == "strokeWidth" && !(_label_value(unit, ch) isa Real && _label_value(unit, ch) > 0) && return false
    old = get(enc, ch, nothing)
    isnothing(old) || old isa AbstractDict && all(==("condition"), keys(old))
end
# What a label's symbol shows besides `ch`'s own value: the mark's paint, stroke, size
# and shape, and any colour its unit maps.
function _label_look(unit, ch)
    m = _mark_dict(get(unit, "mark", nothing))
    enc = something(_as_dict(get(unit, "encoding", nothing)), Dict{String,Any}())
    own = ch in _PAINT_CHANNELS ? "color" : ch
    (_mark_type(get(unit, "mark", nothing)),
        [get(m, k, nothing) for k in ("color", "fill", "stroke", "filled", "style", "opacity", "fillOpacity",
            "strokeOpacity", "strokeWidth", "strokeDash", "size", "shape") if k != own],
        [get(enc, k, nothing) for k in ("color", "fill", "stroke")],
        _symbol_props(unit))
end
# The largest group of labels that look alike but for `ch`, in label order.
function _alike_labels(units, ch)
    groups = Vector{eltype(units)}[]
    for p in units
        look = _label_look(p[2], ch)
        i = findfirst(g -> isequal(_label_look(g[1][2], ch), look), groups)
        isnothing(i) ? push!(groups, [p]) : push!(groups[i], p)
    end
    isempty(groups) ? eltype(units)[] : argmax(length, groups)
end
# The legend of each faceted label, as `(channel, its labels => units)`, and the labels
# left without one. Vega-Lite draws a shared legend's symbols from one mark, so two
# labels share a channel only if they look alike but for what it scales (lines that
# differ in their dash); any other label takes a free channel. Where the channels run
# out, the labels that differ only in their fixed colour share a `stroke` or `fill`
# legend, which stands beside a mapped `color`.
function _facet_label_groups(units, taken, config)
    groups, left = _allot_label_channels(units, taken, config)
    shared, rest = empty(groups), units
    for ch in _PAINT_CHANNELS
        (isempty(left) || ch in taken) && continue
        alike = _alike_labels(filter(p -> _carries_label(p[2], ch, config), rest), ch)
        length(alike) > 1 || continue
        others = filter(p -> !(p in alike), rest)
        groups2, left2 = _allot_label_channels(others, union(taken, (ch,), first.(shared)), config)
        length(left2) < length(left) || continue
        push!(shared, (ch, alike))
        groups, left, rest = groups2, left2, others
    end
    append!(groups, shared), left
end
# A free channel for each label, shared by those that look alike but for it: first the
# labels that can share one, then the marks with the fewest to choose from.
function _allot_label_channels(units, taken, config)
    groups = Tuple{String,typeof(units)}[]
    free(p, ch) = !(ch in taken) && all(g -> g[1] != ch, groups) && _carries_label(p[2], ch, config)
    for ch in ("opacity", "strokeDash", "size")
        alike = _alike_labels(filter(p -> free(p, ch), units), ch)
        length(alike) > 1 || continue
        push!(groups, (ch, alike))
        units = filter(p -> !(p in alike), units)
    end
    left = String[]
    for p in sort(units; by=p -> length(_label_channels(p[2])), alg=MergeSort)
        chs = _label_channels(p[2])
        i = findfirst(ch -> free(p, ch), chs)
        isnothing(i) ? push!(left, p[1]) : push!(groups, (chs[i], [p]))
    end
    groups, left
end
# The label entries of a figure, `(legend, mark)` each, drawn as one row of
# entries: the line symbols as long as the longest, as AoG's patches are equally
# large, and every row as tall as the tallest. Each entry is a legend of its own,
# and Vega centres it on its own row, so beside a dashed line's 23 px row a solid
# line's 12 px one stood 5.5 px higher (snag `top-legend-dashe-4ae461db`).
function _even_label_entries!(entries)
    strokes = [l for (l, _) in entries if get(l, "symbolType", nothing) == "stroke"]
    long = maximum((l["symbolSize"] for l in strokes if haskey(l, "symbolSize")); init=0)
    long > 0 && foreach(l -> l["symbolSize"] = long, strokes)
    rows = [_legend_row(get(l, "symbolType", nothing) == "stroke" ? 100 : get(l, "symbolSize", 100),
        get(_mark_dict(m), "strokeWidth", nothing)) for (l, m) in entries]
    (allequal(rows) && !any(haskey(l, "clipHeight") for (l, _) in entries)) && return
    foreach(((l, _),) -> l["clipHeight"] = maximum(rows), entries)
end
# Which unit of a label's layers carries its entry: a line or rule, else a
# point, else a filled mark.
_label_rank(t) = t in ("line", "rule", "trail") ? 0 : t in ("point", "circle", "square", "tick") ? 1 :
    t in ("area", "rect", "bar", "arc") ? 2 : nothing
_mark_dict(mark) = mark isa AbstractDict ? mark : Dict{String,Any}()
# The `datum` encoding of `label` on channel `ch`: a scale over `labels` giving
# each its mark's own value (`values`), and a legend whose symbols look like `mark`.
function _label_encoding(label, ch, mark, labels, values)
    m = _mark_dict(mark)
    t = _mark_type(mark)
    legend = Dict{String,Any}("title" => nothing)
    if _label_rank(t) == 2
        legend["symbolType"] = "square"
    elseif t in _STROKE_MARKS
        _stroke_symbol!(legend, m)
        # Vega-Lite gives a symbol its mark's paint but not its dash.
        d = ch == "strokeDash" ? nothing : _stroke_dash(m)
        isnothing(d) || (legend["symbolDash"] = d)
    else
        sz = get(m, "size", nothing)
        sz isa Real && (legend["symbolSize"] = sz)
    end
    _restyle_symbol!(legend, m)
    scale = Dict{String,Any}("domain" => labels, "range" => values)
    nominal = ch in ("strokeDash", "shape", _PAINT_CHANNELS...)
    nominal || (scale["type"] = "ordinal")
    Dict{String,Any}("datum" => label, "type" => nominal ? "nominal" : "ordinal", "legend" => legend, "scale" => scale)
end
const _STROKE_MARKS = ("line", "rule", "trail")

# `visual(...; legend=(; markersize=12))`: AoG's overrides for the symbols a layer
# contributes to the legends, which leave the marks as they are. Each unit of the
# layer carries them as `_aov_legend`, under AoG's names with Vega-Lite's values
# (`_apply_layer_legends!`, src/layer_to_vl.jl). A legend entry has one symbol here,
# where AoG draws one for each layer, so the layer that sets overrides draws it.
#
# The ones a symbol of this unit's mark takes, as that mark's properties: a line's
# width and dash, a point's size and outline, a filled mark's outline, and each
# one's colour and opacity.
function _symbol_props(unit)
    props = Dict{String,Any}()
    set = get(unit, "_aov_legend", nothing)
    rank = _label_rank(_mark_type(get(unit, "mark", nothing)))
    (set isa AbstractDict && !isnothing(rank)) || return props
    names = rank == 0 ? ("linewidth" => "strokeWidth", "linestyle" => "strokeDash") :
        rank == 1 ? ("markersize" => "size", "strokewidth" => "strokeWidth", "strokecolor" => "stroke") :
        ("strokewidth" => "strokeWidth", "strokecolor" => "stroke")
    for (name, prop) in (names..., "color" => "color", "alpha" => "opacity")
        haskey(set, name) && (props[prop] = set[name])
    end
    props
end
_hides_legend(unit) = (set = get(unit, "_aov_legend", nothing); set isa AbstractDict && get(set, "visible", true) === false)
# The unit's mark as its legend symbol shows it. `_aov_symbol` holds the overrides
# themselves: Vega-Lite reads the rest off the mark it draws.
function _legend_mark(unit)
    mark = get(unit, "mark", nothing)
    props = _symbol_props(unit)
    isempty(props) && return mark
    merge(Dict{String,Any}("type" => _mark_type(mark)), _mark_dict(mark), props, Dict{String,Any}("_aov_symbol" => props))
end
# Whether the unit's overrides restyle what channel `ch` shows.
function _restyles(unit, ch)
    props = _symbol_props(unit)
    haskey(props, ch) || ch in _PAINT_CHANNELS && haskey(props, "color")
end
# The channel that carries the entry of an unfaceted label: `own`, or where the
# entry restyles what that shows, another one the unit and the mappings leave free.
function _entry_channel(unit, own, used, config)
    _restyles(unit, own) || return own
    i = findfirst(ch -> !(ch in used) && _carries_label(unit, ch, config), _label_channels(unit))
    isnothing(i) ? own : _label_channels(unit)[i]
end
# The legend keys for the overrides of `mark` (`_legend_mark`) that Vega-Lite would
# take from the mark drawn: its paint reaches a symbol through `encoding` only.
_restyle_symbol!(legend, mark) = legend
function _restyle_symbol!(legend, mark::AbstractDict)
    props = get(mark, "_aov_symbol", nothing)
    isnothing(props) && return legend
    haskey(props, "strokeWidth") && (legend["symbolStrokeWidth"] = props["strokeWidth"])
    haskey(props, "opacity") && (legend["symbolOpacity"] = props["opacity"])
    haskey(props, "color") && _symbol_encoding!(legend, _paint_channel(mark), props["color"])
    haskey(props, "stroke") && _symbol_encoding!(legend, "stroke", props["stroke"])
    legend
end
# The side of a mark its `color` paints.
_paint_channel(mark) = (t = _mark_type(mark); t in _STROKE_MARKS ||
    t == "point" && get(_mark_dict(mark), "filled", false) !== true ? "stroke" : "fill")
function _symbol_encoding!(legend, ch, value)
    symbols = get!(Dict{String,Any}, get!(Dict{String,Any}, legend, "encoding"), "symbols")
    symbols[ch] = Dict{String,Any}("value" => value)
end
# Legend keys that draw a symbol like the stroke mark `m`: its width, and room
# for its dash. A stroke symbol is √size px long: long enough for its dash to
# show (`:dash` is 21 px; Vega-Lite's 10 px showed one dash). Vega makes a
# legend's row as tall as √size too, but a line is only as tall as its width, so
# `clipHeight` gives the long symbol the row of a solid line.
function _stroke_symbol!(legend, m)
    legend["symbolType"] = "stroke"
    sw = get(m, "strokeWidth", nothing)
    sw isa Real && (legend["symbolStrokeWidth"] = sw)
    d = _stroke_dash(m)
    if !isnothing(d)
        legend["symbolSize"] = min(900, round(Int, max(10, 1.75 * sum(d))^2))
        legend["clipHeight"] = _legend_row(100, sw)
    end
    legend
end
# The height of the legend row Vega gives a symbol of area `size` (default 100)
# drawn with a stroke `sw` wide (default 1.5): the symbol's, at least the label's.
_legend_row(size, sw) = max(_type_default("legend", "labelFontSize"), ceil(Int, sqrt(size) + (sw isa Real ? max(sw, 1.5) : 1.5)))
_stroke_dash(m) = (d = get(m, "strokeDash", nothing);
    d isa AbstractVector && all(x -> x isa Real, d) && sum(d) > 0 ? d : nothing)

# A mapped colour legend's swatch. Vega-Lite merges the colour legends of a
# figure's layers into one and draws its swatch like the first layer coloured by
# it. For a coloured ribbon that is the outer band at 20 %, so every swatch was a
# pale tint of its median line, hard to tell from its neighbours, and on a dark
# page a dark dot on dark; and the legend's selection dimmed backwards (the
# chosen entry stayed at 0.2, the others rose to Vega-Lite's 0.35). So when that
# first layer is fainter than another under the same legend, the swatch is drawn
# like the strongest line among them (`symbolType: "stroke"`, its width and
# dash), as a `visual(...; label=…)` entry is drawn like its line
# (`_label_rank`), or else at the strongest layer's opacity. A legend whose
# first layer is already the strongest is left alone, and so is one whose
# layers' opacity is data-driven. Legend keys the figure sets win. Each unit
# keeps the look as `_aovSwatch`, so the runtime's channel picker gives it to
# the colour it moves in (`_swatchColor`, vendor/aov-runtime.js); in a legend
# scope no field colours yet, the layers the picker can colour record the look
# they would take (snag `color-legend-swa-8625457a`, design `0uvo5tt`).
#
# A layer that restyles its symbols (`visual(...; legend=(; …))`, `_symbol_props`)
# draws the swatch, with those overrides; one that hides them (`visible=false`)
# does not, and a legend whose layers all do is left out.
_apply_legend_swatches!(spec) = spec
function _apply_legend_swatches!(spec::Dict)
    _apply_symbol_overrides!(spec)
    scopes = Dict{Int,Vector{Any}}()
    order = Int[]
    for info in _legend_units!(Any[], spec)
        haskey(scopes, info.scope) || push!(order, info.scope)
        push!(get!(Vector{Any}, scopes, info.scope), info)
    end
    for s in order
        coloured = [i for i in scopes[s] if !_unit_is_composite(i.unit) && !isnothing(_legend_color_field(i))]
        if isempty(coloured)
            free = [i for i in scopes[s] if _recolourable(i.unit)]
            look = _legend_swatch(filter(i -> !_standby(i.unit), free))
            isnothing(look) || foreach(i -> i.unit["_aovSwatch"] = deepcopy(look), free)
            continue
        end
        if all(i -> _hides_legend(i.unit), coloured)
            foreach(i -> _set_legend!(i, "color", nothing), coloured)
            continue
        end
        look = _legend_swatch(filter(i -> !_standby(i.unit), coloured))
        isnothing(look) && continue
        for i in coloured
            color = Dict{String,Any}(i.encoding["color"])
            legend = get(color, "legend", nothing)
            legend = legend isa AbstractDict ? Dict{String,Any}(legend) : Dict{String,Any}()
            # The look's row height suits its own symbol and would cut a taller one.
            own = haskey(legend, "symbolType") || haskey(legend, "symbolSize")
            for (k, v) in look
                haskey(legend, k) || k == "clipHeight" && own || (legend[k] = deepcopy(v))
            end
            color["legend"] = legend
            enc = Dict{String,Any}(something(_as_dict(get(i.unit, "encoding", nothing)), Dict{String,Any}()))
            enc["color"] = color
            i.unit["encoding"] = enc
            i.unit["_aovSwatch"] = deepcopy(look)
        end
    end
    spec
end
# The look for a legend over `infos` (in Vega-Lite's merge order), or `nothing`
# when its first layer already draws the swatch at full strength.
function _legend_swatch(infos)
    any(i -> haskey(i.unit, "_aov_legend"), infos) || return first(something(_strongest_swatch(infos), (nothing,)))
    shown = [i for i in infos if !_hides_legend(i.unit)]
    isempty(shown) && return nothing
    styled = [i for i in shown if !isempty(_symbol_props(i.unit))]
    drawn = isempty(styled) ? shown : styled
    look, lead = something(_strongest_swatch(drawn), (Dict{String,Any}(), first(drawn)))
    # Vega-Lite draws the swatch like the first layer: state another one's look.
    lead.unit === first(infos).unit || haskey(look, "symbolType") || (look = merge(_symbol_look(lead), look))
    _mapped_overrides!(look, _symbol_props(lead.unit), _mark_type(get(lead.unit, "mark", nothing)))
    isempty(look) ? nothing : look
end
# The overrides `props` of a mark of type `t` on a mapped channel's legend. A selection
# dims the entries through `opacity`, so a symbol's own opacity goes to its paint.
function _mapped_overrides!(look, props, t)
    haskey(props, "size") && (look["symbolSize"] = props["size"])
    if t in _STROKE_MARKS
        any(k -> haskey(props, k), ("strokeWidth", "strokeDash")) && _stroke_look!(look, props)
    elseif haskey(props, "strokeWidth")
        look["symbolStrokeWidth"] = props["strokeWidth"]
    end
    haskey(props, "stroke") && _symbol_encoding!(look, "stroke", props["stroke"])
    if haskey(props, "opacity")
        look["symbolOpacity"] = 1
        props["opacity"] == 1 || foreach(ch -> _symbol_encoding!(look, ch, props["opacity"]), ("fillOpacity", "strokeOpacity"))
    end
    look
end
# The look of a swatch drawn like a unit Vega-Lite does not draw it like.
function _symbol_look(info)
    mark = get(info.unit, "mark", nothing)
    m, t = _mark_dict(mark), _mark_type(mark)
    look = Dict{String,Any}()
    op = _unit_opacity(info.unit, info.encoding)
    isnothing(op) || (look["symbolOpacity"] = op)
    t in _STROKE_MARKS && return _stroke_look!(look, m)
    if _label_rank(t) == 1
        haskey(info.encoding, "shape") || (look["symbolType"] = get(m, "shape", t == "square" ? "square" : "circle"))
        get(m, "size", nothing) isa Real && (look["symbolSize"] = m["size"])
    else
        look["symbolType"] = "square"
    end
    look
end
function _stroke_look!(look, m)
    _stroke_symbol!(look, m)
    d = _stroke_dash(m)
    isnothing(d) || (look["symbolDash"] = d)
    look
end
# The same overrides on the legends of the other mapped channels (`marker`,
# `linestyle`, `markersize`, …): each keeps what its own scale shows.
function _apply_symbol_overrides!(spec::Dict)
    any(i -> haskey(i.unit, "_aov_legend"), _legend_units!(Any[], spec)) || return spec
    for ch in ("shape", "size", "strokeDash", "opacity", "strokeWidth", "fill", "stroke")
        mapped = [i for i in _legend_units!(Any[], spec; channel=ch) if _draws_legend(i, ch)]
        shown = Set(i.scope for i in mapped if !_hides_legend(i.unit))
        for i in mapped
            i.scope in shown || (_set_legend!(i, ch, nothing); continue)
            props = filter(kv -> first(kv) != ch, _symbol_props(i.unit))
            isempty(props) && continue
            mark = get(i.unit, "mark", nothing)
            look = _mapped_overrides!(Dict{String,Any}(), props, _mark_type(mark))
            haskey(props, "color") && !any(c -> haskey(i.encoding, c), ("color", _PAINT_CHANNELS...)) &&
                _symbol_encoding!(look, _paint_channel(mark), props["color"])
            _set_legend!(i, ch, look)
        end
    end
    spec
end
# Whether a unit's own encoding of `ch` gives a symbol legend.
function _draws_legend(info, ch)
    e = _as_dict(get(info.encoding, ch, nothing))
    !isnothing(e) && haskey(e, "field") && get(e, "legend", true) !== nothing && get(e, "scale", true) !== nothing
end
# Give a unit's `ch` encoding legend keys it does not set itself, or no legend.
function _set_legend!(info, ch, look)
    e = Dict{String,Any}(info.encoding[ch])
    own = _as_dict(get(e, "legend", nothing))
    e["legend"] = isnothing(look) ? nothing : merge(look, something(own, Dict{String,Any}()))
    enc = Dict{String,Any}(something(_as_dict(get(info.unit, "encoding", nothing)), Dict{String,Any}()))
    enc[ch] = e
    info.unit["encoding"] = enc
end
# The swatch of the strongest of `infos` and the one it is drawn like, or `nothing`
# when the first already is the strongest.
function _strongest_swatch(infos)
    length(infos) < 2 && return nothing
    ops = [_unit_opacity(i.unit, i.encoding) for i in infos]
    any(isnothing, ops) && return nothing
    strongest = maximum(ops)
    first(ops) < strongest || return nothing
    look = Dict{String,Any}("symbolOpacity" => strongest)
    k = findfirst(j -> ops[j] == strongest &&
        _mark_type(get(infos[j].unit, "mark", nothing)) in _STROKE_MARKS, eachindex(infos))
    isnothing(k) && return look, first(infos)
    _stroke_look!(look, _mark_dict(get(infos[k].unit, "mark", nothing))), infos[k]
end
# A unit's constant opacity: its opacity encoding's value (the selected value
# under the legend-selection condition), else its mark's, else Vega-Lite's
# default (0.7 for an unaggregated point, as the runtime's hover highlight
# reads it); `nothing` when it is data-driven.
function _unit_opacity(unit, enc)
    op = get(enc, "opacity", nothing)
    if op isa AbstractDict
        c = get(op, "condition", nothing)
        v = c isa AbstractDict ? get(c, "value", nothing) :
            isnothing(c) && !haskey(op, "field") && !haskey(op, "datum") ? get(op, "value", nothing) : nothing
        return v isa Real ? v : nothing
    end
    isnothing(op) || return nothing
    mark = get(unit, "mark", nothing)
    o = get(_mark_dict(mark), "opacity", nothing)
    isnothing(o) || return o isa Real ? o : nothing
    _mark_type(mark) in ("point", "tick", "circle", "square") &&
        !any(e -> e isa AbstractDict && haskey(e, "aggregate"), values(enc)) ? 0.7 : 1
end
# A unit the runtime's channel picker colours when it moves a colour in: one
# with an encoding and no fixed colour of its own (`_fixedMarkColor` and
# `_keep_color` in vendor/aov-runtime.js).
function _recolourable(unit)
    haskey(unit, "encoding") && get(unit, "_keep_color", false) !== true || return false
    _is_composite_mark(unit) && return false
    mark = _as_dict(get(unit, "mark", nothing))
    isnothing(mark) && return true
    ink(m) = (st = m isa AbstractDict ? get(m, "style", nothing) : nothing;
        st in ("aov-ink", "aov-background") ||
        st isa AbstractVector && any(x -> x in ("aov-ink", "aov-background"), st))
    c = get(mark, "color", nothing)
    fixed = !(isnothing(c) || c === false || c == "")
    !(fixed || ink(mark) || any(ink, values(mark)))
end
# Each unit with a label (its own `_aov_label`, or a labelled layer group's), the
# layer nodes above it up to the nearest concatenation, and whether it is inside a
# facet's (or repeat's) inner spec.
_collect_labelled!(out, node, label, above, faceted) = nothing
function _collect_labelled!(out, node::Dict, label, above, faceted)
    own = get(node, "_aov_label", nothing)
    own isa AbstractString && (label = own)
    haskey(node, "mark") && !isnothing(label) && !_standby(node) && push!(out, (node, label, copy(above), faceted))
    sub = get(node, "layer", nothing)
    sub isa AbstractVector && foreach(s -> _collect_labelled!(out, s, label, vcat(above, [node]), faceted), sub)
    for key in ("hconcat", "vconcat", "concat")
        subs = get(node, key, nothing)
        subs isa AbstractVector && foreach(s -> _collect_labelled!(out, s, label, Dict[], faceted), subs)
    end
    _collect_labelled!(out, get(node, "spec", nothing), label, above, true)
    nothing
end
_is_log_scale(s::Dict) = get(s, "type", nothing) == "log"
_is_log_scale(_) = false
_field_of(d::Dict) = get(d, "field", nothing)
_field_of(_) = nothing
# Read each decimal directly: 5e-324 is representable even though 1e-324 is
# not, and at the other end only 1e308 fits in the last decade.
function _log_ticks(decades, factors)
    ticks = Float64[]
    for e in decades, f in factors
        v = tryparse(Float64, string(f, "e", e))
        isnothing(v) || push!(ticks, v)
    end
    ticks
end
const _LOG_DECADES = -15:15
const _LOG_TICKS_125 = _log_ticks(_LOG_DECADES, (1, 2, 5))
const _LOG_TICKS_10 = _log_ticks(_LOG_DECADES, (1,))

# The values an axis lists for data over `(lo, hi)`, drawn over `axis`.
function _log_tick_values(lo, hi, axis)
    # Rounding out a finite domain with nice can reach zero or infinity.
    a, b = clamp.(Float64.(axis), nextfloat(0.0), floatmax(Float64))
    start = min(first(_LOG_DECADES), floor(Int, log10(a)))
    stop = max(last(_LOG_DECADES), ceil(Int, log10(b)))
    decades = start:stop
    # Every full decade contains at least three 1-2-5 ticks. Only a shorter
    # axis can need even steps, including a fixed axis narrower than its rows.
    dense = log10(hi) - log10(lo) <= 2
    short = a < b < 10a
    if dense || short
        ticks = decades == _LOG_DECADES ? _LOG_TICKS_125 : _log_ticks(decades, (1, 2, 5))
        short && count(v -> _on_log_axis(v, axis), ticks) < 3 && return _even_log_ticks((a, b), ticks)
        dense && return ticks
    end
    decades == _LOG_DECADES ? _LOG_TICKS_10 : _log_ticks(decades, (1,))
end

# The multiples of the largest step (1, 2 or 5 times a power of ten) that has
# three or more on `axis`; beyond the axis the 1-2-5 values, for a zoom out.
function _even_log_ticks(axis, usual)
    lo, hi = axis
    # Two decades below the rounded-up span the step is at most a tenth
    # of the span. Stop there even if too few distinct floats fit.
    top = ceil(Int, log10(hi - lo))
    for e in top:-1:top-2
        for f in (5, 2, 1)
            step = tryparse(Float64, string(f, "e", e))
            isnothing(step) && continue
            ks = ceil(Int, lo / step - 1e-9):floor(Int, hi / step + 1e-9)
            length(ks) >= 3 || continue
            ticks = unique!(_log_ticks(e:e, (k * f for k in ks)))
            length(ticks) >= 3 && return sort!(append!(ticks, filter(v -> !_on_log_axis(v, axis), usual)))
        end
    end
    usual
end

# The `ch` encodings of a spec tree with their unit and the rows that unit
# reads (its own inline `data.values`, else the nearest ancestor's; `nothing`
# for rows read from an address), grouped by the scale they share, as
# `_shared_scale_groups` groups them.
_shared_scale_units(spec, ch; predicate=e -> get(e, "type", nothing) == "quantitative") =
    _collect_scale_units!(Vector{Any}[Any[]], 1, spec, ch, nothing, predicate)
_collect_scale_units!(groups, g, _, ch, rows, predicate) = groups
function _collect_scale_units!(groups, g, node::Dict, ch, rows, predicate)
    data = get(node, "data", nothing)
    if data isa Dict
        rows = haskey(data, "values") && data["values"] isa AbstractVector ? data["values"] : nothing
    end
    enc = get(node, "encoding", nothing)
    c = enc isa Dict ? get(enc, ch, nothing) : nothing
    c isa Dict && predicate(c) && push!(groups[g], (c, node, rows))
    resolve = get(node, "resolve", nothing)
    scale_resolve = resolve isa Dict ? get(resolve, "scale", nothing) : nothing
    mode = scale_resolve isa Dict ? get(scale_resolve, ch, nothing) : nothing
    layers = get(node, "layer", nothing)
    layers isa AbstractVector && for sub in layers
        _collect_scale_units!(groups, mode == "independent" ? (push!(groups, Any[]); length(groups)) : g, sub, ch, rows, predicate)
    end
    _collect_scale_units!(groups, g, get(node, "spec", nothing), ch, rows, predicate)
    for key in ("hconcat", "vconcat", "concat")
        views = get(node, key, nothing)
        views isa AbstractVector || continue
        for sub in views
            _collect_scale_units!(groups, mode == "shared" ? g : (push!(groups, Any[]); length(groups)), sub, ch, rows, predicate)
        end
    end
    groups
end

# VL infers an offset's order from colour on the rules, but from its rows on
# the fixed-white median. Give those layers one order after all configuration
# has reached them. Only offsets produced by the interval helpers get defaults.
function _apply_interval_offset_order!(spec)
    for ch in ("xOffset", "yOffset"), group in _shared_scale_units(spec, ch; predicate=Returns(true))
        authored = Dict{Any,Any}()
        colors = Dict{Any,Any}()
        for (off, unit, _) in group
            field = get(off, "field", nothing)
            isnothing(field) && continue
            order = _interval_encoding_order(off)
            isnothing(order) || get!(authored, field, order)
            color = get(unit["encoding"], "color", nothing)
            color isa Dict && get(color, "field", nothing) == field || continue
            _color_kind(color) === :categorical || continue
            order = _interval_encoding_order(color)
            isnothing(order) || get!(colors, field, order)
        end
        for (off, _, _) in group
            pop!(off, _AOV_INTERVAL_OFFSET, false) || continue
            isnothing(_interval_encoding_order(off)) || continue
            field = get(off, "field", nothing)
            isnothing(field) && continue
            get(off, "type", nothing) in ("nominal", "ordinal") || continue
            get(off, "scale", true) === nothing && continue
            order = get(authored, field, get(colors, field, (; sort="ascending")))
            if haskey(order, :domain)
                get!(off, "scale", Dict{String,Any}())["domain"] = _owned_copy(order.domain)
            else
                off["sort"] = _owned_copy(order.sort)
            end
        end
    end
    spec
end

function _interval_encoding_order(enc)
    scale = get(enc, "scale", nothing)
    scale isa Dict && haskey(scale, "domain") && return (; domain=scale["domain"])
    haskey(enc, "sort") && return (; sort=enc["sort"])
    nothing
end

# Facet-densifier pad reuse: `_densify_facet_sort!` pads via the shared
# `_pad_sparse_hconcat_rows!` writer and suppresses via `_suppress_pad_marks!`
# (landed with the per-column-Y fix, `21b86b0`), passing valid-rows-only
# `rowvals` — a null-only value owns no facet slot. New in this commit: the
# composite-mark `detail` carry-through below, `_densify_needfields`, and the
# densifier rewire itself. Facet cells are fixed-size, so no bounds sublayer.
"""Carry the pad marker through composite-mark aggregation so the suppression
test still matches. A `boxplot` unit aggregates per group and the aggregate
datum keeps only the groupby keys plus computed stats — a bare
`datum.__aov_pad` condition then never matches and the pad box renders a
visible sliver. Adding `detail: {field: __aov_pad}` puts the marker in the
groupby (render-verified): pad groups carry `__aov_pad: true` and suppress,
while real rows share one `undefined` group whose boxes are byte-identical.
Runs only on filter-less composite-mark units, and only when pads were added
(see `_merge_pad_details!`)."""
function _merge_pad_detail!(enc::Dict)
    _merge_detail!(enc, Dict{String,Any}("field" => _AOV_PAD_FIELD, "type" => "nominal"))
end

# Preserve authored fields and their order. A layer's detail list can be shared.
function _merge_detail!(enc, def)
    cur = get(enc, "detail", nothing)
    isnothing(cur) && (enc["detail"] = def; return)
    cur isa AbstractString && (cur = Dict{String,Any}("field" => cur))
    fields = cur isa AbstractVector ? cur : (cur,)
    any(d -> d isa AbstractDict && get(d, "field", nothing) == def["field"], fields) && return
    enc["detail"] = Any[fields..., def]
    return
end

"""Merge the pad-marker `detail` carry-through into filter-less composite-mark
units (same visit rule as `_suppress_pad_marks!`: `__src`-filtered sublayers
never see pads, so they are untouched). Primitive marks need no `detail` —
their suppression conditions match the raw row directly."""
function _merge_pad_details!(node)
    d = _as_dict(node)
    isnothing(d) && return
    layers = get(d, "layer", nothing)
    layers isa AbstractVector && for sub in layers
        _merge_pad_details!(sub)
    end
    _merge_pad_details!(get(d, "spec", nothing))
    if !(layers isa AbstractVector) && isnothing(_as_dict(get(d, "spec", nothing)))
        _sublayer_has_src_filter(d) && return
        _unit_is_composite(d) || return
        enc = _as_dict(get(d, "encoding", nothing))
        isnothing(enc) && return
        _merge_pad_detail!(enc)
    end
    return
end

"""First x/y field pair among the candidate encodings (the positional fields
whose validity decides whether a row survives Vega-Lite's hoisted invalid
filter), or `String[]` when no unit carries both (then every row counts as
valid and pads fall back to single clones)."""
function _densify_needfields(enc_dicts::AbstractVector)
    for e in enc_dicts
        ed = _as_dict(e)
        isnothing(ed) && continue
        x = _as_dict(get(ed, "x", nothing))
        y = _as_dict(get(ed, "y", nothing))
        (isnothing(x) || isnothing(y)) && continue
        fx = get(x, "field", nothing)
        fy = get(y, "field", nothing)
        (fx isa AbstractString && fy isa AbstractString) || continue
        return String[_vl_field_name(fx), _vl_field_name(fy)]
    end
    return String[]
end

# Vega-Lite mis-binds faceted panels when a facet channel carries an explicit
# `sort` array AND the row×column cross-product is sparse (some cells have no
# data): VL fills the sorted header slots positionally, so a missing combination
# shifts real panels under the wrong header. (Third-party VL behaviour, not an
# AoV bug — the `encoding.column` shorthand and the top-level `facet` operator
# forms fail identically, which is why the fix lives at the shared data level.)
# Densify the cross-product: for every missing (row, col) cell, append pad rows
# so the slot owns a cell. Pads are donor CLONES with VALID, in-distribution
# measures — a nulled measure is dropped before faceting in single-layer specs
# (Vega-Lite hoists the `isValid(x) && isValid(y)` filter above the facet,
# ahead of the row/column-domain aggregates — visible in the compiled Vega
# dataflow) and materializes no cell (snag `facet-densify-fi-62fd2dbf`). Pad
# marks are suppressed instead: `opacity`/`size`/`strokeWidth` zero-conditions
# on the filter-less units pads can reach (`__src`-filtered sublayers drop
# `__src`-less pads on their own), plus a `detail` carry-through on composite
# marks whose aggregation would otherwise eat the marker. Only fires when a
# facet `sort` is present and BOTH axes are faceted — unsorted specs and
# single-axis facets already render sparse data correctly.
_densify_facet_sort!(_) = nothing
function _densify_facet_sort!(spec::Dict)
    # Recurse into layered / faceted children first (mirrors _apply_no_zero_default!).
    # A layered spec (`+` overlay) or facet-operator spec carries its per-sublayer
    # encodings in `layer` / the inner `spec`, and — when sibling sublayers don't
    # share a liftable channel — the top level then has NO `encoding` of its own.
    if haskey(spec, "layer")
        for sub in spec["layer"]; _densify_facet_sort!(sub); end
    end
    if haskey(spec, "spec"); _densify_facet_sort!(spec["spec"]); end
    facet = _as_dict(get(spec, "facet", nothing))
    enc = _as_dict(get(spec, "encoding", nothing))
    # row/col channels: `facet` operator form vs `encoding` shorthand form. Guard the
    # source first — `get(nothing, ...)` has no method, so an encoding-less layered
    # spec would otherwise throw here.
    src = isnothing(facet) ? enc : facet
    isnothing(src) && return
    row_ch = _as_dict(get(src, "row", nothing))
    col_ch = _as_dict(get(src, "column", nothing))
    _has_sort(ch) = !isnothing(ch) && get(ch, "sort", nothing) isa AbstractVector
    (_has_sort(row_ch) || _has_sort(col_ch)) || return
    # Cross-product sparsity only exists when both axes are faceted.
    (isnothing(row_ch) || isnothing(col_ch)) && return
    row_field = _vl_field_name(get(row_ch, "field", nothing))
    col_field = _vl_field_name(get(col_ch, "field", nothing))
    (row_field isa AbstractString && col_field isa AbstractString) || return
    # Candidate encodings for the x/y measure pair that decides whether a row
    # survives Vega-Lite's hoisted invalid filter (`isValid(x) && isValid(y)`
    # — compiled-dataflow verified, including with color/size/y2 encodings
    # present: only the x/y positionals gate facet survival). A multi-layer
    # facet carries its encodings per sublayer with NO shared encoding, so
    # every level is scanned (snag `facet-column-sor-9904da1f`).
    enc_dicts = Dict[]
    !isnothing(enc) && push!(enc_dicts, enc)
    inner = _as_dict(get(spec, "spec", nothing))
    if !isnothing(inner)
        ie = _as_dict(get(inner, "encoding", nothing))
        !isnothing(ie) && push!(enc_dicts, ie)
        inner_layers = get(inner, "layer", nothing)
        if inner_layers isa AbstractVector
            for sub in inner_layers
                sd = _as_dict(sub)
                isnothing(sd) && continue
                se = _as_dict(get(sd, "encoding", nothing))
                !isnothing(se) && push!(enc_dicts, se)
            end
        end
    end
    top_layers = get(spec, "layer", nothing)
    if top_layers isa AbstractVector
        for sub in top_layers
            sd = _as_dict(sub)
            isnothing(sd) && continue
            se = _as_dict(get(sd, "encoding", nothing))
            !isnothing(se) && push!(enc_dicts, se)
        end
    end
    needfields = _densify_needfields(enc_dicts)
    # Facet values that can own a cell: only rows with valid x/y measures
    # survive to the facet partition — null-measure rows are dropped before
    # it, so their combos still need pads, while a value with ONLY null rows
    # owns no rendered slot and must not invent a header.
    data = _as_dict(get(spec, "data", nothing))
    vals = isnothing(data) ? nothing : _as_vec(get(data, "values", nothing))
    (vals isa AbstractVector && !isempty(vals)) || return  # named datasets / urls: can't densify here
    isvalidrow = rd -> all(f -> (v = get(rd, f, nothing); v !== nothing && !ismissing(v)), needfields)
    rowvals = Any[]
    colvals = Any[]
    for r in vals
        rd = _as_row(r)
        (isnothing(rd) || !isvalidrow(rd)) && continue
        haskey(rd, row_field) && !any(u -> isequal(u, rd[row_field]), rowvals) && push!(rowvals, rd[row_field])
        haskey(rd, col_field) && !any(u -> isequal(u, rd[col_field]), colvals) && push!(colvals, rd[col_field])
    end
    (isempty(rowvals) || isempty(colvals)) && return
    # Shared pad writer (also serves `_per_column_y_hconcat!`): valid
    # same-column donor clones at the column range corners, `__src` removed,
    # `__aov_pad` marked. Idempotent: pads are valid rows carrying the facet
    # fields, so a re-run counts their combos present and adds nothing.
    npads = _pad_sparse_hconcat_rows!(spec, col_field, row_field, colvals, needfields; rowvals=rowvals)
    npads > 0 || return
    _suppress_pad_marks!(spec)
    _merge_pad_details!(spec)
    return
end

# Generic recursive dict merge: a nested-Dict value merges key-by-key into the
# matching target Dict; every other value (strings, numbers, arrays) replaces.
# Used for the `config(config=…)` passthrough so a user overlay preserves the
# base config's other keys (no-truncate labelLimit defaults, font_scale sizes),
# and for raw `config(encoding=…)` channel overrides so a sub-Dict like
# `y.scale` adds to the auto-generated scale (e.g. `zero=false` on top of the
# `type=log` that `scales()` set) instead of replacing it wholesale. Same-key
# conflicts still resolve to the config value ("later config wins"); to drop an
# auto-generated key, set it to `nothing` (JSON null).
function _deep_merge_dict!(target::Dict, src::Dict)
    for (k, v) in src
        sk = string(k)
        tv = get(target, sk, nothing)
        vd = _as_dict(v)
        if !isnothing(vd) && tv isa Dict
            _deep_merge_dict!(tv, vd)
        else
            target[sk] = v
        end
    end
    return target
end

# The field def a facet operator holds for one facet channel: `facet.row` /
# `facet.column` of a grid, or the wrap's single-field `facet` (`_wrap_facet`).
# `nothing` when the operator has no such channel (a `facet` override on a grid).
function _facet_operator_channel(spec::Dict, ch::AbstractString)
    ch == "facet" && return _wrap_facet(spec)
    facet = _as_dict(get(spec, "facet", nothing))
    isnothing(facet) ? nothing : _as_dict(get(facet, ch, nothing))
end

# Recurse the merge into a child spec only when it's actually a Dict.
_merge_into_child!(args...) = nothing
_merge_into_child!(child::Dict, config_enc::Dict, settings) = _merge_encoding!(child, config_enc, settings)

# The keys of which Vega-Lite needs one to keep a channel, unless it counts rows
# (`aggregate = "count"`). It drops any other channel and logs `Dropping … from channel "y"
# since it does not contain any data field, datum, value, or signal.` on every render.
const _CHANNEL_SOURCE_KEYS = ("field", "datum", "value", "condition", "signal")

# Whether a channel override only adjusts a channel (`axis`, `scale`, `title`, …) and cannot
# draw one. A list (`tooltip`) or `nothing` (JSON null) is a whole channel of its own.
function _only_channel_settings(override)
    d = _as_dict(override)
    !isnothing(d) && !any(k -> haskey(d, k), _CHANNEL_SOURCE_KEYS) && get(d, "aggregate", nothing) != "count"
end

# Whether `spec` or a view inside it has the channel `ch`.
_has_channel(spec, ch) = _any_view(spec) do view
    enc = _as_dict(get(view, "encoding", nothing))
    !isnothing(enc) && !isnothing(get(enc, ch, nothing))
end

"""Merge raw `config(encoding=...)` overrides.

An override that only adjusts its channel (`y = (; axis = …)`) reaches the views that have the
channel, as the X/Y `scales` keys and the axis limits do: a `VLines` rule beside a scatter has
no `y`, and a field-less one makes Vega-Lite log a warning on every render (snag
`config-encoding-1f94e488`). `figure` lists the specs in which to look for the channel. When
none of them has it, the override is written all the same, so that Vega-Lite's warning still
names a misspelt or unused channel. An override that defines its channel reaches every view.

A top-level Vega-Lite facet operator *is* the facet encoding: `facet.row` /
`facet.column` for a grid, `facet` itself (its single-field form) for a
`layout=` wrap. Route the `row` / `column` / `facet` overrides there, and only
there: the operator's cells cannot facet again, so a field-less facet channel
in a sublayer's encoding is silently ignored by Vega-Lite, and AoV's scale model
(`_vl_scale_model!`) would read it as one more facet. A wrap drawn as a single
view keeps its facet in `encoding.facet`, which the `encoding` merge reaches.
"""
function _merge_encoding_config!(spec::Dict, config_enc::Dict; figure=(spec,))
    settings = [ch for (ch, override) in config_enc
                if _only_channel_settings(override) && any(s -> _has_channel(s, ch), figure)]
    _merge_encoding!(spec, config_enc, settings)
end

# `settings` names the overrides that reach only the views having their channel.
function _merge_encoding!(spec::Dict, config_enc::Dict, settings)
    if haskey(spec, "facet")
        for config_key in _FACET_ENCODING_CHANNELS
            haskey(config_enc, config_key) || continue
            target = _facet_operator_channel(spec, config_key)
            override = _as_dict(config_enc[config_key])
            !isnothing(target) && !isnothing(override) &&
                _deep_merge_dict!(target, override)
        end
        config_enc = Dict{String,Any}(k => v for (k, v) in config_enc
                                      if !(string(k) in _FACET_ENCODING_CHANNELS))
    end
    if haskey(spec, "encoding")
        enc = spec["encoding"]
        _deep_merge_dict!(enc, filter(((ch, _),) -> !(ch in settings) || !isnothing(get(enc, ch, nothing)),
                                      config_enc))
    end
    if haskey(spec, "layer")
        for sublayer in spec["layer"]
            _merge_into_child!(sublayer, config_enc, settings)
        end
    end
    if haskey(spec, "spec")
        _merge_into_child!(spec["spec"], config_enc, settings)
    end
end

# --- AoG scales / facet sugar (mirrors AlgebraOfGraphics.draw(spec, scales(...); facet=...)) ---

"""Translate an AoG scale transform function to a VL `scale` object, or `nothing` if unsupported."""
function _aog_scale_fn_to_vl(f)
    f === identity && return nothing
    f === log10 && return Dict{String,Any}("type" => "log")
    f === log2 && return Dict{String,Any}("type" => "log", "base" => 2)
    f === log && return Dict{String,Any}("type" => "log", "base" => ℯ)
    f === sqrt && return Dict{String,Any}("type" => "sqrt")
    f === symlog && return Dict{String,Any}("type" => "symlog")
    @warn "AlgebraOfVega: cannot translate scale function `$f` to a Vega-Lite scale; leaving axis untransformed. Supported: identity, log, log2, log10, sqrt, symlog." maxlog=1
    nothing
end

_aog_axis_key_to_vl_channel(k::Symbol) =
    k === :X ? "x" : k === :Y ? "y" : k === :Z ? "z" : nothing

# Per-channel scale options forwarded from a `scales(X=(; scale=..., nice=..., ...))`
# NamedTuple into the VL `encoding.<ch>.scale` dict. Maps Julia key → VL key.
# `constant` is the symlog linear-region half-width (VL default 1); it rides here
# like the other VL-side scale details (these keys are Vega-Lite-only — AoG's
# continuous X/Y/Z scale rejects them on the `sdraw`/Makie path).
const _SCALES_NT_FORWARD = (
    nice     = "nice",
    zero     = "zero",
    domain   = "domain",
    clamp    = "clamp",
    constant = "constant",
)

# The `scales(Y=…)` keys that take a value per facet panel, as a
# `Dict(<panel value> => value)` (`_scales_panel_y_scales`).
const _PANEL_Y_KEYS = (:scale, keys(_SCALES_NT_FORWARD)...)

"""Translate an AoG `Scales` object into a VL encoding-override dict (X/Y/Z scales only).

Per-channel kwargs forwarded into the VL `scale` dict:
- `scale` — translated via `_aog_scale_fn_to_vl` (log/log2/log10/sqrt/symlog/identity)
- `nice`, `zero`, `domain`, `clamp`, `constant` — passed through verbatim
  (`constant` tunes the `symlog` linear-region half-width)

`categories` is lowered separately (`_scales_axis_categories`), since it reaches only the
categorical encodings of its axis, and so is `label`, the axis title (`_scales_axis_titles`).
Channels with no forwardable kwargs are skipped (no `scale` key emitted).

A `Y` key whose value is a `Dict` is the per-panel form (`Dict(<panel value> => value)`,
`_scales_panel_y_scales`): it is left out here, since one shared facet encoding cannot
carry a value per panel, and the per-panel lowering gives each panel its own. The `Y`
keys given as plain values still reach every panel (todo `16z8s5l`: before, a `scale`
`Dict` left the whole `Y` axis out, so a shared `domain` or `nice` beside it was dropped).
A `Dict` on an `X` or `Z` key is an `ArgumentError`: only the Y scale is per panel."""
function _scales_to_encoding_override(sc::Scales)
    override = Dict{String,Any}()
    for (axis_key, props) in pairs(sc.dict)
        ch = _aog_axis_key_to_vl_channel(axis_key)
        isnothing(ch) && continue
        # An unknown key on a positional axis is almost always a misplaced
        # parenthesis (e.g. `scales(Y=(; scale=..., Col=(; categories=...)))`
        # puts the column scale INSIDE the Y NamedTuple and the column order
        # silently stays default). Warn once — never silently swallow.
        for k in keys(props)
            k in keys(_SCALES_NT_FORWARD) && continue
            k in (:scale, :categories, :label) && continue
            @warn "AlgebraOfVega: unknown `$axis_key` scale option `$k` — not a known scale/categories/label/nice/zero/domain/clamp/constant key. If you meant a facet order or per-column scale, check the parentheses (it must be a sibling of the `$axis_key=` argument, not inside its NamedTuple)." maxlog=1
        end
        for k in _PANEL_Y_KEYS
            (haskey(props, k) && props[k] isa AbstractDict) || continue
            axis_key === :Y && continue
            throw(ArgumentError("AlgebraOfVega: `scales($axis_key=(; $k=Dict(...)))` gives a value per facet " *
                "panel, which only the Y scale takes: each panel draws its own y axis, while the panels share " *
                "their x scale. Write one `$k` for `$axis_key`, or key the `Dict` on `scales(Y=…)`."))
        end
        vl_scale = Dict{String,Any}()
        scale_fn = get(props, :scale, nothing)
        # A Dict-valued key is the per-panel form: it can never go into one
        # shared facet encoding (every panel would take the LAST written
        # value). It is consumed by `_per_panel_y_concat!` instead, which
        # re-lowers the facet into one view per panel (snag
        # `mixed-log-and-li-a69d2f23`); the keys given as plain values stay
        # shared (todo `16z8s5l`).
        if !isnothing(scale_fn) && !(scale_fn isa AbstractDict)
            translated = _aog_scale_fn_to_vl(scale_fn)
            !isnothing(translated) && merge!(vl_scale, translated)
        end
        for (jl_key, vl_key) in pairs(_SCALES_NT_FORWARD)
            haskey(props, jl_key) || continue
            props[jl_key] isa AbstractDict && continue
            vl_scale[vl_key] = props[jl_key]
        end
        isempty(vl_scale) && continue
        override[ch] = Dict{String,Any}("scale" => vl_scale)
    end
    override
end

"""The `categories` of each X/Y scale, as `channel => (axis_key, values, labels)`.
Pairs keep their values in the domain and supply axis text separately.
A function-valued `categories` is an `ArgumentError`."""
function _scales_axis_categories(sc::Scales)
    out = Dict{String,Any}()
    for (axis_key, props) in pairs(sc.dict)
        ch = _aog_axis_key_to_vl_channel(axis_key)
        (isnothing(ch) || !haskey(props, :categories)) && continue
        cats = props[:categories]
        cats isa Function && throw(ArgumentError("AlgebraOfVega: the `$axis_key` scale's " *
            "`categories` is a function, which vdraw and vsave cannot apply to the data yet. " *
            "List the categories instead: `scales($axis_key=(; categories=[...]))`."))
        out[ch] = (axis_key, Any[c isa Pair ? first(c) : c for c in cats],
                   _axis_category_label_param(cats))
    end
    out
end

"""The axis title each X/Y scale's `label` gives, as `channel => title` (AoG's scale
`label`, which titles the axis in place of the mapping's label). `label=nothing` keeps the
mapping's, as in AoG."""
function _scales_axis_titles(sc::Scales)
    out = Dict{String,String}()
    for (axis_key, props) in pairs(sc.dict)
        ch = _aog_axis_key_to_vl_channel(axis_key)
        (isnothing(ch) || !haskey(props, :label)) && continue
        title = _axis_title_text("scales($axis_key=(; label=…))", props[:label])
        isnothing(title) || (out[ch] = title)
    end
    out
end

# An axis title as Vega-Lite writes it: a string, `""` hiding the title as an empty
# mapping label does (`mapping(:x => "")`). Any other value is written as `string`
# writes it, as a layer's `visual(...; label)` is (`_label_text`). A `Dict` would be a
# title per facet panel, which `config(facet=(; ylabels))` gives.
_axis_title_text(_, ::Nothing) = nothing
_axis_title_text(_, s::AbstractString) = String(s)
_axis_title_text(where, ::AbstractDict) = throw(ArgumentError(
    "AlgebraOfVega: `$where` is one axis title, a string. A title per facet panel is " *
    "`config(facet=(; ylabels=<column>))` or `xlabels=`, which titles each panel's axis " *
    "with that column's value."))
_axis_title_text(_, x) = string(x)

"""Title the `ch` axis (`"x"` or `"y"`) of `spec` with `title`, as AoG's scale `label` and
its axis attributes `xlabel`/`ylabel` do. Every `ch` encoding drawn through the axis's
scale (`_reads_scale`: an aggregate without a field, such as `histogram()`'s or
`frequency()`'s `count`, included) takes it. A second channel (`x2`/`y2`) that has a title
of its own takes it too, since Vega-Lite joins the differing titles of one axis with
commas; one without keeps none, so a later `config(encoding=…)` title on `x` alone stays
the whole title. A layer drawn without that axis gets none. A generated tooltip row of
the encoding's column that its old title named follows the new title, so the tooltip
still names the column as the axis does; an empty title hides the axis title and leaves
the tooltip's name."""
function _apply_axis_title!(spec::Dict, ch::String, title::String)
    _foreach_encoding_dict(spec) do enc
        for c in (ch, ch * "2")
            col = _as_dict(get(enc, c, nothing))
            (isnothing(col) || !_reads_scale(col)) && continue
            c == ch || haskey(col, "title") || continue
            old = get(col, "title", nothing)
            col["title"] = title
            c == ch && !isempty(title) && _retitle_tooltip_rows!(enc, get(col, "field", nothing), old, title)
        end
    end
    spec
end

function _retitle_tooltip_rows!(enc::Dict, field, old, title)
    field isa AbstractString || return
    tt = get(enc, "tooltip", nothing)
    rows = tt isa AbstractVector ? tt : tt isa AbstractDict ? (tt,) : ()
    for row in rows
        row isa AbstractDict && get(row, "field", nothing) == field || continue
        isequal(get(row, "title", old), old) && (row["title"] = title)
    end
end

# A constant Vega parameter constructs the lookup ONCE, not once per tick.
# Numeric object keys use Vega/JavaScript's own number spelling (1.0 -> "1").
# Other keys are prefixed, keeping numeric/string identities distinct and
# preventing special object keys such as __proto__ from changing the lookup.
function _axis_category_label_param(cats)
    entries = (; positive=String[], negative=String[], other=String[])
    for c in cats
        c isa Pair || continue
        value = first(c)
        numeric = value isa Real && !(value isa Bool)
        group = numeric ? (value < 0 ? :negative : :positive) : :other
        magnitude = numeric ? (value isa Integer ? abs(big(value)) : abs(value)) : nothing
        key = numeric ? _vl_json(magnitude) : _vl_json("#" * string(value))
        push!(entries[group], key * ":" * _vl_json(string(last(c))))
    end
    all(isempty, entries) && return nothing
    expr = "{" * join((string(k) * ":{" * join(v, ",") * "}" for (k, v) in pairs(entries)), ",") * "}"
    Dict{String,Any}("name" => "aov_axis_labels_" * bytes2hex(sha256(expr)), "expr" => expr)
end

function _axis_category_label_expr(param)
    lookup = param["name"] * "[isNumber(datum.value) ? (datum.value < 0 ? 'negative' : 'positive') : 'other']" *
        "[isNumber(datum.value) ? abs(datum.value) : '#' + datum.value]"
    "isValid($lookup) ? $lookup : datum.label"
end

# Finalize after automatic interaction and panel lowering. Value parameters
# live at the root of a Vega-Lite figure; emitting them while lowering scales
# would incorrectly suppress the automatic zoom/legend selections.
function _apply_axis_category_labels!(spec::Dict)
    params = get(spec, "params", Any[])
    names = Set(get(p, "name", nothing) for p in params)
    for ch in ("x", "y")
        _foreach_field_encoding(spec, ch) do enc
            param = pop!(enc, "_aovCategoryLabels", nothing)
            isnothing(param) && return
            axis = get(enc, "axis", nothing)
            expr = _axis_category_label_expr(param)
            axis isa Dict && get(axis, "labelExpr", nothing) == expr || return
            enc["_aovCategoryLabelExpr"] = expr
            param["name"] in names && return
            push!(get!(spec, "params", Any[]), param)
            push!(names, param["name"])
        end
    end
    spec
end

"""Merge each `scales(X/Y=(; categories))` into the categorical (nominal or ordinal)
encodings of its channel that carry a `field`: `scale.domain` lists the levels, so a level
no layer draws keeps its place on the axis, as in AlgebraOfGraphics, and `sort` lists them
in the same order. A layer without that channel (a `VLines` rule has no y) is left alone. A
channel whose field-bearing encodings are all continuous is an `ArgumentError`, as
AlgebraOfGraphics rejects `categories` on a continuous scale; a figure with no such
encoding at all is left alone (snag `categorical-y-sc-55ea6237`)."""
function _merge_axis_categories!(spec::Dict, cats::Dict)
    for (ch, (axis_key, values, labels)) in cats
        fields = (; categorical=String[], continuous=String[])
        _foreach_field_encoding(spec, ch) do enc
            kind = _color_kind(enc)  # the scale kind of any channel, not only colour
            push!(fields[kind], string(enc["field"]))
            kind === :categorical || return
            _deep_merge_dict!(enc, Dict{String,Any}("scale" => Dict{String,Any}("domain" => copy(values))))
            enc["sort"] = copy(values)
            previous = get(enc, "_aovCategoryLabels", nothing)
            previous_expr = isnothing(previous) ? get(enc, "_aovCategoryLabelExpr", nothing) :
                _axis_category_label_expr(previous)
            current_axis = get(enc, "axis", nothing)
            owned = current_axis isa Dict && !isnothing(previous_expr) &&
                get(current_axis, "labelExpr", nothing) == previous_expr
            if isnothing(labels) && owned
                delete!(current_axis, "labelExpr")
                pop!(enc, "_aovCategoryLabels", nothing)
                pop!(enc, "_aovCategoryLabelExpr", nothing)
            elseif !isnothing(labels) && get(enc, "axis", Dict()) !== nothing
                axis = get!(enc, "axis", Dict{String,Any}())
                # Positional scales run after raw encoding overrides. Replace
                # our earlier sugar, while preserving an authored expression.
                if !haskey(axis, "labelExpr") || owned
                    axis["labelExpr"] = _axis_category_label_expr(labels)
                    enc["_aovCategoryLabels"] = labels
                end
            end
        end
        (isempty(fields.categorical) && !isempty(fields.continuous)) || continue
        names = unique(fields.continuous)
        throw(ArgumentError("AlgebraOfVega: the `$axis_key` scale attribute `categories` " *
            "takes a categorical (nominal or ordinal) axis, but the $ch " *
            (length(names) == 1 ? "field " : "fields ") * join(("`$n`" for n in names), ", ") *
            (length(names) == 1 ? " is" : " are") * " continuous (quantitative or temporal); " *
            "AlgebraOfGraphics rejects it there too. Set a numeric axis's range with " *
            "`scales($axis_key=(; domain=(lo, hi)))`, or map the numbers with `=> nonnumeric` " *
            "to place them as categories."))
    end
end

"""The Y scale each facet panel takes for itself, as `panel value => Vega-Lite scale`,
or `nothing` when no `scales(Y=…)` key is given per panel.

Any key of `_PANEL_Y_KEYS` may be a `Dict(<panel value> => value)`:
`scales(Y=(; scale=Dict("Cmax (ng/mL)" => log10), domain=Dict("Ctrough (ng/mL)" =>
(0.3, 3e5)), clamp=Dict("Ctrough (ng/mL)" => true)))` gives the Cmax panel a log scale
and the Ctrough panel a fixed domain whose out-of-range values are drawn at its edge. A
panel's entries from every key merge into its one scale; a panel no `Dict` lists keeps
the shared Y scale (with its own fitted domain under independent panel scales). `scale`
values are translated through `_aog_scale_fn_to_vl` (an unsupported function warns there
and drops that panel's entry; `identity` lists nothing). A `domain` is two values, written
as a tuple or vector; a Vega-Lite domain object is a NamedTuple (`(; unionWith=[0, 100])`),
since a `Dict` is the per-panel form. Keys given as plain values are shared
(`_scales_to_encoding_override`)."""
function _scales_panel_y_scales(sc::Scales)
    props = get(sc.dict, :Y, nothing)
    isnothing(props) && return nothing
    out = Dict{Any,Any}()
    for k in _PANEL_Y_KEYS
        haskey(props, k) || continue
        d = props[k]
        d isa AbstractDict || continue
        for (panel, v) in d
            entry = k === :scale ? _aog_scale_fn_to_vl(v) :
                Dict{String,Any}(_SCALES_NT_FORWARD[k] => _panel_scale_value(k, panel, v))
            isnothing(entry) && continue
            merge!(get!(Dict{String,Any}, out, panel), entry)
        end
    end
    isempty(out) ? nothing : out
end

# One panel's value of a per-panel Y key: a `domain` is a tuple or vector of two
# (or, piecewise, more) values, written as a Vega-Lite array, or a NamedTuple
# Vega-Lite domain object; anything else is an `ArgumentError` naming the panel.
# Other keys pass as written, as the shared keys do.
function _panel_scale_value(k::Symbol, panel, v)
    k === :domain || return v
    v isa NamedTuple && return v
    (v isa Union{Tuple,AbstractVector} && length(v) >= 2) && return Any[v...]
    throw(ArgumentError("AlgebraOfVega: the per-panel Y `domain` of panel $(repr(panel)) is $(repr(v)); " *
        "give each panel two values, as in `scales(Y=(; domain=Dict($(repr(panel)) => (lo, hi))))`."))
end

# Vega-Lite filter literals: quote strings (escaping embedded quotes), emit
# numbers/booleans bare, `null` for `nothing`.
function _vl_filter_literal(v)
    v isa AbstractString && return "'" * replace(string(v), "'" => "\\'") * "'"
    isnothing(v) && return "null"
    v isa Bool && return v ? "true" : "false"
    v isa Real && return string(v)
    return "'" * replace(string(v), "'" => "\\'") * "'"
end

# Column-facet values in draw order: the explicit `sort` array wins, otherwise
# first-appearance order over the hoisted top-level data.
function _facet_column_values(spec::Dict, coldef::Dict)
    srt = get(coldef, "sort", nothing)
    srt isa AbstractVector && !isempty(srt) && return collect(srt)
    field = _vl_field_name(get(coldef, "field", nothing))
    isnothing(field) && return String[]
    data = _as_dict(get(spec, "data", nothing))
    vals = isnothing(data) ? nothing : get(data, "values", nothing)
    vals isa AbstractVector || return String[]
    seen = Any[]
    for r in vals
        rd = _as_row(r)
        isnothing(rd) && continue
        haskey(rd, field) || continue
        v = rd[field]
        v in seen || push!(seen, v)
    end
    seen
end

# Merge a per-column VL `scale` dict into every field-bearing Y encoding of a
# spec tree (sublayer arrays + nested facet specs), mirroring the scoping rule
# of `_merge_color_scale!`: field-less Y encodings are left alone.
function _merge_column_y_scale!(spec, yscale::Dict)
    d = _as_dict(spec)
    isnothing(d) && return
    enc = _as_dict(get(d, "encoding", nothing))
    if !isnothing(enc)
        y = _as_dict(get(enc, "y", nothing))
        if !isnothing(y) && haskey(y, "field")
            # An owned copy per encoding: a panel's `domain` array must not be
            # shared between its layers, which later passes extend in place.
            existing = get!(y, "scale", Dict{String,Any}())
            existing isa Dict ? merge!(existing, deepcopy(yscale)) : (y["scale"] = deepcopy(yscale))
        end
    end
    layers = get(d, "layer", nothing)
    layers isa AbstractVector && for sub in layers
        _merge_column_y_scale!(sub, yscale)
    end
    _merge_column_y_scale!(get(d, "spec", nothing), yscale)
    return
end

# Header-label text for a column-facet VALUE, matching what the facet operator
# renders for the same value: strings pass through, whole-number floats print
# JS-style (`"20"`, not `"20.0"`), booleans/nulls print JS-style.
function _vl_header_label(v)
    v isa AbstractString && return string(v)
    v isa Bool && return v ? "true" : "false"
    (isnothing(v) || ismissing(v)) && return "null"
    if v isa Real
        f = Float64(v)
        isinteger(v) && abs(f) < 1e15 && return string(Int64(f))
        return string(v)
    end
    return string(v)
end

# Map VL `header` label/title props onto the equivalent `title` props
# (`labelFontSize` → `fontSize`, `titleFontWeight` → `fontWeight`, …) so
# per-column titles honor the column def's header config. `labelExpr`,
# `format`, and `labelPadding` have no title equivalent — titles are static
# text, not data-driven marks — and are skipped, as are the `labels` toggle
# and the bare `title` text key (both handled by the caller).
function _map_header_props!(title::Dict, header, prefix::String)
    header isa Dict || return title
    for (k, v) in header
        ks = string(k)
        ks == "labels" && continue
        startswith(ks, prefix) || continue
        rest = ks[length(prefix)+1:end]
        isempty(rest) && continue
        prop = string(lowercase(first(rest))) * (length(rest) > 1 ? rest[2:end] : "")
        prop in ("expr", "format", "formatType", "padding") && continue
        title[prop] = v
    end
    title
end

# Marker field on pad rows (see `_pad_sparse_hconcat_rows!`). Pads carry no
# `__src`, so every hoisted sublayer filter drops them and real pipelines
# stay pristine; they surface only in the hidden bounds sublayer
# (`_add_pad_bounds_sublayer!`) and in filter-less units, where their marks
# are suppressed (`_merge_pad_condition!`, plus a `detail` carry-through on
# composite marks — `_merge_pad_details!`).
const _AOV_PAD_FIELD = "__aov_pad"

"""Append one pad row per missing (row, column) combo to the shared dataset so
every hconcat child facets the full row domain. Returns the pads added.

Each child filters the shared dataset to ITS column before faceting, so a
column missing a row value packs its remaining rows from the top beside the
wrong (first-view) labels. A pad is a donor clone with the facet fields set,
`__src` REMOVED, and `__aov_pad: true`. Measures stay VALID and SAME-COLUMN:
a nulled measure is dropped before faceting in single-layer specs and
materializes no cell (render-verified against vl-convert 1.9.0), and the pad
enters the hidden bounds sublayer's scale domains, which must stay
in-distribution (pad values ⊆ real values ⇒ shared domains bit-identical).

Two things pads are NOT, both render-verified:
- NOT `transform` guard filters: layer transforms hoist above the facet in
  single-layer specs, removing the pad before the facet domain is computed.
- NOT cross-column donors (see above). Combos in wholly-empty
  (sort-listed, dataless) columns are skipped for the same reason — that
  child keeps its title-only rendering, matching the facet form.

Each missing combo gets TWO pads at the diagonal corners of the column's
x/y range (min,min) and (max,max) over `needfields` (the bounds sublayer's
x/y): a single-datum cell domain renders a one-label axis whose missing
label overhang shrinks that child's row pitch (5px/row), while a spanned
domain renders full top-and-bottom labels and identical pitch
(render-verified on vl-convert 1.9.0). Ranges prefer same-column rows
carrying the fields, else any rows carrying them (a ragged column's empty
cells then show the donor column's range — aligned, documented); when no
range is computable (unorderable or single-point columns) a single pad is
emitted, which still fixes cell existence while pitch may drift.

Pass `rowvals` to pad a caller-derived row set: the facet densifier passes
the values of VALID rows only (null-measure rows are dropped before
faceting, so their values own no slot and must not invent headers); the
default derives the union over all rows (hconcat cross-child alignment needs
every value shared).

Skips (returning 0) when the dataset is not an inline `values` vector: the
combos are unknowable there, so that corner keeps its pre-fix behaviour
rather than gaining a new error."""
function _pad_sparse_hconcat_rows!(spec::Dict, colfield::String, rowfield::String, colvals::AbstractVector,
        needfields::AbstractVector{<:AbstractString}=String[]; rowvals::Union{Nothing,AbstractVector}=nothing)
    data = _as_dict(get(spec, "data", nothing))
    vals = isnothing(data) ? nothing : _as_vec(get(data, "values", nothing))
    (vals isa AbstractVector && !isempty(vals)) || return 0
    rows = AbstractDict[]
    for r in vals
        rd = _as_row(r)
        isnothing(rd) || push!(rows, rd)
    end
    isempty(rows) && return 0
    # Union over ALL rows (valid or not): alignment requires every row value
    # shared across children, even one whose column data is all null (its
    # cells render empty; the facet form hides globally-null values instead
    # in single-layer specs — inherent to the alignment requirement).
    # `_densify_facet_sort!` overrides via `rowvals=` with the valid-rows
    # union instead (a null-only value owns no facet slot there).
    _rowvals = rowvals
    if isnothing(_rowvals)
        _rowvals = Any[]
        for rd in rows
            haskey(rd, rowfield) || continue
            v = rd[rowfield]
            any(u -> isequal(u, v), _rowvals) || push!(_rowvals, v)
        end
    end
    # Validity-aware presence: a row covers its combo only when its
    # bounds-measure values are valid. Real rows can carry null measures, and
    # in single-layer specs Vega-Lite drops those before faceting, so they
    # materialize no cell and must not suppress pads. (In multi-layer specs
    # they partition but populate nothing; pads still own the cell either
    # way.)
    present = Tuple{Any,Any}[]
    for rd in rows
        (haskey(rd, rowfield) && haskey(rd, colfield)) || continue
        all(f -> (v = get(rd, f, nothing); v !== nothing && !ismissing(v)), needfields) || continue
        push!(present, (rd[rowfield], rd[colfield]))
    end
    hasfields(rd) = all(f -> haskey(rd, f), needfields)
    npads = 0
    for cv in colvals
        colrows = [rd for rd in rows if haskey(rd, colfield) && isequal(rd[colfield], cv)]
        isempty(colrows) && continue
        donor = nothing
        for rd in colrows
            hasfields(rd) && (donor = rd; break)
        end
        isnothing(donor) && (donor = colrows[1])
        rangerows = [rd for rd in colrows if hasfields(rd)]
        if isempty(rangerows)
            rangerows = [rd for rd in rows if hasfields(rd)]
            if !isempty(rangerows) && (isnothing(donor) || !hasfields(donor))
                donor = rangerows[1]
            end
        end
        corners = _pad_range_corners(rangerows, needfields)
        for rv in _rowvals
            any(p -> isequal(p[1], rv) && isequal(p[2], cv), present) && continue
            if isnothing(corners)
                push!(vals, _pad_row(donor, rowfield, rv, colfield, cv, nothing))
                npads += 1
            else
                (lo, hi) = corners
                push!(vals, _pad_row(donor, rowfield, rv, colfield, cv, lo))
                push!(vals, _pad_row(donor, rowfield, rv, colfield, cv, hi))
                npads += 2
            end
        end
    end
    return npads
end

"""One pad row: donor clone with facet fields set, `__src` removed, marker
set, and `corner` (field => value overwrites, or `nothing`) applied."""
function _pad_row(donor::AbstractDict, rowfield::String, rv, colfield::String, cv, corner)
    pad = _Row(donor)
    pad[rowfield] = rv
    pad[colfield] = cv
    delete!(pad, "__src")
    pad[_AOV_PAD_FIELD] = true
    if !isnothing(corner)
        for (f, v) in corner
            pad[f] = v
        end
    end
    return pad
end

"""Column values that received `__aov_pad` rows (see `_pad_sparse_hconcat_rows!`).
Read back from the shared dataset so the child loop can mount pad machinery
only on padded children (snag `per-column-y-pad-0c9e8b2a`)."""
function _padded_hconcat_columns(spec::Dict, colfield::String)
    data = _as_dict(get(spec, "data", nothing))
    vals = isnothing(data) ? nothing : _as_vec(get(data, "values", nothing))
    isnothing(vals) && return Any[]
    out = Any[]
    for r in vals
        rd = _as_row(r)
        isnothing(rd) && continue
        get(rd, _AOV_PAD_FIELD, false) === true || continue
        haskey(rd, colfield) || continue
        v = rd[colfield]
        any(u -> isequal(u, v), out) || push!(out, v)
    end
    return out
end

"""Diagonal range corners over `needfields` for `rangerows`: `((min...),
(max...))` as field => value pairs, or `nothing` when no range is computable
(fewer than two fields, no valid values, unorderable values, or a single
point — the single-pad fallback then still fixes cell existence)."""
function _pad_range_corners(rangerows::AbstractVector, needfields::AbstractVector{<:AbstractString})
    length(needfields) >= 2 || return nothing
    isempty(rangerows) && return nothing
    lo = Pair{String,Any}[]
    hi = Pair{String,Any}[]
    try
        for f in needfields[1:2]
            vs = Any[]
            for rd in rangerows
                v = get(rd, f, nothing)
                (v === nothing || ismissing(v)) && continue
                push!(vs, v)
            end
            isempty(vs) && return nothing
            push!(lo, f => minimum(vs))
            push!(hi, f => maximum(vs))
        end
    catch e
        e isa InterruptException && rethrow()
        return nothing
    end
    all(i -> isequal(lo[i].second, hi[i].second), eachindex(lo)) && return nothing
    return (lo, hi)
end

"""Add one hidden point sublayer that equalizes facet-cell bounds across
sparse and complete columns. Returns the x/y fields it encodes (for donor
selection), or `nothing` when no sublayer carries both (then pads still fix
cell existence, but pitch may drift — only HLines/VLines-only figures).

Why a sublayer: an invisible FULL-geometry mark contributes full cell bounds
(render-verified: identical row pitch to complete columns), while a
zero-geometry mark measurably shrinks its child's pitch (5px/row). The bounds
sublayer plots the same x/y as the first x/y sublayer (verbatim defs minus
title/axis, so scales — including per-child log/linear types merged later —
match exactly). It draws NOTHING, twice over (snag `per-column-y-pad-0c9e8b2a`):
a pad-filter transform restricts its data to pad rows (pads carry no `__src`,
so a `__src` filter cannot select them — the marker field is the selector;
real rows never reach its marks, so real cells carry zero marks and stay
hover-immune), and `opacity: {condition: pad → 0, value: 0}` hides every mark
unconditionally (a condition-only opacity falls back to the default for
non-matching rows — the phantom-points bug). It carries no tooltip (hovering
it shows nothing) and no color/size encodings (legend/selection immune). Unlike
a guard on a real unit, the pad filter is safe here: it sits on an auxiliary
sublayer inside an operator-facet child, so it filters per-cell AFTER faceting
instead of hoisting above it."""
function _add_pad_bounds_sublayer!(inner::Dict)
    layers = _as_vec(get(inner, "layer", nothing))
    isnothing(layers) && return nothing
    found = _pad_bounds_xy_defs(inner)
    isnothing(found) && return nothing
    x, y = found
    xdef = Dict{String,Any}(x)
    ydef = Dict{String,Any}(y)
    delete!(xdef, "title")
    delete!(xdef, "axis")
    delete!(ydef, "title")
    delete!(ydef, "axis")
    cond = Dict{String,Any}("test" => "datum.$(_AOV_PAD_FIELD)", "value" => 0)
    push!(layers, Dict{String,Any}(
        "mark" => Dict{String,Any}("type" => "point"),
        "encoding" => Dict{String,Any}(
            "x" => xdef, "y" => ydef,
            "opacity" => Dict{String,Any}("condition" => cond, "value" => 0)),
        "transform" => Any[Dict{String,Any}("filter" => "datum.$(_AOV_PAD_FIELD)")]))
    return String[string(x["field"]), string(y["field"])]
end

"""First x/y channel def pair (verbatim dicts) among `inner`'s sublayers, or
`nothing`. Read-only field source for pad donor selection (see call site)."""
function _pad_bounds_xy_defs(inner::Dict)
    layers = _as_vec(get(inner, "layer", nothing))
    isnothing(layers) && return nothing
    for sub in layers
        d = _as_dict(sub)
        isnothing(d) && continue
        enc = _as_dict(get(d, "encoding", nothing))
        isnothing(enc) && continue
        x = _as_dict(get(enc, "x", nothing))
        y = _as_dict(get(enc, "y", nothing))
        (isnothing(x) || isnothing(y)) && continue
        (haskey(x, "field") && haskey(y, "field")) || continue
        return (x, y)
    end
    return nothing
end

"""Merge pad-suppression conditions into filter-less unit sublayers (single-
layer units and any unit without a `__src` filter — pads flow into those,
since nothing drops them). Sublayers WITH a `__src` filter are untouched.

Each of `opacity`, `size`, and `strokeWidth` gets `{condition: {test:
"datum.__aov_pad", value: 0}}`, merged to preserve whatever the unit already
carries (a missing channel gains a bare condition, which falls back to the
mark value or Vega-Lite default for real rows — verified; an existing
condition is demoted behind the pad test, which must match first). Opacity 0
hides the mark in every renderer; size 0 removes point / bar / text / rule
geometry and strokeWidth 0 covers ticks (unhoverable, so no ghost tooltips —
which is why array tooltips need no condition of their own). Cell bounds come
from the bounds sublayer, so zeroing geometry here costs no pitch. Runs only
when pads were added."""
function _suppress_pad_marks!(node)
    d = _as_dict(node)
    isnothing(d) && return
    layers = get(d, "layer", nothing)
    layers isa AbstractVector && for sub in layers
        _suppress_pad_marks!(sub)
    end
    _suppress_pad_marks!(get(d, "spec", nothing))
    if !(layers isa AbstractVector) && isnothing(_as_dict(get(d, "spec", nothing)))
        # Runs before the bounds sublayer is added (see call site), so the
        # bounds sublayer — whose geometry must stay full — is never visited.
        _sublayer_has_src_filter(d) && return
        enc = _as_dict(get(d, "encoding", nothing))
        isnothing(enc) && return
        for ch in ("opacity", "size", "strokeWidth")
            _merge_pad_condition!(enc, ch)
        end
    end
    return
end

function _sublayer_has_src_filter(sublayer::Dict)
    ts = _as_vec(get(sublayer, "transform", nothing))
    isnothing(ts) && return false
    for t in ts
        td = _as_dict(t)
        isnothing(td) && continue
        f = get(td, "filter", nothing)
        f isa AbstractString && occursin("datum.__src", f) && return true
    end
    return false
end

function _merge_pad_condition!(enc::Dict, channel::String)
    cond = Dict{String,Any}("test" => "datum.$(_AOV_PAD_FIELD)", "value" => 0)
    haskey(enc, channel) || (enc[channel] = Dict{String,Any}("condition" => cond); return)
    existing = _as_dict(enc[channel])
    if isnothing(existing)
        # Shorthand value (e.g. `"opacity": 0.5`): keep it as the else-branch.
        enc[channel] = Dict{String,Any}("value" => enc[channel], "condition" => cond)
        return
    end
    # Widen user-supplied dicts: a raw `encoding=Dict("opacity" =>
    # Dict("value" => 0.5))` arrives as `Dict{String,Float64}` (possibly with
    # `Symbol` keys), and merging a `"condition"` Dict into it throws. The
    # widened copy serializes identically (JSON ignores Julia types).
    if !(existing isa Dict{String,Any})
        existing = Dict{String,Any}(string(k) => v for (k, v) in existing)
        enc[channel] = existing
    end
    haskey(existing, "condition") || (existing["condition"] = cond; return)
    cur = existing["condition"]
    if cur isa AbstractVector
        any(c -> _as_dict(c) isa Dict && get(_as_dict(c), "test", nothing) == cond["test"], cur) && return
        if !(cur isa Vector{Any})
            cur = Vector{Any}(cur)
            existing["condition"] = cur
        end
        pushfirst!(cur, cond)
    else
        existing["condition"] = Any[cond, cur]
    end
    return
end

# Whether a VL `resolve` gives the y scale its own domain per facet cell.
_independent_y(resolve::Dict) = _independent_y_scale(get(resolve, "scale", nothing))
_independent_y(_) = false
_independent_y_scale(scale::Dict) = get(scale, "y", nothing) == "independent"
_independent_y_scale(_) = false

# Single-view `col=`/`row=`/`layout=` specs carry the facet at the encoding
# level: rebuild them in the operator form (`facet` + `spec.layer`), which the
# per-panel Y lowerings take. Every view-level key moves into the view: the
# concat they build keeps only figure-level keys, so one left on top is
# silently dropped. `_aovLegend` is the legend pass's undo record; without it
# a re-run (the positional `Scales` form) could not clear its first pass.
# Per-cell width/height belong on the operator's inner spec. A wrap
# (`encoding.facet`) becomes the operator's `facet` itself, its `columns`
# kept on it (`_wrap_columns` reads either place). Returns the facet, or
# `nothing` for a spec with neither form.
function _operator_facet_form!(spec::Dict)
    facet = _as_dict(get(spec, "facet", nothing))
    isnothing(facet) || return facet
    enc = _as_dict(get(spec, "encoding", nothing))
    (isnothing(enc) || !any(ch -> haskey(enc, ch), ("column", "row", "facet"))) && return nothing
    unit = Dict{String,Any}()
    for k in ("mark", "encoding", "transform", "params", "projection", "_aovLegend")
        haskey(spec, k) && (unit[k] = pop!(spec, k))
    end
    inner = Dict{String,Any}("layer" => Any[unit])
    for k in ("width", "height")
        haskey(spec, k) && (inner[k] = pop!(spec, k))
    end
    uenc = _as_dict(unit["encoding"])
    facet = Dict{String,Any}()
    for ch in ("column", "row")
        haskey(uenc, ch) && (facet[ch] = pop!(uenc, ch))
    end
    haskey(uenc, "facet") && (facet = _as_dict(pop!(uenc, "facet")))
    spec["facet"] = facet
    spec["spec"] = inner
    haskey(spec, "data") || (spec["data"] = Dict{String,Any}("values" => Any[]))
    facet
end

"""Re-lower a single-facet spec into an `hconcat` of per-column facet views so
every column-facet VALUE can carry its own Y scale type.

Vega-Lite's facet operator shares ONE encoding across all columns — the scale
TYPE cannot differ per column. The only VL shape that can is a concat of one
faceted view per column, each with its own inner scale and a row facet. Rows
stay aligned because the shared dataset is padded with two fillers per
missing (row, column) combo (diagonal range corners —
`_pad_sparse_hconcat_rows!`), so every view facets the same full row domain —
a cell without data renders empty, never packed. Only children whose column
received pads carry the hidden bounds sublayer; complete children keep their
exact unpadded shape (snag `per-column-y-pad-0c9e8b2a`). Each child also
facets its one filtered column value through a headerless column facet, so it
is a facet view with or without a row facet and keeps the column field as a
declared partition (cross-source broadcast, picker row remaps).

`ycols` maps column VALUES (as they appear in the data) to VL `scale` dicts
(from `_scales_panel_y_scales`). Unlisted columns keep the shared encoding's
existing scale (linear by default).

Requires the operator-facet shape `layers_to_vl` emits: top-level `facet` with a
field-bearing `column` channel and `spec.layer` sublayers over one hoisted
top-level dataset. Anything else is a loud error — a silent fallback would
plot every column with the wrong scale type.

Top-level residue of the facet form (`resolve`, select-filter transforms) moves
into each child; top-level `params`, `config` and `_aov` stay on the concat,
where VL applies them to every view. The facet form's column chrome is
preserved, not dropped: each child gets its column VALUE as a facet-header-
styled title (10px regular, honoring the column def's header label config),
and the column field title sits once on the concat (11px bold; as `subtitle`
when the figure already carries its own title, which is never clobbered).
VL header suppression is honored: `header: null` drops both, `labels: false`
drops the child titles, and a null channel/header title drops the concat
title."""
function _per_column_y_hconcat!(spec::Dict, ycols::Dict)
    facet = _operator_facet_form!(spec)
    isnothing(facet) && error("AlgebraOfVega: per-column Y scales (`scales(Y=(; scale=Dict(...)))`) need a faceted spec with a column facet; this spec has no facet.")
    coldef = _as_dict(get(facet, "column", nothing))
    if isnothing(coldef) || !haskey(coldef, "field")
        error("AlgebraOfVega: per-column Y scales need a column facet (mapping col=...); this spec only facets by row/layout.")
    end
    inner = _as_dict(get(spec, "spec", nothing))
    if isnothing(inner) || !haskey(inner, "layer")
        error("AlgebraOfVega: per-column Y scales need the multi-layer faceted form (one `+`-composed spec with facet rows); single-layer `col=` specs keep one shared encoding and cannot vary the scale type per column.")
    end
    colfield = _vl_field_name(coldef["field"])
    rowdef = _as_dict(get(facet, "row", nothing))

    chrome = _panel_chrome(spec, coldef, colfield)

    colvals = _facet_column_values(spec, coldef)
    isempty(colvals) && error("AlgebraOfVega: per-column Y scales found no values for column facet field `$colfield`.")

    # Pad sparse row sets BEFORE building children: every child facets the
    # shared dataset through its own column filter, so without fillers for
    # each missing (row, column) combo a sparse column packs its rows from
    # the top beside the wrong first-view labels (snag
    # `per-column-y-sca-ad6baf40`). Complete cross-products pad nothing.
    # Pad machinery (suppression + the hidden bounds sublayer) rides ONLY the
    # children whose column actually received pads (snag
    # `per-column-y-pad-0c9e8b2a`): complete children keep their exact
    # unpadded shape, so real data there renders pixel-identical.
    rowfield = isnothing(rowdef) ? nothing : _vl_field_name(get(rowdef, "field", nothing))
    padded_cols = Any[]
    if rowfield isa AbstractString
        xydefs = _pad_bounds_xy_defs(inner)
        needfields = isnothing(xydefs) ? String[] :
            String[_vl_field_name(xydefs[1]["field"]), _vl_field_name(xydefs[2]["field"])]
        npads = _pad_sparse_hconcat_rows!(spec, colfield, rowfield, colvals, needfields)
        if npads > 0
            padded_cols = _padded_hconcat_columns(spec, colfield)
        end
    end

    # Top-level state that must survive onto every child / the concat.
    resolve = _as_dict(get(spec, "resolve", nothing))
    select_transforms = _as_vec(get(spec, "transform", nothing))
    children = Any[]
    for (i, v) in enumerate(colvals)
        child = Dict{String,Any}()
        # Every child facets its already-filtered column value (one cell)
        # through a headerless column facet, so it is a facet view with or
        # without a row facet (a `spec` with no `facet` beside it is not valid
        # Vega-Lite), and the column field stays a declared partition: the
        # cross-source broadcast replicates a layer that lacks it across every
        # column, and a picker row-clear leaves the valid col-only shape.
        child["facet"] = Dict{String,Any}("column" => Dict{String,Any}(
            "field" => colfield, "type" => get(coldef, "type", "nominal"),
            "header" => nothing))
        # The row facet moves into each view; later views drop the row header
        # (labels would repeat per column — never-truncate never-means-repeat).
        # Suppression is sound: padding above keeps every child's row domain
        # complete, so the first view's labels stay true for every column.
        if !isnothing(rowdef)
            rd = deepcopy(rowdef)
            i > 1 && (rd["header"] = nothing)
            child["facet"]["row"] = rd
        end
        child_inner = deepcopy(inner)
        if any(p -> isequal(p, v), padded_cols)
            # Suppress first (filter-less units only), then add the bounds
            # sublayer — order matters: suppression must not visit it (its
            # size-0 geometry would defeat the pitch equalization). The
            # `detail` carry-through rides alongside suppression: composite
            # units aggregate per group, so without it the pad conditions
            # never match and the pad mark renders a visible sliver (snag
            # `hconcat-pads-mis-96d5cb25`).
            _suppress_pad_marks!(child_inner)
            _merge_pad_details!(child_inner)
            _add_pad_bounds_sublayer!(child_inner)
        end
        yscale = get(ycols, v, nothing)
        isnothing(yscale) || _merge_column_y_scale!(child_inner, yscale)
        child["spec"] = child_inner
        # The column facet becomes a child-level filter (applies before the
        # row facet and every sublayer transform).
        ctransforms = Any[Dict{String,Any}(
            "filter" => "$(_vl_key_expr(colfield)) === $(_vl_filter_literal(v))")]
        if !isnothing(select_transforms)
            append!(ctransforms, deepcopy(select_transforms))
        end
        child["transform"] = ctransforms
        if !isnothing(resolve)
            child["resolve"] = deepcopy(resolve)
        end
        # Vega-Lite lays a row-only facet with an independent y scale out
        # unaligned (`align: "none"`), but defaults a row × column facet to
        # `"all"`, which re-spaces the row bands to the tallest axis extent.
        # Pin the row-only layout so the column facet changes no pixel.
        if !isnothing(rowdef) && _independent_y(resolve)
            child["align"] = "none"
        end
        chrome.labels_off || (child["title"] = _panel_header_title(_vl_header_label(v), chrome, "label"))
        push!(children, child)
    end

    # The columns keep one x zoom unless the facet unlinked x; each column's
    # own y scale zooms on its own.
    _name_panel_zooms!(children, _facet_x_independent(spec) ? () : ("x",))
    newspec = Dict{String,Any}(
        "\$schema" => VL_SCHEMA,
        "hconcat" => children,
    )
    haskey(spec, "spacing") && (newspec["spacing"] = spec["spacing"])
    _finish_panel_concat!(spec, newspec, chrome;
        aov=("nFacetCols" => length(children), _panel_order(coldef, colfield, colvals)...))
end

# The facet channel a per-panel Y scale `Dict` is keyed by: the column facet
# when the figure has one (as before), else the row facet, else the wrap
# facet (`layout=`).
function _per_panel_y_channel(spec::Dict)
    facet = _as_dict(get(spec, "facet", nothing))
    enc = _as_dict(get(spec, "encoding", nothing))
    has(ch) = (d = isnothing(facet) ? nothing : _as_dict(get(facet, ch, nothing)); !isnothing(d) && haskey(d, "field")) ||
        (e = isnothing(enc) ? nothing : _as_dict(get(enc, ch, nothing)); !isnothing(e) && haskey(e, "field"))
    has("column") && return :column
    has("row") && return :row
    (!isnothing(facet) && haskey(facet, "field")) || has("facet") ? :wrap : nothing
end

"""Give each facet panel the Y scale `scales(Y=(; scale=Dict(<panel value> =>
log10, …), domain=Dict(…), clamp=Dict(…)))` lists for it (its type, domain,
clamp, `nice`, `zero` or `constant`; `_scales_panel_y_scales`): keyed by the
column facet's values when the figure has one (`_per_column_y_hconcat!`), else
by the row facet's (`_per_row_y_vconcat!`), else by the wrap facet's
(`layout=`, `_per_wrap_y_concat!`). Unlisted panels keep the shared Y scale."""
function _per_panel_y_concat!(spec::Dict, yscales::Dict)
    ch = _per_panel_y_channel(spec)
    ch === :column && return _per_column_y_hconcat!(spec, yscales)
    ch === :row && return _per_row_y_vconcat!(spec, yscales)
    ch === :wrap && return _per_wrap_y_concat!(spec, yscales)
    throw(ArgumentError("AlgebraOfVega: a per-panel Y scale (`scales(Y=(; scale=Dict(<panel> => log10)))`, " *
        "or a `domain`, `clamp`, `nice`, `zero` or `constant` given as a `Dict`) " *
        "keys the scale by the value of a facet (`row=`, `col=` or `layout=`), and this figure has no facet. " *
        "For one Y scale write the value itself, as in `scales(Y=(; scale=log10, domain=(lo, hi)))`."))
end

# The facet chrome a per-panel lowering keeps from the facet channel `def`:
# whether the panel titles (header labels) and the facet field's title are
# drawn, that title's text, and the header configs that style them (the spec's
# `config.header`, so `font_scale` applies, then the channel's own `header`,
# which wins as in Vega-Lite). `header: null` drops both, `labels: false` the
# panel titles, a null or empty channel/header title the field title.
function _panel_chrome(spec::Dict, def::Dict, field::AbstractString)
    header_raw = get(def, "header", :absent)
    header_off = header_raw === nothing
    header = header_off ? nothing : _as_dict(header_raw)
    labels_off = header_off || (!isnothing(header) && get(header, "labels", true) === false)
    htitle_raw = isnothing(header) ? :absent : get(header, "title", :absent)
    dtitle_raw = get(def, "title", :absent)
    field_title = htitle_raw isa AbstractString ? string(htitle_raw) :
        dtitle_raw isa AbstractString ? string(dtitle_raw) : field
    title_off = header_off || htitle_raw === nothing || dtitle_raw === nothing || isempty(field_title)
    cfg = _as_dict(get(spec, "config", nothing))
    cfg_header = isnothing(cfg) ? nothing : _as_dict(get(cfg, "header", nothing))
    (; header, labels_off, title_off, field_title, cfg_header)
end

# A facet-header-styled title: a panel's value (`part = "label"`, 10 px
# regular) or the facet field's title (`"title"`, 11 px bold), the sizes a
# headless facet render draws its headers at, with the header configs applied;
# `props` places it (a row header sits on the left).
function _panel_header_title(text, chrome, part::AbstractString, props::Pair...)
    t = Dict{String,Any}("text" => text, props...,
        "fontSize" => part == "label" ? 10 : 11, "fontWeight" => part == "label" ? "normal" : "bold")
    _map_header_props!(t, chrome.cfg_header, part)
    _map_header_props!(t, chrome.header, part)
    t
end

# One panel of a per-panel lowering: a deepcopy of the facet's inner layers
# filtered to the panel's value `v` of `field`, with that panel's Y scale
# (`nothing`: the shared one) and its value recorded as `_aovPanel`. A row
# without the field (a reference layer that lacks it) is kept in every panel,
# as the facet broadcasts it; the figure's select filters follow the panel
# filter, the layers' own transforms after them.
function _facet_panel(inner::Dict, field::AbstractString, v, select_transforms, yscale)
    access = "datum[$(_vl_json(field))]"
    child = deepcopy(inner)
    ts = Any[Dict{String,Any}("filter" => "!isDefined($access) || $access === $(_vl_filter_literal(v))")]
    isnothing(select_transforms) || append!(ts, deepcopy(select_transforms))
    own = _as_vec(get(child, "transform", nothing))
    isnothing(own) || append!(ts, own)
    child["transform"] = ts
    isnothing(yscale) || _merge_column_y_scale!(child, yscale)
    child["_aovPanel"] = Dict{String,Any}(field => v)
    child
end

# The facet's inner layers, its field and its panel values in facet order;
# loud when the facet is not the layered operator form or has no values.
function _facet_panel_parts(spec::Dict, def::Dict, what::AbstractString)
    inner = _as_dict(get(spec, "spec", nothing))
    (isnothing(inner) || !haskey(inner, "layer")) && error(
        "AlgebraOfVega: per-$what Y scales need the layered facet form (`facet` + `spec.layer`).")
    field = _vl_field_name(def["field"])
    vals = _facet_column_values(spec, def)
    isempty(vals) && error("AlgebraOfVega: per-$what Y scales found no values for $what facet field `$field`.")
    (; inner, field, vals)
end

# The automatic pan/zoom of a panel composition (snag `vconcat-panels-w-4a6f3581`).
# Every figure's zoom is the interval selection `grid` bound to its scales
# (`add_auto_interactivity!`), and a composition's panels each carry a copy.
# Vega-Lite merges same-named selections across the views of a composition into
# one, and every panel's scale reads that one selection (`grid["<field>"]`), so
# a zoom in one panel re-domained every panel that plots the same field, even on
# an axis the panels do not share. So the panels keep one `grid` on the axes they
# share (`shared`: "x" when the x scale is shared) and each gets its own
# selection, `grid_p<k>` (`k` its 0-based index), on every other zoomed axis. A
# panel with both keeps both selections in one unit: the wheel zooms the shared
# x through `grid` and its own y through `grid_p<k>`. The runtime follows every
# such selection (`_isZoomSignal`, vendor/aov-runtime.js; `_is_auto_zoom_name`,
# src/to_html.jl). The cells of one facet share their view's selection, which
# Vega-Lite cannot split; the browser gives each cell its own signal for the
# axes the facet unlinks (`_facetCellZoom`, todo `1savhay`). LOCKSTEP:
# `_panZoomClip`, `_legendZoomPlan`, `_facetCellZoom`, `_PAN_ZOOM_CLIP_JS` and
# `_FACET_CELL_ZOOM_JS`.
const _AUTO_ZOOM = "grid"
_panel_zoom_name(k::Integer) = "$(_AUTO_ZOOM)_p$k"
_is_auto_zoom_name(n) = n == _AUTO_ZOOM || (n isa AbstractString && occursin(r"^grid_p\d+$", n))
_is_auto_zoom(p) = p isa AbstractDict && get(p, "name", nothing) == _AUTO_ZOOM &&
    get(p, "bind", nothing) == "scales"

_has_auto_zoom(_) = false
_has_auto_zoom(d::AbstractDict) = any(p -> p isa AbstractDict && _is_auto_zoom_name(get(p, "name", nothing)) &&
        get(p, "bind", nothing) == "scales", something(_as_vec(get(d, "params", nothing)), Any[])) ||
    any(l -> _has_auto_zoom(l), something(_as_vec(get(d, "layer", nothing)), Any[])) ||
    _has_auto_zoom(get(d, "spec", nothing))

function _name_panel_zooms!(kids::AbstractVector, shared)
    for (i, kid) in enumerate(kids)
        _name_panel_zoom!(kid, i - 1, shared)
    end
    kids
end
_name_panel_zoom!(_, k, shared) = nothing
function _name_panel_zoom!(node::AbstractDict, k, shared)
    ps = get(node, "params", nothing)
    if ps isa AbstractVector
        out = Any[]
        for p in ps
            sel = _is_auto_zoom(p) ? _as_dict(get(p, "select", nothing)) : nothing
            encs = isnothing(sel) ? nothing : get(sel, "encodings", nothing)
            if !(encs isa AbstractVector)
                push!(out, p)
                continue
            end
            common = [e for e in encs if e in shared]
            own = [e for e in encs if !(e in shared)]
            isempty(common) || push!(out, merge(p, Dict{String,Any}(
                "select" => merge(sel, Dict{String,Any}("encodings" => common)))))
            isempty(own) || push!(out, merge(p, Dict{String,Any}("name" => _panel_zoom_name(k),
                "select" => merge(sel, Dict{String,Any}("encodings" => own)))))
        end
        node["params"] = out
    end
    sub = get(node, "layer", nothing)
    sub isa AbstractVector && foreach(l -> _name_panel_zoom!(l, k, shared), sub)
    inner = get(node, "spec", nothing)
    inner isa AbstractDict && _name_panel_zoom!(inner, k, shared)
    nothing
end

# Whether the facet unlinked its panels' x scales (`linkxaxes=:none`).
function _facet_x_independent(spec::Dict)
    resolve = _as_dict(get(spec, "resolve", nothing))
    rscale = isnothing(resolve) ? nothing : _as_dict(get(resolve, "scale", nothing))
    !isnothing(rscale) && get(rscale, "x", nothing) == "independent"
end

# The facet's spacing, else `config.facet.spacing`, else Vega-Lite's 20 px.
# `pick` reads one direction of a `{row, column}` spacing; without it such a
# spacing is kept whole (a wrap's concat takes the same form).
function _facet_spacing(spec::Dict, pick=nothing)
    spacing = get(spec, "spacing", nothing)
    if spacing isa AbstractDict
        isnothing(pick) && return spacing
        spacing = get(spacing, pick, nothing)
    end
    spacing isa Real && return spacing
    cfg = _as_dict(get(spec, "config", nothing))
    fcfg = isnothing(cfg) ? nothing : _as_dict(get(cfg, "facet", nothing))
    spacing = isnothing(fcfg) ? nothing : get(fcfg, "spacing", nothing)
    spacing isa Real ? spacing : 20
end

# One readout entry per panel, which marks the concat for the runtime's sizing,
# readout and picker (`_aov.panels`).
_panel_readouts(panels) = "panels" => Any[Dict{String,Any}("readout" => nothing) for _ in panels]

# The order a facet channel `def` states for its values, which the concat keeps
# only as the sequence of its panels: `_aov.panelOrder`, for the summary table's
# rows (`_column_facts`). Nothing for a facet without one.
_panel_order(def, field, vals) = haskey(def, "sort") ? ("panelOrder" => Dict{String,Any}(field => vals),) : ()

# Replace a facet `spec` by the concat `newspec` of its panels: the figure-
# level keys move over (its `description`, the plot's accessible name, too),
# the facet field's title becomes the figure title (or
# its subtitle under an authored one, which is never clobbered; an explicit
# subtitle, even null, wins), and `_aov` gains `aov`'s keys.
function _finish_panel_concat!(spec::Dict, newspec::Dict, chrome, title_props::Pair...; aov=())
    for keep in ("data", "params", "config", "usermeta", "description")
        haskey(spec, keep) && (newspec[keep] = spec[keep])
    end
    if chrome.title_off
        haskey(spec, "title") && (newspec["title"] = spec["title"])
    else
        ft = _panel_header_title(chrome.field_title, chrome, "title", title_props...)
        if !haskey(spec, "title") || spec["title"] === nothing
            newspec["title"] = ft
        else
            ut = spec["title"]
            ud = _as_dict(ut)
            newspec["title"] = isnothing(ud) ?
                Dict{String,Any}("text" => ut isa AbstractString ? ut : string(ut), "subtitle" => ft["text"]) :
                haskey(ud, "subtitle") ? ut : merge(deepcopy(ud), Dict{String,Any}("subtitle" => ft["text"]))
        end
    end
    meta = deepcopy(something(_as_dict(get(spec, "_aov", nothing)), Dict{String,Any}()))
    for (k, v) in aov
        meta[k] = v
    end
    newspec["_aov"] = meta
    empty!(spec)
    merge!(spec, newspec)
    spec
end

"""Re-lower a figure faceted by `row=` alone into a `vconcat` of one panel per
row value, so each row can carry its own Y scale type.

Vega-Lite's facet operator shares one encoding across its cells, so its scale
TYPE cannot differ per row. The panels are stacked as `vconcat(a, b, …)`
stacks them (src/vconcat.jl): the x scale shared (unless the facet unlinked
it, `linkxaxes=:none`), laid out by their plot areas (`bounds: "flush"`) so
the plot areas line up whatever each y axis' label width, the x axis labelled
under the bottom panel only, and the facet's row spacing (20 px by default)
between them. The runtime sizes every panel to the container and reads the
stack as one readout (`_aov.panels`).

Each panel is the facet's inner layers filtered to its row value
(`_facet_panel`). A row without the row field (a reference layer that lacks
it) is kept in every panel, as the facet broadcasts it. The panel's row header
becomes its title, on the left as the facet draws it (header label config
applies), and the row field's title sits once on the stack (or as a subtitle
under a figure title). `header: null` drops both, `labels: false` the panel
titles. `_aovPanel` records the panel's row value for the per-panel axis
titles (`_apply_panel_labels!`).

`yrows` maps row VALUES (as they appear in the data) to VL `scale` dicts
(from `_scales_panel_y_scales`); unlisted rows keep the shared Y scale, and a
key no row has does nothing, as for columns."""
function _per_row_y_vconcat!(spec::Dict, yrows::Dict)
    facet = _operator_facet_form!(spec)
    rowdef = isnothing(facet) ? nothing : _as_dict(get(facet, "row", nothing))
    (isnothing(rowdef) || !haskey(rowdef, "field")) && error(
        "AlgebraOfVega: per-row Y scales need a row facet (mapping row=...).")
    (; inner, field, vals) = _facet_panel_parts(spec, rowdef, "row")
    chrome = _panel_chrome(spec, rowdef, field)
    x_independent = _facet_x_independent(spec)
    select_transforms = _as_vec(get(spec, "transform", nothing))
    left = ("orient" => "left", "anchor" => "middle")
    children = Any[]
    for (i, v) in enumerate(vals)
        child = _facet_panel(inner, field, v, select_transforms, get(yrows, v, nothing))
        chrome.labels_off || (child["title"] = _panel_header_title(_vl_header_label(v), chrome, "label", left...))
        i < length(vals) && !x_independent && _vconcat_hide_x_labels!(child)
        push!(children, child)
    end
    _name_panel_zooms!(children, x_independent ? () : ("x",))
    newspec = Dict{String,Any}("\$schema" => VL_SCHEMA, "vconcat" => children,
        "spacing" => _facet_spacing(spec, "row"), "bounds" => "flush",
        "resolve" => Dict{String,Any}("scale" => Dict{String,Any}("x" => x_independent ? "independent" : "shared")))
    _finish_panel_concat!(spec, newspec, chrome, left...;
        aov=(_panel_readouts(children), _panel_order(rowdef, field, vals)...))
end

"""Re-lower a wrapped `layout=` facet into a `concat` of one panel per wrap
value, laid out `columns` to a row, so each panel can carry its own Y scale
type.

Vega-Lite's facet operator shares one encoding across its cells, so its scale
TYPE cannot differ per panel; a `concat` with `columns` wraps its views as the
facet wraps its cells. Each panel is the facet's inner layers filtered to its
value (`_facet_panel`; rows without the wrap field draw in every panel, as the
facet broadcasts them) and keeps its own x and y axes: a wrap facet draws an x
axis under every occupied panel (`_apply_wrap_default!`), and the panels' y
scales differ. The x scale stays shared unless the facet unlinked it
(`linkxaxes=:none`); each panel's y scale is its own, as in the column and row
lowerings. The panel's value is its title, styled as the wrap facet's header
(on top), and the wrap field's title sits once over the figure.

The column count is the facet's authored one (`config(columns=N)`,
`scales(Layout=(; palette=wrapped(cols=N)))`), else AoG's near-square default
(`_aog_wrap_columns`, as `_apply_wrap_default!` gives a facet), marked
`_aov.autoColumns` so the browser re-wraps the panels to the plot's width
(`_wrapColumns` counts the panels). `_aov.panels` marks the concat for the
runtime's sizing, readout and picker; `_aovPanel` records each panel's value.

`ypanels` maps wrap VALUES (as they appear in the data) to VL `scale` dicts;
unlisted panels keep the shared Y scale, and a key no panel has does nothing."""
function _per_wrap_y_concat!(spec::Dict, ypanels::Dict)
    facet = _operator_facet_form!(spec)
    (isnothing(facet) || !haskey(facet, "field")) && error(
        "AlgebraOfVega: per-panel Y scales on a wrap need a `layout=` facet.")
    (; inner, field, vals) = _facet_panel_parts(spec, facet, "panel")
    chrome = _panel_chrome(spec, facet, field)
    select_transforms = _as_vec(get(spec, "transform", nothing))
    children = Any[]
    for v in vals
        child = _facet_panel(inner, field, v, select_transforms, get(ypanels, v, nothing))
        chrome.labels_off || (child["title"] = _panel_header_title(_vl_header_label(v), chrome, "label"))
        push!(children, child)
    end
    x_independent = _facet_x_independent(spec)
    _name_panel_zooms!(children, x_independent ? () : ("x",))
    columns = _wrap_columns(spec, facet)
    auto = isnothing(columns)
    auto && (columns = _aog_wrap_columns(length(children),
        _panel_aspect(get(inner, "width", nothing), get(inner, "height", nothing))))
    newspec = Dict{String,Any}("\$schema" => VL_SCHEMA, "concat" => children, "columns" => columns,
        "spacing" => _facet_spacing(spec),
        "resolve" => Dict{String,Any}("scale" => Dict{String,Any}(
            "x" => x_independent ? "independent" : "shared")))
    _finish_panel_concat!(spec, newspec, chrome;
        aov=(_panel_readouts(children), _panel_order(facet, field, vals)..., (auto ? ("autoColumns" => true,) : ())...))
end

# The attributes AlgebraOfGraphics accepts on a `Color` scale: categorical
# (`categories`, `palette`), continuous (`AesColorContinuousProps`) and the guide
# keys every AoG scale takes, plus AoV's `mid`, a diverging scale's midpoint, which
# AoG has no attribute for (decision `1rcay14`). The first two kinds reach the
# Vega-Lite scale of a colour encoding of that kind only. The label titles both
# kinds of guide. The remaining guide keys warn.
const _COLOR_SCALE_KEYS = (; categorical=(:categories, :palette),
                             continuous=(:colormap, :colorrange, :mid, :scale, :lowclip, :highclip, :nan_color))
const _COLOR_SCALE_LOWERED = (:label, _COLOR_SCALE_KEYS.categorical..., _COLOR_SCALE_KEYS.continuous...)
const _COLOR_SCALE_GUIDE_KEYS = (:legend, :unit, :colorbar, :hide_unused_legend)

"""Refuse a `scales(Color=…)` key AlgebraOfGraphics does not accept on a colour scale and
warn once on an AoG guide key AoV does not lower, so no colour option is dropped silently
(snag `aov-color-scale-5492bf71`)."""
function _check_color_scale_keys(props)
    for k in keys(props)
        k in _COLOR_SCALE_LOWERED && continue
        if k === :clamp
            # refused: AoG has no colour `clamp`, and `colorrange` already clips (decision `0zeeod8`)
            throw(ArgumentError("AlgebraOfVega: `clamp` is not a `Color` scale attribute " *
                "(AlgebraOfGraphics rejects it too). Values outside `colorrange` already take the " *
                "colormap's end colours, as in AlgebraOfGraphics; set `lowclip=`/`highclip=` to " *
                "paint them in other colours. Remove `clamp` from `scales(Color=…)`."))
        elseif k in _COLOR_SCALE_GUIDE_KEYS
            @warn "AlgebraOfVega: the `Color` scale attribute `$k` is not lowered to Vega-Lite yet; the interactive plot ignores it (`sdraw` applies it)." maxlog=1
        else
            throw(ArgumentError("AlgebraOfVega: unknown `Color` scale attribute `$k`. Available: " *
                join(("`$a`" for a in (_COLOR_SCALE_LOWERED..., _COLOR_SCALE_GUIDE_KEYS...)), ", ") * "."))
        end
    end
end

"""The Vega-Lite form of a `scales(Color=…)` override, split by the kind of colour each
part describes, as AlgebraOfGraphics splits its props. `scale.categorical` (domain and
palette) merges into nominal/ordinal colour encodings that carry a field; `scale.continuous`
(scheme, domain, clamp and scale type) and `clips` (the `lowclip`/`highclip` conditions, as
`(comparison, bound, colour)`) into quantitative/temporal ones; `nan_color` becomes the
chart's `config.scale.invalid.color`. `keys` names the authored attributes of each kind.
`ink` holds the 0-based positions of `:ink` entries in the palette's `range`
(`_record_ink_palette!`)."""
struct _ColorScaleVL
    scale::@NamedTuple{categorical::Dict{String,Any}, continuous::Dict{String,Any}}
    keys::@NamedTuple{categorical::Vector{Symbol}, continuous::Vector{Symbol}}
    clips::Vector{Tuple{String,Any,String}}
    nan_color::Union{Nothing,String}
    ink::Vector{Int}
end

# A palette entry `:ink` is the page's text colour, as `visual(; color=:ink)` is
# (snag `give-one-categor-f6fa34be`). A scale range cannot name the `aov-ink`
# style, so the entry is written as the style's colour, `#333` (what `vsave` and
# a bare export draw), and its position is recorded in `_aov.inkPalette` together
# with the whole range. The runtime's `_hostInk` swaps that entry for the host
# ink in every colour scale whose range is the recorded one, so the category's
# marks and its legend symbol follow light/dark switches. LOCKSTEP: `_hostInk`
# (vendor/aov-runtime.js) and `_apply_ink_paint!`.
_palette_color_vl(c) = c === :ink ? _AOV_INK_COLOR : _color_to_css(c)
# The continuous colour keys take one colour each; `:ink` there has no recorded
# place the runtime could swap, so it is refused instead of reaching Vega-Lite as
# the colour name "ink", which draws nothing.
function _scale_color_vl(key::Symbol, c)
    c === :ink && throw(ArgumentError("AlgebraOfVega: `$key=:ink` is not supported on a " *
        "`Color` scale: `:ink` follows the page's text colour as a `palette` entry " *
        "(`scales(Color=(; categories, palette=[:ink, …]))`) or a fixed `visual(; color=:ink)`. " *
        "Give `$key` a literal colour."))
    _color_to_css(c)
end

# How a continuous colour scale mixes colours AoV supplies (a colour-vector `colormap`, or
# the page's `--aov-diverging` colours of a `mid` scale): in RGB, as Makie mixes a colormap.
# Vega-Lite's default is HCL, where d3 gives pure white and pure black no chroma (NaN), so
# a white-to-red stretch keeps red's full chroma and white's lightness: a `mid` of
# `[blue, white, red]` drew 0 as `rgb(255, 178, 123)`, not white. A named scheme is
# already an interpolator, which this setting does not touch.
const _SUPPLIED_COLORS_INTERPOLATE = "rgb"

"""The Vega-Lite scale keys of a `colormap`: a named scheme (`_vega_scheme_name`) or, for
a colour vector as Makie takes it, the colours as the scale's `range`, which Vega-Lite
interpolates across, in RGB as Makie does (`_SUPPLIED_COLORS_INTERPOLATE`)."""
_colormap_vl(cm::Union{Symbol,AbstractString}) = Dict{String,Any}("scheme" => _vega_scheme_name(:colormap, cm))
function _colormap_vl(cm::AbstractVector)
    length(cm) >= 2 || throw(ArgumentError("AlgebraOfVega: a `colormap` colour vector needs at " *
        "least two colours, got $(repr(cm))."))
    Dict{String,Any}("range" => Any[_scale_color_vl(:colormap, c) for c in cm],
                     "interpolate" => _SUPPLIED_COLORS_INTERPOLATE)
end
_colormap_vl(cm) = throw(ArgumentError("AlgebraOfVega: `colormap=$(repr(cm))` is not supported " *
    "on the Vega-Lite path: give a scheme name (`:RdBu`, `:viridis`) or a colour vector " *
    "(`[\"#2166ac\", \"#f7f7f7\", \"#b2182b\"]`)."))

"""Add a `mid` (`scales(Color=(; mid))`) to a continuous colour scale: `domainMid`, and a
domain that holds it. With `colorrange` the domain is that range, which must hold `mid`;
otherwise the data's range is widened to `mid` (`unionWith`), so with values of one sign
`mid` still takes the middle colour instead of the data's own middle value. Without a
`colormap` the scale takes Vega-Lite's `diverging` range, the page's `--aov-diverging`
colours, mixed in RGB (`_SUPPLIED_COLORS_INTERPOLATE`)."""
function _add_color_mid!(continuous::Dict, mid, colorrange)
    mid isa Real && isfinite(mid) || throw(ArgumentError("AlgebraOfVega: the `Color` scale " *
        "attribute `mid` is the value drawn in the middle colour, a finite number; got $(repr(mid))."))
    if isnothing(colorrange)
        continuous["domain"] = Dict{String,Any}("unionWith" => Any[mid])
    else
        lo, hi = minmax(colorrange...)
        lo <= mid <= hi || throw(ArgumentError("AlgebraOfVega: `mid=$mid` lies outside " *
            "`colorrange=$(repr(colorrange))`; the middle colour must lie inside the range."))
    end
    continuous["domainMid"] = mid
    haskey(continuous, "scheme") || haskey(continuous, "range") ||
        (continuous["interpolate"] = _SUPPLIED_COLORS_INTERPOLATE)
    return
end

"""Translate the props of a categorical/continuous `scales(Color=(; palette, categories, colormap, …))`
into a `_ColorScaleVL`.

- `categories` → `scale.domain` (the group ORDER). AoG allows a plain value vector
  (`["reference","Female","Male"]`) or `value => label` relabel pairs; either way the
  domain is the VALUES (relabel targets are dropped — VL relabels via `legend.labelExpr`,
  out of scope here).
- `palette` → `scale.range` when it is an explicit colour vector, or `scale.scheme` when it
  is a named scheme (`Symbol`/`String`, e.g. `:tableau10`), spelt as Vega spells it
  (`_vega_scheme_name`). An entry `:ink` is the page's text colour (`_palette_color_vl`).
- `colormap` → `scale.scheme` for a name (a ColorBrewer name as AoG spells it, `:RdBu`,
  becomes Vega's `redblue`; `_vega_scheme_name`), `scale.range` for a colour vector.
- `colorrange` → `scale.domain` (the continuous-colour value range, e.g. `(0.0, 1.0)`) plus
  `scale.clamp`: AoG paints values outside it in `lowclip`/`highclip`, which default to the
  colormap's end colours, while a Vega-Lite scale extrapolates past its domain.
- `mid` → `scale.domainMid`, the value drawn in the middle colour, with each side stretched
  to its own end colour. The domain is widened to include it (`unionWith`), since Vega puts
  the middle colour on the data's own middle value when `mid` lies outside them. Without a
  `colormap` the scale takes Vega-Lite's `diverging` range, which a page sets with
  `--aov-diverging`.
- `lowclip`/`highclip` → colour conditions for values below/above `colorrange`.
- `scale` → `scale.type` (log/sqrt/symlog), as for X/Y.
- `nan_color` → the colour of a missing or NaN value.

`categories`/`palette` describe a categorical colour and the rest a continuous one, so in a
figure that colours one layer by a category and another by a number each reaches only its
own layer (snag `color-scale-suga-d3529048`, decision `0qhmti5`)."""
function _color_scale_props_to_vl(props)
    _check_color_scale_keys(props)
    categorical = Dict{String,Any}()
    if haskey(props, :categories)
        cats = props[:categories]
        categorical["domain"] = [c isa Pair ? first(c) : c for c in cats]
    end
    ink = Int[]
    if haskey(props, :palette)
        pal = props[:palette]
        if pal isa Symbol || pal isa AbstractString
            categorical["scheme"] = _vega_scheme_name(:palette, pal)
        else
            categorical["range"] = Any[_palette_color_vl(c) for c in pal]
            ink = Int[i - 1 for (i, c) in enumerate(pal) if c === :ink]
        end
    end
    continuous = Dict{String,Any}()
    haskey(props, :colormap) && merge!(continuous, _colormap_vl(props[:colormap]))
    clips = Tuple{String,Any,String}[]
    if haskey(props, :colorrange)
        lo, hi = props[:colorrange]
        continuous["domain"] = [lo, hi]
        continuous["clamp"] = true
        haskey(props, :lowclip) && push!(clips, ("<", lo, _scale_color_vl(:lowclip, props[:lowclip])))
        haskey(props, :highclip) && push!(clips, (">", hi, _scale_color_vl(:highclip, props[:highclip])))
    end
    haskey(props, :mid) && _add_color_mid!(continuous, props[:mid], get(props, :colorrange, nothing))
    if haskey(props, :scale)
        scale_type = _aog_scale_fn_to_vl(props[:scale])
        isnothing(scale_type) || merge!(continuous, scale_type)
    end
    nan_color = haskey(props, :nan_color) ? _scale_color_vl(:nan_color, props[:nan_color]) : nothing
    authored(kind) = Symbol[k for k in _COLOR_SCALE_KEYS[kind] if haskey(props, k)]
    _ColorScaleVL((; categorical, continuous),
                  (; categorical=authored(:categorical), continuous=authored(:continuous)),
                  clips, nan_color, ink)
end

"""Extract the `_ColorScaleVL` from a `scales(Color=...)` object (`nothing` if none)."""
function _scales_to_color_scale(sc::Scales)
    props = get(sc.dict, :Color, nothing)
    isnothing(props) && return nothing
    _color_scale_props_to_vl(props)
end

"""Call `f(channel_encoding)` on every `channel` encoding that carries a `field`,
recursing through layered, faceted, and concatenated sublayers.

Field-LESS encodings are deliberately SKIPPED. A layered analysis such as
`pointinterval()` draws its median dot with a fixed white fill and NO colour field
(`src/analysis_to_vl.jl` `_interval_point_layer`); broadcasting a colour override into
that layer (what a raw `config(encoding=Dict("color"=>…))` does) injects a bare
field-less colour encoding that Vega-Lite drops with a warning. Scoping to
field-bearing encodings pins the palette/domain on the data-bearing layers only,
leaving the deliberate field-less layer untouched."""
_foreach_field_encoding(f, spec::Dict, channel::String) =
    _foreach_encoding(f, spec, channel, col -> haskey(col, "field"))

"""Whether an encoding is drawn through its channel's scale: it has a `field`, a `datum` (a
fixed position in data units, such as a bar's `fillto` base) or an `aggregate` without a
field (`frequency()`'s `count`). A `value` is in pixels and reads no scale."""
_reads_scale(col::Dict) = haskey(col, "field") || haskey(col, "datum") || haskey(col, "aggregate")

"""Call `f(channel_encoding)` on every `channel` encoding for which `keep` holds, recursing
through layered, faceted, and concatenated sublayers. A unit without that channel is skipped, so `f` never
gives a layer a channel it was not drawn with."""
function _foreach_encoding(f, spec::Dict, channel::String, keep)
    _foreach_encoding_dict(spec) do enc
        col = _as_dict(get(enc, channel, nothing))
        !isnothing(col) && keep(col) && f(col)
    end
end

"""Call `f(encoding)` on every node's `encoding` dict, recursing through layered, faceted,
and concatenated sublayers, each node before its children."""
_foreach_encoding_dict(f, spec::Dict) = _each_view(spec) do view
    enc = _as_dict(get(view, "encoding", nothing))
    isnothing(enc) || f(enc)
end

function _merge_scale_props!(col::Dict, props::Dict)
    existing = get!(col, "scale", Dict{String,Any}())
    existing isa Dict ? merge!(existing, deepcopy(props)) : (col["scale"] = deepcopy(props))
    return
end

"""Merge a `scale` dict into every `channel` encoding that carries a `field`."""
function _merge_color_scale!(spec::Dict, color_scale::Dict; channel::String="color")
    isempty(color_scale) && return
    _foreach_field_encoding(col -> _merge_scale_props!(col, color_scale), spec, channel)
end

_merge_color_scale!(spec::Dict, ::Nothing) = nothing

const _CONTINUOUS_VL_TYPES = ("quantitative", "temporal")

# The channels a `scales(Color=…)` override reaches: AlgebraOfGraphics scales `color` and
# `strokecolor` with one `AesColor` scale, and `_CHANNEL_MAP` lowers them to these two.
const _COLOR_SCALE_CHANNELS = ("color", "stroke")

"""The kind of colour scale an encoding takes, as AlgebraOfGraphics reads it: `:continuous`
for a quantitative or temporal encoding, `:categorical` for a nominal or ordinal one. An
untyped encoding follows Vega-Lite's default type (quantitative under `aggregate`/`bin`,
temporal under `timeUnit`, nominal otherwise)."""
function _color_kind(col::Dict)
    type = get(col, "type", nothing)
    continuous = isnothing(type) ? any(k -> haskey(col, k), ("aggregate", "bin", "timeUnit")) :
                                   type in _CONTINUOUS_VL_TYPES
    continuous ? :continuous : :categorical
end

const _COLOR_KIND_TEXT = (; categorical="categorical (nominal or ordinal)",
                            continuous="continuous (quantitative or temporal)")
# What to write instead, for a figure whose colour fields are all of the keyed kind.
const _COLOR_KIND_HINT = (;
    categorical="For a categorical colour use `palette` (a colour vector, or a named scheme such as `palette=:viridis`) and `categories`; to colour by number instead, map a numeric field.",
    continuous="For a continuous colour use `colormap` and `colorrange`; to colour by category instead, map a categorical field (`=> nonnumeric` turns numbers into categories).")

"""Merge a `scales(Color=…)` override into the colour encodings that carry a `field`, each
part into the encodings of its kind only. A figure that colours one layer by a category and
another by a number thus gets its categorical keys on the first and its continuous keys on
the second. A mapped stroke is a colour encoding too (`_COLOR_SCALE_CHANNELS`), so a stroke
on the same column paints what the fill paints (snag `geoshape-strokec-3ca728d0`).
Vega-Lite shares the guide for identical continuous paint scales. Authored keys of a kind no colour encoding has
are an `ArgumentError`, as in AlgebraOfGraphics; a figure with no colour encoding at all (a
picker state with colour off) is left alone."""
function _merge_color_scale!(spec::Dict, c::_ColorScaleVL)
    fields = (; categorical=String[], continuous=String[])
    continuous_channels = String[]
    for channel in _COLOR_SCALE_CHANNELS
        _foreach_field_encoding(spec, channel) do col
            kind = _color_kind(col)
            push!(fields[kind], string(col["field"]))
            isempty(c.scale[kind]) || _merge_scale_props!(col, c.scale[kind])
            kind === :continuous || return
            channel in continuous_channels || push!(continuous_channels, channel)
            isempty(c.clips) || _add_clip_conditions!(col, c.clips)
        end
    end
    all(isempty, fields) && return
    isempty(c.ink) || isempty(fields.categorical) ||
        _record_ink_palette!(spec, c.scale.categorical["range"], c.ink)
    for (kind, other) in ((:categorical, :continuous), (:continuous, :categorical))
        authored = c.keys[kind]
        (isempty(authored) || !isempty(fields[kind])) && continue
        throw(ArgumentError("AlgebraOfVega: the `Color` scale " *
            (length(authored) == 1 ? "attribute " : "attributes ") *
            join(("`$k`" for k in authored), ", ") *
            (length(authored) == 1 ? " describes a " : " describe a ") * _COLOR_KIND_TEXT[kind] *
            " colour, but every colour field in this figure is " * _COLOR_KIND_TEXT[other] * ": " *
            join(("`$f`" for f in unique(fields[other])), ", ") *
            ". AlgebraOfGraphics refuses " * (length(authored) == 1 ? "it" : "them") * " too. " *
            _COLOR_KIND_HINT[other]))
    end
    if !isempty(continuous_channels) && !isnothing(c.nan_color)
        # Vega-Lite drops a mark whose continuous colour value is invalid (AoG's
        # default transparent `nan_color`); this paints it instead, and leaves a
        # mark with an invalid position dropped. The config is keyed per channel.
        scale_cfg = get!(get!(spec, "config", Dict{String,Any}()), "scale", Dict{String,Any}())
        invalid = get!(scale_cfg, "invalid", Dict{String,Any}())
        for channel in continuous_channels
            invalid[channel] = Dict{String,Any}("value" => c.nan_color)
        end
    end
    return
end

"""Record a palette's `:ink` entries (`_palette_color_vl`) on the view: `_aov.inkPalette` is
the range as written into the colour encodings and the 0-based positions of its ink
entries, and the `aov-ink` style gets its default colour, which the runtime's host theme
replaces (`_hostInk`, vendor/aov-runtime.js)."""
function _record_ink_palette!(spec::Dict, range::AbstractVector, ink::AbstractVector{<:Integer})
    get!(Dict{String,Any}, spec, "_aov")["inkPalette"] =
        Dict{String,Any}("range" => copy(range), "ink" => collect(Int, ink))
    _ink_style_default!(spec, _AOV_INK, "color")
    return
end

"""Add the `lowclip`/`highclip` conditions to a colour encoding: a value below/above
`colorrange` takes the clip colour, and an invalid value matches neither. They follow any
condition the encoding already has, so that one keeps precedence."""
function _add_clip_conditions!(col::Dict, clips)
    ref = _vl_field_expr(col["field"])
    conds = Any[Dict{String,Any}("test" => "isValid($ref) && $ref $op $(_vl_json(bound))",
                                 "value" => colour) for (op, bound, colour) in clips]
    cur = get(col, "condition", nothing)
    col["condition"] = isnothing(cur) ? conds : vcat(cur isa AbstractVector ? cur : Any[cur], conds)
    return
end

"""Merge a VL `resolve.scale` dict into `spec`, preserving any existing entries."""
function _merge_resolve_scale!(spec::Dict, resolve_scale::Dict)
    isempty(resolve_scale) && return
    resolve = get!(spec, "resolve", Dict{String,Any}())
    existing = get!(resolve, "scale", Dict{String,Any}())
    merge!(existing, resolve_scale)
end

"""Translate an AoG-style `facet=(; linkxaxes, linkyaxes)` NamedTuple into a VL `resolve.scale` dict."""
function _facet_nt_to_resolve_scale(nt)
    out = Dict{String,Any}()
    for (key, axis) in (:linkxaxes => "x", :linkyaxes => "y")
        _links_axes(key, get(nt, key, nothing)) || (out[axis] = "independent")
    end
    out
end

# Whether every panel shares the axis. Vega-Lite shares a scale among all panels of
# a facet or none, so AoG's values between the two are refused, not ignored.
_links_axes(_, ::Union{Nothing,Automatic}) = true
function _links_axes(key, link)
    link in (:all, true) && return true
    link in (:none, false) && return false
    between = key === :linkxaxes ? :colwise : :rowwise
    throw(ArgumentError("config(facet=(; $key=$(repr(link)))): the browser plot takes `:all` (every panel shares the axis, " *
        "the default) or `:none` (each panel has its own)." *
        (link in (between, :minimal) ? " Vega-Lite cannot link the panels of one $(key === :linkxaxes ? "column" : "row") only; `sdraw` can." : "")))
end

"""
Translate an AoG-style `axis=(; limits=((xlo, xhi), (ylo, yhi)))` NamedTuple into a
VL encoding-override dict. `limits` entries may be `nothing` to skip an axis.
`clamp=true` adds `clamp: true` to every axis that has explicit limits.
"""
_as_pair(t::Tuple{Any,Any}) = t
_as_pair(_) = nothing

function _axis_nt_to_encoding_override(nt)
    override = Dict{String,Any}()
    limits = _as_pair(get(nt, :limits, nothing))
    isnothing(limits) && return override
    do_clamp = get(nt, :clamp, false) === true
    for (idx, ch) in enumerate(("x", "y"))
        lim = _as_pair(limits[idx])
        isnothing(lim) && continue
        scale_dict = Dict{String,Any}("domain" => [lim[1], lim[2]])
        do_clamp && (scale_dict["clamp"] = true)
        override[ch] = Dict{String,Any}("scale" => scale_dict)
    end
    override
end

# Narrow a config-prop to the type our sugar handlers expect, or `nothing`.
_as_scales(s::Scales) = s
_as_scales(_) = nothing
_as_nt(nt::NamedTuple) = nt
_as_nt(_) = nothing
# A figure's authored `config(axis=(; …))`, or no attributes.
_config_axis(v::VegaSpec) =
    isnothing(v.config) ? (;) : something(_as_nt(get(v.config.properties, :axis, nothing)), (;))
_config_axis(_) = (;)

# Sugar appliers — dispatch the work over the `val` type. The Any fallback is
# what fires when the prop key exists but the value isn't of the expected shape.
_apply_scales_sugar!(args...) = nothing
function _apply_scales_sugar!(spec, s::Scales)
    # X/Y/Z axis scales reach every encoding of their channel that reads a scale. A
    # layer drawn without that channel keeps none: a `VLines` rule given a field-less
    # `y` made Vega-Lite drop it with a console warning (snag `categorical-y-sc-55ea6237`).
    for (ch, override) in _scales_to_encoding_override(s)
        _foreach_encoding(col -> _deep_merge_dict!(col, _owned_copy(override)), spec, ch, _reads_scale)
    end
    # `label` titles the axis, in place of the mapping's label (snag `give-a-histogram-608bb036`:
    # before, it was dropped, so a `histogram()`'s count axis could not be titled the AoG way).
    for (ch, title) in _scales_axis_titles(s)
        _apply_axis_title!(spec, ch, title)
    end
    # `categories` reaches only the categorical encodings of its axis that carry a field.
    _merge_axis_categories!(spec, _scales_axis_categories(s))
    # A `Color` scale is applied ONLY to colour and stroke encodings that carry a
    # `field` — never broadcast onto a field-less layer.
    _merge_color_scale!(spec, _scales_to_color_scale(s))
    # So are the Makie-vocabulary categorical scales.
    for (name, channel) in _MAKIE_CATEGORICAL_SCALES
        props = get(s.dict, name, nothing)
        isnothing(props) || _merge_color_scale!(spec, _makie_categorical_scale_vl(name, props); channel)
    end
    _apply_legend_titles!(spec, s)
    _merge_facet_sorts!(spec, _scales_to_facet_sorts(s))
    _apply_wrap_palette!(spec, get(s.dict, :Layout, nothing))
    spec
end

# The categorical scales whose palette AoG spells in Makie attribute values, and the
# Vega-Lite channel each one's mapping lowers to (`_CHANNEL_MAP`): `marker=` → `shape`,
# `linestyle=` → `strokeDash`.
const _MAKIE_CATEGORICAL_SCALES = ((:Marker, "shape"), (:LineStyle, "strokeDash"))

# The keys AlgebraOfGraphics accepts on a categorical scale.
const _CATEGORICAL_SCALE_LOWERED = (:categories, :palette, :label)
const _CATEGORICAL_SCALE_GUIDE_KEYS = (:legend, :hide_unused_legend, :dim_labels)

const _LEGEND_SCALES = ((:Color, "color"), (:Color, "stroke"), _MAKIE_CATEGORICAL_SCALES...)
_legend_label(::Nothing, name) = nothing
function _legend_label(sc::Scales, name)
    props = get(sc.dict, name, nothing)
    isnothing(props) ? nothing : get(props, :label, nothing)
end

# Give the field its scale's title, leaving a more specific legend.title or
# legend: null alone. In particular, don't create a legend on the stroke:
# _one_paint_guide! keeps a single colour bar for coincident fill and stroke.
function _apply_legend_titles!(spec, sc::Scales)
    for (name, ch) in _LEGEND_SCALES
        label = _legend_label(sc, name)
        isnothing(label) && continue
        label isa AbstractDict && throw(ArgumentError(
            "AlgebraOfVega: `scales($name=(; label=…))` takes one legend title, a string."))
        title = string(label)
        _foreach_encoding_dict(spec) do enc
            col = _as_dict(get(enc, ch, nothing))
            isnothing(col) && return
            haskey(col, "field") && !isnothing(get(col, "scale", true)) || return
            old = get(col, "title", nothing)
            col["title"] = title
            isempty(title) || _retitle_tooltip_rows!(enc, col["field"], old, title)
        end
    end
end

# AoG combines categorical legends only when their titles agree. Vega-Lite
# groups by field and joins different titles with a comma, even with separate
# scales. Give each additional title a calculated copy of the field. Colour
# keeps the source field for legend selection, as do tooltips and data export.
# Do this after explicit encoding overrides and only for labelled scales.
function _separate_legend_titles!(spec, labelled)
    fields = OrderedDict{String,Vector{NamedTuple}}()
    _each_encoded(spec) do node, _
        enc = _as_dict(node["encoding"])
        isnothing(enc) && return
        for (name, ch) in _LEGEND_SCALES
            col = _as_dict(get(enc, ch, nothing))
            isnothing(col) && continue
            field = get(col, "field", nothing)
            field isa AbstractString && _color_kind(col) === :categorical || continue
            legend = get(col, "legend", true)
            legend in (nothing, false) && continue
            isnothing(get(col, "scale", true)) && continue
            title = get(col, "title", _vl_field_name(field))
            legend isa AbstractDict && (title = get(legend, "title", title))
            push!(get!(fields, field, NamedTuple[]), (; name, node, col, title=something(title, "")))
        end
    end
    for (field, entries) in fields
        length(entries) > 1 && any(e -> e.name in labelled, entries) || continue
        # A marker-only layer may precede the layer that owns the selection.
        sort!(entries; by=e -> e.name !== :Color)
        titles = unique(e.title for e in entries)
        for title in Iterators.drop(titles, 1)
            group = filter(e -> e.title == title, entries)
            # One field per title, also when several layers use the same scale.
            alias = "__aov_$(first(group).name)_legend"
            while _legend_field_taken(spec, alias)
                alias *= "_"
            end
            for entry in group
                entry.col["field"] = alias
                get!(entry.col, "title", _vl_field_name(field))
                transforms = get(entry.node, "transform", ())
                calc = Dict("calculate" => _vl_field_expr(field), "as" => alias)
                calc in transforms || (entry.node["transform"] = Any[transforms..., calc])
            end
        end
    end
    spec
end

# Reserve source columns (even unmapped ones), transform outputs and field
# references. Only a legend split needs this check.
_legend_field_taken(x, field) = false
_legend_field_taken(x::AbstractVector, field) = any(v -> _legend_field_taken(v, field), x)
_legend_field_taken(x::AbstractDict, field) =
    haskey(x, field) || isequal(get(x, "as", nothing), field) || isequal(get(x, "field", nothing), field) ||
    any(v -> _legend_field_taken(v, field), values(x))

"""The Vega-Lite `scale` of a `scales(Marker=…)`/`scales(LineStyle=…)` override:
`categories` → `domain` (the order in which the categories take the palette) and `palette` →
`range`, each entry spelled as for the fixed `visual(...)` attribute and converted the same
way (`:rect` → `"square"`, `:dash` → `[6, 6]`). A key AlgebraOfGraphics rejects on a
categorical scale is an `ArgumentError`; an AoG guide key AoV does not lower warns once
(snag `a-map-layer-with-db3ce798`)."""
function _makie_categorical_scale_vl(name::Symbol, props)
    for k in keys(props)
        k in _CATEGORICAL_SCALE_LOWERED && continue
        k in _CATEGORICAL_SCALE_GUIDE_KEYS || throw(ArgumentError(
            "AlgebraOfVega: unknown `$name` scale attribute `$k` (AlgebraOfGraphics rejects it too). Available: " *
            join(("`$a`" for a in (_CATEGORICAL_SCALE_LOWERED..., _CATEGORICAL_SCALE_GUIDE_KEYS...)), ", ") * "."))
        @warn "AlgebraOfVega: the `$name` scale attribute `$k` is not lowered to Vega-Lite yet; the interactive plot ignores it (`sdraw` applies it)." _id=(name, k) maxlog=1
    end
    scale = Dict{String,Any}()
    haskey(props, :categories) && (scale["domain"] = _scales_categories(props))
    haskey(props, :palette) && (scale["range"] = Any[_palette_entry_vl(Val(name), p) for p in props[:palette]])
    scale
end

_palette_entry_vl(::Val{:Marker}, m::Symbol) = _marker_to_shape(m)
_palette_entry_vl(::Val{:Marker}, m) = string(m)

# `:solid` (and `nothing`, the first entry of Makie's default linestyle palette) becomes
# the gapless pattern Vega-Lite's own default `strokeDash` range starts with: a range entry
# cannot omit `strokeDash` the way the fixed attribute does.
function _palette_entry_vl(::Val{:LineStyle}, ls)
    dash = something(_linestyle_to_strokedash(ls), [1, 0])
    dash isa AbstractVector && all(d -> d isa Real, dash) && return collect(dash)
    throw(ArgumentError("AlgebraOfVega: the `LineStyle` palette entry $(repr(ls)) has no " *
        "Vega-Lite dash pattern. Use a Makie linestyle symbol (" *
        join(("`:$k`" for k in (:solid, :dash, :dot, :dashdot, :dashdotdot)), ", ") *
        ") or a numeric dash/gap array such as `[4, 2]`."))
end

# `categories` is AoG's categorical-scale order; `value => label` pairs contribute
# their raw value, matching the Colour-scale translation.
_scales_categories(props) = map(c -> c isa Pair ? first(c) : c, props[:categories])

"""Extract facet-order arrays from AoG facet scale overrides.

`scales(Row=(; categories=[...]))` and `scales(Col=(; categories=[...]))` map directly to
the VL row/column facet channels. AoG's `Layout` scale is one wrap dimension; on a wrap
facet it maps to `facet.field`, and on a single row/column facet it maps to that channel.
When both grid channels exist, `Layout` is ambiguous and is ignored with a warning.
"""
function _scales_to_facet_sorts(s::Scales)
    sorts = Dict{String,Any}()
    for (key, channel) in ((:Row, "row"), (:Col, "column"), (:Column, "column"))
        props = get(s.dict, key, nothing)
        !isnothing(props) && haskey(props, :categories) && (sorts[channel] = _scales_categories(props))
    end
    props = get(s.dict, :Layout, nothing)
    if !isnothing(props) && haskey(props, :categories)
        sorts["layout"] = _scales_categories(props)
    end
    sorts
end

"""Merge explicit facet-order arrays into field-bearing facet channels."""
function _merge_facet_sorts!(spec::Dict, sorts::Dict)
    isempty(sorts) && return
    for (channel, order) in sorts
        _merge_facet_sort!(spec, channel, order)
    end
end

function _merge_facet_sort!(spec::Dict, channel::String, order)
    facet = _as_dict(get(spec, "facet", nothing))
    # A facet operator holds the facet channels; a single view holds them in its
    # encoding (`encoding.row`/`column`, or the wrap channel `encoding.facet`).
    holder = isnothing(facet) ? _as_dict(get(spec, "encoding", nothing)) : facet
    target = nothing
    if channel == "layout"
        target = _wrap_facet(spec)
        if isnothing(target) && !isnothing(holder)
            available = String[ch for ch in ("row", "column") if
                haskey(holder, ch) && haskey(_as_dict(holder[ch]), "field")]
            if length(available) == 1
                target = _as_dict(holder[only(available)])
            elseif length(available) > 1
                @warn "AlgebraOfVega: `scales(Layout=(; categories=...))` is ambiguous with both row= and col= facets; use scales(Row=...)/scales(Col=...)." maxlog=1
            end
        end
    elseif !isnothing(holder) && haskey(holder, channel)
        target = _as_dict(holder[channel])
    end
    isnothing(target) && return
    haskey(target, "field") || return
    target["sort"] = copy(order)
    spec
end

"""Lower AoG's explicit wrap count, `scales(Layout=(; palette=wrapped(cols=N)))` or
`wrapped(rows=N)`, to Vega-Lite's `columns` on the spec's wrap facet (`layout=`).
`wrapped()` with neither count leaves the default to `_apply_wrap_default!`, as AoG
does. Vega-Lite fills a wrap facet row by row only, so a column-first fill
(`wrapped(by_col=true)`) or explicit panel positions are an `ArgumentError`: drawing
them by rows would place the panels differently from `sdraw` (snag
`aov-layout-facet-e1179109`). A spec without a wrap facet is left alone."""
_apply_wrap_palette!(::Dict, ::Nothing) = nothing
function _apply_wrap_palette!(spec::Dict, props)
    haskey(props, :palette) || return
    facet = _wrap_facet(spec)
    isnothing(facet) && return
    cols = _wrap_palette_columns(props[:palette], _facet_levels(spec, facet["field"]))
    isnothing(cols) || (spec["columns"] = cols)
    spec
end

function _wrap_palette_columns(w::Wrap, n::Integer)
    w.by_col && throw(ArgumentError(
        "AlgebraOfVega: `scales(Layout=(; palette=wrapped(by_col=true)))` cannot be drawn " *
        "with Vega-Lite, which fills a wrapped facet row by row; use `wrapped(cols=N)` or " *
        "`wrapped(rows=N)`."))
    _wrap_restriction_columns(w.size_restriction, n)
end
_wrap_palette_columns(p, ::Integer) = throw(ArgumentError(
    "AlgebraOfVega: `scales(Layout=(; palette=…))` takes AoG's `wrapped(cols=N)` or " *
    "`wrapped(rows=N)` on the Vega-Lite path, which wraps facet panels row by row into a " *
    "column count and cannot place them at explicit positions; got $(repr(p))."))

# `wrapped()` (neither count): AoG's own default rule applies.
_wrap_restriction_columns(::Automatic, ::Integer) = nothing
# `wrapped(cols=N)` → N columns; `wrapped(rows=N)` → enough columns for N rows.
_wrap_restriction_columns(r::NamedTuple, n::Integer) =
    r.cols ? max(1, r.n) : (n > 0 ? cld(n, max(1, r.n)) : nothing)

"""Columns of AlgebraOfGraphics' default wrap for `n` panels whose axes have width/height
ratio `aspect`: the count that brings the block of panels closest to a square. A port of
AoG 0.13's `resolve_lazy_wrap` column choice (with `aspect = 1` its earlier
`ceil(sqrt(n))`), so `vdraw` and AoG lay a `layout=` facet out alike. Capped at `n`."""
function _aog_wrap_columns(n::Integer, aspect::Real)
    target = sqrt(n / aspect)
    candidates = (ceil(Int, target), max(1, floor(Int, target)))
    distance(c) = abs(log(c * aspect / ceil(Int, n / c)))
    min(n, candidates[argmin(distance.(candidates))])
end

# The panel aspect AoG's wrap rule reads: authored width/height when both are numbers
# (AoG uses its axis size the same way), else 1.
_panel_aspect(w, h) = (w = _as_number(w); h = _as_number(h);
    isnothing(w) || isnothing(h) || h <= 0 ? 1.0 : w / h)

"""Give a wrap facet (`layout=`) without a column count AoG's default grid. Vega-Lite
lays an un-counted wrap facet out as ONE row, so 17 panels ran off the page (snag
`aov-layout-facet-e1179109`). The count is `_aog_wrap_columns` over the facet's levels,
with the panel aspect from the authored `width`/`height` when both are set (AoG reads its
axis size the same way) and 1 otherwise. It is recorded as `_aov.autoColumns`: the browser
runtime replaces it with as many panels as fit the plot's width (decision
`AlgebraOfVega:snag.aov-layout-facet-e1179109/decisions/2026-10-25T09-18-44-857-1r4o8ot`),
while files and other renderers keep it. An authored count (`config(columns=N)`,
`wrapped(cols=N)`) is never touched, and a spec without inline rows keeps Vega-Lite's
layout."""
_apply_wrap_default!(spec) = spec
function _apply_wrap_default!(spec::Dict)
    facet = _wrap_facet(spec)
    isnothing(facet) && return spec
    # A shared x axis lives in Vega-Lite's column footer, below the entire
    # grid: an incomplete last row then draws axes where no panel exists.
    # Give each occupied panel its own guide while keeping its shared scale.
    # An explicit axis-resolution choice remains authoritative.
    resolve = Dict{String,Any}(string(k) => v for (k, v) in pairs(get(spec, "resolve", (;))))
    axes = Dict{String,Any}(string(k) => v for (k, v) in pairs(get(resolve, "axis", (;))))
    get!(axes, "x", "independent")
    resolve["axis"] = axes
    spec["resolve"] = resolve
    !isnothing(_wrap_columns(spec, facet)) && return spec
    n = _facet_levels(spec, facet["field"])
    n > 0 || return spec
    panel = something(_as_dict(get(spec, "spec", nothing)), spec)
    spec["columns"] = _aog_wrap_columns(n, _panel_aspect(get(panel, "width", nothing), get(panel, "height", nothing)))
    get!(spec, "_aov", Dict{String,Any}())["autoColumns"] = true
    spec
end

"""Unlink facet panels' axes: merge `resolve_scale` (`"x"`/`"y"` => `"independent"`) into
`spec`'s `resolve.scale` when `spec` is faceted. As in AoG, a spec without a facet has no
panels to unlink and draws as if the setting were absent; a `resolve` beside its `layer`
would give every layer its own scale and axis instead (snag `an-unfaceted-col-b5f78313`).
Such a spec carries the resolve as `_aovFacetResolve` for the runtime, which applies it
when a remap facets the plot in the browser. It stays outside `_aov`, whose presence
alone makes the runtime size a single view itself."""
function _merge_facet_resolve!(spec::Dict, resolve_scale::Dict)
    isempty(resolve_scale) && return
    if _is_faceted(spec)
        _merge_resolve_scale!(spec, resolve_scale)
    else
        hint = get!(spec, "_aovFacetResolve", Dict{String,Any}())
        merge!(get!(hint, "scale", Dict{String,Any}()), resolve_scale)
    end
    return
end

_apply_facet_sugar!(args...) = nothing
_apply_facet_sugar!(spec, nt::NamedTuple) =
    _merge_facet_resolve!(spec, _facet_nt_to_resolve_scale(nt))

# With a fixed panel size Vega-Lite fits the dodge into one category's band.
# Only the panel knows that band's width, so a shared offset puts every group
# on the same line. With the default step the dependency runs the other way:
# the *outer* step signal counts the offset groups to size the categories.
# Moving that scale inside the panel would collapse the categories instead.
function _resolve_facet_offsets!(spec; fit_aspect=false)
    key = _is_faceted(spec) ? "resolve" : "_aovFacetResolve"
    resolve = get(spec, key, nothing)
    resolve isa AbstractDict || return spec
    scale = get(resolve, "scale", nothing)
    scale isa AbstractDict || return spec
    panel = something(_as_dict(get(spec, "spec", nothing)), spec)
    view = _spec_get(_spec_get(spec, "config"), "view")
    for (axis, dim, default) in (("x", "width", "discreteWidth"), ("y", "height", "discreteHeight"))
        get(scale, axis, nothing) == "independent" || continue
        offset = axis * "Offset"
        haskey(scale, offset) && continue
        size = get(panel, dim, _spec_get(view, default))
        uses_band = size isa Real || size == "container" || _spec_get(size, "for") == "position"
        uses_band || (axis == "y" && fit_aspect) || continue
        _has_channel(panel, offset) || continue
        # An embed can share these dictionaries with the caller.
        scale = merge(scale, Dict(offset => "independent"))
        spec[key] = merge(resolve, Dict("scale" => scale))
    end
    spec
end

_apply_axis_sugar!(args...) = nothing
# `limits` reach only the encodings drawn through that axis's scale, as the X/Y `scales`
# keys do (`_apply_scales_sugar!`). Through the raw encoding merge, a `VLines` rule (no `y`)
# got a field-less `"y": {"scale": {"domain": …}}`, which Vega-Lite dropped with a console
# warning on every render (snag `axis-limits-inje-a456c174`).
function _apply_axis_sugar!(spec, nt::NamedTuple)
    _warn_unlowered_axis_keys(nt)
    for (ch, override) in _axis_nt_to_encoding_override(nt)
        _foreach_encoding(col -> _deep_merge_dict!(col, _owned_copy(override)), spec, ch, _reads_scale)
    end
    aspect = _axis_aspect(get(nt, :aspect, nothing))
    isnothing(aspect) || (get!(Dict{String,Any}, spec, "_aov")["aspect"] = aspect)
    air = _axis_y_air(get(nt, :yautolimitmargin, nothing))
    isnothing(air) || (get!(Dict{String,Any}, spec, "_aov")["yAir"] = air)
    _axis_x_position(get(nt, :xaxisposition, nothing)) === :bottom &&
        (get!(Dict{String,Any}, spec, "_aov")["zeroLine"] = false)
    _apply_tick_label_rotations!(spec, nt)
    _apply_axis_labels!(spec, nt)
    spec
end

# AoG's `axis=(; xlabel, ylabel)`: Makie's axis titles, which AoG sets from the scales
# only when the axis attributes leave them out, so they win over a scale's `label` and
# the mapping's (`_apply_axis_title!`). `config(axis=…)` is lowered after `scales`.
const _AXIS_LABEL_KEYS = (:xlabel => "x", :ylabel => "y")
function _apply_axis_labels!(spec, nt::NamedTuple, channels=last.(_AXIS_LABEL_KEYS))
    for (key, ch) in _AXIS_LABEL_KEYS
        ch in channels || continue
        title = _axis_title_text("config(axis=(; $key=…))", get(nt, key, nothing))
        isnothing(title) || _apply_axis_title!(spec, ch, title)
    end
    spec
end

# The `axis=(; …)` keys the Vega-Lite path lowers. AoG hands every key to Makie's
# `Axis` (`sdraw` does too, src/static_prep.jl); any other one is dropped here, and
# says so once instead of being ignored without a word.
const _AXIS_KEYS_LOWERED = (:limits, :clamp, :aspect, :xticklabelrotation, :yticklabelrotation,
    :yautolimitmargin, :xaxisposition, first.(_AXIS_LABEL_KEYS)...)
function _warn_unlowered_axis_keys(nt::NamedTuple)
    for k in keys(nt)
        k in _AXIS_KEYS_LOWERED && continue
        @warn "AlgebraOfVega: the axis attribute `$k` (`config(axis=(; $k=…))`) is not lowered to Vega-Lite yet; the interactive plot and `vsave` ignore it (`sdraw` hands it to Makie's `Axis`). Lowered: " *
            join(("`$a`" for a in _AXIS_KEYS_LOWERED), ", ") * "." _id=(:axis, k) maxlog=1
    end
end

# AoG's `axis=(; xticklabelrotation, yticklabelrotation)`: the angle of the tick
# labels, which Makie gives counter-clockwise in radians, as Vega-Lite's `labelAngle`,
# clockwise in degrees (π/2, Makie's labels read bottom to top, is 270, Vega-Lite's
# own angle for such labels). It goes on every x (y) axis through the top-level
# `config.axisX`/`axisY`, as Makie's attribute reaches every panel's axis: an authored
# `config(config=…)`, merged after it, and an encoding's own `axis.labelAngle` win.
const _TICK_LABEL_ROTATIONS = (:xticklabelrotation => "axisX", :yticklabelrotation => "axisY")
function _apply_tick_label_rotations!(spec, nt::NamedTuple)
    for (key, axis_config) in _TICK_LABEL_ROTATIONS
        r = get(nt, key, nothing)
        isnothing(r) && continue
        cfg = get!(Dict{String,Any}, spec, "config")
        get!(Dict{String,Any}, cfg, axis_config)["labelAngle"] = _vl_label_angle(key, r)
    end
    spec
end

"""Vega-Lite's `labelAngle` (degrees, clockwise, in `[0, 360)`) for Makie's tick-label
rotation `r` (radians, counter-clockwise): `0` → `0`, `π/4` → `315`, `π/2` → `270`."""
function _vl_label_angle(key::Symbol, r)
    r isa Real && isfinite(r) || throw(ArgumentError(
        "AlgebraOfVega: `config(axis=(; $key=…))` is the tick labels' rotation in radians, " *
        "counter-clockwise, as in Makie (a number such as `0` or `π/4`); got $(repr(r))."))
    a = round(mod(-rad2deg(Float64(r)), 360); digits=6)
    a == 360 && (a = 0.0)
    isinteger(a) ? Int(a) : a
end

"""The plot-area aspect, width over height, of AoG's `axis=(; aspect=…)`: a positive
number or `AxisAspect(r)` is `r`; `DataAspect()` is `"data"`, one data unit as long
on both axes. The Makie extension gives Makie's two types their methods. `sdraw`
hands the attribute to Makie's `Axis`. In the browser the runtime gives a plot the
height its width and aspect call for (`_withAspect` in vendor/aov-runtime.js), never
more than an authored height, which instead narrows the plot; `vsave` sizes its file
so (`_vsave_aspect`). Before this, the Vega-Lite path dropped the attribute without
a word (snag viewed-portfolio-6a804061)."""
_axis_aspect(::Nothing) = nothing
function _axis_aspect(r::Real)
    isfinite(r) && r > 0 || throw(ArgumentError(
        "AlgebraOfVega: `config(axis=(; aspect=…))` is a plot area's width over its height, a positive number; got $(repr(r))."))
    Float64(r)
end
_axis_aspect(a) = throw(ArgumentError(
    "AlgebraOfVega: `config(axis=(; aspect=…))` takes a positive number (width over height), " *
    "`AxisAspect(r)` or `DataAspect()` (the last two from Makie), as AlgebraOfGraphics does; got $(repr(a))."))

# Makie's `yautolimitmargin`: the share of the y data's span added below and
# above it. The Vega path adds it at each end of a y range that is not at zero
# (src/y_range.jl, `_singularDomainPatch` in vendor/aov-runtime.js); `(0, 0)`
# draws the data's extent itself. Recorded in `_aov.yAir`.
_axis_y_air(::Nothing) = nothing
function _axis_y_air(m::Union{Tuple,AbstractVector})
    length(m) == 2 && all(v -> v isa Real && !(v isa Bool) && isfinite(v) && v >= 0, m) || _axis_y_air_error(m)
    Any[Float64(m[1]), Float64(m[2])]
end
_axis_y_air(m) = _axis_y_air_error(m)
_axis_y_air_error(m) = throw(ArgumentError(
    "AlgebraOfVega: `config(axis=(; yautolimitmargin=…))` takes two shares of the y data's span, " *
    "added below and above it, as Makie does: two finite numbers that are not negative, such as `(0.05, 0.05)`; got $(repr(m))."))

# Makie's `xaxisposition`. The Vega path draws the x axis line at y = 0 where
# the y range holds zero (src/y_range.jl); `:bottom` keeps it at the bottom
# (`_aov.zeroLine`). `:top` is Makie's only (`sdraw`).
_axis_x_position(::Nothing) = nothing
function _axis_x_position(p::Symbol)
    p === :top && @warn "AlgebraOfVega: `config(axis=(; xaxisposition=:top))` is not lowered to Vega-Lite; the interactive plot and `vsave` keep the x axis at the bottom (`sdraw` hands it to Makie's `Axis`)." _id=(:axis, :xaxisposition) maxlog=1
    p in (:bottom, :top) || _axis_x_position_error(p)
    p
end
_axis_x_position(p) = _axis_x_position_error(p)
_axis_x_position_error(p) = throw(ArgumentError(
    "AlgebraOfVega: `config(axis=(; xaxisposition=…))` takes `:bottom` (the x axis line at the bottom, not at y = 0) " *
    "or `:top` (Makie's, for `sdraw`), as Makie does; got $(repr(p))."))

# Sugar for VL resolve: independent_scales=true, =:x, =(:x,:y)
_independent_axes(val::Bool) = val === true ? ["x", "y"] : String[]
_independent_axes(val::Symbol) = [string(val)]
_independent_axes(val) = [string(v) for v in val]

_select_field_list(s::Symbol) = [s]
_select_field_list(v) = v

function to_vegalite(v::VegaSpec; interactive::Bool=true,
                     auto_remap::Union{Nothing,NamedTuple}=nothing)
    v = _resolved_figure(v)
    _finish_vegalite!(_lower_vegalite(v; interactive, auto_remap), v)
end

# `to_vegalite` without its last passes, which need every scale's final type
# (`_finish_vegalite!`): a caller that changes the lowered spec's scales
# (`to_vegalite(spec, scales)`, the auto-remap lowering) finishes it itself
# afterwards. A coloured ribbon's interval view is still pending in it
# (src/ribbon_view.jl), so such passes go through `_each_ribbon_view!`. Any
# other input lowers through its own `to_vegalite`.
_lower_vegalite(x; interactive::Bool=true, auto_remap::Union{Nothing,NamedTuple}=nothing) =
    to_vegalite(x; interactive, auto_remap)
_lower_vegalite(x::Union{Layer,Layers}; kwargs...) =
    _lower_vegalite(vlspec(x); kwargs...)
function _lower_vegalite(v::VegaSpec; interactive::Bool=true,
                         auto_remap::Union{Nothing,NamedTuple}=nothing)
    isnothing(auto_remap) ||
        return _auto_remap_lowering(v; interactive, finish=false, auto_remap...).vl
    _vegaspec_views(v; interactive)
end

# The Vega-Lite of `v` as drawn, before the last passes and without a ribbon's
# interval view (`_vegaspec_views`, src/ribbon_view.jl, adds that).
function _lower_vegaspec(v::VegaSpec; interactive::Bool=true)
    spec = _base_vegalite(v.drawable, v.layer_encodings, v.layer_transforms, v.layer_options)
    select_fields = nothing
    selgroup_opts = nothing
    frame_opts = nothing
    link_opts = nothing
    share_opts = nothing
    readout_opts = nothing
    col_yscales = nothing
    if !isnothing(v.config)
        props = v.config.properties
        # First pass: apply AoG-style sugar (scales, facet) so user-supplied
        # `encoding=Dict(...)` in the second pass can still override on conflict.
        haskey(props, :scales) && _apply_scales_sugar!(spec, props[:scales])
        if haskey(props, :scales)
            sc = _as_scales(props[:scales])
            isnothing(sc) || (col_yscales = _scales_panel_y_scales(sc))
        end
        haskey(props, :facet) && _apply_facet_sugar!(spec, props[:facet])
        haskey(props, :axis) && _apply_axis_sugar!(spec, props[:axis])
        for (k, val) in props
            sk = string(k)
            # Deep-merge encoding so config adds to (not overwrites) auto-generated
            # channels. Merge a copy: the spec is extended in place by later passes,
            # and the same `Config` lowers again on every re-render.
            if sk == "encoding" && !isnothing(_as_dict(val))
                _merge_encoding_config!(spec, _owned_copy(val))
            elseif sk in ("width", "height") && haskey(spec, "spec")
                # For faceted specs, width/height go into the inner spec
                spec["spec"][sk] = val
            elseif sk == "scales" && !isnothing(_as_scales(val))
                # Handled in first pass
            elseif sk == "facet" && !isnothing(_as_nt(val))
                # Handled in first pass
            elseif sk == "axis" && !isnothing(_as_nt(val))
                # Handled in first pass
            elseif sk == "independent_scales"
                @warn "AlgebraOfVega: `config(independent_scales=$(repr(val)))` is deprecated; use `config(facet=(; linkxaxes=:none, linkyaxes=:none))` to mirror AlgebraOfGraphics." maxlog=1
                axes = _independent_axes(val)
                _merge_facet_resolve!(spec, Dict{String,Any}(ax => "independent" for ax in axes))
            elseif sk == "font_scale"
                # Scale AoV's default type sizes (_TYPE_DEFAULTS) by val
                fs = Float64(val)
                cfg = get!(spec, "config", Dict{String,Any}())
                ax = get!(cfg, "axis", Dict{String,Any}())
                ax["labelFontSize"] = round(Int, _type_default("axis", "labelFontSize") * fs)
                ax["titleFontSize"] = round(Int, _type_default("axis", "titleFontSize") * fs)
                lg = get!(cfg, "legend", Dict{String,Any}())
                lg["labelFontSize"] = round(Int, _type_default("legend", "labelFontSize") * fs)
                lg["titleFontSize"] = round(Int, _type_default("legend", "titleFontSize") * fs)
                hd = get!(cfg, "header", Dict{String,Any}())
                hd["labelFontSize"] = round(Int, _type_default("header", "labelFontSize") * fs)
                hd["titleFontSize"] = round(Int, _type_default("header", "titleFontSize") * fs)
                tt = get!(cfg, "title", Dict{String,Any}())
                tt["fontSize"] = round(Int, _type_default("title", "fontSize") * fs)
            elseif sk == "max_width"
                # Store max width in _aov for JS to cap responsive sizing
                aov = get!(spec, "_aov", Dict{String,Any}())
                aov["maxWidth"] = val
            elseif sk == "theme"
                # Per-plot host-theme choice; overrides `vega_head(theme=...)`
                _check_theme(val)
                aov = get!(spec, "_aov", Dict{String,Any}())
                aov["theme"] = string(val)
            elseif sk == "transform"
                # Keeps what AoV generated (a map's lookup, a `density()`), and
                # reaches a layer with its own data too.
                _browser_fits!(spec)
                _prepend_transform!(spec, _transform_list(val))
            elseif sk == "select" && val isa SelectGroupOptions
                # Follows a link group's click selection: lowered last, onto
                # the finished spec (`_apply_select_group!`, src/link.jl)
                selgroup_opts = val
            elseif sk == "select"
                # Collect select fields — processed after spec is built
                select_fields = _select_field_list(val)
            elseif sk == "frame"
                # Lowered last, onto the finished spec (`_apply_frame!`)
                frame_opts = val
            elseif sk == "link"
                # Runtime metadata only (`_apply_link!`)
                link_opts = val
            elseif sk == "share_params"
                share_opts = val
            elseif sk == "readout"
                # Runtime metadata only: the readout's on/off, or its options,
                # which are checked against the finished spec (src/link.jl)
                val isa ReadoutOptions ? (readout_opts = val) : (get!(spec, "_aov", Dict{String,Any}())["readout"] = val)
            elseif sk == "intervals"
                # `false` leaves the "Show intervals" switch out
                # (src/interval_switch.jl), in both drawings of an already
                # lowered ribbon too. `true` is the default and writes nothing.
                val || _each_ribbon_view!(s -> (get!(s, "_aov", Dict{String,Any}())["intervals"] = false), spec)
            elseif sk == "legend_zoom"
                # Runtime metadata only: legend selections zoom the axes
                # (src/link.jl). `false` is the default and writes nothing.
                val && (get!(spec, "_aov", Dict{String,Any}())["legendZoom"] = true)
            elseif sk == "max_sigdigits"
                # The most digits of an interval's numbers, for the tooltip's
                # calculates (`_apply_estimate_units!`) and the runtime, in both
                # drawings of a ribbon.
                _each_ribbon_view!(s -> (get!(s, "_aov", Dict{String,Any}())["maxSigdigits"] = val), spec)
            elseif sk == "data_export"
                # On the whole figure, every layer is context (`_apply_layer_options!`
                # for one summand's layers). `true` is the default and writes nothing.
                val || _mark_context!(spec)
            elseif sk == "config" && !isnothing(_as_dict(val))
                # Deep-merge a user `config(config=…)` Dict into the base config
                # rather than replacing it. The base config now carries the
                # no-truncate `labelLimit` defaults (and any `font_scale` sizes),
                # so a wholesale replace would silently drop them — re-enabling
                # truncation just because the user set some unrelated config key.
                _deep_merge_dict!(get!(spec, "config", Dict{String,Any}()), _owned_copy(val))
            else
                spec[sk] = val
            end
        end
        # Both the panel size and an offset encoding can come from config.
        _resolve_facet_offsets!(spec)
    end
    if !isnothing(select_fields)
        _browser_fits!(spec)   # they fit the rows a reader selects
        add_select_filters!(spec, v.drawable, select_fields)
    end
    auto_legend = interactive && !_has_vl_params(spec)
    interactive && add_auto_interactivity!(spec)
    # Per-column Y scales re-lower the finished faceted spec into an hconcat of
    # per-column facet views. Runs last among the lowerings so child copies
    # inherit select filters (moved per child) and auto-interactivity params
    # (inner layers) as built.
    isnothing(col_yscales) || _per_panel_y_concat!(spec, col_yscales)
    # Facet sorts can arrive via config — `scales(Row/Col/Layout=categories)`
    # sugar or a raw `encoding.sort` override — AFTER the inner lowering already
    # ran the densifier on the unsorted spec. Re-run it so a sparse row×column
    # grid never meets a sort (snag `facet-column-sor-9904da1f`); a no-op on
    # hconcat tops, unsorted specs, and already-dense grids.
    _densify_facet_sort!(spec)
    auto_legend && _add_auto_legend_interactivity!(spec)
    isnothing(frame_opts) || _apply_frame!(spec, v.drawable, frame_opts)
    isnothing(link_opts) || _apply_link!(spec, v.drawable, link_opts)
    isnothing(readout_opts) || _apply_readout!(spec, v.drawable, readout_opts)
    _check_keyed_addresses(v.drawable, selgroup_opts)
    if !isnothing(selgroup_opts)
        isnothing(frame_opts) || throw(ArgumentError(
            "config(select=(; field=:$(selgroup_opts.field), …)) and config(frame=…) both choose which rows a figure draws; give the figure one of them."))
        _apply_select_group!(spec, v.drawable, selgroup_opts)
    end
    isnothing(share_opts) || _apply_share_params!(spec, share_opts)
    spec
end

"""
    to_vegalite(spec, scales; interactive=true, auto_remap=nothing) -> Dict{String,Any}

Mirror of `AlgebraOfGraphics.draw(spec, scales(...))`: lower `spec` (a `Layer`,
`Layers`, or `VegaSpec`) to a Vega-Lite dict, then apply the AoG `Scales` override
to it. This is the second-positional-argument form; `config(scales=scales(...))`
applies the identical override inline.

Handles X/Y/Z axis scales (log/log2/log10/sqrt/symlog + `nice`/`zero`/`domain`/
`clamp`/`constant`; on a faceted figure any of these `Y` keys may instead be a
`Dict(<panel value> => value)`, which gives each listed facet panel its own value,
e.g. `scales(Y=(; domain=Dict("Ctrough" => (0.3, 3e5)), clamp=Dict("Ctrough" => true)))`),
an X/Y `label` (the axis title, in place of the mapping's label; an authored
`config(axis=(; xlabel, ylabel))` still wins, as in AoG),
a `Color`, `Marker` or `LineStyle` `label` (the legend title, including a colour bar),
and a categorical/continuous `Color` scale — `palette`
(explicit colours or a named scheme), `categories` (domain/group ORDER), `colormap`
(named scheme), `colorrange` (continuous value range; values outside it take the
colormap's end colours, or `lowclip`/`highclip`), `scale` (log/sqrt/symlog) and
`nan_color`. Any other AlgebraOfGraphics colour attribute warns that it is not lowered,
and a key AoG rejects (including `clamp`) is an `ArgumentError`. The `Color` override is merged
only into `color=` and `strokecolor=` encodings that carry a `field`, so a layer with a
deliberate field-less colour (e.g. a `pointinterval()` median dot) is never given a bare,
VL-dropped colour encoding. Each key reaches only colour encodings of its kind:
`categories`/`palette` the nominal/ordinal ones, the continuous keys the
quantitative/temporal ones, so one override configures both colours of a figure that
mixes them. A key no colour encoding of the figure can take is an `ArgumentError`, as
in AoG.
"""
function to_vegalite(v, sc::Scales; interactive::Bool=true,
                     auto_remap::Union{Nothing,NamedTuple}=nothing)
    # A bare drawable finishes as the figure `to_vegalite(v)` makes of it, so its facet
    # panels share AoG's single axis title in this form too (`_apply_single_axis_titles!`
    # reads a `VegaSpec`; before, a `Layer` skipped it here).
    v isa Union{Layer,Layers} && (v = vlspec(v))
    v = _resolved_figure(v)
    spec = _lower_vegalite(v; interactive, auto_remap)
    # Both drawings of a ribbon with an interval view take the scales, before
    # its overlap score reads the y scale.
    _each_ribbon_view!(spec) do s
        _apply_scales_sugar!(s, sc)
        # An authored `config(axis=(; xlabel, ylabel))` titles its axis over the scale's
        # `label`, as in AoG and in the `config(scales=…)` form.
        _apply_axis_labels!(s, _config_axis(v), keys(_scales_axis_titles(sc)))
        col = _scales_panel_y_scales(sc)
        isnothing(col) || _per_panel_y_concat!(s, col)
        # The sugar above can add a facet sort after the inner lowering densified
        # (or skipped an unsorted spec) — re-run so a sparse grid never meets a
        # sort (snag `facet-column-sor-9904da1f`).
        _densify_facet_sort!(s)
        haskey(get(s, "_aov", Dict()), "legendInteraction") &&
            _add_auto_legend_interactivity!(s)
    end
    _finish_vegalite!(spec, v, sc)
end

# AoV's own lowerings close with the wrap-facet and no-zero defaults, on both
# drawings of a coloured ribbon, then decide which drawing it starts in; a raw
# Vega-Lite Dict is the caller's spec, and AoV adds no default to it. The wrap
# default follows every authored count (`config(columns=…)`, a positional
# `scales(Layout=…)`), so it only fills a count nobody set.
_finish_vegalite!(spec, ::Dict, sc=nothing) = _apply_axis_category_labels!(spec)
function _finish_vegalite!(spec, v, sc=nothing)
    _each_ribbon_view!(_word_texts!, spec)
    _each_ribbon_view!(_apply_finish_defaults!, spec)
    spec = _finish_ribbon_views!(spec)
    _each_ribbon_view!(_apply_axis_defaults!, spec)
    _each_ribbon_view!(s -> _apply_single_axis_titles!(_apply_panel_labels!(s, v), v), spec)
    _each_ribbon_view!(_name_fit_rows!, spec)
    spec = _name_tables!(_record_summary!(spec, v))
    # These passes need the final layout and all authored tooltip rows.
    _each_ribbon_view!(_tie_paint_scales!, spec)
    inline = v isa VegaSpec && !isnothing(v.config) ? _as_scales(get(v.config.properties, :scales, nothing)) : nothing
    if !isnothing(inline) || !isnothing(sc)
        labelled = [name for name in (:Color, :Marker, :LineStyle)
                    if !isnothing(_legend_label(inline, name)) || !isnothing(_legend_label(sc, name))]
        isempty(labelled) || _each_ribbon_view!(s -> _separate_legend_titles!(s, labelled), spec)
    end
    _each_ribbon_view!(_apply_tooltip_titles!, spec)
    # Last, once every pass and setting that titles an axis has run.
    _each_ribbon_view!(_drop_composite_axis_names!, spec)
end

# Complete the histogram defaults, word the estimate rows in the figure's
# locale (`_word_estimates!`), then tell repeated titles apart so every row is
# shown (`_distinct_tooltip_titles`, src/vl_helpers.jl).
_apply_tooltip_titles!(spec) = spec
function _apply_tooltip_titles!(spec::Dict)
    words = _spec_locale_words(spec)
    _each_encoded(spec) do node, _
        enc = node["encoding"]
        source = pop!(node, _AOV_HISTOGRAM, nothing)
        enc isa AbstractDict || return
        isnothing(source) || _histogram_tooltip!(node, source, get(spec, "config", nothing))
        tt = get(enc, "tooltip", nothing)
        tt isa AbstractVector || return
        _word_estimates!(tt, words)
        length(tt) > 1 || return
        distinct = _distinct_tooltip_titles(tt)
        distinct === tt || (enc["tooltip"] = distinct)
    end
    spec
end
# Whether a tooltip list of `spec` repeats a title (`_apply_tooltip_titles!` would change it).
function _repeats_tooltip_titles(spec::Dict)
    found = false
    _each_encoded(spec) do node, _
        enc = node["encoding"]
        tt = enc isa AbstractDict ? get(enc, "tooltip", nothing) : nothing
        found || (found = tt isa AbstractVector && length(tt) > 1 &&
            !allunique(Iterators.filter(!isnothing, (_tooltip_key(t) for t in tt))))
    end
    found
end
# Log tick values and tick counts, again once a ribbon's interval drawing is
# built (it gets x encodings of its own); every pass keeps what is set.
_apply_axis_defaults!(spec) = _apply_axis_category_labels!(_apply_interval_switch!(_apply_ref_labels!(_apply_label_legends!(_apply_legend_swatches!(_apply_tooltip_time!(_apply_tick_cap!(_apply_listed_ticks!(_apply_log_ticks!(spec)))))))))
_apply_finish_defaults!(spec) = _apply_legend_frame_default!(_apply_estimate_units!(_apply_tooltip_time!(_apply_interval_offset_order!(_apply_finish_defaults_inner!(spec)))))
_apply_finish_defaults_inner!(spec) = _apply_ink_paint!(_fit_gradient_labels!(_one_paint_guide!(_heatmap_seams!(_apply_tick_cap!(_apply_listed_ticks!(_apply_log_ticks!(_apply_log_domain_filters!(_apply_log_bar_base!(_apply_no_zero_default!(_apply_wrap_default!(spec)))))))))))

# Half a legend label's width. Vega expressions cannot measure text, so it counts
# characters at 0.54 em each: about Arial's digits (0.556 em), and wide for `.`, `,`
# and spaces (0.278 em), so a label that fits by less than that error moves a few
# pixels in. A wider font's overhang stays inside the view's 5 px padding.
const _GRADIENT_LABEL_HALF = "0.27 * item.fontSize * length('' + item.text)"
# How far to move a centred label along its gradient so that it lies within it:
# `item.x` is `datum.perc` of the gradient's length, so `item.x * (1 - perc) / perc`
# is the distance to the far end.
# LOCKSTEP: `_GRADIENT_LABEL_DX` in vendor/aov-runtime.js.
const _GRADIENT_LABEL_DX = "item.align === 'center' ? clamp(0, $_GRADIENT_LABEL_HALF - item.x, " *
    "item.x * (1 - datum.perc) / datum.perc - $_GRADIENT_LABEL_HALF) : 0"
const _COLOUR_LEGEND_CHANNELS = ("color", "fill", "stroke")

"""A label of a continuous colour's legend lies within its gradient, so the canvas never
cuts it. A horizontal gradient centres each label on its value unless the value is exactly
an end of the domain, and Vega's legend layout makes no room for what hangs past the start;
a fitted figure with an authored `gradientLength` makes none past the end either. The canvas
then cuts the label's outer digits and the legend states a false number: `−102,5 Tsd.` reads
`2,5 Tsd.`. So each label gets a `dx` that moves it just far enough, and one whose
estimated width fits gets 0.

The expression reads the label's own position, text and font size, because lowering knows
none of them: the default `gradientLength` is the signal `clamp(width, 100, 200)`, and a
legend's text can be any `labelExpr`. No `config.legend` key reaches a label's position, so
this sits on each encoding. An authored `dx` is kept, and `legend: null` stays
(snag `horizontal-gradi-806cacbf`).

A vertical gradient, the default, never centres a label, so its legend gets no `dx` and a
default figure carries no expression: a host that takes data only, such as the KB's
`kb-aov/v1` briefs, draws it as lowered (snag `continuous-colou-3d1501d0`). Where the
runtime lays a legend across by itself, above the plot of a narrow page, it adds the same
`dx` (`_gradientLabelsPatch`, vendor/aov-runtime.js)."""
_fit_gradient_labels!(spec) = spec
function _fit_gradient_labels!(spec::Dict)
    config = _as_dict(get(spec, "config", nothing))
    shared = isnothing(config) ? nothing : _as_dict(get(config, "legend", nothing))
    _fit_gradient_labels!(spec, something(shared, Dict{String,Any}()))
end
_fit_gradient_labels!(spec, ::Dict) = spec
function _fit_gradient_labels!(spec::Dict, shared::Dict)
    enc = _as_dict(get(spec, "encoding", nothing))
    if !isnothing(enc)
        for channel in _COLOUR_LEGEND_CHANNELS
            def = _as_dict(get(enc, channel, nothing))
            (isnothing(def) || _color_kind(def) !== :continuous) && continue
            legend = get(def, "legend", Dict{String,Any}())
            legend isa Dict || continue     # `legend: null` draws none
            _gradient_may_lie_across(legend, shared) || continue
            guides = get(legend, "encoding", Dict{String,Any}())
            labels = get(guides, "labels", Dict{String,Any}())
            haskey(labels, "dx") && continue
            dx = Dict{String,Any}("value" => Dict{String,Any}("expr" => _GRADIENT_LABEL_DX))
            def["legend"] = merge(legend, Dict{String,Any}("encoding" =>
                merge(guides, Dict{String,Any}("labels" => merge(labels, Dict{String,Any}("dx" => dx))))))
        end
    end
    foreach(v -> _fit_gradient_labels!(v, shared), _child_views(spec))
    spec
end

# Whether a gradient with this `legend` lies across, under the figure's `config.legend`
# (`shared`): Vega-Lite's rule (`getDirection`), an authored direction first, then the side
# it stands on, then the direction Vega itself reads from the config. Only a gradient known
# to stand upright is ruled out, so a direction or side that is a signal may lie across.
function _gradient_may_lie_across(legend::Dict, shared::Dict)
    for direction in (get(legend, "direction", nothing), get(shared, "gradientDirection", nothing))
        isnothing(direction) || return string(direction) != "vertical"
    end
    side = something(get(legend, "orient", nothing), get(shared, "orient", nothing), "right")
    string(side) in ("left", "right", "none") || return true
    string(something(get(shared, "direction", nothing), "vertical")) != "vertical"
end

# The width of a heatmap cell's own-colour stroke, in px: the narrowest that
# leaves no background showing between cells at a device scale of 1 or more
# (1 px left 1.2 % of it at scale 1, the 0.7 px §4a gives maps 4.7 %).
const _HEATMAP_STROKE_WIDTH = 1.5

"""A heatmap draws one continuous surface, as Makie draws it. Vega antialiases each cell's
edges on its own, so where two cells meet on a fractional pixel each covers it in part and
the page background shows through: a lattice of lines over every heatmap, about a quarter
of the background in each seam pixel, a light grey grid on a dark page (snag
`draw-a-numeric-h-450a4bc9`). Vega has no `shape-rendering` and canvas no other way to stop
the antialiasing, so each cell (a mark with the `aov-heatmap` style) is stroked in its own
colour instead: the stroke reaches past its edge into the neighbour, which covers the seam.

The stroke copies the unit's colour encoding as it stands after every scale override, raw
encoding override and `lowclip`/`highclip` condition, so it paints what the fill paints and
draws no guide of its own (`_one_paint_guide!`): the fill's colour bar is the only one. A
`nan_color` reaches the stroke too, which Vega-Lite would otherwise drop with the cell. Only
a continuous colour is stroked: a categorical one's legend selection dims a cell's fill and
stroke alike, and their overlap would draw the lattice it removes. A unit is left as written
when it strokes itself (a `strokecolor=` mapping, a fixed stroke colour or `stroke=:ink`) or
is translucent (`alpha`, `opacity` or `fillOpacity` below 1, or mapped), where the overlap
would show; an authored `strokeWidth` sets the stroke's width, and 0 draws none."""
_heatmap_seams!(spec) = spec
function _heatmap_seams!(spec::Dict)
    _stroke_heatmap_cells!(spec) || return spec
    cfg = get(spec, "config", nothing)
    scale = cfg isa AbstractDict ? get(cfg, "scale", nothing) : nothing
    invalid = scale isa AbstractDict ? get(scale, "invalid", nothing) : nothing
    invalid isa AbstractDict && haskey(invalid, "color") && !haskey(invalid, "stroke") &&
        (invalid["stroke"] = deepcopy(invalid["color"]))
    spec
end

# Whether this unit, or one inside it, got a stroke.
function _stroke_heatmap_cells!(d::AbstractDict)
    stroked = false
    _each_view(v -> stroked |= _stroke_heatmap_unit!(v), d)
    stroked
end

function _stroke_heatmap_unit!(unit::AbstractDict)
    mark, enc = get(unit, "mark", nothing), _as_dict(get(unit, "encoding", nothing))
    mark isa AbstractDict && !isnothing(enc) || return false
    styles = get(mark, "style", nothing)
    _uses_style_name(styles, _AOV_HEATMAP) || return false
    color = _as_dict(get(enc, "color", nothing))
    !isnothing(color) && haskey(color, "field") && _color_kind(color) === :continuous || return false
    (haskey(enc, "stroke") || haskey(mark, "stroke") || _uses_style_name(styles, "aov-ink-stroke")) && return false
    any(k -> haskey(enc, k), ("opacity", "fillOpacity")) && return false
    any(k -> !(get(mark, k, 1) isa Real) || get(mark, k, 1) < 1, ("opacity", "fillOpacity")) && return false
    width = get!(mark, "strokeWidth", _HEATMAP_STROKE_WIDTH)
    width isa Real && width <= 0 && return false
    stroke = deepcopy(color)
    delete!(stroke, "legend")
    enc["stroke"] = stroke
    true
end

"""A continuous stroke that paints what its unit's fill paints draws no guide of its own
(`legend: null`), so the fill's colour bar is the only one: the heatmap seam stroke
(`_heatmap_seams!`) and a `strokecolor=` on the `color=` column that differs from it in
nothing else (aov-use §4a's seamless map). Vega-Lite merges two matching guides only when
both reach one view's legends. A figure that also colours a layer by category has its colour
resolved per layer, so the fill's guide stays in its own layer while the stroke's, the only
stroke in the figure, goes to the shared one, and the colour bar was drawn twice (snag
`rendered-portfol-820ec3a2`). A stroke whose legend is written, or that differs from the
fill in anything but its legend, keeps its guide. A categorical one keeps the merged symbol
legend, whose symbols draw both channels."""
_one_paint_guide!(spec) = spec
function _one_paint_guide!(spec::Dict)
    enc = _as_dict(get(spec, "encoding", nothing))
    if !isnothing(enc)
        color, stroke = _as_dict(get(enc, "color", nothing)), _as_dict(get(enc, "stroke", nothing))
        !isnothing(color) && !isnothing(stroke) && haskey(color, "field") && !haskey(stroke, "legend") &&
            _color_kind(color) === :continuous && _paints_alike(color, stroke) && (stroke["legend"] = nothing)
    end
    foreach(_one_paint_guide!, _child_views(spec))
    spec
end
# Two colour encodings equal in every key but `legend`.
_paints_alike(a::AbstractDict, b::AbstractDict) =
    all(k -> k == "legend" || haskey(b, k) && b[k] == a[k], keys(a)) && all(k -> k == "legend" || haskey(a, k), keys(b))

"""
    add_select_filters!(spec, drawable, fields)

Add dropdown filter widgets for the given fields. Extracts unique values from
the data and injects VL `params` with `bind: {input: "select"}` + expression filters.

Usage via config: `config(select=:origin)` or `config(select=[:origin, :cylinders])`.
Each field gets a dropdown with "All" + sorted unique values.
"""
_drawable_table(l::Layer) = extract_data(l)
function _drawable_table(ls::Layers)
    for l in ls.layers
        t = extract_data(l)
        isnothing(t) || return t
    end
    nothing
end
_drawable_table(_) = nothing

function add_select_filters!(spec::Dict{String,Any}, drawable, fields)
    table = _drawable_table(drawable)
    isnothing(table) && return spec

    params = get!(spec, "params", Dict{String,Any}[])
    transforms = get!(spec, "transform", Dict{String,Any}[])

    # For layered specs, transforms go at the top level (shared data)
    # For single-view specs, they also go at the top level
    used = Set{String}(string(get(p, "name", "")) for p in params)
    union!(used, ("select_$f" for f in fields if _vl_identifier("select_$f")))
    for field in fields
        field_str = string(field)
        param_name = "select_$(field_str)"
        if !_vl_identifier(param_name)
            param_name = "select_" * bytes2hex(codeunits(field_str))
            while param_name in used
                param_name *= "_"
            end
        end
        push!(used, param_name)

        # Get unique values
        field in Tables.columnnames(table) || continue
        vals = sort(unique(Tables.getcolumn(table, field)))

        # Add param with dropdown binding
        push!(params, Dict{String,Any}(
            "name" => param_name,
            "value" => nothing,  # null = show all
            "bind" => Dict{String,Any}(
                "input" => "select",
                "options" => [nothing; vals],
                "labels" => ["All"; [string(v) for v in vals]],
                "name" => "$(field_str): ",
            ),
        ))

        # Add filter transform
        push!(transforms, Dict{String,Any}(
            "filter" => "$(param_name) === null || $(_vl_key_expr(field_str)) === $(param_name)",
        ))
    end

    spec
end

const _AUTO_LEGEND_MODE = :highlight

# Vega-Lite shares one colour scale across a composition and merges the legends
# of a shared scale into one, whatever fields its units colour by. An explicit
# independent colour scale or legend gives each child its own legend. The other
# channels' legends do the same.
function _independent_legend(node::Dict, channel)
    resolve = something(_as_dict(get(node, "resolve", nothing)), Dict())
    any(("scale", "legend")) do key
        part = _as_dict(get(resolve, key, nothing))
        !isnothing(part) && get(part, channel, nothing) == "independent"
    end
end

# Walk composition nodes, carrying inherited data/encoding into each unit and
# numbering the scope of its `channel` legend. The units belong to the fresh
# lowering output; caller tables remain read-only.
function _legend_units!(out, node::Dict; data=nothing, encoding=Dict{String,Any}(),
        scope=1, scopes=Ref(1), channel="color")
    data = get(node, "data", data)
    enc = merge(encoding, get(node, "encoding", Dict{String,Any}()))
    children = _child_views(node)
    if isempty(children)
        haskey(node, "mark") && push!(out, (; unit=node, data, encoding=enc, scope))
    else
        split = _independent_legend(node, channel)
        for child in children
            _legend_units!(out, child; data, encoding=enc, scopes, channel,
                scope=split ? (scopes[] += 1) : scope)
        end
    end
    out
end

_has_vl_params(node::Dict) = _any_view(v -> haskey(v, "params"), node)

# Clear only our own generated definitions. Required when a later lowering or
# the channel picker copies/remaps units; explicit user parameters are untouched.
function _clear_auto_legend!(unit::Dict)
    meta = pop!(unit, "_aovLegend", nothing)
    isnothing(meta) && return
    if haskey(unit, "params")
        unit["params"] = [p for p in unit["params"] if get(p, "name", nothing) ∉ meta["params"]]
        isempty(unit["params"]) && delete!(unit, "params")
    end
    if meta["dimmed"]
        if isnothing(meta["opacity"])
            delete!(unit["encoding"], "opacity")
        else
            unit["encoding"]["opacity"] = meta["opacity"]
        end
    end
    if get(meta, "dimmedParts", false)
        delete!(unit["encoding"], "strokeOpacity")
        delete!(unit["encoding"], "fillOpacity")
    end
    if get(meta, "autoSymbolOpacity", false)
        color = get(unit["encoding"], "color", nothing)
        legend = color isa AbstractDict ? get(color, "legend", nothing) : nothing
        if legend isa AbstractDict && get(legend, "symbolOpacity", nothing) == 1
            delete!(legend, "symbolOpacity")
            isempty(legend) && delete!(color, "legend")
        end
    end
    if haskey(meta, "domain")
        color = get(unit["encoding"], "color", nothing)
        scale = color isa AbstractDict ? get(color, "scale", nothing) : nothing
        if scale isa AbstractDict && get(scale, "domain", nothing) == meta["domain"]
            delete!(color["scale"], "domain")
            isempty(color["scale"]) && delete!(color, "scale")
        end
    end
    if meta["filtered"]
        unit["transform"] = meta["transform"]
        isempty(unit["transform"]) && delete!(unit, "transform")
    end
end

_legend_has_field(value, field) = false
_legend_has_field(value::AbstractDict, field) =
    get(value, "field", nothing) == field || any(v -> _legend_has_field(v, field), values(value))
_legend_has_field(value::AbstractVector, field) = any(v -> _legend_has_field(v, field), value)

# The categorical field a unit draws a colour legend for, or `nothing`.
function _legend_color_field(info)
    color = _as_dict(get(info.encoding, "color", nothing))
    isnothing(color) && return nothing
    get(color, "type", "") in ("nominal", "ordinal") || return nothing
    haskey(color, "field") || return nothing
    any(k -> haskey(color, k), ("aggregate", "bin", "timeUnit")) && return nothing
    get(color, "legend", true) === nothing && return nothing
    get(color, "scale", true) === nothing && return nothing
    string(color["field"])
end

# A datum passes one legend's test when nothing is selected, when it has none of
# the tested fields, or when a tested field holds a selected entry. The legend
# stores clicked entries under its bound (first) field; another field of a
# merged legend is tested with Vega-Lite's own legend-entry expression.
function _legend_test(name, bound, fields)
    valid = ["isValid(" * _vl_field_expr(f) * ")" for f in fields]
    absent = length(valid) == 1 ? "!" * only(valid) : "!(" * join(valid, " || ") * ")"
    selected = name * "[" * _vl_json(bound) * "]"
    Dict{String,Any}("or" => Any[absent; [f == bound ?
        Dict{String,Any}("param" => name, "empty" => true) :
        "!length(data(" * _vl_json(name * "_store") * ")) || (" * selected *
            " && indexof(" * selected * ", " * _vl_field_expr(f) * ") >= 0)"
        for f in fields]])
end

_legend_opacity(predicate, base) = Dict{String,Any}("condition" => Dict{String,Any}(
    "test" => predicate, "value" => base), "value" => 0.15 * base)

function _apply_legend_response!(::Val{:highlight}, unit, enc, predicate, meta)
    opacity = get(enc, "opacity", nothing)
    opacity isa AbstractDict && haskey(opacity, "condition") && return
    # Preserve data-driven opacity, existing conditions, and pad suppression.
    mark = something(_as_dict(get(unit, "mark", nothing)), Dict())
    base = isnothing(opacity) ? get(mark, "opacity", 1) :
        get(something(_as_dict(opacity), Dict()), "value", nothing)
    base isa Real || return
    if _layer_mark_type(unit) == "errorbar"
        # A single opacity would replace the rule's and caps' own opacities.
        # Multiply their stroke and fill instead, preserving both at rest.
        (haskey(enc, "strokeOpacity") || haskey(enc, "fillOpacity")) && return
        function paint(part, channel)
            props = get(mark, part, nothing)
            _is_part_object(props) ? get(_part_dict(props), channel, 1) : 1
        end
        stroke, fill = paint("rule", "strokeOpacity"), paint("ticks", "fillOpacity")
        (stroke isa Real && fill isa Real) || return
        meta["dimmedParts"] = true
        enc["strokeOpacity"] = _legend_opacity(predicate, stroke)
        enc["fillOpacity"] = _legend_opacity(predicate, fill)
        return
    end
    meta["dimmed"] = true
    enc["opacity"] = _legend_opacity(predicate, base)
end

function _apply_legend_response!(::Val{:filter}, unit, enc, predicate, meta)
    meta["transform"] = deepcopy(get(unit, "transform", Any[]))
    meta["filtered"] = true
    unit["transform"] = vcat(meta["transform"], Any[Dict{String,Any}("filter" => predicate)])
end

function _add_auto_legend_interactivity!(spec::Dict; mode=_AUTO_LEGEND_MODE)
    # One selection per colour legend. Vega-Lite names a merged legend after its
    # first field, so the selection projects that field and is owned by the
    # first primitive unit colouring by it. A unit-owned selection binds the shared legend
    # without VL cloning tuple signals into every sibling layer. Its global
    # predicate spans all facets.
    units = _legend_units!(Any[], spec)
    foreach(info -> _clear_auto_legend!(info.unit), units)
    units = _legend_units!(Any[], spec)
    legends = Dict{Int,Any}()
    order = Int[]
    for info in units
        _unit_is_composite(info.unit) && continue  # Vega-Lite drops params on composites
        field = _legend_color_field(info)
        isnothing(field) && continue
        legend = get!(legends, info.scope) do
            push!(order, info.scope)
            (; owner=info.unit, fields=String[])
        end
        field in legend.fields || push!(legend.fields, field)
    end
    isempty(order) && return spec
    names = Dict(s => i == 1 ? "legend_selection" : "legend_selection_$i" for (i, s) in enumerate(order))
    get!(spec, "_aov", Dict{String,Any}())["legendInteraction"] = string(mode)
    for info in units
        unit = info.unit
        composite = _unit_is_composite(unit)
        composite && _layer_mark_type(unit) != "errorbar" && continue
        rows = isnothing(info.data) ? Any[] : get(info.data, "values", Any[])
        carries(f) = _legend_has_field(info.encoding, f) || _rows_have_key(rows, _vl_field_name(f))
        # A unit coloured by a legend's field answers to that field alone.
        own = _legend_color_field(info)
        tests = Any[]
        for s in order
            fields = legends[s].fields
            shared = info.scope == s && own in fields
            composite && !shared && continue  # only follow the bar's own colour legend
            tested = shared ? [own] : filter(carries, fields)
            isempty(tested) || push!(tests, (s, tested))
        end
        isempty(tests) && continue
        enc = Dict{String,Any}(info.encoding)
        unit["encoding"] = enc
        meta = Dict{String,Any}("params" => String[], "dimmed" => false, "filtered" => false,
            "opacity" => deepcopy(get(enc, "opacity", nothing)),
            # Highlighting owns opacity, not transforms. Later log finishing
            # must not change its unused undo record on a legend refresh.
            "transform" => Any[])
        unit["_aovLegend"] = meta
        color = _as_dict(get(enc, "color", nothing))
        # A leading rule or cap with an opacity makes Vega-Lite keep a static
        # symbol encoding instead of the shared legend's click handlers.
        if composite && !haskey(something(_as_dict(get(color, "legend", nothing)), Dict()), "symbolOpacity")
            _set_legend!(info, "color", Dict{String,Any}("symbolOpacity" => 1))
            meta["autoSymbolOpacity"] = true
            enc = unit["encoding"]
            color = enc["color"]
        end
        if mode == :filter && !isnothing(color) && haskey(color, "field") &&
                get(color, "scale", true) !== nothing &&
                !haskey(get(color, "scale", Dict()), "domain")
            field = _vl_field_name(color["field"])
            domain = unique(Any[v for peer in units for v in
                _field_values(isnothing(peer.data) ? Any[] : get(peer.data, "values", Any[]), field)
                if !isnothing(v)])
            if !isempty(domain)
                color = Dict{String,Any}(color)
                generated_domain = Dict("unionWith" => domain)
                scale = Dict{String,Any}(get(color, "scale", Dict()))
                scale["domain"] = generated_domain
                color["scale"] = scale
                enc["color"] = color
                meta["domain"] = deepcopy(generated_domain)
            end
        end
        for (s, _) in tests
            legends[s].owner === unit || continue
            push!(get!(unit, "params", Any[]), Dict{String,Any}("name" => names[s],
                "select" => Dict{String,Any}("type" => "point", "fields" => [first(legends[s].fields)]),
                "bind" => "legend"))
            push!(meta["params"], names[s])
        end
        predicate = Dict{String,Any}("and" => Any[
            _legend_test(names[s], first(legends[s].fields), tested) for (s, tested) in tests])
        _apply_legend_response!(Val(mode), unit, enc, predicate, meta)
    end
    spec
end

# The sublayer that carries a layered figure's zoom/pan selection, and the
# channels it zooms: the first one that encodes every zoomed channel. Vega-Lite
# projects a selection only on the channels of the unit that defines it
# ("Cannot project a selection on encoding channel y, which has no field"), so
# on a band drawn first — a `VSpan` (x only) or `VLines` rule behind a scatter —
# the y axis lost its zoom and pan. With no layer encoding them all, the one
# that encodes the most, the first on a tie, zooming the channels it encodes.
# A composite mark (`errorbar`, `errorband`, `boxplot`) holds no selection:
# Vega-Lite drops one with "Selection not supported for errorbar yet.", so a
# faceted figure whose first layer was a `Rangebars` had no pan or zoom (snag
# `drew-a-faceted-f-c1afd58d`). Composite layers are passed over; their marks
# still zoom through the scales they share with the owner. So is a computed fit's
# band, which the page may drop (`_browser_fits!`): its line, right after it,
# stays, and with it the names of the zoom's signals. `nothing` when no other
# layer encodes a zoomed channel.
function _zoom_owner(layers::AbstractVector, channels)
    encoded(l) = (enc = get(l, "encoding", nothing);
        enc isa AbstractDict ? filter(ch -> haskey(enc, ch), channels) : String[])
    best = nothing
    for l in layers
        (l isa AbstractDict && !_unit_is_composite(l) && !_is_fit_band(l)) || continue
        chs = encoded(l)
        length(chs) == length(channels) && return (l, chs)
        length(chs) > length(something(best, (nothing, String[]))[2]) && (best = (l, chs))
    end
    best
end

# The channels a view's zoom takes: each of x and y that the view, or the first of
# its layers to do so, draws as a quantity. An aggregate (a count, a mean) is
# left out: Vega-Lite cannot project a selection on one.
_zoom_channels(view::Dict) = filter(["x", "y"]) do ch
    own = _as_dict(get(view, "encoding", nothing))
    encs = !isnothing(own) && haskey(own, ch) ? Any[own] :
        Any[get(l, "encoding", nothing) for l in something(_as_vec(get(view, "layer", nothing)), Any[])]
    defs = (_as_dict(get(e, ch, nothing)) for e in encs if e isa AbstractDict)
    def = Iterators.peel(Iterators.filter(d -> !isnothing(d) && get(d, "type", nothing) == "quantitative", defs))
    !isnothing(def) && !_vl_agg(first(def))
end

# Gives a view (a figure, or a facet's cell) its zoom and pan. A layered view's
# goes on one of its layers (`_zoom_owner`): on the view, Vega-Lite would repeat
# the selection's signals per layer and fail.
function _add_auto_zoom!(view::Dict)
    channels = _zoom_channels(view)
    layers = something(_as_vec(get(view, "layer", nothing)), Any[])
    owner = isempty(channels) ? nothing : isempty(layers) ? (view, channels) : _zoom_owner(layers, channels)
    isnothing(owner) && return
    unit, chs = owner
    push!(get!(unit, "params", Dict{String,Any}[]), _auto_zoom_param(chs))
    _keep_own_clips!(view)
end

# Vega-Lite's default wheel! consumes even a sideways swipe and sets a zoom
# extent at factor 1. Filter before consumption so the browser can scroll the
# frame. A trackpad pinch arrives as a Ctrl-wheel and always belongs to zoom.
_auto_zoom_param(channels) = Dict{String,Any}(
    "name" => _AUTO_ZOOM,
    "select" => Dict{String,Any}(
        "type" => "interval", "encodings" => collect(channels),
        "zoom" => "wheel![event.ctrlKey || abs(event.deltaY) >= abs(event.deltaX)]",
    ),
    "bind" => "scales",
)

# A map pans and zooms through its one projection. Vega fits the projection's
# target (an authored `fit`, else what the map draws) into its pixel `extent`,
# so a signal-driven extent `[[x, y], [x + k·w, y + k·h]]` zooms the fitted map
# by `k` and moves it by `(x, y)` for every projection type, and every layer
# (polygons, lon/lat marks, `scale('projection', …)` expressions) follows. At
# rest, `{k: 1, x: 0, y: 0}`, the extent is the frame and the map is exactly
# the fitted one. The mouse gestures are signal handlers in the spec, so a bare
# `to_html` embed pans and zooms too:
# - wheel: zoom around the pointer, at the rate Vega-Lite's x/y zoom uses. It
#   reads the pointer in the coordinates of the group it is over
#   (`x(group())`, a facet cell), since a facet's cells share the one
#   projection, each in its own frame;
# - a left-button drag: pan, until the button is released anywhere.
# Touch is the runtime's (`_mapPinch`): two fingers pinch-zoom and pan, and
# one finger still scrolls the page. A touch handler in the spec cannot do
# that: Vega cancels every view event it listens to except the wheel (its
# default `events` config), which would stop one-finger scrolling and taps,
# and it cancels them only after a running redraw, too late to hold off the
# page's own pinch zoom. The runtime also adds the reset control, carries the
# zoom across re-embeds and cuts marks at the frame once zoomed (`_mapZoom`,
# `_panZoomClip`). The wheel handler cancels every turn (`consume`), for an
# embed of the bare spec; a page with AoV's runtime, or `to_html`'s, drops that
# cancel and leaves a turn the zoom cannot follow to the page instead
# (`_mapWheelTaken`, `_MAP_WHEEL_JS`), since `consume` cannot depend on the
# zoom. LOCKSTEP: `_AOV_ZOOM` and `_MAP_ZOOM_MAX` in vendor/aov-runtime.js,
# `_mapWheelTaken` there and `_MAP_WHEEL_JS` (src/to_html.jl) for the wheel
# rule, and `_PAN_ZOOM_CLIP_JS` (src/to_html.jl).
const _AOV_ZOOM = "aov_zoom"
const _MAP_ZOOM_MAX = 1000
# Whether the map is off its fitted view, as a Vega expression. Zooming back
# seldom lands on `{k: 1, x: 0, y: 0}` exactly (one wheel notch in and one out
# leave `k = 1.0000000000000002`), so a rounding error is still at rest.
# LOCKSTEP: `_MAP_MOVED` and `_mapZoomAtRest` (vendor/aov-runtime.js).
const _MAP_ZOOM_MOVED = "abs($_AOV_ZOOM.k - 1) > 1e-9 || abs($_AOV_ZOOM.x) > 1e-6 || abs($_AOV_ZOOM.y) > 1e-6"
function _map_zoom_params()
    z, drag = _AOV_ZOOM, "$(_AOV_ZOOM)_drag"
    # The zoom about the pointer to scale k: the point under it stays put.
    k = "clamp($z.k * pow(1.001, -event.deltaY * pow(16, event.deltaMode)), 1, $_MAP_ZOOM_MAX)"
    px, py = "x(group())", "y(group())"
    wheel = "{k: $k, x: $px - $k / $z.k * ($px - $z.x), y: $py - $k / $z.k * ($py - $z.y)}"
    press = Dict{String,Any}("type" => "mousedown", "filter" => "event.button === 0")
    release = Dict{String,Any}("source" => "window", "type" => "mouseup")
    Dict{String,Any}[
        Dict{String,Any}("name" => drag, "value" => nothing, "on" => Any[
            Dict{String,Any}("events" => press, "update" => "{x: x(), y: y(), zx: $z.x, zy: $z.y}"),
            Dict{String,Any}("events" => release, "update" => "null")]),
        Dict{String,Any}("name" => z, "value" => Dict{String,Any}("k" => 1, "x" => 0, "y" => 0), "on" => Any[
            Dict{String,Any}("events" => Dict{String,Any}("type" => "wheel", "consume" => true), "update" => wheel),
            Dict{String,Any}("events" => Dict{String,Any}("source" => "window", "type" => "mousemove",
                    "consume" => true, "between" => Any[press, release]),
                "update" => "$drag ? {k: $z.k, x: $drag.zx + x() - $drag.x, y: $drag.zy + y() - $drag.y} : $z")]),
    ]
end

# Every projection the spec's units draw through (they are one map's, shared by
# `_share_map_projection!`), in the order Vega-Lite merges them.
_map_projections!(out, _) = out
function _map_projections!(out, d::AbstractDict)
    p = get(d, "projection", nothing)
    p isa AbstractDict && push!(out, d)
    for k in ("layer", "spec")
        v = get(d, k, nothing)
        v isa AbstractVector ? foreach(x -> _map_projections!(out, x), v) : _map_projections!(out, v)
    end
    out
end

# Whether the spec is drawn in facet cells, whose size Vega-Lite names
# `child_width`/`child_height` (the operator form, or a single view's
# `column`/`row`/`facet` encoding).
function _faceted_spec(spec::AbstractDict)
    haskey(spec, "facet") && return true
    enc = get(spec, "encoding", nothing)
    enc isa AbstractDict && any(k -> haskey(enc, k), ("column", "row", "facet"))
end

# Gives a map figure its pan and zoom: the gesture params at the top level and
# the zoom's extent on every unit's projection. A projection placed by the
# author (`scale`, `translate`, `extent` or `size`) is not fitted, so it is left
# alone, as is any figure that already carries params.
function _add_map_zoom!(spec::Dict{String,Any})
    units = _map_projections!(Any[], spec)
    isempty(units) && return false
    _has_vl_params(spec) && return true
    any(u -> any(k -> haskey(u["projection"], k), ("scale", "translate", "extent", "size")), units) && return true
    w, h = _faceted_spec(spec) ? ("child_width", "child_height") : ("width", "height")
    z = _AOV_ZOOM
    extent = "[[$z.x, $z.y], [$z.x + $z.k * $w, $z.y + $z.k * $h]]"
    for u in units
        # A fresh Dict: the projection may be shared with the term that set it.
        u["projection"] = merge(u["projection"], Dict{String,Any}("extent" => Dict{String,Any}("expr" => extent)))
    end
    spec["params"] = _map_zoom_params()
    true
end

"""
    add_auto_interactivity!(spec)

Add zoom/pan and point hover parameters without overriding user parameters.
A map figure (a `geoshape`, with any lon/lat layers) pans and zooms through its
projection instead (`_add_map_zoom!`).
Legend selection is added separately after facet/concat lowering, so a selection
has exactly one unit owner even when per-column scale lowering copies layers.
"""
function add_auto_interactivity!(spec::Dict{String,Any})
    # A map has no x/y axes: it zooms through its projection, and its one
    # unit is a geoshape, so no nearest-point hover applies either.
    _add_map_zoom!(spec) && return spec
    # An AoV figure lowered again (`VegaSpec(to_vegalite(…), nothing)`, as a
    # consumer that edits the lowered Dict passes it on) already carries its
    # zoom in a sublayer: a second one would sit beside it in the same unit.
    _has_auto_zoom(spec) && return spec
    # A facet zooms per cell, whatever parameters the figure itself has.
    faceted = haskey(spec, "facet")
    view = faceted ? _as_dict(get(spec, "spec", nothing)) : spec
    # No interactivity beside parameters the user defined (via config), nor on a
    # figure that is one composite mark (boxplot, errorbar, errorband), which has
    # no unit that can hold a selection.
    (isnothing(view) || haskey(view, "params") || _unit_is_composite(view)) && return spec
    _add_auto_zoom!(view)

    # Nearest-point tooltip for point marks only.
    # VL doesn't support "nearest" for line or area marks. Its Voronoi overlay
    # would answer the pointer for a layer that lets it through.
    mark, enc = get(view, "mark", nothing), get(view, "encoding", nothing)
    if !faceted && _mark_type(mark) == "point" && !_is_passive_mark(mark) && !isnothing(enc) && haskey(enc, "tooltip")
        push!(get!(spec, "params", Dict{String,Any}[]), Dict{String,Any}(
            "name" => "hover_nearest",
            "select" => Dict{String,Any}("type" => "point", "on" => "pointerover", "nearest" => true),
        ))
    end
    spec
end

# Also accept raw Dicts (passthrough)
function to_vegalite(d::Dict; interactive::Bool=true, auto_remap::Union{Nothing,NamedTuple}=nothing)
    isnothing(auto_remap) || throw(ArgumentError("to_vegalite: `auto_remap` needs the plot spec (a Layer, Layers or VegaSpec with layer data), not an already-lowered Vega-Lite Dict — it no longer carries the layer tables the picker resolves channels from."))
    d
end
