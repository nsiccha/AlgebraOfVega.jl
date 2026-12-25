# vsave.jl — write the Vega-Lite figure to a PDF, SVG or PNG file
# (snag `static-pdf-expor-6f71e52e`, design decision `0qoxatl`).
#
# `sdraw`/`sdraw_file` draw through Makie, which has no analogue for a
# `geoshape` map or the interval analyses. `vsave` writes the figure `vdraw`
# shows instead: it lowers with `to_vegalite(spec; interactive=false)` and
# hands the spec to the vl-convert command-line tool
# (https://github.com/nsiccha/vl-convert), which embeds Vega and Vega-Lite and
# renders without a browser. The tool is external, found through
# `ENV["AOV_VL_CONVERT"]` or `PATH`, so AoV gains no Julia dependency.

# The figure is compiled to Vega (`vl2vg`), patched as the browser runtime
# patches what it embeds (`_singular_domain_patch!`, src/singular_domain.jl;
# `_tick_rule_patch!`, src/tick_rule.jl, which needs the lowering's own tick
# counts dropped before the compile), then drawn from Vega with the
# subcommand of the file's extension.
const _VSAVE_SUBCOMMANDS = Dict(".pdf" => "vg2pdf", ".svg" => "vg2svg", ".png" => "vg2png")
const _VSAVE_URL_FORMATS = Dict(".csv" => "csv", ".tsv" => "tsv", ".topojson" => "topojson")

"""
    vsave(spec, path; locale=nothing, scale=nothing, ppi=nothing, config=nothing, auto_remap=nothing) -> path
    vsave(spec, scales(...), path; kwargs...) -> path

Save the Vega-rendered figure to PDF, SVG, or PNG and return `path`.
Requires the maintained vl-convert build from
https://github.com/nsiccha/vl-convert/releases on `PATH`, or at the path in
`AOV_VL_CONVERT`. It includes AoV's continuous fill/stroke legend repair.
Supports AoV geographic and interval analyses.

`scale` and `ppi` control PNG resolution; PDF and SVG accept neither. Pass `locale`
for number/date formatting, and the original `auto_remap` options when exporting
a channel-picker figure. This function does not require a Makie backend.

`config` is the look around the figure, such as a page's theme: a Vega-Lite
[config](https://vega.github.io/vega-lite/docs/config.html) as a `Dict` or named
tuple, `config=(; background="#181c25", axis=(; labelColor="white"))`. What the figure
sets itself wins, also the sizes AoV writes into it. To override those,
use `spec * config(config=…)`.
"""
function vsave(spec, path::AbstractString; auto_remap::Union{Nothing,NamedTuple}=nothing, kwargs...)
    cmd = _vsave_command(path; kwargs...)
    _vsave_render(_with_rows_inline(() -> to_vegalite(spec; interactive=false, auto_remap)), path, cmd)
end

function vsave(spec, sc::Scales, path::AbstractString;
               auto_remap::Union{Nothing,NamedTuple}=nothing, kwargs...)
    cmd = _vsave_command(path; kwargs...)
    _vsave_render(_with_rows_inline(() -> to_vegalite(spec, sc; interactive=false, auto_remap)), path, cmd)
end

# The vl-convert invocations for `path`, checked before the figure is lowered:
# `compile` writes the Vega spec, `render` draws the patched one into the file.
function _vsave_command(path::AbstractString; locale=nothing, scale=nothing, ppi=nothing,
                        config::Union{Nothing,AbstractDict,NamedTuple}=nothing)
    ext = lowercase(last(splitext(path)))
    sub = get(_VSAVE_SUBCOMMANDS, ext, nothing)
    isnothing(sub) && throw(ArgumentError(
        "vsave: cannot tell the file format from \"$path\"; end the path in .pdf, .svg or .png"))
    exe = _vl_convert()
    # Select the compiler paired with the browser build; older converters
    # must report an unsupported version instead of silently changing guides.
    compile = `$exe vl2vg --vl-version $VEGALITE_VERSION`
    opts = String[]
    if sub == "vg2png"
        isnothing(scale) || push!(opts, "--scale", string(scale))
        isnothing(ppi) || push!(opts, "--ppi", string(ppi))
    elseif !(isnothing(scale) && isnothing(ppi))
        throw(ArgumentError("vsave: `scale` and `ppi` set a PNG's resolution; a $(ext[2:end]) file is vector output and takes neither"))
    end
    if !isnothing(locale)
        name = _vsave_locale(locale)
        push!(opts, "--format-locale", name, "--time-format-locale", name)
    end
    (; compile, render=`$exe $sub $opts`, config)
