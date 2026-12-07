# `presorted` keeps a categorical column in the order its rows bring the values
# (snag `aov-presorted-no-a2a88307`): it lowers to Vega-Lite's `"sort": null`,
# which also holds for rows a page sends later (`AoV.updateData`, `update_spec`),
# also when they only reorder the categories the plot draws. A Julia-side
# summary (an interval or ribbon computed from draws) writes its groups in the
# order the rows bring them, so `"sort": null` there is the input's order too.

@testsnippet AoVPresortedFixtures begin
    using AlgebraOfVega
    const AoV = AlgebraOfVega
    const JSON = AlgebraOfVega.JSON
    # The reporter's table: rows in model order, not alphabetical.
    params() = (; parameter=["mu", "log_tau", "theta[1]"], q50=[0.5, 1.5, 2.5])
    bands_table() = (; params()..., q025=[0.1, 1.1, 2.1], q25=[0.3, 1.3, 2.3],
        q75=[0.7, 1.7, 2.7], q975=[0.9, 1.9, 2.9])
    bands_figure(t=bands_table()) = data(t) * mapping(:q50 => "Value"; y=:parameter => presorted) *
        pointinterval(bands=[:q025 => :q975, :q25 => :q75], probs=[0.95, 0.5])
    # Draws per parameter, grouped in a non-alphabetical order.
    draws() = (; parameter=repeat(["mu", "log_tau", "theta[1]", "a"]; inner=25),
        method=repeat(["z", "b"]; outer=50), value=collect(range(-1.0, 1.0; length=100)))
    # Every encoding (or facet channel) of `ch` whose field is `field`, as it
    # was lowered: `(has a sort, the sort)`.
    function sorts(x, ch, field, out=Any[])
        if x isa AbstractDict
            for key in ("encoding", "facet")
                enc = get(x, key, nothing)
                enc isa AbstractDict || continue
                e = get(enc, ch, nothing)
                e isa AbstractDict && get(e, "field", nothing) == field &&
                    push!(out, (haskey(e, "sort"), get(e, "sort", nothing)))
            end
            for (k, v) in x
                k in ("_aov", "_aovSummary") || sorts(v, ch, field, out)
            end
        elseif x isa AbstractVector
            foreach(v -> sorts(v, ch, field, out), x)
        end
        out
    end
    data_order(x, ch, field) = let s = sorts(x, ch, field)
        !isempty(s) && all(==((true, nothing)), s)
    end
    unsorted(x, ch, field) = let s = sorts(x, ch, field)
        !isempty(s) && all(t -> !first(t), s)
    end
    # The colour group of each ribbon group layer, in layer order.
    function groups(x, out=Any[])
        if x isa AbstractDict
            haskey(x, "_lr_group") && push!(out, x["_lr_group"])
            for (k, v) in x
                k == "_aov" || groups(v, out)
            end
        elseif x isa AbstractVector
            foreach(v -> groups(v, out), x)
        end
        out
    end
    # A wide (more x values than the Ribbons | Intervals switch takes)
    # precomputed ribbon whose colours arrive as zeta, alpha, mid.
    ribbon_rows(gs=["zeta", "alpha", "mid"]) = let x = collect(1.0:40.0)
        (; x=repeat(x; outer=length(gs)), m=repeat(sin.(x); outer=length(gs)),
           lo=repeat(sin.(x) .- 1; outer=length(gs)), hi=repeat(sin.(x) .+ 1; outer=length(gs)),
           g=repeat(gs; inner=length(x)))
    end
    ribbon_figure(t; color=:g => presorted) =
        data(t) * mapping(:x, :m; color) * lineribbon(bands=[:lo => :hi], probs=[0.9])
end

