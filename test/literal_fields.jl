using TestItemRunner

@testsnippet AoVLiteralFields begin
    using AlgebraOfVega, JSON, Dates, Base64
    import AlgebraOfGraphics
    function literal_context(literal)
        names = literal ? Symbol.(("x.y", "value[0]", "group.kind", "panel[name]", "lower.bound", "upper[bound]")) :
            (:x, :y, :g, :p, :lo, :hi)
        y = [1., 1.4, 1.2, 1.6, 2., 2.5, 2.3, 2.8, 3., 3.6, 3.4, 3.9]
        rows = NamedTuple{names}((repeat([1., 2., 3.]; inner=4), y,
            repeat(["A", "A", "B", "B"], 3), repeat(["P1", "P2"], 6), y .- 0.2, y .+ 0.3))
        (; x=names[1], y=names[2], g=names[3], p=names[4], lo=names[5], hi=names[6], rows)
    end
    # Lists in the y column, drawn one mark per element. The caller writes the
    # transform, so its field is a Vega-Lite path and a literal name is escaped.
    function flattened_points(c)
        rows = merge(c.rows, NamedTuple{(c.y,)}(([[v, v + 0.1] for v in c.rows[c.y]],)))
        data(rows) * mapping(c.x, c.y; color=c.g) * visual(Scatter) *
            config(transform=[Dict("flatten" => [AlgebraOfVega._vl_field(c.y)])],
                encoding=Dict("y" => Dict("type" => "quantitative")))
    end
    function literal_cases()
        definitions = [
            "scatter" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * visual(Scatter)),
            "integer" => (c -> data(c.rows) * mapping(1, 2; color=3) * visual(Scatter)),
            "line" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * visual(Lines)),
            "addressed" => (c -> data(by_url(c.rows, "data:application/json;base64," * base64encode(rows_json(c.rows)))) *
                mapping(c.x, c.y; color=c.g) * visual(Lines)),
            "linear" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * linear()),
            "density" => (c -> data(c.rows) * mapping(c.y; color=c.g) * density()),
            "raincloud" => (c -> data(c.rows) * mapping(c.y; y=c.g) * (density() + pointinterval())),
            "histogram" => (c -> data(c.rows) * mapping(c.y; color=c.g) * histogram(bins=4)),
            "ecdf" => (c -> data(c.rows) * mapping(c.y; color=c.g) * visual(ECDFPlot)),
            "lineribbon" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * lineribbon()),
            "bands" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * lineribbon(bands=[c.lo => c.hi])),
            "interval-view" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * lineribbon(bands=[c.lo => c.hi], intervals=true)),
            "pointinterval" => (c -> data(c.rows) * mapping(c.y; y=c.g) * pointinterval()),
            "facet" => (c -> data(c.rows) * mapping(c.x, c.y; col=c.g) * (visual(Scatter) + visual(Lines))),
            "wrap" => (c -> data(c.rows) * mapping(c.x, c.y; layout=c.g) * (visual(Scatter) + visual(Lines))),
            "panel-labels" => (c -> data(c.rows) * mapping(c.x, c.y; col=c.g) * visual(Lines) * config(facet=(; ylabels=c.g))),
            "per-column" => (c -> data(c.rows) * mapping(c.x, c.y; col=c.p, row=c.g) * (visual(Scatter) + visual(Lines)) *
                config(scales=scales(Y=(; scale=Dict("P1" => log10))))),
            "broadcast" => (c -> data(c.rows) * mapping(c.x, c.y; col=c.g) * visual(Lines) +
                data(NamedTuple{(c.y,)}(([2.0],))) * mapping(c.y) * visual(HLines)),
            "selected" => (c -> data(c.rows) * mapping(c.x, c.y) * visual(Scatter) * config(select=c.g)),
            "frame" => (c -> data(c.rows) * mapping(c.x, c.y) * visual(Scatter) * config(frame=c.g)),
            "flatten" => flattened_points,
            "bars" => (c -> data(c.rows) * mapping(c.x, c.y) * visual(BarPlot)),
            "heatmap" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * visual(Heatmap)),
            "color-clips" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.y) * visual(Scatter) *
                config(scales=scales(Color=(; colorrange=(1.5, 3.0), lowclip=:red, highclip=:green)))),
            "boxplot" => (c -> data(c.rows) * mapping(c.g, c.y) * visual(BoxPlot)),
            "remap" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * visual(Scatter)),
            "legend-zoom" => (c -> data(c.rows) * mapping(c.x, c.y; color=c.g, col=c.p) * visual(Scatter) *
                config(legend_zoom=true, facet=(; linkxaxes=:none, linkyaxes=:none))),
            "log" => (c -> data(c.rows) * mapping(c.x, c.y) * visual(Scatter) * config(scales=scales(Y=(; scale=log10)))),
            "log-nonpositive" => (c -> data(merge(c.rows, NamedTuple{(c.y,)}(([-1., 0., collect(1.:10.)...],)))) *
                mapping(c.x, c.y) * visual(Scatter) * config(scales=scales(Y=(; scale=log10)))),
        ]
        cases = Any[]
        for literal in (false, true)
            c = literal_context(literal)
            for (kind, build) in definitions
                before = deepcopy(c.rows)
                spec = to_vegalite(build(c))
                # HTML embedding also broadcasts cross-source annotation rows.
                AlgebraOfVega._broadcast_cross_source_layers!(spec)
                @assert c.rows == before
                push!(cases, (; literal, kind, spec, fields=string.((c.x, c.y, c.g))))
            end
            key = literal ? Symbol("cell.key") : :cell
            value = literal ? Symbol("value[0]") : :value
            boxes = NamedTuple{(key, :west, :south, :east, :north)}((["a", "b"], [10., 11.], [54., 54.], [11., 12.], [55., 55.]))
            rows = NamedTuple{(key, value)}((["a", "b"], [1., 2.]))
            spec = to_vegalite(data(rows) * mapping(key; color=value) * geobox(boxes; key))
            push!(cases, (; literal, kind="geobox", spec, fields=string.((key, value))))
            geo = Dict("type" => "FeatureCollection", "features" => [Dict("type" => "Feature",
                "properties" => Dict("id" => k), "geometry" => Dict("type" => "Polygon",
                "coordinates" => [[[x, 54.], [x + 1, 54.], [x + 1, 55.], [x, 55.], [x, 54.]]])) for (k, x) in zip(["a", "b"], [10., 11.])])
            spec = to_vegalite(data(rows) * mapping(key; color=value) * geoshape(geo; key=key => :id))
            push!(cases, (; literal, kind="geoshape", spec, fields=string.((key, value))))
            timed = merge(c.rows, NamedTuple{(c.x,)}((DateTime(2026, 1, 1) .+ Hour.(0:11),)))
            spec = to_vegalite(data(timed) * mapping(c.x, c.y; color=c.g) * visual(Lines))
            push!(cases, (; literal, kind="temporal", spec, fields=string.((c.x, c.y, c.g))))
        end
        for name in ("a.b", "a[0]", "a\\b", "a\\.b", "a['b']", "a\"b", "a'b", "中文.项")
            rows = NamedTuple{(Symbol(name), :y)}(([1., 2.], [3., 4.]))
            spec = to_vegalite(data(rows) * mapping(Symbol(name), :y) * visual(Scatter))
            push!(cases, (; literal=true, kind="spelling", name, spec))
        end
        cases
    end
