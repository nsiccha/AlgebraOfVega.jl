# Large estimates in a hover are written in the unit of their largest number,
# as HTMXObjects' `format_interval` writes them in a table: `2,24 Mio.
# (1,96–2,55 Mio.)` (todo `0qd62tu`, after HTMXObjects todo `0d6os6z` and the
# user's decision `028wwxo` there). The words are AoV's own copy
# (`_COMPACT_WORDS` in src/locales.jl, `_COMPACT_EN` in vendor/aov-runtime.js),
# since AoV's core does not load HTMXObjects; these items keep the copies and
# the arithmetic in step with HTMXObjects.

@testitem "the compact unit words are HTMXObjects' table texts" tags=[:tooltips, :locale] begin
    using AlgebraOfVega, HTMXObjects
    for lang in (:en, :de)
        t, words = table_texts(lang), AlgebraOfVega._COMPACT_WORDS[lang]
        @test words["thousand"] == t.compact_thousand
        @test words["million"] == t.compact_million
        @test words["billion"] == t.compact_billion
        @test words["trillion"] == t.compact_trillion
        @test words["from"] == t.compact_from
        @test sort(collect(keys(words))) == ["billion", "from", "million", "thousand", "trillion"]
        # The word between bounds of which one is negative.
        @test t.interval_signed == "{estimate} ({lower} $(AlgebraOfVega._LOCALE_WORDS[lang]["to"]) {upper})"
    end
    # The runtime's English words, used without a locale (`_compactWords`).
    js = read(joinpath(pkgdir(AlgebraOfVega), "vendor", "aov-runtime.js"), String)
    m = match(r"_COMPACT_EN: \{thousand: '([^']*)', million: '([^']*)', billion: '([^']*)', trillion: '([^']*)', from: (\d+)\}", js)
    @test !isnothing(m)
    en = AlgebraOfVega._COMPACT_WORDS[:en]
    @test !isnothing(m) && collect(m.captures) == [en["thousand"], en["million"], en["billion"], en["trillion"], string(en["from"])]
end

