using TestItemRunner

# Reference lines and periods name themselves through AoG's `text` mapping on
# their own layer, `mapping(:t; text=:name) * visual(VLines)`: the labels stand
# above the plot area at their lines and, close together, go into rows, so they
# never overprint (decision 0qrccve, prong `ref-labels`). Before, the `text`
# channel of a rule or rect drew nothing, and a hand-placed Text layer at a data
# height overprinted its neighbours.
@testitem "reference labels: lowering" tags=[:reflabels] begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    refs = (; t=[3.0, 3.2, 7.0], name=["Issue", "Update", "Deadline"])
    line = data((; t=collect(1.0:10), y=sin.(1:10))) * mapping(:t, :y) * visual(Lines)
    vl = to_vegalite(line + data(refs) * mapping(:t; text=:name) * visual(VLines; color=:gray) +
        data((; a=[5.0], b=[6.0], name=["Window"])) * mapping(:a, :b; text=:name) * visual(VSpan; color=:ink, alpha=0.1))
    ls = vl["layer"]
    marks = [AlgebraOfVega._mark_type(l["mark"]) for l in ls]
    @test marks == ["line", "rule", "text", "rect", "text"]
    # The rule and rect keep their look and lose the text channel; each label follows its layer.
    @test !haskey(ls[2]["encoding"], "text") && !haskey(ls[4]["encoding"], "text")
    for (k, field) in ((3, "t"), (5, "a"))
        enc = ls[k]["encoding"]
        @test enc["x"]["field"] == field && enc["text"]["field"] == "name"
        @test enc["y"]["field"] == "__aov_ref_y" && enc["y"]["scale"] === nothing
        @test any(t -> get(t, "as", "") == "__aov_ref_key", ls[k]["transform"])
        @test "aov-passive" in ls[k]["mark"]["style"] && ls[k]["mark"]["clip"] === false
    end
    @test ls[3]["mark"]["color"] == "gray" && "aov-ink" in ls[5]["mark"]["style"]
    @test any(p -> p["name"] == "aov_ref_rows", vl["params"])
    # A figure of only a labelled reference layer becomes two layers.
    one = to_vegalite(data(refs) * mapping(:t; text=:name) * visual(VLines))
    @test length(one["layer"]) == 2 && AlgebraOfVega._mark_type(one["layer"][2]["mark"]) == "text"
    # A horizontal reference is labelled at the plot's right end.
    h = to_vegalite(line + data((; lv=[0.5], name=["Limit"])) * mapping(:lv; text=:name) * visual(HLines))
    hl = h["layer"][end]
    @test hl["encoding"]["y"]["field"] == "lv" && hl["encoding"]["x"]["value"] == "width"
    # In a `vconcat` stack the rows parameter is the stack's (a value parameter
    # lives at the top of a Vega-Lite spec), and vsave draws the labels.
    stack = to_vegalite(vconcat(line + data(refs) * mapping(:t; text=:name) * visual(VLines), line))
    @test any(p -> p["name"] == "aov_ref_rows", stack["params"])
    @test !any(p -> any(q -> get(q, "name", "") == "aov_ref_rows", get(p, "params", Any[])), stack["vconcat"])
    if !isnothing(Sys.which("vl-convert")) || haskey(ENV, "AOV_VL_CONVERT")
        mktempdir() do dir
            svg = vsave(vconcat(line + data(refs) * mapping(:t; text=:name) * visual(VLines), line), joinpath(dir, "refs.svg"))
            @test occursin("Deadline", read(svg, String))
        end
    end
    # No text mapping: no label, no parameter.
    plain = to_vegalite(line + data(refs) * mapping(:t) * visual(VLines))
    @test length(plain["layer"]) == 2 && !haskey(plain, "params") || !any(p -> p["name"] == "aov_ref_rows", plain["params"])
end

