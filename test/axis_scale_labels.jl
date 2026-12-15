using TestItemRunner

# AoG's axis titles on the Vega-Lite path: a positional scale's `label`
# (`scales(Y=(; label="Draws"))`, as `config(scales=…)` or `to_vegalite(spec, scales)`) and
# the axis attributes `config(axis=(; xlabel, ylabel))`. Before, `label` was dropped with an
# "unknown `Y` scale option" warning and `ylabel` with "not lowered yet", so a `histogram()`
# or `frequency()` count axis, which no mapping labels, could only be titled through the
# raw `config(encoding=…)` (snag `give-a-histogram-608bb036`, reporter ReactiveKernelsPPL:wren).
# AoG's order: the axis attribute, else the scale's `label`, else the mapping's label.

@testsnippet AoVAxisScaleLabelFixtures begin
    using AlgebraOfVega, JSON

    rows = (; v=[1.0, 1.5, 2.0, 2.5, 10.0, 10.5, 11.0, 11.5],
            p=repeat(["A", "B"]; inner=4), g=repeat(["a", "b"], 4))
    hist(facet=(;)) = data(rows) * mapping(:v => "Value"; color=:g, facet...) * histogram(bins=4)
    line = data((; t=[1.0, 2.0, 3.0], y=[2.0, 3.0, 1.0])) * mapping(:t => "Time", :y => "Level") *
        visual(Lines)
    rule = data((; at=[2.0])) * mapping(:at) * visual(VLines)
    # The innermost encoding of a single view or a facet's one view.
    enc(vl) = haskey(vl, "spec") ? vl["spec"]["encoding"] : vl["encoding"]
    ys(vl) = [get(l["encoding"], "y", nothing) for l in vl["layer"]]
end

@testitem "a positional scale's label titles its axis, a histogram's count axis included" setup=[AoVAxisScaleLabelFixtures] tags=[:translation, :config, :regression] begin
    sc = scales(X=(; label="Bins"), Y=(; label="Draws"))
    for facet in ((;), (; col=:p), (; row=:p), (; layout=:p))
        inline = (@test_logs to_vegalite(hist(facet) * config(scales=sc)))
        positional = (@test_logs to_vegalite(hist(facet), sc))
        for vl in (inline, positional)
            e = enc(vl)
            @test e["y"]["title"] == "Draws"
            @test e["x"]["title"] == "Bins"
            # The bin end's encoding has no title of its own, so a later `x` title stays whole.
            @test !haskey(get(e, "x2", Dict()), "title")
        end
        @test enc(inline)["y"] == enc(positional)["y"]
    end
    # A title every panel shares goes to the hidden row header, as AoG's single y label does,
    # in both forms (the positional form on a bare drawable skipped it before).
    for vl in (to_vegalite(hist((; row=:p => "")) * config(scales=sc)), to_vegalite(hist((; row=:p => "")), sc))
        @test vl["facet"]["row"]["title"] == "Draws"
        @test isnothing(enc(vl)["y"]["axis"]["title"])
    end
    # A mapping label too, as `to_vegalite(spec)` spans it.
    rowdef(vl) = haskey(vl, "facet") ? vl["facet"]["row"] : vl["encoding"]["row"]
    pts = data(rows) * mapping(:v, :v => "Level"; row=:p => "") * visual(Scatter)
    @test rowdef(to_vegalite(pts))["title"] == "Level"
    @test rowdef(to_vegalite(pts, scales(X=(; nice=false))))["title"] == "Level"
    # The unfaceted count is an aggregate without a field, which reads the y scale.
    @test enc(to_vegalite(hist() * config(scales=sc)))["y"]["aggregate"] == "count"
    # `frequency()`'s count axis too.
    freq = data(rows) * mapping(:p) * frequency()
    @test enc(to_vegalite(freq * config(scales=scales(Y=(; label="Rows")))))["y"]["title"] == "Rows"
    # In place of the mapping's label on a mapped axis.
    vl = to_vegalite(line * config(scales=scales(Y=(; label="Draws"))))
    @test vl["encoding"]["y"]["title"] == "Draws" && vl["encoding"]["x"]["title"] == "Time"
    # Beside other keys of the same scale.
    vl = to_vegalite(line * config(scales=scales(Y=(; label="Draws", scale=log10))))
    @test vl["encoding"]["y"]["title"] == "Draws" && vl["encoding"]["y"]["scale"]["type"] == "log"
    # `nothing` keeps the mapping's label, as in AoG; `""` hides the title, as `:y => ""` does.
    @test to_vegalite(line, scales(Y=(; label=nothing)))["encoding"]["y"]["title"] == "Level"
    @test to_vegalite(line, scales(Y=(; label="")))["encoding"]["y"]["title"] == ""
