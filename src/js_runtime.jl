# --- Output ---

"""
    to_json(spec; interactive=true, auto_remap=nothing, kwargs...) -> String

Convert a spec to a Vega-Lite JSON string. Non-finite floats (`NaN`, `±Inf`) are
written as `null`, which Vega-Lite renders as a gap. `interactive` and
`auto_remap` select the lowering exactly as in [`to_vegalite`](@ref); the other
`kwargs` pass through to `JSON.json`.
"""
to_json(x; interactive::Bool=true, auto_remap::Union{Nothing,NamedTuple}=nothing, kwargs...) =
    _vl_json(to_vegalite(x; interactive, auto_remap); kwargs...)

# Exact pins, not major-only: a CDN-side release inside the major line used to
# change rendering with zero repo diff. The maintained Vega-Lite build includes
# region selections with valid empty SVG paths and the legend and literal-field
# repairs. See vendor/README.md for the matching static compiler.
VEGA_VERSION = "6.4.0"
VEGALITE_VERSION = "6.5.0"
VEGALITE_REVISION = "3d42f2072195af3d6a6c054fe22795175739395c"
VEGA_EMBED_VERSION = "7.4.0"

# Subresource-integrity (sha384) hashes of the exact-pinned jsDelivr builds,
# byte-identical to `vendor/`. Recompute on every trio bump (vendor/README.md).
VEGA_SRI = "sha384-VKdcJr3ZaBIJMbVcopTAI/JEuUkSY6qnwVu9iLuw0DnQ9gQ1JjsfZJhXFQAgNi43"
VEGALITE_SRI = "sha384-WCR2Pog8oC+G/7WhFuTHqvVOEkxFjo7gGTLOe/LmFbYY7dHQI/hjGpdjtnOKWyk2"
VEGA_EMBED_SRI = "sha384-hiU6oY6F3PF7YveRvOwKIAv7+mSYoOwrAFmJrfrlAyNOwvhqFts9SMptMsznvGz8"

const _VEGA_VENDOR_FILES = ("vega.min.js", "vega-lite.min.js", "vega-embed.min.js")

# AoV's own browser assets, next to the trio: the `window.AoV.*` runtime and
# the head stylesheet. These files are the single source of both forms — the
# inline `<script>`/`<style>` (`runtime=:inline`) and the same-origin URLs
# (`runtime=:linked`).
const _AOV_RUNTIME_FILE = "aov-runtime.js"
const _AOV_STYLE_FILE = "aov.css"

"""
    vega_vendor_dir() -> String

Return the directory containing the vendored Vega, Vega-Lite, and Vega-Embed
libraries together with AoV's browser runtime and stylesheet. Serve the whole
directory from `base` when using `vega_head(source=:vendor)`; an HTMXObjects app
does so with [`vegafiles`](@ref).
"""
vega_vendor_dir() = normpath(joinpath(pkgdir(AlgebraOfVega), "vendor"))

"""
    vegafiles(mountdir="assets/aov"; headers=["Cache-Control" => "public, max-age=31536000, immutable"])

Serve AoV's browser files ([`vega_vendor_dir`](@ref)) from an HTMXObjects app at
`/<mountdir>/<file>`, beside HTMXObjects' own `vendorfiles`. A page links them with
`vega_head`, whose addresses carry each file's content hash, so a browser may keep
them for a year. [`vega_base`](@ref) gives the address beside the page's `assets`:

```julia
vendorfiles("assets/vendor"); vegafiles()

vega_head(; source=:vendor, base=vega_base(assets), runtime=:linked)   # assets = "assets/vendor"
```

Provided by the HTMXObjects extension.
"""
function vegafiles end

