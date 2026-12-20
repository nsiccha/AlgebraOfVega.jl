using TestItemRunner

# A finger needs a larger target than a mouse (snag `used-the-control-4dbb92a0`,
# reporter Portfolio:mobile: on a phone the "Show intervals" switch was 26 px
# high, the frame player's ▶ 28 px and its slider 20 px, a download menu's rows
# 26 px, and a tapped tooltip's text 11 px beside 16 px page text). Where the
# primary pointer is coarse, every control AoV adds to a figure is at least 44 px
# high and Vega's tooltip is set at 14 px; a mouse keeps the compact look.
# Chrome's Blink settings make the primary pointer coarse, as a phone's is: the
# same page loads once with them and once without. The "Show data" bar under a
# captioned figure is one of those controls (snag `show-data-summar-598fd6ea`,
# same reporter: HTMXObjects' disclosure look made it 43.19 px on a phone), so
# the page carries HTMXObjects' `pico_bridge()` beside Pico, as an app's does.
@testitem "touch targets: a coarse pointer gets 44 px controls and 14 px tooltips, a mouse the compact look" setup=[AoVChrome] tags=[:regression, :browser, :touch, :caption] begin
    using AlgebraOfVega, HTMXObjects, JSON
    import AlgebraOfGraphics

    draws = [(; t=Float64(t), g, y=t + (g == "b") + 4 * sin(13d + t), d) for t in 1:6 for g in ("a", "b") for d in 1:40]
    ribbon = data(draws) * mapping(:t, :y; color=:g) * lineribbon(intervals=false) * config(height=80)
    frames = data((; x=[1.0, 2.0, 1.0, 2.0], y=[1.0, 2.0, 2.0, 1.0], t=[1, 1, 2, 2])) *
        mapping(:x, :y) * visual(Scatter) * config(height=80, frame=:t)
    # Clockwise rings: d3-geo reads a counter-clockwise ring as the globe minus the square.
    square(k, x0) = Dict{String,Any}("type" => "Feature", "properties" => Dict{String,Any}("k" => k),
        "geometry" => Dict{String,Any}("type" => "Polygon",
            "coordinates" => [[[x0, 50.0], [x0, 51.0], [x0 + 1, 51.0], [x0 + 1, 50.0], [x0, 50.0]]]))
    geo = Dict{String,Any}("type" => "FeatureCollection", "features" => [square("A", 0.0), square("B", 2.0)])
    regions = data((; k=["A", "B"], v=[1.0, 2.0])) * mapping(:k; color=:v) * geoshape(geo) * config(height=80)
    points = data((; x=[1.0, 2.0, 3.0], y=[2.0, 1.0, 3.0])) * mapping(:x, :y) * visual(Scatter) * config(height=80)

    css = read(joinpath(vega_vendor_dir(), "aov.css"), String)
    @test occursin("@media (pointer: coarse) {", css)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-touch-targets-") do dir
            cards = h.div(; style="width:390px")(
                vdraw(ribbon; id="tt-ribbon"),
                vdraw(frames; id="tt-frames"),
                with_plot_caption(points, "Points"; plot_id="tt-menu"),
                vdraw(regions; id="tt-map"),
            )
            copy_vendorfiles(dir; packages=(:pico,), runtime=false)
            page = replace(to_html(cards; source=:inline), "<head>" => "<head><link rel='stylesheet' href='pico.min.css'>" *
                sprint(show, MIME"text/html"(), pico_bridge()); count=1)
            driver = read(joinpath(@__DIR__, "touch_targets.js"), String)
            cut = first(findlast("</body>", page))
            # Blink's pointer and hover types: 2 is coarse, 1 is none (a phone's touch screen).
            for (coarse, flags) in ((true, ["--blink-settings=primaryPointerType=2,availablePointerTypes=2,primaryHoverType=1,availableHoverTypes=1"]),
                                    (false, String[]))
                name = coarse ? "coarse" : "default"
                fixture = (; coarse, ids=["tt-ribbon", "tt-frames", "tt-menu", "tt-map"])
                write(joinpath(dir, "$name.html"), page[1:prevind(page, cut)] *
                    "<script>window.AOV_FIXTURE=" * replace(JSON.json(fixture), "</" => "<\\/") * ";</script><script>" * driver * "</script>" *
                    page[cut:end])
                output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu $flags
                    --user-data-dir=$(joinpath(dir, "profile-$name")) --window-size=1200,1600
                    --virtual-time-budget=30000 --dump-dom $("file://" * joinpath(dir, "$name.html"))`,
                    joinpath(dir, "$name.log"))
                result = match(r"<pre id=\"aov-touch-targets-results\">([^<]*)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] >= 20
                    @test isempty(report["failures"])
                    @info "touch target browser checks ($name pointer)" checks=report["checks"] sizes=report["sizes"]
                    isempty(report["failures"]) || println(JSON.json(report["failures"]))
                end
            end
        end
    end
end
