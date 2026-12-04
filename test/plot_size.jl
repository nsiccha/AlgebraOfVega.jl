@testitem "plot_size inherits composition data and configuration" setup=[AoVTestImports] tags=[:plotsize, :regression] begin
    D(kv...) = Dict{String,Any}(kv...)
    rows = [D("g" => "g$i", "v" => i) for i in 1:30]
    unit = D("mark" => "bar", "encoding" => D(
        "x" => D("field" => "v", "type" => "quantitative"),
        "y" => D("field" => "g", "type" => "nominal")))
    cfg = D("view" => D("step" => 30, "continuousWidth" => 350,
                        "continuousHeight" => 180), "concat" => D("spacing" => 45))
    source = D("values" => rows)

    # The vendored compiler gives each panel a 350×900 plot area. The
    # estimator adds its documented 40 px axis allowance to each dimension.
    for kind in ("hconcat", "vconcat", "concat")
        spec = D(kind => [deepcopy(unit), deepcopy(unit)], "data" => source, "config" => cfg)
        kind == "concat" && (spec["columns"] = 1)
        before = deepcopy(spec)
        expected = kind == "hconcat" ? (; width=825.0, height=940.0) :
                                       (; width=390.0, height=1925.0)
        @test plot_size(spec) == expected
        @test isequal(spec, before)
        @test all(c -> !haskey(c, "data") && !haskey(c, "config"), spec[kind])

        # A local source overrides the inherited source, rather than unioning
        # its categories with those of the parent or of a sibling.
        local_child = spec[kind][2]
        local_child["data"] = D("values" => rows[1:2])
        if kind == "vconcat"
            @test plot_size(spec).height == 1085.0  # 940 + 100 + 45
        end
        local_child["height"] = 60
        local_child["width"] = 50
        @test plot_size(spec).height == (kind == "vconcat" ? 1085.0 : kind == "concat" ? 1925.0 : 940.0)

        spec["spacing"] = 7
        if kind == "hconcat"
            @test plot_size(spec).width == 487.0  # 390 + 90 + 7
        elseif kind == "vconcat"
            @test plot_size(spec).height == 1047.0
        else
            @test plot_size(spec).height == 1887.0
        end
    end

    # Context reaches leaves of nested compositions, and titles are counted
    # only on the view that owns them.
    nested = D("hconcat" => [D("vconcat" => [deepcopy(unit), deepcopy(unit)]), deepcopy(unit)],
               "data" => source, "config" => cfg, "title" => "All panels")
    before = deepcopy(nested)
    @test plot_size(nested) == (; width=825.0, height=1955.0)
    @test isequal(nested, before)

    # Explicitly empty child data must not acquire the parent's categories.
    empty_child = merge(deepcopy(unit), D("data" => D("values" => Any[])))
    empty_stack = D("vconcat" => [empty_child, deepcopy(unit)], "data" => source, "config" => cfg)
    @test plot_size(empty_stack).height == 1205.0  # 220 + 940 + 45
end

@testitem "plot_size honors configured continuous dimensions in units and facets" setup=[AoVTestImports] tags=[:plotsize, :regression] begin
    D(kv...) = Dict{String,Any}(kv...)
    cfg = D("view" => D("continuousWidth" => 350, "continuousHeight" => 180),
            "facet" => D("spacing" => 35))
    unit = D("mark" => "point", "encoding" => D(
        "x" => D("field" => "x", "type" => "quantitative"),
        "y" => D("field" => "y", "type" => "quantitative")))
    @test plot_size(merge(unit, D("config" => cfg))) == (; width=390.0, height=220.0)
    @test plot_size(merge(unit, D("config" => cfg, "width" => 70, "height" => 80))) ==
        (; width=110.0, height=120.0)

    facet = D("facet" => D("field" => "g", "type" => "nominal"), "columns" => 1,
              "spec" => unit)
    source = D("values" => [D("g" => g, "x" => 1, "y" => 2) for g in ("a", "b")])
    before = deepcopy(facet)
    composed = D("hconcat" => [facet, deepcopy(facet)], "config" => cfg, "data" => source)
    @test plot_size(composed) == (; width=800.0, height=455.0)
    @test isequal(facet, before)

    # Nonnumeric optional config values still use the existing fallback.
    invalid = D("view" => D("continuousWidth" => "container", "continuousHeight" => nothing))
    @test plot_size(merge(unit, D("config" => invalid))) == (; width=240.0, height=240.0)
end
