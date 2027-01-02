using TestItemRunner

# `plot_summary_table` returns a figure's automatic summary as tables, from the
# lowered Vega-Lite alone. Item "… matches the browser" is the LOCKSTEP guard: the
# Julia computation and the runtime's "Show summary" pane must read the same.
@testsnippet AoVSummaryTableFixtures begin
    using AlgebraOfVega, JSON, Dates
    import AlgebraOfGraphics

    # JSON and back: what a consumer holds when it read the spec from a payload.
    roundtrip(vl) = JSON.parse(AlgebraOfVega._vl_json(vl))

    # Long-format draws: two parameters, 25 draws each. `a` runs 10..34 and `b` runs
    # 100..340, so no quantile below sits on a rounding tie: Julia versions differ
    # in a quantile's last bit, which would decide a tie.
    draws = (; value=vcat(collect(10.0:34.0), collect(100.0:10.0:340.0)),
        parameter=vcat(fill("a", 25), fill("b", 25)),
        chain=repeat(["c1", "c2", "c3"], 17)[1:50])
    # Per-x draws of a line, x out of order, 11 draws per (x, group), away from ties too.
    function predictions()
        x, y, draw, group = Float64[], Float64[], Int[], String[]
        for g in ("g2", "g1"), xv in (40.0, 10.0, 25.0, 1234.0), d in 1:11
            push!(x, xv); push!(y, xv + (d - 6) * 1.2 + (g == "g2" ? 100 : 0)); push!(draw, d); push!(group, g)
        end
        (; x, y, draw, group)
    end
    summary = (; m=[2.0, 5.0, 8.0], lo50=[1.5, 4.5, 7.5], hi50=[2.5, 5.5, 8.5], lo95=[1.0, 4.0, 7.0],
        hi95=[3.0, 6.0, 9.0], g=["c", "a", "b"], dose=[20, 5, 10])
    ribbon_rows = (; x=[3.0, 1.0, 2.0], m=[3.0, 1.0, 2.0], lo=[2.5, 0.5, 1.5], hi=[3.5, 1.5, 2.5])
    obs = (; x=[1.0, 2.0, 3.0], y=[1.1, 1.9, 3.2])

    interval(a) = data(draws) * mapping(:value; y=:parameter) * a
    cols(t) = String.(collect(keys(t.table)))

    # Distinct identifiers must survive the estimate's display precision,
    # including neighbouring floats and large integers that Float64 cannot hold.
    fractional_keys = [-1234.125, 0.3, nextfloat(0.3), 1234.125]
    years = collect(2015:2023)
    function keyed_figures(key)
        n = length(key)
        raw = data((; key=repeat(reverse(key); inner=11), value=repeat(collect(10.0:20.0), n))) *
            mapping(:value; y=:key) * pointinterval()
        bands = data((; key=reverse(key), m=fill(1.2345, n), lo=fill(0.9876, n), hi=fill(1.9876, n))) *
            mapping(:m; y=:key) * pointinterval(bands=[:lo => :hi])
        (; raw, bands)
    end

    # A `bands=` ribbon beside lines of the same column, which hold no interval.
    function banded_figure(facet; names=(nothing, nothing))
        table(rows, name) = isnothing(name) ? data(rows) : data(rows; name)
        bands = (; x=[1.0, 2.0], q50=[175.0, 140.0], lo=[100.0, 80.0], hi=[260.0, 210.0], g=["a", "a"])
        lines = (; x=[1.0, 2.0, 1.0, 2.0], q50=[174.6, 141.2, 150.1, 120.2], line=["l1", "l1", "l2", "l2"], g=fill("a", 4))
        table(bands, names[1]) * mapping(:x, :q50) * facet * lineribbon(bands=[:lo => :hi], probs=[0.95]) +
            table(lines, names[2]) * mapping(:x, :q50; group=:line) * facet * visual(Lines)
    end

    # The figures both items walk: every form the summary covers, and the
    # figure shapes that move its rows (several sources, facets, pads).
    function summary_figures()
        preds = predictions()
        figures = Pair{String,Any}[
            "pointinterval" => interval(pointinterval()),
            "gradient" => interval(gradient_interval()),
            "dotinterval" => interval(dotinterval()),
            "coloured" => data(draws) * mapping(:value; y=:parameter, color=:chain) * pointinterval(),
            "two-probs" => interval(pointinterval(probs=[0.5, 0.8])),
            "lineribbon" => data(preds) * mapping(:x, :y; group=:draw, color=:group) * lineribbon(),
            "ribbon" => data(preds) * mapping(:x, :y; group=:draw, color=:group) * ribbon(),
            "interval-bands" => data(summary) * mapping(:m; y=:g) * pointinterval(bands=[:lo95 => :hi95, :lo50 => :hi50]),
            # A `bands=` figure that states its widths and point, and a raw one of means.
            "interval-bands-stated" => data(summary) * mapping(:m; y=:g) *
                pointinterval(bands=[:lo95 => :hi95, :lo50 => :hi50], probs=[0.95, 0.5], point=:mean),
            "pointinterval-mean" => interval(pointinterval(point=:mean)),
            "lineribbon-bands" => data(ribbon_rows) * mapping(:x, :m) * lineribbon(bands=[:lo => :hi]),
            "ribbon-bands" => data(ribbon_rows) * mapping(:x, :m) * ribbon(bands=[:lo => :hi]),
            # A layer without a summary first: its rows are source_0.
            "obs-then-ribbon" => data(obs) * mapping(:x, :y) * visual(Scatter) +
                data(preds) * mapping(:x, :y; group=:draw) * lineribbon(),
            "ribbon-then-obs" => data(preds) * mapping(:x, :y; group=:draw) * lineribbon() +
                data(obs) * mapping(:x, :y) * visual(Scatter),
            "faceted" => data(draws) * mapping(:value; y=:parameter, col=:chain) * pointinterval(),
            # A sparse row × column grid with per-column Y: `__aov_pad` rows hold its cells.
            # Lines that share the ribbon's estimate column and have no interval:
            # in one merged dataset, and in a named one of their own.
            "bands-and-lines" => banded_figure(mapping(col=:g)),
            "named-bands-and-lines" => banded_figure(mapping(); names=("bands", "spread")),
            "sparse" => data((; x=[1.0, 1.0, 2.0, 2.0, 1.0, 1.0, 2.0, 2.0, 1.0, 1.0, 2.0, 2.0],
                    y=[1.0, 3.0, 2.0, 4.0, 5.0, 7.0, 6.0, 8.0, 9.0, 11.0, 10.0, 12.0], draw=repeat(1:2, 6),
                    r=repeat(["r1", "r2", "r1"], inner=4), c=repeat(["c1", "c1", "c2"], inner=4))) *
                mapping(:x, :y; group=:draw, row=:r, col=:c) * lineribbon() *
                config(scales=scales(Y=(; scale=Dict("c1" => log10)))),
            # A faceted figure merges its layers' rows into one `__src` dataset.
            "merged" => data(draws) * mapping(:value; y=:parameter, col=:chain) * pointinterval() +
                data((; v=[20.0])) * mapping(:v) * visual(VLines),
            # One view per column, each with its own Y scale.
            "per-column-y" => data(preds) * mapping(:x, :y; group=:draw, col=:group) * lineribbon() *
                config(scales=scales(Y=(; scale=Dict("g1" => log10)))),
            # A ribbon that starts in its interval drawing.
            "ribbon-as-intervals" => data(preds) * mapping(:x, :y; group=:draw, color=:group) * lineribbon(intervals=true),
            # A date is a string on the wire.
            "temporal" => data((; t=repeat([DateTime(2026, 3, 1), DateTime(2026, 1, 1)]; inner=11), v=collect(1.0:22.0),
                    draw=repeat(1:11, 2))) * mapping(:t, :v; group=:draw) * lineribbon(),
        ]
        for (name, keys) in (("integer-years", years), ("float-years", Float64.(years)),
                             ("fractional-keys", fractional_keys))
            for (kind, fig) in pairs(keyed_figures(keys))
                push!(figures, "$name-$kind" => fig)
            end
        end
        push!(figures, "nullable-bool-keys" => data((; g=[true, missing, false],
            m=[1.0, 2.0, 3.0], lo=[0.0, 1.0, 2.0], hi=[2.0, 3.0, 4.0])) *
            mapping(:m; y=:g) * pointinterval(bands=[:lo => :hi]))
        figures
    end

    # Figures with labels of their own, a locale, and columns they do not draw.
    function labelled_figures()
        effects = (; art=fill("baujahr", 3), wert=[1918.0, 1943.4406779661017, 1997.0], mean=[-0.048, -0.0795, 0.33],
            q025=[-0.086, -0.12, 0.25], q50=[-0.048, -0.0785, 0.33], q975=[-0.008, -0.038, 0.40])
        rents = (; m=[2_240_000.0, 812_000.0], lo=[1_960_000.0, 640_000.0], hi=[2_550_000.0, 990_000.0], g=["a", "b"])
        repeated = (; m=[1.0, 2.0, 3.0], lo=[0.5, 1.5, 2.5], hi=[1.5, 2.5, 3.5], g=["a", "a", "b"],
            study=["s1", "s2", "s1"], note=["x", "x", "x"])
        bands = pointinterval(bands=[:lo => :hi])
        Pair{String,Any}[
            "german-labelled" => data(effects) * mapping(:wert => "Baujahr", :q50 => "Effekt auf die Miete (log)") *
                lineribbon(bands=[:q025 => :q975]) * locale_config(:de),
            "german-millions" => data(rents) * mapping(:m; y=:g) * bands * locale_config(:de),
            "same-label" => data(rents) * mapping(:m => "Wert"; y=:g => "Wert") * bands,
            "undrawn-tells-apart" => data(repeated) * mapping(:m; y=:g) * bands,
            "tooltip-column" => data(summary) * mapping(:m; y=:g) * pointinterval(bands=[:lo95 => :hi95]) *
                config(encoding=(; tooltip=[(; field="dose", title="Dose (mg)"), (; field="m", title="Median")])),
            "raw-labelled" => data(draws) * mapping(:value => "Effect"; y=:parameter => "Parameter", col=:chain => "Chain") *
                pointinterval(),
            "counts" => ppc_histogram([0.1, 0.2, 1.4], [fill(0.5, k ÷ 8) for k in 0:40]; bins=0:1:2),
        ]
    end

    # Two plots in one figure: the ribbon's `x` has a label in the other plot only,
    # which is the ribbon's too where the two share their x axis.
    function stacked_figures()
        line = data(predictions()) * mapping(:x, :y; group=:draw, color=:group) * lineribbon()
        seen = data(obs) * mapping(:x => "Dose (mg)", :y => "Seen") * visual(Scatter)
        Pair{String,Any}[
            "stack-shared-x" => vconcat(line, seen),
            "stack-own-x" => vconcat(line, seen; linkxaxes=:none),
            "stack-own-x-second" => vconcat(seen, line; linkxaxes=:none),
        ]
    end

    # Figures that state the order of a key's values, each way Vega-Lite takes one,
    # with the order of the first key column's values in the chart. `axis` is the
    # scale that draws them, for the browser to compare.
    function ordered_figures()
        klassen = ["bis 1909", "1910–1934", "1935–1959"]
        mieten = (; klasse=klassen, wert=[5.7, 5.9, 6.2], von=[5.0, 5.5, 5.7], bis=[6.6, 6.4, 6.8])
        by_g(g, a=pointinterval(bands=[:lo95 => :hi95])) = data(summary) * mapping(:m; y=g) * a
        y(sort) = config(encoding=(; y=(; sort)))
        case(name, spec, first_key, axis=:y) = (; name, spec, first_key, axis)
        [
            # Snag `summary-table-ro-df8a67ad`: "1910–1934" came first.
            case("order-config-list", data(mieten) * mapping(:klasse => "Baujahr", :wert => "Nettokaltmiete (€/m²)") *
                pointinterval(bands=[:von => :bis], orientation=:vertical) *
                config(encoding=Dict("x" => Dict("sort" => klassen))) * locale_config(:de), klassen, :x),
            case("order-sorter", data(draws) * mapping(:value; y=:parameter => sorter("b", "a")) * pointinterval(), ["b", "a"]),
            # `chain`, the colour, is the first key column.
            case("order-two-keys", data(draws) * mapping(:value; y=:parameter => sorter("b", "a"),
                color=:chain => sorter("c3", "c1", "c2")) * pointinterval(), repeat(["c3", "c1", "c2"]; inner=2), nothing),
            case("order-facet", data(draws) * mapping(:value; y=:parameter, col=:chain => sorter("c3", "c2", "c1")) *
                pointinterval(), repeat(["c3", "c2", "c1"]; inner=2), nothing),
            case("order-categories", by_g(:g) * config(scales=scales(Y=(; categories=["b", "unused", "c", "a"]))), ["b", "c", "a"]),
            case("order-colour-categories", data(draws) * mapping(:value; y=:parameter, color=:parameter) * pointinterval() *
                config(scales=scales(Color=(; categories=["b", "a"]))), ["b", "a"], :color),
            case("order-presorted", by_g(:g => presorted), ["c", "a", "b"]),
            case("order-descending", by_g(:g) * y("descending"), ["c", "b", "a"]),
            case("order-measure", by_g(:g) * y((; field=:m, order=:descending)), ["b", "a", "c"]),
            case("order-measure-mean", by_g(:g) * y((; field="dose", op="mean")), ["a", "b", "c"]),
            # Values a list leaves out follow in the rows' order.
            case("order-part-listed", by_g(:g) * y(["b"]), ["b", "c", "a"]),
            case("order-numbers", by_g(:dose => sorter(10, 20, 5)), [10, 20, 5]),
            # A y scale per panel draws the facet as a sequence of views.
            (case("order-$ch-scales", data(predictions()) * mapping(:x, :y; group=:draw, ch => :group => sorter("g2", "g1")) *
                lineribbon() * config(scales=scales(Y=(; scale=Dict("g1" => log10)))), repeat(["g2", "g1"]; inner=4), nothing)
             for ch in (:col, :row, :layout))...,
        ]
    end
