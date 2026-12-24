using TestItemRunner

# In `vdraw` the line of `smooth()` was Vega-Lite's and the band a weighted mean
# over a window of the x range, so where y bends or the points lie unevenly the
# band missed the line. Both now come from Loess.jl, as in `sdraw`.

@testitem "vdraw and sdraw draw the same smooth() line and band" tags=[:translation, :static, :regression] begin
    using AlgebraOfVega, Random
    import AlgebraOfGraphics as AoG, Makie
    rng, n = Xoshiro(20261224), 90
    # Uneven x, and a steep bend where the old band lay beside the line.
    x = 100 .+ 40 .* sort(rand(rng, n)) .^ 3
    t = (; x, y=5 .* tanh.(x .- 105) .+ 0.3 .* randn(rng, n), g=rand(rng, ["a", "b"], n))
    for kw in ((;), (; span=0.4, degree=1, npoints=50, level=0.8)), g in ("a", "b")
        own = (; x=t.x[t.g .== g], y=t.y[t.g .== g])
        drawn = AoG.ProcessedLayers(AoG.data(own) * AoG.mapping(:x, :y) * AoG.smooth(; kw...)).layers
        line = only(l for l in drawn if l.plottype == Makie.Lines).positional
        band = only(l for l in drawn if l.plottype == Makie.Band).positional
        vl = to_vegalite(data(t) * mapping(:x, :y; color=:g) * smooth(; kw...))
        # Written once: the line refers to the band's table.
        @test vl["layer"][2]["data"] == Dict("name" => vl["layer"][1]["data"]["name"])
        rows = filter(r -> r["g"] == g, vl["layer"][1]["data"]["values"])
        @test length(rows) == get(kw, :npoints, 200)
        for (key, expected) in (("x", line[1]), ("y_hat", line[2]), ("y_lo", band[2]), ("y_hi", band[3]))
            @test [r[key] for r in rows] ≈ first(expected)
        end
        @test all(r -> r["y_lo"] < r["y_hat"] < r["y_hi"], rows)
    end
    # Without a band, the same line.
    line_only = only(to_vegalite(data(t) * mapping(:x, :y) * smooth(interval=nothing))["layer"])
    with_band = to_vegalite(data(t) * mapping(:x, :y) * smooth())["layer"][1]
    @test [(r["x"], r["y_hat"]) for r in line_only["data"]["values"]] == [(r["x"], r["y_hat"]) for r in with_band["data"]["values"]]
    @test !haskey(first(line_only["data"]["values"]), "y_lo")
end

@testitem "smooth() leaves out unknown values, and the band of a group too small for one" tags=[:translation, :regression] begin
    using AlgebraOfVega
    fit = AlgebraOfVega.compute_smooth_fit
    x, y = collect(1.0:12.0), [2.0, 3, 1, 4, 4, 5, 3, 6, 5, 7, 8, 6]
    gaps = fit([x; missing; 3.5; NaN; 4.5; Inf], [y; 1.0; missing; 1.0; NaN; 2.0])
    @test gaps == fit(x, y)
    @test isempty(fit([missing, NaN], [1.0, 2.0]))
    @test fit(1:12, Int.(y)) == fit(x, y)
    # As many parameters as points: the curve passes through them, and nothing
    # is left to estimate their scatter from.
    for n in 1:3
        rows = fit(x[1:n], y[1:n])
        @test first(rows)["y_hat"] ≈ y[1] && all(r -> isnothing(r["y_lo"]) && isnothing(r["y_hi"]), rows)
    end
    @test_throws ArgumentError fit(x, y; npoints=1)
    # A figure draws such a group beside the others.
    t = (; x=[x; 1.0; 2.0], y=[y; 5.0; 6.0], g=[fill("many", 12); "two"; "two"])
    rows = to_vegalite(data(t) * mapping(:x, :y; color=:g) * smooth())["layer"][1]["data"]["values"]
    @test Set(r["g"] for r in rows if !isnothing(r["y_lo"])) == Set(["many"])
    @test Set(r["g"] for r in rows) == Set(["many", "two"])
