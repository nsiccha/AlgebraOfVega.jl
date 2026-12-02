using TestItemRunner

@testitem "current Vega preserves AoV sizing and authored dimensions" setup=[AoVTestImports] tags=[:translation, :regression] begin
    using JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        points = data((; x=[1.0, 2.0], y=[3.0, 4.0])) * mapping(:x, :y) * visual(Scatter)
        cases = [
            (; spec=to_vegalite(points; interactive=false), width=200, height=200),
            (; spec=to_vegalite(points + points; interactive=false), width=200, height=200),
            (; spec=to_vegalite(points * config(config=(; view=(; continuousWidth=420, continuousHeight=180))); interactive=false), width=420, height=180),
            (; spec=to_vegalite(points * config(width=310, height=170); interactive=false), width=310, height=170),
        ]
        mktempdir() do dir
            path = joinpath(dir, "cases.json")
            write(path, JSON.json(cases))
            @test success(`$node $(joinpath(@__DIR__, "runtime_defaults.js")) $(AlgebraOfVega.vega_vendor_dir()) $path`)
        end
    end
end

@testitem "Vega-Lite 6 MIME covers every figure shape" setup=[AoVTestImports] tags=[:translation, :regression] begin
    using JSON
    points = data((; x=[1.0, 2.0], y=[3.0, 4.0])) * mapping(:x, :y) * visual(Scatter)
    for spec in (points, points + points, points * config(width=310), vconcat(points, points))
        mime = MIME"application/vnd.vegalite.v6+json"()
        @test showable(mime, spec)
        output = sprint(show, mime, spec)
        @test output == to_json(spec)
        @test JSON.parse(output)["\$schema"] == "https://vega.github.io/schema/vega-lite/v6.json"
        @test sprint(show, MIME"application/vnd.vegalite.v5+json"(), spec) == output
    end
end
