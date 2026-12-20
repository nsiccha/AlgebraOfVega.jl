using TestItemRunner

# The y range and the x axis line of the hand-made explainer pictures (snag
# `caesium-y-range-0d1df633`, decision `06b36cb`; `extent` and the axis line in
# BayesianRegressionReports explainers/page/plot.js). Before, Vega rounded each
# y range out to round numbers (`nice`) and the tick rule (test/tick_rule.jl)
# then picked its step on that wider range, so 4 of Portfolio's 13 caesium
# charts drew other ticks than their pictures: −0.10, −0.05, …, 0.10 on
# `cs-lab-year`, where the picture draws −0.10 and 0.00; and the x axis line
# stood at the bottom of the plot (−0.10), where the pictures draw it at 0. Now
# a y range is the rows' extent (with zero where the scale includes it) plus 5%
# of its span at each end that is not at zero, not rounded out, and the x axis
# line stands at 0 where the range holds zero above its bottom edge. The
# runtime patches the compiled Vega (`_singularDomainPatch` with its air,
# `_zeroLinePatch`, vendor/aov-runtime.js); a `vsave` file and a bare page run
# the Julia port and the same JavaScript functions, respectively.

# The four reported charts as Portfolio draws them (`CS_PICTURE_PLOT`: 162 px
# high, x not rounded out, y from zero), with data of the reported extents, and
# the cases around them: (figure, the rows' y extent with zero where the scale
# includes it, the y air, the y ticks drawn, where the x axis line stands).
@testsnippet AoVYRangeCases begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    curve(lo, hi) = (; x=collect(0.0:39), g=repeat(["a", "b"], 20),
        y=[i == 3 ? lo : i == 17 ? hi : lo + (hi - lo) * (0.5 + 0.45 * sin(i / 3)) for i in 0:39])
    picture(lo, hi; height=162, y=(; zero=true), axis=(;), m=mapping(:x, :y)) = data(curve(lo, hi)) * m * visual(Lines) *
        config(width=660, height=height, scales=scales(X=(; nice=false), Y=y), axis=axis)
    bars = data((; k=["a", "b", "c"], n=[3.0, 37, 12])) * mapping(:k, :n) * visual(BarPlot) * config(width=300, height=300)
    five = (0.05, 0.05)
    cases = [
        "lab-year" => (picture(-0.0947, 0.0887), (-0.0947, 0.0887), five, [-0.1, 0.0], :zero),
        "year" => (picture(-0.068, 0.083), (-0.068, 0.083), five, [-0.05, 0.0, 0.05], :zero),
        "slope" => (picture(-0.0176, 0.0267), (-0.0176, 0.0267), five, [0.0, 0.02], :zero),
        "series" => (picture(-0.042, 0.040), (-0.042, 0.040), five, [-0.04, -0.02, 0.0, 0.02, 0.04], :zero),
        # An end at zero stays there: bars and densities stand on the frame.
        "density" => (picture(0, 1.15), (0, 1.15), five, [0.0, 0.5, 1.0], :bottom),
        "bars" => (bars, (0, 37), five, [0.0, 10, 20, 30], :bottom),
        "basis" => (picture(-0.00085, 0), (-0.00085, 0), five, [-0.0005, 0.0], :zero),
        "positive" => (picture(2.3, 7.9; height=300, y=(; zero=false)), (2.3, 7.9), five, collect(3.0:8), :bottom),
        # The figure's own air, and an axis it keeps at the bottom.
        "exact" => (picture(-0.0947, 0.0887; axis=(; yautolimitmargin=(0, 0))), (-0.0947, 0.0887), (0, 0), [-0.05, 0.0, 0.05], :zero),
        "uneven" => (picture(-0.0947, 0.0887; axis=(; yautolimitmargin=(0.2, 0))), (-0.0947, 0.0887), (0.2, 0), [-0.1, 0.0], :zero),
        "kept-bottom" => (picture(-0.0947, 0.0887; axis=(; xaxisposition=:bottom)), (-0.0947, 0.0887), five, [-0.1, 0.0], :bottom),
    ]
    # An authored `nice` keeps Vega's rounded range: −0.1 to 0.1.
    authored = picture(-0.0947, 0.0887; y=(; zero=true, nice=true))
    # The same extent in a hand-written spec with a Dict{String,Bool} scale.
    unit = Dict{String,Any}("mark" => "point", "height" => 162,
        "encoding" => Dict("y" => Dict{String,Any}("field" => "v", "type" => "quantitative",
            "scale" => Dict("nice" => true))))
    points = Dict("values" => [Dict("v" => v, "group" => "A") for v in (-0.0947, 0.0887)])
    typed = merge(unit, Dict("data" => points))
    facet = Dict("column" => Dict("field" => "group", "type" => "nominal"))
    nested = Dict("data" => points, "hconcat" => [Dict("facet" => facet, "spec" => unit)])
    # Each row of a facet draws its own line at zero.
    facet_rows = picture(-0.09, 0.08; height=100, m=mapping(:x, :y; row=:g))
    # The rule's range of `extent` (lo, hi) with `air`.
    ruled((lo, hi), (a, b)) = (lo == 0 ? 0.0 : lo - a * (hi - lo), hi == 0 ? 0.0 : hi + b * (hi - lo))
    near(a, b) = length(a) == length(b) && all(isapprox.(a, b; atol=1e-9 * max(1, maximum(abs, b))))
