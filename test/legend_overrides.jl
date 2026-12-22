using TestItemRunner

# AoG's `visual(...; legend=(; markersize=12))` restyles the symbols a layer
# contributes to the legends, not its marks: a small point is easy to find in the
# key. Before, AoV ignored `legend` with a warning (snag `top-key-start-an-755ed1a1`).
@testitem "visual(...; legend) restyles a label's entry, not its marks" tags=[:labels, :legend, :regression] begin
    using AlgebraOfVega
    channels = ("strokeDash", "opacity", "strokeWidth", "size", "shape", "stroke", "fill")
    t = collect(1.0:5)
    xy = data((; t, y=[1.0, 2, 1.5, 3, 2.5], k=["u", "u", "v", "v", "v"], g=["a", "a", "a", "b", "b"])) * mapping(:t, :y)
    layers(spec) = (vl = to_vegalite(spec); get(vl, "layer", [vl]))
    # `(channel, encoding)` of each unit's entry.
    entry(l) = only([(ch, e) for ch in channels for e in (get(l["encoding"], ch, nothing),)
        if e isa Dict && haskey(e, "datum")])
    symbol(e) = Dict(ch => v["value"] for (ch, v) in e["legend"]["encoding"]["symbols"])
    plain(l) = filter(kv -> !(first(kv) in ("_aov_legend", "encoding")), l)

    # The report's key: a 9 px dot beside a 5.2 px point, without a warning.
    prior = xy * visual(Lines; color="#b8b8b3", linewidth=2, label="Declared prior")
    dot(; kw...) = xy * visual(Scatter; markersize=5.2 * sqrt(2), strokecolor=:background, strokewidth=1.5,
        color="#1c6fb8", label="Chosen setting", kw...)
    was = layers(prior + dot())
    ls = @test_logs layers(prior + dot(legend=(; markersize=9 * sqrt(2))))
    @test entry(was[2])[2]["legend"]["symbolSize"] ≈ 27.04
    @test entry(ls[2])[2]["legend"]["symbolSize"] ≈ 81
    @test plain(ls[2]) == plain(was[2]) && ls[1] == was[1]  # the marks and the other entry stay

    # Each attribute under AoG's name, on the symbol of the layer's mark.
    ch, e = entry(only(layers(dot(legend=(; color=:red, strokecolor="green", strokewidth=3, alpha=0.5)))))
    @test e["legend"]["symbolStrokeWidth"] == 3 && e["legend"]["symbolOpacity"] == 0.5
    @test symbol(e) == Dict("fill" => "red", "stroke" => "green")
    ch, e = entry(only(layers(xy * visual(Scatter; filled=false, label="Hollow", legend=(; color="red")))))
    @test symbol(e) == Dict("stroke" => "red")
    thin(; kw...) = xy * visual(Lines; color="#333333", linewidth=0.3, label="Thin", kw...)
    ch, e = entry(only(layers(thin(legend=(; linewidth=2.5, color="red")))))
    @test ch == "strokeDash" && e["legend"]["symbolStrokeWidth"] == 2.5 && symbol(e) == Dict("stroke" => "red")
    # Its scale draws a channel over any legend key, so a restyled dash or opacity
    # leaves the entry another channel, whose scale gives back the mark's own value.
    ch, e = entry(only(layers(thin(legend=(; linestyle=:dash)))))
    @test ch == "stroke" && e["scale"]["range"] == ["#333333"] && e["legend"]["symbolDash"] == [6, 6]
    @test e["legend"]["symbolSize"] == 441  # long enough for the dash to show
    band = data((; t, lo=t .- 1, hi=t .+ 1)) * mapping(:t, :lo, :hi)
    ch, e = entry(only(layers(band * visual(Band; color="gray", alpha=0.1, label="95%", legend=(; alpha=0.6)))))
    @test ch == "fill" && e["scale"]["range"] == ["gray"] && e["legend"]["symbolOpacity"] == 0.6
    # An attribute another kind of symbol takes is left out, as in Makie.
    @test entry(only(layers(thin(legend=(; markersize=20))))) == entry(only(layers(thin())))

    # Layers sharing a label share one symbol: the layer that restyles it draws it.
    both = layers(xy * visual(Lines; label="Fit") + xy * visual(Scatter; label="Fit", legend=(; markersize=16)))
    @test !any(ch -> haskey(both[1]["encoding"], ch), ("strokeDash", "stroke"))
    @test entry(both[2])[2]["legend"]["symbolSize"] == 128
    # `visible=false` leaves a layer without an entry; its readout name stays.
    hidden = layers(prior + dot(legend=(; visible=false)))
    @test entry(hidden[1])[2]["datum"] == "Declared prior" && hidden[2]["_aov_label"] == "Chosen setting"
    @test !any(e -> e isa Dict && haskey(e, "datum"), values(hidden[2]["encoding"]))
    # The rows stay equally tall, whatever the symbols.
    big = [entry(l)[2]["legend"] for l in layers(prior + dot(legend=(; markersize=30)))]
    @test allequal(l["clipHeight"] for l in big) && big[1]["clipHeight"] == 23  # √450 + 1.5

    # Faceted: labels alike but for an override have an entry each.
    faceted = to_vegalite((thin() + xy * visual(Lines; color="#333333", linewidth=0.3, linestyle=:dot, label="Dotted",
        legend=(; linewidth=2))) * mapping(layout=:g))["spec"]["layer"]
    es = entry.(faceted)
    @test allunique(first.(es)) && [get(e["legend"], "symbolStrokeWidth", nothing) for (_, e) in es] == [0.3, 2]

    # What no symbol takes is reported; anything but attributes is refused.
    @test_logs (:warn, r"legend=…\)` sets `marker=:rect`, which no legend symbol takes") match_mode=:any layers(dot(legend=(; marker=:rect)))
    @test_logs (:warn, r"sets `color=:ink`") match_mode=:any layers(dot(legend=(; color=:ink)))
    @test_throws ArgumentError layers(dot(legend=12))