@testitem "reference labels in the browser: rows, never overprinting" setup=[AoVChrome] tags=[:reflabels, :browser] begin
    using AlgebraOfVega, JSON
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        line = data((; t=collect(0.0:24), y=sin.(0:24))) * mapping(:t => "Hour", :y => "Level") * visual(Lines)
        refs = (; t=[6.0, 6.3, 6.6, 18.0, 18.2], name=["Forecast issued", "Update 1", "Update 2", "Warning", "Peak expected"])
        span = (; a=[12.0], b=[15.0], name=["Maintenance window"])
        fig = line + data(refs) * mapping(:t; text=:name) * visual(VLines; color=:ink, linestyle=:dash) +
            data(span) * mapping(:a, :b; text=:name) * visual(VSpan; color=:ink, alpha=0.08)
        page = [vdraw(fig * config(width=600, height=200); id="refs"),
            vdraw(fig * config(width=600, height=200, axis=(; limits=((0, 12), nothing))); id="limited")]
        driver = """
        (async function () {
            const out = {errors: []};
            window.addEventListener('error', e => out.errors.push(String(e.message)));
            const pause = () => new Promise(r => setTimeout(r, 20));
            for (let i = 0; i < 300 && !(AoV.views.refs && !AoV._inFlight.refs); i++) await pause();
            for (let i = 0; i < 15; i++) await pause();
            const labels = () => {
                const got = [];
                (function walk(it) {
                    if (it.mark && it.mark.marktype === 'text' && it.datum && it.datum.__aov_ref_key !== undefined && it.opacity !== 0)
                        got.push({name: it.datum.name, x1: it.bounds.x1, x2: it.bounds.x2, y1: it.bounds.y1, y2: it.bounds.y2});
                    (it.items || []).forEach(walk);
                })(AoV.views.refs.scenegraph().root);
                return got;
            };
            out.labels = labels();
            out.rows = AoV.views.refs.signal('aov_ref_rows');
            // A figure whose x stops at hour 12: the labels of later lines are hidden.
            for (let i = 0; i < 300 && !(AoV.views.limited && !AoV._inFlight.limited); i++) await pause();
            for (let i = 0; i < 15; i++) await pause();
            const shown = [];
            (function walk(it) {
                if (it.mark && it.mark.marktype === 'text' && it.datum && it.datum.__aov_ref_key !== undefined && it.opacity !== 0) shown.push(it.datum.name);
                (it.items || []).forEach(walk);
            })(AoV.views.limited.scenegraph().root);
            out.limited = shown;
            const pre = document.createElement('pre'); pre.id = 'aov-ref-labels';
            pre.textContent = JSON.stringify(out); document.body.appendChild(pre);
        })();
        """
        mktempdir(prefix="kb-aov-ref-labels-") do dir
            head = join(html(n) for n in vega_head(; source=:inline))
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body style='width:800px'>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,800
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            m = match(r"<pre id=\"aov-ref-labels\">([^<]*)</pre>", output)
            @test !isnothing(m)
            if !isnothing(m)
                r = JSON.parse(replace(m[1], "&quot;" => "\"", "&amp;" => "&"))
                @info "reference labels" r
                @test isempty(r["errors"])
                ls = r["labels"]
                @test sort([l["name"] for l in ls]) == sort(vcat(refs.name, span.name))
                # Above the plot area, and no two labels overlap.
                @test all(l -> l["y2"] <= 0, ls)
                overlap(a, b) = a["x1"] < b["x2"] && b["x1"] < a["x2"] && a["y1"] < b["y2"] && b["y1"] < a["y2"]
                @test !any(overlap(ls[i], ls[j]) for i in eachindex(ls) for j in i+1:length(ls))
                # The close lines took rows; the lone span label the first.
                @test maximum(values(r["rows"])) >= 2
                # Lines out of view (here past the x limits; a zoom does the same) hide their labels.
                @test sort(r["limited"]) == ["Forecast issued", "Update 1", "Update 2"]
            end
        end
    end
end

