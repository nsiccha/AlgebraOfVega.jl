using TestItemRunner

"""
A fresh embed of a runtime-sized figure corrects a pure-width overshoot in
place on the mounted Vega view instead of running a second full `vegaEmbed`.

Regression (snag `vconcat-fresh-em-4f6dc4f3`): on a fresh embed (initial page
load, or a same-id htmx swap whose spec structure changed and cannot `_adopt`
in place), `_fitCorrection` always invoked `doEmbed(budget)` even when the
only adjustment was narrowing the plot/panel width signals. Every runtime-sized
`vconcat` stack — and every fitted single, layered, faceted, `hconcat` or
`concat` figure whose chrome exceeded the initial 30 px estimate — therefore
ran `vegaEmbed` twice and inserted `canvas.marks` twice back-to-back.
`_refitOnRelayout` now drives both the initial post-paint correction and
subsequent relayouts through `_widthSignals`, so pure-width corrections update
the existing view in place (one `vegaEmbed`, one drawing element, pixel-identical
to compiling at the corrected width) while compiled layout remedies (such as
moving a side legend above a narrow frame) still re-embed.
"""
@testitem "fresh embed applies pure-width fit correction in place" setup=[AoVBrowserServer] tags=[:browser, :regression] begin
    using AlgebraOfVega, HTMXObjects, JSON
    import HTMX

    outputs = ["Concentration (ng/mL)", "Effect (%)", "Marker (U/L)"]
    days = collect(0.0:0.5:14.0)
    function profiles(dose, scenarios)
        r = (; scenario=String[], output_label=String[], day=Float64[], q2_5=Float64[], q25=Float64[],
            q50=Float64[], q75=Float64[], q97_5=Float64[])
        for (oi, o) in enumerate(outputs), (si, s) in enumerate(scenarios), d in days
            m = oi == 1 ? dose * 100 * exp(-0.35 * mod(d, 1 + si)) * (1 - exp(-2d)) + 1e-4 :
                oi == 2 ? -50 * dose / (dose + 40) * (1 - exp(-d)) : 10 + dose / 10 * sin(d / 3)^2
            push!(r.scenario, s); push!(r.output_label, o); push!(r.day, d)
            push!(r.q2_5, 0.3m); push!(r.q25, 0.75m); push!(r.q50, m); push!(r.q75, 1.3m); push!(r.q97_5, 2.2m)
        end
        r
    end
    only_output(r, o) = (; (k => v[r.output_label .== o] for (k, v) in pairs(r))...)
    function cut(r)
        hi = maximum(only_output(r, outputs[1]).q97_5)
        (10.0^floor(log10(hi) - 6), hi)
    end
    function stack_spec(dose, scenarios; percentiles=false)
        r = profiles(dose, scenarios)
        c = cut(r)
        panels = map(enumerate(outputs)) do (oi, o)
            sub = only_output(r, o)
            colour = length(scenarios) > 1 ? (; color=:scenario => sorter(scenarios) => "Scenario") : (;)
            layers = data(sub) * mapping(:day => "Time (days)", :q50 => o; colour...) *
                lineribbon(bands=[:q2_5 => :q97_5, :q25 => :q75])
            if percentiles
                spread = (; day=vcat(sub.day, sub.day), q50=vcat(0.5 .* sub.q50, 1.6 .* sub.q50),
                    scenario=vcat(sub.scenario, sub.scenario),
                    line=vcat(sub.scenario .* " 5th", sub.scenario .* " 95th"))
                layers += data(spread) * mapping(:day => "Time (days)", :q50 => o; group=:line, colour...) *
                    visual(Lines; linestyle=:dash)
            end
            axis = oi == 1 ?
                config(scales=scales(Y=(; scale=log10, domain=c, clamp=true, nice=false))) : config()
            layers * config(; link=(; group="tc-plot", key=:output_label), height=140) * axis
        end
        vconcat(panels...)
    end

    # Other runtime-sized shapes whose first paint overshoots and narrows via `_widthSignals`.
    sc2 = ["Regimen A (long label)", "Regimen B (long label)"]
    r2 = profiles(60.0, sc2)
    single_sub = only_output(r2, outputs[1])
    top_spec = data(single_sub) * mapping(:day => "Time (days)", :q50 => outputs[1];
        color=:scenario => sorter(sc2) => "Scenario") * (visual(Lines) + visual(Scatter)) * config(height=150)
    facet_rows = (; day=r2.day, q50=r2.q50, scenario=r2.scenario, panel=r2.output_label)
    facet_spec = data(facet_rows) * mapping(:day => "Time (days)", :q50 => "Value";
        color=:scenario => sorter(sc2) => "Scenario", col=:panel) * (visual(Lines) + visual(Scatter)) * config(height=130)
    encfacet_spec = data(facet_rows) * mapping(:day => "Time (days)", :q50 => "Value";
        color=:scenario => sorter(sc2) => "Scenario", col=:panel) * visual(Lines) * config(height=130)
    hconcat_spec = data(facet_rows) * mapping(:day => "Time (days)", :q50 => "Value";
        color=:scenario => sorter(sc2) => "Scenario", col=:panel) * visual(Lines) *
        config(height=130, scales=scales(Y=(; scale=Dict(outputs[1] => log10))))
    concat_spec = data(facet_rows) * mapping(:day => "Time (days)", :q50 => "Value";
        color=:scenario => sorter(sc2) => "Scenario", layout=:panel) * visual(Lines) *
        config(height=130, scales=scales(Y=(; scale=Dict(outputs[1] => log10))))

    html(x) = sprint(show, MIME"text/html"(), x)
    figure(spec, id, title) = html(with_plot_caption(spec, CaptionSpec(; title); plot_id=id))
    sc_one = ["Regimen A"]
    sc_two = ["Regimen A (baseline)", "Regimen B (compared)"]
    sc_long = ["Regimen A · extended scenario label", "Regimen B · second extended scenario label"]

    fixtures = Dict(
        "one" => figure(stack_spec(60.0, sc_one), "tc-plot", "One scenario"),
        "two" => figure(stack_spec(60.0, sc_two), "tc-plot", "Two scenarios"),
        "two_perc" => figure(stack_spec(60.0, sc_two; percentiles=true), "tc-plot", "Two scenarios + percentiles"),
        "long" => figure(stack_spec(60.0, sc_long; percentiles=true), "tc-plot", "Longer legend labels"),
        "long_next_dose" => figure(stack_spec(80.0, sc_long; percentiles=true), "tc-plot", "Same structure, 80 mg"),
    )
    shape_specs = Dict(
        "vconcat" => AlgebraOfVega._embed_spec(stack_spec(60.0, sc_two)),
        "top" => AlgebraOfVega._embed_spec(top_spec),
        "facet" => AlgebraOfVega._embed_spec(facet_spec),
        "encfacet" => AlgebraOfVega._embed_spec(encfacet_spec),
        "hconcat" => AlgebraOfVega._embed_spec(hconcat_spec),
        "concat" => AlgebraOfVega._embed_spec(concat_spec),
        "narrow_remedy" => AlgebraOfVega._embed_spec(top_spec),
    )
    driver = read(joinpath(@__DIR__, "fresh_embed_inplace_fit.js"), String)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-fresh-inplace-") do dir
            HTMXObjects.copy_vendorfiles(joinpath(dir, "htmxo"); packages=(:htmx,), runtime=false)
            head = join(html.(HTMXObjects.vendor_head("htmxo"; packages=(:htmx,)))) *
                   join(html.(vega_head(; source=:vendor, base="/vendor")))
            write(joinpath(dir, "page.html"), """
                <!DOCTYPE html>
                <html><head><meta charset="utf-8"><link rel="icon" href="data:,">$head
                <style>body{margin:0} main{width:1000px} #shape-wrap{width:1000px}</style></head>
                <body><main>
                <div id="result"></div>
                <div id="shape-wrap"><div class="aov-plot-area"><div id="shape-plot"></div></div></div>
                </main>
                <pre id="aov-fresh-inplace-results"></pre>
                <script>window.AOV_FIXTURES = $(replace(JSON.json(fixtures), "</" => "<\\/"));</script>
                <script>window.AOV_SHAPES = $(replace(JSON.json(shape_specs), "</" => "<\\/"));</script>
                <script>$driver</script>
                </body></html>
                """)
            with_page_server(dir) do root
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1440,1400
                    --virtual-time-budget=120000 --dump-dom $(root * "/page.html")`,
                    stderr=joinpath(dir, "chrome.log")), String)
                result = match(r"<pre id=\"aov-fresh-inplace-results\">([^<]+)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] >= 80
                    @test isempty(report["failures"])
                    @info "fresh-embed in-place fit browser checks" checks=report["checks"]
                    isempty(report["failures"]) || println(JSON.json(report["failures"]))
                end
            end
        end
    end
end
