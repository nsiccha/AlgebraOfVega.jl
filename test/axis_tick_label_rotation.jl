using TestItemRunner

# AoG's `config(axis=(; xticklabelrotation, yticklabelrotation))`, the tick labels'
# angle, reached Makie through `sdraw` but was dropped on the Vega-Lite path without
# a word, as was every `axis` key other than `limits`, `clamp` and `aspect` (snag
# aov-x-label-angl-ade320d5: SamplerPlayground's fit figure, groups "1" to "5" on a
# nominal x, read sideways under Vega-Lite's default 270°, and the page patched
# `labelAngle` into the lowered Dict). Makie's rotation is counter-clockwise in
# radians, Vega-Lite's `labelAngle` clockwise in degrees.
@testitem "tick label rotation lowers to every axis's labelAngle" tags=[:regression, :translation] begin
    using AlgebraOfVega
    const A = AlgebraOfVega
    # The reporter's figure: vertical intervals and observed points over groups on x,
    # from typed-empty tables a page fills by name.
    groups = data((; group=String[], q025=Float64[], q25=Float64[], q50=Float64[], q75=Float64[], q975=Float64[])) *
        mapping(:group => "Group", :q50 => "Count") *
        pointinterval(bands=[:q025 => :q975, :q25 => :q75], probs=[0.95, 0.5], orientation=:vertical) +
        data((; group=String[], count=Float64[])) * mapping(:group => "Group", :count => "Count") *
        visual(Scatter)
    angle(vl, ax="axisX") = get(get(get(vl, "config", Dict()), ax, Dict()), "labelAngle", nothing)
    # Without it, Vega-Lite's own default (270° on a nominal x) is left alone.
    @test isnothing(angle(to_vegalite(groups)))
    @test angle(to_vegalite(groups * config(axis=(; xticklabelrotation=0)))) === 0
    @test angle(to_vegalite(groups * config(axis=(; xticklabelrotation=π/4)))) === 315
    @test angle(to_vegalite(groups * config(axis=(; xticklabelrotation=π/2)))) === 270
    @test angle(to_vegalite(groups * config(axis=(; xticklabelrotation=-π/4)))) === 45
    @test angle(to_vegalite(groups * config(axis=(; yticklabelrotation=π/2))), "axisY") === 270
    @test isnothing(angle(to_vegalite(groups * config(axis=(; yticklabelrotation=π/2)))))
    # Beside the other axis keys, and composed from two config terms.
    vl = to_vegalite(groups * config(axis=(; limits=(nothing, (0, 10)))) * config(axis=(; xticklabelrotation=0)))
    @test angle(vl) === 0
    A._foreach_encoding(e -> @test(e["scale"]["domain"] == [0, 10]), vl, "y", A._reads_scale)
    # No encoding gets an axis of its own: the config reaches every x axis.
    A._foreach_encoding(vl, "x", A._reads_scale) do e
        @test !haskey(get(e, "axis", Dict()), "labelAngle")
    end
    # Facet panels share it, as Makie's attribute reaches every panel's axis.
    pts = data((; g=["1", "2", "3", "1"], v=[1.0, 2.0, 3.0, 4.0], p=["a", "a", "b", "b"])) *
        mapping(:g, :v; col=:p) * visual(Scatter)
    @test angle(to_vegalite(pts * config(axis=(; xticklabelrotation=0)))) === 0
    # An authored Vega-Lite angle wins: a raw `config(config=…)` …
    @test angle(to_vegalite(groups * config(axis=(; xticklabelrotation=0)) *
        config(config=(; axisX=(; labelAngle=45))))) == 45
    @test angle(to_vegalite(groups * config(config=(; axisX=(; labelAngle=45))) *
        config(axis=(; xticklabelrotation=0)))) == 45
    # … and an encoding's own axis, which Vega-Lite reads before the config.
    enc = to_vegalite(groups * config(axis=(; xticklabelrotation=0),
        encoding=(; x=(; axis=(; labelAngle=90)))))
    @test angle(enc) === 0
    A._foreach_encoding(e -> @test(e["axis"]["labelAngle"] == 90), enc, "x", A._reads_scale)
    # `vsave` and the embedded spec draw what `to_vegalite` writes.
    @test angle(A._embed_spec(groups * config(axis=(; xticklabelrotation=0)))) === 0
    # Makie's attribute is a number of radians.
    for bad in (:horizontal, "0", Inf, NaN, (0, 0))
        @test_throws ArgumentError to_vegalite(groups * config(axis=(; xticklabelrotation=bad)))
    end
    # `sdraw` hands the same value to Makie's `Axis`, unchanged.
    @test A._draw_kwargs(config(axis=(; xticklabelrotation=π/4))).axis == (; xticklabelrotation=π/4)
end

@testitem "an axis key the Vega-Lite path does not lower warns once" tags=[:regression, :translation] begin
    using AlgebraOfVega
    pts = data((; x=[1.0, 2.0], y=[1.0, 2.0])) * mapping(:x, :y) * visual(Scatter)
    @test_logs (:warn, r"axis attribute `xgridvisible`.*not lowered.*`sdraw` hands it to Makie's `Axis`") to_vegalite(
        pts * config(axis=(; xgridvisible=false)))
    # Lowered keys say nothing.
    @test_logs to_vegalite(pts * config(axis=(; limits=((0, 3), nothing), clamp=true, aspect=1,
        xticklabelrotation=0, yticklabelrotation=0)))
end

# A coloured ribbon's Intervals view puts x on evenly spaced slots and draws their
# labels level (src/ribbon_view.jl); an angle the figure gives its x axes reaches
# them instead.
@testitem "tick label rotation reaches a ribbon's interval slots" tags=[:regression, :translation, :ribbon] begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    const A = AlgebraOfVega
    doses = [10, 20, 30, 40, 50]
    rows = [(; dose=d, group=g, med=m, q025=m - 25, q975=m + 25)
            for g in ("A", "B", "C") for (d, m) in zip(doses, (20.0, 22.0, 25.0, 27.0, 30.0) .+ Dict("A" => 0, "B" => 5, "C" => -5)[g])]
    t = (; (c => [getproperty(r, c) for r in rows] for c in keys(first(rows)))...)
    sqrt_x = config(encoding=Dict("x" => Dict("scale" => Dict("type" => "sqrt"))))
    fig = data(t) * mapping(:dose, :med; color=:group) * lineribbon(bands=[:q025 => :q975]) * sqrt_x
    slot_angles(vl) = let out = Any[]
        A._each_encoded(vl) do d, _
            x = get(d["encoding"], "x", nothing)
            (isnothing(x) || get(x, "type", nothing) != "nominal") && return
            push!(out, get(get(x, "axis", Dict()), "labelAngle", nothing))
        end
        out
    end
    intervals(vl) = vl["_aov"]["ribbonView"]["view"] == "intervals" ? vl : vl["_aov"]["ribbonView"]["alt"]
    # Level by default, as before.
    @test 0 in slot_angles(intervals(to_vegalite(fig)))
    # The figure's angle instead.
    tilted = intervals(to_vegalite(fig * config(axis=(; xticklabelrotation=π/4))))
    @test tilted["config"]["axisX"]["labelAngle"] === 315
    @test !isempty(slot_angles(tilted)) && all(isnothing, slot_angles(tilted))
    raw = intervals(to_vegalite(fig * config(config=(; axisX=(; labelAngle=45)))))
    @test all(isnothing, slot_angles(raw))
end
