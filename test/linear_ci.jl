using TestItemRunner

@testitem "Linear bands use exact small-sample Student-t intervals" tags=[:translation, :regression] begin
    using AlgebraOfVega

    xs, ys = [0.0, 1.0, 2.0], [0.0, 1.0, 3.0]
    original = deepcopy((xs, ys))
    # This fit has intercept -1/6, slope 3/2, residual variance 1/6 and
    # one residual degree of freedom. Student-t(1) is Cauchy, so its
    # central critical value has this independent analytic expression.
    for level in (0.8, 0.9, 0.95, 0.99), interval in (:confidence, :prediction)
        rows = AlgebraOfVega.compute_linear_ci(xs, ys; level, interval, npoints=7)
        @test length(rows) == 7
        @test first(rows)["x"] == 0 && last(rows)["x"] == 2
        for row in rows
            centre = -1/6 + 3/2 * row["x"]
            variance = (1/3 + (row["x"] - 1)^2 / 2 + (interval === :prediction)) / 6
            halfwidth = tanpi(level / 2) * sqrt(variance)
            @test row["y_hat"] ≈ centre
            @test row["y_lo"] ≈ centre - halfwidth
            @test row["y_hi"] ≈ centre + halfwidth
        end
    end
    @test (xs, ys) == original
    for npoints in (0, 1), level in (0.0, 0.95, 1.0)
        @test_throws ArgumentError AlgebraOfVega.compute_linear_ci(xs, ys; npoints, level)
    end
    for level in (0.0, 1.0, NaN)
        @test_throws ArgumentError AlgebraOfVega.compute_linear_ci(xs, ys; level)
    end
    @test_throws ArgumentError AlgebraOfVega.compute_linear_ci([0.0, 1.0], [0.0, 1.0])
    # The matrix fit and interval prediction keep GLM's rank-deficiency rules.
    using GLM
    failure(f) = try f(); nothing catch err; typeof(err) end
    for dropcollinear in (false, true)
        expected = failure(() -> GLM.predict(
            GLM.lm(ones(4, 2), [1.0, 2.0, 3.0, 4.0]; dropcollinear),
            ones(2, 2); interval=:confidence))
        @test expected !== nothing
        @test failure(() -> AlgebraOfVega.compute_linear_ci(
            ones(4), [1.0, 2.0, 3.0, 4.0]; dropcollinear)) == expected
    end
end

@testmodule LinearBandFixtures begin
    using AlgebraOfVega
    const observations = (time=[0.0, 1.0, 2.0, 10.0, 12.0, 14.0, 16.0],
        value=[0.0, 1.0, 3.0, 8.0, 9.0, 13.0, 12.0], group=["a", "a", "a", "b", "b", "b", "b"])
    const mapped = data(observations) * mapping(:time => "Time", :value => "Response"; color=:group => "Series")
end

@testitem "Linear band options preserve grouping labels and no-band regression" setup=[LinearBandFixtures] tags=[:translation, :regression] begin
    using AlgebraOfVega, GLM
    using .LinearBandFixtures: mapped, observations

    translate(fit) = AlgebraOfVega.layer_to_vl(mapped * fit; is_sublayer=true)
    before = deepcopy(observations)
    for interval in (:confidence, :prediction), dropcollinear in (false, true)
        spec = translate(linear(; interval, level=0.9, npoints=7, dropcollinear))
        band, line = spec["layer"]
        rows = band["data"]["values"]
        @test length(rows) == 14
        @test band["encoding"]["x"]["title"] == "Time"
        @test band["encoding"]["y"]["title"] == "Response"
        @test band["encoding"]["color"]["title"] == "Series"
        # The line is drawn from the band's rows, and holds the browser's fit.
        @test line["data"]["values"] === rows
        @test line["_aovFit"]["transform"] == [Dict("regression" => "value", "on" => "time", "method" => "linear",
            "as" => ["x", "y_hat"], "groupby" => ["group"])]
        for group in ("a", "b")
            mask = observations.group .== group
            xs, ys = observations.time[mask], observations.value[mask]
            actual = filter(row -> row["group"] == group, rows)
            grid = range(minimum(xs), maximum(xs); length=7)
            model = GLM.lm(hcat(ones(length(xs)), xs), ys; dropcollinear)
            expected = GLM.predict(model, hcat(ones(7), grid); interval, level=0.9)
            @test [row["x"] for row in actual] == collect(grid)
            @test [row["y_hat"] for row in actual] ≈ expected.prediction
            @test [row["y_lo"] for row in actual] ≈ expected.lower
            @test [row["y_hi"] for row in actual] ≈ expected.upper
        end
    end
    @test observations == before
    plain = translate(linear())
    @test plain == Dict("data" => AlgebraOfVega.data_to_vl(observations),
        "mark" => Dict("type" => "line"),
        "transform" => [Dict("regression" => "value", "on" => "time", "method" => "linear", "groupby" => ["group"])],
        "encoding" => Dict(
            "x" => Dict("field" => "time", "type" => "quantitative", "title" => "Time"),
            "y" => Dict("field" => "value", "type" => "quantitative", "title" => "Response"),
            "color" => Dict("field" => "group", "type" => "nominal", "title" => "Series")))
    # Band-only options must not change the live Vega regression path.
    @test translate(linear(interval=nothing, npoints=2, level=0.8, dropcollinear=true)) == plain
    default_band = translate(linear(interval=:confidence))
    @test length(first(default_band["layer"])["data"]["values"]) == 400
