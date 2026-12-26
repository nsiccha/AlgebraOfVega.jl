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

# The picker sends every channel on each change, so a recolour replaced the facet
# too: its authored header, title and panel order went, and each column of a
# per-column-Y figure got row headings of its own.
@testitem "a facet the picker leaves alone is drawn as authored" tags=[:auto_remap, :facet, :regression] begin
    using AlgebraOfVega, JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        rows = [(; p, r, g, k=g == "a" ? "u" : "v", x, y=x + (r == "R2" ? 1.0 : 0.0) + (g == "b" ? 0.5 : 0.0))
                for p in ["P1", "P2"] for r in ["R1", "R2"] for g in ["a", "b"] for x in [1.0, 2.0, 3.0]]
        marks = visual(Lines) + visual(Scatter)
        xy = data(rows) * mapping(:x => "Time (h)", :y => "Response")
        grid = xy * mapping(; color=:g, col=:p, row=:r => sorter(["R2", "R1"])) * marks
        dims = ["g" => "Group", "r" => "Run"]
        remap = (; dims, fixed=Dict(:column => "p"), pinned=:row)
        header(ch, d) = config(encoding=Dict(ch => d))
        run = header("row", Dict("header" => Dict("labelExpr" => "'Run ' + (datum.label)")))
        labels = Dict("g" => "Group", "r" => "Run", "p" => "Panel", "k" => "Kind", "x" => "Time (h)", "y" => "Response")
        pick(; kw...) = merge(Dict{String,Any}("color" => "", "row" => "", "column" => "", "_dimensions" => String[], "_comboTitles" => labels),
            Dict{String,Any}(string(k) => v for (k, v) in kw))
        draw(spec, mappings...) = mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json([(; spec, mapping) for mapping in mappings]))
            JSON.parse(read(`$node $(joinpath(@__DIR__, "remap_channels.js")) $(joinpath(@__DIR__, "..", "vendor")) $input`, String))
        end
        n(drawn, text) = count(==(text), drawn["headers"])
        texts(drawn) = (drawn["headers"], drawn["axisTitles"])

        # One facet view per column: the first alone has the row headings.
        columns = to_vegalite(grid * run * config(scales=scales(Y=(; scale=Dict("P1" => log10)))); auto_remap=remap)
        @test haskey(columns, "hconcat")
        first_drawn, back, plain, other = draw(columns, nothing, pick(color="g", row="r", column="p"),
            pick(row="r", column="p"), pick(color="r", row="g", column="p"))
        @test n(first_drawn, "Run") == n(first_drawn, "Run R1") == n(first_drawn, "Run R2") == 1
        @test texts(back) == texts(plain) == texts(first_drawn)
        # Another field takes its picker label and default headings, in every
        # column: the browser does not fill a column's missing rows.
        @test n(other, "Group") == n(other, "a") == n(other, "b") == 2

        # A row and column facet keeps its header and its panel order.
        first_drawn, plain, other = draw(to_vegalite(grid * run; auto_remap=remap), nothing,
            pick(row="r", column="p"), pick(row="g", column="p"))
        @test filter(startswith("Run "), first_drawn["headers"]) == ["Run R2", "Run R1"]
        @test texts(plain) == texts(first_drawn)
        @test n(other, "Group") == n(other, "a") == 1

        # A dodge shares its category axis's fate when a remap adds or
        # removes the facet. It must never split the interval's layers.
        intervals = data(rows) * mapping(:y; y=:r, color=:g) * pointinterval() *
            config(height=120, facet=(; linkyaxes=:none))
        faceted, = draw(to_vegalite(intervals), pick(color="g", column="r"))
        flat, = draw(to_vegalite(intervals * mapping(col=:p)), pick(color="g"))
        @test faceted["scales"] == Dict("y"=>"independent", "yOffset"=>"independent")
        @test isempty(flat["scales"])

        # Every combination on a channel has one name, so another combination
        # does not take the authored one's header.
        both = (; dims=["g" => "Group", "r" => "Run", "k" => "Kind"], fixed=Dict(:column => "p"), pinned=:detail, row=["r", "g"], color=String[])
        spec = to_vegalite(xy * mapping(col=:p) * marks * run; auto_remap=both)
        combo(fields) = pick(; row="__aov_row", column="p", _comboFields=Dict("__aov_row" => fields),
            _authoredCombos=Dict("__aov_row" => ["r", "g"]),
            _comboData=Dict("values" => [merge(d, Dict("__aov_row" => join((d[f] for f in fields), " / "))) for d in spec["data"]["values"]]))
        first_drawn, back, other = draw(spec, nothing, combo(["r", "g"]), combo(["r", "k"]))
        @test n(first_drawn, "Run R1 / a") == 1
        @test texts(back) == texts(first_drawn)
        @test n(other, "R1 / u") == 1
        page = sprint(show, MIME"text/html"(), auto_remap_node("p", xy * mapping(col=:p) * marks; both...))
        @test occursin("_authoredCombos: {\"__aov_row\":[\"r\",\"g\"]}", page)

        # The x title all panels share stands in the column header. It stays
        # with that facet and that axis; else each panel's axis has its own.
        shared = to_vegalite(grid * header("column", Dict("title" => nothing)); auto_remap=merge(remap, (; axes=true)))
        first_drawn, plain, swapped, flat = draw(shared, nothing, pick(row="r", column="p"),
            pick(row="r", column="p", x="y"), pick(row="r"))
        @test n(first_drawn, "Time (h)") == 1 && !("Time (h)" in first_drawn["axisTitles"])
        @test texts(plain) == texts(first_drawn)
        @test n(swapped, "Time (h)") == 0 && count(==("Response"), swapped["axisTitles"]) > 2
        @test "Time (h)" in flat["axisTitles"]

        # A heading each panel's axis says instead comes back with the axes' titles.
        said = to_vegalite(grid * config(facet=(; ylabels=:r)); auto_remap=(; dims=[dims; "p" => "Panel"], pinned=:detail))
        first_drawn, plain, flat = draw(said, nothing, pick(row="r", column="p"), pick(row="r"))
        @test n(first_drawn, "R1") == 0 && "R1" in first_drawn["axisTitles"]
        @test texts(plain) == texts(first_drawn)
        @test n(flat, "R1") == n(flat, "R2") == 1 && !("R1" in flat["axisTitles"])
    end
end
