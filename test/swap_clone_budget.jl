using TestItemRunner

"""
Fresh embeds and same-structure data swaps (`_adopt`, `updateSpec`) clone only
the spec shell (`_cloneSpec`) instead of round-tripping inline row arrays
through `JSON.parse(JSON.stringify(...))`, and `_swapData` reuses an embed-time
swap plan (`_swapPlans`) to skip `vegaLite.compile` when datasets, legends and
at most one bound continuous domain match.

Regression (snag `aov-swapdata-tri-2cf891e3`): on a large columnar `vconcat`
figure (e.g. web-sim's 3-panel Time course), `_preparedUpdate` and `_swapData`
serialized and re-parsed all expanded row objects three times per swap (and
`_embed` + `build` twice per fresh embed), plus ran `vegaLite.compile` on every
swap. The driver verifies zero row-scale JSON round-trips on fresh embeds and
swaps, zero `vegaLite.compile` calls on planned swaps (including single fixed
log-Y domain updates and shared small reference lines), pixel identity with a
fresh embed, safe fail-closed fallbacks (empty legend drop/restore, diverging
deduplicated reference lines, changed listed ticks, two fixed-domain scales),
light image export isolation, caller row immutability under `format.parse` and
raw-Vega source transforms, and `_swapPlans` disposal.
"""
@testitem "embed and same-structure swaps skip full-row JSON cloning and swap-time Vega-Lite compile" setup=[AoVBrowserServer] tags=[:browser, :regression] begin
    using AlgebraOfVega, HTMXObjects, JSON
    import HTMX

    outputs = ["Concentration (ng/mL)", "Effect (%)", "Marker (U/L)"]
    scenarios = ["Regimen A", "Regimen B"]
    # 1,000 points × 2 scenarios × 3 panels = 6,000 rows (~700 KB expanded row JSON),
    # comfortably above the driver's 100 KB big-JSON threshold while fast in Chrome.
    days = collect(range(0.0, 28.0; length=1000))
    function profiles(dose)
        r = (; scenario=String[], output_label=String[], day=Float64[], q2_5=Float64[], q25=Float64[],
            q50=Float64[], q75=Float64[], q97_5=Float64[])
        n = length(outputs) * length(scenarios) * length(days)
        sizehint!(r.scenario, n); sizehint!(r.output_label, n); sizehint!(r.day, n)
        sizehint!(r.q2_5, n); sizehint!(r.q25, n); sizehint!(r.q50, n); sizehint!(r.q75, n); sizehint!(r.q97_5, n)
        for (oi, o) in enumerate(outputs), (si, s) in enumerate(scenarios), d in days
            m = oi == 1 ? dose * 100 * exp(-0.35 * mod(d, 1 + si)) * (1 - exp(-2d)) + 1e-4 :
                oi == 2 ? -50 * dose / (dose + 40) * (1 - exp(-d)) : 10 + dose / 10 * sin(d / 3)^2
            push!(r.scenario, s); push!(r.output_label, o); push!(r.day, d)
            push!(r.q2_5, round(0.3m; digits=5)); push!(r.q25, round(0.75m; digits=5))
            push!(r.q50, round(m; digits=5)); push!(r.q75, round(1.3m; digits=5))
            push!(r.q97_5, round(2.2m; digits=5))
        end
        r
    end
    only_output(r, o) = (; (k => v[r.output_label .== o] for (k, v) in pairs(r))...)
    function cut(r)
        hi = maximum(only_output(r, outputs[1]).q97_5)
        (10.0^floor(log10(hi) - 6), hi)
    end
    function tc_spec(dose; ref2=10.0, ref3=10.0)
        r = profiles(dose)
        c = cut(r)
        panels = map(enumerate(outputs)) do (oi, o)
            sub = only_output(r, o)
            layers = data(sub) * mapping(:day => "Time (days)", :q50 => o;
                color=:scenario => sorter(scenarios) => "Scenario") *
                lineribbon(bands=[:q2_5 => :q97_5, :q25 => :q75])
            if oi == 2
                layers += data((; y=[ref2])) * mapping(:y) * visual(HLines; linestyle=:dash)
                layers += data((; y=[-25.0])) * mapping(:y) * visual(HLines; linestyle=:dot)
            elseif oi == 3
                layers += data((; y=[ref3])) * mapping(:y) * visual(HLines; linestyle=:dash)
                layers += data((; y=[22.0])) * mapping(:y) * visual(HLines; linestyle=:dot)
            end
            axis = oi == 1 ?
                config(scales=scales(Y=(; scale=log10, domain=c, clamp=true, nice=false))) : config()
            layers * config(; link=(; group="tc-clone", key=:output_label), height=120) * axis
        end
        vconcat(panels...), c, maximum(only_output(r, outputs[1]).q50)
    end

    # Coloured figure that can be emptied to test `_planSwap` empty-legend fallback.
    function legend_spec(rows)
        data(rows) * mapping(:x => "X", :y => "Y"; color=:g => "Group") * visual(Lines) * config(height=120)
    end
    leg_full = (; x=[1.0, 2.0, 1.0, 2.0], y=[1.0, 3.0, 2.0, 4.0], g=["A", "A", "B", "B"])
    leg_empty = (; x=Float64[], y=Float64[], g=String[])

    # Figure with listed axis ticks (triggers compile fallback when ticks change).
    function ticks_spec(ticks, scale_y)
        r = (; x=collect(range(10.0, 60.0; length=600)), y=[scale_y * sin(i / 50) for i in 1:600])
        data(r) * mapping(:x => "Dose", :y => "Response") * visual(Lines) *
            config(height=120, encoding=(; x=(; axis=(; values=ticks))))
    end

    # Figure with TWO fixed-domain continuous scales (triggers compile fallback when one changes).
    function two_dom_spec(xdom, ydom, scale_y)
        r = (; x=collect(range(0.0, 10.0; length=600)), y=[scale_y * (1 + sin(i / 40)) for i in 1:600])
        data(r) * mapping(:x => "X", :y => "Y") * visual(Lines) *
            config(height=120, scales=scales(X=(; domain=xdom), Y=(; domain=ydom)))
    end

    # Deduplicated small ref lines that later diverge.
    function dedup_spec(dose, r0, r1)
        xs = collect(0.0:1.0:20.0)
        p0 = (data((; x=xs, y=dose .* (1 .+ sin.(xs ./ 5)))) * mapping(:x => "X", :y => "P0") * visual(Lines) +
              data((; y=[r0])) * mapping(:y) * visual(HLines; linestyle=:dash)) * config(height=100)
        p1 = (data((; x=xs, y=dose .* (2 .+ cos.(xs ./ 5)))) * mapping(:x => "X", :y => "P1") * visual(Lines) +
              data((; y=[r1])) * mapping(:y) * visual(HLines; linestyle=:dash)) * config(height=100)
        vconcat(p0, p1)
    end

    spec_a, dom_a, max_a = tc_spec(60.0)
    spec_b, dom_b, max_b = tc_spec(85.0)
    spec_c, dom_c, max_c = tc_spec(45.0)

    html(x) = sprint(show, MIME"text/html"(), x)
    figure(spec, id, title) = html(with_plot_caption(spec, CaptionSpec(; title); plot_id=id))
    fixtures = Dict(
        "tc_a" => figure(spec_a, "tc-plot", "60 mg"),
        "tc_b" => figure(spec_b, "tc-plot", "85 mg"),
        "tc_b_ctrl" => figure(spec_b, "tc-ctrl", "85 mg control"),
        "tc_update_c" => html(update_spec("tc-plot", spec_c)),
        "leg_full" => figure(legend_spec(leg_full), "leg-plot", "Full"),
        "leg_empty" => figure(legend_spec(leg_empty), "leg-plot", "Empty"),
        "ticks_a" => figure(ticks_spec([10.0, 20.0, 40.0, 60.0], 1.0), "ticks-plot", "Ticks a"),
        "ticks_b" => figure(ticks_spec([10.0, 20.0, 35.0, 40.0, 60.0], 1.5), "ticks-plot", "Ticks b"),
        "two_a" => figure(two_dom_spec((0.0, 10.0), (0.0, 4.0), 1.0), "two-plot", "Two doms a"),
        "two_b" => figure(two_dom_spec((0.0, 10.0), (0.0, 8.0), 2.0), "two-plot", "Two doms b"),
        "dedup_a" => figure(dedup_spec(5.0, 10.0, 10.0), "dedup-plot", "Dedup a"),
        "dedup_same" => figure(dedup_spec(7.0, 10.0, 10.0), "dedup-plot", "Dedup same"),
        "dedup_div" => figure(dedup_spec(7.0, 10.0, 18.0), "dedup-plot", "Dedup diverge"),
    )
    meta = Dict(
        "dom_a" => collect(dom_a), "dom_b" => collect(dom_b), "dom_c" => collect(dom_c),
        "max_a" => max_a, "max_b" => max_b, "max_c" => max_c,
    )
    driver = read(joinpath(@__DIR__, "swap_clone_budget.js"), String)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-swap-clone-") do dir
            HTMXObjects.copy_vendorfiles(joinpath(dir, "htmxo"); packages=(:htmx,), runtime=false)
            head = join(html.(HTMXObjects.vendor_head("htmxo"; packages=(:htmx,)))) *
                   join(html.(vega_head(; source=:vendor, base="/vendor")))
            write(joinpath(dir, "page.html"), """
                <!DOCTYPE html>
                <html><head><meta charset="utf-8"><link rel="icon" href="data:,">$head
                <style>body{margin:0} main{width:1000px}</style></head>
                <body><main>
                <div id="tc-host"></div>
                <div id="ctrl-host"></div>
                <div id="leg-host"></div>
                <div id="ticks-host"></div>
                <div id="two-host"></div>
                <div id="dedup-host"></div>
                <div id="iso-host"></div>
                </main>
                <pre id="aov-swap-clone-results"></pre>
                <script>window.AOV_FIXTURES = $(replace(JSON.json(fixtures), "</" => "<\\/"));
                window.AOV_META = $(JSON.json(meta));</script>
                <script>$driver</script>
                </body></html>
                """)
            with_page_server(dir) do root
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1440,1400
                    --virtual-time-budget=120000 --dump-dom $(root * "/page.html")`,
                    stderr=joinpath(dir, "chrome.log")), String)
                result = match(r"<pre id=\"aov-swap-clone-results\">([^<]+)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] >= 58
                    @test isempty(report["failures"])
                    @info "swap clone budget browser checks" checks=report["checks"]
                    isempty(report["failures"]) || println(JSON.json(report["failures"]))
                end
            end
        end
    end
end