end

@testitem "Fitted bands keep sorted groups, source labels and independent encodings" tags=[:translation, :regression] begin
    using AlgebraOfVega
    t = (time=collect(1:24), value=sin.(1:24), group=repeat(["b", "a"], 12))
    mapped = data(t) * mapping(:time => "Day", :value => "Response"; color=:group => "Site")
    for (fit, method) in ((linear(interval=:prediction, npoints=9), "regression"),
                          (smooth(span=0.9), "loess"))
        spec = AlgebraOfVega.layer_to_vl(mapped * fit)
        band, line = spec["layer"]
        # The line is drawn from the band's rows, and holds the browser's fit.
        transform = only(line["_aovFit"]["transform"])
        @test line["data"]["values"] === band["data"]["values"]
        @test transform["groupby"] == ["group"]
        @test transform["on"] == "time"
        @test transform[method] == "value"
        if method == "loess"
            @test transform["bandwidth"] == 0.9
        end
        for (channel, title) in (("x", "Day"), ("y", "Response"), ("color", "Site"))
            @test band["encoding"][channel]["title"] == line["encoding"][channel]["title"] == title
            @test band["encoding"][channel] !== line["encoding"][channel]
        end
        rows = band["data"]["values"]
        @test issorted([r["group"] for r in rows])
        for group in ("a", "b")
            mask = t.group .== group
            single = data((time=t.time[mask], value=t.value[mask])) * mapping(:time, :value) * fit
            plain, ungrouped = AlgebraOfVega.layer_to_vl(single)["layer"]
            @test ungrouped["mark"]["color"] == "firebrick"
            @test !haskey(plain["encoding"], "color")
            expected = plain["data"]["values"]
            actual = filter(row -> row["group"] == group, rows)
            @test !isempty(actual) && length(actual) == length(expected)
            @test collect(keys(first(actual))) == ["group", "x", "y_hat", "y_lo", "y_hi"]
            @test all(r[k] == ref[k] for (r, ref) in zip(actual, expected) for k in keys(ref))
        end
    end
end

@testitem "Linear bands render their GLM bounds with the shipped Vega runtime" setup=[LinearBandFixtures] tags=[:translation, :regression] begin
    using AlgebraOfVega, JSON
    using .LinearBandFixtures: mapped

    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        fixtures = [to_vegalite(mapped * linear(; interval, npoints=7); interactive=false)
                    for interval in (:confidence, :prediction)]
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(fixtures))
            script = joinpath(@__DIR__, "linear_ci.js")
            vendor = joinpath(@__DIR__, "..", "vendor")
            results = JSON.parse(read(`$node $script $vendor $input`, String))
            @test length(results) == 2
            for result in results
                @test result["areas"] == 14
                @test result["groups"] == ["a", "b"]
                @test result["lines"] == 14
                @test result["bounds_match"]
                @test result["finite_svg"]
            end
        end
    end
end

