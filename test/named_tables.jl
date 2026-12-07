# Tables a page fills by name: `data(table; name)` (snag `aov-figure-table-ddcf1230`,
# design decision `06ko147`). A static page draws its figures with typed-empty
# tables and fills each one in the browser with `AoV.updateData(id, rows, name)`;
# the name is what the page addresses, so it must land on every copy of that
# table in the lowered Vega-Lite and on nothing else. See src/named_tables.jl.

@testsnippet AoVNamedTablesFixtures begin
    using AlgebraOfVega
    const JSON = AlgebraOfVega.JSON
    html(x) = sprint(show, MIME"text/html"(), x)
    # Every inline data object of a lowered spec, by its path (`layer.1.data`),
    # the ribbon view's other drawing (`_aov`) left out.
    function inline_data(x, path=String[], out=Dict{String,Any}())
        if x isa AbstractDict
            for (k, v) in x
                k in ("_aov", "_aovSummary") && continue
                if k == "data" && v isa AbstractDict
                    out[join([path; "data"], ".")] = v
                else
                    inline_data(v, [path; string(k)], out)
                end
            end
        elseif x isa AbstractVector
            for (i, v) in pairs(x)
                inline_data(v, [path; string(i - 1)], out)
            end
        end
        out
    end
    names_of(vl) = Dict(p => get(d, "name", nothing) for (p, d) in inline_data(vl))
    # The reporter's training figure: a loss curve and labelled transitions,
    # typed-empty until the page sends rows (or with rows, for the checks
    # that what is drawn does not change).
    losses(n=0) = (; step=collect(Float64, 1:n), loss=[3.0 / i for i in 1:n])
    events(n=0) = (; transition=collect(Float64, 1:n) .+ 0.5, event=["phase $i" for i in 1:n])
    loss_figure(l, e; ln="losses", en="events") =
        data(l; name=ln) * mapping(:step, :loss) * visual(Lines) +
        data(e; name=en) * mapping(:transition; text=:event) * visual(VLines; color=:ink)
    # The reporter's stack: seven tables in four panels, each its own name.
    stack(; empty=true) = let n = empty ? 0 : 3, r = collect(Float64, 1:n)
        vconcat(
            data((; bx=r, lo=r .- 1, hi=r .+ 1); name="band") * mapping(:bx, :lo, :hi) * visual(Band) +
                data((; mx=r, m=r); name="mean") * mapping(:mx, :m) * visual(Lines) +
                data((; at=r[1:min(n, 1)]); name="marks") * mapping(:at) * visual(VLines),
            data((; it=r, v=2 .* r); name="trace") * mapping(:it, :v) * visual(Lines) +
                data((; level=r[1:min(n, 1)]); name="level") * mapping(:level) * visual(HLines),
            data((; ax=r, a=r ./ 4); name="accept") * mapping(:ax, :a) * visual(Lines),
            data((; kx=r, count=r .* 10); name="counts") * mapping(:kx, :count) * visual(BarPlot))
    end
    # The message an expression throws.
    thrown(f) = try f(); nothing catch e; sprint(showerror, e) end
end

