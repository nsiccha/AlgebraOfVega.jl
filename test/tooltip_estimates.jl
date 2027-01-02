using TestItemRunner

# Interval and ribbon tooltips show the estimate with its widest interval as one
# row, `139.2 (134.8–144.4)`, rounded at the second significant digit of the
# interval's width in the plot's number locale (`__aov_estimate`, a calculate on
# each layer showing the tooltip), titled with the value label and what the
# numbers are: `Level (cm): median (95% interval)`, or the columns,
# `Level (cm): q50 (q025–q975)`. A temporal tooltip keeps its time of day when
# the rows have one. User decision 0qrccve, prong `tooltips`. Before, these
# tooltips listed `median`, `q025`, `q975` (or `95% lo`/`95% hi`) unrounded
# (`125.057600736`), and an hourly time read `Mar 15, 2026`.
@testitem "interval and ribbon tooltips: one rounded estimate row; temporal tooltips keep the time" tags=[:tooltips] begin
    using AlgebraOfVega, Dates
    import AlgebraOfGraphics
    estimate_rows(vl) = begin
        out = Any[]
        walk(n) = n isa Dict ? (begin
            enc = get(n, "encoding", nothing)
            tt = enc isa Dict ? get(enc, "tooltip", nothing) : nothing
            if tt isa AbstractVector && any(e -> get(e, "field", nothing) == "__aov_estimate", tt)
                calc = [t for t in get(n, "transform", Any[]) if get(t, "as", nothing) == "__aov_estimate"]
                push!(out, (; titles=[get(e, "title", get(e, "field", "")) for e in tt], calc=length(calc)))
            end
            foreach(walk, values(n))
        end) : n isa AbstractVector ? foreach(walk, n) : nothing
        walk(vl)
        out
    end
    draws = (; site=repeat(["a", "b"], inner=200), v=[randn(200); randn(200) .+ 2])
    pi = to_vegalite(data(draws) * mapping(:v => "Change", y=:site => "Site") * pointinterval())
    rows = estimate_rows(pi)
    @test !isempty(rows) && all(r -> r.calc == 1, rows)
    @test all(r -> r.titles == ["Site", "Change: median (95% interval)"], rows)

    summ = (; site=["a", "b"], q50=[0.1, 1.0], q025=[-0.9, 0.4], q975=[0.4, 1.7], q25=[-0.3, 0.8], q75=[0.3, 1.2])
    pib = to_vegalite(data(summ) * mapping(:q50 => "Change"; y=:site) * pointinterval(bands=[:q025 => :q975, :q25 => :q75]))
    @test all(r -> last(r.titles) == "Change: q50 (q025–q975)" && r.calc == 1, estimate_rows(pib))
    # What a `bands=` figure states (`probs=`, `point=`) names the point and width.
    pis = to_vegalite(data(summ) * mapping(:q50 => "Change"; y=:site) *
        pointinterval(bands=[:q025 => :q975, :q25 => :q75], probs=[0.95, 0.5], point=:mean))
    @test all(r -> last(r.titles) == "Change: mean (95% interval)" && r.calc == 1, estimate_rows(pis))
    pip = to_vegalite(data(summ) * mapping(:q50 => "Change"; y=:site) *
        pointinterval(bands=[:q025 => :q975, :q25 => :q75], point=:median))
    @test all(r -> last(r.titles) == "Change: median (q025–q975)", estimate_rows(pip))
    # Stated widths alone read as for raw draws, on every `bands=` form and on both
    # drawings of a ribbon (snag `bands-probs-with-2ad7b879`: `q50 (95% interval)`).
    pin = to_vegalite(data(summ) * mapping(:q50 => "Change"; y=:site) *
        pointinterval(bands=[:q025 => :q975, :q25 => :q75], probs=[0.95, 0.5]))
    @test !isempty(estimate_rows(pin))
    @test all(r -> last(r.titles) == "Change: median (95% interval)" && r.calc == 1, estimate_rows(pin))

    t = DateTime(2026, 3, 15) .+ Hour.(0:3)
    rib = (; t, q50=[10.0, 11, 12, 13], q025=[8.0, 9, 10, 11], q975=[12.0, 13, 14, 15])
    vrib = to_vegalite(data(rib) * mapping(:t => "Time", :q50 => "Level (cm)") * lineribbon(bands=[:q025 => :q975]))
    rr = estimate_rows(vrib)
    @test !isempty(rr) && all(r -> r.titles == ["Time", "Level (cm): q50 (q025–q975)"] && r.calc == 1, rr)
    rs = estimate_rows(to_vegalite(data(rib) * mapping(:t => "Time", :q50 => "Level (cm)") *
        lineribbon(bands=[:q025 => :q975], probs=[0.95], point=:mean)))
    @test !isempty(rs) && all(r -> r.titles == ["Time", "Level (cm): mean (95% interval)"], rs)
    for band in (lineribbon, ribbon), (label, want) in (("Level (cm)", "Level (cm): median (95% interval)"),
            # An emptied axis title leaves no colon behind.
            ("", "median (95% interval)"), (" ", "median (95% interval)"))
        local rn = estimate_rows(to_vegalite(data(rib) * mapping(:t => "Time", :q50 => label) *
            band(bands=[:q025 => :q975], probs=[0.95])))
        @test !isempty(rn) && all(r -> r.titles == ["Time", want], rn)
    end
    raw = (; x=repeat(1.0:4, inner=100), y=randn(400))
    @test all(r -> last(r.titles) == "y: median (95% interval)", estimate_rows(to_vegalite(data(raw) * mapping(:x, :y) * lineribbon())))

    # A coloured ribbon over a few x values: both drawings carry the estimate.
    dose = (; d=repeat([1.0, 2, 4], 2), g=repeat(["A", "B"], inner=3), q50=[1.0, 2, 3, 1.5, 2.5, 3.5],
        q025=[0.5, 1.5, 2.5, 1.0, 2.0, 3.0], q975=[1.5, 2.5, 3.5, 2.0, 3.0, 4.0])
    vd = to_vegalite(data(dose) * mapping(:d, :q50; color=:g) * lineribbon(bands=[:q025 => :q975]))
    for drawing in (vd, vd["_aov"]["ribbonView"]["alt"])
        er = estimate_rows(drawing)
        @test !isempty(er) && all(r -> r.calc == 1, er)
    end
    vp = to_vegalite(data(dose) * mapping(:d, :q50 => "Response"; color=:g) * lineribbon(bands=[:q025 => :q975], probs=[0.95]))
    for drawing in (vp["layer"], vp["_aov"]["ribbonView"]["alt"])
        er = estimate_rows(drawing)
        @test !isempty(er) && all(r -> last(r.titles) == "Response: median (95% interval)", er)
    end

    # Temporal tooltips: the time of day when the rows have one.
    tfmt(vl) = [e["format"] for e in vl["encoding"]["tooltip"] if get(e, "type", nothing) == "temporal" && haskey(e, "format")]
    hourly = data((; t, v=[1.0, 2, 3, 4])) * mapping(:t, :v) * visual(Scatter)
    @test tfmt(to_vegalite(hourly)) == ["%b %d, %Y %H:%M"]
    @test tfmt(to_vegalite(hourly * config(config=Dict("timeFormat" => "%d.%m.%Y")))) == ["%d.%m.%Y %H:%M"]
    secs = data((; t=DateTime(2026, 3, 15) .+ Second.(0:3), v=[1.0, 2, 3, 4])) * mapping(:t, :v) * visual(Scatter)
    @test tfmt(to_vegalite(secs)) == ["%b %d, %Y %H:%M:%S"]
    @test isempty(tfmt(to_vegalite(data((; t=Date(2026, 3, 1) .+ Day.(0:3), v=[1.0, 2, 3, 4])) * mapping(:t, :v) * visual(Scatter))))
    midnight = data((; t=DateTime(2026, 3, 1) .+ Day.(0:3), v=[1.0, 2, 3, 4])) * mapping(:t, :v) * visual(Scatter)
    @test isempty(tfmt(to_vegalite(midnight)))
    authored = hourly * config(encoding=Dict(:tooltip => [Dict("field" => "t", "type" => "temporal", "format" => "%H")]))
    @test tfmt(to_vegalite(authored)) == ["%H"]
