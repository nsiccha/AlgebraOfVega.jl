using TestItemRunner

# `config(axis=(; aspect=…))`, AlgebraOfGraphics' axis aspect, reached Makie
# through `sdraw` but was dropped on the Vega-Lite path without a word (snag
# viewed-portfolio-6a804061: Portfolio's planet map set width = height = 360
# to get equal scales, and scrolled sideways on a phone). The lowering records
# it for the runtime (`_aov.aspect`), which sizes a plot's height from its
# width (test/fit_width_remedies.jl), and `vsave` sizes its file by it.
@testitem "axis aspect lowers for the browser and for files" tags=[:regression, :translation] begin
    using AlgebraOfVega
    import Makie
    const A = AlgebraOfVega
    pts = data((; x=[0.0, 4.0, 10.0], y=[0.0, 5.0, 2.0])) * mapping(:x, :y) * visual(Scatter)
    aov(spec) = to_vegalite(spec)["_aov"]
    @test aov(pts * config(axis=(; aspect=1)))["aspect"] === 1.0
    @test aov(pts * config(axis=(; aspect=Makie.AxisAspect(1.5))))["aspect"] === 1.5
    @test aov(pts * config(axis=(; aspect=Makie.DataAspect())))["aspect"] == "data"
    @test !haskey(get(to_vegalite(pts * config(axis=(; aspect=nothing))), "_aov", Dict()), "aspect")
    faceted = data((; x=[1.0, 2.0], y=[1.0, 2.0], p=["A", "B"])) * mapping(:x, :y; col=:p) * visual(Scatter)
    @test aov(faceted * config(axis=(; aspect=2)))["aspect"] === 2.0
    # The browser sizes the height; the embedded spec adds none.
    em = A._embed_spec(pts * config(width=360, axis=(; aspect=2)))
    @test em["width"] == 360 && !haskey(em, "height") && em["_aov"]["aspect"] === 2.0
    for bad in (0, -1, Inf, NaN, :square, "1")
        @test_throws ArgumentError to_vegalite(pts * config(axis=(; aspect=bad)))
    end
    # A file: the height follows the width, an authored or the default one.
    vs(spec) = A._vsave_aspect(to_vegalite(spec))
    @test (vs(pts * config(width=360, axis=(; aspect=2)))["width"], vs(pts * config(width=360, axis=(; aspect=2)))["height"]) == (360, 180)
    d = vs(pts * config(axis=(; aspect=1)))
    @test d["width"] == d["height"] == 200
    # An authored height caps it: the plot narrows instead.
    d = vs(pts * config(width=400, height=100, axis=(; aspect=1)))
    @test (d["width"], d["height"]) == (100, 100)
    # A facet's panels: an encoding facet's top-level size, a facet
    # operator's inner one.
    d = vs(faceted * config(axis=(; aspect=2)))
    @test (d["width"], d["height"]) == (200, 100)
    d = vs(data((; x=[1.0, 2.0], y=[1.0, 2.0], p=["A", "B"])) * mapping(:x, :y; col=:p) *
        (visual(Scatter) + visual(Lines)) * config(axis=(; aspect=2)))
    @test (d["spec"]["width"], d["spec"]["height"]) == (200, 100)
    # DataAspect: the ratio of the axis limits, else the height is left.
    d = vs(pts * config(axis=(; aspect=Makie.DataAspect(), limits=((0, 10), (0, 5)))))
    @test (d["width"], d["height"]) == (200, 100)
    @test !haskey(vs(pts * config(axis=(; aspect=Makie.DataAspect()))), "height")
    # The lowered spec is not written to.
    vl = to_vegalite(pts * config(axis=(; aspect=1)))
    A._vsave_aspect(vl)
    @test !haskey(vl, "height") && !haskey(vl, "width")
end
