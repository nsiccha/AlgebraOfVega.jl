@testitem "image downloads are 2x and light on a dark page" setup=[AoVChrome] tags=[:theme, :browser, :regression] begin
    # A downloaded image is for use outside the page: a PNG has 2 pixels per
    # drawn pixel, and a plot on a dark page is drawn in its light look
    # (`AoV.plotImageURL`, `_lightImageURL` in vendor/aov-runtime.js), from
    # the same spec as the shown view and with its zoom (a pan/zoom, a legend
    # zoom, a facet cell's own zoom), legend selection, shown frame, picker
    # remap, live rows and rows of reference labels, while the shown plot
    # keeps its own state. `theme: 'page'` keeps the page's
    # colours; a light page's image is its own view's, as before.
    # Snag png-export-scale-4d6b72bd.
    using AlgebraOfVega, HTMXObjects, JSON
    using HTMX: h
    @test !isnothing(Base.get_extension(AlgebraOfVega, :AlgebraOfVegaHTMXObjectsExt))
    html(x) = sprint(show, MIME"text/html"(), x)
    xy = (; x=collect(1:40), y=sin.((1:40) ./ 6), g=repeat(["a", "b"], 20))
    grouped = data(xy) * mapping(:x, :y; color=:g) * visual(Scatter) * config(height=200)
    plain = data(xy) * mapping(:x, :y) * visual(Scatter) * config(width=300, height=160)
    # Two reference spans whose labels collide: the page stacks them in two
    # rows above the plot (`_layoutRefLabels`).
    refs = (data((; x=collect(1.0:36.0), y=sin.((1:36) ./ 6))) * mapping(:x, :y) * visual(Lines) +
        data((; from=[30.0, 32.0], to=[32.0, 36.0], span=["nowcast (right truncation)", "forecast"])) *
        mapping(:from, :to; text=:span) * visual(VSpan; color=:ink, alpha=0.07)) * config(width=300, height=160)
    # Selecting group A zooms the axes to its points (x 1 to 5).
    lzoom = data((; x=[1.0, 2, 3, 4, 5, 10, 20, 30, 40, 50], y=[1.0, 2, 3, 4, 5, 10, 20, 30, 40, 50],
        g=[fill("A", 5); fill("B", 5)])) * mapping(:x, :y; color=:g) * visual(Scatter) *
        config(width=300, height=160, legend_zoom=true)
    # Panels with their own axes: a wheel zooms one cell only.
    cells = data((; x=repeat([1.0, 2, 3], 3), y=[400.0, 410, 395, 0.1, -0.2, 0.05, 3, 5, 4],
        panel=repeat(["QT", "coef", "other"], inner=3))) * mapping(:x, :y; col=:panel) * visual(Scatter) *
        config(facet=(; linkxaxes=:none, linkyaxes=:none), width=220, height=110)
    # Frame 1 has 3 points, frame 2 has 5.
    framed = data((; x=collect(1:8), y=[0.1, 0.4, 0.2, 0.5, 0.3, 0.6, 0.8, 0.7], t=[1, 1, 1, 2, 2, 2, 2, 2])) *
        mapping(:x, :y) * visual(Scatter) * config(width=300, height=160, frame=(; field=:t))
    # Log-scale scatter with legend selection and automatic zoom, plus a
    # linear-scale sibling and a vconcat stack (log + linear panels) to verify
    # zero Vega renderer errors and exact zoom/selection restoration across
    # fresh, wheel-zoom, drag, legend-click and reset downloads (decision 1dkq6sw).
    log_rows = (; x=[1.0, 2.0, 5.0, 10.0, 20.0, 50.0, 100.0, 200.0],
        y=[1.0, 4.0, 2.0, 16.0, 8.0, 64.0, 32.0, 128.0],
        g=repeat(["A", "B"], 4))
    log_scatter = data(log_rows) * mapping(:x, :y; color=:g) * visual(Scatter) *
        config(width=300, height=160, scales=scales(X=(; scale=log10), Y=(; scale=log10)))
    lin_scatter = data(log_rows) * mapping(:x, :y; color=:g) * visual(Scatter) *
        config(width=300, height=160)
    stacked = vconcat(
        data(log_rows) * mapping(:x, :y) * visual(Scatter) * config(width=280, height=110, scales=scales(X=(; scale=log10))),
        data(log_rows) * mapping(:x, :y) * visual(Scatter) * config(width=280, height=110);
        linkxaxes=:none)
    # User-authored signal whose name ends in `_translate_delta` (no selection
    # store): must still be carried as user state, not filtered by name match.
    user_sig_spec = to_vegalite(plain; interactive=true)
    push!(get!(user_sig_spec, "params", Any[]), Dict{String,Any}("name" => "custom_translate_delta", "value" => 1))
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
                vdraw(refs; id="ie-refs"),
                vdraw(lzoom; id="ie-lzoom"),
                vdraw(cells; id="ie-cells"),
                vdraw(log_scatter; id="ie-log"),
                vdraw(lin_scatter; id="ie-lin"),
                vdraw(stacked; id="ie-stack"),
                vdraw(user_sig_spec; id="ie-user-sig"),
                h.div(style="--aov-category: light-dark(rgb(1, 2, 3), rgb(4, 5, 6)), rgb(192, 255, 238); " *
                    "--aov-font: 'Courier New', monospace")(vdraw(grouped; id="ie-look"))]
            css = "<style>html{overflow-y:scroll}body{color:rgb(30,40,50);background:rgb(250,248,240);margin:24px}" *
                "html[data-theme=dark]{color-scheme:dark}" *
                "html[data-theme=dark] body{color:rgb(200,210,220);background:rgb(20,24,31)}</style>"
            err_hook = "<script>window.__ieConsoleErrors=[];(function(){var ce=console.error;console.error=function(){" *
                "window.__ieConsoleErrors.push(Array.prototype.slice.call(arguments).map(String).join(' '));" *
                "return ce.apply(this,arguments);};})();</script>"
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "image_export.js"), String)
            file = joinpath(dir, "image_export.html")
            write(file, "<!doctype html><html data-theme='dark'><meta charset='utf-8'>" * css * err_hook * head *
                "<body>" * join(html(p) for p in page) * "<script>" * driver * "</script></body></html>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(tmp, "profile")) --window-size=1200,1400
                --virtual-time-budget=30000 --dump-dom $("file://" * file)`, joinpath(dir, "chrome.log"))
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
