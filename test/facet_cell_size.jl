using TestItemRunner

# With an unlinked category axis and no size for it, each facet panel is as high
# (or wide) as its own categories need, 20 px each. Vega-Lite 6.5.0 did not get
# there: the figure was blank with `hover_nearest`, a layer without a y failed in
# files too (snag `draw-a-facet-wit-6de8ed85`), a reference line added an empty
# step, and a `.` in the column's name left the panels 0 px high (snag
# `facet-panel-heig-ae6cca9c`). The pinned compilers repair all of it, so AoV
# patches nothing here.
@testsnippet AoVFacetCellSizeFixtures begin
    using AlgebraOfVega, JSON
    # Panel A has 8 lines, B has 6 and C has 4, in both seasons.
    rows = [(; name=n, season=m, line="line $c", x=0.1i + 0.3j + 0.05c)
            for (i, n) in enumerate(["A", "B", "C"]) for (j, m) in enumerate(["Spring", "Summer"])
            for c in 1:(10 - 2i)]
    own_y = config(facet=(; linkyaxes=:none))
    points(; facet...) = data(rows) * mapping(:x, :line; facet...) * visual(Scatter)
    # The same rows with a colour value and a category column whose name has a dot.
    named = [NamedTuple{(:name, :x, Symbol("a.b"), :value)}((r.name, r.x, r.line, 10r.x)) for r in rows]
    dotted(; aes...) = data(named) * mapping(:x, Symbol("a.b"); row=:name, aes...) * visual(Scatter)
    reference = data((; x=[1.05])) * mapping(:x) * visual(VLines)
    note = data((; x=[0.5], note=["limit"])) * mapping(:x; text=:note) * visual(AlgebraOfVega.Makie.Text)
    # Figures whose panels size themselves, and two whose panels do not.
    figures = Dict(
        "grid" => points(; row=:name, col=:season) * own_y,
        "row" => points(; row=:name) * own_y,
        "col" => points(; col=:name) * own_y,
        "wrap" => points(; layout=:name) * own_y,
        "x" => data(rows) * mapping(:line, :x; col=:name) * visual(Scatter) * config(facet=(; linkxaxes=:none)),
        "text" => (points(; row=:name) + note) * own_y,
        "reference" => (points(; row=:name) + reference) * own_y,
        "dotted" => dotted() * own_y,
        "bar" => dotted(; color=:value) * own_y,
        "everything" => (dotted(; color=:value) + reference) * own_y,
        "linked" => points(; row=:name),
        "sized" => points(; row=:name) * own_y * config(height=90),
    )
    # Each panel's size along its categories, in drawing order.
    needed = Dict(k => [160, 120, 80] for k in keys(figures))
    merge!(needed, Dict("grid" => [160, 160, 120, 120, 80, 80], "linked" => [160, 160, 160], "sized" => [90, 90, 90]))
end

@testitem "facet cell size: each panel has the size its categories need" setup=[AoVFacetCellSizeFixtures] tags=[:translation, :facet, :regression] begin
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            # As every renderer draws them: the reference line and the text in each panel.
            specs = Dict("$k $interactive" => AlgebraOfVega._broadcast_cross_source_layers!(to_vegalite(fig; interactive))
                for (k, fig) in figures, interactive in (true, false))
            write(joinpath(dir, "specs.json"), AlgebraOfVega._vl_json(specs))
            script = joinpath(@__DIR__, "facet_cell_size_draw.js")
            drawn = JSON.parse(read(`$node $script $(AlgebraOfVega.vega_vendor_dir()) $(joinpath(dir, "specs.json"))`, String))
            @test length(drawn) == length(specs)
            @testset "$k" for (k, d) in drawn
                figure = first(split(k))
                @test isempty(d["errors"])
                @test [p[figure == "x" ? 1 : 2] for p in d["panels"]] == needed[figure]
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

@testitem "facet cell size: the panels of an exported file have it too" setup=[AoVFacetCellSizeFixtures] tags=[:static, :vsave, :facet, :regression] begin
    # Older vl-convert builds report the same version but lack this repair, so
    # compare the compiler commit. CI pins the converter and never skips.
    exe = something(get(ENV, "AOV_VL_CONVERT", nothing), Sys.which("vl-convert"), "")
    readme = read(joinpath(pkgdir(AlgebraOfVega), "vendor", "README.md"), String)
    compiler = match(r"source commit\s+`([0-9a-f]{40})`", readme)[1]
    build = isempty(exe) ? "" : joinpath(dirname(realpath(exe)), "aov-build.json")
    current = isfile(build) && JSON.parsefile(build)["compiler_source_commit"] == compiler
    if !current && !haskey(ENV, "CI")
        @test_skip "vl-convert with Vega-Lite source $compiler is not installed"
    else
        mktempdir() do dir
            @testset "$k" for (k, fig) in figures
                svg = read(vsave(fig, joinpath(dir, "panels.svg")), String)
                # Each panel's frame, the only backgrounds with a width and a height
                # before the colour bar, which is drawn last and has one too.
                panels = first(split(svg, "role-legend"))
                frames = eachmatch(r"class=\"background\"[^>]* d=\"M[\d.,]+h(?!0v)([\d.]+)v(?!0h)([\d.]+)h", panels)
                @test [parse(Float64, m[k == "x" ? 1 : 2]) for m in frames] == needed[k]
            end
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
        min_checks=400, before_head=capture, window_size="1000,5000", budget=40000)
end
