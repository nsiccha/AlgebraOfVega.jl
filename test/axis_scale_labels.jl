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

# An interval's category axis has no title unless the figure gives one. That
# default was written as `axis.title: null`, which Vega-Lite puts before the
# title of the encoding, so no title a figure gave was ever shown (snag
# `interval-axis-ti-2465fd19`, reporter BayesianRegressionModels).
@testsnippet AoVIntervalAxisTitleFixtures begin
    using AlgebraOfVega, JSON
    using Statistics: quantile

    draws = (; g=repeat(1:3; inner=8), p=repeat(["A", "B"], 12), v=[g + sin(7i) for g in 1:3 for i in 1:8])
    summary = let keys = [(g, p) for p in ("A", "B") for g in 1:3]
        cell(g, p) = [v for (gg, pp, v) in zip(draws.g, draws.p, draws.v) if (gg, pp) == (g, p)]
        q(at) = [quantile(cell(g, p), at) for (g, p) in keys]
        (; g=first.(keys), p=last.(keys), v=q(0.5), lo=q(0.025), hi=q(0.975))
    end
    # Every interval analysis, upright and lying: (name, category channel, figure).
    # `group` is the category's selector, `named` further mappings.
    interval_figures(group=:g; named...) = [
        (; name="$(nameof(f)) $orientation$(isempty(kw) ? "" : " bands")", ch=orientation === :vertical ? "x" : "y",
           fig=data(table) * (orientation === :vertical ? mapping(group, :v => "Value"; named...) :
                mapping(:v => "Value"; y=group, named...)) * f(; orientation, kw...))
        for orientation in (:vertical, :horizontal)
        for (f, table, kw) in ((pointinterval, draws, (;)), (pointinterval, summary, (; bands=[:lo => :hi])),
            (gradient_interval, draws, (;)), (dotinterval, draws, (;)))]
    # What each drawn view says of the `ch` axis: its title, and its axis' own.
    function axis_titles(node, ch)
        own = haskey(get(node, "encoding", Dict()), ch) ? [node["encoding"][ch]] : []
        said = Any[(get(e, "title", :absent), get(something(get(e, "axis", nothing), Dict()), "title", :absent)) for e in own]
        for l in get(node, "layer", []); append!(said, axis_titles(l, ch)); end
        haskey(node, "spec") && append!(said, axis_titles(node["spec"], ch))
        unique!(said)
    end
    label_key(ch) = ch == "x" ? :xlabel : :ylabel
    scale_key(ch) = ch == "x" ? :X : :Y
    one(key, value) = NamedTuple{(Symbol(key),)}((value,))
end

@testitem "an interval's category axis takes every title a figure gives it" setup=[AoVIntervalAxisTitleFixtures] tags=[:translation, :config, :tidybayes, :regression] begin
    for (; name, ch, fig) in interval_figures()
        @testset "$name" begin
            # Without a label the categories stand alone, on every layer.
            @test axis_titles(to_vegalite(fig), ch) == [(nothing, :absent)]
            sc = scales(; one(scale_key(ch), (; label="Scale"))...)
            attribute = config(axis=one(label_key(ch), "Axis"))
            @test axis_titles(to_vegalite(fig * attribute), ch) == [("Axis", :absent)]
            @test axis_titles(to_vegalite(fig * config(scales=sc)), ch) == [("Scale", :absent)]
            @test axis_titles(to_vegalite(fig, sc), ch) == [("Scale", :absent)]
            # AoG's order: the axis attribute wins over the scale's label.
            @test axis_titles(to_vegalite(fig * attribute, sc), ch) == [("Axis", :absent)]
            @test axis_titles(to_vegalite(fig * config(encoding=one(ch, (; title="Raw")))), ch) == [("Raw", :absent)]
        end
    end
    # The mapping's label titles it, an empty one hides the title, and the others win over it.
    for (; name, ch, fig) in interval_figures(:g => "Dose")
        @testset "$name, labelled" begin
            @test axis_titles(to_vegalite(fig), ch) == [("Dose", :absent)]
            @test axis_titles(to_vegalite(fig * config(axis=one(label_key(ch), "Axis"))), ch) == [("Axis", :absent)]
        end
    end
    @test all(((; ch, fig),) -> axis_titles(to_vegalite(fig), ch) == [("", :absent)], interval_figures(:g => ""))
end

