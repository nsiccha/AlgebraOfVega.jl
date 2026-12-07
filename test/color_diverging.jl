using TestItemRunner

# A diverging colour scale (snag `aov-diverging-co-83edb257`, decision `1rcay14`):
# - `scales(Color=(; colormap=:RdBu))` drew nothing in the browser: AoV wrote
#   `"scheme": "RdBu"`, a name Vega does not know (its name for that palette is
#   `redblue`), and lowering raised no error. ColorBrewer names as AlgebraOfGraphics
#   spells them now become Vega's, a colour vector becomes the scale's range, and a
#   name Vega cannot draw is an `ArgumentError`.
# - `scales(Color=(; mid=0))` draws 0 in the scale's middle colour (Vega-Lite
#   `domainMid`, the domain widened to hold it), on the fill and on a heatmap's seam
#   stroke. Without a `colormap` it takes the page's `--aov-diverging` colours, so it
#   follows light and dark themes.
@testsnippet AoVDivergingFixtures begin
    using AlgebraOfVega
    # The reporter's shape: one column per refit, one row per coordinate, a signed ρ.
    rho(values) = (; transition=collect(1.0:length(values)), coordinate=fill("a", length(values)), value=values)
    heat(values, sc; kw...) = data(rho(values)) *
        mapping(:transition => "Transition", :coordinate => "Coordinate", :value => "ρ") *
        visual(Heatmap) * config(; width=300, height=60, scales=sc, kw...)
    # The encoding of the (one) unit that is coloured.
    units(vl) = haskey(vl, "layer") ? vl["layer"] : [vl]
    enc(vl) = only(u["encoding"] for u in units(vl) if haskey(get(u, "encoding", Dict()), "color"))
    colour(vl) = enc(vl)["color"]
end

@testitem "colormap and palette names take Vega's scheme names" setup=[AoVDivergingFixtures] tags=[:regression, :translation] begin
    sch(cm) = colour(to_vegalite(heat([-1.0, 0.0, 3.0], scales(Color=(; colormap=cm)))))["scale"]
    @test sch(:RdBu) == Dict{String,Any}("scheme" => "redblue")
    @test sch("RdYlBu")["scheme"] == "redyellowblue"
    # ColorSchemes spells it `:BrBg`; ColorBrewer `BrBG`.
    @test sch(:BrBg)["scheme"] == sch(:BrBG)["scheme"] == "brownbluegreen"
    @test sch(:YlGnBu)["scheme"] == "yellowgreenblue"
    # Vega's own names pass through, lowercased as Vega looks them up.
    @test sch(:Viridis)["scheme"] == "viridis"
    @test sch(:blueorange)["scheme"] == "blueorange"
    @test sch(:Spectral)["scheme"] == "spectral"
    # A colour vector, as Makie takes it, is the scale's range, mixed in RGB as Makie mixes
    # it: Vega-Lite's default HCL drew white as orange-pink between blue and red.
    @test sch([:blue, "#ffffff", "red"]) ==
        Dict{String,Any}("range" => Any["blue", "#ffffff", "red"], "interpolate" => "rgb")

    # A named categorical palette takes Vega's name too.
    cats = data((; x=[1.0, 2.0], y=[1.0, 2.0], g=["a", "b"])) * mapping(:x, :y; color=:g) * visual(Scatter)
    @test colour(to_vegalite(cats * config(scales=scales(Color=(; palette=:PuOr)))))["scale"] ==
        Dict{String,Any}("scheme" => "purpleorange")
    @test colour(to_vegalite(cats * config(scales=scales(Color=(; palette=:Set1)))))["scale"] ==
        Dict{String,Any}("scheme" => "set1")
end

