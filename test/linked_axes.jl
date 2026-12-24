using TestItemRunner

# `vdraw` knew only `:none` and `false`; any other value, a typing error
# included, was ignored and every panel shared the axis.

@testitem "config(facet=…) refuses a linking that the browser plot cannot draw" tags=[:translation, :regression] begin
    using AlgebraOfVega
    rows = (; x=[1, 2, 3, 4], y=[1.0, 20.0, 3.0, 40.0], g=["a", "a", "b", "b"])
    spec(; facet...) = data(rows) * mapping(:x, :y; col=:g) * visual(Scatter) * config(facet=(; facet...))
    message(f) = try f(); "" catch e; e isa ArgumentError ? e.msg : rethrow() end
    scale(; facet...) = get(get(to_vegalite(spec(; facet...)), "resolve", Dict()), "scale", Dict())
    for shared in (:all, true, nothing, AlgebraOfVega.automatic)
        @test isempty(scale(; linkxaxes=shared, linkyaxes=shared))
    end
    for own in (:none, false)
        @test scale(; linkxaxes=own) == Dict("x" => "independent") && scale(; linkyaxes=own) == Dict("y" => "independent")
    end
    for (key, value) in (:linkyaxes => :rowwise, :linkxaxes => :colwise, :linkxaxes => :minimal)
        refusal = message(() -> to_vegalite(spec(; key => value)))
        @test all(t -> occursin(t, refusal), ("$key=:$value", ":all", ":none", "sdraw"))
    end
    # A typing error, and the other axis' value, which AlgebraOfGraphics does not know either.
    for (key, value) in (:linkyaxes => :nonne, :linkyaxes => :colwise, :linkxaxes => "none")
        refusal = message(() -> to_vegalite(spec(; key => value)))
        @test occursin(repr(value), refusal) && !occursin("sdraw", refusal)
    end
end