@testitem "Vega draws the title of an interval's category axis" setup=[AoVIntervalAxisTitleFixtures] tags=[:translation, :tidybayes, :regression] begin
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        cases = Any[]
        add(name, fig, want) = push!(cases, (; name, want=sort!(want), spec=to_vegalite(fig; interactive=false)))
        for (; name, ch, fig) in interval_figures()
            add("$name, no label", fig, ["Value"])
            add("$name, axis attribute", fig * config(axis=one(label_key(ch), "Axis")), ["Axis", "Value"])
            add("$name, raw encoding", fig * config(encoding=one(ch, (; title="Raw"))), ["Raw", "Value"])
        end
        foreach(((; name, fig),) -> add("$name, mapping", fig, ["Dose", "Value"]), interval_figures(:g => "Dose"))
        foreach(((; name, fig),) -> add("$name, empty label", fig, ["Value"]), interval_figures(:g => ""))
        # A line over the same labelled categories shares the one title.
        upright = mapping(:g => "Dose", :v => "Value")
        add("beside a line", data(summary) * upright * (pointinterval(; bands=[:lo => :hi], orientation=:vertical) +
            visual(Lines)), ["Dose", "Value"])
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(cases))
            script, vendor = joinpath(@__DIR__, "histogram_labels.js"), joinpath(@__DIR__, "..", "vendor")
            drawn = JSON.parse(read(`$node $script $vendor $input`, String))
            @test length(drawn) == length(cases)
            for (case, r) in zip(cases, drawn)
                @testset "$(case.name)" begin
                    @test sort(String.(r["axis_titles"])) == case.want
                end
            end
        end
    end
end

@testitem "the panels of a faceted interval chart title their category axes" setup=[AoVIntervalAxisTitleFixtures] tags=[:translation, :config, :tidybayes, :regression] begin
    # One title for all panels where the facet's header is free, as on any other plot.
    for (; name, ch, fig) in interval_figures(:g => "Dose"; col=:p => "", row=:p => "")
        ch == "x" || continue
        @testset "$name" begin
            vl = to_vegalite(fig)
            @test vl["facet"]["column"]["title"] == "Dose"
            @test all(t -> t[2] === nothing, axis_titles(vl, ch))
        end
    end
    # Per-panel titles reach the category axis too.
    for (; name, ch, fig) in interval_figures(; layout=:p)
        @testset "$name, per panel" begin
            key = ch == "x" ? :xlabels : :ylabels
            titles = axis_titles(to_vegalite(fig * config(facet=one(key, :p))), ch)
            @test all(t -> t[2] isa AbstractDict && haskey(t[2], "expr"), titles)
        end
    end
end

@testitem "a ribbon's interval drawing keeps the x title of the ribbon" setup=[AoVIntervalAxisTitleFixtures] tags=[:translation, :config, :tidybayes, :regression] begin
    doses = (; x=repeat([1.0, 2.0, 4.0]; outer=2), c=repeat(["u", "w"]; inner=3), v=[1.0, 2, 3, 2, 3, 4],
        lo=[0.0, 1, 2, 1, 2, 3], hi=[2.0, 3, 4, 3, 4, 5])
    ribbon(x; kw...) = data(doses) * mapping(x, :v => "Value"; kw...) * lineribbon(bands=[:lo => :hi])
    # `sqrt` has no true-x dodge, so its intervals stand on evenly spaced slots.
    for named in ((; color=:c), (;)), more in ((;), (; scale=sqrt)), label in (nothing, "Dose")
        fig = ribbon(isnothing(label) ? :x : :x => label; named...)
        sc = scales(X=(; more..., label="Scale"))
        for (want, vl) in ((something(label, "x"), to_vegalite(fig, scales(X=(; more...)))),
                ("Scale", to_vegalite(fig, sc)), ("Scale", to_vegalite(fig * config(scales=sc))),
                ("Axis", to_vegalite(fig * config(axis=(; xlabel="Axis"), scales=sc))),
                ("Raw", to_vegalite(fig * config(encoding=(; x=(; title="Raw")), scales=sc))))
            views = [vl, vl["_aov"]["ribbonView"]["alt"]]
            for v in views
                titles = axis_titles(v, "x")
                if haskey(v["_aov"], "dodgeX")
                    @test titles == [(nothing, want)]
                elseif v["_aov"]["ribbonView"]["view"] == "intervals"
                    @test titles == [(want, :absent)]
                else
                    @test all(t -> t in ((want, :absent), (:absent, :absent)), titles)
                end
            end
        end
    end
end
