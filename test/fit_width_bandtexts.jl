using TestItemRunner

# A fitted figure that fits its frame drew its category texts on top of each
# other on a phone: ten x labels the author set horizontal ("0–10%" to
# "90–100%") under a 265 px plot, and a heat map's cell values ("0.073",
# "65 (2 of 3)") in 18 px columns (snag plot-narrowed-to-fa563390, Portfolio's
# snow-ranks and postinit-comparison at 360/390/412 px). The fitter's readable
# minimum was a fixed 100 px plot, and it never looked at the texts. Now
# author-horizontal x labels that overlap turn upright, Vega-Lite's own angle
# for a category axis, and texts still wider than their categories raise the
# plot's readable minimum until each fits, the frame scrolling by what does not
# (design decision `1uuwtcu`). Figures whose texts fit are drawn as before.
@testitem "category labels and cell texts that overlap turn upright or widen the plot" setup=[AoVFitWidthBrowser] tags=[:regression, :browser] begin
    tenths = ["$(10k - 10)–$(10k)%" for k in 1:10]
    sets = ["Days the fit saw", "Days the fit did not see"]
    rows = (; tenth=repeat(tenths, 2), share=[mod(7k, 13) + 4.0 for k in 1:20], set=repeat(sets, inner=10))
    bars = data(rows) * mapping(:tenth => sorter(tenths) => "Tenth of the predicted distribution",
            :share => "Share of the readings (%)"; color=:set => sorter(sets) => "", dodge=:set) *
        visual(BarPlot) * config(height=200)
    flat = config(config=(; legend=(; orient="top"), axisX=(; labelAngle=0)))
    # A row of two panels of the same bars, each with its own labels.
    panels = data(merge(rows, (; half=[k <= 5 ? "First half" : "Second half" for k in repeat(1:10, 2)]))) *
        mapping(:tenth => sorter(tenths) => "", :share => "Share (%)"; col=:half => "") *
        visual(BarPlot) * config(height=140) * config(config=(; axisX=(; labelAngle=0)))
    # A heat map as a raw Vega-Lite spec, with its values in every cell and
    # two-line column labels above it (Portfolio's postinit-comparison); one
    # with two columns of short values fits a phone.
    methods = ["Pathfinder, no iteration cap", "QN, own pairs", "QN, shared first", "QN, shared last",
        "QN, shared diagonal", "Group marginal, prototype", "SAEM, population drawn"]
    targets = ["GARCH(1,1) (4)", "Linear regression (6)", "Eight schools, centered (10)", "Rats (65)",
        "Acceleration Gaussian process (66)", "Minnesota radon (175)", "LSAT (1,006)"]
    shown(i, j) = (i + j) % 5 == 0 ? "65 (2 of 3)" : (i * j) % 7 == 3 ? "fit failed" : string(round(0.013 * (i * 7 + j * 3), digits=3))
    cells = [Dict("row" => t, "column" => m, "shown" => shown(i, j), "short" => string(i * j), "value" => 0.1 * i * j)
        for (i, t) in enumerate(targets) for (j, m) in enumerate(methods)]
    xenc(angle) = Dict("field" => "column", "type" => "nominal", "sort" => methods, "title" => nothing,
        "axis" => Dict("orient" => "top", "labelAngle" => angle, "labelExpr" => "split(datum.label, ', ')",
            "labelBaseline" => "bottom", "labelLineHeight" => 13, "labelPadding" => 12, "labelLimit" => 160))
    yenc = Dict("field" => "row", "type" => "nominal", "sort" => targets, "title" => nothing, "axis" => Dict("labelLimit" => 260))
    heat(cols, angle=0, text="shown") = Dict("data" => Dict("values" => filter(c -> c["column"] in cols, cells)), "height" => 30 * length(targets),
        "layer" => [
            Dict("mark" => Dict("type" => "rect", "stroke" => "white"),
                "encoding" => Dict("x" => xenc(angle), "y" => yenc,
                    "color" => Dict("field" => "value", "type" => "quantitative", "legend" => nothing))),
            Dict("mark" => Dict("type" => "text", "fontSize" => 11),
                "encoding" => Dict("x" => xenc(angle), "y" => yenc, "text" => Dict("field" => text)))])
    specs = Dict(k => AlgebraOfVega._embed_spec(v) for (k, v) in [
        "flat" => bars * flat, "upright" => bars * config(config=(; legend=(; orient="top"))),
        "panels" => panels, "heat" => heat(methods), "heatfits" => heat(methods[2:3], 0, "short"),
        "heatupright" => heat(methods, 270)])
    @test specs["heat"]["_aov"]["fitWidth"] == true
    fixture = replace(JSON.json(specs), "</" => "<\\/")
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div id='band-column' style='width:336px'><figure style='margin:0'>" *
        html(vdraw(bars * flat; id="band")) * "</figure></div>" *
        "<script>window.AOV_BAND_SPECS=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_bandtexts.js"), "aov-fit-width-bandtexts-results"; min_checks=150)
end