end

@testitem "plot_summary_table returns the summary's rows and labels" setup=[AoVSummaryTableFixtures] tags=[:summary, :tidybayes] begin
    # A raw-draws interval: one row per group, in reading order, with the value
    # column named after the mapped column.
    tables = plot_summary_table(to_vegalite(interval(pointinterval())))
    @test length(tables) == 1
    t = only(tables)
    @test isnothing(t.label)
    @test t.caption == "Median (95% credible interval)"
    @test cols(t) == ["parameter", "value"]
    @test t.table.parameter == ["a", "b"]
    @test t.table.value == ["22 (11–33)", "220 (110–330)"]

    # A figure's forms: the spec itself, its lowered dict and that dict after JSON.
    spec = interval(gradient_interval())
    @test plot_summary_table(spec) == plot_summary_table(to_vegalite(spec)) ==
          plot_summary_table(roundtrip(to_vegalite(spec)))
    # What a route's Markdown payload carries: the spec's Vega-Lite JSON show.
    payload = sprint(show, MIME"application/vnd.vegalite.v5+json"(), spec * config(width=300))
    @test only(plot_summary_table(JSON.parse(payload))).table.parameter == ["a", "b"]
    @test only(plot_summary_table(spec)).table.value == ["22 (11–33)", "220 (110–330)"]
    @test only(plot_summary_table(interval(dotinterval()))).table.parameter == ["a", "b"]
    @test only(plot_summary_table(interval(pointinterval()) * config(width=300))).table.parameter == ["a", "b"]

    # A raw-draws ribbon: sorted along its key columns, categorical first, in
    # number order rather than the summary's hash order. Keys stay exact.
    preds = predictions()
    t = only(plot_summary_table(data(preds) * mapping(:x, :y; group=:draw, color=:group) * lineribbon()))
    @test cols(t) == ["group", "x", "y"]
    @test t.table.group == repeat(["g1", "g2"]; inner=4)
    @test t.table.x == repeat([10.0, 25.0, 40.0, 1234.0], 2)
    @test t.table.y[1] == "10 (4–16)"
    @test only(plot_summary_table(data(preds) * mapping(:x, :y; group=:draw, color=:group) * ribbon())).table.y[1] == "10 (4–16)"

    # `bands=`: the point and band columns are the table's own, named by the spec.
    bands = data(summary) * mapping(:m; y=:g) * pointinterval(bands=[:lo95 => :hi95, :lo50 => :hi50])
    for vl in (to_vegalite(bands), roundtrip(to_vegalite(bands)))
        local t = only(plot_summary_table(vl))
        @test t.caption == "Median (lo95–hi95 credible interval)"
        # `dose`, which the figure does not draw, is left out: `g` tells the rows apart.
        @test cols(t) == ["g", "m"]
        @test t.table.g == ["a", "b", "c"]
        @test t.table.m == ["5.0 (4.0–6.0)", "8.0 (7.0–9.0)", "2.0 (1.0–3.0)"]
        @test only(plot_summary_table(vl; ci=:inner)).table.m[1] == "5.0 (4.5–5.5)"
        @test only(plot_summary_table(vl; ci=:inner)).caption == "Median (lo50–hi50 credible interval)"
    end

    # What a `bands=` figure states, `probs=` and `point=`, names the caption's
    # width and point through `texts.interval`, as for raw draws; no number
    # changes. Unstated, the width is the bound columns and the point the median
    # (snag `captioned-preagg-d2b65ca0`: an `interval` override and the German set
    # never reached a `bands=` caption, and a mean read "Median").
    stated = data(summary) * mapping(:m; y=:g) *
        pointinterval(bands=[:lo95 => :hi95, :lo50 => :hi50], probs=[0.95, 0.5], point=:mean)
    for vl in (to_vegalite(stated), roundtrip(to_vegalite(stated)))
        local t = only(plot_summary_table(vl))
        @test t.caption == "Mean (95% credible interval)"
        @test t.table.m == ["5.0 (4.0–6.0)", "8.0 (7.0–9.0)", "2.0 (1.0–3.0)"]
        @test only(plot_summary_table(vl; ci=0.5)).caption == "Mean (50% credible interval)"
        @test only(plot_summary_table(vl; ci=0.5)).table.m[1] == "5.0 (4.5–5.5)"
        @test only(plot_summary_table(vl; texts=plot_texts(:de))).caption == "Mittelwert (95%-Kredibilitätsintervall)"
        @test only(plot_summary_table(vl; texts=plot_texts(:en; interval="Simulation mean [{width} interval]"))).caption ==
            "Simulation mean [95% interval]"
    end
    @test only(plot_summary_table(bands; texts=plot_texts(:de; interval="Simulationsmittelwert [{width}-Intervall]"))).caption ==
        "Simulationsmittelwert [lo95–hi95-Intervall]"
    @test only(plot_summary_table(data(ribbon_rows) * mapping(:x, :m) *
        lineribbon(bands=[:lo => :hi], probs=[0.9], point=:mean))).caption == "Mean (90% credible interval)"
    @test only(plot_summary_table(data(ribbon_rows) * mapping(:x, :m) * ribbon(bands=[:lo => :hi]))).caption ==
        "Median (lo–hi credible interval)"
    # Widths alone: the median, as in the tooltip, but a column called `mean` is a mean.
    for (column, english, german) in ((:m, "Median", "Median"), (:mean, "Mean", "Mittelwert"))
        local rows = NamedTuple{(:x, column, :lo, :hi)}((ribbon_rows.x, ribbon_rows.m, ribbon_rows.lo, ribbon_rows.hi))
        local vl = to_vegalite(data(rows) * mapping(:x, column) * lineribbon(bands=[:lo => :hi], probs=[0.9]))
        @test only(plot_summary_table(vl)).caption == "$english (90% credible interval)"
        @test only(plot_summary_table(vl; texts=plot_texts(:de))).caption == "$german (90%-Kredibilitätsintervall)"
        @test only(plot_summary_table(data(rows) * mapping(:x, column) * lineribbon(bands=[:lo => :hi]))).caption ==
            "$english (lo–hi credible interval)"
    end
    # Lines beside the ribbon hold no interval, and nothing says they are medians:
    # their table has no caption (snag `summary-caption-400acd7d`).
    for input in (to_vegalite(banded_figure(mapping(col=:g))), roundtrip(to_vegalite(banded_figure(mapping(col=:g)))))
        local ribbon, lines = plot_summary_table(input)
        @test ribbon.caption == "Median (95% credible interval)"
        @test ribbon.table.q50 == ["180 (100–260)", "140 (80–210)"]
        @test lines.caption == ""
        @test lines.table.q50 == ["175", "141", "150", "120"]
    end
    # A raw-draws summary of means says so.
    @test only(plot_summary_table(interval(pointinterval(point=:mean)))).caption == "Mean (95% credible interval)"
    @test only(plot_summary_table(interval(dotinterval(point=:mean)); texts=plot_texts(:de))).caption ==
        "Mittelwert (95%-Kredibilitätsintervall)"
    # A statement that cannot hold is refused.
    @test_throws ArgumentError pointinterval(bands=[:lo95 => :hi95, :lo50 => :hi50], probs=[0.95])
    @test_throws ArgumentError pointinterval(bands=[:lo95 => :hi95, :lo50 => :hi50], probs=[0.5, 0.95])
    @test_throws ArgumentError pointinterval(bands=[:lo => :hi], probs=[95])
    @test_throws ArgumentError pointinterval(bands=[:lo => :hi], point=:mode)
    @test_throws ArgumentError pointinterval(point=:mode)
    @test_throws ArgumentError gradient_interval(point=:mode)
    @test_throws ArgumentError lineribbon(point=:mean)
    @test_throws ArgumentError ribbon(point=:mean)
    for a in (lineribbon(bands=[:lo => :hi]), ribbon(bands=[:lo => :hi]))
        local t = only(plot_summary_table(data(ribbon_rows) * mapping(:x, :m) * a))
        @test cols(t) == ["x", "m"]
        @test t.table.x == [1.0, 2.0, 3.0]
        @test t.table.m == ["1.0 (0.5–1.5)", "2.0 (1.5–2.5)", "3.0 (2.5–3.5)"]
    end

    # An empty bound (NaN, which is `null` on the wire) leaves the estimate alone,
    # and an empty estimate reads as a dash.
    gap = data((; m=[2.0, NaN], lo=[1.0, 1.0], hi=[NaN, 3.0], g=["x", "y"])) * mapping(:m; y=:g) * pointinterval(bands=[:lo => :hi])
    for vl in (to_vegalite(gap), roundtrip(to_vegalite(gap)))
        @test only(plot_summary_table(vl)).table.m == ["2", "–"]
    end

    # A key that is empty reads as missing and sorts last.
    keyed = data((; m=[1.0, 2.0, 3.0], lo=[0.0, 1.0, 2.0], hi=[2.0, 3.0, 4.0], k=[missing, 2.0, 1.0])) *
        mapping(:m; y=:k) * pointinterval(bands=[:lo => :hi])
    t = only(plot_summary_table(roundtrip(to_vegalite(keyed))))
    @test isequal(t.table.k, [1.0, 2.0, missing])

    # A date reads as it does on the wire, lowered or decoded.
    temporal = last(only(filter(f -> first(f) == "temporal", summary_figures())))
    @test plot_summary_table(temporal) == plot_summary_table(roundtrip(to_vegalite(temporal)))
    @test only(plot_summary_table(temporal)).table.t == ["2026-01-01T00:00:00", "2026-03-01T00:00:00"]

    # The options, as on a captioned plot.
    two = interval(pointinterval(probs=[0.5, 0.8]))
    @test only(plot_summary_table(two)).caption == "Median (80% credible interval)"
    @test only(plot_summary_table(two; ci=:inner)).caption == "Median (50% credible interval)"
    @test only(plot_summary_table(two; ci=0.6)).caption == "Median (50% credible interval)"
    @test only(plot_summary_table(two; sigfigs=3)).table.value[1] == "22 (12.4–31.6)"
    @test only(plot_summary_table(two; texts=plot_texts(:de))).caption == "Median (80%-Kredibilitätsintervall)"
    @test_throws ArgumentError plot_summary_table(two; sigfigs=0)
    @test_throws ArgumentError plot_summary_table(two; ci=:widest)

    # The summary layer is found wherever it sits, and a plain layer is left out.
    for fig in (data(obs) * mapping(:x, :y) * visual(Scatter) + data(preds) * mapping(:x, :y; group=:draw) * lineribbon(),
                data(preds) * mapping(:x, :y; group=:draw) * lineribbon() + data(obs) * mapping(:x, :y) * visual(Scatter))
        local t = only(plot_summary_table(fig))
        @test cols(t) == ["x", "y"]
        @test t.table.x[1] == 10.0
    end

    # Pad rows of a sparse facet grid are not data.
    sparse = last(only(filter(f -> first(f) == "sparse", summary_figures())))
    vl = to_vegalite(sparse)
    @test any(r -> get(r, "__aov_pad", false) === true, vl["data"]["values"])
    t = only(plot_summary_table(vl))
    @test sort(unique(zip(t.table.r, t.table.c))) == [("r1", "c1"), ("r1", "c2"), ("r2", "c1")]
    @test length(t.table.c) == 6

    # A faceted figure's merged rows: its summary source, under its name.
    merged = last(only(filter(f -> first(f) == "merged", summary_figures())))
    @test any(r -> get(r, "__src", nothing) == "_s1", to_vegalite(merged)["data"]["values"])
    # Its only summary takes a heading a page gives, never the internal name.
    @test isnothing(only(plot_summary_table(merged)).label)
    relabelled = only(plot_summary_table(merged; labels=Dict("_s1" => "Posterior")))
    @test relabelled.label == "Posterior"

    # Two plots side by side: a table goes by the name the page's CSV entries and
    # "Show data" give it, counted through the figure, and its columns by the labels
    # of its own plot (snag `side-by-side-plo-e4adf7d9`).
    side(spec) = Dict{String,Any}(k => v for (k, v) in to_vegalite(spec; interactive=false) if !(k in ("\$schema", "config", "_aov")))
    cloud = data((; x=[1.0, 2.0], y=[1.0, 2.0], group=["g1", "g2"]))
    points = cloud * mapping(:x => "Dose (mg)", :y => "Seen"; col=:group) * visual(Scatter) +
        data((; x=[1.0], y=[2.0], group=["g1"])) * mapping(:x, :y; col=:group) * visual(Lines)
    curves = data(preds) * mapping(:x, :y => "Response"; group=:draw, col=:group) * lineribbon()
    other = data((; x=[3.0], y=[4.0], group=["g2"])) * mapping(:x, :y; col=:group) * visual(Scatter)
    figure = Dict{String,Any}("hconcat" => [side(points), side(curves + other)], "_aovSummary" => to_vegalite(curves)["_aovSummary"])
    for vl in (figure, roundtrip(figure))
        t = only(plot_summary_table(vl))
        @test isnothing(t.label)
        @test t.columns == [:group => "group", :x => "x", :y => "Response"]
        @test only(plot_summary_table(vl; labels=Dict("_s3" => "Model"))).label == "Model"
        @test only(plot_summary_table(vl; labels=Dict("_s1" => "Model"))).label == "Model 2"
        @test only(plot_summary_table(vl; labels=Dict("_s1" => "Points", "_s3" => "Model"))).label == "Model"
    end
    columns_of(name) = only(plot_summary_table(to_vegalite(last(only(filter(f -> first(f) == name, stacked_figures())))))).columns
    @test columns_of("stack-shared-x") == [:group => "group", :x => "Dose (mg)", :y => "y"]
    @test columns_of("stack-own-x") == columns_of("stack-own-x-second") == [:group => "group", :x => "x", :y => "y"]

    # `columns` heads each column as the figure does, for `render_table(…; columns)`.
    @test only(plot_summary_table(interval(pointinterval()))).columns == [:parameter => "parameter", :value => "value"]

    # The table is a Tables.jl source.
    t = only(plot_summary_table(interval(pointinterval())))
    @test AlgebraOfVega.Tables.istable(t.table)
    @test AlgebraOfVega.Tables.columnnames(AlgebraOfVega.Tables.columns(t.table)) == (:parameter, :value)
