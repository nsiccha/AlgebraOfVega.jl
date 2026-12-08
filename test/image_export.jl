@testitem "image downloads are 2x and light on a dark page" tags=[:theme, :browser, :regression] begin
    # A downloaded image is for use outside the page: a PNG has 2 pixels per
    # drawn pixel, and a plot on a dark page is drawn in its light look
    # (`AoV.plotImageURL`, `_lightImageURL` in vendor/aov-runtime.js), from
    # the same spec as the shown view and with its zoom, legend selection,
    # shown frame, picker remap and live rows, while the shown plot keeps its
    # own state. `theme: 'page'` keeps the page's
    # colours; a light page's image is its own view's, as before.
    # Snag png-export-scale-4d6b72bd.
    using AlgebraOfVega, HTMXObjects, JSON
    using HTMX: h
    @test !isnothing(Base.get_extension(AlgebraOfVega, :AlgebraOfVegaHTMXObjectsExt))
    html(x) = sprint(show, MIME"text/html"(), x)
    xy = (; x=collect(1:40), y=sin.((1:40) ./ 6), g=repeat(["a", "b"], 20))
    grouped = data(xy) * mapping(:x, :y; color=:g) * visual(Scatter) * config(height=200)
    plain = data(xy) * mapping(:x, :y) * visual(Scatter) * config(width=300, height=160)
    # Frame 1 has 3 points, frame 2 has 5.
    framed = data((; x=collect(1:8), y=[0.1, 0.4, 0.2, 0.5, 0.3, 0.6, 0.8, 0.7], t=[1, 1, 1, 2, 2, 2, 2, 2])) *
        mapping(:x, :y) * visual(Scatter) * config(width=300, height=160, frame=(; field=:t))
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-image-export-") do tmp
            dir = get(ENV, "AOV_IMAGE_EXPORT_ARTIFACTS", tmp)
            mkpath(dir)
            page = [with_plot_caption(grouped, "Grouped points"; plot_id="ie-caption"),
                vdraw(plain; id="ie-rows"),
                vdraw(plain * config(theme=:none); id="ie-none"),
                vdraw(framed; id="ie-frame"),
                h.div(style="--aov-category: light-dark(rgb(1, 2, 3), rgb(4, 5, 6)), rgb(192, 255, 238); " *
                    "--aov-font: 'Courier New', monospace")(vdraw(grouped; id="ie-look"))]
            css = "<style>body{color:rgb(30,40,50);background:rgb(250,248,240);margin:24px}" *
                "html[data-theme=dark]{color-scheme:dark}" *
                "html[data-theme=dark] body{color:rgb(200,210,220);background:rgb(20,24,31)}</style>"
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "image_export.js"), String)
            file = joinpath(dir, "image_export.html")
            write(file, "<!doctype html><html data-theme='dark'><meta charset='utf-8'>" * css * head *
                "<body>" * join(html(p) for p in page) * "<script>" * driver * "</script></body></html>")
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(tmp, "profile")) --window-size=1200,1400
                --virtual-time-budget=30000 --dump-dom $("file://" * file)`, stderr=joinpath(dir, "chrome.log")), String)
            write(joinpath(dir, "result.html"), output)
            result = match(r"<pre id=\"image-export-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
                write(joinpath(dir, "receipt.json"), JSON.json(report))
                @test report["checks"] >= 45
                @test isempty(report["failures"])
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
