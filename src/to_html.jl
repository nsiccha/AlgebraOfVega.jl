"""
    to_html(spec; id, width, height, source, base)

Serialize a bare drawable as an HTML fragment using the canvas renderer.
`id`, `width`, and `height` override the figure's identity and size.
For a standalone document with host-theme support, pass `to_node(spec)` to the
node overload instead. Library delivery uses the `source` and `base` options
described by [`vega_head`](@ref).
"""
function to_html(spec; id=nothing, width=nothing, height=nothing,
        source::Symbol=:cdn, base::AbstractString="/vendor")
    vl = _report_size!(_as_vl_dict(spec), width, height)
    id = _sanitize_id(something(id, "vega-" * string(abs(hash(_vl_json(vl))), base=16)))
    # A layer without a facet field (a reference `VLines` with no panel column)
    # is drawn in every panel, as `to_node` draws it; this bare page has no
    # runtime to do it, so before, it drew an extra "undefined" panel (snag
    # `a-wrapped-facet-b4224030`). Writes copies only (`_as_vl_dict` is shallow).
    _broadcast_cross_source_layers!(vl)
    # Repeated tooltip titles are told apart as `to_vegalite` does, so every
    # row shows: a hand-written spec has not been through it and this page has
    # no runtime to do it. On a copy, since the spec's nodes are the caller's.
    if spec isa Dict && _repeats_tooltip_titles(vl)
        vl = _apply_tooltip_titles!(deepcopy(vl))
    end
    # The page spaces its ticks as the runtime does (src/tick_rule.jl), so it
    # draws without the lowering's fallback counts, and its compiled y scales
    # tell an authored `nice` from Vega-Lite's default (src/y_range.jl).
    vl = _with_kept_nice(_without_tick_caps(vl))
    json = _vl_json(vl)
    scripts = join((sprint(show, MIME"text/html"(), n)
        for n in _vega_script_nodes(; source, base)), "\n")
    # No runtime here to let the pointer through the tooltip (_watchTheme).
    # Keep the library scripts adjacent to the embed for swapped fragments.
    """
    <div id="$id"></div>
    <style>:where(#vg-tooltip-element.vg-tooltip){pointer-events:none}</style>
    $scripts
    <script>$(_inline_text(_standalone_embed_js(id, json, _standalone_embed_opts(vl), _standalone_embed_then(vl))))</script>
    """
end

# The bare embed's vega-embed options. A spec with a `visual(...; inspectable=false)`
# layer also gets the patch that makes its marks let the pointer through
# (`_AOV_PASSIVE`); any other spec's page is unchanged.
const _PASSIVE_PATCH_JS = "function (vg) { (function walk(marks) { (marks || []).forEach(function (m) { " *
    "var s = m.style; if (s === 'aov-passive' || (Array.isArray(s) && s.indexOf('aov-passive') !== -1)) m.interactive = false; " *
    "walk(m.marks); }); })(vg && vg.marks); return vg; }"