end

@testitem "plot_summary_table preserves numeric keys independently of sigfigs" setup=[AoVSummaryTableFixtures] tags=[:summary, :tidybayes] begin
    for keys in (years, Float64.(years), fractional_keys)
        for (kind, fig) in pairs(keyed_figures(keys))
            vl = to_vegalite(fig)
            for input in (vl, roundtrip(vl)), digits in (1, 2, 4)
                before = deepcopy(input)
                t = only(plot_summary_table(input; sigfigs=digits))
                @test t.table.key == keys
                @test eltype(t.table.key) == eltype(keys)
                @test input == before
                if kind === :bands
                    value = Dict(1 => "1 (1–2)", 2 => "1.2 (0.99–2)", 4 => "1.234 (0.9876–1.988)")[digits]
                    @test t.table.m == fill(value, length(keys))
                end
            end
        end
    end
    # No Float64 conversion or machine-Int rounding of Julia's integer keys.
    large = Int64[9007199254740993, typemax(Int64)]
    @test only(plot_summary_table(keyed_figures(large).bands)).table.key == large
    bools = last(only(filter(f -> first(f) == "nullable-bool-keys", summary_figures())))
    for input in (to_vegalite(bools), roundtrip(to_vegalite(bools)))
        @test isequal(only(plot_summary_table(input)).table.g, [false, true, missing])
    end
