using TestItemRunner

# AoG's `visual(...; label="Observed")` names a layer without a colour mapping:
# it gets a legend entry drawn in its own style, after the mapped scales'
# legends, and the readout names its series by it (decision 0qrccve, prong
# `layer-labels`). Before, AoV ignored `label` with a warning, so observed
# points and reference curves had no legend entry and the readout named them by
# the y title.
@testitem "visual(...; label) gives a legend entry in the layer's style" tags=[:labels] begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    t = collect(1.0:5)
    obs = data((; t, y=[1.0, 2, 1.5, 3, 2.5])) * mapping(:t, :y) * visual(Scatter; color=:ink, markersize=6, label="Observed")
    ref = data((; t, y=[1.2, 1.8, 2.0, 2.6, 2.9])) * mapping(:t, :y) * visual(Lines; color=:gray, linestyle=:dash, linewidth=1.5, label="Reference")
    win = data((; a=[2.0], b=[3.0])) * mapping(:a, :b) * visual(VSpan; color=:ink, alpha=0.1, label="Window")
    fc = data((; t=repeat(t, 2), y=[1.0, 2, 1.5, 3, 2.5, 1.1, 2.2, 1.7, 3.3, 2.8], s=repeat(["A", "B"], inner=5))) *
        mapping(:t, :y; color=:s) * visual(Lines)
    enc(l) = get(l, "encoding", Dict())
    carrier(l, ch) = (e = get(enc(l), ch, nothing); e isa Dict && haskey(e, "datum") ? e : nothing)

    vl = @test_logs to_vegalite(obs + ref + win + fc)  # `label` is read, not reported as unread
    ls = vl["layer"]
    @test [get(l, "_aov_label", nothing) for l in ls] == ["Observed", "Reference", "Window", nothing]
    o, r, w = carrier(ls[1], "strokeDash"), carrier(ls[2], "strokeDash"), carrier(ls[3], "opacity")
    # Each entry's scale gives back the mark's own value, so nothing is redrawn.
    @test o["datum"] == "Observed" && o["scale"]["range"] == [[1, 0]] && o["legend"]["title"] === nothing
    @test o["legend"]["symbolSize"] == ls[1]["mark"]["size"]
    @test r["scale"]["range"] == [ls[2]["mark"]["strokeDash"]] && r["legend"]["symbolType"] == "stroke" &&
        r["legend"]["symbolStrokeWidth"] == 1.5
    @test w["type"] == "ordinal" && w["scale"]["range"] == [0.1] && w["legend"]["symbolType"] == "square"
    @test isnothing(carrier(ls[4], "strokeDash")) && isnothing(carrier(ls[4], "opacity"))
    # One legend per label, after the colour legend.
    @test vl["resolve"]["scale"] == Dict("strokeDash" => "independent", "opacity" => "independent")
    @test vl["resolve"]["legend"] == vl["resolve"]["scale"]

    # Layers sharing a label share one entry, carried by the line.
    both = data((; t, y=[1.0, 2, 1.5, 3, 2.5])) * mapping(:t, :y) *
        (visual(Lines; color=:ink, label="Observed") + visual(Scatter; color=:ink, label="Observed"))
    bl = to_vegalite(both)["layer"]
    @test all(l -> l["_aov_label"] == "Observed", bl)
    @test count(l -> !isnothing(carrier(l, "strokeDash")), bl) == 1 && !isnothing(carrier(bl[1], "strokeDash"))

    # One layer: its entry, nothing to resolve.
    one = to_vegalite(obs)
    @test carrier(one, "strokeDash")["datum"] == "Observed" && !haskey(one, "resolve")

    # Faceted: a legend resolved per layer would repeat in every panel. Lines in two
    # colours each take a channel of their own, whose shared legend is drawn once.
    cmp = data((; n=repeat([10.0, 100], 2), m=repeat(["A", "B"], inner=2), e=[0.5, 0.15, 0.45, 0.14])) * mapping(:n, :e; color=:m) * visual(Lines) +
        data((; n=[10.0, 100], e=[0.3, 0.1])) * mapping(:n, :e) * visual(Lines; color=:ink, linestyle=:dot, label="1/√n") +
        data((; n=[10.0, 100], e=[0.2, 0.2])) * mapping(:n, :e) * visual(Lines; color=:gray, linestyle=:dash, label="Target")
    fv = to_vegalite(cmp * mapping(col=:m))
    inner = fv["spec"]
    @test !haskey(inner, "resolve")
    dot, dash = inner["layer"][end-1:end]
    @test carrier(dot, "strokeDash")["datum"] == "1/√n" && isnothing(carrier(dash, "strokeDash"))
    @test carrier(dash, "stroke")["datum"] == "Target" && carrier(dash, "stroke")["scale"]["domain"] == ["Target"]
    @test carrier(dash, "stroke")["legend"]["symbolDash"] == dash["mark"]["strokeDash"]

    # Both drawings of a ribbon figure.
    rib = data((; t=repeat(t, 2), g=repeat(["a", "b"], inner=5), q50=collect(1.0:10), lo=collect(0.5:9.5), hi=collect(1.5:10.5))) *
        mapping(:t, :q50; color=:g) * lineribbon(bands=[:lo => :hi]) + obs
    rv = to_vegalite(rib)
    for drawing in (rv, rv["_aov"]["ribbonView"]["alt"])
        @test count(l -> !isnothing(carrier(l, "strokeDash")), drawing["layer"]) == 1
    end

    # A channel a mapping uses stays the mapping's: no entry, and a warning.
    styled = data((; t=repeat(t, 2), y=collect(1.0:10), k=repeat(["u", "v"], inner=5))) * mapping(:t, :y; linestyle=:k) * visual(Lines)
    sv = @test_logs (:warn, r"no legend entry") match_mode=:any to_vegalite(styled + ref)
    @test isnothing(carrier(sv["layer"][2], "strokeDash"))
