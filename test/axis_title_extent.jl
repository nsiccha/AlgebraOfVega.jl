using TestItemRunner

# Labels are drawn whole (`labelLimit=0`), but Vega puts an axis title at most
# `maxExtent` (200 px by default) from its axis, so the title of an axis with a
# longer label was drawn through that label (snag `axis-title-over-441df974`).
@testsnippet AoVAxisTitleFixtures begin
    using AlgebraOfVega, JSON
    long = "Fixed effect of the baseline measurement on the slope, all groups"
    rows(names) = [(; name, x=Float64(i), panel="Panel $(1 + i % 2)") for (i, name) in enumerate(names)]
    lying(names; facet...) = data(rows(names)) * mapping(:x => "Estimate", :name => "Parameter"; facet...) * visual(Scatter)
    # The names below the plot, turned upright.
    upright(names) = data(rows(names)) * mapping(:name => "Parameter", :x => "Estimate") * visual(Scatter) *
        config(encoding=(; x=(; axis=(; labelAngle=-90))))
    old = config(config=(; axis=(; maxExtent=200)))   # Vega's default
end

@testitem "an axis title may stand beyond any label, unless the figure says otherwise" setup=[AoVAxisTitleFixtures] tags=[:translation, :config, :regression] begin
    names = ["EC50", long]
    high = AlgebraOfVega._AXIS_MAX_EXTENT
    base = lying(names)
    line = data(rows(names)) * mapping(:x => "Estimate", :name => "Parameter") * visual(Lines)
    for figure in (base, base + line, lying(names; col=:panel), vconcat(base, base))
        axis = to_vegalite(figure)["config"]["axis"]
        @test axis["maxExtent"] == high
        @test axis["labelLimit"] == 0
    end
    @test to_vegalite(base * old)["config"]["axis"]["maxExtent"] == 200
    @test to_vegalite(base * old)["config"]["axis"]["labelLimit"] == 0
    # Another setting of the axes keeps the default.
    @test to_vegalite(base * config(config=(; axis=(; grid=false))))["config"]["axis"]["maxExtent"] == high
    # One axis alone: its own setting stands beside the default, and Vega-Lite takes the nearer one.
    one = to_vegalite(base * config(config=(; axisY=(; maxExtent=120)), encoding=(; x=(; axis=(; maxExtent=90)))))
    @test one["config"]["axis"]["maxExtent"] == high
    @test one["config"]["axisY"]["maxExtent"] == 120
    @test one["encoding"]["x"]["axis"]["maxExtent"] == 90
    # Only axes have it, and a raw Vega-Lite Dict is not touched.
    @test !haskey(to_vegalite(base)["config"]["legend"], "maxExtent")
    @test !haskey(to_vegalite(base)["config"]["header"], "maxExtent")
    @test !haskey(to_vegalite(Dict{String,Any}("mark" => "point")), "config")
end

@testitem "vsave draws the axis title beyond the longest label" setup=[AoVAxisTitleFixtures] tags=[:static, :vsave, :regression] begin
    if isempty(get(ENV, "AOV_VL_CONVERT", something(Sys.which("vl-convert"), "")))
        @test_skip "the vl-convert CLI is not installed"
    else
        mktempdir(prefix="kb-axis-title-") do dir
            svg(name, figure) = read(vsave(figure, joinpath(dir, name * ".svg")), String)
            # How far from its axis the title "Parameter" stands (one per panel).
            distances(svg, coordinate) = [abs(parse(Float64, m[coordinate])) for m in
                eachmatch(r"<text[^>]*transform=\"translate\((-?[\d.]+),(-?[\d.]+)\)[^>]*>Parameter<", svg)]
            for (k, draw, coordinate, facet) in (("lying", lying, 1, (;)), ("panels", lying, 1, (; col=:panel)))
                once, twice = [long, "EC50"], [long * " " * long, "EC50"]
                now, before = distances(svg(k, draw(once; facet...)), coordinate), distances(svg(k * "_old", draw(once; facet...) * old), coordinate)
                @test !isempty(now) && length(now) == length(before)
                @test all(<(210), before)        # the control: held at 200 px
                @test all(>(230), now)
                # The title follows the label, however long that is.
                far = distances(svg(k * "_far", draw(twice; facet...)), coordinate)
                @test all(far .> 1.8 .* now)
            end
            # Below the plot, with the names turned upright, the title is one step further down.
            height(svg) = parse(Float64, match(r"<svg[^>]*\bheight=\"([\d.]+)\"", svg)[1])
            @test height(svg("upright", upright([long, "EC50"]))) > height(svg("upright_old", upright([long, "EC50"]) * old)) + 5
            # With short labels nothing moves.
            for (k, draw) in (("short", lying), ("short_upright", upright))
                @test svg(k, draw(["Emax", "EC50"])) == svg(k * "_old", draw(["Emax", "EC50"]) * old)
            end
        end
    end
end

@testitem "an axis title stands clear of long labels in Chrome" setup=[AoVChrome, AoVAxisTitleFixtures] tags=[:regression, :browser] begin
    include(joinpath(@__DIR__, "browser_checks.jl"))
    # In the middle row (column), where the title stands.
    names = ["EC50", long, "Slope"]
    specs = Dict(k => AlgebraOfVega._embed_spec(v) for (k, v) in [
        "lying" => lying(names) * config(height=120),
        "upright" => upright(names) * config(height=160),
        "panels" => lying(names; col=:panel) * config(height=120),
        "short" => lying(["Emax", "EC50"]) * config(height=120),
        "old" => lying(names) * config(height=120) * old,
        "old_short" => lying(["Emax", "EC50"]) * config(height=120) * old])
    fixture = replace(JSON.json(specs), "</" => "<\\/")
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div id='title-column' style='width:1000px'><div class='aov-plot-area'><div id='titled'></div></div></div>" *
        "<script>window.AOV_AXIS_TITLES=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "axis_title_extent.js"), "aov-axis-title-results"; min_checks=30)
end