@testitem "a colormap Vega cannot draw fails at lowering" setup=[AoVDivergingFixtures] tags=[:regression, :translation] begin
    lower(cm) = to_vegalite(heat([-1.0, 3.0], scales(Color=(; colormap=cm))))
    # refused: Vega draws nothing for a scheme name it does not know (snag `aov-diverging-co-83edb257`)
    err = try lower(:batlow); nothing catch e; e end
    @test err isa ArgumentError
    msg = sprint(showerror, err)
    @test occursin("`colormap=:batlow`", msg)
    @test occursin("`redblue`", msg) && occursin("`:RdBu`", msg)
    @test occursin("colour vector", msg)
    # refused: a one-colour vector has nothing to interpolate (snag `aov-diverging-co-83edb257`)
    @test_throws ArgumentError lower(["red"])
    # refused: `:ink` has no recorded place the runtime could swap (snag `give-one-categor-f6fa34be`)
    @test_throws ArgumentError lower([:ink, :red])
    # refused: Makie's `(name, alpha)` colormap has no Vega-Lite scale form (snag `aov-diverging-co-83edb257`)
    @test_throws ArgumentError lower((:RdBu, 0.5))
    # refused: the same unknown name as a categorical palette (snag `aov-diverging-co-83edb257`)
    cats = data((; x=[1.0], y=[1.0], g=["a"])) * mapping(:x, :y; color=:g) * visual(Scatter)
    @test_throws ArgumentError to_vegalite(cats * config(scales=scales(Color=(; palette=:batlow))))
end

@testitem "mid lowers to domainMid on the fill and the seam stroke" setup=[AoVDivergingFixtures] tags=[:regression, :translation] begin
    vl = to_vegalite(heat([-1.0, 0.0, 3.0], scales(Color=(; mid=0))))
    # The page's `--aov-diverging` colours, mixed in RGB (a white middle stays white).
    want = Dict{String,Any}("domainMid" => 0, "domain" => Dict{String,Any}("unionWith" => Any[0]),
        "interpolate" => "rgb")
    @test colour(vl)["scale"] == want
    # The heatmap's seam stroke paints what the fill paints (`_heatmap_seams!`).
    @test enc(vl)["stroke"]["scale"] == want

    # With a colormap: that scheme around the midpoint; with a colorrange: that domain.
    @test colour(to_vegalite(heat([1.0, 3.0], scales(Color=(; colormap=:RdBu, mid=1)))))["scale"] ==
        Dict{String,Any}("scheme" => "redblue", "domainMid" => 1, "domain" => Dict{String,Any}("unionWith" => Any[1]))
    @test colour(to_vegalite(heat([-1.0, 3.0], scales(Color=(; colorrange=(-2, 4), mid=0)))))["scale"] ==
        Dict{String,Any}("domain" => [-2, 4], "clamp" => true, "domainMid" => 0, "interpolate" => "rgb")

    # A mapped strokecolor on the same scale takes it too, as every Color key does.
    pts = data((; x=[1.0, 2.0], y=[1.0, 2.0], v=[-1.0, 2.0])) *
        mapping(:x, :y; color=:v, strokecolor=:v) * visual(Scatter) * config(scales=scales(Color=(; mid=0)))
    e = enc(to_vegalite(pts))
    @test e["color"]["scale"]["domainMid"] == 0 && e["stroke"]["scale"]["domainMid"] == 0
end

@testitem "mid refusals" setup=[AoVDivergingFixtures] tags=[:regression, :translation] begin
    # refused: Vega-Lite's domainMid is a number (decision `1rcay14`)
    @test_throws ArgumentError to_vegalite(heat([-1.0, 3.0], scales(Color=(; mid="0"))))
    @test_throws ArgumentError to_vegalite(heat([-1.0, 3.0], scales(Color=(; mid=NaN))))
    # refused: the middle colour must lie inside a fixed colorrange (decision `1rcay14`)
    err = try to_vegalite(heat([-1.0, 3.0], scales(Color=(; colorrange=(1, 4), mid=0)))); nothing catch e; e end
    @test err isa ArgumentError && occursin("outside `colorrange=(1, 4)`", sprint(showerror, err))
    # refused: `mid` describes a continuous colour, as `colormap` does (decision `0qhmti5`)
    cats = data((; x=[1.0], y=[1.0], g=["a"])) * mapping(:x, :y; color=:g) * visual(Scatter)
    err = try to_vegalite(cats * config(scales=scales(Color=(; mid=0)))); nothing catch e; e end
    @test err isa ArgumentError && occursin("`mid`", sprint(showerror, err))
end

