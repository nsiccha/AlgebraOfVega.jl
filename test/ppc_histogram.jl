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
                html(vdraw(sparse; id="sparse"))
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
                output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=980,1400
                    --virtual-time-budget=30000 --dump-dom $("file://" * page)`,
                    joinpath(dir, "chrome.log"))
                result = match(r"<pre id=\"ppc-results\">([^<]*)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
                    @info "predictive histogram browser checks" name checks=report["checks"]
                    @test report["checks"] >= 18
                    @test isempty(report["failures"])
                end
            end
        end
    end
end
