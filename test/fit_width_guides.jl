using TestItemRunner

# A fitted single view used to clip guides inside its fit-x canvas, so the
# runtime measured no overflow. A right legend could also consume the entire
# plot area. Exercise the padded bounds, not only the drawing element's width.
@testitem "single views keep complete guides and a readable plot area" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    title = "Effective observations per thousand evaluations, slowest component"
    groups = ["Original coordinates", "Each component independently", "Shared coordinates"]
    labels = ["First group with a long descriptive label", "Second group with a long descriptive label", "Third group"]
    table = (; x=[1.0, 3.0, 10.0], y=labels, group=groups)
    single = data(table) * mapping(:x => title, :y => ""; color=:group => "Coordinates") * visual(Scatter)
    top = single * config(height=160, config=(; legend=(; orient="top", direction="horizontal")))
    right = single * config(height=160, config=(; legend=(; orient="right")))
    line = data((; x=[1.0, 2.0, 3.0], y=[1.0, 3.0, 2.0])) * mapping(:x => title, :y => "Value") *
        visual(Lines) * config(height=160)
    specs = Dict("top" => AlgebraOfVega._embed_spec(top), "right" => AlgebraOfVega._embed_spec(right),
        "line" => AlgebraOfVega._embed_spec(line),
        "end" => AlgebraOfVega._embed_spec(line * config(config=(; axisX=(; titleAnchor="end")))),
        "fixed" => AlgebraOfVega._embed_spec(line; width=180, fit_width=false),
        "capped" => AlgebraOfVega._embed_spec(line * config(max_width=420)))
    # A direct runtime caller need not carry AoV metadata. Old saved specs may
    # still say fit-x; the same full-bounds repair must cover them too.
    bare = deepcopy(specs["line"])
    pop!(bare, "_aov", nothing)
    bare["autosize"] = Dict("type" => "fit-x", "contains" => "padding")
    specs["bare"] = bare
    fixture = replace(JSON.json((; specs, title, groups)), "</" => "<\\/")
    body = "<style>body{margin:0;font:16px sans-serif}</style>" *
        "<div id='guide-column' style='width:478px'><figure style='margin:0'>" *
        html(vdraw(top; id="guide")) * "</figure></div>" *
        "<script>window.AOV_GUIDES=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_guides.js"), "aov-fit-width-guides-results"; min_checks=180)
end