end

"""
The headings are the figure's own labels and the numbers its locale's, while the
table keeps the data's names and exact keys (snag `show-data-tables-17203faa`:
a German figure's table read `wert`, `q50`, `1943.4406779661017`, `-0.079 [-0.12, -0.038]`).
"""
@testitem "plot_summary_table reads like the figure" setup=[AoVSummaryTableFixtures] tags=[:summary, :tidybayes, :regression] begin
    figures = Dict(labelled_figures())
    t = only(plot_summary_table(figures["german-labelled"]))
    @test t.columns == [:wert => "Baujahr", :q50 => "Effekt auf die Miete (log)"]
    @test t.table.wert == [1918.0, 1943.4406779661017, 1997.0]
    @test t.table.q50 == ["−0,048 (−0,086 bis −0,008)", "−0,079 (−0,120 bis −0,038)", "0,33 (0,25–0,40)"]
    @test plot_summary_table(roundtrip(to_vegalite(figures["german-labelled"]))) == plot_summary_table(figures["german-labelled"])
    # From 10,000 on in the locale's compact unit.
    @test only(plot_summary_table(figures["german-millions"])).table.m == ["2,24\u00a0Mio. (1,96–2,55\u00a0Mio.)", "810\u00a0Tsd. (640–990\u00a0Tsd.)"]

    # Two columns under one label: each takes its tooltip's, else its name.
    @test last.(only(plot_summary_table(figures["same-label"])).columns) == ["Wert (g)", "Wert (m)"]
    # An undrawn column stays where rows would otherwise read as the same, and one
    # that a tooltip names is drawn.
    @test cols(only(plot_summary_table(figures["undrawn-tells-apart"]))) == ["g", "study", "m"]
    named = only(plot_summary_table(figures["tooltip-column"]))
    @test named.columns == [:g => "g", :dose => "Dose (mg)", :m => "m"]
    @test eltype(named.table.dose) <: Integer
    # A picker's or `labels=` facet and an estimate from raw draws carry their labels too.
    @test only(plot_summary_table(figures["raw-labelled"])).columns ==
        [:chain => "Chain", :parameter => "Parameter", :value => "Effect"]
    # A predictive histogram counts: whole numbers stay whole.
    @test last(only(plot_summary_table(figures["counts"])).table) == ["2 (0–4)", "0 (0–0)"]
