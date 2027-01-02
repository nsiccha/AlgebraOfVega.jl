using TestItemRunner

# A continuous scale whose rows all hold one value is widened as `sdraw` widens
# it (`_singularDomainPatch`, vendor/aov-runtime.js). Vega kept the domain
# [v, v]: a choropleth of 21-day counts that were all 0 filled every region in
# the middle colour of `yelloworangered` (it read as "many cases") with the
# legend label `0.000000`, and a ribbon figure with no bands but an `HLines` at
# 1 had one y tick, `1.000000` (snag `single-value-dom-27693810`). A colour now
# takes AlgebraOfGraphics' `nonsingular_limits` ([0, v], or [0, 1] at 0), a
# position Makie's centred limits ([v - |v|, v + |v|], or [-1, 1] at 0).
# Values that differ only by rounding count as one: -100.00000000000001 and
# -99.99999999999999 labelled the y axis in steps of 1e-14 (snag
# `y-axis-labels-wh-f402fb15`).
@testsnippet AoVSingularDomainFixtures begin
    using AlgebraOfVega

    # Clockwise rings (d3's exterior winding), side by side at 54–55°N.
    zone(x0) = Dict{String,Any}("type" => "Polygon", "coordinates" =>
        [[[x0, 54.0], [x0, 55.0], [x0 + 1, 55.0], [x0 + 1, 54.0], [x0, 54.0]]])
    zones = ["z1", "z2", "z3", "z4"]
    geojson = Dict{String,Any}("type" => "FeatureCollection", "features" => [
        Dict{String,Any}("type" => "Feature", "properties" => Dict{String,Any}("zone" => z),
            "geometry" => zone(9.0 + i)) for (i, z) in enumerate(zones)])
    counts(v) = (; zone=zones, cases=Float64.(v))
    choropleth(tbl; name=nothing, sc=scales(Color=(; colormap=:yelloworangered))) =
        (isnothing(name) ? data(tbl) : data(tbl; name)) * mapping(:zone; color=:cases => "Cases (21 days)") * geoshape(geojson) *
        config(width=300, height=80, scales=sc)
    # A change from baseline of -100% computed in two ways.
    noisy = [-100.00000000000001, -99.99999999999999]
    line(x, y; name=nothing) = (isnothing(name) ? data((; x, y)) : data((; x, y); name)) * mapping(:x, :y) * visual(Lines) *
        config(width=300, height=200, scales=scales(Y=(; zero=false)))
end

@testitem "a single-value domain draws like any other value in the browser" setup=[AoVChrome, AoVSingularDomainFixtures] tags=[:regression, :browser, :geoshape] begin
    using HTMX, JSON
    html(x) = sprint(show, MIME"text/html"(), x)

    mid = scales(Color=(; colormap=:redblue, mid=1.0))
    # The Rt figure with no bands yet: only its reference rule at 1 has a y.
    rt = data((; t=Float64[], m=Float64[], lo=Float64[], hi=Float64[])) * mapping(:t => "Day", :m => "Rt") *
        lineribbon(bands=[:lo => :hi]) + data((; r=[1.0])) * mapping(:r) * visual(HLines)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-singular-domain-") do dir
            page = [vdraw(choropleth((; zone=String[], cases=Float64[]); name="fill"); id="single-map"),
                vdraw(choropleth(counts([0, 0, 5, 5])); id="multi-map"),
                vdraw(choropleth(counts([1, 1, 1, 1]); sc=mid); id="single-mid"),
                vdraw(choropleth(counts([0, 1, 2, 2]); sc=mid); id="mid-ref"),
                vdraw(rt * config(width=300, height=160); id="single-ribbon"),
                vdraw(data((; x=[3.0], y=[0.0])) * mapping(:x, :y) * visual(Scatter) *
                    config(width=300, height=160); id="single-point"),
                vdraw(line([1.0, 2.0], noisy; name="change"); id="noisy-line")]
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "singular_domain.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1400
                --virtual-time-budget=30000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-singular-domain-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 32
                @test isempty(report["failures"])
                @info "single-value domain browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end

