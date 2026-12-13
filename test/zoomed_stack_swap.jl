using TestItemRunner

"""
A runtime-sized composition the reader has zoomed keeps its view and the
zoom across a same-id swap of its rows and `update_spec`, and clearing the
zoom lays the figure out again.

AlgebraOfVega todo `0fpgozy`, found while handling snag
`fixed-scale-doma-0329bebf` (reporter Bruno web-sim). A swap or `update_spec`
whose rows alone change is kept in place and laid out again
(`_runRelayout`), and that relayout is measured against the figure's column
(`_fitCorrection`). Under a zoom that narrows a panel's labels (Bruno's
new-subject Time course: [1, 100] drops "1,000" and "10,000") the drawing
comes out short of its column and the correction widens the panels back; under
one whose labels are wider it overshoots and narrows them. A single plot or a
facet applies that correction to its view through a width signal. A stack
(`vconcat`), a per-panel-Y wrap (`concat`) and a per-column-Y `hconcat` had
none, so the correction re-embedded: the view was replaced, the zoom dropped,
and the swap paid two embeds. Vega-Lite compiles the equal panel widths the
runtime writes to one signal (`width`, `childWidth`) or one per column
(`concat_<k>_child_width`), so these now correct in place too
(`_panelWidthSignals`). The same relayout made a stack's "Show intervals"
switch re-embed it (todo `0vc06ig`).

The layout a relayout under a zoom makes has no room for the full labels that
clearing the zoom brings back: a single plot's y title then stood 14 px past
the drawing's left edge until the next data change. Clearing the last zoom
selection now lays the figure out again (`_relayoutOnZoomClear`).

The driver swaps with the vendored htmx 2 under fixed ids: the Time course
stack (three panels of bands, linear axes) zoomed to [0, 100] (narrower
labels) across another dose, the same rows and `update_spec`, then cleared;
zoomed to [1e-4, 2e-4] (wider labels) across another dose; a low dose that
needs less room, unzoomed; the "Show intervals" switch; the stack with its top
panel on a clamped log axis, zoomed, across the same rows; a column facet and a
wrapped facet with per-panel Y scales; and a single plot, whose zoom was kept
already. Each stage checks that the view and element are kept with no embed,
that the zoom stays, that the correction ran in the expected direction, and
that the figure fits its column with every axis text inside the drawing.
"""
@testitem "a zoomed runtime-sized composition keeps its view and zoom across a rows swap" setup=[AoVBrowserServer] tags=[:browser, :regression] begin
    using AlgebraOfVega, HTMXObjects, JSON
    import HTMX

    outputs = ["Concentration (ng/mL)", "Effect (%)", "Marker (U/L)"]
    scenarios = ["Daily", "Twice daily"]
    days = collect(0.0:0.25:21.0)
    # Per output and scenario, a median over days and bands around it.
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
    function tc_spec(dose; log_concentration=false)
        r = profiles(dose)
        panels = map(enumerate(outputs)) do (oi, o)
            axis = oi == 1 && log_concentration ?
                config(scales=scales(Y=(; scale=log10, domain=cut(dose), clamp=true, nice=false))) : config()
            data(only_output(r, o)) * mapping(:day => "Time (days)", :q50 => o;
                color=:scenario => sorter(scenarios) => "Scenario") * lineribbon(bands=[:q2_5 => :q97_5, :q25 => :q75]) *
                config(; link=(; group="tc", key=:output_label), height=160) * axis
        end
        vconcat(panels...)
    end
    # The first output alone: a single layered plot.
    single_spec(dose) = data(only_output(profiles(dose), outputs[1])) *
        mapping(:day => "Time (days)", :q50 => outputs[1]; color=:scenario => sorter(scenarios) => "Scenario") *
        lineribbon(bands=[:q2_5 => :q97_5, :q25 => :q75]) * config(; height=160)
    # Per-panel Y keys on a column facet (an hconcat) or a wrap (a concat).
    panel_rows(dose) = let r = profiles(dose); (; day=r.day, q50=r.q50, panel=r.output_label) end
    per_panel(facet, dose) = data(panel_rows(dose)) * mapping(:day, :q50; facet...) * visual(Lines) *
        config(height=120, scales=scales(Y=(; scale=Dict(outputs[3] => log10))))
    html(x) = sprint(show, MIME"text/html"(), x)
    figure(spec, id, title) = html(with_plot_caption(spec, CaptionSpec(; title); plot_id=id))
    fixtures = Dict(
        "a" => figure(tc_spec(60.0), "tc-plot", "60 mg"),
        "b" => figure(tc_spec(65.0), "tc-plot", "65 mg"),
        "b_again" => figure(tc_spec(65.0), "tc-plot", "65 mg again"),
        "c" => figure(tc_spec(80.0), "tc-plot", "80 mg"),
        "update_d" => html(update_spec("tc-plot", tc_spec(50.0))),
        "low" => figure(tc_spec(0.5), "tc-plot", "0.5 mg"),
        "log_b" => figure(tc_spec(65.0; log_concentration=true), "log-plot", "log 65 mg"),
        "log_b_again" => figure(tc_spec(65.0; log_concentration=true), "log-plot", "log 65 mg again"),
        "pc" => figure(per_panel((; col=:panel), 60.0), "pc-plot", "per column 60 mg"),
        "pc_b" => figure(per_panel((; col=:panel), 65.0), "pc-plot", "per column 65 mg"),
        "pw" => figure(per_panel((; layout=:panel), 60.0), "pw-plot", "wrapped 60 mg"),
        "pw_b" => figure(per_panel((; layout=:panel), 65.0), "pw-plot", "wrapped 65 mg"),
        "s_a" => figure(single_spec(60.0), "one-plot", "single 60 mg"),
        "s_b" => figure(single_spec(65.0), "one-plot", "single 65 mg"))
    driver = read(joinpath(@__DIR__, "zoomed_stack_swap.js"), String)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-zoomed-stack-") do dir
            HTMXObjects.copy_vendorfiles(joinpath(dir, "htmxo"); packages=(:htmx,), runtime=false)
            head = join(html.(HTMXObjects.vendor_head("htmxo"; packages=(:htmx,)))) *
                   join(html.(vega_head(; source=:vendor, base="/vendor")))
            write(joinpath(dir, "page.html"), """
                <!DOCTYPE html>
                <html><head><meta charset="utf-8"><link rel="icon" href="data:,">$head
                <style>body{margin:0} main{width:1040px}</style></head>
                <body><main><div id="result"></div><div id="logs"></div><div id="cols"></div>
                <div id="wraps"></div><div id="single"></div><div id="sink" hidden></div></main>
                <pre id="aov-zoomed-stack-results"></pre>
                <script>window.AOV_FIXTURES = $(replace(JSON.json(fixtures), "</" => "<\\/"));</script>
                <script>$driver</script>
                </body></html>
                """)
            with_page_server(dir) do root
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1440,1400
                    --virtual-time-budget=120000 --dump-dom $(root * "/page.html")`,
                    stderr=joinpath(dir, "chrome.log")), String)
                result = match(r"<pre id=\"aov-zoomed-stack-results\">([^<]+)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] >= 135
                    @test isempty(report["failures"])
                    @info "zoomed composition swap browser checks" checks=report["checks"]
                    isempty(report["failures"]) || println(JSON.json(report["failures"]))
                end
            end
        end
    end
end