# A spec with AoV's automatic pan/zoom gets the patch that draws its marks whole
# until the reader zooms, then cuts them at the frame along the zoomed axes only
# (`_AOV_OWN_CLIP`); a map's marks are cut at their whole frame once it is zoomed
# or moved (`_AOV_ZOOM`). A composition panel's own zoom `grid_p<k>`
# (`_name_panel_zooms!`) counts like `grid`. LOCKSTEP: `_panZoomClip`
# (vendor/aov-runtime.js).
const _PAN_ZOOM_CLIP_JS = "function (vg) { " *
    "if (vg && (vg.signals || []).some(function (s) { return s.name === 'aov_zoom'; })) { " *
    "var moved = '$_MAP_ZOOM_MOVED'; " *
    "(function walk(group) { var marks = group.marks || []; " *
    "var map = marks.some(function (m) { return m.type === 'shape' || [].concat(m.style || []).indexOf('aov-geobox') !== -1; }); " *
    "marks.forEach(function (m) { if (m.type === 'group') return walk(m); " *
    "if (!map || m.clip) return; " *
    "m.clip = {signal: moved}; }); })(vg); } " *
    "var zoom = function (n) { return /^grid(_p\\d+)?\$/.test(n || ''); }; " *
    "if (!vg || !(vg.signals || []).some(function (s) { return zoom(s.name); })) return vg; " *
    "function size(v) { return v && typeof v.signal === 'string' ? '(' + v.signal + ')' : typeof v === 'number' ? String(v) : null; } " *
    "(function walk(group, w, h, fields) { " *
    "var own = []; (group.signals || []).forEach(function (s) { " *
    "var sel = /_tuple_fields\$/.test(s.name) ? s.name.replace(/_tuple_fields\$/, '') : null; " *
    "if (!sel || !zoom(sel) || !Array.isArray(s.value)) return; " *
    "s.value.forEach(function (f) { own.push({sel: sel, field: f.field, channel: f.channel}); }); }); " *
    "if (own.length) fields = own; " *
    "(group.marks || []).forEach(function (m) { " *
    "if (m.type === 'group') { var u = (m.encode && m.encode.update) || {}; walk(m, size(u.width), size(u.height), fields); return; } " *
    "if (m.clip !== true || !fields || !fields.length) return; " *
    "if ([].concat(m.style || []).indexOf('aov-own-clip') !== -1) return; " *
    "var channels = fields.map(function (f) { return f.channel; }); " *
    "var x = channels.indexOf('x') !== -1, y = channels.indexOf('y') !== -1; " *
    "var zoomed = fields.map(function (f) { return 'isValid(' + f.sel + '[' + JSON.stringify(f.field) + '])'; }).join(' || '); " *
    "var cut = x && !y && w ? \"pathShape('M0,-100000H' + \" + w + \" + 'V100000H0Z')\" : " *
    "y && !x && h ? \"pathShape('M-100000,0H100000V' + \" + h + \" + 'H-100000Z')\" : 'true'; " *
    "m.clip = {signal: '(' + zoomed + ') ? ' + cut + ' : false'}; }); " *
    "})(vg, 'width', 'height', null); return vg; }"
# Whether the spec carries AoV's automatic pan/zoom (`add_auto_interactivity!`):
# the x/y selection bound to the scales, or a map's zoom.
_uses_pan_zoom(spec) = _any_view(spec) do d
    ps = get(d, "params", nothing)
    ps isa AbstractVector && any(p -> p isa AbstractDict && ((_is_auto_zoom_name(get(p, "name", nothing)) &&
        get(p, "bind", nothing) == "scales") || get(p, "name", nothing) == _AOV_ZOOM), ps)
end
# A bare map's wheel, by the runtime's rule: a turn the map cannot follow (out
# at the fitted view, in at the closest zoom, a sideways swipe) scrolls the
# page, and one that zooms never does (a change below 1e-9 of the zoom is
# rounding, which one notch in and one out leave). Vega's own cancel (the spec's
# `consume`) cannot tell them apart and comes too late while a redraw runs, so
# the patch drops it and a listener on the view's container decides in the
# capture phase, before Vega's listener on the drawing applies the turn.
# LOCKSTEP: `_mapWheelPatch`, `_mapWheelTaken` and `_mapZoomElement`
# (vendor/aov-runtime.js).
const _MAP_WHEEL_PATCH_JS = "function (vg) { ((vg && vg.signals) || []).forEach(function (s) { " *
    "if (s.name === '$_AOV_ZOOM') (s.on || []).forEach(function (h) { [].concat(h.events || []).forEach(function (e) { " *
    "if (e && e.type === 'wheel') delete e.consume; }); }); }); return vg; }"
const _MAP_WHEEL_JS = "function (result) { var view = result.view; " *
    "view.container().addEventListener('wheel', function (event) { var t = event.target, z; " *
    "if (!t || !t.closest || !t.closest('canvas.marks, svg.marks')) return; " *
    "try { z = view.signal('$_AOV_ZOOM'); } catch (err) { return; } " *
    "var k = Math.min(Math.max(z.k * Math.pow(1.001, -event.deltaY * Math.pow(16, event.deltaMode)), 1), $_MAP_ZOOM_MAX); " *
    "if (event.ctrlKey || Math.abs(k - z.k) > 1e-9 * z.k) event.preventDefault(); }, {capture: true, passive: false}); }"
# Whether the spec carries a map's pan and zoom (`_add_map_zoom!`).
function _uses_map_zoom(d::AbstractDict)
    ps = get(d, "params", nothing)
    ps isa AbstractVector && any(p -> p isa AbstractDict && get(p, "name", nothing) == _AOV_ZOOM, ps)
