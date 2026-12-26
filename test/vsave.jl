# vsave(spec, path): the figure `vdraw` shows, written to a PDF, SVG or PNG file
# through the vl-convert CLI (snag `static-pdf-expor-6f71e52e`, design decision
# `0qoxatl`). Before it, a `geoshape` map had no file export at all: `sdraw`
# refuses it, and a consumer's own `to_json` + vl-convert call drew an empty
# map, with exit 0 and no warning, whenever the geometry was a local file.

# Several vl-convert builds report the same version. Tests needing the
# vendored compiler's fixes check its source commit. CI pins it and never skips.
@testsnippet AoVPinnedConverter begin
    using AlgebraOfVega, JSON
    function with_pinned_converter(f)
        readme = read(joinpath(pkgdir(AlgebraOfVega), "vendor", "README.md"), String)
        compiler = match(r"source commit\s+`([0-9a-f]{40})`", readme)[1]
        exe = something(get(ENV, "AOV_VL_CONVERT", nothing), Sys.which("vl-convert"), "")
        build = isempty(exe) ? "" : joinpath(dirname(realpath(exe)), "aov-build.json")
        current = isfile(build) && JSON.parsefile(build)["compiler_source_commit"] == compiler
        if !current && !haskey(ENV, "CI")
            @test_skip "vl-convert with Vega-Lite source $compiler is not installed"
        else
            mktempdir(f)
        end
    end
end

@testitem "vsave: format, resolution and locale are checked before anything renders" setup=[AoVGeoshapeMapFixtures] tags=[:static, :geoshape, :vsave] begin
    @test_throws ArgumentError vsave(kreis_map, "map.jpg")
    @test_throws ArgumentError vsave(kreis_map, "map")
    # scale/ppi size a PNG; a PDF or SVG is vector output.
    @test_throws ArgumentError vsave(kreis_map, "map.pdf"; scale=2)
    @test_throws ArgumentError vsave(kreis_map, "map.svg"; ppi=300)
    @test_throws ArgumentError vsave(kreis_map, "map.svg"; locale=:xx)
    # An AOV_VL_CONVERT that names no file is an error naming the variable.
    err = withenv("AOV_VL_CONVERT" => joinpath(tempdir(), "no-such-vl-convert")) do
        try
            vsave(kreis_map, joinpath(tempdir(), "aov-vsave-never.svg"))
            nothing
        catch e
            e
        end
    end
    @test err isa ErrorException
    @test occursin("AOV_VL_CONVERT", sprint(showerror, err))
    @test !isfile(joinpath(tempdir(), "aov-vsave-never.svg"))
end

