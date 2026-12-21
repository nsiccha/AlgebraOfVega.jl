using TestItemRunner

# A captioned figure's "Show data" and "Show summary" tables are linked to the
# figure by hover with nothing to set: hovering a row lights the marks drawn
# from it, and hovering a mark lights its rows (user principles `hover-link`
# and `stack-ux-default`; snag aov-show-data-ta-25e99381). Before it a page had
# to put the figure in a link group and build a table of its own for that
# (aov-use §11f), and the tables the figure shows itself took no part.
@testitem "a figure's own data tables are hover-linked to its marks" setup=[AoVChrome] tags=[:regression, :browser, :interactivity, :caption] begin
    using AlgebraOfVega, HTMXObjects, JSON
    html(x) = sprint(show, MIME"text/html"(), x)
    size = config(width=240, height=140)

    # The tables are built in the browser: the page's bytes carry no keys.
    rows = (; x=[1.0, 2.0, 3.0], y=[1.0, 4.0, 9.0], name=["a", "b", "c"])
    scatter = data(rows) * mapping(:x, :y) * visual(Scatter) * size
    @test !occursin("data-htmxo-link", html(with_plot_caption(scatter, "Bytes"; plot_id="sd-bytes")))
    # A saved standalone page carries HTMXObjects' table CSS, which lights a row.
    @test occursin("table[data-htmxo-link]", to_html(scatter, "Saved"; plot_id="sd-saved"))

    probes = (; x=[1.0, 2.0, 3.0], y=[2.0, 1.0, 3.0], kenn=["072", "081", "095"])
    draws = (; value=vcat(randn(400), randn(400) .+ 3), parameter=repeat(["alpha", "beta"], inner=400))
    series = (; t=[1.0, 2.0, 3.0, 4.0], v=[3.0, 5.0, 4.0, 6.0])
    many = (; x=[Float64(mod(37i, 1200)) for i in 1:1200], y=[Float64(i % 50) for i in 1:1200])
    # Clockwise rings: d3-geo reads a counter-clockwise ring as the whole
    # globe minus the square (see test/hover_highlight.jl).
    ags = ["01001", "01002", "01003"]
    square(x0) = Dict{String,Any}("type" => "Polygon", "coordinates" =>
        [[[x0, 0.0], [x0, 1.0], [x0 + 1, 1.0], [x0 + 1, 0.0], [x0, 0.0]]])
    geojson = Dict{String,Any}("type" => "FeatureCollection", "features" => [
        Dict{String,Any}("type" => "Feature", "properties" => Dict{String,Any}("AGS" => a),
            "geometry" => square(Float64(i))) for (i, a) in enumerate(ags)])
    vld(p...) = Dict{String,Any}(p...)
    counted = vld("data" => vld("values" => [vld("g" => g, "v" => v) for (g, v) in
            (("p", 1.0), ("q", 2.0), ("p", 3.0), ("q", 4.0), ("q", 5.0))]),
        "width" => 200, "height" => 120, "mark" => "bar",
        "encoding" => vld("x" => vld("field" => "g", "type" => "nominal"),
            "y" => vld("aggregate" => "count", "type" => "quantitative")))

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-show-data-link-") do dir
            card(x) = h.div(; style="width:700px")(x)
            cards = h.div(
                # No link group: the figure's own group, keyed by the row.
                card(with_plot_caption(scatter, "Scatter"; plot_id="sd-scatter")),
                # A link group: the tables join it, keyed by its column, beside
                # a table of the page's in the same group.
                card(with_plot_caption(data(probes) * mapping(:x, :y) * visual(Scatter) * size *
                    config(link=(; group="probes", key=:kenn)), "Linked"; plot_id="sd-linked")),
                h.div(; id="sd-page-table")(render_table(probes; link="probes", link_key=r -> r.kenn)),
                # A server-side summary: "Show summary" rows are linked too.
                card(with_plot_caption(data(draws) * mapping(:value; y=:parameter) * pointinterval() * size,
                    "Summary"; plot_id="sd-summary")),
                # A line has a readout: a row shows it at the row's x.
                card(with_plot_caption(data(series) * mapping(:t, :v) * visual(Lines) * size,
                    "Lines"; plot_id="sd-lines")),
                # A table of more than 1,000 rows shows a page at a time.
                card(with_plot_caption(data(many) * mapping(:x, :y) * visual(Scatter) * size,
                    "Pages"; plot_id="sd-pages")),
                # Bars Vega-Lite counts in the browser: a bar goes with its rows.
                card(with_plot_caption(to_node(counted; id="sd-count"), "Counted"; plot_id="sd-count")),
                # A choropleth: the regions are drawn from the rows.
                card(with_plot_caption(data((; AGS=ags, effect=[-0.4, 0.1, 0.7])) * mapping(:AGS; color=:effect) *
                    geoshape(geojson) * config(width=300, height=100), "Map"; plot_id="sd-map")),
            )
            copy_vendorfiles(dir; packages=(:pico,), runtime=false)
            head = html(HTMXObjects.caption_style()) * html(HTMXObjects.sortable_table_styles()) *
                html(HTMXObjects.sortable_table_js())
            page = to_html(cards; title="Show data link", source=:inline,
                head_extra="<link rel=\"stylesheet\" href=\"pico.min.css\">" * head)
            driver = read(joinpath(@__DIR__, "show_data_link.js"), String)
            cut = first(findlast("</body>", page))
            write(joinpath(dir, "page.html"), page[1:prevind(page, cut)] * "<script>" * driver * "</script>" * page[cut:end])
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1400,1600
                --virtual-time-budget=60000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-show-data-link-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 60
                @test isempty(report["failures"])
                @info "show data link browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
