using TestItemRunner

# A facet with an unlinked category axis and no size for it was blank: Vega-Lite
# sizes each cell by its own categories, `bandspace(datum["distinct_line"], …) *
# child_y_step`, and wrote that text into the nearest-point overlay of
# `hover_nearest`, where `datum` does not exist (snag `draw-a-facet-wit-6de8ed85`).
# A layer without a y read `child_height`, which nothing defined, and failed too,
# in `vsave` files as well. Each cell now defines its own size: `_facetCellSize`
# (vendor/aov-runtime.js) in the browser, `_facet_cell_size_patch!`
# (src/facet_cell_size.jl) for files.
@testsnippet AoVFacetCellSizeFixtures begin
    using AlgebraOfVega, JSON
    # Panel A has 8 lines, B has 6 and C has 4, in both seasons.
    rows = [(; name=n, season=m, line="line $c", x=0.1i + 0.3j + 0.05c)
            for (i, n) in enumerate(["A", "B", "C"]) for (j, m) in enumerate(["Spring", "Summer"])
            for c in 1:(10 - 2i)]
    own_y = config(facet=(; linkyaxes=:none))
    points(; facet...) = data(rows) * mapping(:x, :line; facet...) * visual(Scatter)
    note = data((; x=[0.5], note=["limit"])) * mapping(:x; text=:note) * visual(AlgebraOfVega.Makie.Text)
    # Figures whose panels size themselves, and two whose panels do not.
    figures = Dict(
        "grid" => points(; row=:name, col=:season) * own_y,
        "row" => points(; row=:name) * own_y,
        "col" => points(; col=:name) * own_y,
        "wrap" => points(; layout=:name) * own_y,
        "x" => data(rows) * mapping(:line, :x; col=:name) * visual(Scatter) * config(facet=(; linkxaxes=:none)),
        "text" => (points(; row=:name) + note) * own_y,
        "linked" => points(; row=:name),
        "sized" => points(; row=:name) * own_y * config(height=90),
    )
    unsized = ["grid", "row", "col", "wrap", "x", "text"]
end

@testitem "facet cell size: pages and files define it for the figures that lack it" setup=[AoVFacetCellSizeFixtures] tags=[:translation, :interactive] begin
    has_patch(fig) = occursin(AlgebraOfVega._vendor_asset("aov-runtime.js").patches["_facetCellSize"],
        AlgebraOfVega._standalone_embed_opts(to_vegalite(fig)))
    @test all(k -> has_patch(figures[k]), unsized)
    @test !has_patch(figures["linked"])
    # The runtime runs it once, on every figure.
    runtime = read(joinpath(pkgdir(AlgebraOfVega), "vendor", "aov-runtime.js"), String)
    @test count("self._facetCellSize(vg);", runtime) == 1

    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            # Vega-Lite's own output, and the runtime's patch of it.
            specs = Dict("$k $interactive" => to_vegalite(fig; interactive)
                for (k, fig) in figures, interactive in (true, false))
            write(joinpath(dir, "specs.json"), AlgebraOfVega._vl_json(specs))
            script = joinpath(@__DIR__, "facet_cell_size_patch.js")
            vendor = joinpath(pkgdir(AlgebraOfVega), "vendor")
            compiled = JSON.parse(read(`$node $script $vendor $(joinpath(dir, "specs.json"))`, String))
            @test length(compiled) == length(specs)
            for (k, c) in compiled
                before = JSON.json(c["vega"])
                patched = AlgebraOfVega._facet_cell_size_patch!(c["vega"])
                @test JSON.parse(JSON.json(patched)) == c["patched"]
                figure, interactive = split(k)
                changed = figure in unsized && (interactive == "true" || figure == "text")
                @test (JSON.json(patched) != before) == changed
                # Vega can draw the patched figure; without it, exactly those fail.
                @test isnothing(c["patched_error"])
                @test isnothing(c["error"]) == !changed
            end
        end
    end
end

@testitem "facet cell size: vsave draws a text layer without a y" setup=[AoVFacetCellSizeFixtures] tags=[:static, :vsave] begin
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        mktempdir() do dir
            svg = read(vsave(figures["text"], joinpath(dir, "text.svg")), String)
            # One text in each of the three panels.
            @test count(">limit<", svg) == 3
        end
    end
end

@testitem "facet cell size: panels with their own categories are drawn and answer the pointer" setup=[AoVChrome, AoVFacetCellSizeFixtures] tags=[:regression, :browser, :interactive, :facet] begin
    using HTMX, HTMXObjects
    include(joinpath(@__DIR__, "browser_checks.jl"))
    capture = "<style>html{overflow-y:scroll}</style><script>window.AOV_ERRORS = []; ['error', 'warn'].forEach(k => { " *
        "const o = console[k]; console[k] = function () { window.AOV_ERRORS.push(k + ': ' + [...arguments].map(String).join(' ')); " *
        "return o.apply(console, arguments); }; });</script>"
    # The bare embed draws through vega-embed directly; the page hands its view
    # to the driver (`window.aovBareViews`).
    bare_capture = "<script>(function () { var embed = window.vegaEmbed; window.aovBareViews = {}; " *
        "window.vegaEmbed = function (el, spec, opts) { return embed(el, spec, opts).then(function (r) { " *
        "window.aovBareViews[String(el).replace('#', '')] = r.view; return r; }); }; })();</script>"
    bare = replace(to_html(AlgebraOfVega.VegaSpec(figures["row"], nothing); id="fcs-bare"),
        r"<script [^>]*\bsrc=[^>]*></script>" => "")
    page = join(html(vdraw(figures[k]; id="fcs-$k")) for k in sort!(collect(keys(figures))))
    browser_checks("<div style='width:900px'>" * page * bare_capture * bare * "</div>",
        joinpath(@__DIR__, "facet_cell_size.js"), "aov-facet-cell-size-results";
        min_checks=150, before_head=capture, window_size="1000,5000", budget=40000)
end