end

@testmodule AoVLiteralBound begin
    using AlgebraOfVega, HTMXObjects
    export LiteralBound
    @htmx struct LiteralBound
        rows = NamedTuple{(Symbol("x.y"), Symbol("value[0]"), Symbol("group.kind"))}(([1., 2.], [3., 4.], ["A", "B"]))
        columns = bound(rows; columns=(Symbol("x.y"), Symbol("value[0]"), Symbol("group.kind")))
    end
end

@testitem "literal bound columns retain browser binding and raw row keys" setup=[AoVLiteralBound] tags=[:translation, :semantic, :regression] begin
    using AlgebraOfVega, HTMXObjects
    obj = LiteralBound()
    before = deepcopy(obj.rows)
    figure = data(obj.columns) * mapping(Symbol("x.y"), Symbol("value[0]"); col=Symbol("group.kind")) *
        (visual(Lines) + visual(Scatter))
    html = sprint(show, MIME"text/html"(), to_node(figure; id="literal-bound"))
    marker = match(r"data-htmxo-bound-columns=\"([^\"]+)\"", html)
    @test !isnothing(marker)
    if !isnothing(marker)
        decoded = replace(marker[1], "&quot;" => "\"", "&#39;" => "'", "&lt;" => "<", "&gt;" => ">", "&amp;" => "&")
        record = AlgebraOfVega.JSON.parse(decoded)
        @test record["columns"] == ["x.y", "value[0]", "group.kind"]
        @test record["dataset"] == "source_0"
    end
    @test obj.rows == before
