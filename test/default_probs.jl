using TestItemRunner

# Plots that name no `probs` show the same two intervals, 95 % and 50 %
# (user principle `consistent-intervals`, decision `1isurzu`).
@testitem "interval analyses draw 95 % and 50 % by default" tags=[:default_probs] begin
    using AlgebraOfVega
    draws = (; g=repeat(["a", "b"]; inner=101), x=repeat(1.0:2.0; inner=101),
        draw=repeat(1:101; outer=2), y=repeat(collect(0.0:100.0); outer=2))
    series = data(draws) * mapping(:x, :y; group=:draw)
    groups = data(draws) * mapping(:y; y=:g)
    @testset "$analysis" for analysis in (lineribbon, ribbon, pointinterval, gradient_interval, dotinterval)
        input = analysis in (lineribbon, ribbon) ? series : groups
        default = to_vegalite(input * analysis())
        @test default == to_vegalite(input * analysis(probs=[0.95, 0.5]))
        three = to_vegalite(input * analysis(probs=[0.95, 0.8, 0.5]))
        # The dot plot has a separate table and a nested layer for the intervals.
        for (spec, n) in ((default, 2), (three, 3))
            summary = analysis === dotinterval ? last(spec["layer"]) : spec
            @test count(l -> get(l, "_aovInterval", false), summary["layer"]) == n
            row = first(summary["data"]["values"])
            @test row["lo_0_95_"] ≈ 2.5
            @test row["hi_0_95_"] ≈ 97.5
            @test row["lo_0_5_"] ≈ 25
            @test row["hi_0_5_"] ≈ 75
            @test haskey(row, "lo_0_8_") == (n == 3)
        end
    end
    # The posterior-predictive overlay draws its ribbon with the defaults.
    obs = (; x=[1.0, 2.0], y=[50.0, 50.0])
    overlay = to_vegalite(ppc_overlay(obs, draws; x=:x, y=:y, group=:draw))
    @test overlay == to_vegalite(series * lineribbon(probs=[0.95, 0.5]) +
        data(obs) * mapping(:x, :y) * visual(Scatter; size=30))
    @test count(l -> l["mark"]["type"] == "area", overlay["layer"]) == 2
end
