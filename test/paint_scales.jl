using TestItemRunner

# A stroke that paints what its fill paints reads the fill scale's domain (snag
# `heatmap-seam-str-266612f1`). A heatmap's seam stroke copies the cells' colour
# encoding, but Vega-Lite gives `stroke` a scale of its own: another layer's
# continuous colour on another column joined the fill's scale and never the
# stroke's, so the fill's domain was about −4…100, the stroke's −4…4, and every
# cell was outlined in another colour, a dark lattice over the heatmap.
@testsnippet AoVPaintScaleFixtures begin
    using AlgebraOfVega, JSON

    cells = [(; east=e, north=n, value=sin(e / 3) * cos(n / 2) * 4, panel=e < 10 ? "A" : "B")
        for n in 0.0:1.0:9.0 for e in 0.0:1.0:19.0]
    marks = [(; east=e, north=n, w=10e, panel=p) for (e, n, p) in ((2.0, 2.0, "A"), (12.0, 5.0, "B"))]
    lines = [(; east=e, north=0.3e + 1, id="a", kind="Event") for e in 0.0:1.0:19.0]
    heat = data(cells) * mapping(:east, :north, :value => "Strain rate") * visual(Heatmap)
    points = data(marks) * mapping(:east, :north; color=:w) * visual(Scatter)
    tracks = data(lines) * mapping(:east, :north; group=:id, color=:kind) * visual(Lines)
    # The same, in panels.
    heat_panels = data(cells) * mapping(:east, :north, :value => "Strain rate"; layout=:panel) * visual(Heatmap)
    points_panels = data(marks) * mapping(:east, :north; color=:w, layout=:panel) * visual(Scatter)

    function units(node, out=Dict{String,Any}[])
        node isa Dict || return out
        haskey(node, "mark") && push!(out, node)
        for key in ("layer", "hconcat", "vconcat", "concat")
            foreach(c -> units(c, out), get(node, key, Any[]))
        end
        haskey(node, "spec") && units(node["spec"], out)
        out
    end
    heat_unit(vl) = only(u for u in units(vl) if AlgebraOfVega._mark_type(u["mark"]) == "rect")
    tie(vl) = get(something(get(heat_unit(vl)["encoding"]["stroke"], "scale", nothing), Dict()), "domainRaw", nothing)
    ref(name) = Dict{String,Any}("expr" => "domain('$name')")
end

