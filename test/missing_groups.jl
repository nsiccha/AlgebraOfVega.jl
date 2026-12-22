using TestItemRunner

# A `missing` group is a group of its own, as Vega-Lite draws it, not an error:
# the grouping compared its keys with `==`, which is `missing` for such a key.
@testitem "summaries group rows whose group is missing" tags=[:translation, :regression] begin
    using AlgebraOfVega
    rows = (; x=repeat([1.0, 2.0], 9), y=collect(1.0:18.0), g=repeat(["a", missing, "b"], inner=6))
    values(vl) = reduce(vcat, [collect(rs) for rs in AlgebraOfVega._inline_row_sets(vl)])
    for analysis in (pointinterval(), lineribbon(), gradient_interval())
        vl = to_vegalite(data(rows) * mapping(:x, :y; color=:g) * analysis)
        @test Set(r["g"] for r in values(vl)) == Set(["a", "b", missing])
    end
    summary = AlgebraOfVega.preaggregate(rows; group_keys=[:g], probs=[0.5])
    @test isequal(summary.g, ["a", "b", missing])
    @test summary.median == [3.5, 15.5, 9.5]
end
