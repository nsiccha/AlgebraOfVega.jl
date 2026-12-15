using TestItemRunner

@testitem "dotinterval draws every panel of a col, row or layout facet" tags=[:translation, :tidybayes, :regression] begin
    using AlgebraOfVega, JSON

    # Three synthetic draws per group; panel Q has no method "a", so it is sparse.
    rows = [(; category=g, method=c, panel=p, value=10.0i + j)
            for p in ("P", "Q"), g in ("G", "H"), (i, c) in enumerate(["z", "a", "m"]), j in 0:2
            if !(p == "Q" && c == "a")]
    figure(vertical, named) = data(rows) *
        (vertical ? mapping(:category, :value; named...) : mapping(:value; y=:category, named...)) *
        dotinterval(; orientation=vertical ? :vertical : :horizontal, probs=[.95, .5])
    srcfilters(l) = [t["filter"] for t in get(l, "transform", []) if occursin("__src", get(t, "filter", ""))]

    fixtures = Any[]
    for vertical in (true, false), facet in (:col, :row, :layout)
        spec = to_vegalite(figure(vertical, (; color=:method, NamedTuple{(facet,)}((:panel,))...)); interactive=false)
        # A facet splits only the rows its layers inherit, so the dots and the
        # summary go into its one table, each layer picking its own by `__src`.
        @test haskey(spec, "facet") && haskey(spec["data"], "values")
        layers = spec["spec"]["layer"]
        @test length(layers) == 2 && !any(l -> haskey(l, "data"), layers)
        @test srcfilters.(layers) == [["datum.__src === '_s1'"], ["datum.__src === '_s2'"]]
        @test all(l -> first(l["transform"])["filter"] == only(srcfilters(l)), layers)
        push!(fixtures, (; name="$(vertical ? "vertical" : "horizontal") $facet", vertical, spec))
    end

    # The interactive figure (zoom, legend selection) draws the same panels.
    interactive = to_vegalite(figure(true, (; color=:method, col=:panel)))
    push!(fixtures, (; name="vertical col, interactive", vertical=true, spec=interactive))

    # Unfaceted, each layer keeps its own table and no tag is added.
    plain = to_vegalite(figure(true, (; color=:method)); interactive=false)
    @test !haskey(plain, "data") && all(l -> haskey(l, "data"), plain["layer"])
    @test !occursin("__src", JSON.json(plain))

    # Beside another faceted layer the figure merges the tables as before: one
    # `__src` filter per layer, none left over from the dotinterval itself.
    other = data([(; category=g, value=5.0, panel=p) for p in ("P", "Q"), g in ("G", "H")]) *
        mapping(:category, :value; col=:panel) * visual(Scatter)
    layered = to_vegalite(figure(true, (; color=:method, col=:panel)) + other; interactive=false)
    @test all(l -> length(srcfilters(l)) == 1, layered["spec"]["layer"])
    push!(fixtures, (; name="vertical col beside a scatter", vertical=true, spec=layered))

    # 50 dots per group (`n_dots`): 6 groups in P, 4 in the sparse Q; two rules
    # per median (95 % and 50 %).
    expected = Dict("P" => (; dots=300, medians=["G/a", "G/m", "G/z", "H/a", "H/m", "H/z"]),
                    "Q" => (; dots=200, medians=["G/m", "G/z", "H/m", "H/z"]))
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(fixtures))
            script = joinpath(@__DIR__, "dotinterval_facets.js")
            vendor = joinpath(@__DIR__, "..", "vendor")
            results = JSON.parse(read(`$node $script $vendor $input`, String))
            @test length(results) == length(fixtures)
            for r in results
                @testset "$(r["name"])" begin
                    @test isempty(r["warnings"])
                    @test sort(collect(keys(r["cells"]))) == ["P", "Q"]
                    for (panel, e) in expected
                        c = r["cells"][panel]
                        @test c["dots"] == e.dots
                        @test c["medians"] == e.medians
                        @test c["rules"] == 2length(e.medians)
                        # Each median shows its estimate and stands on its rules.
                        @test c["estimates"] == length(e.medians)
                        @test c["aligned"]
                    end
                end
            end
        end
    end
end
