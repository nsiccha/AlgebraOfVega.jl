using TestItemRunner

"""
A plot in a captioned figure keeps below its lowest text only the room the page font's
letters need (snag `captioned-chart-f437c1ac`, decision `0eyygsl`), in a real browser on a
Pico page. Each captioned plot is drawn beside the same plot uncaptioned, which keeps Vega's
5 px. The drawings must match pixel for pixel and leave at least one clear row under
the title. Fonts include the page's, two with deep descenders (DejaVu Serif, Latin Modern
Roman) and one with short ones (Lato), each where the host has it, and 18 px titles. The top
and the sides stay 5 px, an authored `config(padding = …)` stays as written, a re-embed for
a theme change keeps the padding, and the image a dark page downloads (a second drawing,
`_lightImageURL`) has the shown drawing's height.
"""
@testitem "a captioned plot keeps only the room its letters need below" setup=[AoVChrome] tags=[:caption, :browser] begin
    using AlgebraOfVega, HTMXObjects, JSON
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-caption-padding-") do dir
            copy_vendorfiles(dir; packages=(:pico,), runtime=false)
            pico = only(filter(f -> basename(f) == "pico.min.css",
                [relpath(joinpath(r, f), dir) for (r, _, fs) in walkdir(dir) for f in fs]))
            rows = (; x=[1.0, 2.0, 3.0], y=[1.0, 4.0, 9.0])
            # The x title is the lowest text, with descenders and brackets.
            plot(; kw...) = data(rows) * mapping(:x => "Dose (log units) gjpqy", :y) * visual(Scatter) *
                config(; width=300, height=120, kw...)
            big = config(config=Dict("axis" => Dict("titleFontSize" => 18)))
            # The y in the first title used to touch the last row. Changing the
            # title alone should not change the height of otherwise equal plots.
            intervals = (; group=["Sample category 0$i" for i in 1:9],
                lo=5:9:77, mid=13:9:85, hi=20:9:92)
            interval(title) = (
                data(intervals) * mapping(:group, :lo => title, :hi) * visual(Rangebars; direction=:x) +
                data(intervals) * mapping(:mid => title, :group) * visual(Scatter)
            ) * config(height=280, axis=(; limits=((0, 100), nothing)),
                config=Dict("axis" => Dict("titleFontSize" => 12)))
            pair(id, font, spec=plot(); width=420) = h.div(; style="width:$(width)px;font-family:$font")(
                with_plot_caption(spec, "Captioned"; plot_id=id, data_preview=false),
                vdraw(spec; id=id * "-bare"))
            cards = h.div(
                pair("cp-page", "inherit"),
                pair("cp-serif", "'DejaVu Serif', serif"),
                pair("cp-lm", "'Latin Modern Roman', serif"),
                pair("cp-lato", "Lato, sans-serif"),
                pair("cp-big", "inherit", plot() * big),
                pair("cp-day", "system-ui", interval("Chance (%), day50lo"); width=366),
                pair("cp-if", "system-ui", interval("Chance (%), if50lo"); width=366),
                h.div(; style="width:420px")(
                    with_plot_caption(plot(; padding=12), "Own padding"; plot_id="cp-own", data_preview=false)),
                h.div(; style="width:420px")(
                    with_plot_caption(plot(), "With data"; plot_id="cp-data")))
            style = sprint(show, MIME"text/html"(), HTMXObjects.caption_style())
            page = to_html(cards; title="Caption padding", source=:inline,
                head_extra="<link rel=\"stylesheet\" href=\"$pico\">" * style)
            driver = read(joinpath(@__DIR__, "caption_padding.js"), String)
            cut = first(findlast("</body>", page))
            path = joinpath(dir, "padding.html")
            write(path, page[1:prevind(page, cut)] * "<script>" * driver * "</script>" * page[cut:end])
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,2400 --force-device-scale-factor=1
                --virtual-time-budget=30000 --dump-dom $("file://" * path)`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-caption-padding-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 65
                @test isempty(report["failures"])
                @info "caption padding browser checks" checks=report["checks"] pads=report["pads"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