end

"""
Rows follow the order the figure states for a key's values, not their text (snag
`summary-table-ro-df8a67ad`: a table of building years began with "1910–1934", the
chart with "bis 1909"). An order the chart does not draw changes nothing.
"""
@testitem "plot_summary_table follows the order the figure states" setup=[AoVSummaryTableFixtures] tags=[:summary, :tidybayes, :regression] begin
    for (; name, spec, first_key) in ordered_figures()
        vl = to_vegalite(spec)
        for input in (vl, roundtrip(vl))
            @testset "$name" begin
                before = deepcopy(input)
                @test first(only(plot_summary_table(input)).table) == first_key
                @test isequal(input, before)
            end
        end
    end
    # The second key column keeps its own order within the first.
    two = only(plot_summary_table(only(filter(c -> c.name == "order-two-keys", ordered_figures())).spec))
    @test cols(two) == ["chain", "parameter", "value"]
    @test two.table.parameter == repeat(["b", "a"], 3)

    # Ascending, and `"-x"`, which Vega-Lite drops because an interval's layers
    # disagree on x: by text, as before.
    for sort in ("ascending", "-x")
        spec = data(summary) * mapping(:m; y=:g) * pointinterval(bands=[:lo95 => :hi95]) * config(encoding=(; y=(; sort)))
        @test only(plot_summary_table(spec)).table.g == ["a", "b", "c"]
    end
    # A number axis' limits are no list of values.
    limited = data(summary) * mapping(:dose, :m) * lineribbon(bands=[:lo95 => :hi95]) * config(axis=(; limits=((20, 0), nothing)))
    @test only(plot_summary_table(limited)).table.dose == [5, 10, 20]