# The label of a horizontal reference stands at the right end of the panel it is
# drawn in. It read the view's `width` signal, which is 0 in a facet, so in every
# panel the label covered the y axis (snag `hlines-label-lef-58f3ecea`).
@testitem "horizontal reference labels stand at each panel's right end in the browser" setup=[AoVChrome] tags=[:reflabels, :facet, :browser, :regression] begin
    using AlgebraOfVega, JSON
    include(joinpath(@__DIR__, "browser_checks.jl"))
    points = (; x=collect(1.0:10), y=collect(1.0:10), k=repeat(["A", "B"], 5))
    refs = (; k=["A", "B"], level=[5.0, 6.0], lower=[3.0, 4.0], upper=[5.0, 6.0])
    text = direct("LLOQ")
    figure(; p...) = data(points) * mapping(:x, :y; p...) * visual(Scatter) +
        data(refs) * mapping(:level; text, p...) * visual(HLines; color="#bf616a")
    band(; p...) = data(points) * mapping(:x, :y; p...) * visual(Scatter) +
        data(refs) * mapping(:lower, :upper; text, p...) * visual(HSpan; color="#bf616a", alpha=0.2)
    own_axes = config(facet=(; linkxaxes=:none, linkyaxes=:none))
    figs = ["plain" => figure(), "col" => figure(col=:k), "row" => figure(row=:k), "layout" => figure(layout=:k),
        "own-axes" => figure(col=:k) * own_axes, "band" => band(col=:k), "stack" => vconcat(figure(), figure())]
    body = join("<div style='width:592px'>" * html(vdraw(f; id)) * "</div>" for (id, f) in figs) *
        "<script>window.AOV_REF_FIGURES = " * JSON.json(first.(figs)) * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "ref_labels_facets.js"), "aov-ref-facet-results";
        min_checks=50, window_size="1200,3600", budget=20000)
end

# `visual(VLines; text_position=:inside)` (and VSpan) stands the labels inside
# the plot area: a y title drawn level above the plot (the caesium pictures'
# frame) can then never meet them (snag `in-portfolio-s-c-b28f2fc6`, decision
# `12r59n2`, option 1). `:above` stays the default.
@testitem "reference labels inside the plot: lowering" tags=[:reflabels] begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    line = data((; t=collect(1.0:10), y=sin.(1:10))) * mapping(:t, :y) * visual(Lines)
    refs = (; t=[3.0, 3.2, 7.0], name=["Issue", "Update", "Deadline"])
    span = (; a=[5.0], b=[6.0], name=["Window"])
    vl = to_vegalite(line + data(refs) * mapping(:t; text=:name) * visual(VLines; color=:gray, text_position=:inside) +
        data(span) * mapping(:a, :b; text=:name) * visual(VSpan; alpha=0.1, text_position="inside"))
    ls = vl["layer"]
    @test [AlgebraOfVega._mark_type(l["mark"]) for l in ls] == ["line", "rule", "text", "rect", "text"]
    for k in (3, 5)
        m, t = ls[k]["mark"], ls[k]["transform"]
        # The baseline 12 px below the top edge, rows stepping 14 px down; 4 px
        # right of the line, or left of it once the runtime says so.
        @test m["baseline"] == "alphabetic"
        @test m["align"] == Dict("expr" => "aov_ref_left[datum.__aov_ref_key] === true ? 'right' : 'left'")
        @test m["dx"] == Dict("expr" => "aov_ref_left[datum.__aov_ref_key] === true ? -4 : 4")
        @test only(x["calculate"] for x in t if get(x, "as", "") == "__aov_ref_y") ==
            "12 + 14 * max(0, isValid(aov_ref_rows[datum.__aov_ref_key]) ? aov_ref_rows[datum.__aov_ref_key] : 0)"
        @test any(x -> get(x, "as", "") == "__aov_ref_inside", t)
        @test "aov-passive" in m["style"] && m["clip"] === false
    end
    @test ls[3]["mark"]["color"] == "gray"
    @test Set(p["name"] for p in vl["params"]) ⊇ Set(["aov_ref_rows", "aov_ref_left"])
    # The placement tag is consumed: no unit carries it into the spec.
    @test !occursin("_aov_ref_position", repr(vl))
    # `:above`, as a Symbol or a String, is the default: the same spec, and no
    # `aov_ref_left` parameter.
    default = to_vegalite(line + data(refs) * mapping(:t; text=:name) * visual(VLines))
    @test to_vegalite(line + data(refs) * mapping(:t; text=:name) * visual(VLines; text_position=:above)) == default
    @test to_vegalite(line + data(refs) * mapping(:t; text=:name) * visual(VLines; text_position="above")) == default
    @test !any(p -> p["name"] == "aov_ref_left", default["params"])
    @test default["layer"][3]["mark"]["baseline"] == "bottom"
    # A figure of one inside reference layer becomes two layers.
    one = to_vegalite(data(refs) * mapping(:t; text=:name) * visual(VLines; text_position=:inside))
    @test length(one["layer"]) == 2 && one["layer"][2]["mark"]["baseline"] == "alphabetic"
    @test !occursin("_aov_ref_position", repr(one))
    # Without a `text` mapping there is nothing to place.
    plain = to_vegalite(line + data(refs) * mapping(:t) * visual(VLines; text_position=:inside))
    @test length(plain["layer"]) == 2 && !occursin("_aov_ref_position", repr(plain))
    # A misspelt placement is refused rather than leaving the label above.
    for bad in (:below, "Inside", 1, true)
        @test_throws ArgumentError to_vegalite(data(refs) * mapping(:t; text=:name) * visual(VLines; text_position=bad))
    end
    # sdraw drops the setting with the label text Makie cannot draw, and still
    # refuses a value vdraw refuses.
    l = data(refs) * mapping(:t; text=:name) * visual(VLines; color=:gray, text_position=:inside)
    s = @test_logs (:warn, r"Makie draws no labels") AlgebraOfVega._without_ref_text(l)
    @test !haskey(s.named, :text)
    @test !haskey(AlgebraOfVega.extract_visual(s).attributes, :text_position)
    @test AlgebraOfVega.extract_visual(s).attributes[:color] == :gray
    u = AlgebraOfVega._without_ref_text(data(refs) * mapping(:t) * visual(VLines; text_position=:inside))
    @test !haskey(AlgebraOfVega.extract_visual(u).attributes, :text_position)
    @test_throws ArgumentError AlgebraOfVega._without_ref_text(data(refs) * mapping(:t) * visual(VLines; text_position=:below))