# The tooltip row (a Vega expression) and the readout (`_readoutText`) against
# `format_interval` over magnitudes from 10⁻³ to 10¹³, in English and German.
# Outside this grid the two differ on purpose or by an older choice: the minus of
# English numbers (AoV writes `−5 (−8 to −2)`, HTMXObjects `-5 (-8 to -2)`), the
# range word of a negative bound that reads 0 (`3 (0 to 40)`, HTMXObjects `3 (0–40)`),
# an infinite bound and a number below 10⁻⁴ or from 10¹⁵ up (AoV in full,
# HTMXObjects `∞` and powers of ten), and decimal halves in an interval whose width
# sets the digits (AoV rounds the binary value there).
#
# Where no width sets the digits, both keep three significant digits and every
# whole unit (HTMXObjects from 0.1.297 on, todo `02287ax`): an estimate whose
# bounds are missing, below 10,000, and the three numbers of an interval of zero
# width at any size. The rows take decimal halves on purpose: 12.35 is stored as
# 12.3499… and reads `12.4`. A number the rounding changed keeps its zeros, and
# one that three digits state exactly stays short (HTMXObjects from 0.1.300 on,
# todo `130ihen`): 1.0004 is `1.00` and 7 is `7`. A sum such as 0.1 + 0.2, off
# 0.3 by rounding error only, counts as exact and is `0.3`.
#
# A positive interval whose width would write its lower bound or its estimate as
# 0 is written as `format_interval(…; log = true)` writes it (snag
# `interval-cell-lo-76c209cc`), decimal halves and powers of ten included. A
# number locale without unit words writes it in full, as `compact = false` does.
#
# An interval narrower than 1/100,000 of its largest number is written as with
# `max_sigdigits = 4`, and every interval of a figure with `config(max_sigdigits=N)`
# as with that (snag `writing-an-inter-15b276a5`, decision `0gdrk47`).
@testitem "hover estimates are written as format_interval writes them" setup=[AoVChrome] tags=[:tooltips, :browser, :locale] begin
    using AlgebraOfVega, JSON, HTMXObjects
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        # A width a fifth of the estimate, a carry to the next unit, a wide
        # interval, a narrow one, and widths of a few hundredths and thousandths.
        shapes = ((2.237982, 1.961148, 2.547167), (9.987, 9.912, 9.996), (4.1, 1.3, 8.7),
            (1.234, 1.1, 1.38), (5.55, 5.49, 5.62), (3.14159, 3.14101, 3.14222))
        rows = [(site="g$(k)_$i", q50=a * 10.0^k, q025=b * 10.0^k, q975=c * 10.0^k)
            for k in -3:13 for (i, (a, b, c)) in enumerate(shapes)]
        # Estimates whose bounds are missing, from 10,000 on (decision
        # `0n8bisj`): two significant digits in the unit, carries into the next
        # digit (9,996,000 is 10M) and the next unit (999,700 is 1.0M). Each is the
        # decimal itself: 9.995 * 10.0^5 is 999499.9999999999, which HTMXObjects
        # rounds as 999,500 from 0.1.365 on and AoV as it stands.
        mants = (1.437, 2.243517, 9.996, 9.9997, 9.4, 1.0, 5.55, 2.63456, 7.64, 9.995)
        append!(rows, [(site="l$(k)_$i", q50=parse(Float64, "$(m)e$k"), q025=NaN, q975=NaN)
            for k in 4:13 for (i, m) in enumerate(mants)])
        append!(rows, [(site="l_$i", q50=x, q025=NaN, q975=NaN)
            for (i, x) in enumerate((9996.0, 9999.7, 999_700.0, 999_400.0, 99_960.0, 9_996_000.0))])
        # Below 10,000, at three significant digits and every whole unit.
        short = (12.3456, 0.0912345678, 65.89553420425894, 4490.304, 1234.5678, 0.4096, 0.1, 7.0, 42.0, 150.0,
            1234.0, 999.7, 999.4, 99.96, 99.94, 9.996, 0.9996, 100.5, 9940.5, 0.000123456, 0.0, 12.35, 1.005, 0.285,
            2.675, 45.65, 1234.5, 8.125)
        append!(rows, [(site="s_$i", q50=x, q025=NaN, q975=NaN) for (i, x) in enumerate(short)])
        # Just off a number with fewer digits, by a rounding or by rounding error.
        near = (1.0004, 12.04, 0.99996, 0.0400004, 99.6, 0.1 + 0.2, 2.5000000000000004, 12.5, 1.0000000000004)
        append!(rows, [(site="k_$i", q50=x, q025=NaN, q975=NaN) for (i, x) in enumerate(near)])
        append!(rows, [(site="kz_$i", q50=x, q025=x, q975=x) for (i, x) in enumerate((near..., 20_004.0, 20_000.0, 1_500_400.0))])
        # An interval of zero width, or one that is only rounding error.
        flat = (short..., 22430.123, 12350.0, 263_500.0, 999_700.0, 999_400.0, 9996.0, 9994.0, 1_437_000.0, 2_243_517.0, 4.49e10, 3.21987e13)
        append!(rows, [(site="z_$i", q50=x, q025=x, q975=x) for (i, x) in enumerate(flat)])
        append!(rows, [(site="e_$i", q50=x, q025=x, q975=nextfloat(x, 3)) for (i, x) in enumerate((65.89553420425894, 22430.123))])
        # The mean of draws whose quantiles are equal lies outside them.
        append!(rows, [(site="m_$i", q50=a, q025=b, q975=b) for (i, (a, b)) in
            enumerate(((0.00312, 0.0), (22430.123, 500.0), (3.14159, 22430.123), (9996.0, 1.0)))])
        # Positive intervals with a false zero: the reported ones, then wide ones of
        # every size, with bounds below 10⁻⁴, and narrow ones too small for ten
        # decimals.
        wide = [(12.4, 0.0988, 536.0), (1720.0, 77.6, 71900.0), (82.0, 2.72, 1517.0), (341.0, 13.7, 5679.0),
            (0.5, 0.02, 40.0), (0.2, 0.02, 40.0), (0.35, 0.025, 45.0), (1720.0, 0.05, 71900.0), (0.2, 9.4e-5, 40.0),
            (0.2, 9.6e-5, 40.0), (2.0e5, 4.0, 950_000.0), (9600.0, 3.0, 9600.0), (1.0e-5, 5.0e-7, 2.0e-5),
            (3.1e-12, 3.0e-12, 3.8e-12), (3.0e-161, 2.0e-161, 8.0e-161)]
        append!(wide, [(0.36 * 10.0^k, a * 10.0^k, b * 10.0^k) for k in -9:10 for (a, b) in ((0.016, 8.6), (0.0042, 37.0))])
        append!(rows, [(site="w_$i", q50=a, q025=b, q975=c) for (i, (a, b, c)) in enumerate(wide)])
        # Decimal halves round up at every size. HTMXObjects 0.1.363 rounds a few
        # down (3.5e-5 to 3·10⁻⁵: its scaling falls just below the half), so each
        # is compared with the text of the numbers rounded up.
        decimals(ms, k) = Tuple(parse(Float64, "$(m)e$k") for m in ms)
        halves = Dict("h_$k" => decimals((4, 0.2, 90), k) for k in -9:10)
        append!(rows, [(; site="h_$k", zip((:q50, :q025, :q975), decimals((3.5, 0.15, 85), k))...) for k in -9:10])
        # Widths a millionth of the numbers, with a carry to a further digit and the
        # next unit, and intervals with a negative bound.
        append!(rows, [(site="n$(k)_$i", q50=a * 10.0^k, q025=b * 10.0^k, q975=c * 10.0^k) for k in -3:13
            for (i, (a, b, c)) in enumerate(((1.0, 1.0, 1.000001), (2.237982, 2.237981, 2.237984), (9.9996, 9.999597, 9.999603)))])
        append!(rows, [(site="v$(k)_$i", q50=a * 10.0^k, q025=b * 10.0^k, q975=c * 10.0^k) for k in -3:13
            for (i, (a, b, c)) in enumerate(((-3.2, -9.7, 2.1), (-5.13, -8.27, -2.38), (-3.0, -3.000002, -3.0)))])
        grid = data((; site=getindex.(rows, :site), q50=getindex.(rows, :q50), q025=getindex.(rows, :q025),
                q975=getindex.(rows, :q975))) *
            mapping(:q50 => "Value"; y=:site) * pointinterval(bands=[:q025 => :q975]) * config(width=300, height=2600)
        mktempdir(prefix="kb-compact-numbers-") do dir
            # English numbers with no unit words: every number in full.
            full = config(config=(; locale=(; number=AlgebraOfVega._VEGA_LOCALES[:en]["number"])))
            page = [vdraw(grid; id="cn-en"), vdraw(grid * locale_config(:de); id="cn-de"), vdraw(grid * full; id="cn-full"),
                vdraw(grid * locale_config(:de) * config(max_sigdigits=4); id="cn-four"), vdraw(grid * config(max_sigdigits=3); id="cn-three")]
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = """
            (async function () {
                const out = {};
                for (const id of ['cn-en', 'cn-de', 'cn-full', 'cn-four', 'cn-three']) {
                    for (let i = 0; i < 500 && !(AoV.views[id] && !AoV._inFlight[id]); i++) await new Promise(r => setTimeout(r, 10));
                    const view = AoV.views[id], words = AoV._compactWords(AoV._cur[id].spec), form = AoV._intervalForm(AoV._cur[id].spec), got = {};
                    (function walk(it) {
                        const d = it.datum;
                        if (d && d.__aov_estimate !== undefined && d.site !== undefined)
                            got[d.site] = [d.__aov_estimate, AoV._readoutText(view, d.q025 === null || d.q025 === undefined || isNaN(d.q025) ?
                                {median: d.q50, lo: null, hi: null, banded: true} : {median: d.q50, lo: d.q025, hi: d.q975}, words, form)];
                        (it.items || []).forEach(walk);
                    })(view.scenegraph().root);
                    out[id] = got;
                }
                const pre = document.createElement('pre'); pre.id = 'aov-compact-numbers';
                pre.textContent = JSON.stringify(out); document.body.appendChild(pre);
            })();
            """
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body style='width:800px'>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,2200
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-compact-numbers\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                r = JSON.parse(replace(result[1], "&quot;" => "\"", "&nbsp;" => "\u00a0", "&amp;" => "&"))
                for (id, lang, compact, limit) in (("cn-en", :en, true, nothing), ("cn-de", :de, true, nothing), ("cn-full", :en, false, nothing),
                        ("cn-four", :de, true, 4), ("cn-three", :en, true, 3))
                    @test length(r[id]) == length(rows)
                    by_size(row) = startswith(row.site, "w_") || haskey(halves, row.site)
                    # Four digits for a negligible width; none for a lone estimate.
                    narrow(row) = startswith(row.site, "n") || startswith(row.site, "v") && endswith(row.site, "_3")
                    most(row) = isnan(row.q025) ? nothing : isnothing(limit) && narrow(row) ? 4 : limit
                    misses = [(row.site, get(r[id], row.site, nothing), want) for row in rows
                        if compact || by_size(row)
                        for want in (replace(format_interval(get(halves, row.site, (row.q50, row.q025, row.q975))...;
                            texts=table_texts(lang), compact, log=by_size(row),
                            max_sigdigits=most(row)), "-" => "−"),)
                        if get(r[id], row.site, nothing) != [want, want]]
                    isempty(misses) || @info "hover texts unlike format_interval" id misses
                    @test isempty(misses)
                end
                # The reference: UebernachtungsPrognose's August 2027.
                @test r["cn-de"]["g6_1"] == fill("2,24 Mio. (1,96–2,55 Mio.)", 2)
                @test r["cn-en"]["g6_1"] == fill("2.24M (1.96–2.55M)", 2)
                # The reported intervals, in full, in English units and in German.
                for (site, full, en, de) in (("w_1", "10 (0.1–500)", "10 (0.1–500)", "10 (0,1–500)"),
                        ("w_2", "2,000 (80–70,000)", "2k (0.08–70k)", "2\u00a0Tsd. (0,08–70\u00a0Tsd.)"),
                        ("w_3", "80 (3–2,000)", "80 (3–2,000)", "80 (3–2.000)"),
                        ("w_6", "0.2 (0.02–40)", "0.2 (0.02–40)", "0,2 (0,02–40)"),
                        ("w_14", "3.1·10⁻¹² (3·10⁻¹²–3.8·10⁻¹²)", "3.1·10⁻¹² (3·10⁻¹²–3.8·10⁻¹²)", "3,1·10⁻¹² (3·10⁻¹²–3,8·10⁻¹²)"))
                    @test r["cn-full"][site] == fill(full, 2)
                    @test r["cn-en"][site] == fill(en, 2)
                    @test r["cn-de"][site] == fill(de, 2)
                end
                # The values of todo `02287ax`, and 12.35 and 1.005 (decimal halves).
                for (site, en, de) in (("s_1", "12.3", "12,3"), ("s_2", "0.0912", "0,0912"), ("s_3", "65.9", "65,9"),
                        ("s_4", "4,490", "4.490"), ("s_5", "1,235", "1.235"), ("s_22", "12.4", "12,4"), ("s_23", "1.01", "1,01"),
                        ("z_3", "65.9 (65.9–65.9)", "65,9 (65,9–65,9)"), ("z_29", "22.4k (22.4–22.4k)", "22,4\u00a0Tsd. (22,4–22,4\u00a0Tsd.)"),
                        ("m_1", "0.00312 (0–0)", "0,00312 (0–0)"),
                        # The values of todo `130ihen`: zeros where the rounding changed the number.
                        ("s_6", "0.410", "0,410"), ("s_7", "0.1", "0,1"), ("s_8", "7", "7"), ("s_16", "10.0", "10,0"),
                        ("s_17", "1.00", "1,00"), ("k_1", "1.00", "1,00"), ("k_2", "12.0", "12,0"), ("k_6", "0.3", "0,3"),
                        ("k_8", "12.5", "12,5"), ("z_17", "1.00 (1.00–1.00)", "1,00 (1,00–1,00)"),
                        ("z_32", "1.00M (1.00–1.00M)", "1,00\u00a0Mio. (1,00–1,00\u00a0Mio.)"),
                        ("z_34", "10.0k (10.0–10.0k)", "10,0\u00a0Tsd. (10,0–10,0\u00a0Tsd.)"),
                        ("m_4", "10.0k (0.001–0.001k)", "10,0\u00a0Tsd. (0,001–0,001\u00a0Tsd.)"))
                    @test r["cn-en"][site] == fill(en, 2)
                    @test r["cn-de"][site] == fill(de, 2)
                end
            end
        end
    end
end
