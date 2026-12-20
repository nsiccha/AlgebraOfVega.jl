using TestItemRunner

# Axis ticks spaced as the hand-made explainer pictures space them (snag
# `i-compared-the-a-8c101254`, decision `1cvwe8d`): at least 90 px apart on x
# (at least 3 ticks) and 42 px apart on y (at least 2), with the step ROUNDED
# UP to 1, 2 or 5 times a power of ten, and the next finer step where fewer
# than two would show (`niceTicks`, BayesianRegressionReports
# explainers/page/plot.js). Before, AoV asked Vega for 7 x and 5 y ticks (or
# one per 40 px on a smaller plot) and Vega rounded the step to the NEAREST
# such number, so Portfolio's caesium charts drew about twice the pictures'
# ticks: 0, 0.2, …, 1.2 on a 162 px plot of 0–1.15 where the picture shows
# 0, 0.5, 1. The runtime computes each such axis's count in the view
# (`_tickRulePatch`, vendor/aov-runtime.js); a `vsave` file and a bare page
# use the Julia port and the same JavaScript function, respectively.

# The four reported charts with the domains and plot sizes of their pictures,
# and the ticks the pictures draw there.
@testsnippet AoVTickRuleCases begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    curve(xlo, xhi, ylo, yhi) = (; x=collect(range(xlo, xhi; length=60)),
        y=[ylo + (yhi - ylo) * (0.5 + 0.5 * sin(i / 6)) for i in 0:59])
    case(xlo, xhi, ylo, yhi, w, h) = data(curve(xlo, xhi, ylo, yhi)) * mapping(:x, :y) * visual(Lines) *
        config(width=w, height=h, axis=(; limits=((xlo, xhi), (ylo, yhi))))
    cases = [
        # (figure, the picture's y ticks, its x ticks)
        "density" => (case(-1, 4, 0, 1.15, 660, 162), [0, 0.5, 1], collect(-1:4)),
        "prior" => (case(-2.1, 7.1, 0, 0.27, 660, 122), [0, 0.1, 0.2], collect(-2:2:6)),
        "basis" => (case(-300, 300, -0.00085, 0, 660, 162), [-0.0005, 0], collect(-300:100:300)),
        "trend" => (case(1993, 2027, 0, 18, 660, 162), collect(0:5:15), collect(1995:5:2025)),
    ]
    near(a, b) = length(a) == length(b) && all(isapprox.(a, b; atol=1e-9 * max(1, maximum(abs, b))))
end

@testitem "the lowering records the tick counts it writes" tags=[:defaults] begin
    using AlgebraOfVega
    import AlgebraOfGraphics, Dates
    rows = (; x=collect(0.0:1:100), y=sin.(0.0:1:100))
    plot = data(rows) * mapping(:x, :y) * visual(Lines)
    # The 7/5 counts of an authored size, a fallback for a renderer without
    # the rule, are recorded so the rule's renderers drop exactly these.
    capped = to_vegalite(plot * config(width=1200, height=400))
    @test capped["config"]["axisX"]["tickCount"] == 7 && capped["config"]["axisY"]["tickCount"] == 5
    @test capped["_aov"]["tickCap"] == Dict("axisX" => 7, "axisY" => 5)
    # An authored count is the figure's: not recorded, and kept.
    own = to_vegalite(plot * config(width=1200, height=400, config=Dict("axisX" => Dict("tickCount" => 20))))
    @test own["config"]["axisX"]["tickCount"] == 20 && own["_aov"]["tickCap"] == Dict("axisY" => 5)
    @test !haskey(get(to_vegalite(plot * config(width=1200, config=Dict("axis" => Dict("tickCount" => 3)))), "_aov", Dict()), "tickCap")
    @test !haskey(get(to_vegalite(plot * config(width=200, height=150)), "_aov", Dict()), "tickCap")
    dropped = AlgebraOfVega._without_tick_caps(own)
    @test dropped["config"]["axisX"]["tickCount"] == 20
    @test !haskey(get(dropped["config"], "axisY", Dict()), "tickCount")
    # A copy: the lowered spec keeps its counts.
    @test own["config"]["axisY"]["tickCount"] == 5
    @test AlgebraOfVega._without_tick_caps(to_vegalite(plot)) isa Dict
    # A stack has one config, the first panel's that sets each key: recorded
    # when that panel's count was the lowering's.
    stack = to_vegalite(vconcat(plot * config(height=300), plot * config(height=120)))
    @test stack["config"]["axisY"]["tickCount"] == 5 && stack["_aov"]["tickCap"] == Dict("axisY" => 5)
    mine = to_vegalite(vconcat(plot * config(height=300, config=Dict("axisY" => Dict("tickCount" => 5))), plot * config(height=400)))
    @test mine["config"]["axisY"]["tickCount"] == 5 && !haskey(get(mine["_aov"], "tickCap", Dict()), "axisY")
    # The bare page draws without the fallback counts and runs the rule.
    page = to_html(plot * config(width=1200, height=400); id="tr-bare")
    js = AlgebraOfVega._vendor_asset("aov-runtime.js").patches
    @test occursin(js["_tickRulePatch"], page) && !occursin("\"tickCount\":7", page)
    # A time axis beside a category axis: the patch gives it its 7 back.
    when = (; t=collect(Dates.Date(2025, 1, 1):Dates.Month(1):Dates.Date(2025, 9, 1)), k=repeat(["a", "b", "c"], 3))
    timeline = to_vegalite(data(when) * mapping(:t, :k) * visual(Scatter) * config(width=1200))
    @test AlgebraOfVega._may_take_tick_rule(timeline)
    opts = AlgebraOfVega._standalone_embed_opts(timeline)
    @test occursin(js["_tickRulePatch"], opts)
    @test !occursin(js["_singularDomainPatch"], opts) && !occursin(js["_zeroLinePatch"], opts)
    # Two category axes: nothing to patch.
    categories = to_vegalite(data(when) * mapping(:k, :k) * visual(Scatter))
    @test !AlgebraOfVega._may_take_tick_rule(categories)
    @test all(p -> !occursin(p, AlgebraOfVega._standalone_embed_opts(categories)), values(js))
