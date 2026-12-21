using TestItemRunner

# The readout: a figure with a line or area layer on a continuous x shows, in
# the browser, a rule at the nearest x under the pointer and one box with every
# series' value there (`_readoutPlan` and friends in vendor/aov-runtime.js).
# `config(readout=…)` turns it off or on. With a link group keyed by the x
# field, the readout announces and shows x values instead of dimming lines.
# A link key of dates is compared as Julia writes it (`_aov.link.temporal`):
# before, a plot announced Vega's epoch milliseconds and no table row matched.
# A layer drawn with `visual(...; inspectable=false)` is left out of the
# readout: a `Band` from 0 to a line's value is a wash under the line, and the
# line reads as a line. Before 0.2.58 the wash was read as the line's interval,
# `0.41 (0.00–0.41)`, or as a series of its own (snag `draw-a-line-with-66afe965`).
# A `vconcat` stack whose panels are coloured by one field lists each panel's
# series under that panel's y title. Before 0.2.67 a name shared by panels was
# one row with the last panel's median and the widest panel's interval,
# `S1: −50 (60–240)` (snag `vconcat-readout-7dc3b818`, decision `0lhkthg`).
# Each layer keeps its own series: a constant colour (`color.datum`) names its
# layer, layers of one y title that plot different columns are a row each, an
# interval goes with the value layer drawn next after it, and a line with a
# point overlay (`visual(ScatterLines)`) is read. Before 0.2.86 one y title was
# one row, an interval from one layer beside another layer's value (snag
# `embedded-hand-wr-eae60371`).
@testitem "config(readout=…) and temporal link keys lower to _aov metadata" tags=[:interactivity] begin
    using AlgebraOfVega, Dates
    import AlgebraOfGraphics
    rows = (; x=[1.0, 2.0, 3.0], y=[1.0, 4.0, 9.0])
    lines = data(rows) * mapping(:x, :y) * visual(Lines)
    @test !haskey(get(to_vegalite(lines), "_aov", Dict()), "readout")      # the runtime decides
    @test to_vegalite(lines * config(readout=false))["_aov"]["readout"] === false
    @test to_vegalite(lines * config(readout=true))["_aov"]["readout"] === true
    @test !haskey(to_vegalite(lines * config(readout=false)), "readout")    # no Vega-Lite property
    @test_throws ArgumentError config(readout=:x)
    @test_throws ArgumentError config(readout="yes")

    t = DateTime(2026, 3, 15) .+ Hour.(0:2)
    timed = data((; t, v=[1.0, 2.0, 3.0], k=["a", "b", "c"])) * mapping(:t, :v) * visual(Lines)
    @test to_vegalite(timed * config(link=(; group="hours", key=:t)))["_aov"]["link"] ==
        Dict("group" => "hours", "key" => "t", "temporal" => "datetime")
    dated = data((; d=Date(2026, 3, 1) .+ Day.(0:2), v=[1.0, 2.0, 3.0])) * mapping(:d, :v) * visual(Scatter)
    @test to_vegalite(dated * config(link=(; group="days", key=:d)))["_aov"]["link"]["temporal"] == "date"
    # Other keys carry no `temporal`: the runtime compares their String().
    @test !haskey(to_vegalite(timed * config(link=(; group="items", key=:k)))["_aov"]["link"], "temporal")
end