end

@testitem "the lowering records the y air and an x axis line kept at the bottom" setup=[AoVYRangeCases] tags=[:defaults] begin
    using Test
    plot = data(curve(-1, 1)) * mapping(:x, :y) * visual(Lines)
    lower(c) = to_vegalite(plot * config(axis=c))
    # Makie's keys, recorded for the runtime and the files, without a warning
    # that they are not lowered.
    @test (@test_logs lower((; yautolimitmargin=(0, 0.1))))["_aov"]["yAir"] == [0.0, 0.1]
    @test (@test_logs lower((; xaxisposition=:bottom)))["_aov"]["zeroLine"] === false
    @test !haskey(get(lower((; xaxisposition=:bottom)), "_aov", Dict()), "yAir")
    # A figure without them carries no `_aov` for them: its presence alone
    # makes the runtime size a single view itself.
    @test !haskey(to_vegalite(plot), "_aov")
    # Values Makie would not take are refused, saying what is taken.
    for bad in ((-0.1, 0), (0.1,), (NaN, 0), (true, 0), "0.05", 0.05)
        @test_throws ArgumentError lower((; yautolimitmargin=bad))
    end
    @test_throws ArgumentError lower((; xaxisposition=:zero))
    @test_throws ArgumentError lower((; xaxisposition="bottom"))
    # `:top` is Makie's only: the Vega path says so, and keeps its line.
    top = @test_logs (:warn, r"xaxisposition=:top") lower((; xaxisposition=:top))
    @test !haskey(top, "_aov")

    # An authored y `nice` is marked as 10 in a copy, so the compiled scale
    # keeps it; Vega-Lite's default is not marked, nor an x `nice`.
    vl = to_vegalite(authored)
    kept = AlgebraOfVega._with_kept_nice(vl)
    @test kept["encoding"]["y"]["scale"]["nice"] == 10 && vl["encoding"]["y"]["scale"]["nice"] === true
    @test kept["encoding"]["x"]["scale"]["nice"] === false
    plain = to_vegalite(plot)
    @test AlgebraOfVega._with_kept_nice(plain) === plain
    layered = to_vegalite(authored + data((; r=[0.0])) * mapping(:r) * visual(HLines))
    @test occursin("\"nice\":10", AlgebraOfVega._vl_json(AlgebraOfVega._with_kept_nice(layered)))
    @test !occursin("\"nice\":10", AlgebraOfVega._vl_json(layered))

    # The bare page gives the patch the figure's air and draws the line,
    # unless the figure keeps it at the bottom; a raw Vega spec and a framed
    # plot keep Vega's range.
    opts(c) = AlgebraOfVega._standalone_embed_opts(lower(c))
    js = AlgebraOfVega._vendor_asset("aov-runtime.js").patches
    widen, ticks, line = js["_singularDomainPatch"], js["_tickRulePatch"], js["_zeroLinePatch"]
    # The outer call runs last. Match the actual composition including default air.
    @test occursin("($line)(($ticks)((function (vg) { return ($widen)(vg, [0.05,0.05]); })(vg)))", opts((;)))
    runtime = AlgebraOfVega._vendor_asset("aov-runtime.js").text
    calls = ["self._singularDomainPatch(", "self._tickRulePatch(", "self._zeroLinePatch("]
    @test issorted([first(only(findall(call, runtime))) for call in calls])
    @test occursin("(vg, [0.2,0.0])", opts((; yautolimitmargin=(0.2, 0))))
    @test !occursin(line, opts((; xaxisposition=:bottom)))
    @test AlgebraOfVega._y_air(Dict("\$schema" => "https://vega.github.io/schema/vega/v6.json")) === nothing
    @test AlgebraOfVega._y_air(Dict("_aov" => Dict("frame" => Dict("field" => "t")))) === nothing
    @test occursin("\"nice\":10", to_html(authored; id="yr-bare"))
    @test occursin("\"nice\":10", to_html(typed; id="yr-typed"))
    @test occursin("\"nice\":10", to_html(nested; id="yr-nested"))
    @test typed["encoding"]["y"]["scale"]["nice"] === true