end

# The Julia port and the standalone function in isolation should both
# write the same Vega as the runtime. The counts dropped before the
# compile are the runtime's, and the drawn ticks are the pictures'.
@testitem "vsave and a bare page space ticks as the runtime does" setup=[AoVTickRuleCases] tags=[:defaults, :static, :vsave] begin
    using JSON
    import Dates
    lower(f) = AlgebraOfVega._with_rows_inline(() -> to_vegalite(f; interactive=false))
    plain = data((; x=collect(0.0:1:100), y=collect(0.0:1:100))) * mapping(:x, :y) * visual(Lines)
    two = (; x=repeat(collect(0.0:1:20), 2), y=vcat(collect(0.0:0.05:1), collect(0.0:5:100)), g=repeat(["a", "b"], inner=21))
    figures = vcat([name => first(c) for (name, c) in cases], [
        "capped" => plain * config(width=1200, height=400),
        "stack" => vconcat(plain * config(height=300), plain * config(height=122)),
        "cells" => data(two) * mapping(:x, :y; row=:g) * visual(Lines) * config(width=300, height=162, facet=(; linkyaxes=:none)),
        "authored" => plain * config(width=660, height=162, encoding=(; x=(; axis=(; tickCount=12)))),
        "log" => data((; x=[1.0, 10, 100], y=[1.0, 50, 400])) * mapping(:x, :y) * visual(Lines) *
            config(width=660, height=300, scales=scales(Y=(; scale=log10))),
        "hist" => data((; v=collect(0.0:0.1:10))) * mapping(:v) * histogram(bins=0:1:10) * config(width=660, height=162),
        "time" => data((; t=collect(Dates.Date(2025, 1, 1):Dates.Month(1):Dates.Date(2025, 9, 1)), v=collect(1.0:9))) *
            mapping(:t, :v) * visual(Lines) * config(width=660, height=162)])
    node = Sys.which("node")
    has_cli = haskey(ENV, "AOV_VL_CONVERT") || !isnothing(Sys.which("vl-convert"))
    if isnothing(node) || !has_cli
        @test_skip "node or vl-convert is not installed"
    else
        mktempdir() do dir
            standalone = AlgebraOfVega._vendor_asset("aov-runtime.js").patches["_tickRulePatch"]
            fixtures = map(figures) do (name, f)
                vl = lower(f)
                bare = AlgebraOfVega._without_tick_caps(vl)
                input, output = joinpath(dir, "$name.vl.json"), joinpath(dir, "$name.vg.json")
                write(input, AlgebraOfVega._vl_json(bare))
                run(`$(AlgebraOfVega._vsave_command(joinpath(dir, "$name.svg")).compile) --input $input --output $output`)
                vg = JSON.parse(read(output, String))
                @test occursin(standalone, AlgebraOfVega._standalone_embed_opts(bare))
                (; name, vl, bare, vg, julia=AlgebraOfVega._tick_rule_patch!(deepcopy(vg)), standalone)
            end
            write(joinpath(dir, "fixtures.json"), JSON.json(fixtures))
            script, vendor = joinpath(@__DIR__, "tick_rule_static.js"), joinpath(@__DIR__, "..", "vendor")
            results = Dict(r["name"] => r for r in JSON.parse(read(`$node $script $vendor $(joinpath(dir, "fixtures.json"))`, String)))
            for (name, _) in figures
                @testset "$name" begin
                    r = results[name]
                    @test r["julia_equal"]
                    @test r["standalone_equal"]
                    @test r["caps_equal"]
                end
            end
            ruled(name) = results[name]["ruled"]
            ticks(name, scale) = results[name]["ticks"][scale]
            # The pictures' ticks, drawn from the bare page's spec and patch.
            for (name, (_, ys, xs)) in cases
                @testset "$name ticks" begin
                    @test near(only(ticks(name, "y")), ys)
                    @test near(only(ticks(name, "x")), xs)
                end
            end
            # 1,200 px of 0–100 across, 400 px up: not the fallback's 7 and 5.
            @test ruled("capped") == 4
            @test near(only(ticks("capped", "x")), 0:10:100) && near(only(ticks("capped", "y")), 0:10:100)
            # Each panel and each facet cell by its own length and domain.
            @test ruled("stack") == 8
            @test near(only(ticks("stack", "concat_0_y")), 0:20:100) && near(only(ticks("stack", "concat_1_y")), 0:50:100)
            @test ruled("cells") >= 4
            @test sort(map(length, ticks("cells", "child_y"))) == [3, 3]
            @test any(t -> near(t, [0, 0.5, 1]), ticks("cells", "child_y")) && any(t -> near(t, [0, 50, 100]), ticks("cells", "child_y"))
            # An authored count, a log axis's listed values and a binned axis keep theirs.
            @test ruled("authored") == 2 && near(only(ticks("authored", "x")), 0:10:100)
            @test ruled("log") == 2 && ruled("hist") == 2
            # A time axis keeps the count it had: 7 across, or one per 40 px where fewer fit.
            earlier = Dict("signal" => AlgebraOfVega._tick_cap_expr("x", true))
            @test ruled("time") == 2 && results["time"]["counts"]["x"] == [earlier, earlier]
            @test earlier["signal"] == "min(7, ceil(abs(span(range(\"x\"))) / 40))"
            @test length(only(ticks("time", "x"))) <= 9

            # The file: the prior chart's y axis reads 0.0, 0.1, 0.2, not 0.05.
            texts(svg) = [m[1] for m in eachmatch(r"<text[^>]*>([^<]*)</text>", svg)]
            prior = texts(read(vsave(first(cases[2].second), joinpath(dir, "prior.svg")), String))
            @test any(t -> tryparse(Float64, t) == 0.1, prior) && any(t -> tryparse(Float64, t) == 0.2, prior)
            @test !any(t -> tryparse(Float64, t) == 0.05, prior)
        end
    end
