using TestItemRunner

# `config(readout=(; hold, stops, focus, note))` (todo `09d3sw7`): a step chart
# lists every series at any x, the arrow keys stop where the figure says, the
# keyboard opens the readout at a chosen x, and a column's text follows a value.
# Before 0.2.229 two step lines that jump at different x were never listed
# together past their common first row, and the arrow keys visited every row's x.
@testitem "config(readout=(; …)) lowers to _aov.readout and refuses what a figure cannot read" tags=[:interactivity] begin
    using AlgebraOfVega, Dates
    rows = (; t=[1.0, 2.667, 10], y=[0.0, 0.5, 1], n=["0/2", "1/2", "2/2"])
    steps = data(rows) * mapping(:t, :y) * visual(Stairs)
    lowered(spec, opts) = to_vegalite(spec * config(readout=opts))["_aov"]["readout"]

    @test lowered(steps, (; hold=true, stops=[300, 10, 60.5, 10], focus=60, note=:n)) ==
        Dict("hold" => true, "stops" => [10, 60.5, 300], "focus" => 60, "note" => "n")
    @test lowered(steps, (; hold=true)) == Dict("hold" => true)
    @test lowered(steps, (; stops=1:3)) == Dict("stops" => [1, 2, 3])
    @test lowered(steps, (; hold=false, note="n")) == Dict("note" => "n")
    @test lowered(steps, true) === true
    # The rows go to the page once each, with the note's column.
    @test length(to_vegalite(steps * config(readout=(; hold=true, note=:n)))["data"]["values"]) == 3
    @test to_vegalite(steps * config(readout=(; hold=true, note=:n)))["data"]["values"][2]["n"] == "1/2"
    # The options change nothing but that entry.
    bare, set = to_vegalite(steps), to_vegalite(steps * config(readout=(; hold=true)))
    delete!(set["_aov"], "readout")
    @test get(bare, "_aov", Dict()) == set["_aov"]
    @test delete!(copy(bare), "_aov") == delete!(copy(set), "_aov")

    timed = data((; t=DateTime(2026, 3, 1) .+ Hour.(0:2), y=1:3)) * mapping(:t, :y) * visual(Stairs)
    @test lowered(timed, (; stops=[DateTime(2026, 3, 1, 1, 30)], focus=Date(2026, 3, 1))) ==
        Dict("stops" => ["2026-03-01T01:30:00"], "focus" => "2026-03-01T00:00:00")
    # The browser reads a Date column in UTC and a DateTime column in the reader's zone.
    dated = data((; t=Date(2026, 3, 1) .+ Day.(0:2), y=1:3)) * mapping(:t, :y) * visual(Stairs)
    @test lowered(dated, (; stops=[DateTime(2026, 3, 1, 12)], focus=Date(2026, 3, 2))) ==
        Dict("stops" => ["2026-03-01T12:00:00Z"], "focus" => "2026-03-02")
    # The encoding uses an escaped Vega-Lite path. Date detection needs
    # the literal key, including when several layers share the table.
    day = Symbol("time.day[1]")
    days = NamedTuple{(day, :y)}((Date(2026, 3, 1) .+ Day.(0:2), 1:3))
    dated_layers = data(days) * mapping(day, :y) * (visual(Stairs) + visual(Scatter))
    opts = (; stops=[DateTime(2026, 3, 1, 12)], focus=Date(2026, 3, 2))
    @test lowered(dated_layers, opts) == lowered(dated, opts)
    @test lowered(dated_layers, (; focus=opts.focus))["focus"] == "2026-03-02"
    @test lowered(dated_layers, (; stops=opts.stops))["stops"] == ["2026-03-01T12:00:00Z"]

    # In a stack each panel keeps its own options, and the readout is on.
    stack = to_vegalite(vconcat(steps * config(readout=(; hold=true)), data(rows) * mapping(:t, :y) * visual(Scatter)))
    @test stack["_aov"]["readout"] === true
    @test [p["readout"] for p in stack["_aov"]["panels"]] == [Dict("hold" => true), nothing]

    refusal(f) = try f(); "" catch e; e isa ArgumentError ? e.msg : rethrow() end
    @test occursin("unknown option :step", refusal(() -> config(readout=(; step=true))))
    for bad in ((; hold=1), (; stops=[]), (; stops=60), (; stops=[1, NaN]), (; stops=[1, Date(2026)]), (; stops=["60"]),
                (; focus=Inf), (; focus=true), (; focus="60"), (; note=""), (; note=1))
        @test occursin("config(readout=(; …)): `$(only(keys(bad)))`", refusal(() -> config(readout=bad)))
    end
    lines = data(rows) * mapping(:t, :y) * visual(Lines)
    @test occursin("no layer steps after its rows", refusal(() -> lowered(lines, (; hold=true))))
    @test occursin("no layer's table has a `count` column", refusal(() -> lowered(steps, (; note=:count))))
    draws = data((; x=repeat(1.0:3, 50), y=sin.(1:150), n=1:150)) * mapping(:x, :y) * lineribbon()
    @test occursin("computed from raw draws", refusal(() -> lowered(draws, (; note=:n))))
    @test occursin("which holds numbers", refusal(() -> lowered(steps, (; focus=Date(2026)))))
    @test occursin("which holds dates or times", refusal(() -> lowered(timed, (; stops=[60]))))
end