end

# Each label's entry is a legend of its own, and Vega centres an entry on its own
# row: a dashed line's symbol, 21 px long so its dash shows, made that row 23 px
# tall beside 12 px ones, so above the plot it stood 5.5 px lower (snag
# `top-legend-dashe-4ae461db`).
@testitem "label entries share one row height and line length" tags=[:labels, :regression] begin
    using AlgebraOfVega
    t = collect(1.0:5)
    d = data((; t, y=[1.0, 2, 1.5, 3, 2.5])) * mapping(:t, :y)
    solid = d * visual(Lines; linewidth=2, label="Solid")
    dash = d * visual(Lines; linewidth=2, linestyle=:dash, label="Dashed")
    dot = d * visual(Lines; linewidth=2, linestyle=:dot, label="Dotted")
    obs = d * visual(Scatter; markersize=6, label="Observed")
    big = d * visual(Scatter; markersize=20, label="Large")
    win = data((; a=[2.0], b=[3.0])) * mapping(:a, :b) * visual(VSpan; alpha=0.1, label="Window")
    legends(spec) = [e["legend"] for l in to_vegalite(spec)["layer"] for (ch, e) in l["encoding"]
        if ch in ("strokeDash", "opacity") && haskey(e, "datum")]

    # A dash makes its symbol longer, not its row taller; the other lines' symbols
    # are as long, and every entry has the same row.
    ls = legends(dash + dot + solid + obs + win)
    @test length(ls) == 5 && all(l -> l["clipHeight"] == 12, ls)
    strokes = [l for l in ls if get(l, "symbolType", nothing) == "stroke"]
    @test length(strokes) == 3 && all(l -> l["symbolSize"] == 441, strokes)
    # A row is at least as tall as the tallest symbol, which it would cut otherwise.
    ls = legends(dash + big)
    @test ls[2]["symbolSize"] == 200 && all(l -> l["clipHeight"] == 16, ls)  # √200 + 1.5
    wide = d * visual(Lines; linewidth=9, linestyle=:dash, label="Wide")
    @test all(l -> l["clipHeight"] == 19, legends(wide + solid))
    # Entries whose rows are equal already stay as Vega-Lite draws them.
    @test all(l -> !haskey(l, "clipHeight"), legends(solid + obs))
    @test all(l -> !haskey(l, "symbolSize"), legends(solid + d * visual(Lines; linewidth=2, label="Other")))
end