@testitem "data(table; name): the name lands on every copy of the table, and only there" setup=[AoVNamedTablesFixtures] tags=[:unit, :named_tables] begin
    import Tables
    # The training figure: the loss table at the top, the transitions on both
    # the rule and the label layer of the labelled VLines.
    for (l, e) in ((losses(), events()), (losses(4), events(2)))
        vl = to_vegalite(loss_figure(l, e))
        @test names_of(vl) == Dict("data" => "losses", "layer.1.data" => "events", "layer.2.data" => "events")
        @test length(vl["data"]["values"]) == length(l.step)
        @test length(vl["layer"][2]["data"]["values"]) == length(e.event)
    end
    # The name changes nothing else: the same figure unnamed lowers to the
    # same spec without the names.
    for (l, e) in ((losses(), events()), (losses(4), events(2)))
        named = to_vegalite(loss_figure(l, e))
        foreach(d -> delete!(d, "name"), values(inline_data(named)))
        @test JSON.json(named) == JSON.json(to_vegalite(
            data(l) * mapping(:step, :loss) * visual(Lines) +
            data(e) * mapping(:transition; text=:event) * visual(VLines; color=:ink)))
    end
    # A figure without names carries none.
    @test all(isnothing, values(names_of(to_vegalite(
        data(losses(3)) * mapping(:step, :loss) * visual(Lines) +
        data(events(1)) * mapping(:transition; text=:event) * visual(VLines)))))

    # The stack: each panel's tables keep their names, typed-empty or not.
    want = Dict("vconcat.0.data" => "band", "vconcat.0.layer.1.data" => "mean", "vconcat.0.layer.2.data" => "marks",
        "vconcat.1.data" => "trace", "vconcat.1.layer.1.data" => "level", "vconcat.2.data" => "accept",
        "vconcat.3.data" => "counts")
    @test names_of(to_vegalite(stack())) == want
    @test names_of(to_vegalite(stack(; empty=false))) == want

    # One table drawn by two layers is hoisted once, under its name; so is a
    # faceted figure's one table, and an analysis that draws the rows as given.
    pts = (; x=[1.0, 2.0, 3.0], y=[2.0, 1.0, 3.0], g=["a", "b", "a"])
    for spec in (data(pts; name="pts") * mapping(:x, :y) * (visual(Scatter) + visual(Lines)),
                 data(pts; name="pts") * mapping(:x, :y; col=:g) * (visual(Scatter) + visual(Lines)),
                 data(pts; name="pts") * mapping(:x, :y) * (visual(Scatter) + linear()))
        n = names_of(to_vegalite(spec))
        @test n["data"] == "pts"
        @test all(v -> v in ("pts", nothing), values(n))
        @test count(==("pts"), values(n)) == 1
    end
    # Read from an address: the address and the name.
    d = to_vegalite(data(by_url(pts, "/pts.json"); name="pts") * mapping(:x, :y) * visual(Scatter))["data"]
    @test d["url"] == "/pts.json" && d["name"] == "pts" && !haskey(d, "values")

    # `vdata` and a Symbol name; the named table is still the table.
    @test to_vegalite(vdata(pts; name=:pts) * mapping(:x, :y) * visual(Scatter))["data"]["name"] == "pts"
    t = AlgebraOfVega.extract_data(data(pts; name="pts"))
    @test Tables.istable(t) && collect(Tables.columnnames(t)) == [:x, :y, :g]
    @test Tables.getcolumn(t, :y) == pts.y && length(Tables.rowtable(t)) == 3

    # The page form: the embedded spec carries the names, and `update_data`
    # addresses one table.
    node = html(to_node(loss_figure(losses(), events()); id="nt-node"))
    @test names_of(embedded_spec(node, "nt-node")) ==
        Dict("data" => "losses", "layer.1.data" => "events", "layer.2.data" => "events")
    @test occursin("AoV.updateData('nt-node', ", html(update_data("nt-node", losses(2); name="losses"))) &&
          occursin(", 'losses');", html(update_data("nt-node", losses(2); name="losses")))
end

@testitem "data(table; name): a name a page can address" setup=[AoVNamedTablesFixtures] tags=[:unit, :named_tables] begin
    t = (; x=[1.0])
    # It lands in the page's script as a quoted string and beside the
    # dataset names Vega-Lite and AoV give tables themselves.
    for bad in ("", "1st", "a'b", "a b", "a.b", "losses\\", "source_0", "source_12", "data_3", "aov_bound", "aov_x")
        msg = thrown(() -> data(t; name=bad))
        @test !isnothing(msg) && startswith(msg, "ArgumentError: data(table; name)")
    end
    @test occursin("must be a string", something(thrown(() -> data(t; name=3)), ""))
    for good in ("losses", "Loss_2", "events-by-step", "source", "sources_0", "data")
        @test to_vegalite(data(t; name=good) * mapping(:x) * visual(VLines))["data"]["name"] == good
    end
    @test occursin("pregrouped input has no table", something(thrown(() -> data(AlgebraOfVega.Pregrouped(); name="p")), ""))
end