end

"""
A figure without such a summary gives `nothing`, never an error.
"""
@testitem "plot_summary_table is nothing for a figure without a summary" setup=[AoVSummaryTableFixtures] tags=[:summary] begin
    scatter = data(obs) * mapping(:x, :y) * visual(Scatter)
    for fig in (scatter, scatter * config(width=200),
                data(obs) * mapping(:x, :y) * visual(Lines),
                data(obs) * mapping(:x) * AlgebraOfVega.density(),
                data(obs) * mapping(:x, :y) * AlgebraOfVega.linear(),
                # No rows at all.
                data((; m=Float64[], lo=Float64[], hi=Float64[], g=String[])) * mapping(:m; y=:g) * pointinterval(bands=[:lo => :hi]))
        @test isnothing(plot_summary_table(fig))
        @test isnothing(plot_summary_table(roundtrip(to_vegalite(fig))))
    end
    # A spec not lowered by `to_vegalite`, and one by an AoV without the record.
    @test isnothing(plot_summary_table(Dict{String,Any}()))
    @test isnothing(plot_summary_table(Dict{String,Any}("data" => Dict("values" => [Dict("__point__" => 1.0, "lo_0_95_" => 0.0, "hi_0_95_" => 2.0)]))))
    # A plain-layer figure stays byte-identical: it carries no record.
    @test !haskey(to_vegalite(scatter), "_aovSummary")
end

"""
Numbers read as in the browser, including a tie (`toPrecision` goes up, Julia's
`round` to even) and JS's two notations.
"""
@testitem "plot_summary_table formats numbers as JavaScript does" tags=[:summary] begin
    using AlgebraOfVega
    round2(x, p=2) = AlgebraOfVega._js_number_string(AlgebraOfVega._js_round(x, p))
    @test round2(1.25) == "1.3"
    @test round2(-1.25) == "-1.3"
    @test round2(0.125) == "0.13"
    @test round2(12.5) == "13"
    @test round2(2.5, 1) == "3"
    @test round2(1234) == "1200"
    @test round2(99.5) == "100"
    @test round2(0.0) == "0"
    @test round2(-0.0) == "0"
    @test round2(0.15) == "0.15"
    text = AlgebraOfVega._js_number_string
    @test text(1200.0) == "1200"
    @test text(0.000001) == "0.000001"
    @test text(1.0e-7) == "1e-7"
    @test text(1.5e-7) == "1.5e-7"
    @test text(1.0e20) == "100000000000000000000"
    @test text(1.0e21) == "1e+21"
    @test text(1.5e300) == "1.5e+300"
    @test text(123.456) == "123.456"
    @test text(-0.5) == "-0.5"
    @test text(5.0e-324) == "5e-324"
end

"""
A positive interval whose width would write one of its numbers as 0 keeps the
digits its ratio supports, row by row (snag `interval-cell-lo-76c209cc`). Rows
without a false zero, counts, a true zero, a negative bound and a page's own
`sigfigs` read as before.
"""
@testitem "plot_summary_table writes no positive number as zero" tags=[:summary, :locale] begin
    using AlgebraOfVega
    rows = (; g=["a", "b", "c", "d", "e", "f", "h", "i"], m=[12.4, 1720.0, 0.2, 420.03, 43.0, 3.1e-12, 3.0, 3.0],
        lo=[0.0988, 77.6, 0.02, 417.1, 12.0, 3.0e-12, 0.0, -0.02], hi=[536.0, 71900.0, 40.0, 422.6, 120.0, 3.8e-12, 40.0, 40.0])
    spec = data(rows) * mapping(:m; y=:g) * pointinterval(bands=[:lo => :hi])
    # English numbers in full: a number locale that names no units.
    full = config(config=(; locale=(; number=(; decimal=".", thousands=",", grouping=[3], currency=["\$", ""]))))
    cells(fig; kw...) = only(plot_summary_table(fig; kw...)).table.m
    same = ["420.0 (417.1–422.6)", "40 (10–120)", "3.1·10⁻¹² (3·10⁻¹²–3.8·10⁻¹²)", "3 (0–40)", "3 (0 to 40)"]
    @test cells(spec * full) == ["10 (0.1–500)", "2,000 (80–70,000)", "0.2 (0.02–40)", same...]
    @test cells(spec) == ["10 (0.1–500)", "2k (0.08–70k)", "0.2 (0.02–40)", same...]
    @test cells(spec * locale_config(:de))[1:3] == ["10 (0,1–500)", "2\u00a0Tsd. (0,08–70\u00a0Tsd.)", "0,2 (0,02–40)"]
    @test last(cells(spec * locale_config(:de))) == "3 (0 bis 40)"
    @test cells(spec * full; sigfigs=3)[1:5] ==
        ["12.4 (0.0988–536)", "1,720 (77.6–71,900)", "0.2 (0.02–40)", "420 (417–423)", "43 (12–120)"]
    # A count's zero is a count.
    cell(m, lo, hi; kw...) = AlgebraOfVega._summary_cell(AlgebraOfVega._spec_number_locale(Dict()), nothing, m, lo, hi; kw...)
    @test cell(3.0, 0.25, 40.0) == "3 (0.3–40)"
    @test cell(3.0, 0.25, 40.0; counts=true) == "3 (0–40)"
    # The bound is 0 at six decimals only because 5e-7 is stored a little below.
    @test cell(1.0e-5, 5.0e-7, 2.0e-5) == "1·10⁻⁵ (5·10⁻⁷–2·10⁻⁵)"
    # Half of the last place reads 1, no zero.
    @test cell(20.0, 0.5, 40.0) == "20 (1–40)"
