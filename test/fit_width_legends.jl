using TestItemRunner

# A top or bottom symbol legend stands in one row however many entries it has,
# and it does not narrow with the plot. A fitted plot whose legend row was wider
# than its column took the overshoot out of the plot instead: the correction
# gained nothing and drew the plot at its 100 px floor with the row still past
# the frame (snag `zaehlstellenbaye-e4d1f251`: ZaehlstellenBayes' "Gruppen im
# Netz" map, seven groups, a 405 px column). The legend now wraps its entries
# into as many columns as fit, and the plot keeps the column's width.
@testitem "a top or bottom legend wider than its column wraps instead of shrinking the plot" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser, :geoshape] begin
    district(x0, y0) = Dict{String,Any}("type" => "Polygon", "coordinates" =>
        [[[x0, y0], [x0, y0 + 1], [x0 + 1, y0 + 1], [x0 + 1, y0], [x0, y0]]])
    ags = [string(i; pad=5) for i in 1:12]
    geojson = Dict{String,Any}("type" => "FeatureCollection", "features" => [
        Dict{String,Any}("type" => "Feature", "properties" => Dict{String,Any}("ags" => a),
            "geometry" => district(9.0 + (i - 1) % 3, 47.0 + (i - 1) ÷ 3)) for (i, a) in enumerate(ags)])
    groups = ["Gruppe $g" for g in 1:7]
    n = 155
    points = (; lon=[9.05 + 2.9 * ((i * 37) % 100) / 100 for i in 1:n],
        lat=[47.05 + 3.9 * ((i * 61) % 100) / 100 for i in 1:n], gruppe=[groups[1 + i % 7] for i in 1:n])
    top = config(config=(; legend=(; orient="top")))
    # The reported figure: districts under points coloured by group.
    map = (data((; ags)) * mapping(:ags) * geoshape(geojson; projection=:mercator) *
           visual(; color="#e8e8e8", stroke="white", strokeWidth=0.6) +
           data(points) * mapping(:lon, :lat; color=:gruppe => "Gruppe") * visual(Scatter; markersize=7)) *
          config(height=480) * top
    scatter(k) = data((; x=Float64.(1:k), y=Float64.(1:k), group=["Group $g" for g in 1:k])) *
        mapping(:x, :y; color=:group => "Group") * visual(Scatter) * config(height=160)
    specs = Dict(
        "map" => AlgebraOfVega._embed_spec(map),
        "bottom" => AlgebraOfVega._embed_spec(scatter(9) * config(config=(; legend=(; orient="bottom")))),
        # Fits in one row: drawn once, as before.
        "few" => AlgebraOfVega._embed_spec(scatter(3) * top),
        # An authored column count is kept.
        "authored" => AlgebraOfVega._embed_spec(scatter(9) * config(config=(; legend=(; orient="top", columns=2)))),
        # A legend beside the plot still narrows it.
        "right" => AlgebraOfVega._embed_spec(scatter(9)))
    more = [(; x=Float64(i), y=Float64(i), group="Group $i") for i in 1:9]
    fixture = replace(JSON.json((; specs, groups, more)), "</" => "<\\/")
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div style='display:grid;grid-template-columns:auto 1fr'>" *
        "<div id='legend-column' style='width:405px'><figure style='margin:0'>" *
        html(vdraw(map; id="legends")) * "</figure></div><div>other pane</div></div>" *
        "<script>window.AOV_LEGENDS=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_legends.js"), "aov-fit-width-legends-results"; min_checks=120)
end
