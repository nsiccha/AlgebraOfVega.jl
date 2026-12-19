using TestItemRunner

# A page rule that limits a canvas or svg box (`canvas, svg { max-width: 100% }`,
# as CSS resets and card styles write it) outranked the width Vega writes on its
# drawing: the box stopped at the frame, Vega drew the whole figure into it,
# squeezed, and the fit, which measures that box, found nothing to narrow
# (snag render-portfolio-7f2798e5: Portfolio's card rule `.pf-card canvas
# { max-width: 100% }` left a 478 px figure squeezed into a 455 px box). The
# figure is Portfolio's card 11a chart, drawn twice side by side: in a column
# under that rule and in a plain one. Both must be drawn alike.
@testitem "a page rule that limits canvas or svg boxes does not squeeze or unfit a figure" setup=[AoVChrome, AoVFitWidthBrowser] tags=[:regression, :browser] begin
    D, M, S = "How far the examiner truly is from average", "Method", "Examiners flagged (%)"
    spans = ["None", "< 0.1", "0.1–0.2", "0.2–0.3", "0.3–0.5", "≥ 0.5"]
    methods = ["Joint model", "Paper, strict cutoff"]
    shares = [0.3, 4.0, 21.0, 47.0, 78.0, 100.0, 80.0, 84.0, 88.0, 91.0, 95.0, 99.0]
    table = [(; Symbol(D) => d, Symbol(M) => m, Symbol(S) => shares[6(j - 1) + i])
        for (j, m) in enumerate(methods) for (i, d) in enumerate(spans)]
    labels = [(; t..., :Label => string(t[Symbol(S)], "%")) for t in table if t[Symbol(D)] == spans[1]]
    lines = [t for t in table if t[Symbol(D)] != spans[1]]
    x = Symbol(D) => sorter(spans)
    figure = data(lines) * mapping(x, Symbol(S); color=Symbol(M)) * visual(Lines; linewidth=2) +
        data(table) * mapping(x, Symbol(S); color=Symbol(M), marker=Symbol(M)) * visual(Scatter; markersize=9) +
        data(labels) * mapping(x, Symbol(S); text=:Label) *
            visual(AlgebraOfVega.PlotTypes.Text; align="left", baseline="bottom", dx=7, dy=-3, fontSize=12)
    figure = figure * config(height=200, encoding=(; x=(; axis=(; labelAngle=0))),
        config=(; legend=(; orient="top", title=nothing)), scales=scales(Y=(; domain=[0.0, 100.0], nice=false)))
    fixture = replace(JSON.json((; spec=AlgebraOfVega._embed_spec(figure))), "</" => "<\\/")
    column(id, cls) = "<div class='column $cls'><figure style='margin:0'>" * html(vdraw(figure; id)) * "</figure></div>"
    body = "<style>body{margin:0;font:16px sans-serif}.column{width:455px;display:flex;flex-direction:column}" *
        ".column figure{min-width:0;max-width:100%}.clamp canvas,.clamp svg{max-width:100%}</style>" *
        column("pc-clamped", "clamp") * column("pc-plain", "plain") *
        "<script>window.AOV_PAGE_CSS=" * fixture * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "fit_width_page_css.js"), "aov-fit-width-page-css-results"; min_checks=60)
end
