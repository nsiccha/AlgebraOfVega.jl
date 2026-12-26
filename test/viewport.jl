using TestItemRunner

@testitem "viewport mounting on a long offline report" setup=[AoVChrome] tags=[:browser, :regression] begin
    using AlgebraOfVega, Dates
    using HTMX: h
    import HTMXObjects
    html(x) = sprint(show, MIME"text/html"(), x)

    # Five panels on the same calendar, with controls outside the drawing.
    rows = [(; day=Date(2026, 1, 1) + Day(t), panel="Row $k", value=y,
             lo=y-0.8, hi=y+0.8, low=y-0.45, high=y+0.45)
            for k in 1:5 for t in 0:13 for y in (k + 2 + sin(t / 2 + k),)]
    d = data(rows)
    spec = (d * mapping(:day, :lo, :hi; row=:panel) * visual(Band; alpha=0.25) +
            d * mapping(:day, :value; row=:panel) * visual(Lines) +
            d * mapping(:day, :low, :high; row=:panel) * visual(Rangebars) +
            d * mapping(:day, :value; row=:panel) * visual(Scatter)) *
        config(height=100, scales=scales(X=(; domain=("2026-01-01", "2026-01-14"), nice=false),
                                         Y=(; domain=(0, 10), nice=false)))
    key = data((; x=[1, 2, 3, 4], y=[1, 2, 3, 4], g=["A", "A", "B", "B"])) *
        mapping(:x, :y; color=:g) * visual(Scatter) * config(height=180)
    @test html(vdraw(key; id="control")) == html(to_node(key; id="control", mount=:eager))
    @test_throws ArgumentError vdraw(key; mount=:later)
    @test occursin("data-aov-viewport", html(vdraw(key, scales(); mount=:viewport)))
    @test occursin("data-aov-viewport", html(with_plot_caption(key, "Picker"; plot_id="picker",
        auto_remap=(; dims=["g" => "Group"], color=["g"]), mount=:viewport)))

    function panel(i)
        id = "chart-$i"
        if i == 32
            return h.div(; hidden="", id="section")(
                with_plot_caption(spec, "Daily values"; plot_id=id, mount=:viewport))
        end
        vdraw(spec; id, mount=:viewport)
    end
    body = html(h.div([panel(i) for i in 1:63]..., vdraw(key; id="legend", mount=:viewport),
                      vdraw(key; id="eager")))
    @test count("data-aov-viewport=", body) == 64
    @test occursin("min-height: $(ceil(Int, plot_size(spec).height))px", body)

    # Each link lands just below an as-yet undrawn figure. Keep the fixtures
    # far enough apart that following one link cannot mount the next plot.
    points = data([(; panel="Group $i", x, y=i+x) for i in 1:6 for x in 1:4])
    wrap = points * mapping(:x, :y; layout=:panel => "") * (visual(Scatter) + visual(Lines)) *
        config(height=120)
    column = points * mapping(:x, :y; col=:panel) * visual(Scatter) * config(height=120)
    labels = ["Item 100$i" for i in 1:8]
    categories = data([(; panel="Group $i", x=labels[j], y=i+j) for i in 1:6 for j in 1:8]) *
        mapping(:x, :y; layout=:panel => "") * visual(Scatter) *
        config(height=120, columns=1, scales=scales(X=(; categories=labels)))
    function destination(id, figure; hidden=false)
        plot = html(vdraw(figure; id, mount=:viewport))
        initial = ceil(Int, plot_size(figure).height)
        """<article style="width:390px" data-initial="$initial" $(hidden ? "hidden" : "")>$plot</article>
           <section id="after-$id" style="height:4000px">After $id</section>"""
    end
    links = destination("automatic", wrap) *
            destination("authored", wrap * config(columns=3); hidden=true) *
            destination("columns", column) *
            destination("fixed", column * config(width=220)) *
            destination("categories", categories) *
            destination("panels", wrap * config(scales=scales(Y=(; scale=Dict("Group 1" => log10)))))
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-viewport-") do dir
            head = join(html(n) for n in vega_head(; source=:inline))
            page = joinpath(dir, "page.html")
            write(page, """<!doctype html><meta charset="utf-8">
                <style>html{overflow-anchor:none}body{color:#222;background:#fff}html[data-theme=dark] body{color:#eee;background:#111}</style>
                $head<body>$body<div style="height:4000px"></div>$links</body>""")
            node = something(Sys.which("node"))
            driver = joinpath(@__DIR__, "viewport.mjs")
            output = chrome_output(`$node $driver $chrome $page $(joinpath(dir, "profile"))`,
                                   joinpath(dir, "chrome.log"))
            @test occursin("viewport checks passed", output)
            @info strip(output)
        end
    end
end
