using TestItemRunner

# A fixed `visual(...)` attribute on the analyses AoG draws as bars —
# `histogram()`, `frequency()`, `expectation()` — reaches the bars, as AoG
# merges a visual term's attributes onto them: `histogram() * visual(; color=:ink,
# alpha=0.35)` draws theme-ink bars at 0.35 opacity. Before, the three emitters
# built a bare `"bar"` mark and dropped every fixed attribute without a word, so
# the bars drew in the default categorical blue (snag `style-a-histogra-35b2da11`,
# reporter ReactiveKernelsPPL:wren).
@testsnippet AoVBarAnalysisVisualFixtures begin
    using AlgebraOfVega

    # Every Vega-Lite unit (a dict with a `mark`), in emission order.
    function units(node, out=Dict{String,Any}[])
        node isa Dict || return out
        haskey(node, "mark") && push!(out, node)
        for key in ("layer", "hconcat", "vconcat", "concat")
            for child in get(node, key, Any[])
                units(child, out)
            end
        end
        haskey(node, "spec") && units(node["spec"], out)
        out
    end
    bar_mark(vl) = only(u["mark"] for u in units(vl) if AlgebraOfVega._mark_type(u["mark"]) == "bar")

    rows = (; v=[1.0, 1.5, 2.0, 2.5, 10.0, 10.5, 11.0, 11.5],
            p=repeat(["A", "B"]; inner=4), g=repeat(["a", "b"], 4))
    # Each bar analysis, as authored, with its user-facing name.
    analyses = ["histogram()" => data(rows) * mapping(:v) * histogram(bins=4),
        "histogram() faceted" => data(rows) * mapping(:v; col=:p) * histogram(bins=4),
        "frequency()" => data(rows) * mapping(:g) * frequency(),
        "expectation()" => data(rows) * mapping(:g, :v) * expectation()]
end

@testitem "fixed visual attributes reach the bars of histogram, frequency and expectation" setup=[AoVBarAnalysisVisualFixtures] tags=[:regression, :translation, :theme] begin
    for (name, spec) in analyses
        # Control: no visual keeps the bare mark, byte for byte.
        @test bar_mark(to_vegalite(spec)) == "bar"
        # Layer-wide attributes are not mark properties: `label` names the layer,
        # and `inspectable=false` styles every mark it draws passive, as before.
        @test bar_mark(to_vegalite(spec * visual(; label="Observed"))) == "bar"
        @test bar_mark(to_vegalite(spec * visual(; inspectable=false))) ==
            Dict("type" => "bar", "style" => "aov-passive")
        @test bar_mark(to_vegalite(spec * visual(; color=:ink, inspectable=false))) ==
            Dict("type" => "bar", "style" => ["aov-ink", "aov-passive"])

        # A literal colour and AoG's `alpha` (Vega-Lite's `opacity`).
        @test bar_mark(to_vegalite(spec * visual(; color="black", alpha=0.35))) ==
            Dict("type" => "bar", "color" => "black", "opacity" => 0.35)
        # Theme ink: the named style, no literal colour, and its default.
        vl = to_vegalite(spec * visual(; color=:ink, alpha=0.35))
        @test bar_mark(vl) == Dict("type" => "bar", "style" => "aov-ink", "opacity" => 0.35)
        @test vl["config"]["style"]["aov-ink"]["color"] == "#333"
        # The bar's outline, as on a plain `visual(BarPlot; …)` layer.
        @test bar_mark(to_vegalite(spec * visual(; strokecolor="red", strokewidth=2))) ==
            Dict("type" => "bar", "stroke" => "red", "strokeWidth" => 2)
        # An explicit BarPlot and composed visual terms (later wins, as in AoG).
        @test bar_mark(to_vegalite(spec * visual(BarPlot; color="black"))) ==
            Dict("type" => "bar", "color" => "black")
        @test bar_mark(to_vegalite(spec * visual(; color="black", alpha=0.2) * visual(; alpha=0.5))) ==
            Dict("type" => "bar", "color" => "black", "opacity" => 0.5)
        # The analysis's own encodings are untouched by the visual.
        plain = to_vegalite(spec)
        styled = to_vegalite(spec * visual(; color=:ink, alpha=0.35))
        @test [u["encoding"] for u in units(styled)] == [u["encoding"] for u in units(plain)]
    end

    # The reporter's figure: ink bars at 0.35 under an ink density line.
    delays = [0.3, 1.2, 2.5, 2.6, 4.0, 5.1, 7.7, 9.9, 12.0, 14.1]
    grid = collect(0:0.5:15)
    f = data((; d=delays)) * mapping(:d => "Train delay d (minutes)") * histogram(bins=0:0.375:15) *
            visual(; color=:ink, alpha=0.35) +
        data((; d=grid, n=exp.(-grid ./ 4))) * mapping(:d, :n) * visual(Lines; color=:ink)
    hist, line = units(to_vegalite(f))
    @test hist["mark"] == Dict("type" => "bar", "style" => "aov-ink", "opacity" => 0.35)
    @test line["mark"]["style"] == "aov-ink"
