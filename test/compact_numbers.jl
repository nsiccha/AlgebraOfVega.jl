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
# Outside this grid the two differ on purpose or by an older choice: a negative
# bound (AoV writes `−5 (−8 – −2)`, HTMXObjects `-5 (-8 to -2)` in English and
# `−5 (−8 bis −2)` in German), a width of zero (AoV two decimals), an infinite
# bound and a number below 10⁻⁴ or from 10¹⁶ up (AoV in full, HTMXObjects `∞`
# and powers of ten), and decimal halves (AoV rounds the binary value). An
# estimate whose bounds are missing is compared from 10,000 on, where both write
# it in its unit; below, AoV keeps four significant digits where HTMXObjects
# writes every digit, and from 10¹⁵ AoV's four digits where it writes all.
@testitem "hover estimates are written as format_interval writes them" tags=[:tooltips, :browser, :locale] begin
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
        # digit (9,996,000 is 10M) and the next unit (999,700 is 1.0M).
        mants = (1.437, 2.243517, 9.996, 9.9997, 9.4, 1.0, 5.55, 2.63456, 7.64, 9.995)
        append!(rows, [(site="l$(k)_$i", q50=m * 10.0^k, q025=NaN, q975=NaN)
            for k in 4:13 for (i, m) in enumerate(mants)])
        append!(rows, [(site="l_$i", q50=x, q025=NaN, q975=NaN)
            for (i, x) in enumerate((9996.0, 9999.7, 999_700.0, 999_400.0, 99_960.0, 9_996_000.0))])
        grid = data((; site=getindex.(rows, :site), q50=getindex.(rows, :q50), q025=getindex.(rows, :q025),
                q975=getindex.(rows, :q975))) *
            mapping(:q50 => "Value"; y=:site) * pointinterval(bands=[:q025 => :q975]) * config(width=300, height=1400)
        mktempdir(prefix="kb-compact-numbers-") do dir
            page = [vdraw(grid; id="cn-en"), vdraw(grid * locale_config(:de); id="cn-de")]
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = """
            (async function () {
                const out = {};
                for (const id of ['cn-en', 'cn-de']) {
                    for (let i = 0; i < 500 && !(AoV.views[id] && !AoV._inFlight[id]); i++) await new Promise(r => setTimeout(r, 10));
                    const view = AoV.views[id], words = AoV._compactWords(AoV._cur[id].spec), got = {};
                    (function walk(it) {
                        const d = it.datum;
                        if (d && d.__aov_estimate !== undefined && d.site !== undefined)
                            got[d.site] = [d.__aov_estimate, AoV._readoutText(view, d.q025 === null || d.q025 === undefined || isNaN(d.q025) ?
                                {median: d.q50, lo: null, hi: null, banded: true} : {median: d.q50, lo: d.q025, hi: d.q975}, words)];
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
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,2200
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                stderr=joinpath(dir, "chrome.log")), String)
            result = match(r"<pre id=\"aov-compact-numbers\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                r = JSON.parse(replace(result[1], "&quot;" => "\"", "&nbsp;" => "\u00a0", "&amp;" => "&"))
                for (id, lang) in ("cn-en" => :en, "cn-de" => :de)
                    @test length(r[id]) == length(rows)
                    misses = [(row.site, get(r[id], row.site, nothing), want) for row in rows
                        for want in (format_interval(row.q50, row.q025, row.q975; texts=table_texts(lang)),)
                        if get(r[id], row.site, nothing) != [want, want]]
                    isempty(misses) || @info "hover texts unlike format_interval" id misses
                    @test isempty(misses)
                end
                # The reference: UebernachtungsPrognose's August 2027.
                @test r["cn-de"]["g6_1"] == fill("2,24 Mio. (1,96–2,55 Mio.)", 2)
                @test r["cn-en"]["g6_1"] == fill("2.24M (1.96–2.55M)", 2)
            end
        end
    end
end