end

@testitem "visual(...; legend) restyles a mapped scale's legend" tags=[:legend, :regression] begin
    using AlgebraOfVega
    d = data((; x=[1.0, 2, 1, 2], y=[1.0, 2, 2, 1], g=["a", "a", "b", "b"], h=["u", "v", "u", "v"]))
    pts(; kw...) = d * mapping(:x, :y; color=:g) * visual(Scatter; kw...)
    lines(; kw...) = d * mapping(:x, :y; color=:g) * visual(Lines; kw...)
    layers(spec) = (vl = to_vegalite(spec); get(vl, "layer", [vl]))
    legend(l, ch="color") = get(l["encoding"][ch], "legend", Dict())

    # AoG's own example: small points, large in the legend.
    one = only(layers(pts(markersize=5, legend=(; markersize=15))))
    @test legend(one)["symbolSize"] == 112.5 && one["mark"]["size"] == 12.5
    @test one["_aovSwatch"]["symbolSize"] == 112.5  # kept when the channel picker moves the colour
    # The entries of a colour legend dim through opacity when one is clicked, so a
    # symbol's own opacity goes to its paint.
    faint = legend(only(layers(pts(alpha=0.1, legend=(; alpha=1)))))
    @test faint["symbolOpacity"] == 1 && !haskey(faint, "encoding")
    half = legend(only(layers(pts(alpha=0.1, legend=(; alpha=0.5)))))
    @test half["symbolOpacity"] == 1 &&
        half["encoding"]["symbols"] == Dict("fillOpacity" => Dict("value" => 0.5), "strokeOpacity" => Dict("value" => 0.5))
    # A legend key the figure sets wins.
    set = pts(legend=(; markersize=15)) * config(encoding=(; color=(; legend=(; symbolSize=60))))
    @test legend(only(layers(set)))["symbolSize"] == 60

    # Of several layers under one legend, the one that restyles its symbol draws it.
    for l in layers(lines() + pts(markersize=5, legend=(; markersize=15)))
        @test legend(l)["symbolType"] == "circle" && legend(l)["symbolSize"] == 112.5
    end
    for l in layers(pts() + lines(linewidth=0.5, legend=(; linewidth=3)))
        @test legend(l)["symbolType"] == "stroke" && legend(l)["symbolStrokeWidth"] == 3
    end
    for l in layers(d * mapping(:x, :y; color=:g) * lineribbon(probs=[0.5]) * visual(; legend=(; linewidth=5)))
        @test legend(l)["symbolType"] == "stroke" && legend(l)["symbolStrokeWidth"] == 5
    end
    # A hidden layer leaves it to the others; with none left there is no legend.
    for l in layers(pts(legend=(; visible=false)) + lines(linewidth=4))
        @test legend(l)["symbolType"] == "stroke" && legend(l)["symbolStrokeWidth"] == 4
    end
    @test legend(only(layers(pts(legend=(; visible=false))))) === nothing
    shapes(; kw...) = d * mapping(:x, :y; marker=:h) * visual(Scatter; kw...)
    @test legend(only(layers(shapes(legend=(; visible=false)))), "shape") === nothing
    @test all(l -> legend(l, "shape") !== nothing, layers(shapes(legend=(; visible=false)) + shapes()))

    # A marker legend takes them too, and keeps its shapes.
    shaped = only(layers(d * mapping(:x, :y; marker=:h) * visual(Scatter; legend=(; markersize=15, color="red"))))
    @test legend(shaped, "shape")["symbolSize"] == 112.5 && !haskey(legend(shaped, "shape"), "symbolType")
    @test legend(shaped, "shape")["encoding"]["symbols"]["fill"]["value"] == "red"
    # Without overrides nothing changes.
    @test !haskey(only(layers(pts())), "_aovSwatch") && !haskey(only(layers(pts())), "_aov_legend")
