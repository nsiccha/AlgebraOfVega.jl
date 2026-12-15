using TestItemRunner

@testsnippet AoVHistogramLabelFixtures begin
    using AlgebraOfVega, JSON

    rows = (; v=[1.0, 1.5, 2.0, 2.5, 10.0, 10.5, 11.0, 11.5],
            p=repeat(["A", "B"]; inner=4), g=repeat(["a", "b"], 4))
    histogram_figure(sel, facet; color=false) = data(rows) *
        mapping(sel; facet..., (color ? (; color=:g => "Group") : (;))...) * histogram(bins=4)

    function render_histograms(dir, fixtures)
        input = joinpath(dir, "fixtures.json")
        write(input, JSON.json(fixtures))
        script = joinpath(@__DIR__, "histogram_labels.js")
        vendor = joinpath(@__DIR__, "..", "vendor")
        node = Sys.which("node")
        JSON.parse(read(`$node $script $vendor $input`, String))
    end
end

@testitem "histograms preserve explicit tooltips, opt-outs and the original bins" setup=[AoVHistogramLabelFixtures] tags=[:translation, :regression] begin
    unit(vl) = get(vl, "spec", vl)
    for facet in ((;), (; layout=:p), (; col=:p), (; row=:p))
        hist = histogram_figure(:v => "", facet; color=true)
        vl = to_vegalite(hist)
        enc = unit(vl)["encoding"]
        @test !haskey(unit(vl), "_aovHistogram")
        @test [t["title"] for t in enc["tooltip"]] == ["v", "Count of Records", "Group"]
        if enc["x"]["bin"] != "binned"
            @test enc["tooltip"][1]["bin"] == enc["x"]["bin"]
            @test enc["tooltip"][2]["aggregate"] == enc["y"]["aggregate"] == "count"
        end
        authored = [Dict("field" => "g", "type" => "nominal", "title" => "Custom")]
        for tip in (authored, nothing)
            custom = unit(to_vegalite(hist * config(encoding=(; tooltip=tip))))
            @test custom["encoding"]["tooltip"] == tip
            @test all(t -> get(t, "as", nothing) != "__aov_bin_range", get(custom, "transform", []))
        end
        for attr in (visual(; inspectable=false), visual(; tooltip=false),
                     config(config=(; mark=(; tooltip=false))), config(config=(; bar=(; tooltip=true))))
            @test !haskey(unit(to_vegalite(hist * attr))["encoding"], "tooltip")
        end
    end
    # A range calculated for a facet must leave a like-named category intact.
    clash = data((; rows..., __aov_bin_range=rows.g)) *
        mapping(:v; row=:p, color=:__aov_bin_range) * histogram(bins=4)
    spec = unit(to_vegalite(clash))
    tt = spec["encoding"]["tooltip"]
    @test tt[1]["field"] == last(spec["transform"])["as"]
    @test tt[1]["field"] != tt[3]["field"] == "__aov_bin_range"
end

@testitem "Vega shows each segment's bin, category and own count by default" setup=[AoVHistogramLabelFixtures] tags=[:translation, :regression] begin
    if isnothing(Sys.which("node"))
        @test_skip "node is not installed"
    else
        # Distinct values of one category in a bin catch an accidental raw-x
        # group-by. A second category distinguishes the count from a stack top.
        samples = (; v=[1.1, 1.3, 1.6, 2.4], g=["a", "a", "b", "b"], p=fill("P", 4))
        fixtures = Any[]
        for facet in ((;), (; layout=:p), (; col=:p), (; row=:p))
            fig = data(samples) * mapping(:v => "Size"; color=:g => "", facet...) * histogram(bins=0:1:3)
            push!(fixtures, (; spec=to_vegalite(fig * config(encoding=(; y=(; title="Samples"))))))
            push!(fixtures, (; spec=to_vegalite(fig, scales(Y=(; label="Size")))))
            plain = data(samples) * mapping(:v => "Size"; facet...) * histogram(bins=0:1:3)
            push!(fixtures, (; spec=to_vegalite(plain)))
        end
        results = mktempdir(dir -> render_histograms(dir, fixtures))
        @test length(results) == length(fixtures)
        for (i, result) in enumerate(results)
            tips = result["tooltips"]
            if i % 3 == 0
                @test sort([(t["Size"], t["Count of Records"]) for t in tips]) ==
                    [("1 – 2", "3"), ("2 – 3", "1")]
            else
                key = i % 3 == 1 ? "Samples" : "Size\u2060"
                @test sort([(t["Size"], t["g"], t[key]) for t in tips]) ==
                    [("1 – 2", "a", "2"), ("1 – 2", "b", "1"), ("2 – 3", "b", "1")]
            end
        end
    end