# A `vsave` file and a bare `to_html(spec)` page load no runtime. The file
# uses the Julia patch and the bare page embeds the runtime function. Before
# (todo `0ks5qvf`), both drew Vega's [v, v]: an all-zero choropleth in the
# scheme's middle colour labelled `0.000000`, a lone rule at 1 mid-axis.
@testitem "vsave and a bare page widen a single-value domain as the runtime does" setup=[AoVSingularDomainFixtures] tags=[:regression, :static, :vsave, :geoshape] begin
    using JSON
    mid = scales(Color=(; colormap=:redblue, mid=1.0))
    rt = data((; t=Float64[], m=Float64[], lo=Float64[], hi=Float64[])) * mapping(:t => "Day", :m => "Rt") *
        lineribbon(bands=[:lo => :hi]) + data((; r=[1.0])) * mapping(:r) * visual(HLines)
    point(x, y) = data((; x=[x], y=[y])) * mapping(:x, :y) * visual(Scatter)
    figures = ["zero-map" => choropleth(counts([0, 0, 0, 0])), "multi-map" => choropleth(counts([0, 0, 5, 5])),
        "single-mid" => choropleth(counts([1, 1, 1, 1]); sc=mid), "single-ribbon" => rt,
        "single-point" => point(3.0, 0.0), "noisy-line" => line([1.0, 2.0], noisy),
        "noisy-map" => choropleth(counts([5, 5, 4.999999999999999, 5.000000000000001])),
        "noisy-mid" => choropleth(counts([1, 1, 0.9999999999999998, 1.0000000000000002]); sc=mid),
        # Unix milliseconds, 1 ms apart: a small span, but a real one.
        "milliseconds" => line([1.7e12, 1.7e12 + 1], [1.0, 2.0]), "two-points" => data((; x=[1.0, 2.0], y=[1.0, 3.0])) * mapping(:x, :y) * visual(Scatter)]
    lower(f) = AlgebraOfVega._with_rows_inline(() -> to_vegalite(f; interactive=false))

    # Each figure's bare page carries the patch; a figure without a quantitative
    # position or paint does not.
    @test all(f -> occursin("_aov_natural", AlgebraOfVega._standalone_embed_opts(lower(last(f)))), figures)
    nominal = Dict{String,Any}("mark" => "point", "encoding" => Dict{String,Any}(
        "x" => Dict{String,Any}("field" => "k", "type" => "nominal")))
    @test !AlgebraOfVega._may_draw_singular_domain(nominal)

    node = Sys.which("node")
    has_cli = haskey(ENV, "AOV_VL_CONVERT") || !isnothing(Sys.which("vl-convert"))
    if isnothing(node) || !has_cli
        @test_skip "node or vl-convert is not installed"
    else
        mktempdir() do dir
            fixtures = map(figures) do (name, f)
                vl = lower(f)
                input, output = joinpath(dir, "$name.vl.json"), joinpath(dir, "$name.vg.json")
                write(input, AlgebraOfVega._vl_json(vl))
                run(`$(AlgebraOfVega._vsave_command(joinpath(dir, "$name.svg")).compile) --input $input --output $output`)
                vg = JSON.parse(read(output, String))
                # With the y air, and the tick rule and x axis line the bare
                # page and `vsave` run after it (src/y_range.jl).
                julia = AlgebraOfVega._tick_rule_patch!(AlgebraOfVega._singular_domain_patch!(deepcopy(vg), AlgebraOfVega._y_air(vl)))
                AlgebraOfVega._zero_line_on(vl) && AlgebraOfVega._zero_line_patch!(julia)
                (; name, vl, vg, julia, opts=AlgebraOfVega._standalone_embed_opts(vl))
            end
            write(joinpath(dir, "fixtures.json"), JSON.json(fixtures))
            script, vendor = joinpath(@__DIR__, "singular_domain_static.js"), joinpath(@__DIR__, "..", "vendor")
            results = Dict(r["name"] => r for r in JSON.parse(read(`$node $script $vendor $(joinpath(dir, "fixtures.json"))`, String)))
            for (name, _) in figures
                @testset "$name" begin
                    r = results[name]
                    @test r["widened"]
                    @test r["julia_equal"]
                    @test r["standalone_equal"]
                end
            end
            # The bare page draws the widened domains (and keeps a domain with two values).
            d(name, s) = results[name]["domains"][s]
            @test d("zero-map", "color") == [0, 1]
            @test d("multi-map", "color") == [0, 5]
            @test d("single-mid", "color") == [0, 1, 2]  # Vega adds the `mid`
            @test d("single-ribbon", "y") == [0, 2]
            @test d("single-point", "x") == [0, 6] && d("single-point", "y") == [-1, 1]
            @test d("two-points", "x")[1] <= 1 && d("two-points", "x")[2] >= 2
            # Values that differ only by rounding, each inside the widened domain.
            @test d("noisy-line", "y") ≈ [-200, 0] && d("noisy-line", "y")[1] <= -200
            @test d("noisy-map", "color") ≈ [0, 5] && d("noisy-map", "color")[2] >= 5.000000000000001
            @test d("noisy-mid", "color") ≈ [0, 1, 2]
            @test d("milliseconds", "x")[2] - d("milliseconds", "x")[1] <= 2

            # The files: an all-zero map fills every region with the colour of 0,
            # which is where a map with other values puts its zeros, and its
            # legend reads 0 to 1 without six decimals; the lone rule at 1 has a
            # 0–2 axis; a two-value figure draws the file it drew before.
            fills(svg) = [m[1] for m in eachmatch(r"aria-roledescription=\"geoshape\"[^>]*fill=\"([^\"]+)\"", svg)]
            texts(svg) = [m[1] for m in eachmatch(r"<text[^>]*>([^<]*)</text>", svg)]
            zero = read(vsave(choropleth(counts([0, 0, 0, 0])), joinpath(dir, "zero.svg")), String)
            multi = read(vsave(choropleth(counts([0, 0, 5, 5])), joinpath(dir, "multi.svg")), String)
            @test length(fills(zero)) == 4 && length(unique(fills(zero))) == 1
            @test only(unique(fills(zero))) == first(fills(multi))
            label(ts, v) = any(t -> tryparse(Float64, t) == v, ts)
            @test label(texts(zero), 0.0) && label(texts(zero), 1.0) && !any(t -> occursin("0.000000", t), texts(zero))
            ribbon = texts(read(vsave(rt * config(width=300, height=160), joinpath(dir, "ribbon.svg")), String))
            @test label(ribbon, 0.0) && label(ribbon, 2.0)
            @test !any(t -> occursin("1.000000", t), ribbon)
            change = texts(read(vsave(line([1.0, 2.0], noisy), joinpath(dir, "noisy.svg")), String))
            @test all(t -> t in change, ("−200", "−150", "−100", "−50", "0"))
            for ext in ("png", "pdf")
                @test isfile(vsave(choropleth(counts([0, 0, 0, 0])), joinpath(dir, "zero.$ext")))
            end
        end
    end
end
