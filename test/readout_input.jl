using TestItemRunner

# The readout without a mouse: a finger sliding sideways over the plot, a tap
# on empty plot space, and the arrow keys on the focused plot. Before 0.2.190
# the runtime ignored a finger and a plot took no focus, so a phone or keyboard
# reader could not get a value off a line (snag `readout-by-finge-14d02b7a`).
# The driver sends real touches, keys and mouse input over DevTools: what
# `touch-action` leaves to the browser only shows there.
@testitem "the readout by finger and by arrow keys" setup=[AoVChrome] tags=[:regression, :browser, :interactivity, :texts] begin
    using AlgebraOfVega, HTMXObjects
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)

    @test plot_texts().readout_keys == "The left and right arrow keys read out the values"
    @test plot_texts(:de).readout_keys == "Die Pfeiltasten links und rechts lesen die Werte ab"

    years = collect(2000.0:2010.0)
    rows = (; x=repeat(years, 2), y=vcat(20 .- (years .- 2000), 5 .+ (years .- 2000) ./ 2), s=repeat(["A", "B"], inner=11))
    size = config(width=250, height=200)
    lines = data(rows) * mapping(:x => "Year", :y => "Value"; color=:s) * visual(Lines)
    linked = lines * size * config(link=(; group="years", key=:x))
    # Points apart from each other, with a gap in x.
    points = data((; x=[1.0, 2, 3, 6], y=[1.0, 4, 2, 3])) * mapping(:x => "Group", :y => "Deviation") *
        visual(Scatter) * size * config(readout=true)
    facets = data(rows) * mapping(:x => "Year", :y => "Value"; col=:s) * visual(Lines) * config(width=110, height=110)
    wide = lines * config(width=900, height=200, title="A wide plot")
    # Bins no vertex of the curve falls in are stops of their own.
    bins = data((; v=[0.5, 1.5, 1.5, 2.5, 2.5, 2.5])) * mapping(:v => "Dose") * histogram(bins=0:1:3) * size +
        data((; v=[0.5, 0.75], n=[1.0, 2.0])) * mapping(:v => "Dose", :n => "Fit") * visual(Lines)
    brush = to_vegalite(lines * size)
    brush["params"] = [Dict("name" => "brush", "select" => Dict("type" => "interval", "encodings" => ["x"]))]
    foreach(l -> delete!(l, "params"), get(brush, "layer", Dict[]))

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-readout-input-") do dir
            plots = [vdraw(linked; id="ri-lines"),
                with_plot_caption(points, "Punkte"; plot_id="ri-points", texts=plot_texts(:de)),
                vdraw(facets; id="ri-facets"), vdraw(bins; id="ri-bins"), vdraw(wide; id="ri-wide"),
                to_node(brush; id="ri-brush"), vdraw(lines * size * config(readout=false); id="ri-off")]
            head = join(html(n) for n in vega_head(; source=:inline))
            page = joinpath(dir, "page.html")
            # A plot at a time on the screen, with room to scroll.
            write(page, "<!doctype html><meta charset='utf-8'><meta name='viewport' content='width=device-width'>" * head *
                "<body style='margin:8px'><div style='height:500px'></div>" *
                join("<div>" * html(p) * "</div><div style='height:600px'></div>" for p in plots) *
                "<div style='height:1500px'></div></body>")
            node = something(Sys.which("node"))
            driver = joinpath(@__DIR__, "readout_input.mjs")
            output = chrome_output(`$node $driver $chrome $page $(joinpath(dir, "profile"))`,
                                   joinpath(dir, "chrome.log"))
            @test occursin("readout input checks passed", output)
            println(strip(output))
        end
    end
end