"""
    vega_base(assets) -> String

The address of AoV's browser files, for `vega_head(; source=:vendor, base)`, on a
page whose HTMXObjects files have the address `assets`: `aov` in place of its last
part, `vendor`. `vega_base("../assets/vendor")` is `"../assets/aov"`, where
[`vegafiles`](@ref) serves them.
"""
function vega_base(assets::AbstractString)
    base = replace(rstrip(assets, '/'), r"(^|/)vendor$" => s"\1aov")
    endswith(base, r"(^|/)aov") || throw(ArgumentError("vega_base: an `assets` address ends in `vendor`, " *
        "as in \"assets/vendor\"; got $(repr(assets)). For another one, pass `base` to `vega_head`."))
    String(base)
end

# Bare to_html pages need individual functions, without the runtime or a
# second asset request. The delimiters surround complete, self-contained
# function expressions, so braces inside strings and nested functions are fine.
function _standalone_patches(runtime)
    patches = Dict{String,String}()
    for block in Iterators.drop(eachsplit(runtime, "/* standalone */"), 1)
        m = match(r"^\s*(\w+):\s*(function\b.*?\})\s*/\* end standalone \*/"s, block)
        isnothing(m) && error("Malformed standalone patch in $_AOV_RUNTIME_FILE")
        name, body = m.captures
        haskey(patches, name) && error("Duplicate standalone patch $name in $_AOV_RUNTIME_FILE")
        # Omit indentation but retain newlines (including after JS comments).
        patches[name] = replace(body, r"(?m)^ +" => "")
    end
    patches
end

# Re-read edited files without a restart. Derive the inline text, versioned
# URL and standalone functions from the same bytes on each cache miss.
const _VendorAsset = @NamedTuple{mtime::Float64, text::String, version::String,
                                inline::String, patches::Dict{String,String}}
const _VENDOR_CACHE = Dict{String,_VendorAsset}()
const _VENDOR_CACHE_LOCK = ReentrantLock()

function _vendor_asset(file)
    path = joinpath(vega_vendor_dir(), file)
    mt = mtime(path)
    lock(_VENDOR_CACHE_LOCK) do
        hit = get(_VENDOR_CACHE, path, nothing)
        !isnothing(hit) && hit.mtime == mt && return hit
        # Hash the bytes, never the String: `sha256(::String)` hashes its
        # `codeunits`, and SHA copies those into its block buffer one
        # 64-byte block at a time through `copyto!`, whose aliasing check
        # (`objectid` of the String) re-hashes the whole file per block.
        # For this directory that cost ~0.5 s on a fresh process's first page
        # instead of ~5 ms (snag vega-head-vendor-272ecd34).
        data = read(path)
        version = bytes2hex(sha256(data))[1:16]
        text = String(data)  # takes over `data`'s memory; `data` is not used again
        patches = basename(path) == _AOV_RUNTIME_FILE ? _standalone_patches(text) : Dict{String,String}()
        inline = _inline_text(text; script=basename(path) != _AOV_STYLE_FILE)
        _VENDOR_CACHE[path] = (; mtime=mt, text, version, inline, patches)
    end
end

# A vendored file as an inline `<script>`/`<style>` body. AoV's own runtime and
# stylesheet never spell a closing tag, so theirs are the file's bytes; the
# pinned vega-embed build spells `</head>`, `</body>`, `</html>` in template
# literals, which this rewrites (the vendored-trio testitem pins those sites).
_vega_vendor_inline(file) = _vendor_asset(file).inline

# The same-origin URL of a vendored file, versioned by its content hash so an
# app can serve `vega_vendor_dir()` with a far-future (`immutable`) cache
# lifetime: the bytes behind one URL never change.
_vendor_url(base, file) = "$(rstrip(base, '/'))/$file?v=$(_vendor_asset(file).version)"

_cdn_script(url, sri) =
    isnothing(sri) ? h.script(src=url) : h.script(src=url, integrity=sri, crossorigin="anonymous")