end

# The browser cannot run Loess.jl. Where it chooses the rows of the fit, it fits
# the line itself, and there is no band to draw in the wrong place.
@testitem "the browser fits a smooth() whose rows it chooses" tags=[:translation, :frame, :facet, :regression] begin
    using AlgebraOfVega, JSON
    rows = [(; x, y=x + sin(3x) + (g == "a" ? 0.0 : 2.0) + k, g, k) for g in ["a", "b"] for k in 1:2 for x in 1.0:12.0]
    xy(t=rows; kw...) = data(t) * mapping(:x, :y; kw...)
    function smooths(vl)
        out = Any[]
        AlgebraOfVega._foreach_mark_unit(u -> haskey(u, "_aovSmooth") && push!(out, u), vl)
        out
    end
    lines(vl) = (out = Any[]; AlgebraOfVega._foreach_mark_unit(u -> occursin("\"loess\"", JSON.json(get(u, "transform", []))) && push!(out, u), vl); out)
    points = visual(Scatter)
    for fig in (xy() * smooth(), xy(; color=:g) * (points + smooth()), xy(; col=:g) * smooth(), xy(; col=:g) * (points + smooth()),
            xy(by_url(rows, "/rows.json")) * (points + smooth()), data(rows; name="pts") * mapping(:x, :y) * (points + smooth()))
        vl = to_vegalite(fig)
        @test length(smooths(vl)) == 2 && isempty(lines(vl))
        @test vl["_aov"]["intervals"]
    end
    late = config(transform=Any[Dict("filter" => "datum.x > 3")])
    chosen = [xy() * smooth() * config(frame=:k), xy() * smooth() * late + xy() * points, xy() * smooth() * late,
        xy(; color=:g) * (points + smooth()) * late, xy() * smooth() * config(select=:g),
        xy(; color=:g) * (points + smooth()) * config(select=(; field=:g, group="m", initial="a")),
        xy(by_url(rows, "/rows.json"); col=:g) * smooth(),
        data(rows; name="pts") * mapping(:x, :y; col=:g) * (points + smooth())]
    for fig in chosen
        vl = to_vegalite(fig)
        @test isempty(smooths(vl)) && length(lines(vl)) == 1
        line = only(lines(vl))
        # Its fit writes the columns the computed line has.
        fit = only(t for t in line["transform"] if haskey(t, "loess"))
        @test (fit["on"], fit["loess"], fit["as"]) == ("x", "y", ["x", "y_hat"])
        @test (line["encoding"]["x"]["field"], line["encoding"]["y"]["field"]) == ("x", "y_hat")
        @test !haskey(get(vl, "_aov", Dict()), "intervals")
        @test !occursin("y_lo", JSON.json(vl))
    end
    # A log axis filters the drawn column, whoever fits the line.
    logs = to_vegalite(xy() * smooth() * config(frame=:k, scales=scales(Y=(; scale=log10))))
    @test last(only(lines(logs))["transform"])["filter"] == "isValid(datum[\"y_hat\"]) && datum[\"y_hat\"] > 0"
    # Every fit of a stack has a table of its own.
    named(vl) = [(u["data"]["name"], haskey(u["data"], "values")) for u in smooths(vl)]
    @test named(to_vegalite(vconcat(xy() * smooth(), xy(; color=:g) * smooth() * config(height=80)))) ==
        [("aov_smooth_1", true), ("aov_smooth_1", false), ("aov_smooth_2", true), ("aov_smooth_2", false)]
    @test named(to_vegalite(xy() * smooth(interval=nothing) + xy(; color=:g) * smooth())) ==
        [("aov_smooth_1", true), ("aov_smooth_2", true), ("aov_smooth_2", false)]
    # Pan and zoom sit on the first layer, which was the band.
    @test any(p -> p["name"] == "grid", get(only(lines(to_vegalite(first(chosen)))), "params", []))
end
