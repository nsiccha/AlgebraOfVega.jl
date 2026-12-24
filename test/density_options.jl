using TestItemRunner

# `vdraw` drew every `density()` with Vega's automatic settings, whatever the
# call asked for, and said nothing; `sdraw` passes the options on.
@testitem "vdraw draws a density() with the options it is given" tags=[:translation, :regression] begin
    using AlgebraOfVega
    import GLM
    t = (; v=[0.0, 0.5, 1.0, 1.5, 2.0, 10.0, 11.0, 13.0], g=[fill("a", 5); fill("b", 3)])
    fig(options; kw...) = to_vegalite(data(t) * mapping(:v; kw...) * density(; options...))
    transform(options; kw...) = only(fig(options; kw...)["transform"])
    rows(vl) = vl["data"]["values"]
    of(vl, g) = [r for r in rows(vl) if r["g"] == g]
    # The curve itself: a normal kernel of width h around every value.
    curve(vs, h, x) = sum(exp(-((x - v) / h)^2 / 2) for v in vs) / (length(vs) * h * sqrt(2π))
    a, b = t.v[1:5], t.v[6:8]

    # Nothing given: Vega's own settings.
    @test transform((;)) == Dict("density" => "v", "as" => ["val", "dens"])
    # Vega draws `steps + 1` points.
    @test transform((; bandwidth=0.3, npoints=50, datalimits=(-1, 20))) == Dict("density" => "v",
        "as" => ["val", "dens"], "bandwidth" => 0.3, "steps" => 49, "extent" => [-1, 20])
    @test transform((; datalimits=((-1, 20),)))["extent"] == [-1, 20]
    @test transform((; kernel=GLM.Normal); color=:g) == transform((;); color=:g)

    # Panels, whose curves Julia computes.
    for channel in (:col, :row, :layout)
        vl = fig((; bandwidth=0.3, npoints=50, datalimits=(-1, 20)); channel => :g)
        for (g, vs) in (("a", a), ("b", b))
            @test [r["val"] for r in of(vl, g)] ≈ range(-1, 20; length=50)
            @test [r["dens"] for r in of(vl, g)] ≈ [curve(vs, 0.3, x) for x in range(-1, 20; length=50)]
        end
    end
    # A function of the values applies group by group, in one panel too.
    wider(v) = (minimum(v) - 1, maximum(v) + 1)
    for vl in (fig((; datalimits=wider); color=:g), fig((; datalimits=wider); col=:g))
        @test [extrema(r["val"] for r in of(vl, g)) for g in ("a", "b")] == [(-1.0, 3.0), (9.0, 14.0)]
    end
    @test_throws "datalimits" to_vegalite(data(by_url(t, "/rows.json")) * mapping(:v) * density(datalimits=wider))
    @test_throws "datalimits" to_vegalite(data(t) * mapping(:v) * density(datalimits=wider) * config(frame=:g))

    # Upright curves.
    for vl in (fig((; direction=:y); color=:g), fig((; direction=:y); col=:g)["spec"])
        enc = vl["encoding"]
        @test (enc["y"]["field"], enc["x"]["field"], vl["mark"]["orient"]) == ("val", "dens", "horizontal")
        @test enc["x"]["stack"] === nothing && !haskey(enc["y"], "stack")
    end
    @test fig((; direction=:x)) == fig((;))

    # What the browser cannot draw is refused, with the way out.
    refusal(f) = try f(); "" catch e; e isa ArgumentError ? sprint(showerror, e) : rethrow() end
    @test all(occursin(refusal(() -> fig((; kernel=GLM.Uniform)))), ("kernel", "sdraw"))
    @test all(occursin(refusal(() -> fig((; direction=:y); y=:g))), ("direction", "sdraw"))
    for bad in ((; direction=:up), (; bandwidth=0), (; bandwidth=-1.0), (; npoints=1), (; datalimits=(3, 3)))
        @test contains(refusal(() -> fig(bad)), string(only(keys(bad))))
        @test contains(refusal(() -> fig(bad; col=:g)), string(only(keys(bad))))
    end
end

@testitem "a density() in panels leaves out values it cannot use" tags=[:translation, :regression] begin
    using AlgebraOfVega
    t = (; v=[0.0, 1.0, 2.0, 5.0, missing, 7.0, NaN, Inf], g=["a", "a", "a", "b", "b", "b", "a", "b"])
    kept = (; v=[0.0, 1.0, 2.0, 5.0, 7.0], g=["a", "a", "a", "b", "b"])
    vl(t) = to_vegalite(data(t) * mapping(:v; col=:g) * density())
    @test vl(t) == vl(kept)
end
