using TestItemRunner

# A `cell_charts` column whose cells share a continuous x draws that axis once,
# at the bottom of the column's header cell, on the cells' scale and aligned with
# their plot area, so the in-row charts can be read off (decision 0qrccve, prong
# `cell-axis`). Before, the cells compared rows but showed no values at all.
@testitem "cell charts: the shared x axis in the column header" setup=[AoVChrome] tags=[:cells, :browser] begin
    using AlgebraOfVega, HTMXObjects, HTMX, JSON
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)
    sites = ["a", "b", "c"]
    est = (; site=sites, q50=[0.1, 1.0, -0.4], q025=[-0.9, 0.4, -1.2], q975=[0.4, 1.7, 0.3])
    interval(; kw...) = cell_charts(data(est) * mapping(:q50 => "Change"; layout=:site) *
        pointinterval(bands=[:q025 => :q975]) * config(width=240, height=20); kw...)
    @test interval().column.vl["_aov"]["cells"]["axis"] === true
    @test interval(axis=false).column.vl["_aov"]["cells"]["axis"] === false

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        with_axis, without = interval(id="with-axis"), interval(id="without-axis", axis=false)
        header = interval(id="header-axis")
        classes = ["s", "m", "l"]
        bars = cell_charts(data((; site=repeat(sites, inner=3), k=repeat(classes, 3), n=collect(1.0:9))) *
            mapping(:k => sorter(classes), :n; layout=:site) * visual(BarPlot); id="bars")
        table(id, cells; row_header=false) = h.div(; id)(sortable_table(["Site", "Change", "Note"],
            [h.tr(; id="$id-$s")(h.td(s), cells[s], h.td("x")) for s in sites]; row_header))
        page = [table("t-axis", with_axis), table("t-none", without), table("t-bars", bars),
            table("t-header", header; row_header=2)]
        driver = """
        (async function () {
            const out = {};
            const pause = () => new Promise(r => setTimeout(r, 20));
            for (let i = 0; i < 300 && !(AoV._cellAxes && AoV._cellAxes.size); i++) await pause();
            for (let i = 0; i < 20; i++) await pause();
            const axes = id => [...document.querySelectorAll('#' + id + ' .aov-cell-axis')];
            out.counts = ['t-axis', 't-none', 't-bars', 't-header'].map(id => axes(id).length);
            for (const id of ['t-axis', 't-header']) {
                const holder = axes(id)[0];
                if (!holder) continue;
                const result = out[id] = {};
                const th = holder.closest('th');
                result.column = [...th.parentElement.cells].indexOf(th);
                // The header's text as the table's CSV export reads it (text nodes only).
                result.name = (function text(n) { let s = ''; n.childNodes.forEach(c => s += c.nodeType === 3 ? c.nodeValue : text(c)); return s; })(th).trim();
                const axisView = AoV._cellAxes.get(th).view;
                const el = document.querySelector('#' + id + ' span.aov-cell');
                result.rowHeader = el.closest('td, th').matches('th[scope="row"]');
                const cellView = AoV._cellViews.get(el).view;
                const at = (view, box, v) => box.getBoundingClientRect().left + view.origin()[0] + view.scale('x')(v);
                result.offsets = [0, 1].map(v => at(axisView, axisView.container(), v) - at(cellView, cellView.container(), v));
                result.below = holder.getBoundingClientRect().bottom <= th.getBoundingClientRect().bottom + 0.5 &&
                    holder.getBoundingClientRect().top >= th.getBoundingClientRect().top;
            }
            const pre = document.createElement('pre'); pre.id = 'aov-cell-axis';
            pre.textContent = JSON.stringify(out); document.body.appendChild(pre);
        })();
        """
        mktempdir(prefix="kb-aov-cell-axis-") do dir
            head = join(html(n) for n in vega_head(; source=:inline))
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body style='width:800px'>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,900
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            m = match(r"<pre id=\"aov-cell-axis\">([^<]*)</pre>", output)
            @test !isnothing(m)
            if !isnothing(m)
                r = JSON.parse(replace(m[1], "&quot;" => "\"", "&amp;" => "&"))
                @info "cell axis" r
                # One axis, over the interval column; none when turned off or for categories.
                @test r["counts"] == [1, 0, 0, 1]
                for id in ("t-axis", "t-header")
                    result = r[id]
                    @test result["rowHeader"] == (id == "t-header")
                    @test result["column"] == 1 && result["below"] === true
                    # Its ticks sit where the cells draw those values.
                    @test all(d -> abs(d) <= 1, result["offsets"])
                    # The header's own text (sorting, CSV) is unchanged: a canvas has none.
                    @test result["name"] == "Change"
                end
            end
        end
    end
end
