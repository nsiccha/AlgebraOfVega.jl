using TestItemRunner

@testitem "Predictive histogram counts each replicate on shared edges" tags=[:tidybayes, :regression] begin
    using AlgebraOfVega
    obs = [0.1, 0.2, 1.4]
    reps = [[0.2, 1.3, 1.4], [0.2, 0.4, 1.4]]
    fig = ppc_histogram(obs, reps; bins=0:1:3)
    vl = to_vegalite(fig)
    rows = vl["data"]["values"]
    @test length(rows) == 3
    col(k) = [r[k] for r in rows]
    @test col("left") == [0, 1, 2]
    @test col("right") == [1, 2, 3]
    @test col("observed") == [2, 1, 0]
    @test col("median") == [1.5, 1.5, 0]
    for (unit, lo, hi) in zip(vl["layer"], [1.025, 1.25], [1.975, 1.75])
        @test col(unit["encoding"]["y"]["field"]) ≈ [lo, lo, 0]
        @test col(unit["encoding"]["y2"]["field"]) ≈ [hi, hi, 0]
    end
    @test intervals_switch(fig).offered
    @test !ribbon_view(fig).offered
    @test only(plot_summary_table(vl)).table.observed == [2, 1, 0]
    @test to_vegalite(fig) == vl

    # Both endpoints, interior ties, out-of-range values and a replicate
    # missing an entire bin. No row in the summary stands for a draw.
    edges = [0, 1, 3, 6]
    samples = [-1, -0.0, 1, 1, 3, 6, 6, 7]
    probs = [0.5, 0.9]
    h = ppc_histogram(samples, [samples, Float64[]]; bins=edges, probs)
    layered = to_vegalite((h + data((; x=[1])) * mapping(:x) * visual(VLines)) *
        config(width=400, axis=(; ylabel="Frequency")))
    @test layered["width"] == 400
    @test length(layered["layer"]) == 6
    @test layered["layer"][1]["encoding"]["y"]["title"] == "Frequency"
    values = layered["data"]["values"]
    @test [r["observed"] for r in values] == [1, 2, 3]
    @test [r["median"] for r in values] == [0.5, 1, 1.5]
    @test probs == [0.5, 0.9]
    @test edges == [0, 1, 3, 6]
    @test samples == [-1, -0.0, 1, 1, 3, 6, 6, 7]
    one = to_vegalite(ppc_histogram([1, 3], [[3]]; bins=[1, 3], probs=[0.875]))
    @test only(one["data"]["values"])["median"] == 1
    @test length(one["layer"]) == 4
    @test occursin("87.5%", only(plot_summary_table(one)).caption)
    @test last(last(one["layer"])["encoding"]["tooltip"])["title"] == "87.5% interval"

    # The documented bin boundaries must define nonempty intervals, and
    # each predictive quantile needs a sample of counts and a valid mass.
    for bins in (Int[], [2], [1, 1], [3, 1], [0, Inf])
        @test_throws ArgumentError ppc_histogram(obs, reps; bins)
    end
    for p in (Float64[], [0.5, 0.5], [0.0], [1.0], [NaN])
        @test_throws ArgumentError ppc_histogram(obs, reps; bins=0:3, probs=p)
    end
    @test_throws ArgumentError ppc_histogram(obs, []; bins=0:3)
    @test_throws ArgumentError ppc_histogram(obs, [[NaN]]; bins=0:3)
end