end

@testitem "the estimate row's text in the browser" setup=[AoVChrome] tags=[:tooltips, :browser] begin
    using AlgebraOfVega, JSON
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-tooltip-estimates-") do dir
            # `count`: an interval 586,019 wide rounds to ten thousands, as
            # HTMXObjects' `format_interval` writes it (snag `interval-tooltip-12d2eef3`;
            # before, a width from 100 up kept every digit), and from 10,000 on in
            # the unit of the largest number (todo `0qd62tu`; before,
            # `2.240.000 (1.960.000–2.550.000)`). `decade`: a width of exactly
            # 1,000 rounds to hundreds. `half`: halves away from zero. `lone`: no
            # bounds, from 10,000 on two significant digits in its unit, as
            # `format_interval` writes it (decision `0n8bisj`; before, four
            # significant digits in full, `1,437,000`). `k22`, `k224`,
            # `bn`, `tn`: thousands to trillions. `carry`: its upper bound rounds
            # up to 1,000,000, so all three take millions. `under`: the largest
            # rounds to 9,940, below 10,000, and stays in full. `decades`: positive,
            # and its width would write the estimate and the lower bound as 0 (snag
            # `interval-cell-lo-76c209cc`). `tenfold`: as wide, but no number reads
            # 0. `zero` has a true zero and `signed` a negative bound: as before.
            # `noise`: a ratio whose width is a solver's tolerance, four digits
            # (snag `writing-an-inter-15b276a5`).
            summ = (; site=["wide", "neg", "flat", "small", "count", "decade", "half", "lone",
                    "k22", "k224", "carry", "bn", "tn", "under", "decades", "tenfold", "zero", "signed", "noise"],
                q50=[139.2, -0.2, 2.0, 0.0512, 2237982.0, 1234.0, -2250.0, 1437000.0,
                    22300.0, 22430.0, 999_800.0, 2.3e9, 1.2e13, 9870.0, 0.2, 43.0, 3.0, 3.0, 1.0],
                q025=[134.8, -0.9, 2.0, 0.0301, 1961148.0, 1000.0, -2500.0, NaN,
                    13100.0, 21510.0, 990_000.0, 2.1e9, 1.1e13, 9800.0, 0.02, 12.0, 0.0, -0.02, 1.0],
                q975=[144.4, 0.4, 2.0, 0.0789, 2547167.0, 2000.0, -1500.0, NaN,
                    34200.0, 23320.0, 999_960.0, 2.5e9, 1.3e13, 9940.0, 40.0, 120.0, 40.0, 40.0, 1.0000001])
            spec = data(summ) * mapping(:q50 => "Value"; y=:site) * pointinterval(bands=[:q025 => :q975]) *
                config(width=300, height=160)
            dose = (; d=repeat([1.0, 2, 4], 2), g=repeat(["A", "B"], inner=3), q50=[1.0, 2, 3, 1.5, 2.5, 3.5],
                q025=[0.5, 1.5, 2.5, 1.0, 2.0, 3.0], q975=[1.5, 2.5, 3.5, 2.0, 3.0, 4.0])
            # The reported figure: what it states its bounds are, in German.
            stated = data((; merkmal=["x"], bayes=[1.0], lo=[0.5], hi=[2.0])) *
                mapping(:bayes => "Zu- oder Abschlag (€/m²)", y=:merkmal => "") *
                pointinterval(bands=[:lo => :hi], probs=[0.95], point=:mean) * locale_config(:de) * config(width=300, height=60)
            ribbon = data(dose) * mapping(:d, :q50; color=:g) * lineribbon(bands=[:q025 => :q975]) * config(width=300, height=160)
            # A d3 number definition composed by hand names no unit words: in full.
            handmade = config(config=(; locale=(; number=AlgebraOfVega._VEGA_LOCALES[:de]["number"])))
            page = [vdraw(spec; id="te-en"), vdraw(spec * locale_config(:de); id="te-de"), vdraw(ribbon; id="te-rib"),
                vdraw(spec * handmade; id="te-hand"), vdraw(stated; id="te-stated"),
                vdraw(spec * config(max_sigdigits=2); id="te-two")]
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = """
            (async function () {
                const out = {};
                const estimates = id => {
                    const got = {};
                    (function walk(it) {
                        const d = it.datum;
                        if (d && d.__aov_estimate !== undefined && (d.site !== undefined || d.g !== undefined))
                            got[(d.site || d.g) + (d.d !== undefined ? '@' + d.d : '')] = d.__aov_estimate;
                        (it.items || []).forEach(walk);
                    })(AoV.views[id].scenegraph().root);
                    return got;
                };
                for (const id of ['te-en', 'te-de', 'te-rib', 'te-hand', 'te-two']) {
                    for (let i = 0; i < 500 && !(AoV.views[id] && !AoV._inFlight[id]); i++) await new Promise(r => setTimeout(r, 10));
                    out[id] = estimates(id);
                }
                for (let i = 0; i < 500 && !(AoV.views['te-stated'] && !AoV._inFlight['te-stated']); i++) await new Promise(r => setTimeout(r, 10));
                (function walk(it) {
                    if (it.tooltip && typeof it.tooltip === 'object') out['te-stated'] = it.tooltip;
                    (it.items || []).forEach(walk);
                })(AoV.views['te-stated'].scenegraph().root);
                AoV.setRibbonView('te-rib', AoV._ribbonViews['te-rib'] && AoV._ribbonViews['te-rib'].view === 'ribbons' ? 'intervals' : 'ribbons');
                for (let i = 0; i < 300; i++) { await new Promise(r => setTimeout(r, 10)); if (!AoV._inFlight['te-rib']) break; }
                await new Promise(r => setTimeout(r, 200));
                out['te-rib-other'] = estimates('te-rib');
                // Rows the page sends later: each is rounded anew, whichever way.
                AoV.updateData('te-de', [{site: 'wide', q50: 12.4, q025: 0.0988, q975: 536},
                    {site: 'decades', q50: 420.03, q025: 417.1, q975: 422.6}]);
                for (let i = 0; i < 300 && Object.keys(estimates('te-de')).length !== 2; i++) await new Promise(r => setTimeout(r, 10));
                out['te-de-later'] = estimates('te-de');
                const pre = document.createElement('pre'); pre.id = 'aov-tooltip-estimates';
                pre.textContent = JSON.stringify(out); document.body.appendChild(pre);
            })();
            """
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body style='width:800px'>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,1200
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-tooltip-estimates\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                r = JSON.parse(replace(result[1], "&quot;" => "\"", "&nbsp;" => "\u00a0", "&amp;" => "&"))
                @info "estimate texts" r
                @test r["te-stated"]["Zu- oder Abschlag (€/m²): Mittelwert (95%-Intervall)"] == "1,0 (0,5–2,0)"
                @test r["te-en"]["wide"] == "139.2 (134.8–144.4)"
                @test r["te-en"]["neg"] == "−0.2 (−0.9 to 0.4)"
                @test r["te-en"]["flat"] == "2 (2–2)"
                @test r["te-en"]["small"] == "0.051 (0.030–0.079)"
                @test r["te-de"]["wide"] == "139,2 (134,8–144,4)"
                @test r["te-en"]["count"] == "2.24M (1.96–2.55M)"
                @test r["te-de"]["count"] == "2,24 Mio. (1,96–2,55 Mio.)"
                @test r["te-hand"]["count"] == "2.240.000 (1.960.000–2.550.000)"
                @test r["te-hand"]["wide"] == "139,2 (134,8–144,4)"
                @test r["te-en"]["decade"] == "1,200 (1,000–2,000)"
                @test r["te-en"]["half"] == "−2,300 (−2,500 to −1,500)"
                @test r["te-en"]["lone"] == "1.4M"
                @test r["te-de"]["lone"] == "1,4\u00a0Mio."
                @test r["te-en"]["k22"] == "22k (13–34k)"
                @test r["te-de"]["k22"] == "22 Tsd. (13–34 Tsd.)"
                @test r["te-en"]["k224"] == "22.4k (21.5–23.3k)"
                @test r["te-de"]["k224"] == "22,4 Tsd. (21,5–23,3 Tsd.)"
                @test r["te-en"]["carry"] == "0.9998M (0.9900–1.0000M)"
                @test r["te-en"]["bn"] == "2.30B (2.10–2.50B)"
                @test r["te-de"]["bn"] == "2,30 Mrd. (2,10–2,50 Mrd.)"
                @test r["te-en"]["tn"] == "12.0T (11.0–13.0T)"
                @test r["te-de"]["tn"] == "12,0 Bio. (11,0–13,0 Bio.)"
                @test r["te-de"]["under"] == "9.870 (9.800–9.940)"
                @test r["te-en"]["decades"] == "0.2 (0.02–40)"
                @test r["te-de"]["decades"] == r["te-hand"]["decades"] == "0,2 (0,02–40)"
                @test r["te-en"]["tenfold"] == "40 (10–120)"
                @test r["te-en"]["zero"] == "3 (0–40)"
                @test r["te-en"]["signed"] == "3 (0 to 40)"
                @test r["te-de"]["neg"] == "−0,2 (−0,9 bis 0,4)"
                # A locale without words of its own says it in English, as its titles.
                @test r["te-hand"]["neg"] == "−0,2 (−0,9 to 0,4)"
                @test r["te-en"]["noise"] == "1.000 (1.000–1.000)"
                @test r["te-de"]["noise"] == "1,000 (1,000–1,000)"
                # The figure's own limit, on every row.
                @test [r["te-two"][k] for k in ("noise", "wide", "count", "flat", "neg", "decades", "lone")] ==
                    ["1.0 (1.0–1.0)", "140 (130–140)", "2.2M (2.0–2.5M)", "2 (2–2)", "−0.2 (−0.9 to 0.4)", "0.2 (0.02–40)", "1.4M"]
                @test r["te-de-later"] == Dict("wide" => "10 (0,1–500)", "decades" => "420,0 (417,1–422,6)")
                @test r["te-rib"]["A@1"] == "1.0 (0.5–1.5)" || r["te-rib"]["A@1.0"] == "1.0 (0.5–1.5)"
                @test any(==("2.5 (2.0–3.0)"), values(r["te-rib-other"]))
            end
        end
    end
