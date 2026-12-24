using TestItemRunner

@testitem "ECDF marks partition complete groups" tags=[:translation, :regression] begin
    using AlgebraOfVega, JSON

    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        fixtures = Any[]
        # Groups share individual key components: filtering each column
        # independently would select the wrong cross-product of groups.
        for channels in ((; color=:c), (; color=:c, linestyle=:s),
                         (; color=:c, linestyle=:s, detail=:d),
                         (; color=:c, linestyle=:s, group=:d))
            fields = unique(collect(values(channels)))
            rows = [(; id=i, x=x, c=c, s=s, d=d) for (i, (x, c, s, d)) in enumerate([
                (1.0, "a", "solid", 1), (1.0, "a", "solid", 1),
                (2.0, "a", "dashed", 1), (3.0, "a", "dashed", 1),
                (4.0, "b", "solid", 1), (5.0, "b", "solid", 1),
                (6.0, "b", "dashed", 1), (6.0, "b", "dashed", 1),
                (7.0, "a", "solid", 2), (8.0, "a", "solid", 2),
                (9.0, "c", "solid", 1), (9.0, "c", "solid", 1),
            ])]
            for input in (rows, reverse(rows))
                figure = data(input) * mapping(:x; channels...) * visual(ECDFPlot)
                scatter = data(input) * mapping(:x, :d) * visual(Scatter)
                for composed in (figure, figure + scatter)
                    spec = to_vegalite(composed; interactive=false)
                    push!(fixtures, (; spec, rows=input, fields))
                end
            end
        end
        # Existing fast paths: entirely ordinary, entirely point-mass,
        # ungrouped and empty inputs, including a one-row distribution.
        for xs in ([1.0, 2.0, 2.0], [3.0, 3.0], [4.0], Float64[])
            rows = [(; id=i, x=x) for (i, x) in enumerate(xs)]
            spec = to_vegalite(data((; id=collect(eachindex(xs)), x=xs)) * mapping(:x) * visual(ECDFPlot); interactive=false)
            push!(fixtures, (; spec, rows, fields=Symbol[]))
        end
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(fixtures))
            script = joinpath(@__DIR__, "ecdf_groups.js")
            vendor = joinpath(@__DIR__, "..", "vendor")
            actual = JSON.parse(read(`$node $script $vendor $input`, String))
            @test length(actual) == length(fixtures)
            for (marks, fixture) in zip(actual, fixtures)
                key(row) = Tuple(getproperty(row, f) for f in fixture.fields)
                groups = Dict(k => filter(r -> key(r) == k, fixture.rows) for k in unique(key.(fixture.rows)))
                degenerate(row) = length(unique(r.x for r in groups[key(row)])) == 1
                @test sort([r["id"] for r in marks["rule"]]) == sort([r.id for r in fixture.rows if degenerate(r)])
                @test sort([r["id"] for r in marks["line"]]) == sort([r.id for r in fixture.rows if !degenerate(r)])
                for mark in marks["line"]
                    row = only(filter(r -> r.id == mark["id"], fixture.rows))
                    group = groups[key(row)]
                    @test mark["ecdf"] ≈ count(r -> r.x <= row.x, group) / length(group)
                end
                @test marks["finite"]
            end
        end
    end
end

# Regression (snag `ecdf-one-value-b-01a4a7cc`): a group with one value is drawn
# as a rule, which Vega-Lite paints black unless told otherwise, so its jump was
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
                    @test !isempty(got[page]["rule"])
                    @test all(==(color), got[page]["rule"])
                    @test all(==(color), got[page]["line"])
                    @test all(==(color), got[page]["legend"])
                end
            end
        end
        @test !isempty(painted[1]["light"]["line"]) && !isempty(painted[5]["light"]["legend"])
        # A mapped colour: each jump has its category's, as its legend entry does.
        mapped = to_vegalite(data(mixed) * mapping(:y; color=:g) * visual(ECDFPlot); interactive=false)
        @test all(l -> l["encoding"]["color"]["field"] == "g", mapped["layer"])
    end
end