@testitem "a step chart's readout between rows, at keyboard stops and after a resize" setup=[AoVChrome] tags=[:regression, :browser, :interactivity] begin
    using AlgebraOfVega, Dates
    html(x) = sprint(show, MIME"text/html"(), x)

    # Start jumps at 2.667 and 10 seconds, Result at 8 and 30; one of the two
    # jobs behind Result is still running from 12 s on.
    jobs = (; t=[1, 2.667, 10, 1, 8, 12, 30], share=[0.0, 50, 100, 0, 50, 50, 100],
        s=["Start", "Start", "Start", "Result", "Result", "Result", "Result"],
        n=["0/2", "1/2", "2/2", "0/2", "1/2", "1/2, 1 running", "2/2"])
    log_x = scales(X=(; scale=log10, domain=(1, 100)))
    curve(table; kw...) = data(table) * mapping(:t => "Seconds", :share => "Share (%)"; color=:s) * visual(Stairs) *
        config(height=180, scales=log_x; kw...)
    keyed = (; hold=true, stops=[5, 8, 20, 60, 500], focus=8, note=:n)

    # Result has no value from 50 s on; the last row of Start holds.
    ended = map(vcat, jobs, (; t=50.0, share=missing, s="Result", n=""))

    t = DateTime(2026, 3, 1, 12)
    timed = data((; t=t .+ Hour.([0, 2, 6]), level=[1.0, 3, 2])) * mapping(:t => "Time", :level => "Level") * visual(Stairs) *
        config(height=120, link=(; group="times", key=:t), readout=(; hold=true, stops=[t + Hour(3), t + Hour(6)], focus=t + Hour(3)))

    # A line with values only at its own rows beside a held one.
    curved = data((; t=[2.0, 20], y=[10.0, 90])) * mapping(:t => "Seconds", :y => "Share (%)") * visual(Lines; label="Fit")
    # A band and its line, both held: the interval of the row in force.
    bounds = (; t=[1.0, 10], y=[20.0, 60], lo=[10.0, 50], hi=[40.0, 70], n=[1234, 56])
    band = data(bounds) * (mapping(:t => "Seconds", :lo => "Share (%)", :hi) * visual(Band; interpolate="step-after") +
        mapping(:t => "Seconds", :y => "Share (%)") * visual(Stairs))
    # Stops given as dates among times, and as times among dates.
    function zoned(t, stops, focus)
        day = Symbol("time.day")
        rows = NamedTuple{(day, :level)}((t, [1.0, 3, 2]))
        data(rows) * mapping(day => "Time", :level => "Level") * visual(Stairs) *
            config(height=120, readout=(; hold=true, stops, focus))
    end
    # An empirical distribution drawn from raw rows keeps their notes.
    sample = data((; v=[1.0, 2, 4, 9], n=["w", "x", "y", "z"])) * mapping(:v => "Value") * visual(ECDFPlot) *
        config(height=120, readout=(; hold=true, note=:n))
    # Panels on x scales of their own.
    cells = (; t=[1.0, 4, 10, 100, 400, 1000], y=1.0:6, g=repeat(["p", "q"], inner=3))
    facets = data(cells) * mapping(:t => "Seconds", :y => "Value"; col=:g) * visual(Stairs) *
        config(width=150, height=100, facet=(; linkxaxes=:none), readout=(; hold=true, stops=[2, 5, 200, 500]))
    twice = (; t=[1.0, 20], y=[7.0, 8])
    stack = vconcat(curve(jobs; readout=(; hold=true, note=:n, focus=20)),
        data(twice) * mapping(:t => "Seconds", :y => "Queue") * visual(Stairs) * config(height=80, readout=(; hold=true)))

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-step-readout-") do dir
            plots = [vdraw(curve(jobs; readout=keyed); id="st-keyed"), vdraw(curve(jobs); id="st-plain"),
                vdraw(curve(ended; readout=(; hold=true)); id="st-ended"), vdraw(curve(ended); id="st-gap"),
                vdraw(timed; id="st-timed"),
                vdraw((curve(jobs) + curved) * config(readout=(; hold=true, stops=[3, 3.01, 19])); id="st-mixed"),
                vdraw(band * config(height=120, readout=(; hold=true, note=:n)); id="st-band"),
                vdraw(zoned(t .+ Hour.([-24, 0, 24]), [Date(2026, 3, 1), Date(2026, 3, 2)], Date(2026, 3, 1)); id="st-times"),
                vdraw(zoned(Date(2026, 3, 1) .+ Day.([0, 2, 4]), [DateTime(2026, 3, 2, 12), DateTime(2026, 3, 3)], Date(2026, 3, 3)); id="st-dates"),
                vdraw(sample; id="st-ecdf"), vdraw(facets; id="st-facets"), vdraw(stack; id="st-stack")]
            head = join(html(n) for n in vega_head(; source=:inline))
            page = joinpath(dir, "page.html")
            write(page, "<!doctype html><meta charset='utf-8'>" * head * "<body style='margin:8px;width:700px'>" *
                join("<div>" * html(p) * "</div><div style='height:300px'></div>" for p in plots) * "</body>")
            node = something(Sys.which("node"))
            driver = joinpath(@__DIR__, "step_readout.mjs")
            output = chrome_output(`$node $driver $chrome $page $(joinpath(dir, "profile"))`, joinpath(dir, "chrome.log"))
            @test occursin("step readout checks passed", output)
            println(strip(output))
        end
    end
end
