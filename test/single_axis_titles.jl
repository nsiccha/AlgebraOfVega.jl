using TestItemRunner

# AlgebraOfGraphics draws one x label under a faceted grid and one y label
# beside it when every panel has the same one (`facet=(; singlexlabel,
# singleylabel)`, `automatic` by default). Vega-Lite titled each panel's axis,
# so a `col=` grid or a `layout=` wrap repeated its x title under every column,
# and narrow panels' titles ran into each other (snag viewed-portfolio-6a804061,
# Portfolio's soil-carbon card). The title now goes to the facet header on that
# side when that header's own title is hidden.
@testsnippet AoVSingleTitles begin
    using AlgebraOfVega
    const A = AlgebraOfVega
    rows = (; x=repeat([1.0, 2.0, 3.0], 4), y=collect(1.0:12.0), group=repeat(["A", "B"], inner=3, outer=2),
        panel=repeat(["P", "Q"], inner=6), row=repeat(["R", "S"], inner=3, outer=2))
    base(; kw...) = data(rows) * mapping(:x => "X title", :y => "Y title"; color=:group, kw...)
    layered = visual(Scatter) + visual(Lines)
    # The facet field defs: (x side, y side).
    function defs(vl)
        facet = get(vl, "facet", nothing)
        if facet isa Dict
            haskey(facet, "field") && return (facet, nothing)
            return (get(facet, "column", nothing), get(facet, "row", nothing))
        end
        enc = vl["encoding"]
        haskey(enc, "facet") && return (enc["facet"], nothing)
        (get(enc, "column", nothing), get(enc, "row", nothing))
    end
    # Every layer's (axis title, encoding title) for channel `ch`.
    function titles(vl, ch)
        out = Any[]
        A._foreach_encoding(e -> push!(out, (get(something(A._as_dict(get(e, "axis", nothing)), Dict()), "title", :absent),
            get(e, "title", :absent))), get(vl, "spec", vl), ch, A._reads_scale)
        out
    end
    spanned(def, text, orient) = def["title"] == text && def["header"]["titleOrient"] == orient &&
        def["header"]["titleFontWeight"] == "normal" && def["header"]["titleFontSize"] == 12
end

@testitem "facet panels share one axis title, as in AlgebraOfGraphics" setup=[AoVSingleTitles] tags=[:regression, :translation] begin
    for (name, spec, xs, ys) in [
            ("col layered", base(; col=:panel => "") * layered, true, false),
            ("col single view", base(; col=:panel => "") * visual(Scatter), true, false),
            ("row", base(; row=:row => "") * layered, false, true),
            ("grid", base(; row=:row => "", col=:panel => "") * layered, true, true),
            ("layout", base(; layout=:panel => "") * layered, true, false),
            ("layout single view", base(; layout=:panel => "") * visual(Scatter), true, false),
            ("unlinked x", base(; col=:panel => "") * layered * config(facet=(; linkxaxes=:none)), true, false)]
        vl = to_vegalite(spec)
        xdef, ydef = defs(vl)
        for (ch, def, on, text, orient) in (("x", xdef, xs, "X title", "bottom"), ("y", ydef, ys, "Y title", "left"))
            if on
                @test spanned(def, text, orient)
                # The axes go untitled; the encodings keep the title the
                # tooltip and the readout name each value by.
                @test all(t -> t == (nothing, text), titles(vl, ch))
            else
                @test all(t -> t == (:absent, text), titles(vl, ch))
            end
        end
    end
    # A title Vega-Lite derives from the field is spanned too.
    vl = to_vegalite(data(rows) * mapping(:x, :y; col=:panel => "") * visual(Scatter))
    @test spanned(defs(vl)[1], "x", "bottom")
    # An axis-only title stays with the encoding when it moves.
    vl = to_vegalite(base(; col=:panel => "") * visual(Scatter) *
        config(encoding=Dict("x" => Dict("axis" => Dict("title" => "Axis title")))))
    @test spanned(defs(vl)[1], "Axis title", "bottom")
    # `font_scale` scales the spanned title as it scales axis titles.
    vl = to_vegalite(base(; col=:panel => "") * visual(Scatter) * config(font_scale=2))
    @test defs(vl)[1]["header"]["titleFontSize"] == 24
end

@testitem "panels keep their own axis titles where AoG would, or a header title is drawn" setup=[AoVSingleTitles] tags=[:regression, :translation] begin
    untouched(vl, ch="x") = all(t -> t[1] === :absent || t[1] isa Dict, titles(vl, ch))
    # AoG's own switch.
    vl = to_vegalite(base(; col=:panel => "") * layered * config(facet=(; singlexlabel=false)))
    @test untouched(vl) && defs(vl)[1]["title"] == ""
    @test !haskey(something(get(defs(vl)[1], "header", nothing), Dict()), "titleOrient")
    vl = to_vegalite(base(; row=:row => "") * layered * config(facet=(; singleylabel=false)))
    @test untouched(vl, "y")
    # The facet header shows the field's name or label: it stays.
    for col in (:panel, :panel => "Scenario")
        shown = to_vegalite(base(; col) * visual(Scatter))
        @test untouched(shown)
        @test !haskey(something(get(defs(shown)[1], "header", nothing), Dict()), "titleOrient")
    end
    # Per-panel titles (`xlabels=`) are each panel's own.
    vl = to_vegalite(base(; col=:panel => "") * visual(Scatter) * config(facet=(; xlabels=:panel)))
    @test all(t -> t[1] isa Dict, titles(vl, "x"))
    # Layers that title the axis differently.
    two = data(rows) * (mapping(:x => "First", :y; col=:panel => "") * visual(Scatter) +
        mapping(:x => "Second", :y; col=:panel => "") * visual(Lines))
    @test untouched(to_vegalite(two))
    # One panel: nothing to span.
    one = data((; x=[1.0, 2.0], y=[1.0, 2.0], panel=["P", "P"])) * mapping(:x => "X title", :y; col=:panel => "") * visual(Scatter)
    @test untouched(to_vegalite(one))
    # No facet at all.
    vl = to_vegalite(base() * visual(Scatter))
    @test vl["encoding"]["x"]["title"] == "X title"
    @test get(something(A._as_dict(get(vl["encoding"]["x"], "axis", nothing)), Dict()), "title", :absent) === :absent
end