end

# The runtime, in a page: the pictures' ticks at their sizes; the originals'
# rule on every number axis at several sizes; a count that follows a resize and
# new rows; and the axes it leaves alone (test/tick_rule.js).
@testitem "axes space their ticks like the hand-made pictures in the browser" setup=[AoVChrome, AoVTickRuleCases, AoVFitWidthBrowser] tags=[:defaults, :browser] begin
    import Dates
    sized(name, w, h) = ("tr-" * name, vdraw(data((; x=collect(0.0:1:100), y=collect(0.0:1:100) .^ 2 ./ 100)) *
        mapping(:x, :y) * visual(Lines) * config(width=w, height=h); id="tr-" * name))
    waves(scale) = (; x=collect(0.0:1:100), y=scale .* sin.(collect(0.0:1:100) ./ 15) .^ 2)
    swap = data(waves(1.0)) * mapping(:x, :y) * visual(Lines) * config(width=660, height=162)
    after = data(waves(250.0)) * mapping(:x, :y) * visual(Lines) * config(width=660, height=162)
    when = (; t=collect(Dates.Date(2025, 1, 1):Dates.Month(1):Dates.Date(2025, 9, 1)), v=collect(1.0:9))
    plots = vcat([("tr-" * name, vdraw(first(c); id="tr-" * name)) for (name, c) in cases],
        [sized(n, w, h) for (n, w, h) in (("small", 300, 122), ("mid", 660, 162), ("large", 1000, 400))],
        [("tr-swap", vdraw(swap; id="tr-swap")),
         ("tr-fit", vdraw(data(waves(1.0)) * mapping(:x, :y) * visual(Lines) * config(height=162); id="tr-fit")),
         ("tr-authored", vdraw(swap * config(encoding=(; x=(; axis=(; tickCount=12)))); id="tr-authored")),
         ("tr-time", vdraw(data(when) * mapping(:t, :v) * visual(Lines) * config(width=660, height=162); id="tr-time")),
         ("tr-bars", vdraw(data((; k=["a", "b", "c"], n=[3.0, 7, 5])) * mapping(:k, :n) * visual(BarPlot) *
             config(width=300, height=162); id="tr-bars"))])
    update = AlgebraOfVega._vl_json(AlgebraOfVega._wire_spec(AlgebraOfVega._embed_spec(after)))
    cases_js = JSON.json(Dict("tr-" * name => (; y=c[2], x=c[3]) for (name, c) in cases))
    body = "<style>body{margin:0}</style>" *
        join("<div id='wrap-$id' style='width:$(id == "tr-fit" ? 300 : 1150)px'>" * html(n) * "</div>" for (id, n) in plots) *
        "<script>window.AOV_TICK_CASES=" * cases_js * "; window.AOV_TICK_UPDATE=" * replace(update, "</" => "<\\/") * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "tick_rule.js"), "aov-tick-rule-results"; min_checks=60)
end