@testitem "vsave: local and http(s) geometry is read into the spec, rewound, the caller's Dict untouched" setup=[AoVGeoshapeMapFixtures, AoVBrowserServer] tags=[:static, :geoshape, :vsave] begin
    using JSON, Sockets
    inline = AlgebraOfVega._vsave_inline_data
    geo_unit(vl) = haskey(vl, "layer") ? vl["layer"][1] : vl
    lookup_data(vl) = only(t for t in geo_unit(vl)["transform"] if haskey(t, "lookup"))["from"]["data"]
    mktempdir() do dir
        file = joinpath(dir, "kreise.geojson")
        open(io -> JSON.print(io, kreise_geo), file, "w")
        expected = lookup_data(to_vegalite(data(kreise) * mapping(:AGS; color=:effect) *
            geoshape(kreise_geo) + points; interactive=false))
        for url in ("kreise.geojson", file, "file://" * file)
            vl = to_vegalite(data(kreise) * mapping(:AGS; color=:effect) * geoshape(url) + points;
                interactive=false)
            before = JSON.json(vl)
            got = lookup_data(cd(() -> inline(vl), dir))
            # The same features a parsed-Dict geometry lowers to.
            @test got["values"] == expected["values"]
            @test got["format"] == Dict{String,Any}("type" => "json", "property" => "features")
            @test !haskey(got, "url")
            @test JSON.json(vl) == before
        end
        # An RFC 7946 file (counter-clockwise rings) is rewound as vdraw draws it:
        # the same features the clockwise Dict lowers to (snag `a-choropleth-of-89e8fdc1`).
        rfc7946 = JSON.parse(JSON.json(kreise_geo); dicttype=Dict{String,Any})
        for f in rfc7946["features"]
            reverse!(only(f["geometry"]["coordinates"]))
        end
        open(io -> JSON.print(io, rfc7946), joinpath(dir, "rfc7946.geojson"), "w")
        vl = to_vegalite(data(kreise) * mapping(:AGS; color=:effect) * geoshape("rfc7946.geojson"); interactive=false)
        @test lookup_data(cd(() -> inline(vl), dir))["values"] == expected["values"]
        # vl-convert would fetch an http(s) address itself and keep its winding, so
        # vsave reads it too.
        with_page_server(dir) do root
            for name in ("kreise.geojson", "rfc7946.geojson?service=wfs")
                vl = to_vegalite(data(kreise) * mapping(:AGS; color=:effect) * geoshape("$root/$name");
                    interactive=false)
                got = lookup_data(inline(vl))
                @test got["values"] == expected["values"]
                @test got["format"] == Dict{String,Any}("type" => "json", "property" => "features")
            end
        end
        # An address that cannot be read fails loudly, naming it.
        socket = Sockets.listen(Sockets.localhost, 0)
        port = Int(Sockets.getsockname(socket)[2])
        close(socket)
        gone = "http://127.0.0.1:$port/kreise.geojson"
        err = try
            inline(to_vegalite(data(kreise) * mapping(:AGS; color=:effect) * geoshape(gone); interactive=false))
            nothing
        catch e
            e
        end
        @test err isa ArgumentError && occursin(gone, sprint(showerror, err))
        # A data: URL is already inline and is left to vl-convert.
        vl = to_vegalite(data(kreise) * mapping(:AGS; color=:effect) * geoshape("data:application/json,{}");
            interactive=false)
        @test lookup_data(inline(vl))["url"] == "data:application/json,{}"
        # A local path that names no file fails loudly instead of drawing nothing.
        missing_map = to_vegalite(data(kreise) * mapping(:AGS; color=:effect) * geoshape("nope.geojson");
            interactive=false)
        @test_throws ArgumentError cd(() -> inline(missing_map), dir)
        # CSV/TSV URL data keeps its text and gets the format the extension implied.
        write(joinpath(dir, "rows.csv"), "x,y\n1,2\n")
        csv = cd(() -> inline(Dict{String,Any}("data" => Dict{String,Any}("url" => "rows.csv"))), dir)
        @test csv["data"] == Dict{String,Any}("values" => "x,y\n1,2\n", "format" => Dict{String,Any}("type" => "csv"))
    end
end

@testitem "vsave: maps with lon/lat marks render to PDF, SVG and PNG through vl-convert" setup=[AoVGeoshapeMapFixtures] tags=[:static, :geoshape, :vsave] begin
    using JSON
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        mktempdir() do dir
            cd(dir) do
                open(io -> JSON.print(io, kreise_geo), "kreise.geojson", "w")
                map_spec(geo) = (data(kreise) * mapping(:AGS; color=:effect) * geoshape(geo) + points) *
                    config(title="Kreise", width=300, height=200)
                polygons(svg) = count("aria-roledescription=\"geoshape\"", read(svg, String))

                @test vsave(map_spec(kreise_geo), "dict.svg") == "dict.svg"
                @test polygons("dict.svg") == length(kreise.AGS)
                @test count("aria-roledescription=\"point\"", read("dict.svg", String)) == length(sites.name)
                # A geometry file renders exactly like the parsed Dict.
                vsave(map_spec("kreise.geojson"), "file.svg")
                @test read("file.svg") == read("dict.svg")
                # So does an RFC 7946 one, wound counter-clockwise: each district is
                # drawn as itself, not as the globe minus it (snag `a-choropleth-of-89e8fdc1`).
                rfc7946 = JSON.parse(JSON.json(kreise_geo); dicttype=Dict{String,Any})
                foreach(f -> reverse!(only(f["geometry"]["coordinates"])), rfc7946["features"])
                open(io -> JSON.print(io, rfc7946), "rfc7946.geojson", "w")
                vsave(map_spec("rfc7946.geojson"), "rfc7946.svg")
                @test read("rfc7946.svg") == read("dict.svg")

                @test startswith(read(vsave(map_spec(kreise_geo), "map.pdf"), String), "%PDF-")
                png_width(f) = Int(ntoh(reinterpret(UInt32, read(f)[17:20])[1]))
                vsave(map_spec(kreise_geo), "map1.png")
                vsave(map_spec(kreise_geo), "map2.png"; scale=2)
                @test read("map1.png")[1:8] == UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
                @test png_width("map2.png") == 2 * png_width("map1.png")

                # One shared colour domain across a map series, German number format.
                counts = data((; AGS=kreise.AGS, n=[1200, 3400, 5600])) * mapping(:AGS; color=:n) *
                    geoshape(kreise_geo)
                shared = scales(Color=(; colormap=:viridis, colorrange=(0, 6000)))
                vsave(counts, shared, "de.svg"; locale=:de)
                vsave(counts, shared, "en.svg")
                @test occursin(r">\d\.000<", read("de.svg", String))
                @test occursin(r">\d,000<", read("en.svg", String))

                # A framed figure is written at its start frame.
                yearly = data((; AGS=["01001", "01002", "01001"], year=[2020, 2020, 2021], v=[1.0, 2.0, 3.0])) *
                    mapping(:AGS; color=:v) * geoshape(kreise_geo) * config(frame=(; field=:year, start=:last))
                vsave(yearly, "frame.svg")
                @test polygons("frame.svg") == 1
            end
        end
    end
