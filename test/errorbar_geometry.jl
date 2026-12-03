using TestItemRunner

@testsnippet AoVErrorbarGeometry begin
    using AlgebraOfVega, JSON, HTMX, HTMXObjects
    import Makie
    rows = (; x=[1.0, 2.0], y=[3.0, 4.0], low=[0.2, 0.3], high=[0.7, 0.8], g=["a", "b"],
        __aov_error_lower=[91.0, 92.0])
    updated = (; x=[2.0, 3.0], y=[2.0, 3.0], low=[0.4, 0.1], high=[0.9, 0.6], g=["a", "b"],
        __aov_error_lower=[93.0, 94.0])
    function figure(kind, direction, table=rows)
        positions = kind == :range ? (:y, :low, :high) :
            kind == :symmetric ? (:x, :y, :low) : (:x, :y, :low, :high)
        data(table) * mapping(positions...) *
            visual(kind == :range ? Rangebars : Errorbars; direction, linewidth=3.5, whiskerwidth=8) *
            config(width=240, height=180, scales=scales(
                X=(; domain=[0, 6], nice=false), Y=(; domain=[0, 6], nice=false)))
    end
    # Read the segments produced by Makie's real plotting recipe, independently
    # of AoV's lowering and Vega-Lite's generated fields.
    function native_segments(kind, direction, table=rows)
        args = kind == :range ? (table.y, table.low, table.high) :
            kind == :symmetric ? (table.x, table.y, table.low) : (table.x, table.y, table.low, table.high)
        plot = (kind == :range ? Makie.rangebars : Makie.errorbars)(args...; direction)
        collect.(plot.plot.linesegpairs[])
    end
end

@testitem "vsave errorbar endpoints agree with Makie in both directions" setup=[AoVErrorbarGeometry] tags=[:static, :vsave, :regression] begin
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        mktempdir() do dir
            for kind in (:symmetric, :asymmetric, :range), direction in (:x, :y)
                path = vsave(figure(kind, direction), joinpath(dir, "$(kind)-$(direction).svg"))
                if haskey(ENV, "AOV_ERRORBAR_SVG_EVIDENCE")
                    mkpath(ENV["AOV_ERRORBAR_SVG_EVIDENCE"])
                    cp(path, joinpath(ENV["AOV_ERRORBAR_SVG_EVIDENCE"], basename(path)); force=true)
                end
                svg = read(path, String)
                lines = [m.match for m in eachmatch(r"<line[^>]*aria-roledescription=\"errorbar\"[^>]*>", svg)]
                @test length(lines) == 2
                actual = Tuple{Float64,Float64}[]
                for line in lines
                    pos = match(r"transform=\"translate\(([^,]+),([^\)]+)\)\"", line)
                    @test !isnothing(pos)
                    isnothing(pos) && continue
                    x, y = parse.(Float64, pos.captures)
                    dx, dy = map(("x2", "y2")) do attr
                        m = match(Regex(attr * "=\"([^\"]+)\""), line)
                        isnothing(m) ? 0.0 : parse(Float64, m[1])
                    end
                    append!(actual, [(x, y), (x + dx, y + dy)])
                    @test occursin("stroke-width=\"3.5\"", line)
                end
                # Explicit [0,6] domains and 240×180 plot dimensions place
                # Makie's data-coordinate segments at these SVG coordinates.
                expected = [(40p[1], 180 - 30p[2]) for p in native_segments(kind, direction)]
                rounded(v) = sort([(round(x; digits=7), round(y; digits=7)) for (x,y) in v])
                @test rounded(actual) == rounded(expected)
                @test length(collect(eachmatch(r"h8v3\.5h-8Z|h3\.5v8h-3\.5Z", svg))) == 4
            end
        end
    end
end

@testitem "Relative and horizontal error bars match Makie's segments and preserve source rows" setup=[AoVErrorbarGeometry] tags=[:regression, :browser] begin
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-errorbar-geometry-") do dir
            html(x) = sprint(show, MIME"text/html"(), x)
            cases = Dict{String,Any}()
            plots = String[]
            for kind in (:symmetric, :asymmetric, :range), direction in (:x, :y)
                id = "$(kind)-$(direction)"
                fig = figure(kind, direction)
                cases[id] = (; direction, expected=native_segments(kind, direction),
                    updated=native_segments(kind, direction, updated))
                push!(plots, html(vdraw(fig; id)))
            end
            base = figure(:asymmetric, :y)
            cases["faceted"] = (; direction=:y, expected=native_segments(:asymmetric, :y),
                updated=native_segments(:asymmetric, :y, updated))
            push!(plots, html(vdraw(base * mapping(; row=:g); id="faceted")))
            cases["layered"] = (; direction=:y, expected=repeat(native_segments(:asymmetric, :y), 2),
                updated=repeat(native_segments(:asymmetric, :y, updated), 2))
            push!(plots, html(vdraw(base + base; id="layered")))
            head = join(html(n) for n in vega_head(; source=:inline))
            payload = JSON.json((; cases, rows=AlgebraOfVega.data_to_vl(updated)["values"]))
            driver = read(joinpath(@__DIR__, "errorbar_geometry.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'><link rel='icon' href='data:,'>" *
                head * "<body>" * join(plots) * "<script>window.ERRORBAR_CASES=" * payload *
                ";</script><script>" * driver * "</script></body>")
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1200
                --virtual-time-budget=30000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                stderr=joinpath(dir, "chrome.log")), String)
            write(joinpath(dir, "output.html"), output)
            result = match(r"<pre id=\"aov-errorbar-geometry-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
                @info "errorbar geometry browser checks" checks=report["checks"] failures=report["failures"]
                @test report["checks"] >= 400
                @test isempty(report["failures"])
            end
            # Retain exact pages and output when the caller requests evidence.
            if haskey(ENV, "AOV_ERRORBAR_EVIDENCE")
                cp(dir, ENV["AOV_ERRORBAR_EVIDENCE"]; force=true)
            end
        end
    end
end

@testitem "Errorbar direction, asymmetric errors and tooltips keep the caller's data" setup=[AoVErrorbarGeometry] tags=[:translation, :regression] begin
    before = deepcopy(rows)
    for direction in (:x, :y)
        vl = @test_logs to_vegalite(figure(:asymmetric, direction); interactive=false)
        tt = vl["encoding"]["tooltip"]
        @test Set(t["field"] for t in tt) == Set(["x", "y", "low", "high"])
        @test vl["data"]["values"] == AlgebraOfVega.data_to_vl(rows)["values"]
        @test rows == before
    end
    @test_throws ArgumentError to_vegalite(data(rows)*mapping(:x,:y,:low)*visual(Errorbars; direction=:z))
    @test_throws ArgumentError to_vegalite(data(rows)*mapping(:x,:low,:high)*visual(Rangebars; direction=:z))
end