_vegalite_cdn_url(version) = version == VEGALITE_VERSION ?
    "https://cdn.jsdelivr.net/gh/nsiccha/vega-lite@$VEGALITE_REVISION/build/vega-lite.min.js" :
    "https://cdn.jsdelivr.net/npm/vega-lite@$version"

"""
    _vega_script_nodes(; source, base, vega_version, vegalite_version, vega_embed_version)

The three Vega/Vega-Lite/Vega-Embed `<script>` nodes shared by `vega_head()`
and `to_html`: `:cdn` (default) emits exact-pinned CDN tags with
subresource integrity; `:vendor` emits same-origin, content-versioned
`<base>/<file>?v=<hash>` tags for an app serving `vega_vendor_dir()` at
`base`; `:inline` inlines the vendored bytes for fully self-contained pages,
closing tags written as `<\\/` (`_inline_text`).
Version overrides apply only to `:cdn` — the vendored bytes are fixed at the
pinned trio. Vendored tags (`:vendor` and `:inline`) carry `data-aov-vendor`,
which tells `AoV.downloadPlotHtml` to carry their bytes into the saved file.
"""
function _vega_script_nodes(; source::Symbol=:cdn, base::AbstractString="/vendor",
        vega_version=VEGA_VERSION, vegalite_version=VEGALITE_VERSION,
        vega_embed_version=VEGA_EMBED_VERSION)
    if source === :cdn
        return [
            _cdn_script("https://cdn.jsdelivr.net/npm/vega@$vega_version",
                vega_version == VEGA_VERSION ? VEGA_SRI : nothing),
            _cdn_script(_vegalite_cdn_url(vegalite_version),
                vegalite_version == VEGALITE_VERSION ? VEGALITE_SRI : nothing),
            _cdn_script("https://cdn.jsdelivr.net/npm/vega-embed@$vega_embed_version",
                vega_embed_version == VEGA_EMBED_VERSION ? VEGA_EMBED_SRI : nothing),
        ]
    elseif source === :vendor || source === :inline
        if vega_version != VEGA_VERSION || vegalite_version != VEGALITE_VERSION ||
                vega_embed_version != VEGA_EMBED_VERSION
            throw(ArgumentError("source=$source serves AoV's vendored trio " *
                "(vega@$VEGA_VERSION, vega-lite@$VEGALITE_VERSION, vega-embed@$VEGA_EMBED_VERSION); " *
                "version overrides apply only to source=:cdn"))
        end
        if source === :vendor
            return [h.script(src=_vendor_url(base, f), data_aov_vendor=f) for f in _VEGA_VENDOR_FILES]
        else
            return [h.script(Raw(_vega_vendor_inline(f)), data_aov_vendor=f) for f in _VEGA_VENDOR_FILES]
        end
    else
        throw(ArgumentError("source must be :cdn, :vendor, or :inline, got $source"))
    end
end

# By default each page inlines AoV's runtime and stylesheet (about 660 KB
# uncompressed). With `runtime=:linked` the browser can cache both files
# from the vendor mount. `_vega_script_nodes` validates `source`.
_aov_asset_nodes(::Val{:inline}, source::Symbol, base::AbstractString) =
    [h.style(Raw(_vega_vendor_inline(_AOV_STYLE_FILE))), vega_runtime()]
function _aov_asset_nodes(::Val{:linked}, source::Symbol, base::AbstractString)
    source === :vendor || throw(ArgumentError("runtime=:linked loads AoV's runtime from the " *
        "vendor mount, so it needs source=:vendor (serve vega_vendor_dir() at base); got source=:$source"))
    [h.link(rel="stylesheet", href=_vendor_url(base, _AOV_STYLE_FILE), data_aov_vendor=_AOV_STYLE_FILE),
        h.script(src=_vendor_url(base, _AOV_RUNTIME_FILE), data_aov_vendor=_AOV_RUNTIME_FILE)]
end
_aov_asset_nodes(::Val{R}, source::Symbol, base::AbstractString) where {R} =
    throw(ArgumentError("runtime must be :inline or :linked, got $(repr(R))"))