end

@testitem "reference labels inside the plot in the browser: clear of a level y title" setup=[AoVChrome] tags=[:reflabels, :browser] begin
    using AlgebraOfVega, JSON
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        # The caesium pictures' frame (Portfolio `CS_PICTURE_PLOT`): the key above
        # the plot and the y title level between it and the plot, starting where
        # the tick labels start.
        frame = config(config=(; legend=(; orient="top", offset=30), view=(; stroke=nothing),
            axisX=(; grid=false, titleAnchor="end"),
            axisY=(; titleAngle=0, titleAnchor="end", titleAlign="left", titleBaseline="bottom", titleY=-9)))
        x, y = "Log activity (log Bq/kg)", "Density per log-activity unit"
        curve = data((; t=collect(0.0:0.25:10), d=exp.(-((0.0:0.25:10) .- 5) .^ 2 ./ 4))) *
            mapping(:t => x, :d => y) * visual(Lines; label="Underlying values")
        limit(at) = data((; lower=[at])) * mapping(:lower => x; text=direct("Detection limit")) *
            visual(VLines; color=:ink, linestyle=:dot, text_position=:inside)
        fig(layers) = layers * frame * config(width=600, height=162, scales=scales(X=(; nice=false), Y=(; zero=true)))
        crowd = data((; t=[2.0, 2.2, 2.4], name=["Issued", "Updated", "Revised"])) * mapping(:t => x; text=:name) *
            visual(VLines; color=:ink, text_position=:inside)
        ids = ["left", "mid", "right", "crowd"]
        page = [vdraw(fig(curve + limit(0.0)); id="left"), vdraw(fig(curve + limit(5.0)); id="mid"),
            vdraw(fig(curve + limit(10.0)); id="right"), vdraw(fig(curve + crowd); id="crowd")]
        driver = """
        (async function () {
            const out = {errors: []};
            window.addEventListener('error', e => out.errors.push(String(e.message)));
            const pause = () => new Promise(r => setTimeout(r, 20));
            const ids = $(JSON.json(ids));
            for (const id of ids) {
                for (let i = 0; i < 300 && !(AoV.views[id] && !AoV._inFlight[id]); i++) await pause();
            }
            for (let i = 0; i < 25; i++) await pause();
            // Bounds in the view's coordinates: each group offsets its items.
            const read = id => {
                const view = AoV.views[id], got = {labels: [], width: view.width(), height: view.height()};
                (function walk(it, ox, oy) {
                    const b = it.bounds, box = b && {x1: b.x1 + ox, x2: b.x2 + ox, y1: b.y1 + oy, y2: b.y2 + oy};
                    if (it.mark && it.mark.marktype === 'text' && it.datum && it.datum.__aov_ref_key !== undefined && it.opacity !== 0)
                        got.labels.push(Object.assign({key: it.datum.__aov_ref_key, x: it.x + ox, y: it.y + oy, lineX: it.x}, box));
                    if (it.mark && it.mark.role === 'axis-title' && it.text === $(JSON.json(y))) got.ytitle = box;
                    const g = it.mark && it.mark.marktype === 'group';
                    (it.items || []).forEach(c => walk(c, g ? ox + (it.x || 0) : ox, g ? oy + (it.y || 0) : oy));
                })(view.scenegraph().root, 0, 0);
                got.rows = view.signal('aov_ref_rows');
                got.left = view.signal('aov_ref_left');
                return got;
            };
            // A driver that throws still reports, with the reason, rather than
            // leaving the test to say only that no result came back.
            try { ids.forEach(id => out[id] = read(id)); }
            catch (err) { out.errors.push('driver: ' + String(err && err.stack || err)); }
            const pre = document.createElement('pre'); pre.id = 'aov-ref-inside';
            pre.textContent = JSON.stringify(out); document.body.appendChild(pre);
        })();
        """
        mktempdir(prefix="kb-aov-ref-inside-") do dir
            head = join(html(n) for n in vega_head(; source=:inline))
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body style='width:800px'>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,1200
                --virtual-time-budget=30000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            m = match(r"<pre id=\"aov-ref-inside\">([^<]*)</pre>", output)
            @test !isnothing(m)
            if !isnothing(m)
                r = JSON.parse(replace(m[1], "&quot;" => "\"", "&amp;" => "&"))
                @info "inside reference labels" r
                @test isempty(r["errors"])
            end
            if !isnothing(m) && isempty(r["errors"])
                overlap(a, b) = a["x1"] < b["x2"] && b["x1"] < a["x2"] && a["y1"] < b["y2"] && b["y1"] < a["y2"]
                for id in ("left", "mid", "right")
                    f = r[id]
                    l = only(f["labels"])
                    # The y title stands level above the plot, and the label never meets it.
                    @test f["ytitle"]["y2"] <= l["y1"]
                    @test !overlap(l, f["ytitle"])
                end
                # The label's baseline stands 12 px below the plot's top edge, whose
                # y the y title's bottom (`titleY = -9`) is 9 px above.
                top = r["left"]["ytitle"]["y2"] + 9
                for id in ("left", "mid", "right")
                    @test r[id]["labels"][1]["y"] ≈ top + 12 atol = 1
                end
                # At the left edge and mid-plot the label starts 4 px right of its line.
                for id in ("left", "mid")
                    l = only(r[id]["labels"])
                    @test l["x1"] ≈ l["x"] + 4 atol = 1.5
                    @test isempty(r[id]["left"])
                end
                # On the right edge it stands left of its line, inside the plot.
                l = only(r["right"]["labels"])
                @test l["x2"] ≈ l["x"] - 4 atol = 1.5
                @test l["x1"] > r["right"]["ytitle"]["x2"]
                @test r["right"]["left"] == Dict(l["key"] => true)
                # Close labels take rows stepping down into the plot, never overprinting.
                cs = r["crowd"]["labels"]
                @test length(cs) == 3
                @test !any(overlap(cs[i], cs[j]) for i in eachindex(cs) for j in i+1:length(cs))
                @test sort(collect(values(r["crowd"]["rows"]))) == [0, 1, 2]
                @test sort([c["y"] for c in cs]) ≈ top .+ [12, 26, 40] atol = 1
                @test all(c -> c["y1"] > r["crowd"]["ytitle"]["y2"], cs)
            end
        end
    end
