using TestItemRunner

# A `config(encoding=…)` override that only adjusts a channel (`axis`, `scale`, `title`, …)
# reaches the layers that have the channel, as the X/Y `scales` keys and the axis limits do
# (snag `config-encoding-1f94e488`, reporter Portfolio). Before, `y = (; axis = …)` over a
# scatter and a zero line gave the `VLines` rule a `y` without a field, and Vega-Lite logged
# `Dropping {"axis":{…}} from channel "y" since it does not contain any data field, datum,
# value, or signal.` on every render.
@testsnippet AoVConfigEncodingLayers begin
    using AlgebraOfVega

    points = data((; name=["a", "b"], value=[1.0, 2.0])) * mapping(:value, :name) * visual(Scatter)
    zero_line = data((; zero=[0.0])) * mapping(:zero) * visual(VLines)
    noticks = config(encoding=(; y=(; axis=(; ticks=false))))
    channel(vl, ch) = [get(l["encoding"], ch, nothing) for l in vl["layer"]]
end

@testitem "an encoding setting reaches only the layers that have its channel" setup=[AoVConfigEncodingLayers] tags=[:translation, :config, :regression] begin
    # The reporter's figure.
    vl = to_vegalite((zero_line + points) * noticks)
    rule_y, points_y = channel(vl, "y")
    @test isnothing(rule_y)
    @test points_y["field"] == "name"
    @test points_y["axis"]["ticks"] === false
    # Both layers have an x, so both take an x setting.
    vl = to_vegalite((zero_line + points) * config(encoding=(; x=(; scale=(; nice=false)))))
    @test all(x -> x["scale"]["nice"] === false, channel(vl, "x"))

    # The same inside a longer sum, where the setting is carried layer by layer.
    more = data((; name=["a"], value=[3.0])) * mapping(:value, :name) * visual(Scatter)
    vl = to_vegalite((zero_line + points) * noticks + more)
    rule_y, points_y, more_y = channel(vl, "y")
    @test isnothing(rule_y)
    @test points_y["axis"]["ticks"] === false
    @test !haskey(something(get(more_y, "axis", nothing), Dict()), "ticks")

    # And in a faceted figure.
    rows = (; name=["a", "b"], value=[1.0, 2.0], arm=["A", "B"])
    faceted = data(rows) * mapping(:value, :name; col=:arm) * visual(Scatter)
    lines = data((; zero=[0.0, 0.0], arm=["A", "B"])) * mapping(:zero; col=:arm) * visual(VLines)
    inner = to_vegalite((lines + faceted) * noticks)["spec"]
    rule_y, points_y = channel(inner, "y")
    @test isnothing(rule_y)
    @test points_y["axis"]["ticks"] === false
end

@testitem "an encoding that defines its channel still reaches every layer" setup=[AoVConfigEncodingLayers] tags=[:translation, :config] begin
    figure = zero_line + points
    for (override, key) in (((; field="zero", type="quantitative"), "field"), ((; datum=1), "datum"),
                            ((; value=0.5), "value"), ((; aggregate="count"), "aggregate"),
                            ((; condition=(; test="true", value=1), scale=nothing), "condition"))
        vl = to_vegalite(figure * config(encoding=(; opacity=override)))
        @test all(o -> haskey(o, key), channel(vl, "opacity"))
    end
    # A tooltip list and `nothing`, which switches a channel off, are whole channels.
    vl = to_vegalite(figure * config(encoding=(; tooltip=[(; field=:zero)])))
    @test all(t -> only(t)["field"] == "zero", channel(vl, "tooltip"))
    vl = to_vegalite(figure * config(encoding=(; tooltip=nothing)))
    @test all(l -> haskey(l["encoding"], "tooltip") && isnothing(l["encoding"]["tooltip"]), vl["layer"])
end

@testitem "Vega-Lite warns about an encoding setting only when no layer takes it" setup=[AoVConfigEncodingLayers] tags=[:translation, :config, :regression] begin
    import JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        figure = zero_line + points
        specs = [to_vegalite(figure; interactive=false),
                 to_vegalite(figure * noticks; interactive=false),
                 to_vegalite(figure * noticks + points; interactive=false),
                 # No layer has a size, and `colour` is not a channel: both stay reported.
                 to_vegalite(figure * config(encoding=(; size=(; scale=(; zero=false)))); interactive=false),
                 to_vegalite(figure * config(encoding=(; colour=(; scale=(; scheme="blues")))); interactive=false)]
        warnings = mktempdir() do dir
            input = joinpath(dir, "specs.json")
            write(input, JSON.json(specs))
            JSON.parse(read(`$node $(joinpath(@__DIR__, "compile_warnings.js")) $(joinpath(@__DIR__, "..", "vendor")) $input`, String))
        end
        @test isempty(warnings[1])
        @test isempty(warnings[2])
        @test isempty(warnings[3])
        @test any(w -> occursin("from channel \"size\"", w), warnings[4])
        @test any(w -> occursin("colour", w), warnings[5])
    end
end
