using TestItemRunner

# A layer without the facet field (a reference `VLines` that has no panel column)
# is drawn in every panel. AoV merges a faceted figure's layers into one table, and
# Vega-Lite puts a row without the facet field in an "undefined" panel of its own,
# so each renderer copies such rows into every panel first
# (`_broadcast_cross_source_layers!`, the runtime's `_broadcastCrossSource`).
# Before, that copy knew only `row=`/`col=` facets, and only the page embed made
# it: a `layout=` wrap drew the reference line in a 14th "undefined" panel and in
# none of the 13 others, and `to_html(spec)` and `vsave` did so for `row=` too
# (snag `a-wrapped-facet-b4224030`, reporter Portfolio:overnight-stays).
@testsnippet AoVFacetReferenceFixtures begin
    using AlgebraOfVega, Dates, JSON
    regions = ["Coast", "Hills", "Islands"]
    months = collect(Date(2026, 1, 1):Month(1):Date(2026, 12, 1))
    bands = [(; month, region, kind="Forecast", q50=g + i / 12, lo=g + i / 12 - 0.5, hi=g + i / 12 + 0.5)
             for (g, region) in enumerate(regions) for (i, month) in enumerate(months)]
    measured = [(; month, region, kind="Measured", stays=g + i / 10)
                for (g, region) in enumerate(regions) for (i, month) in enumerate(months)[1:9]]
    marker = Date(2026, 9, 15)
    reference = data((; month=[marker])) * mapping(:month => "Month") * visual(VLines; linestyle=:dash)
    panels(ch) = (; color=:kind => "", ch => :region => "")
    figure(ch) = (data(bands) * mapping(:month => "Month", :q50 => ""; panels(ch)...) * lineribbon(bands=[:lo => :hi]) +
                  data(measured) * mapping(:month => "Month", :stays => ""; panels(ch)...) * visual(Lines) +
                  reference) * config(height=100, facet=(; linkyaxes=:none))
    wrap = figure(:layout)
    rowfig = figure(:row)
    # The rows a lowered figure draws its reference line from.
    reference_rows(vl) = [r for r in vl["data"]["values"] if get(r, "__src", "") == "_s3"]
end

@testitem "a layer without the layout field is copied into every wrap panel" setup=[AoVFacetReferenceFixtures] tags=[:translation, :facet, :regression] begin
    vl = to_vegalite(wrap)
    @test vl["facet"]["field"] == "region"
    # `to_vegalite` keeps the rows as authored; the reference row has no panel.
    @test [haskey(r, "region") for r in reference_rows(vl)] == [false]
    @test AlgebraOfVega._facet_fields(vl) == ["region"]
    # The page's embed copies it into each panel, and only it.
    embedded = AlgebraOfVega._embed_spec(vl)
    @test sort([r["region"] for r in reference_rows(embedded)]) == regions
    @test all(r -> haskey(r, "region"), embedded["data"]["values"])
    @test length(embedded["data"]["values"]) == length(vl["data"]["values"]) + length(regions) - 1
    # Written into copies: the lowered spec keeps its one reference row.
    @test length(reference_rows(vl)) == 1
    # A single view's `encoding.facet` and a sublayer's are wrap fields too.
    @test AlgebraOfVega._facet_fields(Dict{String,Any}("encoding" => Dict{String,Any}("facet" => Dict{String,Any}("field" => "g")))) == ["g"]
    @test AlgebraOfVega._facet_fields(Dict{String,Any}("layer" => Any[Dict{String,Any}("encoding" => Dict{String,Any}("facet" => Dict{String,Any}("field" => "g")))])) == ["g"]
    # A row facet is unchanged.
    rvl = AlgebraOfVega._embed_spec(to_vegalite(rowfig))
    @test sort([r["region"] for r in reference_rows(rvl)]) == regions
end

@testitem "to_html(spec) copies a layer without the facet field into every panel" setup=[AoVFacetReferenceFixtures] tags=[:translation, :facet, :regression] begin
    # The bare page has no runtime: the copy is in the spec it embeds.
    embedded_rows(page) = JSON.parse(match(r"vegaEmbed\('#[^']+', (\{.*\}), \{actions"s, page)[1])["data"]["values"]
    for fig in (wrap, rowfig)
        rows = embedded_rows(to_html(fig; id="bare"))
        @test sort([r["region"] for r in rows if r["__src"] == "_s3"]) == regions
        @test all(r -> haskey(r, "region"), rows)
    end
end

@testitem "vsave draws a layer without the facet field in every panel" setup=[AoVFacetReferenceFixtures] tags=[:static, :vsave, :facet, :regression] begin
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        mktempdir() do dir
            for (name, fig) in (("wrap", wrap), ("row", rowfig))
                path = vsave(fig, joinpath(dir, "$name.svg"))
                svg = read(path, String)
                # No panel of its own: vl-convert titles a header cell "undefined".
                @test !occursin("undefined", svg)
                @test all(g -> occursin(g, svg), regions)
                # The dashed rule is drawn once in each panel.
                @test count(r"stroke-dasharray=\"6,6\"", svg) == length(regions)
            end
        end
    end
end

@testitem "a layer without the facet field is drawn in every panel in the browser" setup=[AoVFacetReferenceFixtures] tags=[:regression, :browser, :facet] begin
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-facet-reference-") do dir
            capture = "<script>window.AOV_WARNINGS = []; (function () { const o = console.warn; " *
                "console.warn = function () { window.AOV_WARNINGS.push([...arguments].map(String).join(' ')); " *
                "return o.apply(console, arguments); }; })();</script>"
            # The bare embed draws through vega-embed directly; the page hands its
            # view to the driver (`window.aovBareViews`), as test/facet_cell_zoom.jl does.
            bare_capture = "<script>(function () { var embed = window.vegaEmbed; window.aovBareViews = {}; " *
                "window.vegaEmbed = function (el, spec, opts) { return embed(el, spec, opts).then(function (r) { " *
                "window.aovBareViews[String(el).replace('#', '')] = r.view; return r; }); }; })();</script>"
            strip_src(s) = replace(s, r"<script [^>]*\bsrc=[^>]*></script>" => "")
            box(inner) = "<div style='width:900px'>" * inner * "</div>"
            # `fr-runtime` is embedded by the driver from the spec as lowered, so only
            # the runtime's own copy (`_broadcastCrossSource`) can reach its panels.
            raw = replace(AlgebraOfVega._vl_json(to_vegalite(wrap)), "</" => "<\\/")
            page = box(html(vdraw(wrap; id="fr-page"))) * bare_capture *
                box(strip_src(to_html(wrap; id="fr-bare"))) * box(strip_src(to_html(rowfig; id="fr-bare-row"))) *
                box("<div id='fr-runtime'></div>") * "<script type='application/json' id='fr-runtime-spec'>" * raw * "</script>"
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "facet_reference_layers.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * capture * head *
                "<body style='margin:0'>" * page * "<script>" * driver * "</script></body>")
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,2600
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                stderr=joinpath(dir, "chrome.log")), String)
            result = match(r"<pre id=\"aov-facet-reference-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 20
                @test isempty(report["failures"])
                @info "facet reference layer browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