end

@testitem "marking a y scale preserves typed parents and shared inputs" tags=[:regression] begin
    using AlgebraOfVega
    # Every enclosing Dict and the layer vector infer their value types.
    function layer(scale)
        channel = Dict("scale" => scale)
        Dict("encoding" => Dict("x" => channel, "y" => channel))
    end
    layers = [layer(Dict("nice" => true, "zero" => false)),
              layer(Dict("nice" => false)), layer(Dict("zero" => false))]
    spec = Dict("spec" => Dict("layer" => layers))
    original = deepcopy(spec)
    kept = AlgebraOfVega._with_kept_nice(spec)["spec"]["layer"]
    enc = first(kept)["encoding"]
    @test enc["y"]["scale"]["nice"] === 10
    @test enc["y"]["scale"]["zero"] === false
    @test enc["x"] === first(layers)["encoding"]["x"]
    @test kept[2] === layers[2] && kept[3] === layers[3]
    @test spec == original
end

# Compare the Julia port and the standalone functions in isolation with the
# runtime, then check the bare page's actual ranges, ticks and lines.
@testitem "vsave and a bare page draw the pictures' y range and axis line as the runtime does" setup=[AoVYRangeCases] tags=[:defaults, :static, :vsave] begin
    using JSON
    lower(f) = AlgebraOfVega._with_rows_inline(() -> to_vegalite(f; interactive=false))
    figures = vcat([name => first(c) for (name, c) in cases],
        ["authored" => authored, "typed" => typed, "rows" => facet_rows])
    node = Sys.which("node")
    has_cli = haskey(ENV, "AOV_VL_CONVERT") || !isnothing(Sys.which("vl-convert"))
    if isnothing(node) || !has_cli
        @test_skip "node or vl-convert is not installed"
    else
        mktempdir() do dir
            fixtures = map(figures) do (name, f)
                vl = lower(f)
                bare = AlgebraOfVega._with_kept_nice(AlgebraOfVega._without_tick_caps(vl))
                input, output = joinpath(dir, "$name.vl.json"), joinpath(dir, "$name.vg.json")
                write(input, AlgebraOfVega._vl_json(bare))
                run(`$(AlgebraOfVega._vsave_command(joinpath(dir, "$name.svg")).compile) --input $input --output $output`)
                vg = JSON.parse(read(output, String))
                julia = AlgebraOfVega._tick_rule_patch!(AlgebraOfVega._singular_domain_patch!(deepcopy(vg), AlgebraOfVega._y_air(vl)))
                AlgebraOfVega._zero_line_on(vl) && AlgebraOfVega._zero_line_patch!(julia)
                (; name, vl=AlgebraOfVega._without_tick_caps(vl), bare, vg, julia, opts=AlgebraOfVega._standalone_embed_opts(bare))
            end
            write(joinpath(dir, "fixtures.json"), JSON.json(fixtures))
            script, vendor = joinpath(@__DIR__, "y_range_static.js"), joinpath(@__DIR__, "..", "vendor")
            results = Dict(r["name"] => r for r in JSON.parse(read(`$node $script $vendor $(joinpath(dir, "fixtures.json"))`, String)))
            for (name, _) in figures
                @testset "$name lockstep" begin
                    r = results[name]
                    @test r["julia_equal"]
                    @test r["standalone_equal"]
                    @test r["nice_equal"]
                end
            end
            # The bare page's ranges, ticks and x axis lines.
            for (name, (_, extent, air, ticks, line)) in cases
                @testset "$name" begin
                    r = results[name]
                    @test near(r["domain"], collect(ruled(extent, air)))
                    @test near(r["ticks"], ticks)
                    # One x axis line shows: at y = 0, or at the bottom.
                    @test length(r["lines"]) == 1
                    @test only(r["lines"]) ≈ (line === :zero ? r["y0"] : r["height"]) + 0.5 atol=0.01
                end
            end
            @test near(results["authored"]["domain"], [-0.1, 0.1])
            @test near(results["authored"]["ticks"], [-0.1, -0.05, 0.0, 0.05, 0.1])
            @test near(results["typed"]["domain"], results["authored"]["domain"])
            # A line in each row at its zero, none under the last.
            r = results["rows"]
            @test length(r["lines"]) == 2 && length(r["cells"]) == 2
            @test all(((c, l),) -> l ≈ c + r["y0"] + 0.5, zip(sort(r["cells"]), sort(r["lines"])))
            @test near(r["domain"], collect(ruled((-0.09, 0.08), five)))

            # The file: `cs-lab-year`'s y axis reads −0.1 and 0.0, not ±0.05
            # or 0.1, and its x axis line stands at 0, not at the bottom.
            svg = read(vsave(first(cases[1].second), joinpath(dir, "lab-year.svg")), String)
            function numeric_labels(svg)
                texts = [m[1] for m in eachmatch(r"<text[^>]*>([^<]*)</text>", svg)]
                filter(!isnothing, [tryparse(Float64, replace(t, "−" => "-")) for t in texts])
            end
            values = numeric_labels(svg)
            @test -0.1 in values && 0.0 in values && !(0.05 in values) && !(0.1 in values)
            # Vega's SVG draws each x axis line across the plot (`x2="660"`)
            # inside its axis group at the bottom: the axis's own line there
            # is transparent, and its copy's is moved up to y = 0.
            lines = [(parse(Float64, m[1]), m[2]) for m in eachmatch(
                r"role-axis-domain\"[^>]*><line transform=\"translate\(0,([-0-9.e]+)\)\" x2=\"660\" y2=\"0\"[^>]*opacity=\"([01])\"", svg)]
            lo, hi = ruled(cases[1].second[2], five)
            @test any(((y, o),) -> y == 0 && o == "0", lines)
            @test count(((y, o),) -> o == "1", lines) == 1
            @test only(y for (y, o) in lines if o == "1") ≈ 162 * hi / (hi - lo) - 162 atol=0.01
            # The hand-written figure has only y ticks. Compare the rendered labels.
            typed_svg = read(vsave(typed, joinpath(dir, "typed.svg")), String)
            @test near(sort(numeric_labels(typed_svg)), results["typed"]["ticks"])
            nested_svg = read(vsave(nested, joinpath(dir, "nested.svg")), String)
            @test near(sort(numeric_labels(nested_svg)), results["typed"]["ticks"])
            @test typed["encoding"]["y"]["scale"]["nice"] === true
            for ext in ("png", "pdf")
                @test isfile(vsave(first(cases[1].second), joinpath(dir, "lab-year.$ext")))
            end
        end
    end