# The words AoV writes into the figure follow its locale, as its numbers do; they
# were English over German numbers. They are `config.locale.words`, the same in the
# tooltip and the legend.
@testitem "Predictive histogram's tooltip and legend follow the figure's locale" tags=[:tidybayes, :locale] begin
    using AlgebraOfVega
    h = ppc_histogram([0.1, 0.2, 1.4], [[0.2, 1.3, 1.4], [0.2, 0.4, 1.4]]; bins=0:1:3, probs=[0.875, 0.5])
    de, en = locale_config(:de), locale_config(:en)
    each(f, n) = n isa AbstractDict ? (f(n); foreach(v -> each(f, v), values(n))) :
        n isa AbstractVector ? foreach(v -> each(f, v), n) : nothing
    # The tooltip's titles, the names the readout uses, and the legend's entries.
    function words(vl)
        tips, labels, entries = String[], String[], String[]
        each(vl) do n
            get(n, "opacity", nothing) isa AbstractDict && haskey(n, "tooltip") && append!(tips, [t["title"] for t in n["tooltip"]])
            haskey(n, "_aov_label") && push!(labels, n["_aov_label"])
            haskey(n, "datum") && haskey(n, "legend") && push!(entries, n["datum"])
        end
        (; tips, labels=sort(labels), entries=sort(entries))
    end
    bands_en, bands_de = ["87.5% interval", "50% interval"], ["87,5%-Intervall", "50%-Intervall"]
    english = ["Bin", "Observed", "Predictive median", bands_en...]
    german = ["Klasse", "Beobachtet", "Prädiktiver Median", bands_de...]
    for (fig, want) in ((h, english), (h * en, english), (h * de, german), (h * en * de, german), (h * de * en, english))
        got = words(to_vegalite(fig))
        @test got.tips == want
        # Every drawn series is named as its tooltip row is.
        @test got.labels == got.entries == sort(want[2:end])
        @test !occursin("_aovBins", to_json(fig))
    end
    # Only the locale differs: nothing else in an English figure moves.
    @test to_vegalite(h * en)["layer"] == to_vegalite(h)["layer"]
    # The table beneath a captioned figure has the tooltip's headings.
    heading(fig) = only(plot_summary_table(to_vegalite(fig))).columns
    @test "Beobachtet" in last.(heading(h * de)) && "Observed" in last.(heading(h))

    # The author's labels stay, in the words AoV would have replaced too.
    line = data((; x=[1, 2], y=[1, 2])) * mapping(:x, :y) * visual(Lines; color=:ink, label="Observed")
    vl = words(to_vegalite((h + line) * de))
    @test sort(vl.entries) == sort(["Observed"; german[2:end]])
    # A label for the whole histogram names each of its series, in a composed figure.
    vl = words(to_vegalite((h * visual(; label="Observed") + line * visual(; label="Line")) * de))
    @test vl.labels == [fill("Line", count(==("Line"), vl.labels)); fill("Observed", 5)]
    @test vl.tips == german

    # A figure words its own, all or some.
    own(; kw...) = config(config=(; locale=(; words=(; kw...))))
    vl = words(to_vegalite(h * de * own(; observed="Erhebung", band="{width}-KrI")))
    @test vl.tips == ["Klasse", "Erhebung", "Prädiktiver Median", "87,5%-KrI", "50%-KrI"]
    @test vl.labels == vl.entries == sort(vl.tips[2:end])
    @test_throws ArgumentError to_vegalite(h * own(; band="{point} {width}"))
    @test_throws ArgumentError to_vegalite(h * own(; observed="{width}"))
end

