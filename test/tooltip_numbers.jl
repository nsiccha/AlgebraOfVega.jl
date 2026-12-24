using TestItemRunner

# A number in a plain mark's tooltip that no one gave a format. Vega-Lite writes
# it at up to twelve significant digits, so hovering a point of Bruno's report
# figures read "Average latent concentration to the reading (ng/mL) 68.8924938596"
# (snag `aov-plain-mark-t-e9c27e85`). It now follows the rule of the readout and
# of the tables under a figure (decision `0n8bisj`): a whole number exactly, any
# other at four significant digits, from 10,000 on in its unit.
@testitem "Tooltip numbers: the pages that carry the patch" tags=[:tooltips, :standalone] begin
    using AlgebraOfVega
    pts = (; x=[1.0, 2.0], y=[68.8924938596, -0.906556029682], g=["a", "b"])
    spec = data(pts) * mapping(:x, :y) * visual(Scatter)
    # The spec itself carries no format: a page that reads it elsewhere is unchanged.
    @test all(t -> !haskey(t, "format"), to_vegalite(spec)["encoding"]["tooltip"])
    @test !haskey(get(to_vegalite(spec), "config", Dict()), "tooltipFormat")
    # A bare page has no runtime and embeds the functions, with its locale's words.
    @test occursin("_tooltipNumbersPatch(vg, ", to_html(spec)) && occursin("{number}k", to_html(spec))
    @test occursin("{number}\u00a0Mio.", to_html(spec * locale_config(:de)))
    names = data((; a=["p", "q"], b=["r", "s"])) * mapping(:a, :b) * visual(Scatter)
    @test !occursin("_tooltipNumbersPatch", to_html(names))
end

@testitem "Tooltip numbers in the browser" setup=[AoVChrome] tags=[:tooltips, :browser, :regression] begin
    using AlgebraOfVega, HTMXObjects, HTMX, JSON
    include("browser_checks.jl")

    # The reporter's four numbers, a count, a large fraction, a year, a tiny
    # number, the noise of 0.1 + 0.2, and zero.
    v = [68.8924938596, -0.906556029682, 34.8377592731, -59.6087104588, 2243517.0, 22430.123, 2015.0,
        3.81234e-5, 0.1 + 0.2, 0.0]
    rows = (; i=1:length(v), v, lo=v .- 1.23456, hi=v .+ 1.23456, g=repeat(["a", "b"], 5))
    size = config(width=300, height=160)
    scatter = data(rows) * mapping(:i => "Reading", :v => "Conc. (ng/mL)"; color=:g => "Arm") * visual(Scatter) * size
    bars = data(rows) * mapping(:i => "Reading", :lo => "Low", :hi => "High") * visual(Rangebars) * size
    authored = scatter * config(encoding=Dict(:tooltip => [
        Dict("field" => "v", "type" => "quantitative", "title" => "one place", "format" => ".1f"),
        Dict("field" => "v", "type" => "quantitative", "title" => "format(1, \"\") left")]))
    figures = Dict(
        "tn-points" => scatter,
        "tn-de" => scatter * locale_config(:de),
        "tn-bars" => bars,
        "tn-authored" => authored,
        "tn-figure" => scatter * config(config=(; tooltipFormat=(; numberFormat=".6~r"))),
        "tn-hist" => data((; x=[1000.1, 1000.3, 1000.6])) * mapping(:x => "Size") * histogram(bins=1000:0.25:1000.75) * size)
    cells = cell_charts(data((; site=[1, 1, 2, 2], f=["a", "b", "a", "b"], t=[68.8924938596, 3.0, 1.23456789, 0.5])) *
        mapping(:f, :t => "Area"; layout=:site) * visual(BarPlot) * config(width=150, height=34); id="tncells")
    table = sortable_table(["Site", "Area"], [h.tr(h.td(string(s)), cells[s]) for s in (1, 2)])
    # The bare page draws through vega-embed directly and hands its view over.
    capture = "<script>(function () { var embed = window.vegaEmbed; window.aovBareViews = {}; " *
        "window.vegaEmbed = function (el, spec, opts) { return embed(el, spec, opts).then(function (r) { " *
        "window.aovBareViews[String(el).replace('#', '')] = r.view; return r; }); }; })();</script>"
    bare = replace(to_html(scatter * locale_config(:de); id="tn-bare"), r"<script [^>]*\bsrc=[^>]*></script>" => "")
    body = join(html(vdraw(figures[id]; id)) for id in sort!(collect(keys(figures)))) * html(table) * capture * bare
    browser_checks(body, joinpath(@__DIR__, "tooltip_numbers.js"), "aov-tooltip-numbers-results";
        min_checks=15, window_size="1200,2600", budget=30000)
end