# The band of a `linear()` stayed where Julia's rows put it, also when a pick in
# the channel picker split the points differently or drew another variable; the
# line stayed on its old variable, which the axis no longer showed.
@testitem "a picked axis or grouping moves a linear() fit, and its band goes" tags=[:auto_remap, :translation, :regression] begin
    using AlgebraOfVega, JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        rows = [(; x, z=20 - 2x + (g == "a" ? 0.0 : 1.0), y=x * (g == "a" ? 1.0 : 2.0) + sin(3x), w=3x + cos(x), g)
                for g in ["a", "b"] for x in 1.0:8.0]
        pick(; kw...) = merge(Dict{String,Any}("color" => "", "row" => "", "column" => "", "_dimensions" => String[]),
            Dict{String,Any}(string(k) => v for (k, v) in kw))
        remap(cases...) = mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json([(; spec, mapping) for (spec, mapping) in cases]))
            JSON.parse(read(`$node $(joinpath(@__DIR__, "remap_channels.js")) $(joinpath(@__DIR__, "..", "vendor")) $input`, String))
        end
        xy(x=:x, y=:y; kw...) = data(rows) * mapping(x, y; kw...) * config(width=200, height=200)
        points, banded, plain = visual(Scatter), linear(interval=:confidence), linear(interval=nothing)

        faceted = to_vegalite(xy(; col=:g) * (points + banded))
        grouped = to_vegalite(xy(; color=:g) * (points + banded))
        for picked in remap(faceted => pick(column="g"), grouped => pick(color="g"))
            @test picked["bands"] == [200, 200] && picked["lines"] == [200, 200]
        end
        # A figure drawn without panels holds its fits apart from the rows new
        # panels split. A `smooth()` drew every group's curve in each panel.
        for (fit, k) in ((banded, 2), (smooth(), 8))
            panels, = remap(to_vegalite(xy(; color=:g) * (points + fit)) => pick(column="g"))
            @test isempty(panels["bands"]) && panels["lines"] == [k, k]
        end
        # A fit in one fixed colour stays one fit when the points take a colour.
        for picked in remap(faceted => pick(), faceted => pick(color="g"), grouped => pick())
            @test isempty(picked["bands"]) && picked["lines"] == [2]
        end

        # The line is the one a figure over the picked variable draws.
        for fit in (plain, banded), (axis, x, y) in (("x", :z, :y), ("y", :x, :w))
            picked, own = remap(to_vegalite(xy() * (points + fit)) => pick(; Symbol(axis) => axis == "x" ? "z" : "w"),
                to_vegalite(xy(x, y) * (points + plain)) => pick())
            @test isempty(picked["bands"]) && picked["paths"] == own["paths"] && picked["lines"] == [2]
        end
    end
end

@testitem "a linear() with a band draws its line from GLM's rows" tags=[:translation, :regression] begin
    using AlgebraOfVega
    t = (; x=[1.0, 2, missing, 4, 5, NaN, 7], y=[1.0, 3, 2, 5, 4, 1, 8])
    band, line = to_vegalite(data(t) * mapping(:x, :y) * linear(interval=:confidence, npoints=5))["layer"]
    @test line["encoding"]["y"]["field"] == "y_hat" && line["data"]["name"] == band["data"]["name"]
    # Unknown points are left out, as AlgebraOfGraphics and the browser do.
    known = (; x=[1.0, 2, 4, 5, 7], y=[1.0, 3, 5, 4, 8])
    @test band["data"]["values"] == AlgebraOfVega.compute_linear_ci(known.x, known.y; npoints=5)
    # The browser's fit is carried along, for the rows it chooses or receives.
    chosen = to_vegalite(data((; known..., k=[1, 1, 1, 2, 2])) * mapping(:x, :y) * linear(interval=:confidence) * config(transform=Any[Dict("filter" => "datum.x > 1")]))
    @test any(t -> get(t, "regression", "") == "y", only(chosen["layer"])["transform"]) && !occursin("y_lo", to_json(chosen))
end

@testitem "fits and densities refuse the weights they would ignore" tags=[:translation, :regression] begin
    using AlgebraOfVega
    t = (; x=1.0:8, y=sin.(1:8), w=1.0:8)
    for (m, fit, name) in ((mapping(:x, :y), linear(), "linear()"), (mapping(:x, :y), linear(interval=:confidence), "linear()"),
            (mapping(:x, :y), smooth(), "smooth()"), (mapping(:y), density(), "density()"))
        err = try to_vegalite(data(t) * m * mapping(; weights=:w) * fit); nothing catch e; e end
        @test err isa ArgumentError && occursin(name, err.msg) && occursin("weights", err.msg)
    end
end
