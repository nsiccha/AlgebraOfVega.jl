using TestItemRunner

# A dialog opened with `showModal()`, a popover and a full-screen element are
# drawn above the whole page, whatever its z-index. Vega's tooltip belongs to
# the page's body, so the tooltip of a plot inside one lay behind it.
@testitem "a plot's tooltip lies over the dialog the plot is in" setup=[AoVChrome] tags=[:regression, :browser, :interactivity] begin
    using AlgebraOfVega, HTMXObjects, JSON
    html(x) = sprint(show, MIME"text/html"(), x)
    figure = data((; k=["a", "b"], v=[1.0, 2.0])) * mapping(:k, :v => "Value") * visual(BarPlot) * config(width=200, height=100)
    plot(id) = html(vdraw(figure; id))
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        node = Sys.which("node")
        isnothing(node) && error("Node.js is required to drive the dialog browser test")
        mktempdir(prefix="kb-aov-dialog-tooltip-") do dir
            file = joinpath(dir, "page.html")
            write(file, "<!doctype html><meta charset='utf-8'>" * join(html(n) for n in vega_head(; source=:inline)) *
                "<body>" * plot("dt-page") * "<dialog id='one'>" * plot("dt-one") * "</dialog><dialog id='two'>" * plot("dt-two") *
                "</dialog><div id='pop' popover>" * plot("dt-pop") * "</div><script>" *
                read(joinpath(@__DIR__, "dialog_tooltip.js"), String) * "</script></body>")
            driver = joinpath(@__DIR__, "dialog_tooltip.mjs")
            output = chrome_output(`$node $driver $chrome $file $(joinpath(dir, "profile"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-dialog-tooltip-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
                @test report["checks"] == 21
                @test isempty(report["failures"])
            end
        end
    end
end