end

@testitem "literal fields preserve source rows, raw Vega-Lite paths and selector names" setup=[AoVLiteralFields] tags=[:translation, :regression] begin
    c = literal_context(true)
    original = deepcopy(c.rows)
    base = data(c.rows) * mapping(c.x, c.y; color=c.g) * visual(Scatter)
    vl = to_vegalite(base)
    @test c.rows == original
    @test vl["data"]["values"] == AlgebraOfVega.table_to_rows(original)
    @test AlgebraOfVega._count_encoding_facet_cols(to_vegalite(data(c.rows) * mapping(c.x, c.y; col=c.g) * visual(Scatter))) == 2
    # Raw config encodings and transforms are already Vega-Lite grammar.
    override = Dict("x" => Dict("field" => "nested.x", "type" => "quantitative"))
    transform = [Dict("filter" => Dict("field" => "nested.x", "gt" => 0))]
    configured = to_vegalite(base * config(encoding=override, transform=transform))
    @test configured["encoding"]["x"]["field"] == "nested.x"
    @test any(t -> get(t, "filter", nothing) == transform[1]["filter"], configured["transform"])
    @test override["x"]["field"] == "nested.x"
    # Addresses and saved inline figures refer to exactly the same columns.
    addressed = to_vegalite(data(by_url(c.rows, "/literal.json")) * mapping(c.x, c.y) * visual(Lines))
    @test addressed["data"]["url"] == "/literal.json"
    inline = AlgebraOfVega._with_rows_inline(() -> to_vegalite(data(by_url(c.rows, "/literal.json")) * mapping(c.x, c.y) * visual(Lines)))
    @test inline["data"]["values"] == AlgebraOfVega.table_to_rows(c.rows)
    @test inline["encoding"] == addressed["encoding"]
    # A generated identifier must not collide with a legal column's default.
    rows = NamedTuple{(Symbol("a.b"), Symbol("612e62"), :x, :y)}((["A", "B"], ["A", "B"], [1., 2.], [3., 4.]))
    select = to_vegalite(data(rows) * mapping(:x, :y) * visual(Scatter) * config(select=[Symbol("a.b"), Symbol("612e62")]))
    names = [p["name"] for p in select["params"] if haskey(p, "bind")]
    @test length(names) == length(unique(names)) == 2
    @test all(n -> occursin(r"^[A-Za-z_$][A-Za-z0-9_$]*$", n), names)
end

@testitem "literal fields draw, remap, select and read out in Vega" setup=[AoVChrome, AoVLiteralFields] tags=[:browser, :regression, :translation] begin
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-literal-fields-") do dir
            html(x) = sprint(show, MIME"text/html"(), x)
            head = join(html(n) for n in vega_head(; source=:inline))
            cases = AlgebraOfVega._vl_json(literal_cases())
            driver = read(joinpath(@__DIR__, "literal_fields.js"), String)
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body><script>window.literalCases=" * cases * ";</script><script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,900
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            if haskey(ENV, "AOV_LITERAL_ARTIFACTS")
                dest = ENV["AOV_LITERAL_ARTIFACTS"]
                mkpath(dest)
                cp(joinpath(dir, "page.html"), joinpath(dest, "page.html"); force=true)
                cp(joinpath(dir, "chrome.log"), joinpath(dest, "chrome.log"); force=true)
                write(joinpath(dest, "output.html"), output)
                write(joinpath(dest, "specs.json"), cases)
            end
            result = match(r"<pre id=\"aov-literal-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
                @info "literal field browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
                @test report["checks"] >= 80
                @test isempty(report["failures"])
            end
        end
    end
end