end

# The key above a captioned chart started at the plot's left edge, 19 to 53 px right of
# the heading, by the width of the y labels (snag `top-key-start-an-755ed1a1`).
@testitem "a legend above or below the plot starts at the figure's left edge" tags=[:legend, :regression] begin
    using AlgebraOfVega
    base = data((; x=[1, 2], y=[1, 2], g=["a", "b"])) * mapping(:x, :y; color=:g) * visual(Scatter)
    layout(legend) = to_vegalite(base * config(config=(; legend)))["config"]["legend"]["layout"]
    edge = Dict("frame" => "bounds")
    @test layout((; orient="top")) == Dict("top" => edge, "bottom" => edge)
    # A legend that sets its own place keeps it, for one side or for all.
    @test layout((; layout=(; top=(; frame="group")))) == Dict("top" => Dict("frame" => "group"), "bottom" => edge)
    @test layout((; layout=(; bottom=(; anchor="middle")))) == Dict("top" => edge, "bottom" => Dict("anchor" => "middle"))
    @test layout((; layout=(; anchor="middle"))) == Dict("anchor" => "middle")
    @test layout((; layout=(; offset=4, top=(; margin=12)))) ==
        Dict("offset" => 4, "top" => Dict("frame" => "bounds", "margin" => 12), "bottom" => edge)
    # The caller's own table is not written into.
    own = Dict("legend" => Dict("layout" => Dict("offset" => 4)))
    to_vegalite(base * config(config=own))
    @test own == Dict("legend" => Dict("layout" => Dict("offset" => 4)))
end

@testitem "sdraw hands visual(...; legend) to AlgebraOfGraphics" tags=[:legend, :static] begin
    using AlgebraOfVega
    import AlgebraOfGraphics, Makie
    d = data((; x=[1.0, 2], y=[1.0, 2]))
    dot = d * mapping(:x, :y) * visual(Scatter; markersize=5, label="Dot", legend=(; markersize=15, color=:ink))
    figure = Makie.Figure()
    AlgebraOfGraphics.legend!(figure[1, 2], sdraw!(figure[1, 1], dot))
    key = only(b for b in figure.content if b isa Makie.Legend)
    element = only(only(only(key.entrygroups[])[2]).elements)
    @test Makie.to_value(element.attributes[:markersize]) == 15
    @test Makie.to_color(Makie.to_value(element.attributes[:markercolor])) == Makie.to_color(AlgebraOfVega._static_color(:ink))
end

