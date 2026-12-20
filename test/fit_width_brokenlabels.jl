using TestItemRunner

# A figure too wide for its frame breaks its long category labels onto two lines
# (aov-use §9a, step 4), but Vega draws a text's second line below its first and
# nothing made the bands taller: Portfolio's row-faceted error-per-series figure
# (13 travel regions in a 230 px panel, 17.7 px bands) drew "Grafschaft" /
# "Bentheim-Emsland-Osnabrücker Land" over the next row's "Ostfriesland" on a
# phone (snag a-row-faceted-do-15a7d040). Now a broken category label is centred
# on its tick, and bands too low for it grow until it has 4 px to spare beside
# its neighbours. Where no label breaks (desktop widths) the plot keeps its height.
@testitem "category labels broken onto two lines get taller bands" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    regions = ["Grafschaft Bentheim-Emsland-Osnabrücker Land", "Ostfriesland", "Ostfriesische Inseln", "Nordseeküste",
        "Harz", "Lüneburger Heide", "Weserbergland", "Region Hannover", "Braunschweiger Land", "Oldenburger Münsterland",
        "Mittelweser", "Elbe-Weser-Dreieck", "Steinhuder Meer"]
    districts = ["Aurich", "Wittmund", "Friesland", "Wesermarsch", "Cuxhaven", "Leer", "Stade", "Emden"]
    units = vcat(regions, districts)
    levels = ["Travel regions", "Coastal districts"]
    methods = ["Hierarchical model", "Same month last year"]
    rows = (; unit=repeat(units, 2), level=repeat(vcat(fill(levels[1], 13), fill(levels[2], 8)), 2),
        method=repeat(methods, inner=length(units)), mase=vcat([0.4 + 0.07k for k in 1:21], [0.9 + 0.05k for k in 1:21]))
    facet = (; row=:level => sorter(levels) => "")
    y = :unit => sorter(units) => ""
    x = "Mean absolute scaled error in the held-out months"
    reference = (; x=fill(1.0, 2), level=levels)
    # Portfolio's overnight_mase_figure, with made-up errors.
    mase = (data(reference) * mapping(:x; facet...) * visual(VLines; color=:ink, linestyle=:dash, inspectable=false) +
            data(rows) * mapping(:mase => x, y; group=:unit, facet...) * visual(Lines; color=:ink, alpha=0.35, inspectable=false) +
            data(rows) * mapping(:mase => x, y; color=:method => "", facet...) * visual(Scatter; markersize=9)) *
        config(; height=230, readout=false, facet=(; linkyaxes=:none),
            config=(; axisY=(; labelLimit=0), legend=(; orient="top", labelLimit=0)))
    # One view at Vega-Lite's default 20 px bands, and one whose 30 px bands
    # already hold two lines.
    dots = data((; unit=regions, v=[0.4 + 0.07k for k in 1:13])) * mapping(:v => "Error", :unit => sorter(regions) => "") * visual(Scatter)
    specs = Dict(k => AlgebraOfVega._embed_spec(v) for (k, v) in [
        "mase" => mase, "dots" => dots, "roomy" => dots * config(height=13 * 30)])
    @test specs["mase"]["_aov"]["fitWidth"] == true
    @test specs["mase"]["spec"]["height"] == 230
    @test !haskey(specs["dots"], "height")
    fixture = replace(JSON.json(specs), "</" => "<\\/")
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div id='lines-column' style='width:360px'><figure style='margin:0'>" *
        html(vdraw(mase; id="lines")) * "</figure></div>" *
        "<script>window.AOV_LINES_SPECS=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_brokenlabels.js"), "aov-fit-width-brokenlabels-results"; min_checks=150)
end
