using TestItemRunner

# A row of facet panels whose columns are the author's, `col=` without `row=`
# or `layout=` with a fixed count, kept those columns where they did not fit
# its frame even at 100 px per panel, and the frame scrolled sideways (snag
# facet-panels-do-c5e27bab: eight of Portfolio's figures on a phone). Only
# where it would otherwise scroll, such a row now reflows into as many columns
# as fit, never more than it had, and a wider frame tries its own columns
# again. A figure that fits is drawn as before; a grid with rows keeps its
# grid (design decision `011uy8g`).
@testitem "a row of facet panels too wide for its frame reflows before it scrolls" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser, :facet] begin
    days = Float64.(0:8)
    curve(levels; groups=[""]) = (; t=repeat(days, length(levels) * length(groups)),
        c=[(exp(-0.3t) + 0.1g) * i for i in eachindex(levels) for g in eachindex(groups) for t in days],
        panel=repeat(levels, inner=length(days) * length(groups)),
        arm=repeat(groups, inner=length(days), outer=length(levels)))
    methods = ["M1: drop", "M3: censored", "M5: LLOQ/2"]
    doses = ["50 mg", "100 mg", "200 mg", "300 mg", "400 mg"]
    years = string.(2018:2025)
    stations = ["Schönthal, 450 m · +54.1 nats", "Fischbach bei Dahn, 220 m · +3.3 nats",
        "Bad Colberg, 315 m · +3.1 nats", "Zudar OT Maltzien, 3 m · +0.4 nats"]
    rules = repeat(["3+3", "BOIN"], outer=length(days) * 3)[1:length(days) * 3]
    # Two layers: Julia writes the operator facet (`facet` + `spec`) that
    # Portfolio's figures use; `enc3` below is the single-layer encoding facet.
    lines(levels, facet; groups=[""], color=(;), height=120) = data(curve(levels; groups)) *
        mapping(:t => "Days after the dose", :c => "Level"; facet..., color...) *
        (visual(Lines) + visual(Scatter)) * config(; height)
    col(levels) = (; col=:panel => sorter(levels) => "Panel")
    wrap(levels) = (; layout=:panel => sorter(levels) => "Panel")
    specs = Dict(k => AlgebraOfVega._embed_spec(v) for (k, v) in [
        "col3" => lines(methods, col(methods)),
        # The facet's own title hidden: one x title for all panels
        # (src/panel_labels.jl), carried by the facet header.
        "col3shared" => lines(methods, (; col=:panel => sorter(methods) => "")),
        "col5legend" => lines(doses, col(doses); groups=["Daily", "Twice daily"], color=(; color=:arm => "Arm")),
        "wrap2" => lines(stations, wrap(stations)) * config(columns=2),
        "wrap4" => lines(years, wrap(years)) * config(columns=4),
        # Per-panel y scale types: one view per panel, wrapped by a `concat`.
        "concat2" => lines(stations, wrap(stations)) *
            config(columns=2, scales=scales(Y=(; scale=Dict(stations[1] => log10)))),
        "fixed3" => lines(methods, col(methods)) * config(width=260),
        "grid" => data(merge(curve(methods), (; rule=rules))) *
            mapping(:t => "Days after the dose", :c => "Level"; col=:panel => sorter(methods) => "Panel", row=:rule => "Rule") *
            (visual(Lines) + visual(Scatter)) * config(height=80),
        "enc3" => data(curve(methods)) * mapping(:t => "Days after the dose", :c => "Level"; col=:panel => sorter(methods) => "Panel") *
            visual(Scatter) * config(height=120)])
    aov(vl) = get(vl, "_aov", Dict())
    # The shapes the runtime reflows, as Julia writes them.
    for k in ("col3", "col3shared", "col5legend", "fixed3")
        @test haskey(specs[k]["facet"], "column") && !haskey(specs[k]["facet"], "row")
    end
    for (k, n) in ("wrap2" => 2, "wrap4" => 4)
        @test specs[k]["columns"] == n && haskey(specs[k]["facet"], "field")
        @test !haskey(aov(specs[k]), "autoColumns")
    end
    @test specs["concat2"]["columns"] == 2 && length(specs["concat2"]["concat"]) == 4
    @test all(haskey(v, "_aovPanel") for v in specs["concat2"]["concat"])
    @test haskey(specs["enc3"]["encoding"], "column") && !haskey(specs["enc3"], "facet")
    @test specs["fixed3"]["spec"]["width"] == 260 && !haskey(aov(specs["fixed3"]), "fitWidth")
    @test haskey(specs["grid"]["facet"], "row") && haskey(specs["grid"]["facet"], "column")
    fixture = replace(JSON.json(specs), "</" => "<\\/")
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div id='reflow-column' style='width:980px'><figure style='margin:0'>" *
        html(vdraw(lines(methods, col(methods)); id="reflow")) * "</figure></div>" *
        "<script>window.AOV_REFLOW_SPECS=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_reflow.js"), "aov-fit-width-reflow-results"; min_checks=400)
end