end
_uses_map_zoom(_) = false
# A spec with automatic pan/zoom and an unlinked position axis (a facet with
# `linkxaxes`/`linkyaxes=:none`) also gets the patch that lets each facet cell
# zoom its own unlinked axes; it runs after the clip, whose expressions it points
# at the cell's own signals. LOCKSTEP: `_facetCellZoom` (vendor/aov-runtime.js).
const _FACET_CELL_ZOOM_JS = raw"function (vg) { " *
    raw"var zoom = function (n) { return /^grid(_p\d+)?$/.test(n || ''); }; " *
    raw"var TICK = 'aov_cell_zoom', RESET = 'aov_cell_zoom_reset', refs = {}, any = false; " *
    raw"(vg && vg.signals || []).forEach(function (s) { " *
    raw"if (!zoom(s.name) || typeof s.update !== 'string') return; " *
    raw"var re = /(\x22(?:[^\x22\\]|\\.)*\x22)\s*:\s*([A-Za-z_$][\w$]*)/g, m; " *
    raw"while ((m = re.exec(s.update))) refs[s.name + '[' + m[1] + ']'] = m[2]; }); " *
    raw"if (!Object.keys(refs).length) return vg; " *
    raw"(function walk(group) { (group.marks || []).forEach(function (m) { " *
    raw"if (m.type !== 'group') return; " *
    raw"if (m.from && m.from.facet) { var own = {}, names = []; " *
    raw"(m.scales || []).forEach(function (s) { " *
    raw"var ref = s.domainRaw && typeof s.domainRaw.signal === 'string' ? s.domainRaw.signal : null; " *
    raw"var name = ref && refs[ref]; " *
    raw"if (!name || !(m.signals || []).some(function (x) { return x.name === name && x.push === 'outer'; })) return; " *
    raw"own[ref] = name; if (names.indexOf(name) === -1) names.push(name); s.domainRaw = {signal: name}; }); " *
    raw"if (names.length) { any = true; " *
    raw"m.signals.forEach(function (x) { if (names.indexOf(x.name) === -1) return; delete x.push; " *
    raw"x.on = (x.on || []).concat([{events: {signal: RESET + '_cell'}, update: 'null'}]); }); " *
    raw"m.signals.push({name: RESET + '_cell', update: RESET}); " *
    raw"m.signals.push({name: TICK, push: 'outer', on: [{events: names.map(function (n) { return {signal: n}; }), update: TICK + ' + 1'}]}); " *
    raw"(function clip(g) { (g.marks || []).forEach(function (mk) { " *
    raw"if (mk.clip && typeof mk.clip.signal === 'string') Object.keys(own).forEach(function (ref) { mk.clip.signal = mk.clip.signal.split(ref).join(own[ref]); }); " *
    raw"if (mk.type === 'group') clip(mk); }); })(m); } } " *
    raw"walk(m); }); })(vg); " *
    raw"if (any) vg.signals.push({name: TICK, value: 0}, {name: RESET, value: 0}); return vg; }"
# Whether some view of the spec resolves a position scale independently: a facet
# with unlinked axes (a flat spec records `_aovFacetResolve` instead).
_unlinks_axes(_) = false
_unlinks_axes(v::AbstractVector) = any(_unlinks_axes, v)
function _unlinks_axes(d::AbstractDict)
    r = get(d, "resolve", nothing)
    s = r isa AbstractDict ? get(r, "scale", nothing) : nothing
    s isa AbstractDict && any(ch -> get(s, ch, nothing) == "independent", ("x", "y")) && return true
    any(k -> haskey(d, k) && _unlinks_axes(d[k]), ("spec", "hconcat", "vconcat", "concat"))
end
# Whether any layer, facet or panel of `vl` encodes one of `channels` as one
# of the field `types`.
function _encodes_type(vl, channels, types)
    vl isa Dict || return false
    found = false
    for ch in channels
        _foreach_encoding(_ -> (found = true), vl, ch, col -> get(col, "type", nothing) in types)
        found && return true
    end
    false
end
# Whether a quantitative position or paint encoding could draw a single-value
# domain or take the y range.
_may_draw_singular_domain(vl) = _encodes_type(vl, ("x", "y", "x2", "y2", "color", "fill", "stroke"), ("quantitative",))
_uses_clamped_log_ticks(vl) = _any_view(vl) do view
    enc = get(view, "encoding", nothing)
    enc isa AbstractDict && any(("x", "y")) do ch
        c = get(enc, ch, nothing)
        axis = c isa AbstractDict ? get(c, "axis", nothing) : nothing
        count = axis isa AbstractDict ? get(axis, "tickCount", nothing) : nothing
        count isa AbstractDict && get(count, "_aovLogTicks", false) === true
    end
