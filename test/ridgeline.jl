using TestItemRunner

# A ridgeline is `density()` with `y=`, one panel per level. Beside other layers
# it had its own lowering, which rebuilt each layer from its first positional and
# ignored the rest of it: a labelled `y=`, `bands=`, `point=:mean`, a colour, the
# layer's own table. Its curves came from Vega-Lite's `density` transform, whose
# shared y axis is sized by the pooled rows, so a narrow level's curve ran off
# the top of its panel.
@testitem "layers beside a ridgeline keep what they were given" tags=[:translation, :facet, :regression] begin
    using AlgebraOfVega
    A = AlgebraOfVega
    # "narrow" is a tenth as wide as "wide", so its curve is ten times as high.
    draws = (; v=[(1.0:40.0); 20.0 .+ (1.0:40.0) ./ 10], g=repeat(["wide", "narrow"], inner=40), s=repeat(["s1", "s2"], 40))
    units(vl) = (out = Any[]; A._foreach_mark_unit(u -> push!(out, u), vl["spec"]); out)
    marks(vl, type) = [u for u in units(vl) if A._mark_type(u["mark"]) == type]
    # The rows a unit draws: its own data, or the shared rows its filter keeps.
    function rows(vl, unit)
        src = match(r"__src === '(\w+)'", string(get(unit, "transform", "")))
        [r for r in get(unit, "data", vl["data"])["values"] if isnothing(src) || get(r, "__src", nothing) == src[1]]
    end
    curve = data(draws) * mapping(:v; y=:g) * density()

    vl = to_vegalite(curve + data(draws) * mapping(:v; y=:g) * pointinterval())
    alone = to_vegalite(curve)
    @test vl["facet"] == alone["facet"] && vl["columns"] == 1
    @test Set(r["g"] for r in vl["data"]["values"]) == Set(["wide", "narrow"])
    # The curves are the plain ridgeline's, so the y axis fits the highest of them.
    dens(vl) = sort([(r["g"], r["val"], r["dens"]) for r in vl["data"]["values"] if haskey(r, "dens")])
    @test dens(vl) == dens(alone) && !isempty(dens(vl))
    @test !any(t -> haskey(t, "density"), Iterators.flatten(get(u, "transform", ()) for u in units(vl)))

    # A label titles; it is not the field.
    labelled = to_vegalite(data(draws) * mapping(:v => "Value"; y=:g => "Group") * (density() + pointinterval()))
    @test labelled["facet"]["field"] == "g"

    # `point=:mean` reaches the point.
    mean_vl = to_vegalite(curve + data(draws) * mapping(:v; y=:g) * pointinterval(point=:mean))
    pt = only(marks(mean_vl, "point"))
    points = Dict(r["g"] => r[pt["encoding"]["x"]["field"]] for r in rows(mean_vl, pt))
    @test points["wide"] ≈ 20.5 && points["narrow"] ≈ 22.05

    # `bands=` reads its own table's columns.
    est = (; g=["wide", "narrow"], q50=[20.0, 22.0], lo=[2.0, 20.2], hi=[39.0, 23.9])
    banded = to_vegalite(curve + data(est) * mapping(:q50; y=:g) * pointinterval(bands=[:lo => :hi]))
    rule = only(marks(banded, "rule"))
    @test rule["encoding"]["x"]["field"] == "lo" && rule["encoding"]["x2"]["field"] == "hi"
    @test sort([r["lo"] for r in rows(banded, rule)]) == [2.0, 20.2]

    # A colour splits the curves and colours the points.
    coloured = to_vegalite(data(draws) * mapping(:v; y=:g, color=:s) * (density() + visual(Scatter)))
    @test all(u -> u["encoding"]["color"]["field"] == "s", [marks(coloured, "area"); marks(coloured, "point"); marks(coloured, "circle")])
    @test Set((r["g"], r["s"]) for r in coloured["data"]["values"] if haskey(r, "dens")) ==
        Set((g, s) for g in ("wide", "narrow") for s in ("s1", "s2"))

    # Each layer draws its own table.
    few = (; v=[5.0, 21.0], g=["wide", "narrow"])
    two = to_vegalite(curve + data(few) * mapping(:v; y=:g) * visual(Scatter))
    dots = only(filter(u -> A._mark_type(u["mark"]) in ("point", "circle"), units(two)))
    @test sort([r["v"] for r in rows(two, dots)]) == [5.0, 21.0]
end