@testitem "data(table; name): figures whose drawn rows are not the table's are refused" setup=[AoVNamedTablesFixtures] tags=[:unit, :named_tables] begin
    draws = (; g=["a", "a", "b", "b"], v=[1.0, 2.0, 3.0, 4.0], x=[1.0, 2.0, 1.0, 2.0])
    bands = (; x=[1.0, 2.0], m=[1.0, 2.0], lo=[0.5, 1.5], hi=[1.5, 2.5])
    # Each: the figure, and the words that say what computes its rows.
    for (spec, what) in (
            (data(draws; name="draws") * mapping(:v; y=:g) * pointinterval(), "pointinterval"),
            (data(draws; name="draws") * mapping(:x, :v) * lineribbon(), "lineribbon"),
            (data(bands; name="draws") * mapping(:x, :m) * lineribbon(bands=[:lo => :hi]), "lineribbon(bands=…)"),
            (data(draws; name="draws") * mapping(:v; y=:g) * AlgebraOfVega.density(), "density()"),
            (data(draws; name="draws") * mapping(:v; col=:g) * AlgebraOfVega.density(), "faceted density()"))
        msg = thrown(() -> to_vegalite(spec))
        @test !isnothing(msg) && occursin(what, msg) && occursin("named \"draws\"", msg) &&
              occursin("update_spec", msg)
    end
    # The channel picker rebuilds every layer's rows in Julia.
    msg = thrown(() -> to_vegalite(data(draws; name="draws") * mapping(:x, :v; color=:g) * visual(Lines);
        auto_remap=(; dims=["g" => "Group"])))
    @test !isnothing(msg) && occursin("channel picker", msg) && occursin("named \"draws\"", msg)
    # A faceted figure merges its layers' tables into one dataset; one named
    # table drawn by every layer is the facet's data (above).
    msg = thrown(() -> to_vegalite(data(draws; name="draws") * mapping(:x, :v; col=:g) * visual(Scatter) +
        data((; x=[1.5], v=[2.5], g=["a"])) * mapping(:x, :v; col=:g) * visual(Lines)))
    @test !isnothing(msg) && occursin("faceted figure", msg) && occursin("\"draws\"", msg)
    # The same figures unnamed still draw.
    @test to_vegalite(data(draws) * mapping(:v; y=:g) * pointinterval()) isa Dict
    @test to_vegalite(data(draws) * mapping(:x, :v; col=:g) * visual(Scatter) +
        data((; x=[1.5], v=[2.5], g=["a"])) * mapping(:x, :v; col=:g) * visual(Lines)) isa Dict
end

@testitem "data(table; name): one name is one table, and an unnamed table never draws a named one's rows" setup=[AoVNamedTablesFixtures] tags=[:unit, :named_tables] begin
    a, b = (; x=[1.0]), (; x=[2.0])
    # Two different tables under one name, in a figure or across a stack's panels.
    for spec in (data(a; name="t") * mapping(:x) * visual(VLines) + data(b; name="t") * mapping(:x) * visual(VLines),
                 vconcat(data((; x=[1.0], y=[1.0]); name="t") * mapping(:x, :y) * visual(Lines),
                         data((; x=[2.0], y=[1.0]); name="t") * mapping(:x, :y) * visual(Lines)))
        msg = thrown(() -> to_vegalite(spec))
        @test !isnothing(msg) && occursin("Two different tables are named \"t\"", msg)
    end
    # The same table under one name twice is that one table.
    @test to_vegalite(data(a; name="t") * mapping(:x) * visual(VLines) +
        data(a; name="t") * mapping(:x) * visual(VLines; color=:ink)) isa Dict

    # Vega-Lite reads equal inline rows as one dataset, a named table's into an
    # unnamed one's, which then takes the name: two typed-empty tables are
    # equal. The unnamed one gets an AoV name of its own, one per rows.
    vl = to_vegalite(data(losses()) * mapping(:step, :loss) * visual(Lines) +
        data(events(); name="events") * mapping(:transition; text=:event) * visual(VLines))
    n = names_of(vl)
    @test n["layer.1.data"] == n["layer.2.data"] == "events"
    @test startswith(n["data"], "aov_table_")
    # Rows of its own: no name, as in a figure without names.
    vl = to_vegalite(data(losses(2)) * mapping(:step, :loss) * visual(Lines) +
        data(events(); name="events") * mapping(:transition; text=:event) * visual(VLines))
    @test isnothing(names_of(vl)["data"])
    # In a stack, an unnamed panel's table equal to another panel's named one.
    vl = to_vegalite(vconcat(data(losses(); name="losses") * mapping(:step, :loss) * visual(Lines),
        data((; it=Float64[], v=Float64[])) * mapping(:it, :v) * visual(Lines)))
    n = names_of(vl)
    @test n["vconcat.0.data"] == "losses" && startswith(n["vconcat.1.data"], "aov_table_")
    # Figures without a name are left as they were, equal tables and all.
    @test all(isnothing, values(names_of(to_vegalite(
        data(losses()) * mapping(:step, :loss) * visual(Lines) +
        data(events()) * mapping(:transition; text=:event) * visual(VLines)))))
