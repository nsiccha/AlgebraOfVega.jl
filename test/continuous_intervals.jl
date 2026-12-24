using TestItemRunner

# `pointinterval` drew its categories evenly spaced, also when they were numbers
# or dates, so an interval at a true position was put together by hand from two
# `Rangebars` layers and a `Scatter`.
@testsnippet AoVContinuousIntervals begin
    using AlgebraOfVega, Dates
    t = (; x=[1.0, 2.0, 5.0, 12.0], day=Date(2024, 1, 1) .+ Day.([0, 3, 10, 40]), g=["a", "b", "a", "b"],
        q50=[1.0, 2, 3, 2], q025=[0.0, 1, 1, 1], q975=[2.0, 3, 5, 3], q25=[0.5, 1.5, 2, 1.5], q75=[1.5, 2.5, 4, 2.5])
    BANDS = [:q025 => :q975, :q25 => :q75]
    bands(; kw...) = pointinterval(; bands=BANDS, orientation=:vertical, continuous=true, kw...)
    draws = (; x=repeat([1.0, 2.0, 5.0], inner=40), v=repeat(sin.(1:40), 3))
    layers(vl) = vl["layer"]
    refusal(f) = try (f(); "") catch e; e isa ArgumentError ? sprint(showerror, e) : rethrow() end
end

@testitem "pointinterval(continuous=true) draws at the numbers and dates themselves" setup=[AoVContinuousIntervals] tags=[:translation, :tidybayes] begin
    for (x, type, table, analysis) in ((:x, "quantitative", t, bands()), (:day, "temporal", t, bands()),
            (:x, "quantitative", draws, pointinterval(orientation=:vertical, continuous=true)))
        value = table === t ? :q50 : :v
        vl = to_vegalite(data(table) * mapping(x => "Position", value) * analysis)
        @test length(layers(vl)) == 3
        for l in layers(vl)
            enc = l["encoding"]
            @test enc["x"]["field"] == string(x) && enc["x"]["type"] == type
            @test !haskey(enc, "xOffset") && !haskey(enc, "color")
            @test only(e["type"] for e in enc["tooltip"] if e["field"] == string(x)) == type
        end
        # The axis is titled, as a scatter's is; every layer names it alike, since
        # Vega-Lite joins differing titles.
        @test all(l -> l["encoding"]["x"]["title"] == "Position" && !haskey(get(l["encoding"]["x"], "axis", Dict()), "title"), layers(vl))
        # One colour, the default mark colour of the page, not one per position.
        @test all(l -> l["mark"]["style"] == "aov-mark-color", layers(vl)[1:2])
        @test vl["config"]["style"]["aov-mark-color"]["color"] == "#4c78a8"
    end
    # The reader zooms along both axes, as on a scatter.
    zoom = [p for l in layers(to_vegalite(data(t) * mapping(:x, :q50) * bands())) for p in get(l, "params", []) if get(p, "bind", nothing) == "scales"]
    @test sort(only(zoom)["select"]["encodings"]) == ["x", "y"]
    # The axis takes a log scale, as a plain mark's does.
    logged = to_vegalite(data(t) * mapping(:x, :q50) * bands() * config(scales=scales(X=(; scale=log10))))
    @test all(l -> l["encoding"]["x"]["scale"]["type"] == "log", layers(logged))
    # Colours at one position lie over each other; a colour mapping keeps its legend.
    coloured = to_vegalite(data(t) * mapping(:x, :q50; color=:g) * bands())
    @test all(l -> l["encoding"]["color"]["field"] == "g" && !haskey(l["encoding"], "xOffset"), layers(coloured)[1:2])
    fixed = to_vegalite(data(t) * mapping(:x, :q50) * bands() * visual(; color="#c33"))
    @test all(l -> l["mark"]["color"] == "#c33" && !haskey(l["mark"], "style"), layers(fixed)[1:2])
    # Beside a line over the same x, both stay on the continuous axis.
    both = to_vegalite(data(t) * (mapping(:x, :q50) * bands() + mapping(:x, :q50) * visual(Lines)))
    xs(node) = haskey(node, "layer") ? reduce(vcat, xs.(node["layer"])) : [node["encoding"]["x"]["type"]]
    @test xs(both) == fill("quantitative", 4)
    # Lying down, the same holds for `y=`.
    lying = to_vegalite(data(t) * mapping(:q50; y=:x) * pointinterval(; bands=BANDS, continuous=true))
    @test all(l -> l["encoding"]["y"]["type"] == "quantitative", layers(lying))
    # Without the option nothing changes.
    @test all(l -> l["encoding"]["x"]["type"] == "nominal", layers(to_vegalite(data(t) * mapping(:x, :q50) * pointinterval(; bands=BANDS, orientation=:vertical))))
end

@testitem "pointinterval refuses a continuous axis it cannot draw" setup=[AoVContinuousIntervals] tags=[:translation, :tidybayes] begin
    @test occursin("numbers or dates", refusal(() -> to_vegalite(data(t) * mapping(:g, :q50) * bands())))
    @test occursin("numbers or dates", refusal(() -> to_vegalite(data(t) * mapping(:x => nonnumeric, :q50) * bands())))
    @test occursin("dodge_x", refusal(() -> to_vegalite(data(t) * mapping(:x, :q50; dodge_x=:g) * bands())))
    @test occursin("`y=`", refusal(() -> to_vegalite(data(t) * mapping(:q50) * pointinterval(; bands=BANDS, continuous=true))))
end

@testitem "pointinterval(linewidth=…) sets the width of each interval's line" setup=[AoVContinuousIntervals] tags=[:translation, :tidybayes] begin
    widths(analysis) = [l["mark"]["strokeWidth"] for l in layers(to_vegalite(data(t) * mapping(:x, :q50) * analysis))[1:2]]
    @test widths(bands(linewidth=(1.5, 4))) == [1.5, 4.0] && widths(bands(linewidth=3)) == [3.0, 3.0]
    @test widths(pointinterval(; bands=BANDS, orientation=:vertical, linewidth=[1, 5])) == [1.0, 5.0]
    @test widths(bands()) == [1.5, 8.0]
    drawn = to_vegalite(data(draws) * mapping(:x, :v) * pointinterval(orientation=:vertical, linewidth=(1, 3)))
    @test [l["mark"]["strokeWidth"] for l in layers(drawn)[1:2]] == [1.0, 3.0]
    @test occursin("one per interval", refusal(() -> bands(linewidth=(1, 2, 3))))
    @test occursin("positive", refusal(() -> bands(linewidth=(1, -2))))
end