end

# The estimate row's unit follows the figure's locale once it is lowered: the
# words of `locale_config` (`config.locale.compact`), English without a
# locale, every number in full for a hand-composed d3 number definition (its
# language is unknown), on both drawings of a coloured ribbon. A unit text
# without one `{number}` is refused when the spec is finished (todo `0qd62tu`).
@testitem "the estimate row's unit follows the figure's locale" tags=[:tooltips, :locale] begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    units(vl) = begin
        out = String[]
        walk(n) = n isa AbstractDict ? (get(n, "as", nothing) == "__aov_estimate_unit" ? push!(out, n["calculate"]) :
            foreach(walk, values(n))) : n isa AbstractVector ? foreach(walk, n) : nothing
        walk(vl)
        out
    end
    order(vl) = begin
        found = Vector{String}[]
        walk(n) = n isa AbstractDict ? (begin
            t = get(n, "transform", nothing)
            t isa AbstractVector && push!(found, [get(x, "as", "") for x in t if startswith(string(get(x, "as", "")), "__aov_estimate")])
            foreach(walk, values(n))
        end) : n isa AbstractVector ? foreach(walk, n) : nothing
        walk(vl)
        found
    end
    rows = (; d=repeat([1.0, 2, 4], 2), g=repeat(["A", "B"], inner=3), q50=[1.0, 2, 3, 1.5, 2.5, 3.5] .* 1e6,
        q025=[0.5, 1.5, 2.5, 1.0, 2.0, 3.0] .* 1e6, q975=[1.5, 2.5, 3.5, 2.0, 3.0, 4.0] .* 1e6)
    ribbon = data(rows) * mapping(:d, :q50; color=:g) * lineribbon(bands=[:q025 => :q975])
    en = AlgebraOfVega._estimate_unit_expr(AlgebraOfVega._COMPACT_WORDS[:en])
    de = AlgebraOfVega._estimate_unit_expr(AlgebraOfVega._COMPACT_WORDS[:de])
    @test occursin("\"M\"", en) && occursin("Mio.", de) && occursin(">= 10000", de)
    for (cfg, want) in ((nothing, en), (locale_config(:en), en), (locale_config(:de), de),
                        (locale_config(:en) * locale_config(:de), de), (locale_config(:de) * locale_config(:en), en),
                        (config(config=(; locale=(; number=AlgebraOfVega._VEGA_LOCALES[:de]["number"]))), "[0, '', '']"))
        vl = to_vegalite(isnothing(cfg) ? ribbon : ribbon * cfg)
        alt = vl["_aov"]["ribbonView"]["alt"]
        @test !isempty(units(vl)) && all(==(want), units(vl))
        @test !isempty(units(alt)) && all(==(want), units(alt))
        # The calculates, in the order each reads the ones before.
        @test all(==(["__aov_estimate_limit", "__aov_estimate_place", "__aov_estimate_digits", "__aov_estimate_powers",
                "__aov_estimate_size", "__aov_estimate_unit", "__aov_estimate_to", "__aov_estimate"]),
            filter(!isempty, order(vl)))
    end
    # An app may name its own words through the locale: the threshold too.
    own = config(config=(; locale=(; compact=(; thousand="{number} K", million="{number} Mn",
        billion="{number} Bn", trillion="{number} Tn", from=1000))))
    @test all(u -> occursin("\" Mn\"", u) && occursin(">= 1000 ", u), units(to_vegalite(ribbon * own)))
    bad = config(config=(; locale=(; compact=(; thousand="k", million="{number}M", billion="{number}B",
        trillion="{number}T", from=10_000))))
    @test_throws ArgumentError to_vegalite(ribbon * bad)
    @test_throws ArgumentError to_vegalite(ribbon * config(config=(; locale=(; compact=(;
        thousand="{number}k", million="{number}M", billion="{number}B", trillion="{number}T")))))