# In a faceted figure the labels shared one legend, drawn like the first label's
# mark: orange points read as a blue line (snag `two-labelled-lay-7be14656`).
@testitem "faceted label entries look like their own layer" tags=[:labels, :regression] begin
    using AlgebraOfVega
    channels = ("strokeDash", "opacity", "strokeWidth", "size", "shape", "stroke", "fill")
    d = data((; x=[1.0, 2, 1, 2], y=[1.0, 2, 2, 1], lo=[0.5, 1.5, 1.5, 0.5], hi=[1.5, 2.5, 2.5, 1.5],
        k=["u", "v", "u", "v"], g=["a", "a", "b", "b"], r=["r1", "r1", "r1", "r2"], c=["c1", "c2", "c1", "c1"]))
    xy = d * mapping(:x, :y)
    line(; kw...) = xy * visual(Lines; kw...)
    dots(; kw...) = xy * visual(Scatter; kw...)
    band(; kw...) = d * mapping(:x, :lo, :hi) * visual(Band; kw...)
    facet = mapping(; layout=:g)
    inner(fig) = to_vegalite(fig)["spec"]["layer"]
    # `label => (channel, encoding)` of the entries, in layer order.
    entries(layers) = [e["datum"] => (ch, e) for l in layers for ch in channels
        for e in (get(get(l, "encoding", Dict()), ch, nothing),) if e isa Dict && haskey(e, "datum")]
    chans(layers) = [l => ch for (l, (ch, _)) in entries(layers)]

    # The report: each label has a legend of its own, with its own mark's symbol.
    ls = inner((line(color="#338ced", label="A line") + dots(color="#e76624", label="Dots")) * facet)
    es = entries(ls)
    @test first.(es) == ["A line", "Dots"] && allunique(ch for (_, (ch, _)) in es)
    @test all(((l, (_, e)),) -> e["scale"]["domain"] == [l], es)
    @test es[1][2][2]["legend"]["symbolType"] == "stroke" && !haskey(es[2][2][2]["legend"], "symbolType")
    # Beside a band, which leaves the line its dash and the points their colour.
    ls = inner((band(color=:gray, alpha=0.2, label="Band") + line(color="#2a9d5c", linewidth=3, label="Line") +
        dots(color="#e76624", markersize=12, label="Dots")) * facet)
    @test chans(ls) == ["Band" => "opacity", "Line" => "strokeDash", "Dots" => "fill"]
    # Each scale gives back the mark's own value, so nothing is redrawn.
    @test [only(e["scale"]["range"]) for (_, (_, e)) in entries(ls)] == [0.2, [1, 0], "#e76624"]
    @test entries(ls)[3][2][2]["legend"]["symbolSize"] == 72

    # Lines alike but for their dash, or bands but for their opacity, share a legend.
    ls = inner((line(color=:ink, label="Solid") + line(color=:ink, linestyle=:dash, label="Dashed")) * facet)
    @test chans(ls) == ["Solid" => "strokeDash", "Dashed" => "strokeDash"]
    @test all(((_, (_, e)),) -> e["scale"]["domain"] == ["Solid", "Dashed"], entries(ls))
    @test allequal(e["legend"] for (_, (_, e)) in entries(ls)) && haskey(entries(ls)[1][2][2]["legend"], "symbolSize")
    ls = inner((band(color=:gray, alpha=0.2, label="95%") + band(color=:gray, alpha=0.4, label="50%")) * facet)
    @test chans(ls) == ["95%" => "opacity", "50%" => "opacity"]

    # A mapped dash leaves the entry another channel.
    ls = inner((xy * mapping(; linestyle=:k) * visual(Lines) + line(color="#e76624", label="Bound")) * facet)
    @test chans(ls) == ["Bound" => "stroke"]

    # More colours than channels: they share a legend of their colours, beside a mapped one too.
    colours = ["#338ced", "#e76624", "#2a9d5c", "#aa3377", "#777777"]
    many = reduce(+, [line(color=c, label=c) for c in colours])
    mapped = xy * mapping(; color=:k) * visual(Scatter)
    for other in (dots(color=:ink, label="Observed"), dots(color=:ink, label="Observed") + mapped)
        ls = inner((many + other) * facet)
        @test chans(ls) == [[c => "stroke" for c in colours]; "Observed" => "strokeDash"]
        @test all(((c, (_, e)),) -> c == "Observed" || e["scale"]["range"] == colours, entries(ls))
    end
    # Lines that differ in width as well cannot: the ones past the last channel get a warning.
    odd = reduce(+, [line(color=c, linewidth=i, label=c) for (i, c) in enumerate(colours)])
    vl = @test_logs (:warn, r"gives \"#aa3377\", \"#777777\" no legend entry") match_mode=:any to_vegalite((odd + mapped) * facet)
    @test chans(vl["spec"]["layer"]) == ["#338ced" => "strokeDash", "#e76624" => "stroke", "#2a9d5c" => "strokeWidth"]
    # A width from the figure's config is not restated, which would redraw the line.
    wide = (line(label="A") + line(color=:ink, label="B") + line(color=:ink, linewidth=3, label="C")) * facet
    @test last.(chans(inner(wide))) == ["strokeDash", "strokeWidth", "opacity"]
    @test last.(chans(inner(wide * config(config=(; line=(; strokeWidth=5)))))) == ["strokeDash", "opacity", "strokeWidth"]

    # A sparse grid's padding rows stay hidden, and the symbol keeps the mark's opacity.
    grid = mapping(; row=:r => sorter("r2", "r1"), col=:c => sorter("c2", "c1"))
    ribbon = d * mapping(:x, :y) * lineribbon(bands=[:lo => :hi]) * visual(; label="Model") * grid
    (_, (ch, e)), = entries(inner(ribbon))
    @test ch == "strokeDash" && e["legend"]["symbolOpacity"] == 1
    (_, (ch, e)), = entries(inner(ribbon * config(config=(; line=(; strokeDash=[4, 2])))))
    @test ch == "strokeWidth" && e["condition"] == Dict("test" => "datum.__aov_pad", "value" => 0)
