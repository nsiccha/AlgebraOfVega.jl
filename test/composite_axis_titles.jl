using TestItemRunner

# Where layers share an axis, its title is made of the labels they state; a
# layer without one adds nothing. Vega-Lite draws `Rangebars`, `Errorbars` and
# `BoxPlot` as composite marks, which state their column's name, so a point
# labelled "Difference (%)" with unlabelled `Rangebars` gave the axis title
# "Difference (%), lo" (snag `layer-a-labelled-978a5924`, reporter
# Invoices:clients:bast-unfallregion).

@testsnippet AoVCompositeAxisTitles begin
    using AlgebraOfVega, JSON
    const LABEL = "Difference (%)"

    t = (; y=["a", "b"], mid=[1.0, 2.0], lo=[0.0, 1.0], hi=[2.0, 3.0], lo2=[0.5, 1.5], hi2=[1.5, 2.5],
        n=[1.0, 2.0], err=[0.5, 0.5], panel=["P", "Q"])
    point = data(t) * mapping(:mid => LABEL, :y) * visual(Scatter)
    bare_point = data(t) * mapping(:mid, :y) * visual(Scatter)
    bars(lo=:lo, hi=:hi) = data(t) * mapping(:y, lo, hi) * visual(Rangebars; direction=:x)
    draws = (; y=repeat(["a", "b"]; inner=5), v=[1.0:5.0; 2.0:6.0])
    box = data(draws) * mapping(:v, :y) * visual(BoxPlot)

    # The titles Vega draws on the axes, and the hover texts of boxes.
    function drawn(specs)
        mktempdir(prefix="kb-composite-titles-") do dir
            input = joinpath(dir, "specs.json")
            write(input, JSON.json([Dict("spec" => s) for s in specs]))
            vendor = joinpath(pkgdir(AlgebraOfVega), "vendor")
            JSON.parse(read(`$(Sys.which("node")) $(joinpath(@__DIR__, "histogram_labels.js")) $vendor $input`, String))
        end
    end
    # Each layer's own title for its `ch` axis, `:absent` where it states none.
    function axis_titles(vl, ch="x")
        [get(something(get(l["encoding"][ch], "axis", nothing), Dict()), "title", :absent) for l in vl["layer"]]
    end
end

@testitem "an unlabelled range, error bar or box adds no column name to a labelled axis" setup=[AoVCompositeAxisTitles] tags=[:regression, :translation] begin
    vertical = data(t) * mapping(:n => "Dose", :mid => LABEL) * visual(Scatter) +
        data(t) * mapping(:n, :mid, :err) * visual(Errorbars)
    figures = [
        (point + bars(), ["y", LABEL]),
        (bars() + point, ["y", LABEL]),
        # Two nested intervals.
        (point + bars() + bars(:lo2, :hi2), ["y", LABEL]),
        (vertical, ["Dose", LABEL]),
        (point + box, ["y", LABEL]),
        # Different labels are still joined, a labelled bound's included.
        (point + bars() + data(t) * mapping(:n => "Other", :y) * visual(Scatter), ["y", "$LABEL, Other"]),
        (point + bars(:lo => "Bound"), ["y", "$LABEL, Bound"]),
        # An empty label hides the title.
        (data(t) * mapping(:mid => "", :y) * visual(Scatter) + bars(), ["y"]),
        # The scale's label titles the axis for every layer.
        ((point + bars()) * config(scales=scales(X=(; label="Scale"))), ["y", "Scale"])]
    specs = [to_vegalite(f) for (f, _) in figures]
    if isnothing(Sys.which("node"))
        @test_skip "node is not installed"
    else
        for (result, (_, titles)) in zip(drawn(specs), figures)
            @test sort(result["axis_titles"]) == sort(titles)
        end
        # A box's hover text keeps its column's name.
        hover = JSON.json(only(drawn([to_vegalite(point + box)]))["tooltips"])
        @test occursin("Max of v", hover)
    end
    # Only the axis is left untitled: the encoding keeps no title, so a tooltip
    # and the tables under the figure name the column as before.
    vl = to_vegalite(point + bars())
    @test axis_titles(vl) == [:absent, ""]
    @test !haskey(vl["layer"][2]["encoding"]["x"], "title")
    @test any(r -> r["field"] == "lo", vl["layer"][2]["encoding"]["tooltip"])
end

@testitem "an axis no other layer titles keeps the range's column name" setup=[AoVCompositeAxisTitles] tags=[:regression, :translation] begin
    # No layer has a label.
    @test axis_titles(to_vegalite(bare_point + bars())) == [:absent, :absent]
    @test !haskey(to_vegalite(bars())["encoding"]["x"], "axis") ||
        !haskey(to_vegalite(bars())["encoding"]["x"]["axis"], "title")
    # Each layer has its own x axis.
    for part in ("scale", "axis")
        own = to_vegalite((point + bars()) * config(resolve=Dict(part => Dict("x" => "independent"))))
        @test axis_titles(own) == [:absent, :absent]
    end
    # A label in one panel of a concatenation says nothing about another's axis.
    panels = to_vegalite(vconcat(point, bare_point + bars()))
    found = Any[]
    AlgebraOfVega._each_view(panels) do view
        haskey(view, "mark") && AlgebraOfVega._unit_is_composite(view) &&
            push!(found, get(something(get(view["encoding"]["x"], "axis", nothing), Dict()), "title", :absent))
    end
    @test found == [:absent]
    # Vega-Lite reads no `title` from a fixed `datum`, only its axis's.
    lone(datum) = Dict{String,Any}("layer" => Any[
        Dict{String,Any}("mark" => "rule", "encoding" => Dict{String,Any}("x" => merge(Dict{String,Any}("datum" => 1), datum))),
        Dict{String,Any}("mark" => "errorbar", "encoding" => Dict{String,Any}(
            "x" => Dict{String,Any}("field" => "lo"), "x2" => Dict{String,Any}("field" => "hi")))])
    @test axis_titles(AlgebraOfVega._drop_composite_axis_names!(lone(Dict("title" => "Ref"))))[2] === :absent
    @test axis_titles(AlgebraOfVega._drop_composite_axis_names!(lone(Dict("axis" => Dict{String,Any}("title" => "Ref")))))[2] == ""
end

@testitem "facet panels with unlabelled ranges show the label alone" setup=[AoVCompositeAxisTitles] tags=[:regression, :translation] begin
    faceted(col) = data(t) * (mapping(:mid => LABEL, :y; col) * visual(Scatter) +
        mapping(:y, :lo, :hi; col) * visual(Rangebars; direction=:x))
    vl = to_vegalite(faceted(:panel))
    @test axis_titles(vl["spec"]) == [:absent, ""]
    if isnothing(Sys.which("node"))
        @test_skip "node is not installed"
    else
        titles = only(drawn([vl]))["axis_titles"]
        @test filter(contains(LABEL), titles) == [LABEL, LABEL]
        @test !any(contains("lo"), titles)
    end
end
