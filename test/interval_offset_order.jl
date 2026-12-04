using TestItemRunner

@testitem "interval offsets follow final colour order without sort conflicts" tags=[:translation, :tidybayes, :regression] begin
    using AlgebraOfVega, JSON

    # Non-alphabetical order and an absent category expose both ordering and
    # stable slots across sparse panels. These are synthetic data.
    order = ["z", "absent", "a", "m"]
    rows = [(; category=g, method=c, panel=p, value=10.0i + j,
              lo=10.0i - 2, hi=10.0i + 2, lo50=10.0i - 1, hi50=10.0i + 1,
              dodge=c == "z" ? "right" : "left")
            for p in ("P", "Q"), g in ("G", "H"), (i, c) in enumerate(["z", "a", "m"]), j in 0:2
            if !(p == "Q" && c == "a")]
    summary = filter(r -> mod(r.value, 10) == 0, rows)
    fixtures = Any[]
    units(spec) = let out = Dict[]
        AlgebraOfVega._foreach_mark_unit(u -> push!(out, u), spec)
        out
    end
    offsets(spec, ch) = [u["encoding"][ch] for u in units(spec) if haskey(get(u, "encoding", Dict()), ch)]
    function figure(kind, vertical; color=:method, dodge=nothing, facet=false)
        named = (; color, (facet ? (; col=:panel) : (;))...,
                 (isnothing(dodge) ? (;) : vertical ? (; dodge_x=dodge) : (; dodge_y=dodge))...)
        m = vertical ? mapping(:category, :value; named...) : mapping(:value; y=:category, named...)
        orientation = vertical ? :vertical : :horizontal
        a = kind == :precomputed ? pointinterval(; orientation, bands=[:lo=>:hi, :lo50=>:hi50], probs=[.95,.5]) :
            kind == :point ? pointinterval(; orientation, probs=[.95,.5]) :
            kind == :gradient ? gradient_interval(; orientation, probs=[.95,.5]) :
            dotinterval(; orientation, probs=[.95,.5])
        data(kind == :precomputed ? summary : rows) * m * a
    end
    function record(spec, vertical, kind, expected; field="method")
        @test !occursin("_aovIntervalOffset", JSON.json(spec))
        push!(fixtures, (; spec, vertical, expected, field, median=kind == :precomputed ? "value" : "__point__"))
    end
    for kind in (:point, :precomputed, :gradient, :dot), vertical in (false, true), facet in (false, true)
        # Dotinterval's separate dot/summary datasets currently do not render
        # through a facet; cover facets with the other interval emitters.
        kind == :dot && facet && continue
        ch = vertical ? "xOffset" : "yOffset"
        f = figure(kind, vertical; facet)
        # Both scale entry points finish after the scale override is applied.
        sc = scales(Color=(; categories=order))
        spec = to_vegalite(f, sc; interactive=false)
        @test spec == to_vegalite(f * config(scales=sc); interactive=false)
        @test all(e -> e["scale"]["domain"] == order, offsets(spec, ch))
        record(spec, vertical, kind, order)

        # No authored order: spell out the same ascending order on every layer.
        plain = to_vegalite(f; interactive=false)
        @test all(e -> e["sort"] == "ascending", offsets(plain, ch))
        record(plain, vertical, kind, ["a", "m", "z"])

        # A mapping's explicit sorter remains authoritative over Color.categories.
        sorted = to_vegalite(figure(kind, vertical; facet, color=:method=>sorter(["m", "z", "a"])), sc; interactive=false)
        @test all(e -> e["sort"] == ["m", "z", "a"] && !haskey(e, "scale"), offsets(sorted, ch))
        record(sorted, vertical, kind, ["m", "z", "a"])
    end
    for vertical in (false, true)
        ch = vertical ? "xOffset" : "yOffset"
        f = figure(:precomputed, vertical)
        sc = scales(Color=(; categories=order))
        for override in (Dict("sort"=>["a", "z", "m"]),
                         Dict("scale"=>Dict("domain"=>["m", "a", "z"])))
            authored = config(encoding=Dict(ch=>override))
            before = deepcopy(authored.properties)
            spec = to_vegalite(f * authored, sc; interactive=false)
            @test authored.properties == before
            @test all(e -> all(e[k] == v for (k,v) in override), offsets(spec, ch))
            expected = haskey(override, "sort") ? override["sort"] : override["scale"]["domain"]
            record(spec, vertical, :precomputed, expected)
        end
        # A complete raw colour encoding changes every layer, including the
        # median. Follow its final domain; positional scales still apply last.
        raw = config(encoding=(; color=(; field="method", type="nominal", scale=(; domain=["m", "z", "a"]))))
        record(to_vegalite(f * raw; interactive=false), vertical, :precomputed, ["m", "z", "a"])
        record(to_vegalite(f * raw, sc; interactive=false), vertical, :precomputed, order)

        # Null is an authored sort too, and an unrelated raw mark is not tagged.
        nullsort = to_vegalite(f * config(encoding=Dict(ch=>Dict("sort"=>nothing))), sc; interactive=false)
        @test all(e -> haskey(e, "sort") && isnothing(e["sort"]) && !haskey(e, "scale"), offsets(nullsort, ch))
        # Default domains are independent owned values, not aliases into colour
        # configuration or other expanded layers.
        owned = to_vegalite(f, sc; interactive=false)
        os = offsets(owned, ch)
        os[1]["scale"]["domain"][1] = "changed"
        @test os[end]["scale"]["domain"] == order
        @test units(owned)[1]["encoding"]["color"]["scale"]["domain"] == order

        # A separate dodge field has its own ascending or explicitly sorted order.
        for dodge in (:dodge, :dodge=>sorter(["right", "left"]))
            spec = to_vegalite(figure(:point, vertical; dodge), sc; interactive=false)
            expected = dodge isa Symbol ? ["left", "right"] : ["right", "left"]
            @test all(e -> !haskey(e, "scale"), offsets(spec, ch))
            record(spec, vertical, :point, expected; field="dodge")
        end

        # Per-summand raw overrides reach every expanded interval unit.
        other = data((; x=[1.0], y=[1.0])) * mapping(:x, :y) * visual(Scatter)
        spec = to_vegalite(f * config(encoding=Dict(ch=>Dict("sort"=>["m", "a", "z"]))) + other, sc; interactive=false)
        record(spec, vertical, :precomputed, ["m", "a", "z"])
    end
    # Independent concatenated panels retain their own final colour domains.
    f = figure(:point, true)
    stacked = to_vegalite(vconcat(f * config(scales=scales(Color=(; categories=order))),
                                 f * config(scales=scales(Color=(; categories=reverse(order))));
                                 linkxaxes=:none); interactive=false)
    for (panel, expected) in zip(stacked["vconcat"], (order, reverse(order)))
        @test all(e -> e["scale"]["domain"] == expected, offsets(panel, "xOffset"))
    end
    # Plain marks and raw dictionaries do not acquire interval defaults.
    plain = data(summary) * mapping(:category, :value; color=:method, dodge_x=:method) * visual(Scatter)
    @test !haskey(to_vegalite(plain; interactive=false)["encoding"]["xOffset"], "scale")
    raw = Dict{String,Any}("mark"=>"point", "encoding"=>Dict("xOffset"=>Dict("field"=>"method", "type"=>"nominal")))
    @test to_vegalite(raw) == raw

    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(fixtures))
            script = joinpath(@__DIR__, "interval_offset_order.js")
            vendor = joinpath(@__DIR__, "..", "vendor")
            results = JSON.parse(read(`$node $script $vendor $input`, String))
            @test length(results) == length(fixtures)
            for (index, result) in enumerate(results)
                @testset "rendered fixture $index" begin
                    @test isempty(result["warnings"])
                    @test result["points"] > 0
                    @test result["aligned"]
                    @test result["ordered"]
                    @test result["spaced"]
                    @test result["values_unchanged"]
                end
            end
        end
    end
end