@testitem "A stroke that paints what its fill paints reads the fill scale's domain" setup=[AoVPaintScaleFixtures] tags=[:translation, :regression] begin
    # The reporter's figure: points coloured by another column share the fill's scale.
    vl = to_vegalite(heat + points)
    u = heat_unit(vl)
    @test tie(vl) == ref("color")
    @test !haskey(something(get(u["encoding"]["color"], "scale", nothing), Dict()), "domainRaw")
    # The stroke keeps the fill's encoding otherwise, and the fill's colour bar is the only one.
    @test u["encoding"]["stroke"]["field"] == "value" && isnothing(u["encoding"]["stroke"]["legend"])
    # Panels and stacks: the scale named as Vega-Lite names it.
    @test tie(to_vegalite(heat_panels + points_panels)) == ref("color")
    @test tie(to_vegalite(vconcat(heat, points))) == ref("color")
    # Lines coloured by category give the stack's panels a colour scale each.
    @test tie(to_vegalite(vconcat(heat + points, tracks))) == ref("concat_0_color")
    # A stroke on the colour column paints alike (aov-use §4a's seamless map).
    own = to_vegalite(data(cells) * mapping(:east, :north, :value; strokecolor=:value) * visual(Heatmap) + points)
    @test tie(own) == ref("color")
    # A diverging colour's domain is the rows' and its midpoint: the stroke reads it whole.
    @test tie(to_vegalite(heat + points, scales(Color=(; mid=0)))) == ref("color")

    # Left as written, where both scales already read the same domain: a heatmap
    # alone, a written range, and a colour Vega-Lite gives each layer its own
    # scale for (a categorical colour beside it).
    @test isnothing(tie(to_vegalite(heat)))
    @test isnothing(tie(to_vegalite(heat + points, scales(Color=(; colorrange=(-4, 4))))))
    @test isnothing(tie(to_vegalite(heat + tracks)))
    @test isnothing(tie(to_vegalite(heat + tracks + points)))
    # The pass takes its own ties off first: running it again changes nothing.
    vl = to_vegalite(heat + points)
    @test AlgebraOfVega._tie_paint_scales!(deepcopy(vl)) == vl
    # It writes Dicts of its own: a stroke scale shared with the colour's stays untouched.
    shared = Dict{String,Any}("scheme" => "viridis")
    spec = to_vegalite(data(cells) * mapping(:east, :north, :value; strokecolor=:value) * visual(Heatmap) + points)
    enc = heat_unit(spec)["encoding"]
    enc["color"]["scale"] = enc["stroke"]["scale"] = shared
    AlgebraOfVega._tie_paint_scales!(spec)
    @test tie(spec) == ref("color") && shared == Dict("scheme" => "viridis") && enc["color"]["scale"] === shared

    # The model of Vega-Lite's scale names: a categorical colour beside the
    # continuous ones gives each layer its own colour scale, while the one stroke
    # scale stays shared.
    vl = to_vegalite(heat + tracks + points)
    fills, strokes = AlgebraOfVega._vl_scales(vl, "color"), AlgebraOfVega._vl_scales(vl, "stroke")
    @test [fills.scales[x].name for x in units(vl) if haskey(fills.scales, x)] == ["layer_0_color", "layer_1_color", "layer_2_color"]
    @test strokes.scales[heat_unit(vl)].name == "stroke"
    vl = to_vegalite(heat_panels + points_panels)
    fills = AlgebraOfVega._vl_scales(vl, "color")
    @test fills.scales[heat_unit(vl)].name == "color" && fills.scales[heat_unit(vl)].scope == 1
    # A spec the model does not cover answers nothing, and the pass leaves it be.
    @test isnothing(AlgebraOfVega._vl_scales(Dict{String,Any}("repeat" => ["a"], "spec" => Dict{String,Any}()), "color"))
end

@testitem "vsave: a heatmap beside another continuous colour strokes each cell in its own colour" setup=[AoVPaintScaleFixtures] tags=[:static, :vsave, :regression] begin
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        mktempdir() do dir
            # The cells' paths, in the heatmap's rect mark groups (one per panel).
            cell_paints(svg) = [(match(r"fill=\"([^\"]*)\"", p.match)[1], match(r"stroke=\"([^\"]*)\"", p.match)[1])
                for group in eachmatch(r"<g class=\"mark-rect role-mark [^\"]*\"[^>]*>(.*?)</g>"s, svg)
                for p in eachmatch(r"<path [^>]*stroke=\"[^\"]*\"[^>]*>", group[1])]
            for (name, fig) in ("layers" => heat + points, "panels" => heat_panels + points_panels,
                                "stacked" => vconcat(heat + points, tracks))
                paints = cell_paints(read(vsave(fig, joinpath(dir, "$name.svg")), String))
                @test length(paints) == length(cells)
                @test all(((f, s),) -> f == s, paints)
            end
        end
    end
end

@testitem "Seam strokes paint on their fill's scale in the browser, also once the runtime renames it" setup=[AoVPaintScaleFixtures] tags=[:regression, :browser] begin
    using HTMX
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-paint-scales-") do dir
            figures = Dict(
                "layers" => (heat + points) * config(width=300, height=200),
                "panels" => (heat_panels + points_panels) * config(width=200, height=200),
                "stacked" => vconcat((heat + points) * config(width=300, height=200), tracks * config(width=300, height=100)),
                # Re-embedded by the driver with the points recoloured by a category.
                "renamed" => (heat + points) * config(width=300, height=200),
                "recoloured" => (heat + points) * config(width=300, height=200))
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "paint_scales.js"), String)
            plots = join(html(vdraw(figures[id]; id)) for id in keys(figures))
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head * "<body>" * plots *
                "<script>window.AOV_CELLS=" * string(length(cells)) * "</script><script>" * driver * "</script></body>")
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,2000
                --virtual-time-budget=30000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                stderr=joinpath(dir, "chrome.log")), String)
            result = match(r"<pre id=\"aov-paint-scales-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 15
                @test isempty(report["failures"])
                @info "paint scale browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
