using TestItemRunner

# Vega-Lite used to drop the percentage when both step values had the same
# heading (snag tooltip-rows-wit-3d907aff). Test both the spec and the DOM.
@testsnippet AoVTooltipSameTitleFixtures begin
    using AlgebraOfVega, JSON
    const MARK = "\u2060"

    function units(node, out=Dict{String,Any}[])
        node isa Dict || return out
        haskey(node, "mark") && push!(out, node)
        for key in ("layer", "hconcat", "vconcat", "concat")
            foreach(c -> units(c, out), get(node, key, Any[]))
        end
        haskey(node, "spec") && units(node["spec"], out)
        out
    end
    # Each tooltip row as (column, title or `nothing`).
    tips(u) = [(t["field"], get(t, "title", nothing)) for t in u["encoding"]["tooltip"]]
    tipped(vl) = [u for u in units(vl) if haskey(get(u, "encoding", Dict()), "tooltip")]

    # The status and percentage of a step share a translated heading.
    steps = (; step=["1", "2"], start=[0.0, 2.0], stop=[3.0, 7.0],
        status=["done", "in progress"], progress=["100%", "63%"])
    plan_rows() = [Dict("field" => "step", "title" => "Step"),
        Dict("field" => "status", "title" => "Progress (%)"),
        Dict("field" => "progress", "title" => "Progress (%)")]
    plan(rows=plan_rows()) = data(steps) * mapping(:step, :stop; fillto=:start) *
        visual(BarPlot; direction=:x) * config(encoding=Dict(:tooltip => rows))
    # AoV's automatic tooltip, from mapping labels that coincide.
    points = (; x=[1.0, 2.0], y=[2.0, 3.0], z=[3.0, 4.0])
    auto_plot() = data(points) * mapping(:x => "Value", :y => "Value"; color=:z => "Value") * visual(Scatter)
    # A hand-written Vega-Lite spec, which `to_vegalite` passes through as written.
    hand() = Dict{String,Any}("data" => Dict{String,Any}("values" => [Dict("a" => 1.0, "b" => 2.0, "c" => "p")]),
        "mark" => Dict{String,Any}("type" => "point", "filled" => true, "size" => 400),
        "encoding" => Dict{String,Any}(
            "x" => Dict{String,Any}("field" => "a", "type" => "quantitative"),
            "y" => Dict{String,Any}("field" => "b", "type" => "quantitative"),
            "tooltip" => Any[Dict{String,Any}("field" => "a", "title" => "V"),
                Dict{String,Any}("field" => "b", "title" => "V")]))

    # Rows and the rows `_distinct_tooltip_titles` makes of them, also read by
    # the browser driver to pin the runtime's copy (`_distinctTooltips`).
    lockstep_cases() = [
        # An untitled row is keyed by its column's name.
        Any[Dict("field" => "a", "title" => "b"), Dict("field" => "b")],
        # A multi-line title is keyed by its lines joined with ", ", either way round.
        Any[Dict("field" => "a", "title" => ["Line 1", "Line 2"]), Dict("field" => "b", "title" => "Line 1, Line 2")],
        Any[Dict("field" => "b", "title" => "Line 1, Line 2"), Dict("field" => "a", "title" => ["Line 1", "Line 2"])],
        # A key another row already has is passed over.
        Any[Dict("field" => "a", "title" => "T"), Dict("field" => "b", "title" => "T"), Dict("field" => "c", "title" => "T" * MARK)],
        # Three alike.
        Any[Dict("field" => "x", "title" => "Value"), Dict("field" => "y", "title" => "Value"), Dict("field" => "z", "title" => "Value")],
        # Vega-Lite words an aggregate's default title itself: left alone.
        Any[Dict("field" => "a", "aggregate" => "sum"), Dict("field" => "a", "aggregate" => "sum")],
        # An empty title is no title.
        Any[Dict("field" => "a", "title" => "b"), Dict("field" => "b", "title" => "")],
        # No repeat.
        Any[Dict("field" => "a", "title" => "A"), Dict("field" => "b")],
        # Object properties are ordinary labels. Exercise both binary digits.
        Any[Dict("field" => string(i), "title" => "constructor") for i in 1:9],
    ]