const _THEMES = (:host, :none)
_check_theme(theme::Symbol) = theme in _THEMES ||
    throw(ArgumentError("theme must be one of $(join(repr.(_THEMES), ", ")), got $(repr(theme))"))
_check_theme(theme) = throw(ArgumentError("theme must be a Symbol (:host or :none), got $(repr(theme))"))

"""
    vega_head(; vega_version, vegalite_version, vega_embed_version, source, base, runtime, zoom, max_width, actions, theme)

Return HTML head nodes for the plotting libraries and AoV browser runtime.
Include them once in a host page. `source=:cdn` uses pinned URLs and integrity
hashes; `:vendor` loads from `base`; `:inline` embeds the vendored bytes.
`runtime=:linked` requires `source=:vendor` and links the runtime and stylesheet.

The default `theme=:host` follows the plot element's inherited foreground and
font. `theme=:none` keeps Vega's own appearance. `zoom`, `max_width`, and
`actions` set page defaults. With dark foreground text, the host theme deepens
the default categorical orange and red. With light text, it brightens the
first blue and the default mark color. Explicit colors and palettes take
precedence in both themes.

CSS properties on the plot or an ancestor can set the host appearance:

| Property | Meaning |
| --- | --- |
| `--aov-font` | Font-family list. |
| `--aov-category` | Default categorical colors, separated by commas. |
| `--aov-diverging` | Low, middle and high colors of a diverging scale (`scales(Color=(; mid))` without a `colormap`), separated by commas. |
| `--aov-axis-label-color`, `--aov-axis-title-color` | Axis text colors. |
| `--aov-grid-color`, `--aov-tick-color`, `--aov-domain-color` | Grid, ticks, and axis lines; `none` removes them. |
| `--aov-view-color` | Plot frame color; `none` removes it. |
| `--aov-legend-label-color`, `--aov-legend-title-color` | Legend text colors. |
| `--aov-header-label-color`, `--aov-header-title-color` | Facet header colors. |

These defaults leave explicit mark colors and scale palettes intact. Class,
`data-theme`, or style changes on the document root or body refresh the plots.
After other stylesheet changes, call `AoV.refreshTheme()` in the browser.
"""
function vega_head(;
    vega_version=VEGA_VERSION,
    vegalite_version=VEGALITE_VERSION,
    vega_embed_version=VEGA_EMBED_VERSION,
    source::Symbol=:cdn,
    base::AbstractString="/vendor",
    runtime::Symbol=:inline,
    zoom=nothing,
    max_width=nothing,
    actions=nothing,
    theme=:host,
)
    _check_theme(theme)
    nodes = [
        _vega_script_nodes(; source, base, vega_version, vegalite_version, vega_embed_version)...,
        _aov_asset_nodes(Val(runtime), source, base)...,
    ]
    settings = Dict{String,Any}()
    !isnothing(zoom) && (settings["zoom"] = zoom)
    !isnothing(max_width) && (settings["maxWidth"] = max_width)
    !isnothing(actions) && (settings["defaultActions"] = actions)
    theme === :host || (settings["theme"] = string(theme))
    if !isempty(settings)
        !isnothing(zoom) && push!(nodes, _inline_style(".vega-embed { zoom: $zoom; }"))
        push!(nodes, _inline_script("window.AoV = Object.assign(window.AoV || {}, $(_vl_json(settings)));"))
    end
    nodes
end

