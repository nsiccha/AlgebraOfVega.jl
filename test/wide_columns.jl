using TestItemRunner

# `mapping(:x, [:a, :b])` draws every column of the list, as AlgebraOfGraphics
# does. `vdraw` wrote the list itself as a constant position.

@testsnippet AoVWideColumns begin
    using AlgebraOfVega, Tables
    wide = (; x=[1.0, 2.0, 3.0], a=[1.0, 2.0, 3.0], b=[3.0, 5.0, 4.0], g=["u", "v", "u"])
    message(f) = try f(); "" catch e; e isa ArgumentError ? e.msg : rethrow() end
    enc(s) = s["encoding"]
    drawn(s, ch) = [r[enc(s)[ch]["field"]] for r in s["data"]["values"]]
end

@testitem "a list of columns is drawn from one long table" setup=[AoVWideColumns] tags=[:translation, :regression] begin
    before = deepcopy(wide)
    s = to_vegalite(data(wide) * mapping(:x, [:a, :b]; color=dims(1)) * visual(Lines))
    @test drawn(s, "x") == repeat(wide.x, 2) && drawn(s, "y") == [wide.a; wide.b]
    @test drawn(s, "color") == repeat(["a", "b"]; inner=3) && enc(s)["color"]["sort"] == ["a", "b"]
    # Different columns leave the axis without a title, one label for all titles it.
    @test enc(s)["y"]["title"] == "" && wide == before
    s = to_vegalite(data(wide) * mapping(:x, [:a, :b] .=> "Value"; color=dims(1) => renamer(["First", "Second"]) => "Series") * visual(Lines))
    @test enc(s)["y"]["title"] == "Value" && enc(s)["color"]["title"] == "Series"
    @test enc(s)["color"]["sort"] == ["First", "Second"] && drawn(s, "color") == repeat(["First", "Second"]; inner=3)
    # One label for all does not merge the groups.
    s = to_vegalite(data(wide) * mapping(:x, [:a, :b] .=> "Value"; color=dims(1)) * visual(Lines))
    @test Set(drawn(s, "color")) == Set(["a", "b"])
    # Without `dims` each column is still a line of its own.
    s = to_vegalite(data(wide) * mapping(:x, [:a, :b]) * visual(Lines))
    @test drawn(s, "detail") == repeat(["a", "b"]; inner=3) && !haskey(enc(s), "color")
    # Functions and integer columns in a list, and the table's other columns.
    s = to_vegalite(data(wide) * mapping(1, [2 => (v -> 10v) => "A10", 3]; color=dims(1), marker=:g) * visual(Scatter))
    @test drawn(s, "y") == [10 .* wide.a; wide.b] && Set(drawn(s, "color")) == Set(["A10", "b"])
    @test drawn(s, "shape") == repeat(wide.g, 2)
    # The rows hold each listed column once, not in every copy, unless another
    # channel reads it.
    keys_of(m) = Set(keys(first(to_vegalite(data(wide) * m * visual(Scatter))["data"]["values"])))
    @test keys_of(mapping(:x, [:a, :b])) == Set(["x", "g", "value", "column"])
    @test keys_of(mapping(:x, [:a => (v -> 2v), :b])) == Set(["x", "g", "value", "column"])
    @test keys_of(mapping(:x, [:a, :b]; markersize=:a)) == Set(["x", "g", "a", "value", "column"])
    # Many columns take room for their own values only.
    many = NamedTuple(Symbol("c", i) => fill(1.0, 100) for i in 1:400)
    AlgebraOfVega._resolve_column_selectors(data(many) * mapping([:c1], [:c2]) * visual(Lines))
    spec = data(many) * mapping(:c1, collect(keys(many)); color=dims(1)) * visual(Lines)
    @test (@allocated AlgebraOfVega._resolve_column_selectors(spec)) < 40_000_000
    # The channel picker offers the columns like any category.
    html = string(auto_remap_node("wide-picker", data(wide) * mapping(:x, [:a, :b]; color=dims(1)) * visual(Lines);
        dims=["column" => "Series", "g" => "Group"]))
    @test occursin("Series", html) && occursin("Group", html)
    # Two lists: every combination, or side by side.
    s = to_vegalite(data(wide) * mapping([:x, :a], [:a :b]; row=dims(1), col=dims(2)) * visual(Scatter))
    @test length(s["data"]["values"]) == 12
    @test [r["x value"] for r in s["data"]["values"]] == repeat([wide.x; wide.a], 2)
    @test [r["y value"] for r in s["data"]["values"]] == [repeat(wide.a, 2); repeat(wide.b, 2)]
    s = to_vegalite(data(wide) * mapping([:x, :a], [:a, :b]; color=dims(1)) * visual(Scatter))
    @test drawn(s, "x") == [wide.x; wide.a] && drawn(s, "y") == [wide.a; wide.b]
    @test Set(drawn(s, "color")) == Set(["x, a", "a, b"])
    # Layers with one list share one table; an analysis reads it too.
    s = to_vegalite(data(wide) * mapping(:x, [:a, :b]; color=dims(1)) * (visual(Lines) + visual(Scatter)))
    @test haskey(s["data"], "values") && !any(l -> haskey(l, "data"), s["layer"])
    t = to_vegalite(data(wide) * mapping([:a, :b]; color=dims(1)) * density())
    @test t["transform"][1]["groupby"] == [enc(t)["color"]["field"]]
