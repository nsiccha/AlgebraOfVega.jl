using TestItemRunner

"""
A figure whose scale fixes its domain as two numbers that follow the rows,
swapped in under the same plot id with other rows and another domain, is
updated in place like a figure whose rows alone change: its view and element
stay, the reader's zoom stays, and the axis spans the new domain.

Snag `fixed-scale-doma-0329bebf` (reporter Bruno web-sim): the new-subject
Time course stacks three panels (`vconcat`), and the concentration panel is
on a clamped log axis cut six decades below the highest value it draws,
`scales(Y = (; scale = log10, domain = (lo, hi), clamp = true, nice = false))`.
The upper end is the data's maximum, so almost every control change brought
another domain, and that one change made the swap structural: the figure
embedded afresh, the reader's zoom was reset and the change paid an embed
instead of a data swap. The same figure on linear axes was kept.

The driver swaps with the vendored htmx 2: Bruno's figure shape (three
stacked panels of bands coloured by scenario, the first on the clamped log
axis) at doses 60, 65 and 80 mg, the same figure again, an `update_spec`
refresh, and a re-embed after those (the last domain stays). Before the
80 mg swap the reader zooms the log panel's y (its own zoom selection, as a
wheel zoom sets it): the zoom stays through the swap and wins over the new
domain, and clearing it shows that domain. The zoom keeps the axis's widest
label: one that narrows the labels makes the swap's relayout of this
runtime-sized stack widen it back by an embed (`_fitCorrection`), which drops
the zoom with any swap of rows, a fixed domain or not (the linear control
too); that is a separate defect, AlgebraOfVega todo `0fpgozy`. The
controls: the same figure on linear axes is kept before and after the
change; a changed axis title, and a log axis turned linear, still embed
afresh. A dose ladder whose x domain the figure states, read in the
Intervals drawing, which widens that domain by half its dodge step, is kept
across another ladder too, its x scale where an embed of the new ladder at
the same width puts it.
"""
@testitem "a same-id swap or update_spec whose fixed scale domain follows the rows is kept in place" setup=[AoVBrowserServer] tags=[:browser, :regression] begin
    using AlgebraOfVega, HTMXObjects, JSON
    import HTMX

    outputs = ["Concentration (ng/mL)", "Effect (%)", "Marker (U/L)"]
    scenarios = ["Daily", "Twice daily"]
    days = collect(0.0:0.25:21.0)
    # Per output and scenario, a median over days and bands around it; the
    # concentration's lowest band reaches far below its highest.
    function profiles(dose)
        r = (; scenario=String[], output_label=String[], day=Float64[], q2_5=Float64[], q25=Float64[],
            q50=Float64[], q75=Float64[], q97_5=Float64[])
        for (oi, o) in enumerate(outputs), (si, s) in enumerate(scenarios), d in days
            m = oi == 1 ? dose * 100 * exp(-0.4 * mod(d, 1 + si)) * (1 - exp(-3d)) + 1e-9 :
                oi == 2 ? 50 * dose / (dose + 40) * (1 - exp(-d)) : 10 + dose / 10 * sin(d / 3)^2
            push!(r.scenario, s); push!(r.output_label, o); push!(r.day, d)
            push!(r.q2_5, 0.2m); push!(r.q25, 0.7m); push!(r.q50, m); push!(r.q75, 1.4m); push!(r.q97_5, 2.5m)
        end
        r
    end
    only_output(r, o) = (; (k => v[r.output_label .== o] for (k, v) in pairs(r))...)
    # web-sim's cut: six decades below the highest value the panel draws.
    function cut(dose)
        hi = maximum(only_output(profiles(dose), outputs[1]).q97_5)
        (10.0^floor(log10(hi) - 6), hi)
    end
    # web-sim's `timecourse_figure`, reduced.
    function tc_spec(dose; log_concentration=true, title=outputs[1])
        r = profiles(dose)
        panels = map(enumerate(outputs)) do (oi, o)
            layers = data(only_output(r, o)) * mapping(:day => "Time (days)", :q50 => (oi == 1 ? title : o);
                color=:scenario => sorter(scenarios) => "Scenario") * lineribbon(bands=[:q2_5 => :q97_5, :q25 => :q75])
            axis = oi == 1 && log_concentration ?
                config(scales=scales(Y=(; scale=log10, domain=cut(dose), clamp=true, nice=false))) : config()
            layers * config(; link=(; group="tc", key=:output_label), height=160) * axis
        end
        vconcat(panels...)
    end
    # A dose ladder with an authored x domain, which the Intervals drawing
    # widens by half its dodge step: another ladder, another step.
    function ladder_spec(doses)
        r = (; dose=Float64[], scenario=String[], q50=Float64[], lo=Float64[], hi=Float64[])
        for (si, s) in enumerate(scenarios), d in doses
            m = d * 1000 * (si == 1 ? 1.0 : 0.85)
            push!(r.dose, d); push!(r.scenario, s); push!(r.q50, m); push!(r.lo, 0.2m); push!(r.hi, 3m)
        end
        data(r) * mapping(:dose => "Dose (mg)", :q50 => "Median"; color=:scenario => "Scenario") *
            lineribbon(bands=[:lo => :hi]) * config(scales=scales(X=(; scale=log10, nice=false, domain=(5.0, 400.0))))
    end
    html(x) = sprint(show, MIME"text/html"(), x)
    figure(spec, id, title) = html(with_plot_caption(spec, CaptionSpec(; title); plot_id=id))
    fixtures = Dict(
        "a" => figure(tc_spec(60.0), "tc-plot", "60 mg"),
        "b" => figure(tc_spec(65.0), "tc-plot", "65 mg"),
        "b_again" => figure(tc_spec(65.0), "tc-plot", "65 mg again"),
        "c" => figure(tc_spec(80.0), "tc-plot", "80 mg"),
        "update_d" => html(update_spec("tc-plot", tc_spec(50.0))),
        "title" => figure(tc_spec(50.0; title="Concentration (µg/L)"), "tc-plot", "Other title"),
        "linear" => figure(tc_spec(50.0; log_concentration=false), "tc-plot", "Linear"),
        "typ_a" => figure(tc_spec(60.0; log_concentration=false), "typ-plot", "Typical 60 mg"),
        "typ_b" => figure(tc_spec(65.0; log_concentration=false), "typ-plot", "Typical 65 mg"),
        "ladder_a" => figure(ladder_spec([10.0, 20.0, 40.0, 60.0]), "dose-plot", "Ladder a"),
        "ladder_b" => figure(ladder_spec([10.0, 20.0, 40.0, 80.0, 160.0]), "dose-plot", "Ladder b"))
    domains = Dict("a" => cut(60.0), "b" => cut(65.0), "c" => cut(80.0), "d" => cut(50.0))
    @test length(unique(values(domains))) == 4   # each swap brings another domain
    driver = read(joinpath(@__DIR__, "fixed_domain_swap.js"), String)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-fixed-domain-") do dir
            HTMXObjects.copy_vendorfiles(joinpath(dir, "htmxo"); packages=(:htmx,), runtime=false)
            head = join(html.(HTMXObjects.vendor_head("htmxo"; packages=(:htmx,)))) *
                   join(html.(vega_head(; source=:vendor, base="/vendor")))
            write(joinpath(dir, "page.html"), """
                <!DOCTYPE html>
                <html><head><meta charset="utf-8"><link rel="icon" href="data:,">$head
                <style>body{margin:0} main{width:1040px}</style></head>
                <body><main><div id="result"></div><div id="typical"></div><div id="doses"></div>
                <div id="sink" hidden></div></main>
                <pre id="aov-fixed-domain-results"></pre>
                <script>window.AOV_FIXTURES = $(replace(JSON.json(fixtures), "</" => "<\\/"));
                window.AOV_DOMAINS = $(JSON.json(Dict(k => collect(v) for (k, v) in domains)));</script>
                <script>$driver</script>
                </body></html>
                """)
            with_page_server(dir) do root
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1440,1400
                    --virtual-time-budget=90000 --dump-dom $(root * "/page.html")`,
                    stderr=joinpath(dir, "chrome.log")), String)
                result = match(r"<pre id=\"aov-fixed-domain-results\">([^<]+)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] >= 88
                    @test isempty(report["failures"])
                    @info "fixed scale domain swap browser checks" checks=report["checks"]
                    isempty(report["failures"]) || println(JSON.json(report["failures"]))
                end
            end
        end
    end
end
