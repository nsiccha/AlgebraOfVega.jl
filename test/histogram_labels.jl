using TestItemRunner

@testsnippet AoVHistogramLabelFixtures begin
    using AlgebraOfVega, JSON

    rows = (; v=[1.0, 1.5, 2.0, 2.5, 10.0, 10.5, 11.0, 11.5],
            p=repeat(["A", "B"]; inner=4), g=repeat(["a", "b"], 4))
    histogram_figure(sel, facet; color=false) = data(rows) *
        mapping(sel; facet..., (color ? (; color=:g => "Group") : (;))...) * histogram(bins=4)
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
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(fixtures))
            script = joinpath(@__DIR__, "histogram_labels.js")
            vendor = joinpath(@__DIR__, "..", "vendor")
            result = JSON.parse(read(`$node $script $vendor $input`, String))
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