end

@testitem "Tooltip rows that share a title get keys that differ and read the same" setup=[AoVTooltipSameTitleFixtures] tags=[:translation, :regression] begin
    # The reporter's figure: the share keeps its row.
    rows = plan_rows()
    vl = to_vegalite(plan(rows))
    @test tips(only(tipped(vl))) == [("step", "Step"), ("status", "Progress (%)"), ("progress", "Progress (%)" * MARK)]
    # The caller's rows are left as they were.
    @test rows == plan_rows()
    # Mapping labels that coincide keep their order and get distinct keys.
    @test tips(only(tipped(to_vegalite(auto_plot())))) == [("x", "Value"), ("y", "Value" * MARK), ("z", "Value" * MARK * MARK)]
    # Distinct titles are left as they were: no mark anywhere in the spec.
    distinct = to_vegalite(plan([Dict("field" => "status", "title" => "Status"),
        Dict("field" => "progress", "title" => "Progress (%)")]))
    @test tips(only(tipped(distinct))) == [("status", "Status"), ("progress", "Progress (%)")]
    @test !occursin(MARK, JSON.json(distinct))

    # Both drawings of a coloured ribbon (its Ribbons | Intervals switch): the
    # colour, labelled as x is, gets the mark in each.
    summary = [(; t, scen=s, q025=t - 1, q50=t, q975=t + 1) for t in 1.0:3.0 for s in ("S1", "S2")]
    rib = to_vegalite(data(summary) * mapping(:t => "Time", :q50 => "Conc"; color=:scen => "Time") *
        lineribbon(bands=[:q025 => :q975]))
    alt = get(get(get(rib, "_aov", Dict()), "ribbonView", Dict()), "alt", nothing)
    @test alt isa Dict
    for spec in (rib, something(alt, Dict()))
        drawn = tipped(spec)
        @test !isempty(drawn)
        @test all(u -> ("t", "Time") in tips(u) && ("scen", "Time" * MARK) in tips(u), drawn)
    end
end

@testitem "Repeated tooltip titles: untitled and multi-line rows, taken marks, copies" setup=[AoVTooltipSameTitleFixtures] tags=[:translation] begin
    d = AlgebraOfVega._distinct_tooltip_titles
    titles(tt) = [get(t, "title", nothing) for t in tt]
    cases = lockstep_cases()
    @test titles(d(cases[1])) == ["b", "b" * MARK]
    @test titles(d(cases[2])) == [["Line 1", "Line 2"], "Line 1, Line 2" * MARK]
    @test titles(d(cases[3])) == ["Line 1, Line 2", ["Line 1", "Line 2" * MARK]]
    @test titles(d(cases[4])) == ["T", "T" * MARK * MARK, "T" * MARK]
    @test titles(d(cases[5])) == ["Value", "Value" * MARK, "Value" * MARK * MARK]
    @test d(cases[6]) === cases[6]
    @test titles(d(cases[7])) == ["b", "b" * MARK]
    @test d(cases[8]) === cases[8]
    @test titles(d(cases[9]))[1:4] ==
        ["constructor", "constructor\u2060", "constructor\u2060\u2060", "constructor\u2060\u200c"]
    many = titles(d([Dict("field" => string(i), "title" => "T") for i in 1:1024]))
    @test allunique(many)
    @test maximum(length, many) == 11
    # Every key differs afterwards, and a second pass changes nothing.
    for c in cases
        once = d(c)
        ks = [AlgebraOfVega._tooltip_key(t) for t in once if !isnothing(AlgebraOfVega._tooltip_key(t))]
        @test allunique(ks)
        @test d(once) === once
    end
    # The rows given are left as they were; changed rows are new.
    given = lockstep_cases()[1]
    out = d(given)
    @test given == lockstep_cases()[1]
    @test out !== given && out[1] === given[1] && out[2] !== given[2]

    # Bare to_html: a hand-written spec gets the marks on a copy.
    spec = hand()
    @test to_vegalite(spec) === spec
    @test tips(to_vegalite(vlspec(spec))) == [("a", "V"), ("b", "V" * MARK)]
    @test spec == hand()
    page = to_html(spec)
    @test spec == hand()
    @test occursin("V" * MARK, page) || occursin("V\\u2060", page)
