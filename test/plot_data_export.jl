using TestItemRunner

# Which rows a figure's ⬇ CSV button and "Show data" pane give: one group per
# dataset that draws values, for a figure with or without facets. Before, a figure
# without facets gave only its first layer's rows and omitted later layers.
# Several datasets get a CSV entry each, and each click starts one download.
@testitem "a figure's CSV and data preview in the browser" setup=[AoVChrome] tags=[:caption, :browser] begin
    using AlgebraOfVega, HTMXObjects, JSON
    import AlgebraOfGraphics
    Text = AlgebraOfVega.Makie.Text
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        square(key, x, y) = Dict{String,Any}("type" => "Feature", "properties" => Dict{String,Any}("SN_L" => key),
            "geometry" => Dict{String,Any}("type" => "Polygon",
                "coordinates" => [[[x, y], [x + 1, y], [x + 1, y + 1], [x, y + 1], [x, y]]]))
        geo = Dict{String,Any}("type" => "FeatureCollection",
            "features" => [square("01", 8.0, 50.0), square("02", 9.0, 50.0), square("03", 10.0, 50.0)])
        regions = (; SN_L=["01", "02", "03"], name=["Eins", "Zwei", "Drei"])
        names = (; SN_L=["01"], label_lon=[8.5], label_lat=[50.5], label_text=["Eins"])
        points = (; point_key=["a", "b", "c", "d"], lon=[8.2, 8.8, 9.5, 10.5], lat=[50.2, 50.8, 50.5, 50.5],
            value=[1.5, 2.5, 3.5, 4.5])
        cells = (; SN_L=["01", "02"], value=[1.5, 2.5])

        shapes(rows) = data(rows) * mapping(:SN_L) * geoshape(geo; key=:SN_L)
        labels = data(names) * mapping(:label_lon, :label_lat; text=:label_text)
        halo = labels * visual(Text; color="#ffffff") + labels * visual(Text; color="#111111")
        # The reported shape: uncoloured regions, an outline, a name in dark type over
        # a white halo, and the values last, in a table of their own.
        reported_map = shapes(regions) * visual(; color="#d9d9d9") + shapes(regions) * visual(; fill=nothing, stroke="#333333") +
            halo + data(points) * mapping(:lon, :lat; color=:value) * visual(Scatter)
        # The values colour the first layer, and the regions come later as context.
        coloured_map = data(cells) * mapping(:SN_L; color=:value) * geoshape(geo; key=:SN_L) +
            shapes(regions) * visual(; fill=nothing, stroke="#333333") + halo
        outline_only = shapes(regions) * visual(; fill=nothing, stroke="#333333") + halo

        obs = (; x=[1.0, 2.0, 3.0], y=[1.1, 1.9, 3.2])
        model = (; x=[1.0, 2.0, 3.0, 4.0], m=[1.0, 2.0, 3.0, 4.0])
        two_layers = data(obs) * mapping(:x, :y) * visual(Scatter) + data(model) * mapping(:x, :m) * visual(Lines)
        one_layer = data(obs) * mapping(:x, :y) * visual(Scatter)

        panel(g, x, y) = (; x, y, g)
        facet_obs = panel(["a", "b", "a"], [1.0, 2.0, 3.0], [1.0, 2.0, 3.0])
        facet_model = panel(["a", "b"], [1.0, 2.0], [3.0, 4.0])
        facet_note = (; g=["a"], x=[2.0], y=[2.0], note=["hier"])
        faceted = data(facet_obs) * mapping(:x, :y; col=:g) * visual(Scatter) +
            data(facet_model) * mapping(:x, :y; col=:g) * visual(Lines) +
            data(facet_note) * mapping(:x, :y; text=:note, col=:g) * visual(Text)
        # A sparse row × column grid with per-column Y: `__aov_pad` rows hold its cells.
        sparse = data((; x=[1.0, 1.0, 2.0, 2.0, 1.0, 1.0, 2.0, 2.0, 1.0, 1.0, 2.0, 2.0],
                y=[1.0, 3.0, 2.0, 4.0, 5.0, 7.0, 6.0, 8.0, 9.0, 11.0, 10.0, 12.0], draw=repeat(1:2, 6),
                r=repeat(["r1", "r2", "r1"], inner=4), c=repeat(["c1", "c1", "c2"], inner=4))) *
            mapping(:x, :y; group=:draw, row=:r, col=:c) * lineribbon() *
            config(scales=scales(Y=(; scale=Dict("c1" => log10))))

        # The interval rows of snag export-column-or-b0b632be: a typed-empty table
        # the page fills by name, in the order a person writes the columns.
        estimates = (; location=String[], date=String[], median=Float64[], lo95=Float64[], hi95=Float64[],
            lo50=Float64[], hi50=Float64[])
        bands = data(estimates; name="R") * mapping(:median; y=:location) *
            pointinterval(bands=[:lo95 => :hi95, :lo50 => :hi50], probs=[0.95, 0.5])

        # Summaries AoV computes from raw draws (todo `076s2fg`): their rows have
        # no given order, so each builder writes a reader's: the keys as mapped,
        # the estimate, then each interval's lower and upper bound.
        draws = (; parameter=repeat(["mu", "tau"]; inner=40), method=repeat(["z", "b"]; outer=40),
            value=collect(range(-1.0, 1.0; length=80)))
        draws_interval = data(draws) * mapping(:value; y=:parameter, color=:method) * pointinterval(probs=[0.9, 0.5])
        series = (; t=repeat(1.0:4.0; outer=20), y=collect(range(0.0, 3.0; length=80)), draw=repeat(1:20; inner=4),
            g=repeat(["a", "b"]; inner=40))
        draws_ribbon = data(series) * mapping(:t, :y; group=:draw, color=:g) * lineribbon(probs=[0.9, 0.5])

        # Co-report e3a4661b of that snag: tables the page named are headed by
        # their names, an unnamed one keeps its place, and a reference line marked
        # `config(data_export=false)` is context, not a table of its own.
        estimate = (; x=[1.0, 2.0, 3.0], m=[1.0, 1.5, 2.0])
        observed = (; x=[1.0, 2.0], y=[1.2, 1.4])
        other = (; x=[1.0, 2.0], z=[0.5, 0.7])
        reference = data((; level=[1.0])) * mapping(:level) * visual(HLines)
        named_layers(ref) = data(estimate; name="R") * mapping(:x, :m) * visual(Lines) +
            data(observed; name="obs") * mapping(:x, :y) * visual(Scatter) +
            data(other) * mapping(:x, :z) * visual(Scatter) + ref
        named = named_layers(reference * config(data_export=false))
        counted = named_layers(reference)
        # Context is given by neither rule: beside names that draw no values, the
        # names are given and the line is not; a figure of nothing but context
        # gives no rows; in a faceted figure the line's source is left out.
        context = reference * config(data_export=false)
        names_and_line = data(names) * mapping(:label_lon, :label_lat; text=:label_text) * visual(Text) + context
        all_context = two_layers * config(data_export=false)
        faceted_line = data(facet_obs) * mapping(:x, :y; col=:g) * visual(Scatter) + context

        # Snag side-by-side-plo-e4adf7d9: two plots in one figure. A faceted plot
        # merges its layers' rows and numbers them from `_s1`, so both plots of
        # the reported figure had an `_s1` and an `_s2`, and the second plot's
        # entries saved the first plot's rows.
        side(spec) = Dict{String,Any}(k => v for (k, v) in to_vegalite(spec; interactive=false)
            if !(k in ("\$schema", "config", "_aov")))
        beside(specs...) = AlgebraOfVega.VegaSpec(Dict{String,Any}("hconcat" => [side(s) for s in specs]), nothing)
        two_groups(n; cols...) = merge((; t=repeat(collect(1.0:n), 2), g=repeat(["a", "b"]; inner=n)), values(cols))
        course = data(two_groups(3; centre=collect(10.0:15.0))) * mapping(:t, :centre; col=:g) * visual(Lines) +
            data(two_groups(2; seen=collect(11.0:14.0))) * mapping(:t, :seen; col=:g) * visual(Scatter)
        share = data(two_groups(1; n=[40, 38])) * mapping(:t, :n => "Samples"; col=:g) * visual(Scatter) +
            data(two_groups(4; centre=collect(0.1:0.1:0.8))) * mapping(:t, :centre => "BLQ fraction"; col=:g) * visual(Lines)
        side_labels = Dict("_s1" => "Prediction", "_s2" => "Observations")
        side_card(id, spec; kw...) = with_plot_caption(spec, id; plot_id=id, kw...)

        # Twelve layers, each with its own table: more than the ten downloads
        # Chromium lets a page start within a second.
        many = reduce(+, [data((; x=[1.0, 2.0], y=[k, k + 1.0])) * mapping(:x, :y) * visual(Lines) for k in 1:12])

        card(id, spec; kw...) = with_plot_caption(spec * config(width=300, height=200), id; plot_id=id, kw...)
        mktempdir(prefix="kb-aov-plot-data-export-") do dir
            cards = h.div(
                card("x-map", reported_map),
                card("x-coloured", coloured_map),
                card("x-outline", outline_only),
                card("x-two", two_layers),
                card("x-labelled", two_layers; layer_labels=Dict("_s2" => "Modell")),
                card("x-one", one_layer),
                card("x-facet", faceted),
                card("x-sparse", sparse),
                card("x-many", many),
                card("x-plain", two_layers; download_menu=false),
                card("x-change", two_layers),
                card("x-bands", bands),
                card("x-draws-interval", draws_interval),
                card("x-draws-ribbon", draws_ribbon),
                card("x-named", named),
                card("x-named-labelled", named; layer_labels=Dict("obs" => "Beobachtet", "_s1" => "Modell")),
                card("x-counted", counted),
                card("x-names-line", names_and_line),
                card("x-all-context", all_context),
                card("x-facet-line", faceted_line),
                side_card("x-beside", beside(course, share)),
                side_card("x-beside-labelled", beside(course, share); layer_labels=side_labels),
                side_card("x-beside-own", beside(course, share); layer_labels=merge(side_labels, Dict("_s3" => "Samples", "_s4" => "Samples!"))),
                side_card("x-beside-flat", beside(two_layers, share)),
                side_card("x-flat-beside", beside(share, two_layers)),
                side_card("x-flat-flat", beside(two_layers, named); layer_labels=side_labels))
            style = sprint(show, MIME"text/html"(), HTMXObjects.caption_style())
            page = to_html(cards; title="Export", source=:inline, head_extra=style)
            driver = read(joinpath(@__DIR__, "plot_data_export.js"), String)
            cut = first(findlast("</body>", page))
            path = joinpath(dir, "export.html")
            write(path, page[1:prevind(page, cut)] * "<script>" * driver * "</script>" * page[cut:end])
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1400,1000
                --virtual-time-budget=20000 --dump-dom $("file://" * path)`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-plot-data-export-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 120
                @test isempty(report["failures"])
                @info "plot data export browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
