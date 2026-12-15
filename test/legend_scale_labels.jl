using TestItemRunner

@testsnippet AoVLegendScaleLabels begin
    using AlgebraOfVega, JSON
    rows = (; x=[1., 2., 1., 2.], y=[1., 2., 3., 4.], g=["A", "A", "B", "B"],
            kind=["First", "Last", "First", "Last"])
    points = data(rows) * mapping(:x, :y; color=:g => "Group") * visual(Scatter)
    paired = data(rows) * mapping(:x, :y; color=:g => "Group", marker=:g => "Group") * visual(Scatter)
    lines = data(rows) * mapping(:x, :y; linestyle=:g => "Group") * visual(Lines)
    both(f, sc) = (to_vegalite(f, sc), to_vegalite(f * config(scales=sc)))
end

@testitem "scale labels title the mapped legend without changing its domain or selection" setup=[AoVLegendScaleLabels] tags=[:translation, :regression] begin
    sc = scales(Color=(; label="Cohort", categories=["B", "A"], palette=["red", "blue"]))
    for vl in (@test_logs both(points, sc))
        enc = vl["encoding"]
        @test enc["color"]["title"] == "Cohort"
        @test enc["color"]["scale"] == Dict("domain" => ["B", "A"], "range" => ["red", "blue"])
        @test only(t for t in enc["tooltip"] if t["field"] == "g")["title"] == "Cohort"
        @test only(p for p in vl["params"] if get(p, "bind", "") == "legend")["select"]["fields"] == ["g"]
    end
    for (f, name, ch) in ((points, :Color, "color"), (paired, :Marker, "shape"), (lines, :LineStyle, "strokeDash"))
        for vl in (@test_logs both(f, scales(; name => (; label=nothing))))
            @test vl["encoding"][ch] == to_vegalite(f)["encoding"][ch]
        end
        for vl in (@test_logs both(f, scales(; name => (; label=""))))
            @test vl["encoding"][ch]["title"] == ""
        end
    end
    # The scale never invents a channel on a layer drawn in a fixed colour.
    fixed = data(rows) * mapping(:x, :y) * visual(Scatter; color="black")
    for vl in both(points + fixed, sc)
        @test vl["layer"][1]["encoding"]["color"]["title"] == "Cohort"
        @test !haskey(vl["layer"][2]["encoding"], "color")
    end
    # Explicit Vega-Lite guide controls keep their precedence in either form.
    hidden = points * config(encoding=(; color=(; legend=nothing)))
    for vl in both(hidden, sc)
        @test isnothing(vl["encoding"]["color"]["legend"])
        @test !any(p -> get(p, "bind", "") == "legend", get(vl, "params", []))
    end
    @test to_vegalite(points * config(scales=sc, encoding=(; color=(; title="Raw"))))["encoding"]["color"]["title"] == "Raw"
    @test_throws ArgumentError to_vegalite(lines, scales(LineStyle=(; label=Dict("A" => "Alpha"))))
end

@testitem "separate legends leave the original column on the selectable colour layer" setup=[AoVLegendScaleLabels] tags=[:translation, :regression] begin
    table = data(merge(rows, (; __aov_Marker_legend=rows.x)))
    markers = table * mapping(:__aov_Marker_legend, :y; marker=:g) * visual(Scatter)
    paths = table * mapping(:x, :y; color=:g) * visual(Lines)
    for vl in both(markers + paths, scales(Color=(; label="Cohort"), Marker=(; label="Phase")))
        m, l = vl["layer"]
        @test l["encoding"]["color"]["field"] == "g"
        @test m["encoding"]["shape"]["field"] ∉ ("g", "__aov_Marker_legend")
        @test any(t -> get(t, "as", nothing) == m["encoding"]["shape"]["field"], m["transform"])
        @test only(p for p in l["params"] if get(p, "bind", "") == "legend")["select"]["fields"] == ["g"]
    end
end

@testitem "Vega draws the legend titles and entries of the scales passed to sdraw" setup=[AoVLegendScaleLabels] tags=[:translation, :static, :regression] begin
    import AlgebraOfGraphics, Makie
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            fixtures = Any[]
            expected = []
            function check(f, sc, titles; labels=nothing)
                for spec in both(f, sc)
                    push!(fixtures, (; spec))
                    push!(expected, (; titles, labels))
                end
            end
            # Read the legend sections from AoG's drawn grid. On one column it
            # merges matching titles, but not different or hidden vs visible ones.
            for (f, sc) in ((paired, scales(Color=(; label="Cohort"), Marker=(; label="Cohort"))),
                            (paired, scales(Color=(; label="Cohort"), Marker=(; label="Symbol"))),
                            (paired, scales(Color=(; label="Cohort"))),
                            (paired, scales(Marker=(; label=""))),
                            (points, scales(Color=(; label=""))),
                            (lines, scales(LineStyle=(; label="Trial"))))
                grid = sdraw!(Makie.Figure()[1, 1], f * config(scales=sc))
                _, labels, titles = AlgebraOfGraphics.compute_legend(grid; order=nothing)
                check(f, sc, sort(filter(!isnothing, titles));
                    labels=sort(vcat(labels...)))
            end
            styled = data(rows) * mapping(:x, :y; color=:g, linestyle=:g) * visual(Lines)
            check(styled, scales(Color=(; label="Cohort"), LineStyle=(; label="Trial")),
                ["Cohort", "Trial"]; labels=["A", "A", "B", "B"])
            other = data(rows) * mapping(:x, :y; color=:g, marker=:kind) * visual(Scatter)
            check(other, scales(Color=(; label="Cohort"), Marker=(; label="Phase")),
                ["Cohort", "Phase"]; labels=["A", "B", "First", "Last"])
            # A single colour bar for a continuous fill and stroke on one field.
            gradient = data(rows) * mapping(:x, :y; color=:y, strokecolor=:y) * visual(Scatter)
            check(gradient, scales(Color=(; label="Amount")), ["Amount"])
            raw = points * config(encoding=(; color=(; legend=(; title="Authored", orient="bottom"))))
            check(raw, scales(Color=(; label="Scale")), ["Authored"]; labels=["A", "B"])
            path = joinpath(dir, "legends.json")
            write(path, JSON.json(fixtures))
            script = joinpath(@__DIR__, "histogram_labels.js")
            vendor = joinpath(@__DIR__, "..", "vendor")
            drawn = JSON.parse(read(`$node $script $vendor $path`, String))
            @test length(drawn) == length(expected)
            for (actual, want) in zip(drawn, expected)
                @test sort(actual["legend_titles"]) == want.titles
                if !isnothing(want.labels)
                    @test sort(actual["legend_labels"]) == want.labels
                end
            end
        end
    end
end