end

@testitem "faceted histogram titles name the source column and counts" setup=[AoVHistogramLabelFixtures] tags=[:translation, :regression] begin
    for facet in ((; col=:p), (; row=:p)), color in (false, true),
            (sel, label) in ((:v, "v"), (:v => "Value (mg)", "Value (mg)"), (:v => "", ""))
        vl = to_vegalite(histogram_figure(sel, facet; color))
        enc = vl["spec"]["encoding"]
        @test enc["x"]["title"] == label
        @test enc["y"]["title"] == "Count of Records"
        @test (enc["x"]["field"], enc["x2"]["field"], enc["y"]["field"]) ==
            ("__bin_lo__", "__bin_hi__", "__count__")
        @test enc["x"]["bin"] == "binned"
        @test enc["x2"] == Dict("field" => "__bin_hi__")
        @test vl["spec"]["transform"][2]["groupby"] ==
            (color ? ["__bin_lo__", "__bin_hi__", "g"] : ["__bin_lo__", "__bin_hi__"])
    end
    # Explicit titles still override defaults.
    vl = to_vegalite(histogram_figure(:v, (; col=:p)) *
        config(encoding=(; x=(; axis=(; title="Bins")), y=(; title="Observations"))))
    @test vl["spec"]["encoding"]["x"]["axis"]["title"] == "Bins"
    @test vl["spec"]["encoding"]["y"]["title"] == "Observations"
end

@testitem "Vega renders histogram axis and tooltip titles without internal fields" setup=[AoVHistogramLabelFixtures] tags=[:translation, :regression] begin
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            fixtures = Any[]
            for facet in ((; col=:p), (; row=:p), (; layout=:p), (;)),
                    color in (false, true), (sel, label) in ((:v, "v"), (:v => "Value (mg)", "Value (mg)"))
                fig = histogram_figure(sel, facet; color) * config(config=(; mark=(; tooltip=true)))
                spec = to_vegalite(fig; interactive=false)
                # Wrapped and unfaceted histograms retain VL's encoding-level binning.
                x_title = sel === :v && (isempty(facet) || haskey(facet, :layout)) ? "v (binned)" : label
                push!(fixtures, (; spec, x_title, color))
            end
            # A title on x2 would get appended to this caller-supplied x title.
            fig = histogram_figure(:v, (; col=:p)) *
                config(encoding=(; x=(; title="Custom bins")), config=(; mark=(; tooltip=true)))
            push!(fixtures, (; spec=to_vegalite(fig; interactive=false), x_title="Custom bins", color=false))
            result = render_histograms(dir, fixtures)
            @test length(result) == length(fixtures)
            for (actual, expected) in zip(result, fixtures)
                @test expected.x_title in actual["axis_titles"]
                @test "Count of Records" in actual["axis_titles"]
                @test all(t -> !occursin("__", t), actual["axis_titles"])
                @test !isempty(actual["tooltips"])
                for tooltip in actual["tooltips"]
                    @test haskey(tooltip, expected.x_title)
                    @test haskey(tooltip, "Count of Records")
                    @test !expected.color || haskey(tooltip, "Group")
                    @test all(k -> !startswith(k, "__"), keys(tooltip))
                end
            end
        end
    end
end