# The axis titles "Value" and "Count" and the bins' decimal point stayed English in a
# German figure. AoV's titles are worded, never the author's, whatever they say.
@testitem "Predictive histogram's axes and bin ranges follow the figure's locale" tags=[:tidybayes, :locale] begin
    using AlgebraOfVega
    h = ppc_histogram([0.1, 0.7], [[0.2, 0.6], [0.7]]; bins=[0, 0.5, 1])
    de = locale_config(:de)
    titles(vl) = [unique(String[u["encoding"][c]["title"] for u in vl["layer"] if haskey(get(u["encoding"], c, Dict()), "title")])
        for c in ("x", "y")]
    range(vl) = only(t["calculate"] for t in last(vl["layer"])["transform"] if t["as"] == "bin")
    @test titles(to_vegalite(h)) == [["Value"], ["Count"]]
    @test titles(to_vegalite(h * de)) == [["Wert"], ["Anzahl"]]
    @test titles(to_vegalite(h * de * locale_config(:en))) == [["Value"], ["Count"]]
    for spec in (h, h * locale_config(:en))
        @test range(to_vegalite(spec)) == "'[' + datum.left + ', ' + datum.right + (datum.right === 1.0 ? ']' : ')')"
    end
    @test range(to_vegalite(h * de)) == "'[' + replace('' + datum.left, '.', \",\") + '; ' + " *
        "replace('' + datum.right, '.', \",\") + (datum.right === 1.0 ? ']' : ')')"

    # The author's titles, in each way of writing them, in AoV's own words too.
    @test titles(to_vegalite(h * de * config(axis=(; xlabel="Value", ylabel="Count")))) == [["Value"], ["Count"]]
    @test titles(to_vegalite(h * de * config(axis=(; ylabel="Count")))) == [["Wert"], ["Count"]]
    @test titles(to_vegalite(h * de, scales(X=(; label="Value")))) == [["Value"], ["Anzahl"]]
    @test titles(to_vegalite(h * de * config(encoding=(; y=(; title="Count"))))) == [["Wert"], ["Count"]]
    @test titles(to_vegalite(h * de * config(config=(; locale=(; words=(; value="Dosis")))))) == [["Dosis"], ["Anzahl"]]

    # A default text is an ordinary string until then: every use but the last pass reads English.
    t = AlgebraOfVega._LocaleText("band", "87.5%")
    @test t == "87.5% interval" && String(t) isa String && hash(t) == hash("87.5% interval")
    @test sprint(print, t) == "87.5% interval" && length(AlgebraOfVega._LocaleText("predictive_median")) == 17
end

@testitem "Predictive histogram steps and hover in vdraw and standalone HTML" setup=[AoVChrome] tags=[:browser, :tidybayes] begin
    using AlgebraOfVega, JSON
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir() do dir
            h = ppc_histogram([0, 1, 2], [[1], [0, 0.1, 0.2, 0.3, 1, 1, 1, 2, 2]]; bins=[0, 1, 3, 6])
            single = ppc_histogram([2, 5], [[3], [3, 4]]; bins=[2, 5])
            sparse = ppc_histogram([0, 1], [[0], [0], [1], [1], [1, 2]]; bins=-0.5:1:2.5)
            fig = h * config(width=480, height=180)
            head = join(html(n) for n in vega_head(; source=:inline))
            displayed = head * html(vdraw(fig; id="displayed")) * html(vdraw(single; id="single")) *
                html(vdraw(sparse; id="sparse")) * html(vdraw(fig * locale_config(:de); id="german")) *
                join(html(vdraw(ppc_histogram([-0.2, 0.7], [[0.2, 0.6], [0.7]]; bins=[-0.5, 0.5, 1.25]) * c *
                    config(width=300, height=120); id)) for (c, id) in ((locale_config(:de), "edges-de"), (config(), "edges")))
            # Keep the standalone page free of the AoV runtime. Capture
            # vega-embed's result without changing the spec or options.
            capture = """<script>
                Object.defineProperty(window, 'vegaEmbed', {
                    configurable: true,
                    set(embed) {
                        Object.defineProperty(window, 'vegaEmbed', {value: async (...args) => {
                            const r = await embed(...args);
                            window.bareView = r.view;
                            return r;
                        }});
                    }
                });
                </script>"""
            bare = capture * to_html(fig; id="bare", source=:inline)
            driver = read(joinpath(@__DIR__, "ppc_histogram.js"), String)
            for (name, body) in [("displayed", displayed), ("bare", bare)]
                page = joinpath(dir, "$name.html")
                write(page, "<!doctype html><meta charset='utf-8'><body>", body,
                    "<script>", driver, "</script></body>")
                # The window holds the whole page. In a shorter one a scrollbar narrows
                # the figures, whose delayed redraw clears the tooltip under a hover.
                output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=980,2000
                    --virtual-time-budget=30000 --dump-dom $("file://" * page)`,
                    joinpath(dir, "chrome.log"))
                result = match(r"<pre id=\"ppc-results\">([^<]*)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
                    @info "predictive histogram browser checks" name checks=report["checks"]
                    @test report["checks"] >= (name == "displayed" ? 50 : 18)
                    @test isempty(report["failures"])
                end
            end
        end
    end
end
