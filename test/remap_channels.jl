using TestItemRunner

# The picker sends every channel on each change, unassigned ones empty, so a
# figure keeps what its picker does not hold: a wrap (`layout=`) stays through a
# recolour, and a chosen row or column takes its place, as `layers_to_vl` has it.
@testitem "picker remaps keep a wrap and follow a swapped axis" tags=[:auto_remap, :facet, :regression] begin
    using AlgebraOfVega, JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        rows = [(; p, g, k=x < 2 ? "low" : "high", x, y=x * (g == "a" ? 1.0 : 2.0) * 10.0^(p == "p1" ? 0 : 1))
                for p in ["p1", "p2", "p3"] for g in ["a", "b"] for x in [1.0, 2.0, 3.0]]
        base = data(rows) * mapping(:x, :y; color=:g, layout=:p)
        wrap = to_vegalite(base * (visual(Lines) + visual(Scatter)) * config(columns=2))
        panels = to_vegalite(base * (visual(Lines) + visual(Scatter)) *
            config(scales=scales(Y=(; scale=Dict("p1" => identity, "p2" => log10, "p3" => log10)))))
        pick(; kw...) = merge(Dict{String,Any}("color" => "", "row" => "", "column" => "", "_dimensions" => String[]),
            Dict{String,Any}(string(k) => v for (k, v) in kw))
        cases = [(; spec=wrap, mapping=pick()), (; spec=wrap, mapping=pick(color="k")),
                 (; spec=wrap, mapping=pick(row="g")), (; spec=wrap, mapping=pick(column="g")),
                 (; spec=panels, mapping=pick(color="g", x="y", _comboTitles=Dict("y" => "Response")))]
        actual = mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(cases))
            JSON.parse(read(`$node $(joinpath(@__DIR__, "remap_channels.js")) $(joinpath(@__DIR__, "..", "vendor")) $input`, String))
        end
        for a in actual[1:2]
            @test a["facet"]["field"] == "p"
            @test a["columns"] == 2
            @test issubset(["p1", "p2", "p3"], a["headers"])
        end
        # Before, these left `field` beside `row`, which Vega-Lite cannot draw.
        for (a, ch) in zip(actual[3:4], ["row", "column"])
            @test collect(keys(a["facet"])) == [ch]
            @test a["facet"][ch]["field"] == "g"
            @test isnothing(a["columns"])
            @test !any(contains("facet"), a["warnings"])
        end
        @test !isempty(actual[5]["tooltips"])
        @test all(t -> "y" in t && !("x" in t), actual[5]["tooltips"])
    end
end

