using TestItemRunner

# A fitted figure in a frame too narrow for it, a phone's or a narrow desktop
# column's, used to squeeze its plot to the 100 px floor and then scroll
# sideways: a legend beside the plot kept its width and ended up off-screen,
# long category or legend labels did the same, and a shrink that narrowed
# nothing (a legend entry wider than the frame) still dropped the plot to the
# floor (snag viewed-portfolio-6a804061, Portfolio's figures in a 311 px and a
# 281 px phone frame). Only when the figure would otherwise overflow, a side
# legend now moves above the plot and long labels break onto two lines; a
# shrink that gains nothing gives the plot its width back. An axis aspect sizes
# the plot's height from its width. Figures that fit are drawn as before
# (design decision `00dn89i`). A legend above or below the plot that reaches past
# the frame starts at the figure's left edge, and a horizontal axis title wider
# than its plot breaks into lines, before the frame scrolls (snag
# bottom-legend-an-fd567a78: a legend under a column of row names and a
# 93-character x title kept Portfolio's figures 49 and 190 px wider than a phone).
# The x title a row of facet panels shares, and a panel's label wider than its
# panel, break the same ways (snag on-a-phone-one-c-1e3eb131: a 72-character
# shared title and a 49-character panel label kept one of Portfolio's figures
# 414 px wide in a 336 px frame).
#
# Legends beside the plot also move above it before the plot would get
# narrower than Vega-Lite's 200 px default plot width for them, although the
# figure would fit with a narrower plot: a square map with a wide key drew
# 121 px wide in a 423 px frame and 330 px wide in a 383 px one (snag
# legend-beside-sq-8c1be884, decision `172xv1x`).
@testitem "a figure too wide for its frame moves its legend and breaks its labels before it scrolls" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    import Makie
    pts(n) = (; x=Float64.(1:n), y=Float64.([(i * 7) % 11 for i in 1:n]))
    schemes = ["Learned once, then fixed", "Fixed at the true value", "Partially centred", "Non-centred", "Centred"]
    side = data(merge(pts(10), (; scheme=[schemes[1 + i % 5] for i in 1:10]))) *
        mapping(:x => "Draw", :y => "Effect"; color=:scheme => "Parametrisation") * visual(Scatter) * config(height=160)
    legends3 = data(merge(pts(12), (; planet=["Planet $(1 + i % 4)" for i in 1:12],
            orbit=["Orbit kind $(1 + i % 3)" for i in 1:12], mass=Float64.(1:12)))) *
        mapping(:x => "Time", :y => "Drift"; color=:planet => "Planet", marker=:orbit => "Orbit", markersize=:mass => "Mass") *
        visual(Scatter) * config(height=160)
    top = config(config=(; legend=(; orient="top", columns=1)))
    long = "Learned once from the pilot data, then fixed (as in the post)"
    toplong = data(merge(pts(8), (; how=[isodd(i) ? long : "Refitted" for i in 1:8]))) *
        mapping(:x => "Basis function", :y => "Weight"; color=:how => "") * visual(Lines) * config(height=140) * top
    cats = ["Lignite, other units included", "Hard coal and coal products", "Natural gas from all sources",
        "Wind onshore", "Solar", "Hydro power and pumped storage"]
    categories = data((; source=cats, twh=[78.0, 36.0, 41.0, 99.0, 54.0, 21.0])) *
        mapping(:source => "", :twh => "Net generation (TWh)") * visual(BarPlot; direction=:x) * config(height=160)
    unbreakable = data(merge(pts(6), (; how=fill("Supercalifragilisticexpialidocious_learned_parameterisation", 6)))) *
        mapping(:x => "Draw", :y => "Weight"; color=:how => "") * visual(Lines) * config(height=120) * top
    method = ["M1: drop", "M3: censored", "M5: LLOQ/2"]
    colfacet = data((; t=repeat(Float64.(0:4), 3), c=Float64.(1:15), method=repeat(method, inner=5))) *
        mapping(:t => "Days after the dose", :c => "Concentration"; col=:method => "") * visual(Lines) * config(height=120)
    # A legend below a plot with a wide column of row names, and a horizontal
    # axis title wider than a phone's frame (snag bottom-legend-an-fd567a78,
    # Portfolio's wren-regimes and wren-loss).
    below = config(config=(; legend=(; orient="bottom", direction="vertical")))
    rownames = ["Length scale of the first latent field", "Amplitude of the seasonal component",
        "Observation noise standard deviation", "Correlation between the two outcomes"]
    regimes = ["Converged run, chains started from the moving coordinates of round one",
        "Stopped fit on the model as written, with its stored posterior draws",
        "Converged run, chains started with the scale values fitted before"]
    legendbelow = data((; name=repeat(rownames, 3), value=Float64.(1:12), regime=repeat(regimes, inner=4))) *
        mapping(:value => "Length scale over its bound", :name => ""; color=:regime => "") *
        visual(Scatter) * config(height=160) * below
    losstitle = "Loss of a latent value (log axis): 0 when it is standard normal and independent of the others"
    longtitle = data(pts(10)) * mapping(:x => losstitle, :y => "Share of the latent values") *
        visual(Scatter) * config(height=160)
    titlelegend = data(merge(pts(9), (; how=repeat(["The best diagonal rescaling", "The best dense fixed rescaling",
            "The moving coordinates"], 3)))) *
        mapping(:x => losstitle, :y => "Share of the latent values"; color=:how => "") *
        visual(Scatter) * config(height=160) * below
    aspect = data(pts(10)) * mapping(:x => "East", :y => "North") * visual(Scatter) * config(axis=(; aspect=1))
    half = data((; x=[0.0, 4.0, 10.0], y=[0.0, 5.0, 2.0])) * mapping(:x, :y) * visual(Scatter)
    bodies = ["Orbits of Saturn, Uranus and Neptune", "The unseen planet: posterior draws", "Sun", "Uranus",
        "Neptune, where Galle found it"]
    square = data((; x=[-30.0, 26.0, 0.0, 19.0, 25.0], y=[0.0, -17.0, 0.0, 5.0, -15.0], body=bodies)) *
        mapping(:x => "AU", :y => "AU"; color=:body => "") * visual(Scatter) * config(height=360, axis=(; aspect=1))
    doses = ["Low dose group", "High dose group"]
    facetlegend = data((; t=repeat(Float64.(0:4), 4), c=Float64.(1:20), method=repeat(method[1:2], inner=10),
            dose=repeat(doses, inner=5, outer=2))) *
        mapping(:t => "Days after the dose", :c => "Concentration"; color=:dose => "Dose", col=:method => "") *
        visual(Lines) * config(height=120)
    # A row of panels sharing one long x title, drawn once below them, with a
    # panel label wider than a phone's panel (snag on-a-phone-one-c-1e3eb131,
    # Portfolio's mtd-probability): after the panels reflowed to one column,
    # the title and then the label kept the figure wider than the frame.
    sharedtitle = "Largest accepted probability that the dose's DLT rate is 33% or more (%)"
    measures = ["Overall success (%)", "Trials recommending a dose above the true MTD (%)"]
    shared = data((; p=repeat(Float64.(5:10:95), 2), v=Float64.(1:20), measure=repeat(measures, inner=10))) *
        mapping(:p => sharedtitle, :v => "Percent"; col=:measure => sorter(measures) => "") *
        visual(Lines) * config(height=140)
    # Three panels under a longer shared title: they reflow to two columns
    # at 600 px, and the title then spans both.
    sharedtitle3 = "Share of the simulated trials whose recommended dose lies above the true maximum tolerated dose, in percent"
    shared3 = data((; p=repeat(Float64.(5:10:95), 3), v=Float64.(1:30), arm=repeat(["A", "B", "C"], inner=10))) *
        mapping(:p => sharedtitle3, :v => "Percent"; col=:arm => "") * visual(Lines) * config(height=120)
    specs = Dict(k => AlgebraOfVega._embed_spec(v) for (k, v) in [
        "shared" => shared, "shared3" => shared3,
        "square" => square, "facetlegend" => facetlegend,
        "side" => side, "legends3" => legends3, "toplong" => toplong, "categories" => categories,
        "unbreakable" => unbreakable, "legendbelow" => legendbelow, "longtitle" => longtitle,
        "titlelegend" => titlelegend,
        "authored" => side * config(config=(; legend=(; orient="right"))),
        "fits" => data(pts(10)) * mapping(:x => "Draw", :y => "Effect") * visual(Scatter) * config(height=120),
        "colfacet" => colfacet, "aspect" => aspect, "aspectcap" => aspect * config(height=200),
        "dataaspect" => half * config(axis=(; aspect=Makie.DataAspect())),
        "fixedaspect" => half * config(width=240, axis=(; aspect=Makie.AxisAspect(2)))])
    # The same figures without AoV's legend default, as a hand-written spec has none.
    for name in ("legendbelow", "titlelegend")
        raw = specs[name * "raw"] = deepcopy(specs[name])
        delete!(raw["config"]["legend"], "layout")
    end
    @test specs["dataaspect"]["_aov"]["aspect"] == "data"
    @test specs["fixedaspect"]["_aov"]["aspect"] == 2.0
    fixture = replace(JSON.json(specs), "</" => "<\\/")
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div style='display:grid;grid-template-columns:auto 1fr'>" *
        "<div id='remedy-column' style='width:281px'><figure style='margin:0'>" *
        html(vdraw(side; id="remedy")) * "</figure></div><div>other pane</div></div>" *
        "<script>window.AOV_REMEDY_SPECS=" * fixture * ";window.AOV_REMEDY_TEXTS=" *
        JSON.json((; losstitle, regimes, sharedtitle, sharedtitle3, measures)) * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_remedies.js"), "aov-fit-width-remedies-results"; min_checks=300)
end