end

# A figure whose only layer is a labelled reference kept its `col=`/`row=`/`layout=`
# on the line's unit when that became the first of two layers. Vega-Lite ignores a
# facet inside a layer, so the figure drew one panel with every label in it (found
# with snag `hlines-label-lef-58f3ecea`).
@testitem "a figure of one labelled reference layer keeps its panels" tags=[:reflabels, :facet, :regression] begin
    using AlgebraOfVega
    refs = (; k=["A", "B", "C"], g=["u", "v", "u"], from=[5.0, 6.0, 7.0], to=[6.0, 7.0, 8.0], name=["a", "b", "c"])
    line(kind; p...) = data(refs) * mapping(:from; text=:name, p...) * visual(kind)
    span(kind; p...) = data(refs) * mapping(:from, :to; text=:name, p...) * visual(kind)
    for (mark, layer) in ("rule" => (; p...) -> line(HLines; p...), "rule" => (; p...) -> line(VLines; p...),
            "rect" => (; p...) -> span(HSpan; p...), "rect" => (; p...) -> span(VSpan; p...))
        for (panels, channels) in ((; col=:k) => ["column"], (; row=:k) => ["row"], (; col=:k, row=:g) => ["column", "row"], (; layout=:k) => nothing)
            vl = to_vegalite(layer(; panels...))
            # The facet is the figure's, with the line and its label in every panel.
            @test isnothing(channels) ? vl["facet"]["field"] == "k" : sort!(collect(keys(vl["facet"]))) == channels
            units = vl["spec"]["layer"]
            @test [AlgebraOfVega._mark_type(u["mark"]) for u in units] == [mark, "text"]
            @test !any(u -> any(ch -> haskey(u["encoding"], ch), ("column", "row", "facet")), units)
            @test !haskey(vl, "layer") && !haskey(vl, "encoding")
            @test any(p -> p["name"] == "aov_ref_rows", vl["params"])
        end
    end
    # The figure's own settings stay where the facet reads them.
    sized = to_vegalite(line(HLines; col=:k) * config(width=200, height=90, facet=(; linkyaxes=:none)))
    @test sized["spec"]["width"] == 200 && sized["spec"]["height"] == 90 && !haskey(sized, "width")
    @test sized["resolve"]["scale"]["y"] == "independent"
    @test to_vegalite(line(HLines; layout=:k) * config(columns=1))["columns"] == 1
    # It is the facet a figure of several layers gets.
    several = to_vegalite(line(HLines; row=:k => "Site") + data(refs) * mapping(:from; row=:k => "Site") * visual(HLines))
    @test to_vegalite(line(HLines; row=:k => "Site"))["facet"] == several["facet"]
    # `text_position=:inside` still places the label, and its tag is consumed.
    inside = to_vegalite(data(refs) * mapping(:from; text=:name, col=:k) * visual(VLines; text_position=:inside))
    @test inside["spec"]["layer"][2]["mark"]["baseline"] == "alphabetic"
    @test any(p -> p["name"] == "aov_ref_left", inside["params"]) && !occursin("_aov_ref_position", repr(inside))