@testitem "legend overrides and a key at the figure's left edge in the browser" setup=[AoVChrome] tags=[:legend, :browser] begin
    using AlgebraOfVega, JSON
    using HTMXObjects
    html(x) = sprint(show, MIME"text/html"(), x)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-legend-overrides-") do dir
            t = collect(-2.0:0.2:7)
            curve = data((; t, y=0.27 .* exp.(-(t .- 2.5) .^ 2 ./ 5))) * mapping(:t => "Value", :y => "Probability density")
            chosen = data((; t=[2.5], y=[0.27])) * mapping(:t => "Value", :y => "Probability density")
            key(; kw...) = curve * visual(Lines; color="#b8b8b3", linewidth=2, label="Declared prior") +
                chosen * visual(Scatter; color="#1c6fb8", markersize=5.2 * sqrt(2), strokecolor=:background, strokewidth=1.5,
                    label="Chosen setting", kw...)
            top(; layout...) = config(width=500, height=160,
                config=(; legend=(; orient="top", offset=30, layout...), axisY=(; titleAngle=0, titleAlign="left", titleY=-9)))
            plot_edge = top(; layout=(; top=(; frame="group")))
            large = (; markersize=9 * sqrt(2))
            groups = data((; x=repeat(1.0:4, 2), y=collect(1.0:8), g=repeat(["A", "B"], inner=4))) * mapping(:x, :y; color=:g)
            band = data((; t, lo=fill(0.05, length(t)), hi=fill(0.1, length(t)))) * mapping(:t, :lo, :hi) *
                visual(Band; color="gray", alpha=0.1, label="Band", legend=(; alpha=0.6))
            caption(title) = CaptionSpec(; title, short="A test figure.")
            page = [with_plot_caption(key() * plot_edge, caption("At the plot's edge"); plot_id="lo-plain"),
                with_plot_caption(key(legend=large) * top(), caption("At the figure's edge"); plot_id="lo-left"),
                vdraw(groups * visual(Scatter; markersize=5, alpha=0.2, legend=(; markersize=15, alpha=0.5)) * config(width=300, height=120); id="lo-mapped"),
                vdraw(groups * visual(Scatter; legend=(; visible=false)) * config(width=300, height=120) +
                    groups * visual(Lines; linewidth=3); id="lo-hidden"),
                vdraw((band + curve * visual(Lines; color="black", label="Dashed", legend=(; linestyle=:dash))) * config(width=300, height=120); id="lo-moved")]
            driver = """
            (async function () {
                const out = {errors: [], figures: {}};
                window.addEventListener('error', e => out.errors.push(String(e.message)));
                const pause = () => new Promise(r => setTimeout(r, 10));
                for (const id of ['lo-plain', 'lo-left', 'lo-mapped', 'lo-hidden', 'lo-moved']) {
                    for (let i = 0; i < 500 && !(AoV.views[id] && !AoV._inFlight[id]); i++) await pause();
                    const view = AoV.views[id], fig = {symbols: {}, left: 1e9, key: 1e9, title: null};
                    (function walk(it, x) {
                        const m = it.mark || {};
                        if (m.role === 'legend-symbol' && it.datum) fig.symbols[it.datum.label] = {shape: it.shape || 'circle',
                            size: it.size, width: it.strokeWidth, dash: it.strokeDash || null, fill: it.fill, opacity: it.opacity, fillOpacity: it.fillOpacity ?? 1};
                        if (m.role === 'legend' && it.bounds) fig.key = Math.min(fig.key, x + it.bounds.x1);
                        if (m.role === 'axis-title' && it.text === 'Probability density') fig.title = x + it.bounds.x1;
                        if (m.role === 'axis-label' && it.align === 'right') fig.left = Math.min(fig.left, x + it.bounds.x1);
                        const dx = m.marktype === 'group' ? it.x || 0 : 0;
                        (it.items || []).forEach(c => walk(c, x + dx));
                    })(view.scenegraph().root, view.origin()[0] + view.padding().left);
                    // The drawn points, which no override may change.
                    fig.points = [];
                    (function walk(it) {
                        if (it.mark && it.mark.role === 'mark' && it.mark.marktype === 'symbol') fig.points.push(it.size);
                        (it.items || []).forEach(walk);
                    })(view.scenegraph().root);
                    out.figures[id] = fig;
                }
                const pre = document.createElement('pre'); pre.id = 'aov-legend-overrides';
                pre.textContent = JSON.stringify(out); document.body.appendChild(pre);
            })();
            """
            head = join(html(n) for n in vega_head(; source=:inline))
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body style='width:900px'>" * join(html(p) for p in page) * "<script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1000,800
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-legend-overrides\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                r = JSON.parse(replace(result[1], "&quot;" => "\"", "&amp;" => "&"))
                @test isempty(r["errors"])
                figs = r["figures"]
                # The key starts at the figure's left edge, where the level y title
                # starts too, or with `frame="group"` at the plot's, right of the y labels.
                @test figs["lo-plain"]["key"] > figs["lo-plain"]["left"] + 15
                @test abs(figs["lo-left"]["key"] - min(figs["lo-left"]["left"], figs["lo-left"]["title"])) < 4
                # The dot is 9 px across in the key, and the point as small as before.
                @test figs["lo-left"]["symbols"]["Chosen setting"]["size"] ≈ 81
                @test figs["lo-plain"]["symbols"]["Chosen setting"]["size"] ≈ 27.04
                @test figs["lo-left"]["points"] ≈ [27.04] && figs["lo-left"]["points"] == figs["lo-plain"]["points"]
                for g in ("A", "B")
                    s = figs["lo-mapped"]["symbols"][g]
                    @test s["size"] == 112.5 && s["opacity"] * s["fillOpacity"] ≈ 0.5
                    @test figs["lo-hidden"]["symbols"][g]["shape"] == "stroke" && figs["lo-hidden"]["symbols"][g]["width"] == 3
                end
                moved = figs["lo-moved"]["symbols"]
                @test moved["Band"]["opacity"] == 0.6 && moved["Band"]["fill"] == "gray"
                @test moved["Dashed"]["dash"] == [6, 6]
            end
        end
    end
end