end

_vsave_locale(l::AbstractString) = String(l)
_vsave_locale(l::Symbol) = get(_VEGA_LOCALE_NAMES, l) do
    throw(ArgumentError("vsave: unknown locale :$l; use :de, :en or a d3 locale name such as \"fr-FR\""))
end

function _vl_convert()
    exe = get(ENV, "AOV_VL_CONVERT", "")
    if !isempty(exe)
        isfile(exe) || error("vsave: ENV[\"AOV_VL_CONVERT\"] is \"$exe\", which is not a file; point it at the vl-convert executable")
        return exe
    end
    found = Sys.which("vl-convert")
    isnothing(found) && error("vsave needs the vl-convert command-line tool, which is not on PATH. " *
        "Download the maintained build from https://github.com/nsiccha/vl-convert/releases, " *
        "then put it on PATH or set ENV[\"AOV_VL_CONVERT\"] to its path.")
    found
end

# The figure as the SVG text `vsave(spec, "figure.svg")` writes, for a
# captioned figure's image in a report (`_ReportImage`, to_node.jl).
function _vsave_svg(vl)
    mktempdir() do dir
        out = joinpath(dir, "figure.svg")
        _vsave_render(vl, out, _vsave_command(out))
        read(out, String)
    end
end

function _vsave_render(vl, path::AbstractString, cmd::NamedTuple)
    mktempdir() do dir
        input, vega = joinpath(dir, "figure.vl.json"), joinpath(dir, "figure.vg.json")
        write(input, _vl_json(_vsave_broadcast(_vsave_inline_data(_vsave_aspect(_with_kept_nice(_without_tick_caps(_without_ribbon_view(vl))))))))
        run_step(c, from, to) = (err = IOBuffer();
            success(pipeline(`$c --input $from --output $to`; stdout=devnull, stderr=err)) ||
                error("vsave: vl-convert could not write \"$path\":\n" * String(take!(err))))
        compile = cmd.compile
        if !isnothing(cmd.config)
            look = joinpath(dir, "config.json")
            write(look, _vl_json(cmd.config))
            compile = `$compile --config $look`
        end
        run_step(compile, input, vega)
        # A fresh parse, so the patch writes only into rows of its own. The
        # runtime's order (`_withLiveRows`, vendor/aov-runtime.js).
        vg = _tick_rule_patch!(_singular_domain_patch!(JSON.parse(read(vega, String)), _y_air(vl)))
        _zero_line_on(vl) && _zero_line_patch!(vg)
        _facet_cell_size_patch!(vg)
        write(vega, JSON.json(vg))
        run_step(cmd.render, vega, path)
    end
    path
end

# A file has no runtime to size a plot by its `config(axis=(; aspect=…))` (src/to_vegalite.jl,
# `_axis_aspect`), so its height is set here: its width over the aspect, from its
# authored width or else Vega-Lite's default continuous width, never more than an
# authored height (which narrows the plot instead). `DataAspect()` takes the ratio of
# the x and y domains when both are set (`axis=(; limits=…)`) on linear scales; a file
# without them keeps its height, as the measured ratio needs the drawn scales. Writes
# into copies only: the lowered spec may be the caller's.
_vsave_aspect(vl) = vl
function _vsave_aspect(vl::AbstractDict)
    aov = _as_dict(get(vl, "_aov", nothing))
    r = isnothing(aov) ? nothing : get(aov, "aspect", nothing)
    r == "data" && (r = _domain_aspect(vl))
    r isa Real || return vl
    out = copy(vl)
    inner = _as_dict(get(vl, "spec", nothing))
    node = isnothing(inner) ? out : (out["spec"] = copy(inner))
    cfg = something(_as_dict(get(vl, "config", nothing)), Dict{String,Any}())
    view = something(_as_dict(get(cfg, "view", nothing)), Dict{String,Any}())
    w = something(_as_number(get(node, "width", nothing)), _as_number(get(view, "continuousWidth", nothing)), 300)
    cap = _as_number(get(node, "height", nothing))
    if !isnothing(cap) && w / r > cap
        node["width"] = round(Int, cap * r)
    else
        haskey(node, "width") || (node["width"] = round(Int, w))
        node["height"] = round(Int, w / r)
    end
    out
end

