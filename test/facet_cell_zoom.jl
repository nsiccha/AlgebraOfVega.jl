using TestItemRunner

# A facet with unlinked axes (`config(facet=(; linkxaxes=:none, linkyaxes=:none))`)
# shared one pan/zoom across its cells: Vega-Lite computes the zoom in each cell
# from the cell's own scale, then pushes it to one top-level signal that every
# cell's scale reads, so a wheel over one panel put every panel on that interval,
# far from most panels' data (todo `1savhay`; design decision `1aql22j`: keep the
# facet, and let each cell zoom its own unlinked axes in every such figure). The
# runtime's `_facetCellZoom` and the bare page's `_FACET_CELL_ZOOM_JS` give each
# cell its own signal for the axes it owns.

@testsnippet AoVFacetCellZoomFixtures begin
    using AlgebraOfVega, JSON
    # Panels in different units: a QT interval near 400 ms, coefficients near 0, a third near 4.
    est = (; median=[400.0, 410, 395, 0.1, -0.2, 0.05, 3.0, 5.0, 4.0],
        lo=[380.0, 390, 375, -0.3, -0.5, -0.2, 1.0, 3.0, 2.0],
        hi=[420.0, 430, 415, 0.5, 0.1, 0.3, 5.0, 7.0, 6.0],
        parameter=["a", "b", "c", "d", "e", "f", "g", "h", "i"],
        panel=repeat(["QT", "coef", "other"], inner=3))
    curves = (; x=repeat([1.0, 2, 3], 3), y=[400.0, 410, 395, 0.1, -0.2, 0.05, 3, 5, 4],
        panel=repeat(["QT", "coef", "other"], inner=3))
    unlinked = config(facet=(; linkxaxes=:none, linkyaxes=:none))
    sz = config(width=220, height=110)
    # The todo's clinical-parameter forest: a row facet of interval rows.
    forest = data(est) * mapping(:median; y=:parameter, row=:panel) *
        pointinterval(bands=[:lo => :hi], probs=nothing, point=nothing) * unlinked * sz
    # A column facet of curves: one x for all panels, each panel's own y.
    colfig = data(curves) * mapping(:x, :y; col=:panel) * (visual(Lines) + visual(Scatter)) *
        config(facet=(; linkyaxes=:none)) * sz
    # A wrapped facet whose panels own both axes.
    wrapfig = data((; x=[400.0, 410, 395, 0.1, -0.2, 0.05, 3, 5, 4], y=curves.y, panel=curves.panel)) *
        mapping(:x, :y; layout=:panel) * visual(Scatter) * unlinked * sz
    linkedfig = data(curves) * mapping(:x, :y; col=:panel) * visual(Scatter) * sz
    # Legend zoom on independent panels: P near 1..6, Q ten times larger.
    zrows = [(; x=k * x, y=k * (x + off), g, kind) for (g, off) in (("A", 0.0), ("B", 1.0))
             for (kind, k) in (("P", 1.0), ("Q", 10.0)) for x in 1:5]
    legendfig = data(zrows) * mapping(:x, :y; color=:g, col=:kind) * visual(Scatter) * unlinked * sz *
        config(legend_zoom=true)
end

@testitem "facet cell zoom: the bare page patches figures with an unlinked axis only" setup=[AoVFacetCellZoomFixtures] tags=[:translation, :interactive] begin
    opts(fig) = AlgebraOfVega._standalone_embed_opts(to_vegalite(fig))
    has_cell_zoom(fig) = occursin("aov_cell_zoom", opts(fig))
    @test has_cell_zoom(forest)
    @test has_cell_zoom(colfig)
    @test has_cell_zoom(wrapfig)
    @test !has_cell_zoom(linkedfig)
    # A facet without pan/zoom, and an unfaceted figure whose config unlinks axes.
    @test !occursin("aov_cell_zoom", AlgebraOfVega._standalone_embed_opts(
        to_vegalite(data(curves) * mapping(:x, :y; col=:panel) * visual(Scatter) * unlinked; interactive=false)))
    @test !has_cell_zoom(data(curves) * mapping(:x, :y) * visual(Scatter) * unlinked)
    @test AlgebraOfVega._unlinks_axes(to_vegalite(colfig))
    @test !AlgebraOfVega._unlinks_axes(to_vegalite(linkedfig))
    # The patch runs after the clip, whose expressions it points at the cells' signals:
    # it is the outer call, `(cell zoom)((clip)(…))`, so it comes first in the text.
    o = opts(colfig)
    @test occursin("($(AlgebraOfVega._FACET_CELL_ZOOM_JS))(($(AlgebraOfVega._PAN_ZOOM_CLIP_JS))(", o)
    # The runtime runs the same patch after its clip (LOCKSTEP `_facetCellZoom`),
    # once each. Other patches may run in between (the map's wheel patch,
    # 0.2.142, does), so the pin is the order, not the adjacency.
    runtime = read(joinpath(pkgdir(AlgebraOfVega), "vendor", "aov-runtime.js"), String)
    clip, cell = "self._panZoomClip(vg);", "self._facetCellZoom(vg);"
    @test count(clip, runtime) == 1 && count(cell, runtime) == 1
    @test first(findfirst(clip, runtime)) < first(findfirst(cell, runtime))
end

@testitem "facet cell zoom: each panel zooms its own unlinked axes in the browser" setup=[AoVFacetCellZoomFixtures] tags=[:regression, :browser, :interactive] begin
    using HTMX, HTMXObjects
    @test !isnothing(Base.get_extension(AlgebraOfVega, :AlgebraOfVegaHTMXObjectsExt))
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-facet-cell-zoom-") do dir
            capture = "<script>window.AOV_ERRORS = []; ['error', 'warn'].forEach(k => { const o = console[k]; " *
                "console[k] = function () { window.AOV_ERRORS.push(k + ': ' + [...arguments].map(String).join(' ')); " *
                "return o.apply(console, arguments); }; });</script>"
            # The bare embed draws through vega-embed directly; the page hands
            # its view to the driver (`window.aovBareViews`).
            bare_capture = "<script>(function () { var embed = window.vegaEmbed; window.aovBareViews = {}; " *
                "window.vegaEmbed = function (el, spec, opts) { return embed(el, spec, opts).then(function (r) { " *
                "window.aovBareViews[String(el).replace('#', '')] = r.view; return r; }); }; })();</script>"
            bare = replace(to_html(wrapfig; id="fc-bare"), r"<script [^>]*\bsrc=[^>]*></script>" => "")
            page = join(html(p) for p in (vdraw(forest; id="fc-forest"), vdraw(colfig; id="fc-col"),
                vdraw(wrapfig; id="fc-wrap"), vdraw(linkedfig; id="fc-linked"), vdraw(legendfig; id="fc-legend")))
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "facet_cell_zoom.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * capture * head *
                "<body style='margin:0'><div style='width:900px'>" * page * bare_capture * bare *
                "</div><script>" * driver * "</script></body>")
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,2600
                --virtual-time-budget=40000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                stderr=joinpath(dir, "chrome.log")), String)
            result = match(r"<pre id=\"aov-facet-cell-zoom-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 80
                @test isempty(report["failures"])
                @info "facet cell zoom browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
                isempty(report["failures"]) || println(JSON.json(get(report, "samples", nothing)))
            end
        end
    end
end
