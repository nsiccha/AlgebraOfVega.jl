using TestItemRunner

"""
A `signals=`-wired plot on a page with no server says so under the plot.

Regression (snag `aov-static-expor-09f3ab20`): a card saved with "⬇ HTML"
(`AoV.downloadPlotHtml`) or written by `to_html(plot_node, caption)` keeps the
plot's `AoV.signalToHtmx` wiring but loads no HTMX, so a brush there changed
only the plot and nothing told the reader that it had updated the live page.
The page now carries one line under the plot (the `no_server` text, in the
card's language), the plot keeps its own selection, and no request is sent. A
page that loads HTMX shows no line and still sends its request; a card saved
from it shows the line once.
"""
@testitem "signals= plot on a page with no server" setup=[AoVChrome, AoVBrowserServer] tags=[:standalone, :browser, :regression, :caption, :texts] begin
    using AlgebraOfVega, HTMXObjects, JSON
    @test !isnothing(Base.get_extension(AlgebraOfVega, :AlgebraOfVegaHTMXObjectsExt))

    # Columns not named x or y: the brush's field signals are then not named
    # like its pixel signals `brush_x`/`brush_y`, which the driver sets.
    rows = (; a=collect(1.0:20.0), b=[mod(7i, 13) + 1.0 for i in 1:20])
    spec = data(rows) * mapping(:a, :b) * visual(Scatter) * config(width=300, height=200,
        params=[Dict("name" => "brush", "select" => "interval")],
        encoding=Dict("opacity" => Dict("condition" => Dict("param" => "brush", "value" => 1), "value" => 0.15)))
    wired(id) = to_node(spec; id, signals=[(signal="brush", url="/stats", target="#stats", debounce=20)])
    # A page that loads HTMX: a stub that records the requests the plot sends.
    stub = "<script>window.htmx={calls:[],ajax:function(v,u,o){this.calls.push([v,u,o&&o.target]);}};</script>"
    de = plot_texts(:de)
    pages = (
        (name="live", id="note-live", htmx=true, note=plot_texts().no_server,
            page=to_html(wired("note-live"), CaptionSpec(; title="Brush"); plot_id="note-live",
                source=:inline, head_extra=stub)),
        (name="saved", id="note-de", htmx=false, note=de.no_server,
            page=to_html(wired("note-de"), CaptionSpec(; title="Auswahl"); plot_id="note-de",
                source=:inline, texts=de)),
    )
    driver = read(joinpath(@__DIR__, "server_note.js"), String)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-server-note-") do dir
            for p in pages
                payload = replace(JSON.json((; id=p.id, htmx=p.htmx, note=p.note)), "</" => "<\\/")
                cut = first(findlast("</body>", p.page))
                write(joinpath(dir, "$(p.name).html"), p.page[1:prevind(p.page, cut)] *
                    "<script>window.AOV_FIXTURE=" * payload * ";</script><script>" * driver * "</script>" *
                    p.page[cut:end])
            end
            with_page_server(dir) do root
                for p in pages
                    output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                        --user-data-dir=$(joinpath(dir, "profile-$(p.name)")) --window-size=1200,1400
                        --virtual-time-budget=20000 --dump-dom $(root * "/$(p.name).html")`,
                        joinpath(dir, "chrome-$(p.name).log"))
                    result = match(r"<pre id=\"aov-server-note-results\">([^<]*)</pre>", output)
                    @test !isnothing(result)
                    isnothing(result) && continue
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] == 12
                    @test isempty(report["failures"])
                    isempty(report["failures"]) || println(p.name, ": ", JSON.json(report["failures"]))
                end
            end
        end
    end
end