end
# Whether some tooltip or description writes a number no one gave a format.
_may_write_plain_number(vl) = _any_view(vl) do view
    enc = get(view, "encoding", nothing)
    enc isa AbstractDict && any(values(enc)) do defs
        any(d -> d isa AbstractDict && get(d, "type", nothing) == "quantitative" && !haskey(d, "format"),
            defs isa AbstractVector ? defs : (defs,))
    end
end
# The runtime's patch that rounds such numbers, with the functions it calls,
# as one object: they call each other through `this`.
const _TOOLTIP_NUMBER_FUNCTIONS = ("_tooltipNumbersPatch", "_tooltipNumber", "_tableNumber", "_loneText", "_compactUnit", "_powerText")
_tooltip_numbers_patch(js, words) = "function (vg) { return ({" *
    join(("$name: $(js[name])" for name in _TOOLTIP_NUMBER_FUNCTIONS), ",\n") *
    "})._tooltipNumbersPatch(vg, $(JSON.json(words))); }"
function _standalone_embed_opts(vl)
    patches = String[]
    _uses_style(vl, _AOV_PASSIVE) && push!(patches, _PASSIVE_PATCH_JS)
    # The runtime's order (`_withLiveRows`, vendor/aov-runtime.js).
    singular = _may_draw_singular_domain(vl)
    ticks = _may_take_tick_rule(vl)
    zero = _may_draw_zero_line(vl)
    if singular || ticks || zero
        js = _vendor_asset(_AOV_RUNTIME_FILE).patches
        if singular
            widen = js["_singularDomainPatch"]
            push!(patches, "function (vg) { return ($widen)(vg, $(JSON.json(_y_air(vl)))); }")
        end
        ticks && push!(patches, js["_tickRulePatch"])
        zero && push!(patches, js["_zeroLinePatch"])
    end
    if _uses_pan_zoom(vl)
        push!(patches, _PAN_ZOOM_CLIP_JS)
        _unlinks_axes(vl) && push!(patches, _FACET_CELL_ZOOM_JS)
    end
    ticks && _uses_clamped_log_ticks(vl) && push!(patches, js["_clampedLogTicksPatch"])
    _uses_map_zoom(vl) && push!(patches, _MAP_WHEEL_PATCH_JS)
    if _may_write_plain_number(vl)
        js = _vendor_asset(_AOV_RUNTIME_FILE).patches
        push!(patches, _tooltip_numbers_patch(js, _spec_compact_words(vl)))
    end
    isempty(patches) && return "{actions: false, renderer: 'canvas'}"
    patch = length(patches) == 1 ? only(patches) :
        "function (vg) { return " * foldl((acc, p) -> "($p)($acc)", patches; init="vg") * "; }"
    "{actions: false, renderer: 'canvas', patch: $patch}"
end

# The embed script of `to_html(spec)`. A parsed page has run the Vega script
# tags before this one, so `vegaEmbed` exists and it draws at once. Inserted
# into a page that has already loaded (an htmx swap, `innerHTML` plus script
# re-creation), it runs at once while those tags are still downloading, so it
# draws once its own preceding `<script src>` siblings have loaded, and
# reports in the console and in the plot's container when one fails to load.
# What the bare embed runs on the drawn view: a map's wheel listener.
_standalone_embed_then(vl) = _uses_map_zoom(vl) ? ".then($_MAP_WHEEL_JS)" : ""
_standalone_embed_js(id, json, opts="{actions: false, renderer: 'canvas'}", then="") = """
    (function (current) {
      var id = '$id';
      function draw() { vegaEmbed('#$id', $json, $opts)$then.catch(console.error); }
      if (window.vegaEmbed) return draw();
      var pending = [], settled = false;
      for (var n = current && current.previousElementSibling; n && n.tagName === 'SCRIPT'; n = n.previousElementSibling)
        if (n.src) pending.push(n);
      function settle(problem) {
        if (settled) return;
        settled = true;
        if (!problem && window.vegaEmbed) return draw();
        var message = 'AlgebraOfVega could not draw plot ' + id + ': ' + (problem || 'vegaEmbed is not defined') +
          '. Load Vega in the page head with vega_head().';
        console.error(message);
        var el = document.getElementById(id);
        if (el) { el.setAttribute('role', 'alert'); el.textContent = message; }
      }
      var left = pending.length;
      if (!left) return settle();
      pending.forEach(function (script) {
        script.addEventListener('load', function () { if (!--left) settle(); });
        script.addEventListener('error', function () { settle(script.src + ' did not load'); });
      });
    })(document.currentScript);"""