@testitem "presorted lowers to sort null on plain marks, interval analyses and facets" setup=[AoVPresortedFixtures] tags=[:translation, :regression] begin
    # The reporter's two figures: the y encoding keeps the rows' order.
    scatter = to_vegalite(data(params()) * mapping(:q50, :parameter => presorted) * visual(Scatter))
    @test scatter["encoding"]["y"] == Dict{String,Any}("field" => "parameter", "type" => "nominal", "sort" => nothing)
    @test occursin("\"sort\":null", AoV._vl_json(scatter))
    @test data_order(to_vegalite(bands_figure()), "y", "parameter")
    # Typed-empty, as a page that fills the table in the browser draws it.
    empty = map(c -> similar(c, 0), bands_table())
    @test data_order(to_vegalite(bands_figure(empty)), "y", "parameter")

    # Quantiles computed from draws: the summary keeps the rows' order.
    computed = to_vegalite(data(draws()) * mapping(:value; y=:parameter => presorted) * pointinterval())
    @test data_order(computed, "y", "parameter")
    @test unique(r["parameter"] for r in computed["data"]["values"]) == ["mu", "log_tau", "theta[1]", "a"]
    vertical = to_vegalite(data(draws()) * mapping(:parameter => presorted, :value) *
        gradient_interval(orientation=:vertical))
    @test data_order(vertical, "x", "parameter")
    # A presorted colour that dodges: the colour and its offset keep the rows' order.
    dodged = to_vegalite(data(draws()) * mapping(:value; y=:parameter, color=:method => presorted) * pointinterval())
    @test data_order(dodged, "color", "method")
    @test data_order(dodged, "yOffset", "method")
    @test unsorted(dodged, "y", "parameter")
    marker = to_vegalite(data(draws()) * mapping(:value; y=:parameter, marker=:method => presorted) * pointinterval())
    @test data_order(marker, "shape", "method")

    # Facets, on a plain layer and on an analysis.
    @test data_order(to_vegalite(data(params()) * mapping(:q50, :q50; row=:parameter => presorted) * visual(Scatter)),
        "row", "parameter")
    @test data_order(to_vegalite(data(draws()) * mapping(:value; y=:method, col=:parameter => presorted) * pointinterval()),
        "column", "parameter")

    # A label after it, and a numeric column, which presorted makes categorical
    # as AlgebraOfGraphics' Presorted does.
    numeric = to_vegalite(data((; k=[3, 1, 2], v=[1.0, 2.0, 3.0])) * mapping(:v, :k => presorted => "K") * visual(Scatter))
    @test numeric["encoding"]["y"] == Dict{String,Any}("field" => "k", "type" => "nominal", "title" => "K", "sort" => nothing)

    # Unchanged: no modifier sorts as Vega-Lite does, a sorter lists its order.
    @test unsorted(to_vegalite(data(params()) * mapping(:q50, :parameter) * visual(Scatter)), "y", "parameter")
    @test unsorted(to_vegalite(data(draws()) * mapping(:value; y=:parameter) * pointinterval()), "y", "parameter")
    @test to_vegalite(data(params()) * mapping(:q50, :parameter => sorter("theta[1]", "mu", "log_tau")) *
        visual(Scatter))["encoding"]["y"]["sort"] == ["theta[1]", "mu", "log_tau"]
    @test AoV._encoding_sort(:x => sorter("b", "a") => presorted) == ["b", "a"]
    @test AoV._encoding_sort(:x => presorted => "X") isa AoV._DataOrder
    @test isnothing(AoV._encoding_sort(:x => "X"))
    # A frame order still needs a sorter's list.
    @test_throws ArgumentError to_vegalite(data(params()) * mapping(:q50, :q50) * visual(Scatter) *
        config(frame=:parameter => presorted))
end

@testitem "Julia-side summaries keep the order the rows bring their groups" setup=[AoVPresortedFixtures] tags=[:translation, :regression] begin
    g = AoV._group_indices(AbstractVector[["b", "a", "b", "c", "a"]], 5)
    @test first.(g) == [("b",), ("a",), ("c",)]
    @test last.(g) == [[1, 3], [2, 5], [4]]
    @test first.(AoV._group_indices(AbstractVector[[2, 2, 1], ["y", "x", "x"]], 3)) == [(2, "y"), (2, "x"), (1, "x")]
    @test isempty(AoV._group_indices(AbstractVector[String[]], 0))
    @test AoV._group_indices(AbstractVector[], 3) == [() => [1, 2, 3]]
    rows = AoV.compute_interval_summary(draws(), "value", "parameter", [0.9], :median)
    @test [r["parameter"] for r in rows] == ["mu", "log_tau", "theta[1]", "a"]