end

"""
An interval narrower than 1/100,000 of its largest number keeps four significant
digits, and `config(max_sigdigits=N)` limits every interval (snag
`writing-an-inter-15b276a5`, decision `0gdrk47`): a ratio of 1 with a solver's
tolerance around it read `1.00000000 (1.00000000–1.00000010)`.
"""
@testitem "plot_summary_table limits an interval's digits" tags=[:summary, :locale] begin
    using AlgebraOfVega
    rows = (; g=["a", "b", "c", "d", "e", "f", "h", "i", "j"],
        m=[1.0, 1.0e-12, -3.0, 9.9996, 22430.0, 1.0, 420.03, -3.2, 12.3456],
        lo=[1.0, 1.0e-12, -3.0000002, 9.99959, 22430.0, 1.0, 417.1, -9.9, 12.3456],
        hi=[1.0000001, 1.0000001e-12, -3.0, 9.99961, 22430.001, 1.0001, 422.6, 2.1, 12.3456])
    spec = data(rows) * mapping(:m; y=:g) * pointinterval(bands=[:lo => :hi])
    cells(fig; kw...) = only(plot_summary_table(fig; kw...)).table.m
    cell(m, lo, hi; kw...) = AlgebraOfVega._summary_cell(AlgebraOfVega._spec_number_locale(Dict()), nothing, m, lo, hi; kw...)
    @test cells(spec) == ["1.000 (1.000–1.000)", "1·10⁻¹² (1·10⁻¹²–1·10⁻¹²)", "−3.000 (−3.000 to −3.000)", "10.00 (10.00–10.00)",
        "22.43k (22.43–22.43k)",
        # As wide as 1/10,000, no width to ignore; an ordinary, a signed and a zero one.
        "1.00000 (1.00000–1.00010)", "420.0 (417.1–422.6)", "−3 (−10 to 2)", "12.3 (12.3–12.3)"]
    @test cells(spec * config(max_sigdigits=3)) == ["1.00 (1.00–1.00)", "1·10⁻¹² (1·10⁻¹²–1·10⁻¹²)", "−3.00 (−3.00 to −3.00)",
        "10.0 (10.0–10.0)", "22.4k (22.4–22.4k)", "1.00 (1.00–1.00)", "420 (417–423)", "−3 (−10 to 2)", "12.3 (12.3–12.3)"]
    # A higher number lifts the default.
    @test cells(spec * config(max_sigdigits=9))[[1, 7, 9]] ==
        ["1.00000000 (1.00000000–1.00000010)", "420.0 (417.1–422.6)", "12.3456 (12.3456–12.3456)"]
    @test cells(spec * config(max_sigdigits=3) * locale_config(:de))[[1, 8]] == ["1,00 (1,00–1,00)", "−3 (−10 bis 2)"]
    # Fifteen digits show no rounding error.
    @test cell(7.0, 7.0, 7.0; limit=15) == "7 (7–7)"
    # A page's own `sigfigs` wins over both, and a count has no limit.
    @test cells(spec * config(max_sigdigits=3); sigfigs=8)[1] == cells(spec; sigfigs=8)[1] == "1 (1–1.0000001)"
    @test cell(12345.0, 12340.0, 12350.0; counts=true, limit=2) == "12,345 (12,340–12,350)"
    # Just below 1/100,000 and at it.
    @test cell(1.0, 1.0, 1.0000099) == "1.000 (1.000–1.000)"
    @test cell(2.0, 2.0, 2.00003) == "2.000000 (2.000000–2.000030)"
end