end

@testitem "Hovering a mark shows every tooltip row, under titles that read the same" setup=[AoVTooltipSameTitleFixtures] tags=[:regression, :browser] begin
    import HTMX
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    function run_page(dir, name, body, marker)
        path = joinpath(dir, name)
        write(path, body)
        output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
            --user-data-dir=$(joinpath(dir, "profile-" * name)) --window-size=1400,1000
            --virtual-time-budget=30000 --dump-dom $("file://" * path)`,
            stderr=joinpath(dir, name * ".chrome.log")), String)
        result = match(Regex("<pre id=\"" * marker * "\">([^<]*)</pre>"), output)
        isnothing(result) && return nothing
        JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
    end
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-tooltip-same-titles-") do dir
            pts = (; x=[1.0, 2.0, 3.0], y=[1.0, 4.0, 9.0], g=["a", "b", "a"], h=["p", "p", "q"])
            figures = Dict(
                "plan" => plan() * config(width=300, height=120),
                "auto" => auto_plot() * config(width=300, height=200),
                "hand" => hand(),
                "pick" => data(pts) * mapping(:x => "Dose (mg)", :y => "AUC"; color=:g => "Arm") * visual(Scatter) *
                    config(width=300, height=200))
            cases = lockstep_cases()
            lockstep = JSON.json(Dict("cases" => cases, "expected" => map(AlgebraOfVega._distinct_tooltip_titles, cases)))
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "tooltip_same_titles.js"), String)
            plots = join(html(vdraw(figures[id]; id)) for id in sort!(collect(keys(figures))))
            report = run_page(dir, "page.html", "<!doctype html><meta charset='utf-8'>" * head * "<body>" * plots *
                "<script>window.AOV_LOCKSTEP = " * lockstep * ";</script><script>" * driver * "</script></body>",
                "aov-tooltip-same-titles-results")
            @test !isnothing(report)
            if !isnothing(report)
                @test report["checks"] >= 25
                @test isempty(report["failures"])
                @info "tooltip same-title browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end

            # The bare `to_html` page, which has no runtime: what `to_vegalite`
            # wrote is what Vega-Lite compiles. Its view is caught as
            # vega-embed defines `vegaEmbed`, before the page's embed runs.
            catcher = """<script>
                window.__aovBare = [];
                (function () {
                    var ve;
                    Object.defineProperty(window, 'vegaEmbed', {configurable: true, get: function () { return ve; },
                        set: function (f) {
                            ve = function () { var p = f.apply(this, arguments); Promise.resolve(p).then(function (r) { window.__aovBare.push(r); }); return p; };
                            Object.keys(f).forEach(function (k) { ve[k] = f[k]; });
                        }});
                })();
                </script>"""
            bare = "<!doctype html><meta charset='utf-8'><body>" * catcher *
                to_html(plan() * config(width=300, height=120); id="bare", source=:inline) *
                "<script>window.AOV_BARE = true;</script><script>" * driver * "</script></body>"
            bare_report = run_page(dir, "bare.html", bare, "aov-tooltip-same-titles-results")
            @test !isnothing(bare_report)
            if !isnothing(bare_report)
                @test bare_report["checks"] >= 4
                @test isempty(bare_report["failures"])
                @info "bare to_html same-title checks" checks=bare_report["checks"]
                isempty(bare_report["failures"]) || println(JSON.json(bare_report["failures"]))
            end
        end
    end
end