end

@testitem "a presorted ribbon colour keeps its groups in the rows' order" setup=[AoVPresortedFixtures] tags=[:translation, :regression] begin
    vl = to_vegalite(ribbon_figure(ribbon_rows()))
    @test groups(vl)[1:3] == ["zeta", "alpha", "mid"]
    @test data_order(vl, "color", "g")
    plain = to_vegalite(ribbon_figure(ribbon_rows(); color=:g))
    @test groups(plain)[1:3] == ["alpha", "mid", "zeta"]
    @test unsorted(plain, "color", "g")
    # Computed from draws too.
    t = (; x=repeat(1.0:30.0; outer=3 * 4), y=collect(1.0:360.0), draw=repeat(1:4; inner=30, outer=3),
           g=repeat(["zeta", "alpha", "mid"]; inner=120))
    @test groups(to_vegalite(data(t) * mapping(:x, :y; group=:draw, color=:g => presorted) * lineribbon()))[1:3] ==
        ["zeta", "alpha", "mid"]
    # The interval view dodges in the colour scale's order.
    @test AoV._ribbon_dodge_domain(Any["zeta", "alpha", "zeta", "mid"], AoV._DataOrder()) == ["zeta", "alpha", "mid"]
    @test AoV._encoded_sort(Dict{String,Any}("sort" => nothing)) isa AoV._DataOrder
    @test isnothing(AoV._encoded_sort(Dict{String,Any}()))
    # A cell chart's categories follow the main layer's order.
    @test AoV._cell_category_order(:c => presorted, ["b", "a", missing, "b", "c"]) == ["b", "a", "c"]
end

@testitem "presorted in the browser: Vega draws the rows' order, also for rows sent later" setup=[AoVPresortedFixtures, AoVBrowserServer] tags=[:browser, :regression] begin
    sized = config(width=300, height=150)
    scatter(t) = data(t) * mapping(:q50, :parameter => presorted) * visual(Scatter) * sized
    reversed(t) = map(reverse, t)
    named_empty = data((; parameter=String[], q50=Float64[]); name="summary") *
        mapping(:q50, :parameter => presorted) * visual(Scatter) * sized
    page = [to_node(scatter(params()); id="po-scatter"),
        to_node(named_empty; id="po-named"),
        to_node(bands_figure() * sized; id="po-bands"),
        to_node(ribbon_figure(ribbon_rows()) * sized; id="po-ribbon"),
        to_node(ribbon_figure(ribbon_rows(); color=:g) * sized; id="po-ribbon-plain")]
    fixture = (; named=[(; parameter=p, q50=q) for (p, q) in zip(["theta[1]", "mu", "log_tau"], [2.5, 0.5, 1.5])],
        # The same parameters in another order, as rows and as a refreshed
        # spec (what `update_spec` sends).
        bands_reversed=AoV.table_to_rows(reversed(bands_table())),
        scatter_reversed=JSON.parse(AoV._vl_json(AoV._wire_spec(AoV._embed_spec(scatter(reversed(params()));
            width=nothing, height=nothing, fit_width=true)))),
        # Another model's parameters, in an order ascending would not give.
        bands=AoV.table_to_rows((; bands_table()..., parameter=["sigma", "beta", "alpha"])),
        beta=AoV.table_to_rows(ribbon_rows(["beta"])))

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-presorted-") do dir
            html(x) = sprint(show, MIME"text/html"(), x)
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "presorted_order.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head * "<body>" *
                join(html(p) for p in page) *
                "<script>window.AOV_FIXTURE=" * replace(JSON.json(fixture), "</" => "<\\/") * ";</script>" *
                "<script>" * driver * "</script></body>")
            with_page_server(dir) do root
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1600
                    --virtual-time-budget=20000 --dump-dom $(root * "/page.html")`,
                    stderr=joinpath(dir, "chrome.log")), String)
                result = match(r"<pre id=\"aov-presorted-results\">([^<]*)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] == 13
                    @test isempty(report["failures"])
                    @info "presorted browser checks" checks=report["checks"]
                    isempty(report["failures"]) || println(JSON.json(report["failures"]))
                end
            end
        end
    end
end
