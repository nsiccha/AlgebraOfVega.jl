using TestItemRunner

# A container-sized figure whose rows change while its container is `display: none`
# (a `hidden` sibling div, an inactive tab) is fitted to its frame once shown
# again, with its legend inside the figure, and revealing a hidden plot does not
# re-embed synchronously inside its ResizeObserver callback (which mutated the
# observed container's height mid-delivery and fired a Chrome `ResizeObserver
# loop completed with undelivered notifications` error event). Previously, a
# data relayout while hidden ran `_fitCorrection` on a drawing whose
# `clientWidth` was 0: that read as a `-budget` shortfall and widened a
# previously shrunk plot back to its uncorrected `computed` width (pushing its
# continuous colour legend off the right edge once shown), or silently missed a
# new overflow (snag hidden-geoshape-50930aa6).
@testitem "plots updated while hidden fit their frame once shown" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    # Three rectangular regions in GeoJSON (clockwise rings), matching
    # OutbreakNow's three-layer typed-empty geoshape choropleth with named
    # tables `context`, `fill`, `selected` and a continuous colour legend.
    box(x0, y0, x1, y1) = [[[x0, y0], [x0, y1], [x1, y1], [x1, y0], [x0, y0]]]
    geo = Dict{String,Any}(
        "type" => "FeatureCollection",
        "features" => [
            Dict("type" => "Feature", "properties" => Dict("geokey" => "A"),
                "geometry" => Dict("type" => "Polygon", "coordinates" => box(28.0, -1.0, 30.0, 0.5))),
            Dict("type" => "Feature", "properties" => Dict("geokey" => "B"),
                "geometry" => Dict("type" => "Polygon", "coordinates" => box(28.0, 0.5, 30.0, 2.0))),
            Dict("type" => "Feature", "properties" => Dict("geokey" => "C"),
                "geometry" => Dict("type" => "Polygon", "coordinates" => box(28.0, 2.0, 30.0, 3.5))),
        ],
    )
    T(; kw...) = NamedTuple(kw)
    function map_spec(label, colour)
        context = data(T(ckey=String[]); name="context") * mapping(:ckey) *
            geoshape(geo; key=:ckey => :geokey, projection=:mercator) *
            visual(; fill=nothing, stroke=:ink, strokeWidth=0.6)
        fill = data(T(geokey=String[], id=String[], value=Float64[]); name="fill") *
            mapping(:geokey; color=:value => label) *
            geoshape(geo; key=:geokey) * visual(; stroke=:ink, strokeWidth=0.3)
        selected = data(T(skey=String[]); name="selected") * mapping(:skey) *
            geoshape(geo; key=:skey => :geokey) *
            visual(; fill=nothing, stroke=:ink, strokeWidth=3)
        (context + fill + selected) * config(height=360, scales=scales(Color=colour))
    end

    rt_spec = AlgebraOfVega._embed_spec(map_spec("Latest Rt (median)", (; mid=1.0)))
    cases_spec = AlgebraOfVega._embed_spec(map_spec("Confirmed cases, last 21 days", (; colormap=:yelloworangered)))

    # A layered scatter+lines plot whose y-axis labels widen while hidden,
    # and a single-view plot with a continuous colour legend whose rows change
    # while hidden.
    layered_empty = data((; x=Float64[], y=Float64[], g=String[]); name="pts") *
        mapping(:x => "Day", :y => "Reported cases"; color=:g => "Series name") *
        (visual(Lines) + visual(Scatter)) * config(height=180)
    single_empty = data((; x=Float64[], y=Float64[], v=Float64[]); name="pts") *
        mapping(:x => "Day", :y => "Value"; color=:v => "Latest Rt (median)") *
        visual(Scatter) * config(height=180)

    fixture = replace(JSON.json((;
        rt=rt_spec,
        cases=cases_spec,
        layered=AlgebraOfVega._embed_spec(layered_empty),
        single=AlgebraOfVega._embed_spec(single_empty),
    )), "</" => "<\\/")

    holder(id; hidden=false) = "<div id='wrap-$id'" * (hidden ? " hidden" : "") *
        "><div class='aov-plot-area'><div id='$id'></div></div></div>"
    body = "<style>body{margin:0;font:16px sans-serif}.col{width:900px}</style>" *
        "<div class='col'>" *
        holder("hu-rt") *
        holder("hu-cases"; hidden=true) *
        holder("hu-rt-fresh") *
        holder("hu-layered") *
        holder("hu-single") *
        "</div><script>window.AOV_HIDDEN_UPDATE=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_hidden_update.js"),
        "aov-fit-width-hidden-update-results"; min_checks=60)
end