end

@testitem "label legends and readout names in the browser" setup=[AoVChrome] tags=[:labels, :browser] begin
    using AlgebraOfVega, JSON
    import AlgebraOfGraphics
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-layer-labels-") do dir
            t = collect(1.0:12)
            obs = data((; t, y=[1.0, 2, 1.5, 3, 2.5, 3.2, 3.0, 3.8, 4.1, 3.9, 4.6, 5.0])) * mapping(:t => "Time", :y => "Level") *
                visual(Scatter; color=:ink, label="Observed")
            ref = data((; t, y=0.35 .* t .+ 0.8)) * mapping(:t => "Time", :y => "Level") * visual(Lines; color="#8a8a85", linestyle=:dash, label="Reference")
            win = data((; a=[8.0], b=[12.0])) * mapping(:a, :b) * visual(VSpan; color=:ink, alpha=0.06, label="Forecast window")
            fc = data((; t=repeat(t, 2), y=vcat(0.4 .* t .+ 0.5, 0.45 .* t .+ 0.7), g=repeat(["A", "B"], inner=12))) *
                mapping(:t => "Time", :y => "Level"; color=:g => "Scenario") * visual(Lines)
            fit = data((; t, y=0.4 .* t .+ 0.6)) * mapping(:t => "Time", :y => "Level") * visual(Lines; linewidth=2, label="Fitted")
            large = data((; t, y=0.4 .* t .+ 0.6)) * mapping(:t => "Time", :y => "Level") * visual(Scatter; markersize=20, label="Large")
            page = [vdraw((win + ref + fc + obs) * config(width=600, height=220); id="ll-fig"),
                vdraw((ref + fit + obs) * config(width=600, height=160, config=(; legend=(; orient="top"))); id="ll-top"),
                vdraw((ref + fit + large) * config(width=600, height=160, config=(; legend=(; orient="top"))); id="ll-top-large"),
                auto_remap_node("ll-picker", (fc + ref + obs) * config(width=600, height=200); dims=["g" => "Scenario"]),
                vdraw((data((; x=[1.0, 2, 1, 2], y=[1.0, 2, 2, 1], g=["a", "a", "b", "b"])) * mapping(:x, :y; layout=:g) *
                    (visual(Lines; color="#338ced", label="A line") + visual(Scatter; color="#e76624", label="Dots") +
                     visual(Scatter; color=:ink, marker=:diamond, label="Ink"))) * config(columns=2, width=150, height=100); id="ll-facet")]
            head = join(html(n) for n in vega_head(; source=:inline))
            driver = """
            (async function () {
                const out = {errors: []};
                window.addEventListener('error', e => out.errors.push(String(e.message)));
                const pause = () => new Promise(r => setTimeout(r, 10));
                for (let i = 0; i < 500 && !(AoV.views['ll-fig'] && !AoV._inFlight['ll-fig']); i++) await pause();
                const view = AoV.views['ll-fig'];
                // Legend titles and labels, in drawing order.
                const legendsOf = v => {
                    const legends = [];
                    (function walk(it) {
                        if (it.mark && it.mark.role === 'legend-title' && it.text) legends.push('#' + it.text);
                        if (it.mark && it.mark.role === 'legend-label' && it.datum) legends.push(it.datum.label);
                        (it.items || []).forEach(walk);
                    })(v.scenegraph().root);
                    return legends;
                };
                out.legends = legendsOf(view);
                // Where each entry's symbol and label are drawn, from the top of the figure.
                const entriesOf = v => {
                    const entries = {};
                    (function walk(it, y) {
                        const m = it.mark || {};
                        if ((m.role === 'legend-symbol' || m.role === 'legend-label') && it.datum) {
                            const e = entries[it.datum.value] = entries[it.datum.value] || {};
                            if (m.role === 'legend-label') e.label = y + it.y;
                            else Object.assign(e, {symbol: y + it.y, size: it.size, row: m.clip ? m.group.height : null,
                                // As drawn: its bounds also count room for mitred corners.
                                drawn: it.strokeWidth + (it.shape === 'stroke' ? 0 : Math.sqrt(it.size))});
                        }
                        const dy = m.marktype === 'group' ? it.y || 0 : 0;
                        (it.items || []).forEach(c => walk(c, y + dy));
                    })(v.scenegraph().root, 0);
                    return entries;
                };
                out.entries = {};
                for (const id of ['ll-top', 'll-top-large']) {
                    for (let i = 0; i < 500 && !(AoV.views[id] && !AoV._inFlight[id]); i++) await pause();
                    out.entries[id] = entriesOf(AoV.views[id]);
                }
                // A faceted figure's entries: each symbol as drawn.
                for (let i = 0; i < 500 && !(AoV.views['ll-facet'] && !AoV._inFlight['ll-facet']); i++) await pause();
                out.facet = [];
                (function walk(it) {
                    if (it.mark && it.mark.role === 'legend-symbol' && it.datum)
                        out.facet.push([it.datum.label, it.shape || 'circle', it.shape === 'stroke' ? it.stroke : it.fill]);
                    (it.items || []).forEach(walk);
                })(AoV.views['ll-facet'].scenegraph().root);
                // The channel picker re-lowers in the browser: the entries stay.
                for (let i = 0; i < 500 && !(AoV.views['ll-picker'] && !AoV._inFlight['ll-picker']); i++) await pause();
                const before = AoV.views['ll-picker'];
                AoV.remapEncoding('ll-picker', {color: null});
                for (let i = 0; i < 500 && !(AoV.views['ll-picker'] && AoV.views['ll-picker'] !== before && !AoV._inFlight['ll-picker']); i++) await pause();
                out.picked = legendsOf(AoV.views['ll-picker']);
                // The readout at x = 9: pointer at that x, inside the plot.
                const canvas = document.querySelector('#ll-fig canvas');
                const rect = canvas.getBoundingClientRect(), origin = view.origin(), pad = view.padding();
                const opts = {bubbles: true, cancelable: true, clientX: rect.left + origin[0] + pad.left + view.scale('x')(9),
                    clientY: rect.top + origin[1] + pad.top + 60, pointerId: 1, isPrimary: true, pointerType: 'mouse'};
                canvas.dispatchEvent(new PointerEvent('pointermove', opts));
                canvas.dispatchEvent(new MouseEvent('mousemove', opts));
                await pause(); await pause();
                const b = document.querySelector('#ll-fig .aov-readout');
                out.readout = b && b.style.display !== 'none' ? b.innerText.split('\\n').map(s => s.trim()).filter(Boolean) : null;
                const pre = document.createElement('pre'); pre.id = 'aov-layer-labels';
                pre.textContent = JSON.stringify(out); document.body.appendChild(pre);
            })();
            """
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body style='width:900px'>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,800
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-layer-labels\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                r = JSON.parse(replace(result[1], "&quot;" => "\"", "&amp;" => "&"))
                @info "layer labels" r
                @test isempty(r["errors"])
                # The colour legend first, then the labelled layers in layer order.
                # (Vega's scenegraph holds a legend's title after its entries.)
                @test filter(!startswith("#"), r["legends"]) == ["A", "B", "Forecast window", "Reference", "Observed"]
                @test filter(startswith("#"), r["legends"]) == ["#Scenario"]  # the label legends are untitled
                @test r["picked"] == ["Reference", "Observed"]
                # One entry per label for the whole figure, each in its own layer's colour and shape.
                @test first.(r["facet"]) == ["A line", "Dots", "Ink"]
                @test [f[2] for f in r["facet"]] == ["stroke", "circle", "diamond"]
                @test [f[3] for f in r["facet"][1:2]] == ["#338ced", "#e76624"] && !(r["facet"][3][3] in ("#338ced", "#e76624", "transparent"))
                # Above the plot the entries stand on one line, symbols and labels, and
                # no symbol is cut by its row.
                for (id, names) in ("ll-top" => ["Reference", "Fitted", "Observed"], "ll-top-large" => ["Reference", "Fitted", "Large"])
                    e = r["entries"][id]
                    @test sort(collect(keys(e))) == sort(names)
                    ys = [e[n][k] for n in names for k in ("symbol", "label")]
                    @test maximum(ys) - minimum(ys) < 0.5
                    @test e["Reference"]["size"] == e["Fitted"]["size"] == 441
                    @test all(n -> e[n]["drawn"] <= e[n]["row"], names)
                end
                rows = something(r["readout"], String[])
                @test any(startswith("Reference: "), rows) && any(startswith("Observed: 4.1"), rows)
                @test !any(startswith("Level"), rows)
            end
        end
    end
end
