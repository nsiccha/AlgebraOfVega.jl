using TestItemRunner

# Shapes the Vega-Lite path draws that AlgebraOfGraphics spells differently or not
# at all. Before, `sdraw*` handed them to AoG unchanged and failed with an internal
# AoG/Makie error (todo `1cbjovi`: nine gallery examples had no static PNG). Each
# now draws, or is refused with an error that names `vdraw` and `vsave`, as the
# other static-path refusals are. The items draw into a `Makie.Figure` through
# `sdraw!`, the same preparation `sdraw_file` saves, since the test environment
# loads no Makie backend.

@testmodule AoVStaticShapes begin
    import AlgebraOfGraphics, Makie
    using AlgebraOfVega
    const ext = Base.get_extension(AlgebraOfVega, :AlgebraOfVegaMakieExt)
    # The plots of type `T` drawn in each panel of an `sdraw!` grid.
    plots_of(grid, T) = [[p for p in ae.axis.scene.plots if p isa T] for ae in grid]
    refusal(f) = try
        f()
        nothing
    catch e
        e
    end
    names_both_renderers(msg) = occursin("vdraw", msg) && occursin("vsave", msg)
end

@testitem "sdraw: a heatmap's color= value is AoG's third positional" setup=[AoVStaticShapes] tags=[:static, :translation] begin
    import AlgebraOfGraphics, Makie
    using .AoVStaticShapes: ext, plots_of, refusal, names_both_renderers
    tbl = (; month=["a", "a", "b", "b"], city=["x", "y", "x", "y"], temp=[1.0, 2.0, 3.0, 4.0])
    spec = data(tbl) * mapping(:month, :city, color=:temp => "Temperature") * visual(Heatmap)

    prep = ext._static_draw_args(spec, nothing).drawable
    @test prep.positional == Any[:month, :city, :temp => "Temperature"]
    @test !haskey(prep.named, :color)
    grid = sdraw!(Makie.Figure()[1, 1], spec)
    hm = only(only(plots_of(grid, Makie.Heatmap)))
    @test hm[3][] == Float32[1 2; 3 4]
    # The AoG spelling draws the same cells.
    aog = data(tbl) * mapping(:month, :city, :temp => "Temperature") * visual(Heatmap)
    @test only(only(plots_of(sdraw!(Makie.Figure()[1, 1], aog), Makie.Heatmap)))[3][] == hm[3][]

    # Cells without a value (a colour only a Vega-Lite encoding override sets).
    binned = data(tbl) * mapping(:temp, :temp) * visual(Heatmap) *
        config(encoding=Dict("color" => Dict("aggregate" => "count", "type" => "quantitative")))
    err = refusal(() -> sdraw!(Makie.Figure()[1, 1], binned))
    @test err isa ArgumentError
    msg = sprint(showerror, err)
    @test occursin("Heatmap", msg) && occursin("histogram()", msg) && names_both_renderers(msg)
end

@testitem "sdraw: an area (Band with x and y) fills from Vega-Lite's baseline" setup=[AoVStaticShapes] tags=[:static, :translation] begin
    import AlgebraOfGraphics, Makie
    using .AoVStaticShapes: ext, plots_of, refusal, names_both_renderers
    # Vega-Lite's area reaches down to zero when the y domain holds it, else to the
    # domain's minimum (`inrange(0, domain('y')) ? 0 : domain('y')[0]`).
    lower_edge(ys) = begin
        spec = data((; t=1:length(ys), y=ys, g=fill("a", length(ys)))) *
            mapping(:t, :y => "Price"; color=:g) * visual(Band; opacity=0.6)
        prep = ext._static_draw_args(spec, nothing).drawable
        @test prep.positional[2] == (:__aov_area_baseline__ => "Price")
        @test prep.positional[3] == (:y => "Price")
        band = only(only(plots_of(sdraw!(Makie.Figure()[1, 1], spec), Makie.Band)))
        @test band.alpha[] == 0.6
        unique(p[2] for p in band[1][])
    end
    @test lower_edge([50.0, 70.0, 60.0]) == [50.0]
    @test lower_edge([-2.0, 3.0, 1.0]) == [0.0]
    @test lower_edge([-5.0, -1.0, -3.0]) == [-5.0]

    # A stack from an encoding override (the figure's or a summand's) is refused,
    # not drawn overlapping; `stack: null` (AoV's own default) is not a stack.
    tbl = (; m=["a", "b", "a", "b"], v=[1.0, 2.0, 3.0, 4.0], c=["p", "p", "q", "q"])
    area = data(tbl) * mapping(:m, :v; color=:c) * visual(Band)
    for spec in (area * config(encoding=Dict("y" => Dict("stack" => "zero"))),
                 area * config(encoding=Dict("y" => Dict("stack" => "zero"))) + data(tbl) * mapping(:m, :v) * visual(Scatter))
        err = refusal(() -> sdraw!(Makie.Figure()[1, 1], spec))
        @test err isa ArgumentError
        msg = sprint(showerror, err)
        @test occursin("stacked area", msg) && names_both_renderers(msg)
    end
    @test !isempty(sdraw!(Makie.Figure()[1, 1], area * config(encoding=Dict("y" => Dict("stack" => nothing)))))
