@testitem "Map area selectors preserve categorical colors, strokes and legends" tags=[:translation, :regression, :geoshape] begin
    using AlgebraOfVega, JSON

    rows = (; id=["a", "b", "c"], code=[1, 2, 100])
    boxes = (; id=rows.id, west=[0., 2., 4.], south=zeros(3), east=[1., 3., 5.], north=ones(3))
    features = [Dict("type" => "Feature", "properties" => Dict("id" => id),
        "geometry" => Dict("type" => "Polygon", "coordinates" =>
            [[[x, 0.], [x, 1.], [x+1, 1.], [x+1, 0.], [x, 0.]]]))
        for (id, x) in zip(rows.id, boxes.west)]
    before = deepcopy((rows, boxes, features))
    order = [100, 2, 1]
    fixtures = Any[]
    for (kind, area) in (("geoshape", geoshape(features)), ("geobox", geobox(boxes))),
            (name, channel) in ((:color, "color"), (:strokecolor, "stroke")), faceted in (false, true)
        table = faceted ? (; id=repeat(rows.id, 2), code=repeat(rows.code, 2),
            panel=repeat(["P", "Q"], inner=3)) : rows
        facet = faceted ? (; col=:panel) : (;)
        selector = :code => nonnumeric => sorter(order) => "Code"
        plot = data(table) * mapping(:id; name => selector, facet...) * area
        spec = to_vegalite(plot; interactive=false)
        unit = faceted ? spec["spec"] : spec
        enc = unit["encoding"][channel]
        @test enc["type"] == "nominal"
        @test enc["title"] == "Code"
        @test enc["sort"] == order
        # A plain numeric selector still infers a continuous scale.
        numeric = to_vegalite(data(table) * mapping(:id; name => (:code => "Code"), facet...) * area;
            interactive=false)
        numeric_unit = faceted ? numeric["spec"] : numeric
        @test numeric_unit["encoding"][channel]["type"] == "quantitative"
        @test numeric_unit["transform"] == unit["transform"]
        @test numeric["data"] == spec["data"]
        push!(fixtures, (; kind, channel, faceted, spec, order, marks=length(table.id)))
    end
    @test (rows, boxes, features) == before

    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(fixtures))
            script = joinpath(@__DIR__, "map_selectors.js")
            report = JSON.parse(read(`$node $script $(AlgebraOfVega.vega_vendor_dir()) $input`, String))
            isempty(report["failures"]) || println(JSON.json(report["failures"]))
            @test report["checks"] == 64
            @test isempty(report["failures"])
            @test isempty(report["warnings"])
        end
    end
end