end

@testitem "axis titles follow AoG's order: axis attribute, scale label, mapping label" setup=[AoVAxisScaleLabelFixtures] tags=[:translation, :config, :regression] begin
    # `config(axis=(; ylabel))` alone, with no "not lowered" warning.
    vl = (@test_logs to_vegalite(hist() * config(axis=(; ylabel="Draws", xlabel="Bins"))))
    @test enc(vl)["y"]["title"] == "Draws" && enc(vl)["x"]["title"] == "Bins"
    # The axis attribute wins over the scale's label, in both scale forms.
    both = hist() * config(axis=(; ylabel="Axis"), scales=scales(Y=(; label="Scale")))
    @test enc(to_vegalite(both))["y"]["title"] == "Axis"
    @test enc(to_vegalite(hist() * config(axis=(; ylabel="Axis")), scales(Y=(; label="Scale"))))["y"]["title"] == "Axis"
    # The raw encoding, Vega-Lite's escape hatch, still wins in the `config(...)` form.
    raw = hist() * config(scales=scales(Y=(; label="Scale")), encoding=(; y=(; title="Raw")))
    @test enc(to_vegalite(raw))["y"]["title"] == "Raw"
    # One title per axis: a `Dict` is refused and names the per-panel spelling.
    @test_throws r"ylabels" to_vegalite(line * config(scales=scales(Y=(; label=Dict("A" => "a")))))
    @test_throws r"ylabels" to_vegalite(line * config(axis=(; ylabel=Dict("A" => "a"))))
    # Another key on the scale still warns.
    @test_logs (:warn, r"unknown `Y` scale option `lable`") match_mode=:any to_vegalite(line * config(scales=scales(Y=(; lable="x"))))
end

@testitem "a scale label reaches only layers drawn with its axis, and their tooltip rows" setup=[AoVAxisScaleLabelFixtures] tags=[:translation, :config, :regression] begin
    vl = to_vegalite((line + rule) * config(scales=scales(Y=(; label="Draws"), X=(; label="When"))))
    line_y, rule_y = ys(vl)
    @test line_y["title"] == "Draws"
    @test isnothing(rule_y)
    @test all(l -> l["encoding"]["x"]["title"] == "When", vl["layer"])
    # A generated tooltip row names the column as its axis does.
    pts = data((; t=[1.0, 2.0], y=[2.0, 3.0])) * mapping(:t => "Time", :y => "Level") * visual(Scatter)
    tt = to_vegalite(pts * config(scales=scales(Y=(; label="Draws"))))["encoding"]["tooltip"]
    @test only(filter(r -> r["field"] == "y", tt))["title"] == "Draws"
    @test only(filter(r -> r["field"] == "t", tt))["title"] == "Time"
    # An empty title hides the axis title; the tooltip row keeps its name.
    tt = to_vegalite(pts * config(scales=scales(Y=(; label=""))))["encoding"]["tooltip"]
    @test only(filter(r -> r["field"] == "y", tt))["title"] == "Level"
end

@testitem "Vega draws a scale label as the axis title and the count tooltip's name" setup=[AoVAxisScaleLabelFixtures] tags=[:translation, :regression] begin
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            fixtures = Any[]
            for facet in ((;), (; col=:p), (; layout=:p)), positional in (false, true)
                fig = hist(facet) * config(config=(; mark=(; tooltip=true)))
                sc = scales(X=(; label="Bins"), Y=(; label="Draws"))
                spec = positional ? to_vegalite(fig, sc; interactive=false) :
                    to_vegalite(fig * config(scales=sc); interactive=false)
                push!(fixtures, (; spec))
            end
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(fixtures))
            # The histogram-labels driver renders each spec and reads its axis titles and
            # the bars' evaluated tooltips.
            script = joinpath(@__DIR__, "histogram_labels.js")
            vendor = joinpath(@__DIR__, "..", "vendor")
            result = JSON.parse(read(`$node $script $vendor $input`, String))
            @test length(result) == length(fixtures)
            for actual in result
                @test "Draws" in actual["axis_titles"]
                @test "Bins" in actual["axis_titles"]
                @test !("Count of Records" in actual["axis_titles"])
                @test all(t -> !occursin(",", t), actual["axis_titles"])
                @test !isempty(actual["tooltips"])
                @test all(t -> haskey(t, "Draws") && haskey(t, "Bins"), actual["tooltips"])
            end
        end
    end
end
