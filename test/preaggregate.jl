using TestItemRunner

@testitem "preaggregate preserves grouping types, values and ownership" tags=[:regression, :tidybayes] begin
    using AlgebraOfVega
    using Dates, Tables

    # Mixed key types and unsorted rows: keys still sort lexicographically,
    # quantiles keep their names and values, and no caller column is modified.
    rows = (; group=["b", "a", "b", "a"], x=Int16[2, 1, 2, 1], y=[8.0, 4.0, 6.0, 2.0])
    before = deepcopy(rows)
    for table in (rows, Tables.rowtable(rows))
        summary = preaggregate(table; group_keys=[:group, :x], probs=[0.25, 0.5, 0.75])
        @test summary == (; group=["a", "b"], x=Int16[1, 2], q25=[2.5, 6.5], median=[3.0, 7.0], q75=[3.5, 7.5])
        @test eltype(summary.group) === String
        @test eltype(summary.x) === Int16
        @test summary.group !== rows.group && summary.x !== rows.x
    end
    @test rows == before

    # One key, including lazy coordinates, symbols, and both calendar types.
    for x in (1:4, Float32[4, 2, 3, 1], [:d, :b, :c, :a],
              Date(2026, 1, 1) .+ Day.(0:3), DateTime(2026, 1, 1) .+ Hour.(0:3))
        summary = preaggregate((; x, y=[4.0, 2.0, 3.0, 1.0]); group_keys=[:x], probs=[0.5])
        @test eltype(summary.x) === eltype(x)
        @test summary.x == sort(collect(x))
        @test summary.median == [4.0, 2.0, 3.0, 1.0][sortperm(x)]
        empty_summary = preaggregate((; x=eltype(x)[], y=Float64[]); group_keys=[:x], probs=[0.5])
        @test eltype(empty_summary.x) === eltype(x)
        @test isempty(empty_summary.x) && isempty(empty_summary.median)
    end
    @test preaggregate((; y=[4.0, 2.0, 3.0, 1.0]); probs=[0.5]) == (; median=[2.5])
    @test preaggregate((; y=Float64[]); probs=[0.5]) == (; median=Float64[])
end

@testitem "preaggregate numeric and temporal keys keep their plot axes" tags=[:regression, :translation, :tidybayes] begin
    using AlgebraOfVega
    using Dates

    function x_types(spec)
        haskey(spec, "layer") && return unique(vcat(x_types.(spec["layer"])...))
        haskey(spec, "spec") && return x_types(spec["spec"])
        [spec["encoding"]["x"]["type"]]
    end
    for (x, expected) in (([1.0, 2.0], "quantitative"),
                          ([Date(2026, 1, 1), Date(2026, 1, 2)], "temporal"),
                          ([DateTime(2026, 1, 1), DateTime(2026, 1, 2)], "temporal"))
        for coordinates in (repeat(x; inner=2), eltype(x)[])
            ys = isempty(coordinates) ? Float64[] : [1.0, 3.0, 2.0, 4.0]
            summary = preaggregate((; x=coordinates, y=ys); group_keys=[:x], probs=[0.25, 0.5, 0.75])
            for term in (visual(Scatter), lineribbon(bands=[:q25 => :q75]), ribbon(bands=[:q25 => :q75]))
                spec = to_vegalite(data(summary) * mapping(:x, :median) * term)
                @test x_types(spec) == [expected]
            end
        end
    end
end