end

@testitem "vsave: map labels keep each layer's fixed font size" setup=[AoVGeoshapeMapFixtures] tags=[:static, :geoshape, :vsave] begin
    # Snag `aov-text-fontsiz-2339eeb1`: two label layers at fontsize 7 and 10
    # both drew at Vega-Lite's 11 px default.
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        label(fontsize) = data(sites) * mapping(:lon, :lat; text=:name) *
            visual(AlgebraOfVega.Makie.Text; fontsize, color="#3a3a3a")
        mktempdir() do dir
            svg = vsave(kreis_map + label(7) + label(10), joinpath(dir, "labels.svg"))
            sizes = [m[1] for m in eachmatch(r"aria-roledescription=\"text mark\"[^>]*font-size=\"([\d.]+)px\"", read(svg, String))]
            @test sort(sizes) == [fill("10", length(sites.name)); fill("7", length(sites.name))]
        end
    end
end

@testitem "vsave: conditional colour rules stay out of unrelated legends" tags=[:static, :vsave, :regression] begin
    # Decision `0wz4vud`: `nan_color`, `lowclip`, and `highclip` on a continuous
    # colour scale must not vanish or tint unrelated `marker`, `markersize`,
    # `opacity`, `linestyle`, or `linewidth` legends in static exports.
    using AlgebraOfVega
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        rows = (; x=[1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0], y=[1.0, 2.0, 1.5, 2.5, 1.8, 2.2, 1.2],
            z=[1.0, 2.0, 3.0, 4.0, NaN, -1.0, 10.0], w=[10.0, 20.0, 30.0, 40.0, 20.0, 30.0, 40.0],
            day=["Mon", "Tue", "Mon", "Tue", "Mon", "Tue", "Mon"])
        cond_color = scales(Color=(; colormap=:viridis, colorrange=(0.0, 5.0),
            nan_color=:transparent, lowclip=:red, highclip=:green))
        scatter = data(rows) * mapping(:x, :y; color=:z, marker=:day => "Day",
            markersize=:w => "Size", opacity=:y => "Alpha") *
            visual(Scatter) * config(; width=260, height=160, scales=cond_color)
        nan_only = data(rows) * mapping(:x, :y; color=:z, marker=:day => "Day") *
            visual(Scatter) * config(; width=260, height=160,
                scales=scales(Color=(; colormap=:viridis, colorrange=(0.0, 5.0), nan_color=:transparent)))
        lines = data(rows) * mapping(:x, :y; color=:z, linestyle=:day => "Day",
            linewidth=:w => "Width") * visual(Lines) * config(; width=260, height=160, scales=cond_color)

        function legend_symbol_paths(svg_text, title)
            # Extract `<path ...>` elements inside the role-legend group carrying `title`,
            # tracking balanced `<g>` tags instead of assuming fixed closing-tag depth.
            paths = String[]
            marker = "<g class=\"mark-group role-legend\""
            tag_re = r"<g\b[^>]*/>|<g\b|</g>"
            pos = firstindex(svg_text)
            while (r = findnext(marker, svg_text, pos)) !== nothing
                depth = 0
                cur = first(r)
                stop = lastindex(svg_text)
                while cur <= lastindex(svg_text) && (tm = match(tag_re, svg_text, cur)) !== nothing
                    last_idx = tm.offset + ncodeunits(tm.match) - 1
                    if !endswith(tm.match, "/>")
                        depth += tm.match == "</g>" ? -1 : 1
                    end
                    if depth == 0
                        stop = last_idx
                        break
                    end
                    cur = nextind(svg_text, last_idx)
                end
                block = SubString(svg_text, first(r), stop)
                pos = stop < lastindex(svg_text) ? nextind(svg_text, stop) : lastindex(svg_text) + 1
                occursin(">" * title * "</text>", block) || continue
                for sm in eachmatch(r"<g class=\"mark-symbol role-legend-symbol\"[^>]*>(.*?)</g>"s, block)
                    for pm in eachmatch(r"<path\b[^>]*>", sm[1])
                        push!(paths, pm.match)
                    end
                end
            end
            paths
        end

        mktempdir() do dir
            svg_path = vsave(scatter, joinpath(dir, "cond_scatter.svg"))
            svg_text = read(svg_path, String)
            for title in ("Day", "Size", "Alpha")
                paths = legend_symbol_paths(svg_text, title)
                @test length(paths) >= 2
                @test all(p -> occursin("fill=\"black\"", p), paths)
                @test all(p -> !occursin("fill=\"red\"", p) && !occursin("fill=\"green\"", p), paths)
            end
            # Real clipped data marks keep red/green while color gradient stays present.
            @test occursin("<linearGradient", svg_text)
            @test occursin("aria-roledescription=\"point\"", svg_text)
            @test occursin("fill=\"red\"", svg_text) && occursin("fill=\"green\"", svg_text)

            nan_svg = read(vsave(nan_only, joinpath(dir, "cond_nan_only.svg")), String)
            nan_paths = legend_symbol_paths(nan_svg, "Day")
            @test length(nan_paths) == 2
            @test all(p -> occursin("fill=\"black\"", p), nan_paths)

            png_path = vsave(scatter, joinpath(dir, "cond_scatter.png"))
            @test read(png_path)[1:8] == UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
            pdf_path = vsave(scatter, joinpath(dir, "cond_scatter.pdf"))
            @test String(read(pdf_path)[1:5]) == "%PDF-"

            lsvg_path = vsave(lines, joinpath(dir, "cond_lines.svg"))
            lsvg_text = read(lsvg_path, String)
            for title in ("Day", "Width")
                paths = legend_symbol_paths(lsvg_text, title)
                @test length(paths) >= 2
                @test all(p -> occursin("stroke=\"#888\"", p), paths)
                @test all(p -> !occursin("stroke=\"red\"", p) && !occursin("stroke=\"green\"", p), paths)
            end
        end
    end