end

@testitem "listed columns share by input table and retain every layer's other columns" setup=[AoVWideColumns] tags=[:translation, :regression] begin
    table = merge(wide, (; value=wide.x, value_2=wide.a, column=wide.g))
    f(v) = v + 1
    series = [:a => f, :b]
    fig = mapping(:x, series; color=dims(1)) * visual(Lines) +
        mapping(:a, copy(series); color=dims(1)) * visual(Scatter)
    function first_use(t)
        resolved = AlgebraOfVega._resolve_column_selectors(data(t) * fig + data(deepcopy(t)) * fig)
        a, b, c, d = map(AlgebraOfVega.extract_data, resolved.layers)
        @test a === b && c === d && a !== c
        @test Tables.getcolumn(a, :a) == repeat(t.a, 2)
        @test Tables.getcolumn(a, :value_3) == [f.(t.a); t.b]
        @test Tables.getcolumn(a, :column_2) == repeat(["a", "b"]; inner=length(t.x))
        @test :b ∉ Tables.columnnames(a) && :a_computed ∉ Tables.columnnames(a)
    end
    first_use(table)
end

@testitem "a list of columns that cannot be drawn is refused" setup=[AoVWideColumns] tags=[:translation, :regression] begin
    refused(m, viz=visual(Scatter); d=data(wide)) = message(() -> to_vegalite(d * m * viz))
    @test occursin("numbers and categories", refused(mapping(:x, [:a, :g])))
    @test occursin("no column `nope`", refused(mapping(:x, [:a, :nope])))
    @test occursin("is empty", refused(mapping(:x, Symbol[])))
    @test occursin("no list", refused(mapping(:x, :a; color=dims(1))))
    @test occursin("do not have", refused(mapping(:x, [:a, :b]; color=dims(2))))
    @test occursin("gives two columns", refused(mapping(:x, [:a, :b]; color=dims(1) => renamer(["A", "A"]))))
    @test occursin("do not fit together", refused(mapping([:x, :a, :b], [:a, :b])))
    @test occursin("would mix the columns", refused(mapping([:a, :b]), density()))
    @test occursin("dims(…)", refused(mapping(:x, [:a, :b]; group=:g), visual(Lines)))
    @test occursin("bands=", refused(mapping(:x, [:a, :b]; color=dims(1)), lineribbon(bands=[:a => :b])))
    @test occursin("/rows.json", refused(mapping(:x, [:a, :b]); d=data(by_url(wide, "/rows.json"))))
    @test occursin("losses", refused(mapping(:x, [:a, :b]); d=data(wide; name="losses")))
