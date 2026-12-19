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
@testitem "category labels and cell texts that overlap turn upright or widen the plot; upright labels that fit turn level" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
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
    # Category labels Vega-Lite stands upright by default although each fits its
    # category level: the sampler playground's groups "1" to "5" read sideways
    # (snag aov-x-label-angl-ade320d5). Now the page draws them level where they
    # fit, and upright again where a narrower frame or new rows leave no room
    # (design decision `08nuoo5`). An angle of the author's is kept.
    groups = string.(1:5)
    counts(t=(; group=groups, count=[3.0, 5.0, 2.0, 6.0, 4.0])) = data(t) *
        mapping(:group => "Group", :count => "Count") * visual(Scatter) * config(height=160)
    months = ["January", "February", "March", "April", "May", "June", "July", "August",
        "September", "October", "November", "December"]
    monthly = data((; month=months, n=Float64.(1:12))) * mapping(:month => sorter(months) => "", :n => "Count") *
        visual(BarPlot) * config(height=160)
    shortpanels = data((; group=repeat(groups, 2), count=Float64.(1:10), half=repeat(["Before", "After"], inner=5))) *
        mapping(:group => "Group", :count => "Count"; col=:half => sorter(["Before", "After"]) => "") *
        visual(Scatter) * config(height=140)
    # The reporter's figure: intervals and observed counts per group, from tables
    # that start empty and that the page fills by name (its intervals as given
    # rows: a `pointinterval` computes its rows in Julia, so a page cannot fill it).
    fit = (; group=String[], q025=Float64[], q25=Float64[], q50=Float64[], q75=Float64[], q975=Float64[])
    playground = data(fit; name="fit") * mapping(:group => "Group", :q025 => "Count", :q975) * visual(Rangebars) +
        data(fit; name="fit") * mapping(:group => "Group", :q25 => "Count", :q75) * visual(Rangebars; linewidth=3.5) +
        data(fit; name="fit") * mapping(:group => "Group", :q50 => "Count") * visual(Scatter) +
        data((; group=String[], count=Float64[]); name="obs") * mapping(:group => "Group", :count => "Count") *
        visual(Scatter; marker=:diamond) * config(height=180)
    specs = Dict(k => AlgebraOfVega._embed_spec(v) for (k, v) in [
        "flat" => bars * flat, "upright" => bars * config(config=(; legend=(; orient="top"))),
        "panels" => panels, "heat" => heat(methods), "heatfits" => heat(methods[2:3], 0, "short"),
        "heatupright" => heat(methods, 270),
        "short" => counts(), "shortauthored" => counts() * config(axis=(; xticklabelrotation=π/2)),
        "shortwidth" => counts() * config(width=240), "months" => monthly, "shortpanels" => shortpanels,
        "empty" => playground])
    @test specs["heat"]["_aov"]["fitWidth"] == true
    # The page sizes "short" (`_fitSized` in the runtime), not "shortwidth".
    @test get(specs["short"], "width", nothing) == "container"
    @test get(specs["shortwidth"], "width", nothing) == 240
    fixture = replace(JSON.json(specs), "</" => "<\\/")
    rows = (; fit=[(; group=g, q025=i - 2.0, q25=i - 1.0, q50=Float64(i), q75=i + 1.0, q975=i + 2.0)
            for (i, g) in enumerate(groups)],
        short=[(; group=g, count=Float64(i)) for (i, g) in enumerate(groups)],
        long=[(; group="Group " * lpad(i, 2, '0'), count=Float64(i)) for i in 1:12])
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div id='band-column' style='width:336px'><figure style='margin:0'>" *
        html(vdraw(bars * flat; id="band")) * "</figure></div>" *
        "<script>window.AOV_BAND_SPECS=" * fixture * ";window.AOV_BAND_ROWS=" * JSON.json(rows) * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_bandtexts.js"), "aov-fit-width-bandtexts-results"; min_checks=230)
end
