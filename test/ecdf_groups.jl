using TestItemRunner

# Every curve rises from 0 at its group's smallest value, as Makie's does. It
# began in mid-air at the first share, and a group with one value, which such a
# line cannot show, had a rule instead (snag `ecdf-first-step-436acba8`).
@testitem "ECDF curves rise from 0 in each complete group" tags=[:translation, :regression] begin
    using AlgebraOfVega, JSON

    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        fixtures = Any[]
        # Groups share individual key components: grouping by each column
        # independently would select the wrong cross-product of groups.
        for channels in ((; color=:c), (; color=:c, linestyle=:s),
                         (; color=:c, linestyle=:s, detail=:d),
                         (; color=:c, linestyle=:s, group=:d),
                         (; col=:s), (; color=:c, layout=:s))
            fields = unique(collect(values(channels)))
            rows = [(; id=i, x=x, c=c, s=s, d=d) for (i, (x, c, s, d)) in enumerate([
                (1.0, "a", "solid", 1), (1.0, "a", "solid", 1),
                (2.0, "a", "dashed", 1), (3.0, "a", "dashed", 1),
                (4.0, "b", "solid", 1), (5.0, "b", "solid", 1),
                (6.0, "b", "dashed", 1), (6.0, "b", "dashed", 1),
                (7.0, "a", "solid", 2), (8.0, "a", "solid", 2),
                (9.0, "c", "solid", 1), (9.0, "c", "solid", 1),
            ])]
            # Values that are not known: some of a group's, and all of one's.
            # The points of the scatter drawn from them have one height, so in
            # panels the y axis spans the curves only if its domain reads them.
            unknown = [(; id=i, x=x, c=c, s=s, d=d) for (i, (x, c, s, d)) in enumerate([
                (missing, "a", "solid", 1), (1.0, "a", "solid", 1), (2.0, "a", "solid", 1),
                (3.0, "b", "dashed", 1), (NaN, "b", "dashed", 1), (Inf, "b", "dashed", 1),
                (-Inf, "b", "dashed", 1), (4.0, "b", "dashed", 1), (4.0, "b", "dashed", 1),
                (missing, "c", "solid", 2), (NaN, "c", "solid", 2),
            ])]
            for input in (rows, reverse(rows), unknown, reverse(unknown))
                figure = data(input) * mapping(:x; channels...) * visual(ECDFPlot)
                scatter = data(input) * mapping(:x, :d) * visual(Scatter)
                for composed in (figure, figure + scatter)
                    spec = to_vegalite(composed; interactive=false)
                    push!(fixtures, (; spec, rows=input, fields))
                end
            end
        end
        # Ungrouped and empty inputs, one distinct value, a single row, and unknown values.
        for xs in ([1.0, 2.0, 2.0], [2.0, 1.0, 1.0], [3.0, 3.0], [4.0], Float64[],
                   [missing, 1.0, 2.0], [NaN, 3.0, Inf], [missing, NaN])
            rows = [(; id=i, x=x) for (i, x) in enumerate(xs)]
            spec = to_vegalite(data((; id=collect(eachindex(xs)), x=xs)) * mapping(:x) * visual(ECDFPlot); interactive=false)
            push!(fixtures, (; spec, rows, fields=Symbol[]))
        end
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, AlgebraOfVega._vl_json([(; f.spec) for f in fixtures]))
            script = joinpath(@__DIR__, "ecdf_groups.js")
            vendor = joinpath(@__DIR__, "..", "vendor")
            actual = JSON.parse(read(`$node $script $vendor $input`, String))
            @test length(actual) == length(fixtures)
            for (drawn, fixture) in zip(actual, fixtures)
                key(row) = Tuple(getproperty(row, f) for f in fixture.fields)
                # A share is one of the known values, as in `linear()` and `smooth()`.
                known = filter(r -> !ismissing(r.x) && isfinite(r.x), fixture.rows)
                groups = [filter(r -> key(r) == k, known) for k in unique(key.(known))]
                share(group, x) = count(r -> r.x <= x, group) / length(group)
                @test drawn["rules"] == 0
                @test length(drawn["lines"]) == length(groups)
                for group in groups
                    ids = sort([r.id for r in group])
                    foot, points... = only(filter(l -> sort(unique(p["id"] for p in l)) == ids, drawn["lines"]))
                    @test foot["ecdf"] == 0 && foot["x"] == minimum(r.x for r in group)
                    @test sort([p["id"] for p in points]) == ids
                    @test issorted([p["x"] for p in points])
                    @test all(p -> p["ecdf"] ≈ share(group, p["x"]), points)
                    # The first rise is a vertical stretch of the line.
                    @test foot["at"][1] == points[1]["at"][1] && foot["at"][2] > points[1]["at"][2]
                    @test all(p -> all(a -> a isa Real, p["at"]), points)
                end
                # There the readout gives the share, not the 0 the line rises from.
                for entries in drawn["readout"], e in entries
                    @test any(g -> minimum(r.x for r in g) == e["x"] && share(g, e["x"]) ≈ e["value"], groups)
                end
                @test isempty(known) || !isempty(drawn["readout"])
            end
        end
        # The browser leaves them out, so rows it loads itself are covered too.
        rows = [(; x=missing), (; x=1.0), (; x=2.0)]
        fetched = to_vegalite(data(by_url(rows, "/rows.json")) * mapping(:x) * visual(ECDFPlot); interactive=false)
        @test !haskey(fetched["data"], "values")
        @test fetched["transform"] == to_vegalite(data(rows) * mapping(:x) * visual(ECDFPlot); interactive=false)["transform"]
    end
