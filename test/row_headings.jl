using TestItemRunner

# Vega-Lite turns the heading of a `row=` panel by 90 degrees and centres it on
# the panel however long it is, so long row names ran into each other: three
# 42-character names beside 140 px panels met at an unreadable spot (snag
# row-facet-headin-b5e7ed9f), and beside the 20 px panel of one category they
# were a stack of letters. A heading now breaks onto lines its panel has room
# for, and where that takes more than three the figure's headings stand level.
@testitem "long row headings stay clear of each other" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    long = ["Ferries between the islands and the mainland", "Night trains across the northern mountains",
        "Regional buses along the southern river valley"]
    short = ["Group A", "Group B", "Group C"]
    letters = ["A", "B", "C"]
    unbroken = ["a_single_name_without_any_space", "another_one_without_a_space", "short"]
    seasons = ["Spring", "Summer", "Autumn", "Winter"]
    figure(names; categories=1, facet...) = data([(; name=n, season=m, line="line $c", x=0.1i + 0.3j + 0.05c)
            for (i, n) in enumerate(names) for (j, m) in enumerate(seasons) for c in 1:categories]) *
        mapping(:x => "Delay (min)", :line => ""; row=:name => sorter(names) => "Service", col=:season => "Season", facet...) *
        visual(Scatter)
    header(; kw...) = config(encoding=(; row=(; header=(; kw...))))
    # One panel per row, each with its own Y scale: a stack whose panels carry
    # their headings as titles.
    stack = data([(; name=n, x=Float64(x), y=10.0^x) for n in long for x in 1:3]) *
        mapping(:x, :y; row=:name => sorter(long) => "Service") * visual(Scatter) *
        config(scales=scales(Y=(; scale=Dict(long[1] => log10))))
    specs = Dict(k => AlgebraOfVega._embed_spec(v) for (k, v) in [
        "reported" => figure(long) * config(height=140, facet=(; linkxaxes=:none)),
        "short" => figure(short) * config(height=140),
        "low" => figure(long),
        "two" => figure(long; categories=2),
        "right" => figure(long) * header(labelOrient="right"),
        "fixed" => figure(long) * config(width=120, height=140),
        "columns" => figure(long) * config(height=140, scales=scales(X=(; scale=identity), Y=(; scale=Dict(seasons[1] => identity)))),
        "large" => figure(long) * config(height=140, font_scale=1.5),
        "letters" => figure(letters),
        "letters_fixed" => figure(letters) * config(width=120),
        "unbroken" => figure(unbroken),
        "upright" => figure(long) * config(height=60) * header(labelAngle=-90),
        "level" => figure(long) * config(height=60) * header(labelAngle=0),
        "limit" => figure(long) * config(height=60) * header(labelLimit=60),
        "stack" => stack * config(height=120),
        "stacklow" => stack * config(height=40)])
    # Panels sized by their own categories. Without the hover selection: with it,
    # Vega-Lite cannot draw such a facet ("datum is not defined").
    specs["free"] = AlgebraOfVega._embed_spec(to_vegalite(
        figure(long; categories=8) * config(facet=(; linkyaxes=:none)); interactive=false))
    # Two charts side by side whose rows do not line up: the headings of one
    # are no neighbours of the other's.
    chart(names, height) = Dict{String,Any}("height" => height, "width" => 200, "mark" => "point",
        "data" => Dict("values" => [Dict("name" => n, "x" => x) for n in names for x in 1:3]),
        "encoding" => Dict("x" => Dict("field" => "x", "type" => "quantitative"),
            "row" => Dict("field" => "name", "type" => "nominal", "title" => nothing)))
    specs["beside"] = Dict{String,Any}("\$schema" => "https://vega.github.io/schema/vega-lite/v6.json",
        "hconcat" => [chart(["First name", "Second name", "Third name"], 70), chart(["Upper half", "Lower half"], 105)])
    @test length(specs["stack"]["vconcat"]) == 3
    @test specs["stack"]["vconcat"][1]["title"]["text"] == long[1]
    # The spec still holds each name whole: only the drawing breaks it.
    @test !occursin("aovRowHeading", JSON.json(specs))
    fixture = replace(JSON.json((; specs, long, short, letters, unbroken)), "</" => "<\\/")
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div id='headings-column' style='width:1200px'><div class='aov-plot-area'><div id='headings'></div></div></div>" *
        "<script>window.AOV_HEADINGS=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "row_headings.js"), "aov-row-headings-results"; min_checks=400)
end