"""
LOCKSTEP. The runtime's "Show summary" pane and `plot_summary_table` read the same
for every figure shape: heading, caption, columns and every cell, row by row, a
key by its exact value. A second fixture compares an estimate's text over many
magnitudes in three locales. A third holds numbers against `toPrecision`/`toString` directly, ties and
both notations included, plus values spread over many magnitudes. The figure list includes the
shapes the pane got wrong before: rows in hash order, a summary whose layer is not
the first (the pane listed the other layer's rows raw) and a sparse grid (its pad
rows read as estimates for a combination without data).
"""
@testitem "plot_summary_table matches the browser's summary pane" setup=[AoVChrome, AoVSummaryTableFixtures, AoVBrowserServer] tags=[:summary, :browser, :tidybayes] begin
    using HTMXObjects
    @test !isnothing(Base.get_extension(AlgebraOfVega, :AlgebraOfVegaHTMXObjectsExt))

    # A cell as the page shows it.
    text(v) = ismissing(v) ? "" : AlgebraOfVega._summary_text(v)
    # The sections the browser must read for one figure, with the options passed
    # to both sides.
    sections(vl; kw...) = let tables = plot_summary_table(vl; kw...)
        isnothing(tables) ? Any[] : Any[
            Dict("label" => t.label, "caption" => t.caption, "columns" => last.(t.columns),
                 "rows" => [[text(t.table[c][i]) for c in keys(t.table)] for i in 1:length(first(t.table))])
            for t in tables]
    end

    de = plot_texts(:de)
    asspec(fig) = fig isa Union{AlgebraOfVega.VegaSpec,AlgebraOfVega.VConcat} ? fig : vlspec(fig)
    cases = Any[(; id=name, spec=asspec(fig), kw=(;), cap=(;), lower=(;)) for (name, fig) in vcat(summary_figures(), labelled_figures(), stacked_figures(),
        Pair{String,Any}[c.name => c.spec for c in ordered_figures()])]
    two = vlspec(interval(pointinterval(probs=[0.5, 0.8])))
    push!(cases, (; id="inner-3-sigfigs", spec=two, kw=(; ci=:inner, sigfigs=3),
        cap=(; summary_ci=:inner, summary_sigfigs=3), lower=(;)))
    push!(cases, (; id="near-prob", spec=two, kw=(; ci=0.6), cap=(; summary_ci=0.6), lower=(;)))
    push!(cases, (; id="german", spec=vlspec(interval(pointinterval())), kw=(; texts=de), cap=(; texts=de), lower=(;)))
    push!(cases, (; id="english-compact", spec=interval(pointinterval()) * locale_config(:en), kw=(;), cap=(;), lower=(;)))
    push!(cases, (; id="two-digits", spec=interval(pointinterval()) * config(max_sigdigits=2), kw=(;), cap=(;), lower=(;)))
    # Through the channel picker, as a consumer lowers it (`to_vegalite(spec; auto_remap)`).
    picker = (; dims=["chain" => "Chain", "parameter" => "Parameter"], pinned=:row)
    push!(cases, (; id="picker", spec=vlspec(data(draws) * mapping(:value; y=:parameter, color=:chain) * pointinterval()),
        kw=(;), cap=(; auto_remap=picker), lower=(; auto_remap=picker)))
    cards = [with_plot_caption(c.spec, "Figure"; plot_id=c.id, c.cap...) for c in cases]
    expected = Dict(c.id => sections(to_vegalite(c.spec; c.lower...); c.kw...) for c in cases)
    @test all(c -> !isempty(expected[c.id]), cases)

    # Numbers: x, p, parseFloat(x.toPrecision(p)).toString(), String(x).
    magnitudes = [exp(30 * sin(1.7 * i)) for i in 1:300]
    numbers = vcat([1.25, 0.125, 2.5, 1.5, 12.5, 0.375, 99.5, 999.5, 9.95, 0.15, 1.0e21, 1.5e21, 1.0e20, 1.0e-6, 1.5e-6,
                    1.0e-7, 1.5e-7, 123456789012345680000.0, 5.0e-324, 1.7976931348623157e308, -1.25, -0.125],
                   magnitudes, -magnitudes[1:100], [round(500 + 500 * sin(2.3 * i); digits=2) for i in 1:200])
    format_cases = [(x, p, AlgebraOfVega._js_number_string(AlgebraOfVega._js_round(x, p)), AlgebraOfVega._js_number_string(x))
                    for x in numbers for p in (1, 2, 3, 6)]

    # An estimate and its bounds as each side writes them, per figure's locale:
    # median, lo, hi, counts, sigfigs, text.
    triples = Any[(m, m - w * f, m + w * (1 - f / 2)) for (i, m) in enumerate(vcat(magnitudes[1:2:end], -magnitudes[2:6:end]))
                  for (w, f) in ((abs(m) * exp(6 * sin(2.9 * i)), 0.3 + 0.4 * abs(sin(i))),)]
    append!(triples, Any[(0.0, 0.0, 0.0), (5.0, 5.0, 5.0), (-3.0, -3.0, -3.0), (0.0, -1.0, 1.0), (1.0, 0.0, 9.96), (9999.5, 9990.0, 10010.0),
        (9999.4, 9000.0, 9999.4), (999_950.0, 999_000.0, 1_000_400.0), (3.81e-5, 1.0e-5, 9.99e-5), (3.0, 1.0, 6.0),
        (2015.0, 2010.0, 2020.0), (12.5, 2.5, 22.5), (0.125, 0.025, 0.225), (1.0e15, 9.0e14, 1.1e15), (1.5e21, 1.0e21, 2.0e21)])
    # Positive intervals one of whose numbers the width would write as 0.
    append!(triples, Any[(0.35m, 0.015m, 8.5m) for m in magnitudes[1:3:end]])
    append!(triples, Any[(12.4, 0.0988, 536.0), (1720.0, 0.05, 71900.0), (0.2, 9.6e-5, 40.0), (3.1e-12, 3.0e-12, 3.8e-12),
        (1.0e-5, 5.0e-7, 2.0e-5), (0.01, 20.0, 900.0), (20.0, 0.5, 40.0), (5.0e-324, 5.0e-324, 1.0e-322)])
    # Intervals far narrower than their numbers, on both sides of zero.
    append!(triples, Any[(s * m, s * m - 2.0e-7m, s * m + 1.0e-7m) for m in magnitudes[2:6:end] for s in (1, -1)])
    append!(triples, Any[(1.0, 1.0, 1.0000001), (9.9996, 9.99959, 9.99961), (1.0e-12, 1.0e-12, 1.0000001e-12), (1.0, 1.0, 1.0001)])
    append!(triples, Any[(m, nothing, nothing) for (m, _, _) in triples])
    estimate_cases = Dict(map(("pointinterval", "german-labelled", "english-compact", "two-digits")) do id
        vl = to_vegalite(only(filter(c -> c.id == id, cases)).spec)
        locale, words = AlgebraOfVega._spec_number_locale(vl), AlgebraOfVega._spec_compact_words(vl)
        limit, to = AlgebraOfVega._spec_max_sigdigits(vl), AlgebraOfVega._spec_locale_words(vl)["to"]
        id => [(m, lo, hi, counts, sigfigs, AlgebraOfVega._summary_cell(locale, words, m, lo, hi; sigfigs, counts, limit, to))
               for (m, lo, hi) in triples for (counts, sigfigs) in ((false, nothing), (true, nothing), (false, 1), (false, 3), (false, 17))]
    end)

    # The scale that draws the first key column of an ordered figure.
    axes = Dict(c.name => c.axis for c in ordered_figures() if !isnothing(c.axis))

    page = to_html(h.div(cards...); source=:inline)
    payload = replace(JSON.json((; expected, axes, numbers=format_cases, estimates=estimate_cases)), "</" => "<\\/")
    driver = read(joinpath(@__DIR__, "plot_summary_table.js"), String)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-summary-") do dir
            cut = first(findlast("</body>", page))
            write(joinpath(dir, "summary.html"), page[1:prevind(page, cut)] *
                "<script>window.AOV_FIXTURE=" * payload * ";</script><script>" * driver * "</script>" *
                page[cut:end])
            with_page_server(dir) do root
                output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1400
                    --virtual-time-budget=60000 --dump-dom $(root * "/summary.html")`,
                    joinpath(dir, "chrome.log"))
                result = match(r"<pre id=\"aov-summary-results\">([^<]*)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    # Every figure's sections and all the number cases were compared.
                    @test report["figures"] == length(cases)
                    @test report["numbers"] == length(format_cases)
                    @test report["estimates"] == sum(length, values(estimate_cases))
                    @test report["checks"] == length(cases) + length(axes) + 2
                    @test isempty(report["failures"])
                    isempty(report["failures"]) || println(JSON.json(first(report["failures"], 12)))
                end
            end
        end
    end
end
