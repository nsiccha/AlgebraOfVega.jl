using TestItemRunner

# Each control AoV draws for a figure is named after the figure (snag
# `aov-figure-chrom-1490d03d`, reporter OutbreakNow:app:review.ux). A screen-reader
# audit of a page of 14 captioned figures found every figure's buttons named
# alike, "⬇ Export ▾" ×14, "⬇ CSV" ×13, "⬇ PNG" ×14, "Show intervals" ×8 and
# "Reset zoom" ×3, so a reader who lists the page's buttons or tabs to one
# cannot tell which figure it acts on (WCAG 2.4.6, 4.1.2), and heard the ⬇ as
# "down arrow". Each control is now named "<its words>: <the caption's title>".

@testsnippet AoVControlNameFixtures begin
    using AlgebraOfVega, HTMXObjects
    import AlgebraOfGraphics
    # HTMX escapes the quotes of an attribute value; the browser decodes them.
    html(x) = replace(sprint(show, MIME"text/html"(), x), "&#39;" => "'")
    labels(page) = [m[1] for m in eachmatch(r"aria-label=\"([^\"]*)\"", page)]
    rows = (; x=[1.0, 2.0, 3.0], y=[1.0, 4.0, 9.0], g=["a", "b", "a"])
    spec = data(rows) * mapping(:x, :y; color=:g) * visual(Scatter) * config(width=300, height=160)
    # The rule's cases, which the browser item checks the runtime's copy against.
    const NAME_CASES = [
        ("⬇ Export", "Weekly cases", "Export: Weekly cases"),
        ("⬇ CSV · Modell", "  Weekly cases ", "CSV · Modell: Weekly cases"),
        ("⬇️ PNG", "R", "PNG: R"),
        ("Show intervals", "Weekly cases", "Show intervals: Weekly cases"),
        ("Zoom zurücksetzen", "Fälle je Woche", "Zoom zurücksetzen: Fälle je Woche"),
        ("⬇ Export", nothing, "Export"),
        ("⬇ Export", "  ", "Export"),
        ("Show intervals", nothing, nothing),
        ("🔗", nothing, nothing),
        ("🔗", "Weekly cases", "🔗: Weekly cases"),
    ]
end

@testitem "control names: a control's words without their symbols, then the figure's name" setup=[AoVControlNameFixtures] tags=[:caption, :a11y] begin
    for (word, name, expected) in NAME_CASES
        @test AlgebraOfVega._control_label(word, name) == expected
    end
    @test AlgebraOfVega._control_aria("Share", nothing) == (;)
    @test AlgebraOfVega._control_aria("⬇ CSV", "T") == (; aria_label="CSV: T")
end

@testitem "control names: with_plot_caption names every control after its figure" setup=[AoVControlNameFixtures] tags=[:caption, :a11y] begin
    page = html(with_plot_caption(spec, "Weekly cases"; plot_id="cn-a", share_url="/p/x"))
    @test occursin("data-aov-name=\"Weekly cases\"", page)
    for name in ("Export", "CSV", "PNG", "SVG", "HTML", "Share", "Show data")
        @test name * ": Weekly cases" in labels(page)
    end
    # The visible words stay as they were: the ⬇ and the hidden ▾ are still drawn.
    @test occursin(">⬇ Export <span aria-hidden=\"true\">▾</span></button>", page)
    @test occursin(">⬇ CSV</button>", page) && occursin(">Share</button>", page)
    @test occursin("popovertarget=\"cn-a-download-menu\">", page)

    # Two figures on one page: no two controls named alike.
    other = html(with_plot_caption(spec, "Reproduction number"; plot_id="cn-b"))
    @test isempty(intersect(labels(page), labels(other)))

    # A button each (download_menu=false), each named.
    plain = html(with_plot_caption(spec, "Weekly cases"; plot_id="cn-p", download_menu=false))
    @test issubset(["CSV: Weekly cases", "PNG: Weekly cases", "SVG: Weekly cases", "HTML: Weekly cases"], labels(plain))

    # German words: the words change, the rule does not.
    de = html(with_plot_caption(spec, "Fälle je Woche"; plot_id="cn-d", share_url="/p/x", texts=plot_texts(:de)))
    @test issubset(["Export: Fälle je Woche", "CSV: Fälle je Woche", "Teilen: Fälle je Woche"], labels(de))
    own = html(with_plot_caption(spec, "Fälle"; plot_id="cn-o", texts=plot_texts(:de; download="📥 Herunterladen")))
    @test "Herunterladen: Fälle" in labels(own)

    # A summary table's Pretty and Raw switch and its disclosure.
    intervals = data((; v=randn(200), m=repeat(["a", "b"], 100))) * mapping(:v; y=:m) * pointinterval()
    table = html(with_plot_caption(intervals, "Run times"; plot_id="cn-t"))
    @test issubset(["Show data: Run times", "Pretty: Run times", "Raw: Run times"], labels(table))

    # Without a title, the figure's alt text, else its short summary, names it.
    @test "Export: Cases per week" in labels(html(with_plot_caption(spec,
        HTMXObjects.CaptionSpec(; title="", short="Cases per week"); plot_id="cn-s")))
    alt = html(with_plot_caption(spec, HTMXObjects.CaptionSpec(; title=" ", short="per week");
        plot_id="cn-l", alt="Weekly cases by district"))
    @test occursin("data-aov-name=\"Weekly cases by district\"", alt)
    # A figure with no name at all: the words alone, never "down arrow Export".
    bare = html(with_plot_caption(spec, HTMXObjects.CaptionSpec(; title=""); plot_id="cn-n",
        static_image=false, share_url="/p/x"))
    @test !occursin("data-aov-name", bare)
    @test issubset(["Export", "CSV", "PNG"], labels(bare)) && !("Share" in labels(bare))

    # A figure with nothing to draw names its Share button too.
    empty = html(with_plot_caption(nothing, "Weekly cases"; plot_id="cn-e", share_url="/p/x"))
    @test "Share: Weekly cases" in labels(empty)
    # The Share button alone keeps its words as its name.
    @test !occursin("aria-label", html(caption_share_button("/p/x")))
