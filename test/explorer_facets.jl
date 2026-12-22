using TestItemRunner

# The explorer computes its line+ribbon summary in the browser. It grouped the
# rows by x and colour alone, so a faceted figure pooled every panel's rows, and
# the summary rows carried no facet column to split by.
@testitem "explorer: a faceted line+ribbon summarises each panel" tags=[:explorer, :facet, :regression] begin
    using AlgebraOfVega, JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        rows = (; x=repeat([1.0, 2.0], 12), y=[p * 100.0 + i for p in 1:2 for i in 1:12],
            panel=repeat(["p1", "p2"], inner=12), site=repeat(["s1", "s2"], 12))
        sets = Dict("data" => rows)
        script = """
            var controls = CONTROLS, drawn = null, noop = function() {};
            var document = {getElementById: function(id) { return id in controls ? {value: controls[id], checked: false, style: {}} : null; },
                querySelector: function() { return {clientWidth: 800}; }};
            var window = globalThis, vegaEmbed = function(el, spec) { drawn = spec; return Promise.resolve({view: {}}); };
            $(AlgebraOfVega.explorer_js())
            $(AlgebraOfVega.explorer_data_init_js(sets))
            _explorerFilterSelected = {}; _explorerUpdateFilterPills = noop;
            explorerUpdate();
            console.log(JSON.stringify(drawn));
        """
        draw(; kw...) = mktempdir() do dir
            controls = merge(Dict("ex-dataset" => "data", "ex-x" => "x", "ex-y" => "y", "ex-color" => "", "ex-group" => "",
                "ex-col" => "", "ex-row" => "", "ex-mark" => "line+ribbon", "ex-ribbon-levels" => "0.5"),
                Dict(replace(string(k), "_" => "-") => v for (k, v) in kw))
            path = joinpath(dir, "explorer.js")
            write(path, replace(script, "CONTROLS" => JSON.json(controls)))
            JSON.parse(read(`$node $path`, String))
        end
        medians(spec, keys...) = Dict(Tuple(r[k] for k in ("_x", keys...)) => r["_median"] for r in spec["data"]["values"])
        @test medians(draw()) == Dict((1.0,) => 156.0, (2.0,) => 157.0)
        col = draw(; ex_col="panel")
        @test col["facet"] == Dict("column" => Dict("field" => "panel", "type" => "nominal"))
        @test medians(col, "panel") == Dict((1.0, "p1") => 106.0, (2.0, "p1") => 107.0, (1.0, "p2") => 206.0, (2.0, "p2") => 207.0)
        both = draw(; ex_col="panel", ex_row="site")
        @test Set(keys(both["facet"])) == Set(["column", "row"])
        @test length(both["data"]["values"]) == 4
        # Plain marks take the same facet.
        points = draw(; ex_col="panel", ex_mark="point")
        @test points["facet"] == col["facet"] && points["spec"]["width"] == col["spec"]["width"]
        @test points["spec"]["mark"] == "point" && length(points["data"]["values"]) == 24
    end
end