# Minimal HTML escaping for interpolated page metadata (titles). Fragment
# bodies are trusted HTMX nodes, rendered by HTMX itself.
_html_escape(s::AbstractString) =
    replace(s, "&" => "&amp;", "<" => "&lt;", ">" => "&gt;", "\"" => "&quot;")

"""
    to_html(node::HTMX.Node; texts, title=texts.untitled, head_extra="", source, base, runtime) -> String

Serialize an HTML node as a standalone document with AoV's runtime and
host-theme support. `title` names the document, `head_extra` adds head content,
and `texts` supplies its labels (left out, in the page's language). Library delivery uses the `source`,
`base`, and `runtime` options of [`vega_head`](@ref). Save the returned string
to a file.
"""
function to_html(node::HTMX.Node; texts::PlotTexts=_page_texts(),
        title::AbstractString=texts.untitled, head_extra::AbstractString="",
        source::Symbol=:cdn, base::AbstractString="/vendor", runtime::Symbol=:inline)
    head_io = IOBuffer()
    for n in vega_head(; source, base, runtime)
        show(head_io, MIME"text/html"(), n)
    end
    head_html = String(take!(head_io)) * head_extra
    body_html = sprint(show, MIME"text/html"(), node)
    _standalone_page(head_html, body_html; title, lang=texts.lang)
end

function _standalone_page(head_html::AbstractString, body_html::AbstractString;
                          title::AbstractString, lang::AbstractString)
    """
    <!DOCTYPE html>
    <html lang="$(_html_escape(lang))">
    <head>
    <meta charset="utf-8">
    <title>$(_html_escape(title))</title>
    <style>body{font-family:system-ui,sans-serif;margin:1rem}</style>
    $(head_html)
    </head>
    <body>
    $(body_html)
    </body>
    </html>
    """
end

"""
    vdraw(spec; kwargs...)

Return an HTML node for a browser-rendered figure. This is an alias for
[`to_node`](@ref), with the same host requirements and keyword arguments.
"""
vdraw(spec; kwargs...) = to_node(spec; kwargs...)
vdraw(; kwargs...) = spec -> vdraw(spec; kwargs...)

"""
    vdraw(spec, scales; kwargs...)

Apply an AlgebraOfGraphics `scales(...)` object while lowering the figure,
then return its browser node. Other keyword arguments pass to `to_node`.
"""
vdraw(spec, sc::Scales; width=nothing, height=nothing, kwargs...) =
    _to_node(_keep_columns(() -> to_vegalite(spec, sc)),
        _FigureSource(() -> _report_size!(_with_rows_inline(() -> to_vegalite(spec, sc; interactive=false)), width, height)),
        _bound_tables(spec); width, height, kwargs...)

# --- Renderer-agnostic dependency declaration ---

"""
    vega_cdn_urls(; vega=VEGA_VERSION, vegalite=VEGALITE_VERSION, embed=VEGA_EMBED_VERSION)

Return a vector of CDN URLs for the Vega libraries. Useful for VitePress config,
Quarto YAML, or any system that needs to declare script dependencies.
"""
vega_cdn_urls(; vega=VEGA_VERSION, vegalite=VEGALITE_VERSION, embed=VEGA_EMBED_VERSION) = [
    "https://cdn.jsdelivr.net/npm/vega@$vega",
    _vegalite_cdn_url(vegalite),
    "https://cdn.jsdelivr.net/npm/vega-embed@$embed",
]

"""
    vega_sri_hashes()

Subresource-integrity (sha384) hashes for the exact-pinned `vega_cdn_urls()`,
in the same order — for systems that declare script dependencies with
integrity checks.
"""
vega_sri_hashes() = [VEGA_SRI, VEGALITE_SRI, VEGA_EMBED_SRI]
