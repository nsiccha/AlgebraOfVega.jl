using TestItemRunner

# A legend keeps its symbols through AoV.embed (snag `embedded-a-vega-646b8216`).
# The keyed highlight gives every layer without an opacity encoding a dimming
# condition. With no else value there, Vega-Lite drew the symbols of a filled
# mark's shape or size legend with NaN fill opacity: a hand-written point spec
# with `filled: true` and colour and shape on one field (a KB brief's
# `kb-aov/v1` chart) showed its legend labels with no symbol at all, light
# page or dark, while bare vegaEmbed drew them. The driver embeds each case
# both ways and compares (test/legend_symbols.js).
@testitem "legend symbols drawn through AoV.embed match bare vegaEmbed" setup=[AoVChrome] tags=[:regression, :browser, :interactivity] begin
    using AlgebraOfVega, HTMXObjects, JSON
    @test !isnothing(Base.get_extension(AlgebraOfVega, :AlgebraOfVegaHTMXObjectsExt))
    html(x) = sprint(show, MIME"text/html"(), x)
    rows = (; x=[1.0, 2.0, 3.0, 2.0, 3.0, 1.0], y=[1.0, 2.0, 1.0, 3.0, 3.0, 2.0],
        z=[1.0, 2.0, 3.0, 4.0, 5.0, 6.0], g=["a", "b", "c", "a", "b", "c"])
    sz = config(width=240, height=120)
    # Figures AoV lowers itself, with a shape legend and a size legend.
    generated = ["lsy-generated-marker" => data(rows) * mapping(:x, :y; color=:g, marker=:g) * visual(Scatter) * sz,
        "lsy-generated-size" => data(rows) * mapping(:x, :y; color=:g, markersize=:z) * visual(Scatter) * sz]
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-legend-symbols-") do dir
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "legend_symbols.js"), String)
            ids = "<script>window.AOV_LSY_GENERATED = " * JSON.json(first.(generated)) * ";</script>"
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head * "<body>" *
                join(html(vdraw(spec; id)) for (id, spec) in generated) * ids *
                "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1400
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-legend-symbols-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 150
                @test isempty(report["failures"])
                @info "legend symbol browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
