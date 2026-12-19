using TestItemRunner

@testsnippet AoVRegionSelection begin
    using AlgebraOfVega, JSON

    # In a 300 px view the points land at (60, 60) and (240, 240).
    axis = Dict("scale" => Dict("domain" => [0, 10]))
    opacity = Dict("condition" => Dict("param" => "brush", "empty" => false, "value" => 1),
                   "value" => 0.3)
    plot = data((; x=[2, 8], y=[8, 2])) * mapping(:x, :y) * visual(Scatter; markersize=12) *
        config(width=300, height=300, params=[Dict("name" => "brush", "select" => "region")],
               encoding=Dict("x" => axis, "y" => axis, "opacity" => opacity))
    has_cli = haskey(ENV, "AOV_VL_CONVERT") || !isnothing(Sys.which("vl-convert"))
end

@testitem "vsave exports a region selection with an empty brush" setup=[AoVRegionSelection] tags=[:static, :vsave, :regression] begin
    if !has_cli
        @test_skip "vl-convert is not installed"
    else
        mktempdir() do dir
            for ext in ("svg", "png", "pdf")
                path = joinpath(dir, "region.$ext")
                cmd = AlgebraOfVega._vsave_command(path)
                @test cmd.compile.exec[2:4] == ["vl2vg", "--vl-version", AlgebraOfVega.VEGALITE_VERSION]
                @test vsave(plot, path) == path
            end
            svg = read(joinpath(dir, "region.svg"), String)
            # Check the brush itself. Every SVG also has an empty foreground path.
            @test occursin(r"\bbrush_brush\b[^>]*><path\b[^>]*\sd=\"\"", svg)
            points = [m.match for m in eachmatch(r"<path\b[^>]*aria-roledescription=\"point\"[^>]*>", svg)]
            @test length(points) == 2
            for (p, xy) in zip(points, ([60, 60], [240, 240]))
                @test occursin("opacity=\"0.3\"", p)
                t = match(r"transform=\"translate\(([^)]+)\)", p)
                @test parse.(Float64, split(t[1], ',')) ≈ xy
            end
            @test read(joinpath(dir, "region.png"))[1:8] == UInt8[0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]
            @test startswith(read(joinpath(dir, "region.pdf"), String), "%PDF-")
        end
    end
end

@testitem "region selection and literal transforms agree in Chrome and vl-convert" setup=[AoVChrome, AoVRegionSelection] tags=[:browser, :regression, :interactivity] begin
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        node = Sys.which("node")
        isnothing(node) && error("Node.js is required to drive the region selection browser test")
        mktempdir() do dir
            # The input reference is escaped. The default transform output key
            # must be the original name, including its single literal backslash.
            x = Symbol("a\\b")
            rows = NamedTuple{(x, :y)}((collect(1:10), collect(3:2:21)))
            specs = Dict("region" => to_vegalite(plot))
            for op in ("regression", "loess")
                line = data(rows) * mapping(x, :y) * visual(Lines) *
                    config(transform=[Dict(op => "y", "on" => "a\\\\b")])
                specs[op] = to_vegalite(line; interactive=false)
            end
            graphs = Dict{String,Any}()
            if has_cli
                cli = AlgebraOfVega._vl_convert()
                for (name, spec) in specs
                    file = joinpath(dir, "$name.json")
                    write(file, AlgebraOfVega._vl_json(spec))
                    graphs[name] = JSON.parse(read(`$cli vl2vg --vl-version $(AlgebraOfVega.VEGALITE_VERSION) -i $file`, String))
                end
            else
                @test_skip "vl-convert is not installed for comparison with the browser compiler"
            end
            head = join(sprint(show, MIME"text/html"(), n) for n in vega_head(; source=:inline))
            page = joinpath(dir, "page.html")
            payload = AlgebraOfVega._vl_json((; specs, graphs))
            write(page, "<!doctype html><meta charset='utf-8'>", head,
                "<body><div id='plot'></div><script>window.fixture=", payload, ";</script></body>")
            driver = joinpath(@__DIR__, "region_selection.mjs")
            log = joinpath(dir, "chrome.log")
            cmd = `$node $driver $chrome $page $(joinpath(dir, "profile"))`
            report = chrome_output(cmd, log)
            println(report)
            @test occursin("Lasso selected only", report)
        end
    end
end