end

# `config(max_sigdigits=N)` reaches every layer that writes an estimate, in both
# drawings of a coloured ribbon, and the runtime's readout and summary through
# `_aov.maxSigdigits`; without it the spec says nothing (decision `0gdrk47`).
@testitem "config(max_sigdigits=…) limits the digits of a figure's intervals" tags=[:tooltips, :translation] begin
    using AlgebraOfVega
    calcs(vl, as) = begin
        out = String[]
        walk(n) = n isa AbstractDict ? (get(n, "as", nothing) == as ? push!(out, n["calculate"]) :
            foreach(((k, v),) -> k == "_aov" || walk(v), n)) : n isa AbstractVector ? foreach(walk, n) : nothing
        walk(vl)
        unique(out)
    end
    limits(vl) = calcs(vl, "__aov_estimate_limit")
    rows = (; d=repeat([1.0, 2, 4], 2), g=repeat(["A", "B"], inner=3), q50=[1.0, 2, 3, 1.5, 2.5, 3.5],
        lo=[0.5, 1.5, 2.5, 1.0, 2.0, 3.0], hi=[1.5, 2.5, 3.5, 2.0, 3.0, 4.0])
    interval = data(rows) * mapping(:q50 => "Change"; y=:d) * pointinterval(bands=[:lo => :hi])
    ribbon = data(rows) * mapping(:d, :q50; color=:g) * lineribbon(bands=[:lo => :hi])
    faceted = data(rows) * mapping(:d, :q50; col=:g) * lineribbon(bands=[:lo => :hi])
    for fig in (interval, ribbon, faceted, ribbon + data((; y=[2.0])) * mapping(:y) * visual(HLines))
        plain, limited = to_vegalite(fig), to_vegalite(fig * config(max_sigdigits=4))
        @test !haskey(plain["_aov"], "maxSigdigits") && !isempty(limits(plain)) && !("4" in limits(plain))
        @test limited["_aov"]["maxSigdigits"] === 4 && limits(limited) == ["4"]
        # The later setting wins, as for every other.
        @test limits(to_vegalite(fig * config(max_sigdigits=4) * config(max_sigdigits=9))) == ["9"]
    end
    alt = to_vegalite(ribbon * config(max_sigdigits=4))["_aov"]["ribbonView"]["alt"]
    @test alt["_aov"]["maxSigdigits"] === 4 && limits(alt) == ["4"]
    stack = to_vegalite(vconcat(interval * config(max_sigdigits=4), interval * config(max_sigdigits=4)))
    @test stack["_aov"]["maxSigdigits"] === 4 && limits(stack) == ["4"]
    # One readout serves the stack, so a limit set on either panel, or the first
    # of two, holds for the tooltips of both.
    for (a, b) in ((config(max_sigdigits=4), config()), (config(), config(max_sigdigits=4)),
            (config(max_sigdigits=4), config(max_sigdigits=9)))
        one = to_vegalite(vconcat(interval * a, interval * b))
        @test one["_aov"]["maxSigdigits"] === 4 && limits(one) == ["4"]
    end
    for bad in (0, 16, -1, true, 2.5, "4", :four, nothing)
        err = try config(max_sigdigits=bad); nothing catch e; e end
        @test err isa ArgumentError && occursin("1 to 15", err.msg) && occursin(repr(bad), err.msg)
    end
    # The word between signed bounds is the locale's, and a plot may set its own.
    own = config(config=(; locale=(; words=(; to="through"))))
    for (fig, word) in ((ribbon, "\" to \""), (ribbon * locale_config(:de), "\" bis \""), (ribbon * own, "\" through \""))
        vl = to_vegalite(fig)
        @test calcs(vl, "__aov_estimate_to") == calcs(vl["_aov"]["ribbonView"]["alt"], "__aov_estimate_to") == [word]
    end