"""
    write_vitepress_head(path, public_dir; source=:cdn) -> (; head, assets)

Set up a VitePress site, such as one built with DocumenterVitepress, to load
AlgebraOfVega figures. Call it before the site is built.

- `path` is the TypeScript module to write, for example
  `docs/src/.vitepress/vega-head.mts`. Its default export `vegaHead(base)`
  returns the `head` entries for the site's `config.mts`: the three Vega
  scripts, then AoV's stylesheet and runtime.
- `public_dir` is the site's public folder. The files the entries load from the
  site are copied to its `aov` subfolder. A file's name contains a hash of its
  content, so an upgrade never meets an older copy in a browser cache.

`source=:cdn` loads the Vega scripts from their pinned URLs with integrity
hashes, as [`vega_head`](@ref) does. `source=:vendor` copies them into the site
as well, which then needs no CDN.

Return the path of the module and the paths of the copied files. Both are build
outputs: keep them out of version control and write them again on each build.
"""
function write_vitepress_head(path::AbstractString, public_dir::AbstractString; source::Symbol=:cdn)
    source === :cdn || source === :vendor || throw(ArgumentError(
        "source must be :cdn or :vendor, got $(repr(source)): a VitePress head loads its scripts by URL"))
    folder = mkpath(joinpath(public_dir, "aov"))
    assets = String[]
    # Copy a vendored file and return its attributes. `data-aov-vendor` lets
    # `AoV.downloadPlotHtml` carry the file into a saved card.
    function site_file(url_attribute, file)
        asset = _vendor_asset(file)
        stem, ext = splitext(file)
        name = "$stem-$(asset.version)$ext"
        push!(assets, joinpath(folder, name))
        write(last(assets), asset.text)
        "$url_attribute: assets + $(_vl_json(name)), 'data-aov-vendor': $(_vl_json(file))"
    end
    vega = source === :vendor ? [site_file("src", file) for file in _VEGA_VENDOR_FILES] :
        ["src: $(_vl_json(url)), integrity: $(_vl_json(sri)), crossorigin: 'anonymous'"
         for (url, sri) in zip(vega_cdn_urls(), vega_sri_hashes())]
    entries = [
        ("script" => attributes for attributes in vega)...,
        "link" => "rel: 'stylesheet', " * site_file("href", _AOV_STYLE_FILE),
        "script" => site_file("src", _AOV_RUNTIME_FILE),
    ]
    mkpath(dirname(abspath(path)))
    write(path, """
        // Generated by AlgebraOfVega.write_vitepress_head. Do not edit.
        import type { HeadConfig } from 'vitepress'

        export default function vegaHead(base: string): HeadConfig[] {
          const assets = (base.endsWith('/') ? base : base + '/') + 'aov/'
          return [
        $(join(("    ['$tag', { $attributes }],\n" for (tag, attributes) in entries)))  ]
        }
        """)
    (; head=String(path), assets)
end

"""
    vega_controls(; zoom=true, actions=true)

Return optional controls for CSS plot zoom and the Vega action menu.
These are page controls; plot selections and legend interactions belong to the
figure specification.
"""
function vega_controls(; zoom=true, actions=true)
    children = []
    if zoom
        push!(children, h.span(
            "Zoom ",
            h.a("−"; href="#", onclick="document.querySelectorAll('.vega-embed').forEach(e => e.style.zoom = (parseFloat(e.style.zoom||getComputedStyle(e).zoom||1) - 0.1).toFixed(1)); return false;"),
            " ",
            h.a("+"; href="#", onclick="document.querySelectorAll('.vega-embed').forEach(e => e.style.zoom = (parseFloat(e.style.zoom||getComputedStyle(e).zoom||1) + 0.1).toFixed(1)); return false;"),
        ))
    end
    if actions
        # The `window.AoV` write waits for the runtime: made before a late
        # runtime ran (`scripts=:after_paint`), it would keep the runtime from
        # defining itself (`window.AoV = window.AoV || {…}`).
        push!(children, h.label(; class="u-pointer")(
            h.input(; type="checkbox", class="aov-actions-toggle aov-cb-mid",
                onchange="""
                var show = this.checked;
                var sheet = document.getElementById('aov-actions-hide');
                if (show) { if (sheet) sheet.disabled = true; }
                else { if (sheet) sheet.disabled = false; }
                $(_runtime_js("window.AoV = window.AoV || {}; window.AoV.defaultActions = show;"))
                """),
            "Actions",
        ))
        # Use a stylesheet to hide .vega-actions — works even for elements created later.
        # When defaultActions is already true (from vega_head), start with checkbox checked and sheet disabled.
        # `vega_head`'s settings may run after the page under HTMXObjects'
        # `scripts=:after_paint`, so this waits for them (`_runtime_script`).
        push!(children, _runtime_script("""
            (function() {
                if (!document.getElementById('aov-actions-hide')) {
                    var s = document.createElement('style');
                    s.id = 'aov-actions-hide';
                    s.textContent = '.vega-actions { display: none !important; }';
                    document.head.appendChild(s);
                }
                var show = window.AoV && window.AoV.defaultActions;
                var sheet = document.getElementById('aov-actions-hide');
                if (show && sheet) sheet.disabled = true;
                var cb = document.querySelector('.aov-actions-toggle');
                if (cb) cb.checked = !!show;
            })();
        """))
    end
    h.div(; class="aov-context-bar")(children...)
