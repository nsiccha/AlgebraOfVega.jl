using TestItemRunner

# A continuous scale whose rows all hold one value is widened as `sdraw` widens
# it (`_singularDomainPatch`, vendor/aov-runtime.js). Vega kept the domain
# [v, v]: a choropleth of 21-day counts that were all 0 filled every region in
# the middle colour of `yelloworangered` (it read as "many cases") with the
# legend label `0.000000`, and a ribbon figure with no bands but an `HLines` at
# 1 had one y tick, `1.000000` (snag `single-value-dom-27693810`). A colour now
# takes AlgebraOfGraphics' `nonsingular_limits` ([0, v], or [0, 1] at 0), a
# position Makie's centred limits ([v - |v|, v + |v|], or [-1, 1] at 0).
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
end

@testitem "a single-value domain draws like any other value in the browser" setup=[AoVSingularDomainFixtures] tags=[:regression, :browser, :geoshape] begin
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
                    config(width=300, height=160); id="single-point")]
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "singular_domain.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1400
                --virtual-time-budget=30000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                stderr=joinpath(dir, "chrome.log")), String)
            result = match(r"<pre id=\"aov-singular-domain-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 29
                @test isempty(report["failures"])
                @info "single-value domain browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