end

# Regression (snag `ecdf-one-value-b-01a4a7cc`): the jump of a group with one
# value was a rule, which Vega-Lite paints black unless told otherwise, so it was
# black beside blue curves and hardly visible on a dark page.
@testitem "ECDF jumps have the colour of the curves" tags=[:translation, :theme, :regression] begin
    using AlgebraOfVega, JSON

    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mixed = (; y=[0.2, 0.2, 0.3, 0.5], draw=[1, 1, 2, 2], g=["a", "a", "b", "b"], p=["u", "u", "u", "u"])
        single = (; y=[0.2, 0.2, 0.3, 0.3], draw=[1, 1, 2, 2], g=["a", "a", "b", "b"], p=["u", "u", "v", "v"])
        draws = mapping(:y; group=:draw => nonnumeric)
        ecdf(rows; kw...) = data(rows) * draws * visual(ECDFPlot; opacity=0.3, kw...)
        red = config(config=Dict("mark" => Dict("color" => "#e45756")))
        mine = config(config=Dict("style" => Dict("mine" => Dict("color" => "teal"))))
        # The figure, and the colour of its jumps on a light and on a dark page.
        # The curves, where there are any, have the same one.
        cases = [
            (ecdf(mixed), "#4c78a8", "#4893e2"),
            (ecdf(single), "#4c78a8", "#4893e2"),
            (data((; y=[3.0, 3.0])) * mapping(:y) * visual(ECDFPlot), "#4c78a8", "#4893e2"),
            (ecdf(single) * mapping(; col=:p), "#4c78a8", "#4893e2"),
            (data(mixed) * mapping(:y; linestyle=:g) * visual(ECDFPlot), "#4c78a8", "#4893e2"),
            # What the figure sets itself wins.
            (ecdf(mixed) * red, "#e45756", "#e45756"),
            (ecdf(mixed; color="green"), "green", "green"),
            (ecdf(mixed; stroke="green"), "green", "green"),
            (ecdf(mixed; color=:ink), "#333", "rgba(221,221,221,1)"),
            (ecdf(mixed; style="mine") * mine, "teal", "teal"),
        ]
        specs = [to_vegalite(figure; interactive=false) for (figure, _, _) in cases]
        painted = mktempdir() do dir
            input = joinpath(dir, "specs.json")
            write(input, JSON.json(specs))
            JSON.parse(read(`$node $(joinpath(@__DIR__, "ecdf_colors.js")) $(joinpath(@__DIR__, "..", "vendor")) $input`, String))
        end
        for (i, ((_, light, dark), got)) in enumerate(zip(cases, painted))
            @testset "case $i" begin
                for (page, color) in (("light", light), ("dark", dark))
                    @test got[page]["line"] == [color]
                    @test isempty(got[page]["rule"])
                    @test all(==(color), got[page]["legend"])
                end
            end
        end
        @test !isempty(painted[5]["light"]["legend"])
        # A mapped colour: each jump has its category's, as its legend entry does.
        mapped = to_vegalite(data(mixed) * mapping(:y; color=:g) * visual(ECDFPlot); interactive=false)
        @test mapped["encoding"]["color"]["field"] == "g"
    end
end
