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

@testitem "dodged groups straddle each panel's own category labels" tags=[:translation, :facet, :regression] begin
    using AlgebraOfVega, JSON
    # Two categories in one panel, three in the other. The same 120 pixels
    # give the dodge a different amount of space in each panel.
    rows = [(; panel, category, method, value=i, lo=i-1, hi=i+1, lo50=i-0.5, hi50=i+0.5)
            for (panel, categories) in (("P", ["A", "B"]), ("Q", ["C", "D", "E"]))
            for category in categories for (i, method) in enumerate(["a", "b"])]
    fixtures = Any[]
    for vertical in (false, true)
        axis = vertical ? "x" : "y"
        offset = axis * "Offset"
        own = vertical ? (; linkxaxes=false) : (; linkyaxes=:none)
        other = vertical ? (; linkyaxes=:none) : (; linkxaxes=false)
        sized(n) = vertical ? config(width=n) : config(height=n)
        m = vertical ? mapping(:category, :value) : mapping(:value; y=:category)
        base = data(rows) * m * mapping(color=:method) * pointinterval(
            orientation=vertical ? :vertical : :horizontal, bands=[:lo=>:hi, :lo50=>:hi50],
            probs=[0.95, 0.5], point=:median)
        plot = base * mapping(layout=:panel) * config(columns=2)
        lower(p) = to_vegalite(p; interactive=false)
        local_scales = Dict(axis => "independent", offset => "independent")
        # A step per offset (including the default) needs the shared offset
        # domain outside the panel. A step per category needs its bandwidth.
        for (sizing, local_offset) in ((config(), false), (sized(Dict("step"=>18)), false),
                (sized(120), true), (sized(Dict("step"=>40, "for"=>"position")), true))
            spec = lower(plot * config(facet=own) * sizing)
            @test spec["resolve"]["scale"] == (local_offset ? local_scales : Dict(axis => "independent"))
            push!(fixtures, (; spec, vertical, expected=["a", "b"], field="method", median="value"))
        end
        authored = Dict(axis => "independent", offset => "shared")
        @test lower(plot * sized(120) * config(resolve=Dict("scale"=>authored)))["resolve"]["scale"] == authored
        @test !haskey(lower(plot * sized(120) * config(facet=other))["resolve"]["scale"], offset)
        flat = lower(base * sized(120) * config(facet=own))
        @test !haskey(flat, "resolve")
        @test flat["_aovFacetResolve"]["scale"] == local_scales
        if !vertical
            aspect = lower(plot * config(facet=own, axis=(; aspect=2)))
            @test AlgebraOfVega._embed_spec(aspect)["resolve"]["scale"] == local_scales
            @test AlgebraOfVega._vsave_aspect(aspect)["resolve"]["scale"] == local_scales
            @test aspect["resolve"]["scale"] == Dict(axis => "independent")
        end
    end
    # A single view with an explicit dodge. Fitting the width changes the
    # sizing rule of the embed only, even when it came from a dictionary.
    bars = data(rows) * mapping(:category, :value; dodge_x=:method, col=:panel) * visual(BarPlot)
    vl = to_vegalite(bars * config(facet=(; linkxaxes=:none)))
    @test AlgebraOfVega._embed_spec(vl)["resolve"]["scale"]["xOffset"] == "independent"
    @test vl["resolve"]["scale"] == Dict("x" => "independent")
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, AlgebraOfVega._vl_json(fixtures))
            script = joinpath(@__DIR__, "interval_offset_order.js")
            drawn = JSON.parse(read(`$node $script $(AlgebraOfVega.vega_vendor_dir()) $input`, String))
            @test length(drawn) == length(fixtures)
            for d in drawn
                @test isempty(d["warnings"])
                @test d["points"] == 10
                @test d["aligned"] && d["ordered"] && d["spaced"]
                @test d["centered"]
            end
        end
    end
end