end

# The runtime in a page (test/y_range.js): the pictures' ranges, ticks and
# lines; a line that follows a new height and new rows; a facet's rows; and the
# figures that keep Vega's range or the bottom line.
@testitem "y axes take the pictures' range and x axis line in the browser" setup=[AoVChrome, AoVYRangeCases, AoVFitWidthBrowser] tags=[:defaults, :browser] begin
    # New rows of the same figure, all above zero.
    after = picture(2.3, 7.9)
    update = AlgebraOfVega._vl_json(AlgebraOfVega._wire_spec(AlgebraOfVega._embed_spec(after)))
    plots = vcat([("yr-" * name, vdraw(first(c); id="yr-" * name)) for (name, c) in cases],
        [("yr-authored", vdraw(authored; id="yr-authored")), ("yr-rows", vdraw(facet_rows; id="yr-rows")),
         ("yr-typed", vdraw(typed; id="yr-typed")),
         ("yr-swap", vdraw(picture(-0.0947, 0.0887); id="yr-swap"))])
    expect = Dict("yr-" * name => (; domain=collect(ruled(c[2], c[3])), ticks=c[4], line=string(c[5]))
        for (name, c) in cases)
    body = "<style>body{margin:0}</style>" *
        join("<div id='wrap-$id' style='width:1150px'>" * html(n) * "</div>" for (id, n) in plots) *
        "<script>window.AOV_Y_CASES=" * JSON.json(expect) *
        "; window.AOV_Y_ROWS=" * JSON.json(collect(ruled((-0.09, 0.08), five))) *
        "; window.AOV_Y_AFTER=" * JSON.json(collect(ruled((0, 7.9), five))) *
        "; window.AOV_Y_UPDATE=" * replace(update, "</" => "<\\/") * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "y_range.js"), "aov-y-range-results"; min_checks=60)
end
