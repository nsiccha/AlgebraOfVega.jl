using TestItemRunner

# `smooth()`, and `linear()` with a band, are drawn from rows computed in Julia. When a reader
# regroups the points in the channel picker, or the page changes the rows, the
# browser fits the line itself and the band goes: neither may stay where the
# old rows put it.
@testitem "a computed fit follows picks and live rows" setup=[AoVChrome] tags=[:browser, :auto_remap, :incremental, :regression] begin
    using AlgebraOfVega, JSON
    include(joinpath(@__DIR__, "browser_checks.jl"))
    rows = [(; x, z=20.0 - x / 2, y=x + sin(3x) + (g == "a" ? 0.0 : 4.0) + (p == "u" ? 0.0 : 9.0), g, p)
            for g in ["a", "b"] for p in ["u", "v"] for x in 1.0:12.0]
    xy(; kw...) = data(rows) * mapping(:x, :y; kw...)
    size = config(width=260, height=160)
    figures = (alone=xy() * smooth() * size, both=xy(; color=:g) * (visual(Scatter) + smooth()) * size,
        facet=xy(; color=:g, col=:p) * (visual(Scatter) + smooth()) * size,
        pooled=let d = data(rows)
            (d * mapping(:x, :y) * smooth() + d * mapping(:x, :y; color=:g) * visual(Scatter)) * size
        end, coloured=xy(; color=:g) * smooth() * size,
        linear=xy(; color=:g) * (visual(Scatter) + linear(interval=:confidence)) * size,
        stack=vconcat(xy() * smooth() * size, xy(; color=:g) * smooth() * size),
        other=(data(rows) * mapping(:x, :y) * visual(Scatter) +
            data((; x=1.0:9.0, y=[3.0, 1, 4, 1, 5, 9, 2, 6, 5])) * mapping(:x, :y) * smooth()) * size)
    body = join("<div style='width:700px'>$(html(vdraw(fig; id="sm-$name")))</div>" for (name, fig) in pairs(figures)) *
        "<script>window.AOV_SPEC = $(JSON.json(to_vegalite(figures.alone)));</script>"
    browser_checks(body, joinpath(@__DIR__, "smooth_refit.js"), "aov-smooth-results"; min_checks=42, budget=30000)
end