# A fitted curve, a density, an ECDF and a faceted histogram are computed in
# the layer's transforms, which grouped by the authored colour whatever the
# picker chose: a recolour drew one pooled curve under a legend of "undefined".
@testitem "picker remaps regroup the marks a transform computes" tags=[:auto_remap, :translation, :regression] begin
    using AlgebraOfVega, JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        rows = [(; x, y=x * (g == "a" ? 1.0 : 2.0) + (s == "u" ? 0.0 : 3.0) + sin(3x), g, s)
                for g in ["a", "b"] for s in ["u", "v", "w"] for x in 1.0:8.0]
        pick(; kw...) = merge(Dict{String,Any}("color" => "", "row" => "", "column" => "", "_dimensions" => String[]),
            Dict{String,Any}(string(k) => v for (k, v) in kw))
        remap(cases) = mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json([(; spec, mapping) for (spec, mapping) in cases]))
            JSON.parse(read(`$node $(joinpath(@__DIR__, "remap_channels.js")) $(joinpath(@__DIR__, "..", "vendor")) $input`, String))
        end
        xy, y = data(rows) * mapping(:x, :y), data(rows) * mapping(:y)
        g = mapping(color=:g)
        # (figure, marks as authored); three levels of `s`, two of `g`.
        for fig in (xy * g * linear(interval=nothing), y * g * density(), y * g * visual(ECDFPlot))
            spec = to_vegalite(fig)
            recoloured, split, pooled = remap([spec => pick(color="s"), spec => pick(color="s", _dimensions=["g"]), spec => pick()])
            @test recoloured["legend"] == ["u", "v", "w"]
            @test recoloured["marks"] == 3
            # An unassigned column still tells marks apart, as on plain lines.
            @test split["marks"] == 6
            @test isempty(pooled["legend"])
        end
        # An ECDF of another column counts that column's known values, in its order.
        held = [(; x, z, g) for (x, z, g) in [(1.0, 30.0, "a"), (2.0, missing, "a"), (3.0, 10.0, "a"), (missing, 20.0, "a"),
                                              (1.0, 5.0, "b"), (2.0, 50.0, "b"), (missing, missing, "b")]]
        ecdf(x) = to_vegalite(data(held) * mapping(x) * g * visual(ECDFPlot))
        picked, authored = remap([ecdf(:x) => pick(color="g", x="z"), ecdf(:z) => pick(color="g")])
        @test sort(picked["lines"]) == [3, 4]
        @test picked["lines"] == authored["lines"] && picked["paths"] == authored["paths"]
        # A fit drawn alone is computed per panel. Vega-Lite ran it before the
        # split into panels, and it lost their column: one line, in a panel
        # without a name.
        browser = config(transform=Any[Dict("filter" => "true")])   # the browser fits a smooth() too
        for (fit, k) in ((m -> m * linear(interval=nothing), 2), (m -> m * smooth(interval=nothing) * browser, 8)), colour in ((;), (; color=:g))
            per = isempty(colour) ? 1 : 2
            facets = to_vegalite(fit(xy * mapping(; col=:s, colour...)))
            flat = to_vegalite(fit(xy * mapping(; colour...)))
            c = isempty(colour) ? "" : "g"
            drawn = [r["lines"] for r in remap([facets => pick(color=c, column="s"), flat => pick(color=c, column="s"),
                facets => pick(color=c, row="s"), facets => pick(color=c)])]
            @test drawn == [fill(k, 3per), fill(k, 3per), fill(k, 3per), fill(k, per)]
        end
        # A facet around one view takes the colour too.
        bars, = remap([to_vegalite(data(rows) * mapping(:y; color=:g, col=:g) * histogram()) => pick(color="s", column="g")])
        @test bars["legend"] == ["u", "v", "w"] && bars["facet"]["column"]["field"] == "g"
        # A pooled fit in its own colour stays one fit.
        fit, = remap([to_vegalite(xy * linear(interval=nothing) + xy * g * visual(Scatter)) => pick(color="s", _dimensions=["g"])])
        @test fit["legend"] == ["u", "v", "w"] && !("undefined" in fit["legend"])
    end
end

# The category axis of an interval has no title of its own (its names say what it
# holds), which hid the title of a column a reader picked for it as well.
@testitem "a column picked for an interval's category axis titles it" tags=[:auto_remap, :tidybayes, :regression] begin
    using AlgebraOfVega, JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        t = (; g=["a", "b", "c"], dose=["1", "2", "3"], v=[1.0, 2.0, 3.0], lo=[0.0, 1.0, 2.0], hi=[2.0, 3.0, 4.0])
        spec = to_vegalite(data(t) * mapping(:v => "Value"; y=:g) * pointinterval(bands=[:lo => :hi]))
        pick(; kw...) = merge(Dict{String,Any}("color" => "", "row" => "", "column" => "", "_dimensions" => String[]),
            Dict{String,Any}(string(k) => v for (k, v) in kw))
        kept, picked = mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json([(; spec, mapping=pick()),
                (; spec, mapping=pick(y="dose", _comboTitles=Dict("dose" => "Dose (mg)")))]))
            JSON.parse(read(`$node $(joinpath(@__DIR__, "remap_channels.js")) $(joinpath(@__DIR__, "..", "vendor")) $input`, String))
        end
        @test kept["axisTitles"] == ["Value"]
        @test sort(picked["axisTitles"]) == ["Dose (mg)", "Value"]
    end
end
