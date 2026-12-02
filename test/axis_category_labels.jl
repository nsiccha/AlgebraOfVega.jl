@testitem "Category label rendering keeps separate slots, raw tooltips, and export text" tags=[:translation, :regression, :vsave] begin
    using AlgebraOfVega, JSON
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        rows = (; id=["A", "A  B", "A", "A  B"], n=[1, 2, 1, 2], panel=["P", "P", "Q", "Q"])
        categories = ["A" => "A  B  C", "gap1" => "", "gap2" => "", "A  B" => "A  B  C"]
        fixtures = Any[]
        function fixture(plot, domain, labels; axis="y", marks=4)
            spec = to_vegalite(plot; interactive=false)
            push!(fixtures, (; spec, domain, labels, axis, marks))
        end
        cfg = config(width=260, height=180, scales=scales(Y=(; categories)),
            link=(; group="steps", key=:id))
        base = data(rows) * mapping(:n, :id) * visual(Scatter) * cfg
        raw = to_vegalite(data(rows) * mapping(:n, :id) * visual(Scatter) *
            config(link=(; group="steps", key=:id)); interactive=false)
        fixture(to_vegalite(raw, scales(Y=(; categories))), first.(categories), last.(categories))
        for facet in ((;), (; col=:panel), (; row=:panel), (; layout=:panel))
            plot = data(rows) * mapping(:n, :id; facet...) * visual(Scatter) * cfg
            fixture(plot, first.(categories), last.(categories))
        end
        fixture(data(rows) * mapping(:id, :n) * visual(Scatter) *
            config(width=400, height=180, scales=scales(X=(; categories))),
            first.(categories), last.(categories); axis="x")
        other = base * config(scales=scales(Y=(; categories=["A" => "First", "A  B" => "Second"])))
        fixture(vconcat(base, other), first.(categories), last.(categories); marks=8)
        # Plain values fall back to Vega's default labels. String quoting and
        # special object keys cannot change the lookup or execute expressions.
        ids = ["__proto__", "quote\"\\", "λ", "plain"]
        cats = Any[ids[1] => "Prototype", ids[2] => "quote\"\\", ids[3] => "λ\nline", ids[4]]
        fixture(data((; id=ids, n=1:4)) * mapping(:n, :id) * visual(Scatter) *
            config(scales=scales(Y=(; categories=cats))), ids, ["Prototype", "quote\"\\", "λ\nline", "plain"])
        # JSON numbers have JavaScript's spelling, including 1.0, fractions,
        # negative values and scientific notation.
        nums = [-2.5, 0.0, 1.0, 1e-8]
        fixture(data((; id=nums, n=1:4)) * mapping(:n, :id => nonnumeric) * visual(Scatter) *
            config(scales=scales(Y=(; categories=nums .=> ["negative", "zero", "one", "tiny"]))),
            nums, ["negative", "zero", "one", "tiny"])
        mktempdir() do dir
            input = joinpath(dir, "fixtures.json")
            write(input, JSON.json(fixtures))
            script = joinpath(@__DIR__, "axis_category_labels.js")
            result = JSON.parse(read(`$node $script $(AlgebraOfVega.vega_vendor_dir()) $input`, String))
            @test result["checks"] >= 70
            isempty(result["failures"]) || println(JSON.json(result["failures"]))
            @test isempty(result["failures"])
            @test isempty(result["warnings"])
            # The public static exporter uses the same labels, without any
            # browser runtime postprocessing.
            if isnothing(Sys.which("vl-convert"))
                @test_skip "vl-convert is not installed"
            else
                svgpath = joinpath(dir, "labels.svg")
                vsave(base, svgpath)
                svg = read(svgpath, String)
                @test length(collect(eachmatch(r">A  B  C</text>", svg))) == 2
                @test !occursin(r">gap[12]</text>", svg)
                @test length(collect(eachmatch(r"role=\"graphics-symbol\"", svg))) >= 4
            end
        end
    end
end
