using TestItemRunner

# Only a container-sized plot is sized by the runtime. `_embed_spec` marks one
# with `_aov.fitWidth`; an authored width (`width=`, `fit_width=false`) carries no
# marker and the runtime leaves it alone. Before, the runtime sized every spec
# that had any `_aov` key — and legend interactivity puts `legendInteraction`
# there on every colour-mapped plot — so an explicit `width=180` rendered at the
# container's width (2× it for an encoding facet), and a container resize
# re-embedded the plot, replacing its view and dropping the legend selection
# (todo `0dp0do2`: the flaky `legend_interaction` caption fixture).
@testsnippet AoVFitWidthFixtures begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    rows = (; x=repeat([1.0, 2.0, 3.0], 4), y=collect(1.0:12.0),
        group=repeat(["A", "B"], inner=3, outer=2), panel=repeat(["P", "Q"], inner=6),
        row=repeat(["R", "S"], inner=3, outer=2))
    layered = data(rows) * mapping(:x, :y; color=:group) * (visual(Scatter) + visual(Lines))
    single = data(rows) * mapping(:x, :y; color=:group) * visual(Scatter)
    encoding_facet = data(rows) * mapping(:x, :y; color=:group, col=:panel) * visual(Scatter)
    facet = data(rows) * mapping(:x, :y; color=:group, col=:panel) * (visual(Scatter) + visual(Lines))
    per_column = data(rows) * mapping(:x, :y; color=:group, col=:panel, row=:row) * visual(Scatter) *
        config(scales=scales(Y=(; scale=Dict("Q" => log10))))
    aov(vl) = get(vl, "_aov", Dict{String,Any}())
end

@testitem "responsive specs carry the fitWidth marker" setup=[AoVFitWidthFixtures] tags=[:regression, :translation] begin
    for spec in (layered, encoding_facet, facet, per_column)
        vl = AlgebraOfVega._embed_spec(spec)
        @test aov(vl)["fitWidth"] === true
        @test haskey(aov(vl), "legendInteraction")
    end
    @test aov(AlgebraOfVega._embed_spec(encoding_facet))["nFacetCols"] == 2
    @test aov(AlgebraOfVega._embed_spec(facet))["nFacetCols"] == 2
    @test aov(AlgebraOfVega._embed_spec(per_column))["nFacetCols"] == 2
    # A single view signals measured fitting with `width: "container"`.
    sv = AlgebraOfVega._embed_spec(single)
    @test sv["width"] == "container"
    @test !haskey(aov(sv), "fitWidth")
end

@testitem "an authored width carries no fitWidth marker" setup=[AoVFitWidthFixtures] tags=[:regression, :translation] begin
    for spec in (layered, single, encoding_facet, facet, per_column),
            kw in ((; width=180), (; fit_width=false), (; width=180, fit_width=false))
        vl = AlgebraOfVega._embed_spec(spec; kw...)
        @test !haskey(aov(vl), "fitWidth")
        # Legend metadata still rides `_aov` — it is not a sizing marker.
        @test haskey(aov(vl), "legendInteraction")
    end
    @test AlgebraOfVega._embed_spec(layered; width=180)["width"] == 180
    @test AlgebraOfVega._embed_spec(layered * config(width=240))["width"] == 240
    @test !haskey(aov(AlgebraOfVega._embed_spec(layered * config(width=240))), "fitWidth")
end

