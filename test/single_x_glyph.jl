# A ribbon's group at a single x has no line or band, so it is drawn as a point
# with its intervals (`single_x_glyph`). The browser picks those groups from the
# rows it draws: a page that fills the table (`AoV.updateData`) brings groups Julia
# never saw, and the figure was refused or drew nothing for them (snag
# `a-figure-whose-p-a117485b`).
using TestItemRunner

@testsnippet AoVSingleXFixtures begin
    using AlgebraOfVega
    import AlgebraOfVega.JSON
    # One row per dose and line, two intervals around each median.
    table(doses) = let r = [(; dose, line, panel, med=10.0k + dose) for (k, (line, panel, ds)) in enumerate(doses) for dose in ds]
        (; dose=Float64[x.dose for x in r], line=String[x.line for x in r], panel=String[x.panel for x in r],
            lo=Float64[x.med - 2 for x in r], q25=Float64[x.med - 1 for x in r], med=Float64[x.med for x in r],
            q75=Float64[x.med + 1 for x in r], hi=Float64[x.med + 2 for x in r])
    end
    several = table([("A", "p", 1:4), ("B", "p", 1:4), ("C", "q", 1:4)])
    one_x = table([("A", "p", 1:1), ("B", "p", 1:4), ("C", "q", 1:4)])
    none = table(Tuple{String,String,UnitRange{Int}}[])
    bands = [:lo => :hi, :q25 => :q75]
    curve(d; kw...) = d * mapping(:dose, :med; color=:line) * lineribbon(; bands, probs=[0.95, 0.5], point=:median, kw...)
    glyph(vl) = [l for l in get(vl, "layer", Any[]) if get(l, "_lr_glyph", false)]
    mark_types(ls) = [l["mark"]["type"] for l in ls]
    counted_by(l) = only(t for t in l["transform"] if haskey(t, "joinaggregate"))["groupby"]
end

@testitem "a ribbon a page fills is ready for a group at one x" setup=[AoVSingleXFixtures] tags=[:translation, :ribbon, :named_tables, :regression] begin
    for (what, d) in ("named, one x" => data(one_x; name="bands"), "named, several x" => data(several; name="bands"),
                      "named, typed-empty" => data(none; name="bands"), "typed-empty" => data(none),
                      "by address" => data(by_url(one_x, "/bands.json")), "unnamed, one x" => data(one_x))
        vl = to_vegalite(curve(d))
        @testset "$what" begin
            @test mark_types(glyph(vl)) == ["rule", "rule", "point"]
            # The count comes before the filter that reads it, by colour.
            @test all(l -> counted_by(l) == ["line"] &&
                Dict("filter" => "datum.__aov_x_count === 1") in l["transform"], glyph(vl))
            # The rows stay the table's own.
            @test all(r -> collect(keys(r)) == ["dose", "line", "panel", "lo", "q25", "med", "q75", "hi"],
                get(vl["data"], "values", []))
            # The interval drawing shows such a group beside the others.
            view = get(vl["_aov"], "ribbonView", nothing)
            @test isnothing(view) || isempty(glyph(view["alt"]))
            @test isempty(glyph(to_vegalite(curve(d; single_x_glyph=false))))
        end
    end
    # An unnamed table with rows, none of them such a group, needs no glyph.
    @test isempty(glyph(to_vegalite(curve(data(several)))))
    # Facets and details split the lines too.
    vl = to_vegalite(data(none; name="bands") * mapping(:dose, :med; color=:line, col=:panel) *
        lineribbon(; bands, detail=[:hi]))
    @test length(glyph(vl["spec"])) == 3
    @test all(l -> counted_by(l) == ["line", "panel", "hi"], glyph(vl["spec"]))
end

@testitem "a glyph no row needs yet changes nothing else of the figure" setup=[AoVSingleXFixtures] tags=[:translation, :ribbon, :named_tables, :regression] begin
    text(vl) = AlgebraOfVega._vl_json(vl)
    function without_glyph(vl)
        delete!(vl["data"], "name")
        view = get(get(vl, "_aov", Dict()), "ribbonView", Dict())
        haskey(view, "alt") && delete!(view["alt"]["data"], "name")
        filter!(l -> !get(l, "_aovStandby", false), vl["layer"])
        vl
    end
    # The legend's symbols, a label's entry and the "Show intervals" switch look at
    # the layers that draw. `ribbon` has no line, so a rule would be its strongest.
    for figure in (curve,
                   d -> d * mapping(:dose, :med; color=:line) * ribbon(; bands),
                   d -> d * mapping(:dose, :med) * ribbon(; bands) * visual(; label="Model"),
                   d -> d * mapping(:dose, :med) * lineribbon(; bands) * visual(; label="Model"))
        named = to_vegalite(figure(data(several; name="bands")))
        @test length(glyph(named)) == 3
        @test text(without_glyph(named)) == text(to_vegalite(figure(data(several))))
        @test intervals_switch(figure(data(several; name="bands"))) == intervals_switch(figure(data(several)))
    end
    # A file keeps its rows, so it has no layers in reserve.
    file(t) = AlgebraOfVega._with_rows_inline(() -> to_vegalite(curve(data(t; name="bands")); interactive=false))
    @test isempty(glyph(file(several))) && length(glyph(file(one_x))) == 3
end

@testitem "each line of a filled ribbon is drawn once, in both drawings" setup=[AoVChrome, AoVSingleXFixtures] tags=[:ribbon, :named_tables, :browser, :regression] begin
    using HTMXObjects
    include("browser_checks.jl")
    sized = config(width=320, height=140)
    # Beside a table of its own in merged panels: an observation at another dose
    # is no x of the ribbon's.
    beside = (data(one_x) * mapping(:dose, :med; color=:line) * lineribbon(; bands) +
        data((; dose=[2.0, 3.0], med=[11.0, 12.0], line=["A", "A"], panel=["p", "p"])) *
            mapping(:dose, :med; color=:line) * visual(Scatter)) * mapping(; col=:panel)
    facets = data(none; name="bands") * mapping(:dose, :med; color=:line, col=:panel) * lineribbon(; bands)
    plots = ["sx-empty" => curve(data(none; name="bands")), "sx-off" => curve(data(none; name="bands"); single_x_glyph=false),
        "sx-known" => curve(data(several; name="bands")), "sx-facets" => facets, "sx-beside" => beside,
        "sx-recolour" => curve(data(one_x)), "sx-plain" => data(one_x; name="bands") * mapping(:dose, :med) * lineribbon(; bands)]
    rows(t) = [Dict(string(k) => t[k][i] for k in keys(t)) for i in eachindex(t.dose)]
    fixture = (; one_day=rows(table([("A", "p", 1:1), ("B", "p", 1:1), ("C", "q", 1:1)])), one_x=rows(one_x),
        several=rows(several), one_panel=rows(table([("A", "p", 1:1), ("A", "q", 1:4)])))
    capture = "<script>window.AOV_WARNINGS=[];['warn','error'].forEach(k=>{const o=console[k];console[k]=function(){" *
        "window.AOV_WARNINGS.push([...arguments].map(String).join(' '));return o.apply(console,arguments);};});</script>"
    body = join(html(to_node(fig * sized; id)) for (id, fig) in plots) *
        "<script>window.AOV_FIXTURE=" * JSON.json(fixture) * ";" * read(joinpath(@__DIR__, "plot_browser.js"), String) * "</script>"
    browser_checks(body, joinpath(@__DIR__, "single_x_glyph.js"), "single-x-results";
        min_checks=42, before_head=capture, window_size="1100,2400", budget=30000)
end