@testitem "sdraw refuses mid by name" setup=[AoVDivergingFixtures] tags=[:regression, :static] begin
    import AlgebraOfGraphics, Makie
    # refused: Makie has no midpoint, and AoG's `draw` would call `mid` unknown (decision `1rcay14`)
    err = try AlgebraOfGraphics.draw(data(rho([-1.0, 3.0])) * mapping(:transition, :coordinate, :value) *
        visual(Heatmap), scales(Color=(; mid=0))); nothing catch e; e end
    @test err isa ArgumentError
    @test occursin("`mid`", sprint(showerror, err)) && occursin("vsave", sprint(showerror, err))
    # A colorrange without `mid` still reaches AoG.
    @test AlgebraOfVega._static_check_scales(scales(Color=(; colorrange=(-1, 1)))) isa AlgebraOfVega.Scales
end

@testitem "diverging colours in the browser" setup=[AoVDivergingFixtures, AoVBrowserServer] tags=[:regression, :browser, :theme] begin
    using HTMX, JSON
    html(x) = sprint(show, MIME"text/html"(), x)
    mid0 = scales(Color=(; mid=0))
    framed = data((; transition=[1.0, 2.0, 1.0, 2.0], coordinate=fill("a", 4), value=[-1.0, 1.0, -3.0, 1.0],
            t=[1, 1, 2, 2])) * mapping(:transition, :coordinate, :value) * visual(Heatmap) *
        config(width=300, height=60, scales=mid0, frame=(; field=:t, interval=10))
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-color-diverging-") do dir
            page = ["<div id='look'>",
                html(vdraw(heat([-1.0, 0.0, 3.0], mid0); id="dv-mixed")),
                html(vdraw(heat([1.0, 2.0, 3.0], mid0); id="dv-positive")),
                html(vdraw(heat([-1.0, 0.0, 3.0], scales(Color=(; colormap=:RdBu, mid=0))); id="dv-rdbu")),
                html(vdraw(heat([-3.0, 0.0, 3.0], scales(Color=(; colormap=["#0000ff", "#ffffff", "#ff0000"],
                    colorrange=(-3, 3)))); id="dv-vector")),
                html(vdraw(framed; id="dv-frames")),
                "</div><div id='white'>",
                html(vdraw(heat([-1.0, 0.0, 3.0], mid0); id="dv-white")),
                "</div>"]
            style = """<style>
                #look { --aov-diverging: rgb(0, 0, 255), rgb(128, 128, 128), rgb(255, 0, 0); }
                html[data-theme=dark] #look { --aov-diverging: rgb(0, 0, 150), rgb(40, 40, 40), rgb(150, 0, 0); }
                #white { --aov-diverging: rgb(0, 0, 255), rgb(255, 255, 255), rgb(255, 0, 0); }
                </style>"""
            names = vcat(collect(AlgebraOfVega._VEGA_SCHEMES), collect(values(AlgebraOfVega._COLORBREWER_VEGA)))
            schemes = "<script>window.AOV_SCHEMES = $(JSON.json(names));</script>"
            driver = read(joinpath(@__DIR__, "color_diverging.js"), String)
            body = "<body>" * schemes * join(page) * "<script>" * driver * "</script></body>"
            for (source, runtime) in ((:inline, :inline), (:vendor, :linked))
                head = join(html(n) for n in vega_head(; source, runtime, base="/vendor"))
                write(joinpath(dir, "$source.html"), "<!doctype html><meta charset='utf-8'>" * style * head * body)
            end
            function run_page(url, source)
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile-$source")) --window-size=1200,1400
                    --virtual-time-budget=20000 --dump-dom $url`,
                    stderr=joinpath(dir, "chrome-$source.log")), String)
                result = match(r"<pre id=\"aov-diverging-results\">([^<]*)</pre>", output)
                @test !isnothing(result)
                isnothing(result) && return
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 20
                @test isempty(report["failures"])
                @info "diverging colour browser checks" source checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
            run_page("file://" * joinpath(dir, "inline.html"), :inline)
            with_page_server(dir) do root
                run_page(root * "/vendor.html", :vendor)
            end
        end
    end
end
