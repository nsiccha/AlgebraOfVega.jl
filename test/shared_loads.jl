# One load per data address and page (snag `geoshape-url-par-afecfe2d`).
# OutbreakNow drew three choropleths of three layers each, all naming one
# 1.5 MB boundary file by address; the page fetched it 7 times on opening and
# parsed and rewound each copy, with the HTTP cache on or not. The runtime now
# shares the first load among every layer, figure and re-embed naming the
# address, and hands each view its own copy of the parsed objects.

@testitem "data addresses in the browser: one load per page, each view its own tuples" setup=[AoVBrowserServer] tags=[:regression, :browser, :geoshape, :by_url] begin
    using AlgebraOfVega, HTMXObjects, JSON
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)

    ags = ["01001", "01002", "01003"]
    # Clockwise rings (d3's winding), three districts side by side near Kiel.
    district(x0) = Dict{String,Any}("type" => "Polygon", "coordinates" =>
        [[[x0, 54.0], [x0, 55.0], [x0 + 1, 55.0], [x0 + 1, 54.0], [x0, 54.0]]])
    geo = Dict{String,Any}("type" => "FeatureCollection", "features" => [
        Dict{String,Any}("type" => "Feature", "properties" => Dict{String,Any}("AGS" => a),
            "geometry" => district(9.0 + i)) for (i, a) in enumerate(ags)])
    rows = (; AGS=ags, effect=[-0.4, 0.1, 0.7])
    sites = (; name=["A", "B", "C", "D"], lon=[10.5, 11.2, 11.8, 12.6], lat=[54.5, 54.2, 54.9, 54.4])
    sized(height=120) = config(width=300, height=height)

    # OutbreakNow's map: a context layer, the coloured regions and the
    # selection's outline, each naming the same address.
    three_layers(url) = data((; ckey=ags)) * mapping(:ckey) * geoshape(url; key=:ckey => :AGS) *
            visual(; fill=nothing, stroke="#333333") +
        data(rows) * mapping(:AGS; color=:effect) * geoshape(url) +
        data((; skey=["01002"])) * mapping(:skey) * geoshape(url; key=:skey => :AGS) *
            visual(; fill=nothing, stroke="#000000", strokeWidth=3)
    region_map(url) = data(rows) * mapping(:AGS; color=:effect) * geoshape(url)
    # Two figures computing a different field of one fetched table's rows.
    with_flag(v) = region_map("districts.geojson") + data(by_url(sites, "rows.json")) * mapping(:lon, :lat) *
        visual(Scatter) * config(transform=[Dict("calculate" => string(v), "as" => "flag")])

    figures = ["load-a" => three_layers("districts.geojson") * sized(),
        "load-b" => three_layers("districts.geojson") * sized(),
        "load-c1" => with_flag(1) * sized(), "load-c2" => with_flag(2) * sized(),
        "load-saved1" => region_map("saved.geojson") * sized(), "load-saved2" => region_map("saved.geojson") * sized(),
        "load-missing" => region_map("missing.geojson") * sized()]
    fixture = (; plots=first.(figures), taller=(;
        a=to_vegalite(three_layers("districts.geojson") * sized(160)),
        missing=to_vegalite(region_map("missing.geojson") * sized(160))))

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-shared-loads-") do dir
            open(io -> JSON.print(io, geo), joinpath(dir, "districts.geojson"), "w")
            write(joinpath(dir, "rows.json"), rows_json(sites))
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "shared_loads.js"), String)
            # A saved card's geometry, answered from the page (`AoV._preload`).
            preload = "<script>AoV._preload(" * replace(JSON.json(Dict("saved.geojson" => JSON.json(geo))),
                "</" => "<\\/") * ");</script>"
            # The second map is hidden, as OutbreakNow hides the maps it does not show.
            body = join((id == "load-b" ? "<div hidden>" * html(vdraw(spec; id)) * "</div>" : html(vdraw(spec; id)))
                for (id, spec) in figures)
            # Counts each request as the page makes it (Vega calls the global `fetch`).
            counter = "<script>window.AOV_FETCHES = {}; (function(f) { window.fetch = function(u) {" *
                " var k = String(u && u.url || u).split('/').pop(); AOV_FETCHES[k] = (AOV_FETCHES[k] || 0) + 1;" *
                " return f.apply(this, arguments); }; })(window.fetch);</script>"
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head * counter * "<body>" *
                preload * body *
                "<script>window.AOV_FIXTURE=" * replace(JSON.json(fixture), "</" => "<\\/") * ";</script>" *
                "<script>" * driver * "</script></body>")
            with_page_server(dir) do root
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1400
                    --virtual-time-budget=20000 --dump-dom $(root * "/page.html")`,
                    stderr=joinpath(dir, "chrome.log")), String)
                result = match(r"<pre id=\"aov-shared-loads-results\">([^<]*)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] == 18
                    @test isempty(report["failures"])
                    @info "shared loads browser checks" checks=report["checks"]
                    isempty(report["failures"]) || println(JSON.json(report["failures"]))
                end
            end
        end
    end
end