end

@testitem "vdraw and sdraw draw the same groups for a list of columns" setup=[AoVWideColumns] tags=[:static, :translation, :regression] begin
    import AlgebraOfGraphics, Makie
    # Each group's points, as both renderers draw them.
    function static(spec)
        fig = Makie.Figure()
        sdraw!(fig[1, 1], spec)
        sort!([sort!(Tuple.(p[1][])) for c in fig.content if c isa Makie.Axis for p in c.scene.plots if p isa Union{Makie.Lines,Makie.Scatter}])
    end
    function browser(spec, by)
        s = to_vegalite(spec)
        e, rows = enc(s), s["data"]["values"]
        sort!([sort!([(Float64(r[e["x"]["field"]]), Float64(r[e["y"]["field"]])) for r in rows if r[e[by]["field"]] == k])
            for k in unique(r[e[by]["field"]] for r in rows)])
    end
    for (m, by) in ((mapping(:x, [:a, :b]), "detail"), (mapping(:x, [:a, :b]; color=dims(1)), "color"),
            (mapping([:x, :a], [:a, :b]; color=dims(1)), "color"), (mapping(:x, [:a => (v -> 2v), :b]; color=dims(1)), "color"))
        spec = data(wide) * m * visual(Lines)
        @test static(spec) == browser(spec, by)
    end
end

@testitem "a column's own label titles it in both renderers" setup=[AoVWideColumns, AoVLabelledColumns] tags=[:static, :translation, :regression] begin
    import AlgebraOfGraphics, Makie
    frame = Labelled(wide, (; x="Dose (mg)", g="Arm", a="First"))
    title(m, ch) = get(enc(to_vegalite(data(frame) * m * visual(Scatter)))[ch], "title", nothing)
    for sel in (:x, :x => (v -> 2v), 1)
        @test title(mapping(sel, :b), "x") == "Dose (mg)"
    end
    @test title(mapping(:x => "Dose", :b), "x") == "Dose" && isnothing(title(mapping(:x, :b), "y"))
    @test title(mapping(:x, :b; color=:g), "color") == "Arm" == title(mapping(:x, :b; color=:g => sorter("v", "u")), "color")
    # As with a written label, everywhere: tooltips, panels, analyses.
    for (named, written) in ((mapping(:x, :b; col=:g), mapping(:x => "Dose (mg)", :b; col=:g => "Arm")),
            (mapping(:x, :b; color=:g) * linear(), mapping(:x => "Dose (mg)", :b; color=:g => "Arm") * linear()))
        @test to_vegalite(data(frame) * named) == to_vegalite(data(wide) * written)
    end
    # A named or addressed table keeps its labels, and so does a list's table.
    @test enc(to_vegalite(data(frame; name="t") * mapping(:x, :b) * visual(Scatter)))["x"]["title"] == "Dose (mg)"
    s = to_vegalite(data(frame) * mapping(:x, [:a, :b]; color=dims(1)) * visual(Scatter))
    @test enc(s)["x"]["title"] == "Dose (mg)" && enc(s)["color"]["sort"] == ["First", "b"]
    # One label for all names the axis; the columns keep their own names apart.
    for list in ([:a, :b] .=> "Value", [:a => (v -> 2v) => "Value", :b => "Value"])
        local s = to_vegalite(data(frame) * mapping(:x, list; color=dims(1)) * visual(Scatter))
        @test enc(s)["y"]["title"] == "Value" && enc(s)["color"]["sort"] == ["First", "b"]
    end
    fig = Makie.Figure()
    sdraw!(fig[1, 1], data(frame) * mapping(:x, :b) * visual(Scatter))
    @test only(c for c in fig.content if c isa Makie.Axis).xlabel[] == "Dose (mg)"
end