end

@testitem "data(bound(…); name): the plot area names the page's dataset" setup=[AoVBoundFixtures, AoVNamedTablesFixtures] tags=[:unit, :named_tables, :semantic] begin
    using HTMXObjects
    rows = BoundLines().rows
    for spec in (data(rows; name="line") * mapping(:x, :y) * visual(Lines),
                 data(OBS) * mapping(:x, :y) * visual(Scatter) + data(rows; name="line") * mapping(:x, :y) * visual(Lines))
        out = html(to_node(spec; id="nt-bound"))
        m = bound_marker(out)
        @test !isnothing(m) && m.marker["dataset"] == "line"
        @test occursin("\"name\":\"line\"", out) && !occursin("aov_bound", out)
    end
end

@testitem "sdraw: a named table draws what the unnamed one draws" setup=[AoVStaticShapes, AoVNamedTablesFixtures] tags=[:static, :named_tables] begin
    import Makie
    using .AoVStaticShapes: plots_of
    # The name is for the browser's datasets; Makie draws the table's rows.
    drawn(spec, T) = [p[1][] for p in only(plots_of(sdraw!(Makie.Figure()[1, 1], spec), T))]
    named = loss_figure(losses(4), events(2))
    unnamed = data(losses(4)) * mapping(:step, :loss) * visual(Lines) +
        data(events(2)) * mapping(:transition; text=:event) * visual(VLines; color=:ink)
    for T in (Makie.Lines, Makie.VLines)
        @test !isempty(drawn(named, T)) && drawn(named, T) == drawn(unnamed, T)
    end
end

@testitem "data(table; name) in the browser: a page fills each table by its name" setup=[AoVNamedTablesFixtures, AoVBrowserServer] tags=[:named_tables, :browser] begin
    sized = config(width=300, height=120)
    plain_figure = data(losses()) * mapping(:step, :loss) * visual(Lines) * sized
    mixed_figure = (data(losses()) * mapping(:step, :loss) * visual(Lines) +
        data(events(); name="events") * mapping(:transition; text=:event) * visual(VLines; color=:ink)) * sized
    page = [to_node(loss_figure(losses(), events()) * sized; id="nt-loss"),
        to_node(stack(); id="nt-stack"),
        to_node(mixed_figure; id="nt-mixed"),
        to_node(plain_figure; id="nt-plain")]
    # The rows the page sends: the training figure's through `update_data`'s
    # script, so the wire form is the server's.
    filled = inline_data(to_vegalite(stack(; empty=false)))
    sends = Dict(name => only(d["values"] for d in values(filled) if get(d, "name", nothing) == name)
        for name in ("band", "mean", "marks", "trace", "level", "accept", "counts"))
    fixture = (; losses=4, events=2, stack=sends)
    scripts = [update_data("nt-loss", losses(4); name="losses"),
        update_data("nt-mixed", losses(4)),
        update_data("nt-plain", losses(4))]

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-named-tables-") do dir
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = read(joinpath(@__DIR__, "named_tables.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head * "<body>" *
                join(html(p) for p in page) * join(html(s) for s in scripts) *
                "<script>window.AOV_FIXTURE=" * replace(JSON.json(fixture), "</" => "<\\/") * ";</script>" *
                "<script>" * driver * "</script></body>")
            with_page_server(dir) do root
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1600
                    --virtual-time-budget=20000 --dump-dom $(root * "/page.html")`,
                    stderr=joinpath(dir, "chrome.log")), String)
                result = match(r"<pre id=\"aov-named-tables-results\">([^<]*)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] == 21
                    @test isempty(report["failures"])
                    @info "named tables browser checks" checks=report["checks"]
                    isempty(report["failures"]) || println(JSON.json(report["failures"]))
                end
            end
        end
    end
end
