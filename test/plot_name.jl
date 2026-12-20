using TestItemRunner

# A live plot is non-text content: WCAG 2.2 1.1.1 (Non-text Content) and 4.1.2
# (Name, Role, Value) ask that it carries a name. Vega names the element it
# draws into (`role="graphics-document"`) from the spec's `description`, so a
# captioned figure gives each of its plots the figure's text alternative (`alt`,
# or the caption's title and short summary) as that description, unless the
# spec has its own (snag `live-plots-carry-c4d08c5d`).
@testitem "a captioned figure names its live plot; a spec's own description wins" setup=[AoVChrome] tags=[:regression, :browser, :caption] begin
    using AlgebraOfVega, HTMXObjects, JSON
    using HTMX: h
    html(x) = sprint(show, MIME"text/html"(), x)
    md(x) = HTMXObjects.to_markdown_string(x)

    rows = (; x=[1.0, 2.0, 3.0, 4.0], y=[2.0, 3.0, 1.0, 4.0], g=["a", "a", "b", "b"])
    spec = data(rows) * mapping(:x, :y; color=:g) * visual(Scatter) * config(height=120)
    named(s, d) = s * config(description=d)
    cap = CaptionSpec(; title="Radon nach Kreis", short="Median je Kreis, 2025")
    facet_rows = (; x=repeat(1.0:4.0, 3), y=[1.0, 2, 3, 4, 10, 20, 30, 40, 100, 200, 300, 400],
        p=repeat(["p1", "p2", "p3"], inner=4))
    # A per-panel Y domain makes AoV draw the facet as a concat of its panels.
    facets(; kw...) = data(facet_rows) * mapping(:x, :y; kw...) * visual(Scatter) *
        config(height=80, facet=(; linkyaxes=:none), scales=scales(Y=(; domain=Dict("p3" => (0.0, 500.0)))))

    # The figure carries its text alternative for the runtime.
    @test occursin("data-aov-description=\"Radon nach Kreis — Median je Kreis, 2025\"",
        html(with_plot_caption(spec, cap; plot_id="n1")))
    @test occursin("data-aov-description=\"Map of radon\"",
        html(with_plot_caption(vdraw(spec; id="n2"), cap; plot_id="n2", alt="Map of radon")))
    # `alt` with `static_image=false` names the live plot (there is no report
    # image for it to describe); the Markdown views stay as they were.
    fig = with_plot_caption(spec, cap; plot_id="n3", static_image=false, alt="Map of radon")
    @test occursin("data-aov-description=\"Map of radon\"", html(fig))
    @test md(fig) == md(with_plot_caption(spec, cap; plot_id="n3", static_image=false))
    # A caption with neither a title nor a summary names nothing; empty alt
    # text is refused, as for a report image.
    @test !occursin("data-aov-description", html(with_plot_caption(spec, CaptionSpec(; title=" "); plot_id="n4")))
    @test_throws ArgumentError with_plot_caption(spec, cap; plot_id="n5", static_image=false, alt=" ")
    # A spec's own description reaches the top of the Vega-Lite, also where
    # per-panel Y scales rebuild a facet as a concat of its panels.
    @test to_vegalite(named(spec, "Own"))["description"] == "Own"
    for kw in ((; col=:p), (; row=:p), (; layout=:p))
        vl = to_vegalite(named(facets(; kw...), "Panels"))
        @test any(k -> haskey(vl, k), ("hconcat", "vconcat", "concat"))
        @test get(vl, "description", nothing) == "Panels"
    end

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-plot-name-") do dir
            remap = (; dims=["g" => "Group"], pinned=:row)
            cards = h.div(
                with_plot_caption(spec, cap; plot_id="pn-caption"),
                with_plot_caption(spec, "Run times"; plot_id="pn-title"),
                with_plot_caption(spec, cap; plot_id="pn-alt", alt="Scatter of radon by district"),
                with_plot_caption(named(spec, "Own name"), cap; plot_id="pn-own"),
                with_plot_caption(vdraw(spec; id="pn-node"), "Node form"; plot_id="pn-node"),
                with_plot_caption(spec, "Picker form"; plot_id="pn-pick", auto_remap=remap),
                with_plot_caption(spec, cap; plot_id="pn-static", static_image=false, alt="Alt only"),
                with_plot_caption(facets(; col=:p), "Panels"; plot_id="pn-facets"),
                with_plot_caption(spec, CaptionSpec(; title=""); plot_id="pn-blank"),
                vdraw(spec; id="pn-bare"),
                vdraw(named(spec, "Bare but named"); id="pn-bare-named"),
                vdraw(named(facets(; row=:p), "Rows of panels"); id="pn-bare-facets"),
            )
            page = to_html(cards; source=:inline)
            fixture = (; names=Dict(
                    "pn-caption" => "Radon nach Kreis — Median je Kreis, 2025",
                    "pn-title" => "Run times",
                    "pn-alt" => "Scatter of radon by district",
                    "pn-own" => "Own name",
                    "pn-node" => "Node form",
                    "pn-pick" => "Picker form",
                    "pn-static" => "Alt only",
                    "pn-facets" => "Panels",
                    "pn-bare-named" => "Bare but named",
                    "pn-bare-facets" => "Rows of panels"),
                unnamed=["pn-blank", "pn-bare"])
            driver = read(joinpath(@__DIR__, "plot_name.js"), String)
            cut = first(findlast("</body>", page))
            write(joinpath(dir, "page.html"), page[1:prevind(page, cut)] *
                "<script>window.AOV_FIXTURE=" * replace(JSON.json(fixture), "</" => "<\\/") * ";</script><script>" * driver * "</script>" *
                page[cut:end])
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1600
                --virtual-time-budget=30000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-plot-name-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 40
                @test isempty(report["failures"])
                @info "plot name browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