end

@testitem "sdraw: a ridgeline density() draws one row per level over its own extent" setup=[AoVStaticShapes] tags=[:static, :translation, :facet] begin
    import AlgebraOfGraphics, Makie
    using .AoVStaticShapes: plots_of, refusal, names_both_renderers
    vals = Dict("alpha" => [0.0, 0.5, 1.0, 1.5, 2.0], "beta" => [10.0, 12.0, 15.0, 11.0, 13.0])
    tbl = (; parameter=vcat(fill("alpha", 5), fill("beta", 5)), value=vcat(vals["alpha"], vals["beta"]))
    grid = sdraw!(Makie.Figure()[1, 1], data(tbl) * mapping(:value; y=:parameter) * density())
    @test size(grid) == (2, 1)
    for (row, level) in enumerate(("alpha", "beta"))
        band = only(plots_of(grid, Makie.Band)[row])
        xs = first.(band[1][])
        @test (minimum(xs), maximum(xs)) == extrema(vals[level])
    end
    # A given `datalimits` is kept.
    grid = sdraw!(Makie.Figure()[1, 1], data(tbl) * mapping(:value; y=:parameter) * density(datalimits=(-5, 20)))
    @test all(extrema(first.(only(p)[1][])) == (-5.0, 20.0) for p in plots_of(grid, Makie.Band))

    # Beside other marks (a raincloud), Vega-Lite draws them inside each level's panel.
    rain = data(tbl) * mapping(:value; y=:parameter) * (density() + visual(Scatter) + visual(BoxPlot))
    err = refusal(() -> sdraw!(Makie.Figure()[1, 1], rain))
    @test err isa ArgumentError
    msg = sprint(showerror, err)
    @test occursin("raincloud", msg) && names_both_renderers(msg)
end

@testitem "sdraw: Scatter's filled=true is Makie's default, filled=false a hollow marker" setup=[AoVStaticShapes] tags=[:static, :translation] begin
    import AlgebraOfGraphics, Makie
    using .AoVStaticShapes: ext, plots_of
    tbl = (; x=[1.0, 2.0, 3.0], y=[2.0, 1.0, 3.0], g=["a", "b", "a"])
    drawn(spec) = only(only(plots_of(sdraw!(Makie.Figure()[1, 1], spec), Makie.Scatter)))
    transparent = Makie.to_color(:transparent)

    pts = data(tbl) * mapping(:x, :y)
    implicit, explicit = drawn(pts), drawn(pts * visual(Scatter))
    @test implicit.color[] == explicit.color[] != transparent
    @test implicit.strokewidth[] == explicit.strokewidth[] == 0
    styled = drawn(pts * visual(; color=:red, filled=false, size=50))
    @test styled.color[] == transparent && styled.strokecolor[] == Makie.to_color(:red)
    @test styled.markersize[] == drawn(pts * visual(Scatter; markersize=10)).markersize[]

    filled = drawn(data(tbl) * mapping(:x, :y) * visual(Scatter; color=:black, filled=true))
    @test filled.color[] == Makie.to_color(:black) && filled.strokewidth[] == 0

    hollow = drawn(data(tbl) * mapping(:x, :y) * visual(Scatter; color=:red, filled=false))
    @test hollow.color[] == transparent
    @test hollow.strokecolor[] == Makie.to_color(:red) && hollow.strokewidth[] == 1
    # An authored outline wins.
    thick = drawn(data(tbl) * mapping(:x, :y) * visual(Scatter; color=:red, strokecolor=:blue, strokewidth=3, filled=false))
    @test thick.strokecolor[] == Makie.to_color(:blue) && thick.strokewidth[] == 3
    # No colour: the outline takes the colour Makie gives an unmapped marker.
    plain = drawn(data(tbl) * mapping(:x, :y) * visual(Scatter; filled=false))
    @test plain.color[] == transparent
    @test plain.strokecolor[] == Makie.to_color(Makie.to_value(Makie.theme(:markercolor; default=:black)))

    # A colour mapping colours the outline, as Vega-Lite's stroke.
    mapped = data(tbl) * mapping(:x, :y; color=:g) * visual(Scatter; filled=false)
    prep = ext._static_draw_args(mapped, nothing).drawable
    @test haskey(prep.named, :strokecolor) && !haskey(prep.named, :color)
    grid = sdraw!(Makie.Figure()[1, 1], mapped)
    scatters = only(plots_of(grid, Makie.Scatter))
    @test all(p.color[] == transparent for p in scatters)
    @test length(unique(p.strokecolor[] for p in scatters)) == 2
end