end

@testitem "a colour mapping wins over a fixed bar colour" setup=[AoVBarAnalysisVisualFixtures] tags=[:regression, :translation] begin
    # As on a plain bar layer: the mapping stays an encoding, which Vega-Lite
    # draws over the mark colour (the browser item checks the drawn fills).
    for spec in (data(rows) * mapping(:v; color=:g) * histogram(bins=4),
                 data(rows) * mapping(:p; color=:g) * frequency())
        vl = to_vegalite(spec * visual(; color="black"))
        u = only(units(vl))
        @test u["encoding"]["color"]["field"] == "g"
        @test u["encoding"] == only(units(to_vegalite(spec)))["encoding"]
    end
end

@testitem "bar geometry on a bar analysis's visual is reported" setup=[AoVBarAnalysisVisualFixtures] tags=[:regression, :translation] begin
    spec = data(rows) * mapping(:v) * histogram(bins=4)
    vl = @test_logs (:warn, r"histogram\(\) places and sizes its bars itself; ignoring `width`, `gap`") to_vegalite(
        spec * visual(; color="black", width=0.5, gap=0.1))
    # The colour still lands; the geometry does not reach the mark.
    @test bar_mark(vl) == Dict("type" => "bar", "color" => "black")
    @test_logs (:warn, r"frequency\(\) places and sizes its bars itself; ignoring `direction`") to_vegalite(
        data(rows) * mapping(:g) * frequency() * visual(; direction=:x))
    # Colour, alpha and stroke alone are silent.
    for (name, a) in analyses
        @test_logs to_vegalite(a * visual(; color=:ink, alpha=0.35, strokecolor="red"))
    end
end

@testitem "fixed bar-analysis colour and opacity in the browser" setup=[AoVChrome] tags=[:regression, :browser, :theme] begin
    using AlgebraOfVega, HTMXObjects, JSON
    @test !isnothing(Base.get_extension(AlgebraOfVega, :AlgebraOfVegaHTMXObjectsExt))
    html(x) = sprint(show, MIME"text/html"(), x)

    rows = (; v=[1.0, 1.5, 2.0, 2.5, 10.0, 10.5, 11.0, 11.5],
            p=repeat(["A", "B"]; inner=4), g=repeat(["a", "b"], 4))
    hist(c) = data(rows) * mapping(:v) * histogram(bins=4) * visual(; color=c, alpha=0.35)
    delays = [0.3, 1.2, 2.5, 2.6, 4.0, 5.1, 7.7, 9.9, 12.0, 14.1]
    grid = collect(0:0.5:15)
    reporter = data((; d=delays)) * mapping(:d => "Train delay d (minutes)") * histogram(bins=0:0.375:15) *
            visual(; color=:ink, alpha=0.35) +
        data((; d=grid, n=exp.(-grid ./ 4))) * mapping(:d, :n) * visual(Lines; color=:ink)
    h = config(height=120)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-bar-analysis-visual-") do dir
            page = [vdraw(hist(:ink) * h; id="bar-hist-ink"),
                vdraw(hist("black") * h; id="bar-hist-black"),
                vdraw(data(rows) * mapping(:v; col=:p) * histogram(bins=4) * visual(; color=:ink, alpha=0.35) * h;
                    id="bar-facet-ink"),
                vdraw(data(rows) * mapping(:g) * frequency() * visual(; color=:ink, alpha=0.35) * h; id="bar-freq-ink"),
                vdraw(data(rows) * mapping(:g, :v) * expectation() * visual(; color="black", alpha=0.35) * h;
                    id="bar-expect-black"),
                vdraw(reporter * h; id="bar-reporter-ink"),
                # Controls: no visual keeps the default blue; a colour mapping
                # wins over a fixed colour.
                vdraw(data(rows) * mapping(:v) * histogram(bins=4) * h; id="bar-control"),
                vdraw(data(rows) * mapping(:v; color=:g) * histogram(bins=4) * visual(; color="black") * h;
                    id="bar-mapped")]
            style = "<style>body{color:rgb(30,40,50);background:rgb(250,250,250)}" *
                "html[data-theme=dark] body{color:rgb(200,210,220);background:rgb(20,24,31)}</style>"
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "bar_analysis_visual.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * style * head *
                "<body>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,2400
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-bar-visual-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 30
                @test isempty(report["failures"])
                @info "fixed bar-analysis visual browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