@testitem "readout box, rule and link group in the browser" setup=[AoVChrome] tags=[:regression, :browser, :interactivity] begin
    using AlgebraOfVega, Dates, JSON
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)
    size = config(width=360, height=180)
    t = DateTime(2026, 3, 15) .+ Hour.(0:3)
    bands = (; t=vcat(t, t), scenario=repeat(["A", "B"], inner=4),
        q50=[10.0, 11, 12, 13, 20, 21, 22, 23])
    bands = (; bands..., q025=bands.q50 .- 2, q975=bands.q50 .+ 2, q25=bands.q50 .- 1, q75=bands.q50 .+ 1)
    observed = (; t, level=[15.5, 16.25, 17.0, 17.5])
    series(extra) = (data(bands) * mapping(:t => "Time", :q50 => "Level (cm)"; color=:scenario) *
            lineribbon(bands=[:q025 => :q975, :q25 => :q75]) +
        data(observed) * mapping(:t => "Time", :level => "Level (cm)") *
            (visual(Lines; color=:ink) + visual(Scatter; color=:ink))) * size * extra
    facet_rows = (; x=repeat([1.0, 2, 3, 4], 2), v=[1.0, 2, 3, 4, 10, 20, 30, 40], g=repeat(["p", "q"], inner=4))
    # A line with a light wash down to zero under it, as Makie draws
    # `band(x, 0, y)` plus `lines(x, y)`; 0.4096 at hour 11.
    hours = (; hour=collect(0.0:23), base=zeros(24), added=[h < 6 ? 0.0 : 40.0 * 0.4^(h - 6) for h in 0:23],
        mm=[6 <= h <= 7 ? 1.5 : 0.0 for h in 0:23])
    wash(title; passive=true) = mapping(:hour => "Hour", :base => title, :added => title) *
        visual(Band; color="#CC79A7", alpha=0.35, inspectable=!passive)
    washed = data(hours) * (wash("Added dose rate") +
        mapping(:hour => "Hour", :added => "Added dose rate") * visual(Lines; color="#CC79A7"))
    banded = data(hours) * (wash("Added dose rate"; passive=false) +
        mapping(:hour => "Hour", :added => "Added dose rate") * visual(Lines; color="#CC79A7"))
    labelled = data(hours) * (wash("nSv/h") +
        mapping(:hour => "Hour", :added => "nSv/h") * visual(Lines; color="#CC79A7", label="Added dose rate"))
    rain = data(hours) * mapping(:hour => "Hour", :mm => "Rain (mm/h)") * visual(BarPlot) *
        config(height=60, readout=true)
    # Three quantities coloured by one scenario field, as Bruno web-sim's time
    # course stacks its outputs, over an uncoloured panel whose rows carry a
    # `scenario` column too (the stack's first colour field must not name it).
    days = collect(0.0:4)
    column(s1, s2, i) = repeat(Float64[s1[i], s2[i]], inner=5)
    quantity(title, s1, s2) = data((; day=repeat(days, 2), scenario=repeat(["S1", "S2"], inner=5),
            q50=column(s1, s2, 1), q025=column(s1, s2, 2), q975=column(s1, s2, 3),
            q25=column(s1, s2, 4), q75=column(s1, s2, 5))) *
        mapping(:day => "Day", :q50 => title; color=:scenario) *
        lineribbon(bands=[:q025 => :q975, :q25 => :q75]) * config(width=360, height=80)
    scenarios = vconcat(
        quantity("Plasma (ng/mL)", (120, 60, 240, 90, 160), (1200, 900, 1500, 1000, 1400)),
        quantity("PBMC (%)", (-49.8, -53.5, -46.5, -51, -48), (-40, -44, -36, -42, -38)),
        quantity("CSF (%)", (-50.2, -53.3, -45.1, -52, -48), (-30, -35, -25, -32, -28)),
        data((; day=days, dose=fill(100.0, 5), scenario=fill("S1", 5))) *
            mapping(:day => "Day", :dose => "Dose (mg)") * visual(Lines) * config(width=360, height=60))

    vl(pairs...) = Dict{String,Any}(pairs...)
    vq(field, title=nothing) = vl("field" => field, "type" => "quantitative", "title" => title)
    # A tiny density beside an ordinary one with an unbroken series name.
    # The drawing fits the page and can also scroll in a narrower frame.
    densities = [vl("x" => x, "density" => y, "series" => name)
        for (name, ys) in [("Joint", [0.0, 5.522e-161, 1.0, 5.177e-230, 0.0]),
                           (repeat("Reference", 7), fill(0.8954, 5))] for (x, y) in zip(0:4, ys)]
    density = vl("width" => 480, "height" => 180, "mark" => "area",
        "data" => vl("values" => densities), "encoding" => vl("x" => vq("x", "Dose"),
            "y" => merge(vq("density"), vl("stack" => nothing)),
            "color" => vl("field" => "series", "type" => "nominal", "legend" => nothing)))
    # A and Fit repeat at x=2. Fit shares the line's name and y field,
    # but a single observation must not inherit the line's interval.
    # The next x on the line lies inside a point's radius.
    fit_rows = [vl("x" => x, "value" => 18, "lo" => 16, "hi" => 20) for x in [1.0, 2, 2.01, 3]]
    dots = [vl("x" => 2, "value" => v, "series" => s)
        for (s, v) in [("A", 4), ("A", 7), ("Fit", 10), ("Fit", 12), ("C", 14)]]
    append!(dots, [vl("x" => 2.5, "value" => v, "series" => "D") for v in (6, 9)])
    cloud(link) = vl("width" => 360, "height" => 180, "_aov" => link,
        "encoding" => vl("x" => vq("x", "Time")), "layer" => [
            vl("data" => vl("values" => fit_rows), "mark" => "area",
                "encoding" => vl("y" => vq("lo", "Fit"), "y2" => vl("field" => "hi"))),
            vl("data" => vl("values" => fit_rows), "mark" => "line", "encoding" => vl("y" => vq("value", "Fit"))),
            vl("data" => vl("values" => dots), "mark" => vl("type" => "point", "filled" => true, "size" => 144),
                "encoding" => vl("y" => vq("value"), "color" => vl("field" => "series", "type" => "nominal"),
                    "tooltip" => [vl("field" => "series"), vq("value")])),
            vl("data" => vl("values" => [vl("x" => 2, "hidden" => 2)]),
                "mark" => vl("type" => "point", "style" => "aov-passive"), "encoding" => vl("y" => vq("hidden")))])

    # Hand-written Vega-Lite through `to_node(dict)`, as Portfolio's article
    # embeds its charts: a rule from lo to hi under the binned mean's point,
    # both one legend entry by `color.datum`, and a step line of the fitted
    # value, all three under one y title. Before 0.2.86 the three read as one
    # series: the line's value with the rule's interval, the mean dropped
    # (`19.9 (17.3–23.4)`; snag `embedded-hand-wr-eae60371`).
    probe = [vl("x" => x, "m" => m, "lo" => lo, "hi" => hi, "fit" => f, "n" => 200) for (x, m, lo, hi, f) in
        zip([1.0, 2, 3, 4], [20.361, 6.52, 1.847, 0.304], [17.307, 5.698, 1.498, 0.144],
            [23.414, 7.342, 2.196, 0.465], [19.852, 8.668, 8.265, 8.265])]
    probe_tip = [vl("field" => f, "title" => t) for (f, t) in ["x" => "Start", "m" => "Mean change (nats)",
        "lo" => "Lower bound", "hi" => "Upper bound", "fit" => "Fitted change (nats)", "n" => "Proposals in the bin"]]
    probe_unit(mark, enc, name) = vl("data" => vl("values" => probe), "mark" => mark,
        "encoding" => merge(vl("x" => vq("x", "Start"), "tooltip" => probe_tip), enc,
            isnothing(name) ? vl() : vl("color" => vl("datum" => name, "type" => "nominal", "title" => nothing))))
    change = "Log-density change (nats)"
    probe_spec(mean, fit) = vl("width" => 360, "height" => 180, "layer" => [
        probe_unit(vl("type" => "rule"), vl("y" => vq("lo", change), "y2" => vl("field" => "hi")), mean),
        probe_unit(vl("type" => "point", "filled" => true), vl("y" => vq("m", change)), mean),
        probe_unit(vl("type" => "line", "interpolate" => "step-after"), vl("y" => vq("fit", change)), fit)])
    # A line with a point overlay over its 5–95% area, the y title only on
    # the axis. Before 0.2.86 Vega-Lite's name for the overlaid line was not
    # read, so only the area showed, as `5% quantile (nats): −1,209 – 698`.
    path_rows = [vl("x" => x, "med" => m, "lo" => lo, "hi" => hi) for (x, m, lo, hi) in
        zip([1.0, 2, 3], [-35080.0, -19886.8, 241.1], [-200000.0, -200000.0, -1208.7], [-8417.0, -3461.5, 698.3])]
    path_y(field) = vl("field" => field, "type" => "quantitative", "axis" => vl("title" => "Log density (nats)"))
    path_tip = [vl("field" => f, "title" => t) for (f, t) in
        ["med" => "Median (nats)", "lo" => "5% quantile (nats)", "hi" => "95% quantile (nats)"]]
    path_spec = vl("width" => 360, "height" => 180, "layer" => [
        vl("data" => vl("values" => path_rows), "mark" => vl("type" => "area", "opacity" => 0.22),
            "encoding" => vl("x" => vq("x", "Iteration"), "y" => path_y("lo"), "y2" => vl("field" => "hi"), "tooltip" => path_tip)),
        vl("data" => vl("values" => path_rows), "mark" => vl("type" => "line", "point" => vl("filled" => true)),
            "encoding" => vl("x" => vq("x", "Iteration"), "y" => path_y("med"), "tooltip" => path_tip))])
    # The probe's shapes from the algebra, unlabelled under one label.
    shared = data((; x=[1.0, 2, 3, 4], m=[20.361, 6.52, 1.847, 0.304], lo=[17.307, 5.698, 1.498, 0.144],
            hi=[23.414, 7.342, 2.196, 0.465], fit=[19.852, 8.668, 8.265, 8.265])) *
        (mapping(:x => "Start", :lo => "Change", :hi) * visual(Band) +
         mapping(:x => "Start", :m => "Change") * visual(Scatter) +
         mapping(:x => "Start", :fit => "Change") * visual(Stairs))

    # Overnight stays per month in German, as UebernachtungsPrognose draws
    # them: an interval 586,019 wide reads at its ten thousands and the
    # observed count is grouped. Before 0.2.122 a width from 100 up kept every
    # digit, `2.237.982 (1.961.148–2.547.167)`, and a lone value had no
    # grouping, `1437000` (snag `interval-tooltip-12d2eef3`).
    months = Date(2027, 7, 1) .+ Month.(0:2)
    stays = data((; datum=months, reihe=fill("Prognose", 3), q50=[2.1e6, 2237982.0, 2.0e6],
            q025=[1.9e6, 1961148.0, 1.8e6], q975=[2.4e6, 2547167.0, 2.3e6])) *
        mapping(:datum => "Monat", :q50 => "Übernachtungen"; color=:reihe) *
        lineribbon(bands=[:q025 => :q975], probs=[0.95], point=:median) +
        data((; datum=months, n=fill(1437000.0, 3))) * mapping(:datum => "Monat", :n => "Übernachtungen") *
        visual(Lines; color=:ink, label="amtliche Statistik")

    # Layered histograms + continuous curves (snag `layer-an-ordinar-385449e0`):
    # binned count histograms participate in the shared readout across each bin's
    # x-span and inherit the histogram's x-axis title when the curve leaves x
    # unlabelled. Synthetic data only.
    hsize = config(width=320, height=130)
    hdraws = (; d=[0.2, 0.4, 1.1, 1.3, 1.6, 1.8, 3.5])
    hgrid = collect(0.0:0.25:4.0)
    hcurve = (; d=hgrid, n=[1.0 + 0.5 * x for x in hgrid])
    hist_line = (data(hdraws) * mapping(:d => "Value (min)") * histogram(bins=0:1:4) +
        data(hcurve) * mapping(:d, :n => "Draws per bin") * visual(Lines; color=:ink, label="Reference")) *
        config(axis=(; ylabel="Draws per bin")) * hsize
    hstack_draws = (; d=[0.2, 0.6, 0.4, 1.2, 1.3, 1.6, 1.8], g=["A", "A", "B", "A", "B", "B", "B"])
    hstack_curve = (; d=[0.0, 0.5, 1.0, 1.5, 2.0, 2.5, 3.0], n=[2.0, 3.5, 4.0, 4.5, 3.0, 1.5, 1.0])
    hist_stack = (data(hstack_curve) * mapping(:d, :n) * visual(Lines; color=:ink, label="Expected") +
        data(hstack_draws) * mapping(:d => "Score"; color=:g) * histogram(bins=0:1:3)) * hsize
    hfacet_draws = (; d=[0.2, 0.4, 1.5, 0.3, 1.1, 1.3, 1.7], p=["P", "P", "P", "Q", "Q", "Q", "Q"])
    hfacet_curve = (; d=[0.5, 1.5, 2.5, 0.5, 1.5, 2.5], n=[1.0, 2.5, 2.0, 1.5, 4.25, 0.5], p=["P", "P", "P", "Q", "Q", "Q"])
    hist_facet = (data(hfacet_draws) * mapping(:d => "Delay"; col=:p) * histogram(bins=0:1:3) +
        data(hfacet_curve) * mapping(:d, :n; col=:p) * visual(Lines; color=:ink, label="Model")) *
        config(width=180, height=120)
    hist_passive = (data(hdraws) * mapping(:d => "Passive X") * histogram(bins=0:1:4) * visual(; inspectable=false) +
        data(hcurve) * mapping(:d, :n) * visual(Lines; color=:ink, label="Reference")) * hsize
    hist_only = data(hdraws) * mapping(:d => "Value (min)") * histogram(bins=0:1:4) *
        config(axis=(; ylabel="Draws per bin"), readout=true) * hsize
    hist_default = data(hdraws) * mapping(:d => "Value (min)") * histogram(bins=0:1:4) * hsize
    hist_sparse = (data((; d=[0.1, 0.2, 0.3, 0.4, 0.5, 1.2, 1.8])) * mapping(:d => "Value (min)") * histogram(bins=0:1:4) +
        data((; d=[0.0, 4.0], n=[2.0, 2.0])) * mapping(:d, :n) * visual(Lines; color=:ink, label="Ref")) *
        config(axis=(; ylabel="Draws per bin")) * hsize
    hist_same_color = (data(hstack_draws) * mapping(:d => "Score"; color=:g) * histogram(bins=0:1:3) +
        data((; d=[0.5, 1.5, 0.5, 1.5], n=[2.5, 1.5, 1.25, 3.25], g=["A", "A", "B", "B"])) *
        mapping(:d, :n => "Fit"; color=:g) * visual(Lines)) * hsize

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-readout-") do dir
            page = [
                to_node(cloud(vl("link" => vl("group" => "runs", "key" => "series"))); id="ro-cloud"),
                to_node(cloud(vl()); id="ro-independent"),
                to_node(cloud(vl("link" => vl("group" => "times", "key" => "x"))); id="ro-time"),
                vdraw(series(config(link=(; group="hours", key=:t))); id="ro-series"),
                vdraw(data(facet_rows) * mapping(:x, :v; col=:g) * visual(Lines) * size; id="ro-facet"),
                vdraw(series(config(readout=false)); id="ro-off"),
                vdraw(data((; t, mm=[0.0, 0.5, 1.5, 0.25])) * mapping(:t => "Time", :mm => "Rain (mm/h)") *
                    visual(BarPlot) * size * config(readout=true); id="ro-bars"),
                vdraw(data((; d=Date(2026, 3, 1) .+ Day.(0:2), v=[1.0, 2.0, 3.0])) * mapping(:d, :v) *
                    visual(Scatter) * size * config(link=(; group="days", key=:d)); id="ro-dates"),
                vdraw(washed * size; id="ro-wash"),
                vdraw(labelled * size; id="ro-wash-label"),
                vdraw(banded * size; id="ro-band"),
                vdraw(vconcat(rain, washed * config(height=120)); id="ro-wash-stack"),
                vdraw(scenarios; id="ro-stack-scenarios"),
                vdraw(data(hours) * mapping(:hour, :added) * visual(Lines; inspectable=false) * size;
                    id="ro-passive"),
                to_node(probe_spec("Binned mean (± 2 SE)", "Fit"); id="ro-datum"),
                to_node(probe_spec(nothing, nothing); id="ro-nodatum"),
                to_node(path_spec; id="ro-overlay"),
                vdraw(data(hours) * mapping(:hour => "Hour", :added => "Added dose rate") * visual(ScatterLines) * size;
                    id="ro-scatterlines"),
                vdraw(shared * size; id="ro-shared"),
                vdraw(data(hours) * mapping(:hour => "Hour", :added => "Added dose rate"; color=direct("Model")) *
                    visual(Lines) * size; id="ro-direct"),
                vdraw(stays * size * locale_config(:de); id="ro-counts"),
                to_node(density; id="ro-density"),
                vdraw(hist_line; id="ro-hist-line"),
                vdraw(hist_stack; id="ro-hist-stack"),
                vdraw(hist_facet; id="ro-hist-facet"),
                vdraw(hist_passive; id="ro-hist-passive"),
                vdraw(hist_only; id="ro-hist-only"),
                vdraw(hist_default; id="ro-hist-default"),
                vdraw(hist_sparse; id="ro-hist-sparse"),
                vdraw(hist_same_color; id="ro-hist-same-color")]
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "readout.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body style='width:800px'>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1800
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-readout-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 30
                @test isempty(report["failures"])
                @info "readout browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