end

@testitem "a figure of one labelled reference layer draws its panels in the browser" setup=[AoVChrome] tags=[:reflabels, :facet, :browser, :regression] begin
    using AlgebraOfVega, JSON
    include(joinpath(@__DIR__, "browser_checks.jl"))
    refs = (; k=["A", "B", "C"], from=[5.0, 6.0, 7.0], to=[6.0, 7.0, 8.0], name=["at A", "at B", "at C"])
    line(kind; p...) = data(refs) * mapping(:from; text=:name, p...) * visual(kind)
    span(kind; p...) = data(refs) * mapping(:from, :to; text=:name, p...) * visual(kind)
    figs = ["hlines-col" => line(HLines; col=:k), "hlines-row" => line(HLines; row=:k), "hlines-layout" => line(HLines; layout=:k),
        "vlines-col" => line(VLines; col=:k), "vlines-row" => line(VLines; row=:k), "hspan-layout" => span(HSpan; layout=:k),
        "vspan-row" => span(VSpan; row=:k),
        "inside-col" => data(refs) * mapping(:from; text=:name, col=:k) * visual(VLines; text_position=:inside)]
    body = join("<div style='width:592px'>" * html(vdraw(f; id)) * "</div>" for (id, f) in figs) *
        "<script>window.AOV_REF_FIGURES = " * JSON.json(first.(figs)) * ";</script>"
    browser_checks(body, joinpath(@__DIR__, "ref_labels_lone.js"), "aov-ref-lone-results";
        min_checks=8 * 14, window_size="1200,6000", budget=20000)
end