# Runs `driver` (a `test/*.js` file) after `body` on an inline-head page in
# headless Chrome, opened with the URL `query`, and checks the
# `{checks, failures}` report it writes to `<pre id=result_id>`.
@testsnippet AoVFitWidthBrowser begin
    using AlgebraOfVega, JSON
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)
    rows = (; x=repeat([1.0, 2.0, 3.0], 4), y=collect(1.0:12.0),
        group=repeat(["A", "B"], inner=3, outer=2), panel=repeat(["P", "Q"], inner=6))
    layered = data(rows) * mapping(:x, :y; color=:group) * (visual(Scatter) + visual(Lines))
    function browser_checks(body, driver, result_id; min_checks, query="")
        chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
        if isempty(chrome)
            @test_skip "headless Chrome is not installed"
            return
        end
        mktempdir(prefix="kb-fit-width-") do dir
            head = join(html(n) for n in vega_head(; source=:inline))
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body>" * body * "<script>" * read(driver, String) * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1600
                --virtual-time-budget=15000 --dump-dom $("file://" * joinpath(dir, "page.html") * query)`,
                joinpath(dir, "chrome.log"))
            result = match(Regex("<pre id=\"$result_id\">([^<]*)</pre>"), output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= min_checks
                @test isempty(report["failures"])
                @info "$(basename(driver)) browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end

@testitem "fixed and responsive widths in the browser" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    encoding_facet = data(rows) * mapping(:x, :y; color=:group, col=:panel) * visual(Scatter)
    plots = ["fw-fixed-layered" => vdraw(layered; id="fw-fixed-layered", width=180, height=120, fit_width=false),
        "fw-fixed-encfacet" => vdraw(encoding_facet; id="fw-fixed-encfacet", width=180, height=120, fit_width=false),
        "fw-fixed-remap" => vdraw(layered; id="fw-fixed-remap", width=180, height=120, fit_width=false),
        "fw-fit-layered" => vdraw(layered; id="fw-fit-layered", height=120),
        "fw-fit-remap" => vdraw(layered; id="fw-fit-remap", height=120)]
    body = join("<div id='wrap-$id' style='width:640px'>" * html(n) * "</div>" for (id, n) in plots)
    browser_checks(body, joinpath(@__DIR__, "fit_width.js"), "aov-fit-width-results"; min_checks=21)
end

# A fitted plot in a container that grows with its content: SQKM's master/detail
# row, where a lazily swapped-in `<td colspan>` holds a two-plot grid and a
# full-width plot (snag rendered-layered-13357461), and two 600px auto-layout
# tables: one whose plot's first paint is 2px too wide, which the correction
# removes (snag fitted-figure-2p-068e80f3), and one whose plot is too wide even
# at its 100px floor, so it widens its table.
@testitem "fitted plots settle in content-sized containers" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    unlabelled = data(rows) * mapping(:x, :y) * (visual(Lines) + visual(Scatter))
    single = data(rows) * mapping(:x, :y) * visual(Scatter)
    detail = "<div style='display:grid;grid-template-columns:minmax(0,1fr) minmax(0,1fr);gap:24px'>" *
        html(vdraw(layered; id="sw-half-a", height=120)) * html(vdraw(single; id="sw-half-b", height=120)) *
        "</div>" * html(vdraw(unlabelled; id="sw-full", height=120))
    # Without axes, 16px padding on each side is 32px of chrome against the 30px
    # the runtime reserves: a first paint 2px past its budget. With 300px on
    # each side the plot is 700px wide even at its 100px floor.
    points = [Dict("x" => "Q$i", "y" => i) for i in 1:8]
    unit(mark) = Dict("data" => Dict("values" => points), "mark" => mark,
        "encoding" => Dict("x" => Dict("field" => "x", "type" => "nominal", "axis" => nothing),
            "y" => Dict("field" => "y", "type" => "quantitative", "axis" => nothing)))
    padded(padding) = Dict("height" => 60, "padding" => padding, "layer" => [unit("line"), unit("point")])
    table(cell) = "<table style='width:600px;border-collapse:collapse'><tr><td id='$cell' style='padding:0'></td></tr></table>"
    cells = join("<td>row $i</td>" for i in 1:5)
    body = "<div style='width:900px'><table id='sw-table' style='width:100%;border-collapse:collapse'>" *
        "<thead><tr>" * join("<th>column $i</th>" for i in 1:5) * "</tr></thead><tbody><tr>" * cells *
        "</tr><tr><td id='sw-cell' colspan='5' style='padding:8px 16px'></td></tr></tbody></table></div>" *
        table("sw-near-cell") * table("sw-over-cell") *
        "<template id='sw-detail'>" * detail * "</template>" *
        "<template id='sw-near-plot'>" * html(vdraw(padded(16); id="sw-near")) * "</template>" *
        "<template id='sw-over-plot'>" * html(vdraw(padded(300); id="sw-over")) * "</template>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_shrinkwrap.js"), "aov-fit-width-shrinkwrap-results"; min_checks=30)
end

# Two plots side by side in an auto-fit grid or a wrapping flex row, each
# embedded by its inline script while the page is parsed (MietspiegelBayes'
# two-plot rows; snag grid-first-plot-6b826c86). When the first plot's script
# ran, the parser had not reached the second plot, so the first one's track
# spanned the whole row: it was sized for the row, and a single view kept that
# width after the row split into two columns.
@testitem "plots sharing a grid or flex row are sized for their own column" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    single = data(rows) * mapping(:x, :y) * visual(Scatter)
    plot(id, spec) = html(vdraw(spec; id, height=120))
    probe = """<style>.gr-grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,220px),1fr));gap:16px}
        .gr-flex{display:flex;flex-wrap:wrap;gap:16px}.gr-flex>*{flex:1 1 220px}.gr-grid>*,.gr-flex>*{min-width:0}</style>
        <script>window.aovGridEmbeds = []; (function () { const embed = window.vegaEmbed;
        window.vegaEmbed = function (selector, spec, opts) { const el = document.querySelector(selector);
        window.aovGridEmbeds.push({id: el.id, offered: el.parentElement.clientWidth}); return embed(selector, spec, opts); }; })();</script>"""
    body = "<div style='width:640px'>" * probe *
        "<div class='gr-grid'>" * plot("gr-a1", layered) * plot("gr-a2", single) * "</div>" *
        "<div class='gr-grid'>" * plot("gr-b1", single) * plot("gr-b2", layered) * "</div>" *
        "<div class='gr-flex'>" * plot("gr-c1", layered) * plot("gr-c2", single) * "</div></div>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_grid.js"), "aov-fit-width-grid-results"; min_checks=24)
end

# A plot replaced under the same id by one with other chrome: an htmx swap that
# adds a second scenario (a colour legend) to a lineribbon, a view sent ahead
# dose by dose whose later rows widen every panel's y labels, and an
# `update_spec` that adds a colour. The first plot's fit correction (a width
# narrowed for its own chrome, in a sizing regime that the next plot shares)
# carried over, so the next plot was sized for the old chrome and never
# corrected: the lineribbon's legend lay wholly past the frame and the faceted
# plot's was cut at the frame's edge in a layered figure.
@testitem "a plot replaced under the same id is sized for its own chrome" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    bands = [:q2_5 => :q97_5, :q25 => :q75]
    days = collect(0.0:0.25:21.0)
    profile(scale) = [scale * (1 + sin(2pi * d)) for d in days]
    function course(scenarios)
        cols = (; day=Float64[], scenario=String[], series=String[],
            q2_5=Float64[], q25=Float64[], q50=Float64[], q75=Float64[], q97_5=Float64[])
        for (k, s) in enumerate(scenarios), (d, m) in zip(days, profile(20_000k))
            push!(cols.day, d); push!(cols.scenario, s)
            push!(cols.series, "Plasma"); push!(cols.q2_5, 0.2m); push!(cols.q25, 0.6m)
            push!(cols.q50, m); push!(cols.q75, 1.5m); push!(cols.q97_5, 3m)
        end
        cols
    end
    ribbon(t; color) = data(t) * mapping(:day => "Time (days)", :q50 => "Plasma (ng/mL)";
            (color ? (; color=:scenario => sorter(["Daily", "Twice daily"]) => "Scenario") : (;))...) *
        lineribbon(bands=bands) * (color ? visual() : visual(; color=:ink)) *
        config(link=(; group="sp-ribbon", key=:series))
    panels = ["AUC", "Maximum", "Time of maximum", "Minimum", "Baseline", "Average", "Trough", "Increase"]
    function doses(labels; scale)
        cols = (; dose_label=String[], panel=String[], scenario=String[],
            q2_5=Float64[], q25=Float64[], q50=Float64[], q75=Float64[], q97_5=Float64[])
        for (i, d) in enumerate(labels), p in panels, s in ["Daily", "Twice daily"]
            m = scale * i * (s == "Daily" ? 1.0 : 0.8)
            push!(cols.dose_label, d); push!(cols.panel, p); push!(cols.scenario, s)
            push!(cols.q2_5, 0.2m); push!(cols.q25, 0.6m); push!(cols.q50, m); push!(cols.q75, 1.5m); push!(cols.q97_5, 4m)
        end
        cols
    end
    dose_plot(t) = data(t) * mapping(:dose_label => sorter(unique(t.dose_label)) => "Dose", :q50 => "Median";
            layout=:panel => sorter(panels) => "", color=:scenario => sorter(["Daily", "Twice daily"]) => "Scenario") *
        pointinterval(bands=bands, orientation=:vertical) * config(facet=(; linkyaxes=:none))
    plain = data(rows) * mapping(:x, :y) * (visual(Scatter) + visual(Lines))
    plot(id, spec) = html(vdraw(spec; id, height=160))
    body = "<div style='width:1040px'>" *
        "<div id='wrap-sp-ribbon'>" * plot("sp-ribbon", ribbon(course(["Daily"]); color=false)) * "</div>" *
        "<div id='wrap-sp-dose'>" * plot("sp-dose", dose_plot(doses(["5 mg"]; scale=9.0))) * "</div>" *
        "<div id='wrap-sp-update'>" * plot("sp-update", plain) * "</div></div>" *
        "<template id='sp-ribbon-next'>" * plot("sp-ribbon", ribbon(course(["Daily", "Twice daily"]); color=true)) * "</template>" *
        "<template id='sp-dose-next'>" *
        plot("sp-dose", dose_plot(doses(["5 mg", "10 mg", "20 mg", "40 mg", "60 mg"]; scale=90_000.0))) * "</template>" *
        "<template id='sp-update-next'>" * html(update_spec("sp-update", layered * config(height=160))) * "</template>" *
        "<div id='sp-scripts'></div>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_swap.js"), "aov-fit-width-swap-results"; min_checks=24)
end

# A tabset panel hidden while its plots embed (`display: none`) offers them no
# width. A page opened with `?tab=<name>` shows that panel from the restore
# script the tabset renders as its last child; before plots rendered after the
# parse (snag grid-first-plot-6b826c86), that ran after the panel's plots had
# embedded. Plots in a hidden panel now fill it as soon as it shows, instead of
# first painting at the 400px fallback for the 200ms resize debounce (captured
# by a screenshot taken at load). A plain single view, which no ResizeObserver
# watched, stayed 0px wide for good; a plot re-embedded while hidden stayed at
# its fallback when the panel came back at its old width (snag
# a-page-with-an-h-eb58645a). While hidden, a single view kept
# `width: "container"` beside its padded autosize, so Vega-Lite logged
# `Width "container" only works well with autosize "fit" or "fit-x".` and
# drew it 0px wide; it now draws at the 400px fallback, as a layered plot
# does, and the page logs no warning (snag embedded-a-singl-467c87d4).
@testitem "plots in a hidden tab panel fill it once it is shown" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    using HTMXObjects
    using HTMX: h
    plain = data(rows) * mapping(:x, :y) * visual(Scatter)
    # No colour legend, so no `_aov`: the single view no observer watched.
    spec = AlgebraOfVega._embed_spec(plain)
    @test !haskey(spec, "_aov")
    @test spec["width"] == "container" && spec["autosize"]["type"] == "pad"
    tabs = tabset("Shown" => h.div(vdraw(layered; id="hp-shown", height=120), vdraw(plain; id="hp-shown-single", height=120)),
        "Hidden" => h.div(vdraw(layered; id="hp-layered", height=120), vdraw(plain; id="hp-single", height=120),
            h.div(; style="display:inline-block")(vdraw(layered; id="hp-wrap", height=120)),
            h.div(; style="display:inline-block")(vdraw(plain; id="hp-wrap-single", height=120)));
        names=["shown", "hidden"])
    body = html(htmxo_utility_styles()) * html(tabset_script()) * "<div style='width:900px'>" * html(tabs) * "</div>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_hidden.js"), "aov-fit-width-hidden-results";
        min_checks=35, query="?tab=hidden")
end