end

# A file had only the look written into the figure, so a report that draws a
# page's figures called the converter itself to pass the page's theme.
@testitem "vsave draws a figure in the look given as config" tags=[:vsave, :theme] begin
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        figure = data((; x=[1, 2], y=[2, 1])) * mapping(:x, :y) * visual(Scatter) * config(width=200, height=100)
        look = Dict("background" => "#102030", "axis" => Dict("labelColor" => "#aabbcc", "gridColor" => "#334455"))
        mktempdir() do dir
            svg(spec; kw...) = read(vsave(spec, joinpath(dir, "f.svg"); kw...), String)
            plain, themed = svg(figure), svg(figure; config=look)
            for color in ("#102030", "#aabbcc", "#334455")
                @test occursin(color, themed) && !occursin(color, plain)
            end
            # What the figure sets itself wins, as on a page.
            own = svg(figure * config(config=Dict("axis" => Dict("labelColor" => "#ddeeff"))); config=look)
            @test occursin("#ddeeff", own) && !occursin("#aabbcc", own) && occursin("#334455", own)
            # A named tuple, a lowered spec, and a PNG.
            @test svg(to_vegalite(figure; interactive=false); config=(; background="#102030", axis=look["axis"])) == themed
            @test filesize(vsave(figure, joinpath(dir, "f.png"); config=look)) > 0
        end
    end
end