end

# The estimate row's title follows the figure's locale too: it read `mean (95%
# interval)` over German numbers (snag `interval-tooltip-ef8f74e8`). The words are
# `config.locale.words`, beside the units' `compact`; a data column's name,
# shown where the figure states no `probs=`, is never worded. The parts the lowering leaves on the row are gone from the spec.
@testitem "the estimate row's title follows the figure's locale" tags=[:tooltips, :locale] begin
    using AlgebraOfVega
    titles(vl) = begin
        out = String[]
        walk(n) = n isa AbstractDict ? (get(n, "field", nothing) == "__aov_estimate" && push!(out, n["title"]);
            foreach(walk, values(n))) : n isa AbstractVector ? foreach(walk, n) : nothing
        walk(vl)
        unique(out)
    end
    de, en = locale_config(:de), locale_config(:en)
    summ = (; site=["a", "b"], mean=[0.1, 1.0], lo=[-0.9, 0.4], hi=[0.4, 1.7])
    bands(; kw...) = data(summ) * mapping(:mean => "Change"; y=:site) * pointinterval(bands=[:lo => :hi]; kw...)
    renamed(; kw...) = data((; summ.site, q50=summ.mean, summ.lo, summ.hi)) * mapping(:q50 => "Change"; y=:site) *
        pointinterval(bands=[:lo => :hi]; kw...)
    dose = (; d=repeat([1.0, 2, 4], 2), g=repeat(["A", "B"], inner=3), mean=[1.0, 2, 3, 1.5, 2.5, 3.5],
        lo=[0.5, 1.5, 2.5, 1.0, 2.0, 3.0], hi=[1.5, 2.5, 3.5, 2.0, 3.0, 4.0])
    ribbon(; kw...) = data(dose) * mapping(:d, :mean => "Change"; color=:g) * lineribbon(bands=[:lo => :hi]; kw...)
    draws = (; site=repeat(["a", "b"], inner=40), panel=repeat(["p", "q"], 40), v=sin.(1:80))
    raw(analysis) = data(draws) * mapping(:v => "Change"; y=:site, col=:panel) * analysis
    curves = data((; x=repeat(1.0:4, inner=20), y=sin.(1:80))) * mapping(:x, :y => "Change") * lineribbon()
    for (spec, english, german) in (
            (bands(; probs=[0.95], point=:mean), "mean (95% interval)", "Mittelwert (95%-Intervall)"),
            (bands(; probs=[0.9], point=:median), "median (90% interval)", "Median (90%-Intervall)"),
            (bands(; point=:mean), "mean (lo–hi)", "Mittelwert (lo–hi)"),
            # A column called `mean` is a mean without `point=`, not the default median.
            (bands(; probs=[0.95]), "mean (95% interval)", "Mittelwert (95%-Intervall)"),
            (renamed(; probs=[0.95]), "median (95% interval)", "Median (95%-Intervall)"),
            (renamed(), "q50 (lo–hi)", "q50 (lo–hi)"),
            (bands(), "mean (lo–hi)", "mean (lo–hi)"),
            (ribbon(; probs=[0.95], point=:mean), "mean (95% interval)", "Mittelwert (95%-Intervall)"),
            (ribbon(), "mean (lo–hi)", "mean (lo–hi)"),
            (raw(pointinterval()), "median (95% interval)", "Median (95%-Intervall)"),
            (raw(pointinterval(probs=[0.5, 0.8], point=:mean)), "mean (80% interval)", "Mittelwert (80%-Intervall)"),
            (raw(gradient_interval()), "median (95% interval)", "Median (95%-Intervall)"),
            (raw(dotinterval()), "median (95% interval)", "Median (95%-Intervall)"),
            (curves, "median (95% interval)", "Median (95%-Intervall)"),
            (curves + curves, "median (95% interval)", "Median (95%-Intervall)"))
        for (localized, want) in ((spec, english), (spec * en, english), (spec * de, german),
                                  (spec * en * de, german), (spec * de * en, english))
            vl = to_vegalite(localized)
            @test titles(vl) == ["Change: " * want]
            @test !occursin("_aovEstimate", to_json(localized))
        end
    end
    # Both drawings of a coloured ribbon.
    vl = to_vegalite(ribbon(; probs=[0.95], point=:mean) * de)
    @test titles(vl["layer"]) == titles(vl["_aov"]["ribbonView"]["alt"]) == ["Change: Mittelwert (95%-Intervall)"]
    # The statistics are the caption's words.
    texts = plot_texts(:de)
    @test AlgebraOfVega._LOCALE_WORDS[:de]["median"] == texts.median && AlgebraOfVega._LOCALE_WORDS[:de]["mean"] == texts.mean

    # A figure words its own, all or some; a hand-written number locale, whose
    # language AoV cannot tell, stays English.
    stated = bands(; probs=[0.95], point=:mean)
    words(; kw...) = config(config=(; locale=(; words=(; kw...))))
    @test titles(to_vegalite(stated * de * words(; interval="{point}, {width}-KrI"))) == ["Change: Mittelwert, 95%-KrI"]
    @test titles(to_vegalite(stated * words(; mean="average"))) == ["Change: average (95% interval)"]
    number = config(config=(; locale=(; number=AlgebraOfVega._VEGA_LOCALES[:de]["number"])))
    @test titles(to_vegalite(stated * number)) == ["Change: mean (95% interval)"]
    @test_throws ArgumentError to_vegalite(stated * words(; interval="{point} ({widht})"))
    @test_throws ArgumentError to_vegalite(stated * words(; average="average"))
    @test_throws ArgumentError to_vegalite(stated * words(; mean=1))
end