end

@testitem "control names: the markdown view does not change" setup=[AoVControlNameFixtures] tags=[:caption, :a11y] begin
    md(x) = HTMXObjects.to_markdown_string(x)
    caption = HTMXObjects.CaptionSpec(; title="Weekly cases", short="per district", long="Notes")
    text = md(with_plot_caption(spec, caption; plot_id="cn-m", share_url="/p/x"))
    @test !occursin("aria-label", text) && !occursin("data-aov-name", text)
    @test !occursin("Weekly cases:", text)
end

"""
The runtime names the controls it adds to a figure as Julia names its own:
"Show intervals", the Ribbons | Intervals switch, a map's "Reset zoom", the
frame player and a CSV entry per dataset, from the figure's `data-aov-name`. A
plot without a caption keeps its controls' words. Its copy of the naming rule
agrees with Julia's on `NAME_CASES`.
"""
@testitem "control names in the browser" setup=[AoVControlNameFixtures] tags=[:caption, :a11y, :browser] begin
    using JSON
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        draws = [(; t=Float64(t), g, y=t + (g == "b") + 4 * sin(13d + t), d) for t in 1:6 for g in ("a", "b") for d in 1:40]
        ribbon = data(draws) * mapping(:t, :y; color=:g) * lineribbon(intervals=false) * config(height=80)
        frames = data((; x=[1.0, 2.0, 1.0, 2.0], y=[1.0, 2.0, 2.0, 1.0], t=[1, 1, 2, 2])) *
            mapping(:x, :y) * visual(Scatter) * config(height=80, frame=:t)
        # Clockwise rings: d3-geo reads a counter-clockwise ring as the globe minus the square.
        square(k, x0) = Dict{String,Any}("type" => "Feature", "properties" => Dict{String,Any}("k" => k),
            "geometry" => Dict{String,Any}("type" => "Polygon",
                "coordinates" => [[[x0, 50.0], [x0, 51.0], [x0 + 1, 51.0], [x0 + 1, 50.0], [x0, 50.0]]]))
        geo = Dict{String,Any}("type" => "FeatureCollection", "features" => [square("A", 0.0), square("B", 2.0)])
        regions = data((; k=["A", "B"], v=[1.0, 2.0])) * mapping(:k; color=:v) * geoshape(geo) * config(height=120)
        obs = (; x=[1.0, 2.0, 3.0], y=[1.0, 4.0, 9.0])
        model = (; x=[1.0, 2.0, 3.0], m=[1.5, 3.5, 8.0])
        two_layers = data(obs) * mapping(:x, :y) * visual(Scatter) + data(model) * mapping(:x, :m) * visual(Lines)

        mktempdir(prefix="kb-aov-control-names-") do dir
            cards = h.div(; style="width:640px")(
                with_plot_caption(ribbon, "Fälle je Woche"; plot_id="cn-ribbon", texts=plot_texts(:de)),
                with_plot_caption(two_layers * config(width=300, height=120), "Two layers"; plot_id="cn-two"),
                with_plot_caption(regions, "Regions"; plot_id="cn-map", data_preview=false),
                with_plot_caption(frames, "Over time"; plot_id="cn-frames", data_preview=false),
                with_plot_caption(two_layers * config(width=300, height=120), "Plain"; plot_id="cn-plain",
                    download_menu=false, data_preview=false),
                vdraw(ribbon; id="cn-bare"),
            )
            copy_vendorfiles(dir; packages=(:pico,), runtime=false)
            pico = only(filter(f -> basename(f) == "pico.min.css",
                [relpath(joinpath(r, f), dir) for (r, _, fs) in walkdir(dir) for f in fs]))
            style = sprint(show, MIME"text/html"(), HTMXObjects.caption_style())
            page = to_html(cards; title="Names", source=:inline,
                head_extra="<link rel=\"stylesheet\" href=\"$pico\">" * style)
            fixture = (; cases=[(; word, name, expected) for (word, name, expected) in NAME_CASES])
            driver = read(joinpath(@__DIR__, "control_names.js"), String)
            cut = first(findlast("</body>", page))
            path = joinpath(dir, "names.html")
            write(path, page[1:prevind(page, cut)] *
                "<script>window.AOV_FIXTURE=" * replace(JSON.json(fixture), "</" => "<\\/") * ";</script>" *
                "<script>" * driver * "</script>" * page[cut:end])
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1600
                --virtual-time-budget=30000 --dump-dom $("file://" * path)`,
                stderr=joinpath(dir, "chrome.log")), String)
            result = match(r"<pre id=\"aov-control-names-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 40
                @test isempty(report["failures"])
                @info "control name browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