# The ratio of the x domain's span to the y domain's, when every positional
# encoding of each sets the same two-number domain on a linear scale.
function _domain_aspect(vl::AbstractDict)
    span(ch) = begin
        doms = Set{Any}()
        ok = true
        _foreach_encoding(vl, ch, _reads_scale) do enc
            scale = something(_as_dict(get(enc, "scale", nothing)), Dict{String,Any}())
            d = get(scale, "domain", nothing)
            get(scale, "type", "linear") == "linear" && d isa AbstractVector && length(d) == 2 &&
                all(x -> x isa Real, d) ? push!(doms, (d[1], d[2])) : (ok = false)
        end
        ok && length(doms) == 1 ? abs(only(doms)[2] - only(doms)[1]) : nothing
    end
    x, y = span("x"), span("y")
    isnothing(x) || isnothing(y) || x <= 0 || y <= 0 ? nothing : x / y
end

# vl-convert loads no local file: a `geoshape(...)` URL naming a .geojson on
# disk — relative, absolute or file:// — renders an empty map with exit 0 and
# no warning (measured with vl-convert 1.9.0). And GeoJSON it fetches itself
# keeps its winding, so an RFC 7946 (counter-clockwise) file fills the map in one
# colour (snag `a-choropleth-of-89e8fdc1`). So every Vega-Lite URL data object
# (`url`, optional `format`/`name`) naming a local file or an http(s) address is
# read into the spec, its GeoJSON polygons rewound as `geoshape` rewinds inline
# geometry; data: URLs and other schemes stay. The walk copies the objects on its
# way and never writes into the lowered spec, which `to_vegalite(::Dict)` returns
# as the caller's own Dict; inline `values` payloads are shared, not walked.
# A layer without a facet field (a reference `VLines` with no panel column) is
# drawn in every panel, as the page draws it (`_broadcast_cross_source_layers!`,
# which `to_node` runs on every embed). Before, a file drew it in an extra
# "undefined" panel (snag `a-wrapped-facet-b4224030`). `_vsave_inline_data`
# returns fresh Dicts, so the broadcast writes into no caller's spec.
_vsave_broadcast(vl) = vl
_vsave_broadcast(vl::Dict) = _broadcast_cross_source_layers!(vl)

_vsave_inline_data(x) = x
_vsave_inline_data(v::AbstractVector) = Any[_vsave_inline_data(e) for e in v]
function _vsave_inline_data(d::AbstractDict)
    url = get(d, "url", nothing)
    if url isa AbstractString && all(k -> string(k) in ("url", "format", "name"), keys(d))
        text = _vsave_read_url(url)
        isnothing(text) || return _vsave_url_data(d, url, text)
    end
    Dict{String,Any}(string(k) => (string(k) == "values" ? v : _vsave_inline_data(v)) for (k, v) in d)
end

# The text a data URL names, or `nothing` for one vl-convert keeps (data:, and
# schemes other than file and http(s)).
function _vsave_read_url(url::AbstractString)
    lower = lowercase(url)
    if occursin(r"^https?://", lower)
        io = IOBuffer()
        try
            Downloads.download(url, io)
        catch e
            throw(ArgumentError("vsave: could not download the data URL \"$url\": " * sprint(showerror, e)))
        end
        return String(take!(io))
    end
    (startswith(lower, "data:") || (occursin(r"^[a-z][a-z0-9+.-]*://", lower) &&
        !startswith(lower, "file://"))) && return nothing
    path = abspath(startswith(lower, "file://") ? url[8:end] : url)
    isfile(path) || throw(ArgumentError(
        "vsave: the data URL \"$url\" names no file ($path); a local path is read relative to the current directory"))
    read(path, String)
end

function _vsave_url_data(d::AbstractDict, url::AbstractString, text::AbstractString)
    format = Dict{String,Any}(string(k) => v for (k, v) in get(d, "format", Dict{String,Any}()))
    # An http(s) address's extension is its path's, before any query.
    file = occursin(r"^https?://"i, url) ? first(split(url, r"[?#]")) : url
    kind = get!(() -> get(_VSAVE_URL_FORMATS, lowercase(last(splitext(file))), "json"), format, "type")
    values = kind in ("json", "topojson") ? JSON.parse(text; dicttype=Dict{String,Any}) : text
    kind == "json" && _rewind_geojson!(values)
    out = Dict{String,Any}("values" => values, "format" => format)
    haskey(d, "name") && (out["name"] = d["name"])
    out
end