end

"""
Count the number of facet columns in a VL spec by inspecting the data.

Covers both operator forms: the 2-D grid (`facet: {column}`) and the single-field
wrap (`facet: {field}`, emitted for `layout=`). A wrap facet with a sibling
`columns: N` lays out at most `N` panels per row regardless of cardinality, so the
count is clamped by it — otherwise the responsive-resize hint sizes the view for
more columns than Vega actually renders.
"""
function _count_facet_cols(vl::Dict)
    facet = get(vl, "facet", nothing)
    isnothing(facet) && return 1
    col_field = nothing
    if haskey(facet, "column")
        col_field = get(facet["column"], "field", nothing)
    elseif haskey(facet, "field")
        col_field = facet["field"]
    end
    isnothing(col_field) && return 1
    n = _facet_levels(vl, col_field)
    n <= 0 && return 1
    cols = _wrap_columns(vl, facet)
    isnothing(cols) || (n = min(n, cols))
    return n
end

"""
Count the number of facet columns for ENCODING-level facets.

Covers the unit-spec forms: `encoding.column` (single-layer `col=`) and the wrap
channel `encoding.facet` (single-layer `layout=`, clamped by its `columns` like the
operator wrap). Vega-Lite sizes top-level `width` PER CELL there (measured: 2 columns
render 275px at width 100 and 875px at width 400), so the responsive JS must divide
by this count just like for operator facets. Returns `nothing` for every
other shape: operator facets (counted by `_count_facet_cols`), row-only
encoding facets (full-width cells), non-faceted specs — and layered specs,
whose shared top-level `encoding.column` Vega-Lite silently ignores
(measured: 2-level column on a 2-layer spec renders one 100px cell).
"""
function _count_encoding_facet_cols(vl::Dict)
    (haskey(vl, "facet") || haskey(vl, "spec") || haskey(vl, "layer")) && return nothing
    enc = _as_dict(get(vl, "encoding", nothing))
    isnothing(enc) && return nothing
    wrap = _wrap_facet(vl)
    col = isnothing(wrap) ? _as_dict(get(enc, "column", nothing)) : wrap
    isnothing(col) && return nothing
    col_field = get(col, "field", nothing)
    (isnothing(col_field) || !(col_field isa AbstractString)) && return nothing
    n = _facet_levels(vl, col_field)
    n <= 0 && return nothing
    cols = isnothing(wrap) ? nothing : _wrap_columns(vl, wrap)
    isnothing(cols) ? n : min(n, cols)
end

"""
    vega_runtime()

Return AoV's browser runtime as an inline script node. Prefer `vega_head()`
to install the complete library, stylesheet, and runtime set.
"""
vega_runtime() = h.script(Raw(_vega_vendor_inline(_AOV_RUNTIME_FILE)))
