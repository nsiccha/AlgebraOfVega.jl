using TestItemRunner

# HTMXObjects' `htmx(...; scripts=:after_paint)` (0.1.258) paints a page
# before its head scripts run: every classic head script, `vega_head`'s
# Vega trio and AoV runtime included, waits in `<template id="htmxo-scripts">`
# and runs after the first paint. AoV's inline scripts sit in the body and run
# while the page parses, so a bare `AoV.embed(…)` threw `AoV is not defined`
# and the figure stayed empty (todo `1awdn5j`, from HTMXObjects snag
# `static-page-head-9be07279`). Each script that calls into the runtime now
# waits for it through `htmxoReady` (`_runtime_js`, src/AlgebraOfVega.jl).
#
# The page has the reporter's shape (a tabset holding key figures, a captioned
# figure with its picker, a table with cell charts), plus a figure whose rows a
# script right after it replaces, `vega_controls`, the explorer, and htmx swaps
# after load that bring a figure, its new rows and a new spec for a page
# figure. It runs in both modes; the blocking page is the control that the same
# checks hold where the runtime is parsed first. Red on base `ec71ce4`: both
# after-paint pages draw no figure.
@testitem "figures draw on an HTMXObjects page whose scripts run after the first paint" setup=[AoVChrome, AoVBrowserServer] tags=[:regression, :browser] begin
    using AlgebraOfVega, HTMXObjects, JSON
    using HTMX: h, Raw
    # The mode this tests (HTMXObjects 0.1.258, `3aa86be`).
    @test pkgversion(HTMXObjects) >= v"0.1.258"
    html(x) = sprint(show, MIME"text/html"(), x)
    pts(n) = (; x=collect(1.0:n), y=collect(1.0:n) .^ 2, g=[isodd(i) ? "A" : "B" for i in 1:n],
        k=[i <= 2 ? "lo" : "hi" for i in 1:n])
    fig(n) = data(pts(n)) * mapping(:x, :y; color=:g) * visual(Scatter) * config(height=120)
    cell_rows = (; site=repeat(["N", "S", "W"], inner=2), kind=repeat(["a", "b"], 3), n=[3, 1, 2, 5, 0, 4])
    driver = read(joinpath(@__DIR__, "after_paint.js"), String)

    function page(mode, aov_runtime)
        cells = cell_charts(data(cell_rows) * mapping(:kind, :n; layout=:site) * visual(BarPlot))
        table = sortable_table(["District", "Firms"], [h.tr(h.td(s), cells[s]) for s in ("N", "S", "W")]; id="ap-table")
        key_figures = h.div(; class="grid")(h.article(h.p("Cases"), h.strong("1,234")),
            h.article(h.p("Districts"), h.strong("12")))
        caption = with_plot_caption(fig(4), "Cases by week"; plot_id="ap-caption",
            auto_remap=(; dims=["g" => "Group", "k" => "Kind"], pinned=:row, color=["g"]))
        tabs = tabset("Overview" => h.div(key_figures, caption, table,
                          vdraw(fig(3); id="ap-update"), update_data("ap-update", pts(6))),
                      "Detail" => h.div(vdraw(fig(4); id="ap-hidden")); names=["overview", "detail"])
        head = [vega_head(; source=:vendor, base="/vendor", runtime=aov_runtime, actions=true);
                h.link(; rel="icon", href="data:,")]
        # The driver comes first, so it sees the parse and every warning.
        html(htmx(h.script(Raw("window.AOV_AP_MODE = '$(mode)';\n" * driver)),
            h.main(; class="container", style="width:1000px")(vega_controls(), tabs,
                h.div(; id="ap-swap", hx_get="frag-figure.html", hx_trigger="load"),
                h.div(; id="ap-scripts", hx_get="frag-update.html", hx_trigger="ap-next from:body"),
                explorer_widget(pts(5); default_x="x", default_y="y", default_color=:g, height=150));
            assets="assets/vendor", runtime=:linked, pico_version=HTMXObjects._PICO_VERSION,
            scripts=mode, extra_head=head))
    end

    pages = Dict("after-inline" => page(:after_paint, :inline), "after-linked" => page(:after_paint, :linked),
                 "blocking" => page(:blocking, :inline))
    # Each after-paint page holds the runtime in the loader's template, not in
    # a parsed head: linked by its file name, inline by its first line.
    runtime = r"aov-runtime\.js|window\.AoV = window\.AoV \|\|"
    for name in ("after-inline", "after-linked")
        head = match(r"<head>(.*)</head>"s, pages[name])[1]
        template = match(r"<template id=\"htmxo-scripts\">(.*?)</template>"s, head)
        @test !isnothing(template) && occursin(runtime, template[1]) &&
              !occursin(runtime, replace(head, template.match => ""))
    end
    # A figure's embed waits for the runtime, and nothing else changed.
    @test occursin("<script>(window.htmxoReady||function(f){f()})(function(){AoV.embed('ap-hidden', {", pages["blocking"])

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-after-paint-") do dir
            foreach(((name, p),) -> write(joinpath(dir, "$name.html"), p), pages)
            write(joinpath(dir, "frag-figure.html"), html(vdraw(fig(5); id="ap-swapped")))
            write(joinpath(dir, "frag-update.html"),
                html(update_data("ap-swapped", pts(7))) * html(update_spec("ap-update", fig(8))))
            HTMXObjects.copy_vendorfiles(joinpath(dir, "assets", "vendor"); pages=collect(values(pages)))
            with_page_server(dir) do root
                for name in sort(collect(keys(pages)))
                    output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                        --user-data-dir=$(joinpath(dir, "profile-$name")) --window-size=1200,1400
                        --virtual-time-budget=60000 --dump-dom $(root * "/$name.html")`,
                        joinpath(dir, "chrome-$name.log"))
                    result = match(r"<pre id=\"aov-after-paint-results\">([^<]+)</pre>", output)
                    @test !isnothing(result)
                    if isnothing(result)
                        # Seen once (19 Dec 2026, page "after-inline"), not reproduced. An
                        # after-paint page names the runtime 5 times once its scripts ran, else 3.
                        @info "Chrome printed no after-paint report" name bytes=sizeof(output) runtime_named=count(runtime, output) chrome_log=Text(read(joinpath(dir, "chrome-$name.log"), String))
                        continue
                    end
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test (name, report["checks"]) == (name, 19)
                    @test (name, report["failures"]) == (name, [])
                    @info "after-paint browser checks" name checks=report["checks"]
                end
            end
        end
    end
end
