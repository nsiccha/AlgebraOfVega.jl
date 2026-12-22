using TestItemRunner

# Every interval analysis draws one rule per band. The gradient's opacity ramp
# asked `range` for one step between two ends, so a single band threw
# "endpoints differ".
@testitem "an interval analysis draws any number of bands" tags=[:translation, :regression] begin
    using AlgebraOfVega
    draws = (; v=[(1.0:10.0); (3.0:12.0)], g=repeat(["a", "b"], inner=10))
    function rules(analysis)
        marks = Any[]
        AlgebraOfVega._foreach_mark_unit(to_vegalite(data(draws) * mapping(:v; y=:g) * analysis)) do unit
            AlgebraOfVega._layer_mark_type(unit) == "rule" && push!(marks, unit)
        end
        marks
    end
    for analysis in (pointinterval, gradient_interval, dotinterval), probs in ([0.9], [0.95, 0.5], [0.99, 0.9, 0.5])
        @test length(rules(analysis(; probs))) == length(probs)
    end
    # A lone band looks like the narrowest of several.
    alone, several = only(rules(gradient_interval(probs=[0.9]))), last(rules(gradient_interval(probs=[0.95, 0.5])))
    @test alone["encoding"]["opacity"] == several["encoding"]["opacity"] == Dict("value" => 0.7)
    @test alone["mark"]["strokeWidth"] == several["mark"]["strokeWidth"]
end
