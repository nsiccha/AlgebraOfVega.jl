using TestItemRunner

# `linear()`, `smooth()` and an ECDF left out their layer's `col=`, `row=` and
# `layout=`: alone they drew one figure over every panel's rows. Beside another
# layer, whose facet they were drawn in, the line was fitted per panel but its
# band over all of them, the same in each.
@testitem "fits and ECDFs are computed per panel" tags=[:translation, :facet, :regression] begin
    using AlgebraOfVega
    A = AlgebraOfVega
    rows = [(; x, y=(p == "p1" ? 1.0 : -3.0) * x + (g == "a" ? 0.0 : 5.0) + sin(3x), g, p)
            for p in ["p1", "p2"] for g in ["a", "b"] for x in 1.0:8.0]
    xy(; kw...) = data(rows) * mapping(:x, :y; kw...)
    # A smooth()'s line and band draw one table.
    bands(vl) = [r for rs in unique(objectid, A._inline_row_sets(vl)) for r in rs if haskey(r, "y_lo")]
    values(rs) = [(r["x"], r["y_lo"], r["y_hi"]) for r in rs]

    facets = [(; col=:p) => Dict("column" => "p"), (; row=:p) => Dict("row" => "p"), (; layout=:p) => "p",
              (; col=:p, row=:g) => Dict("column" => "p", "row" => "g")]
    drawn(f) = haskey(f, "field") ? f["field"] : Dict(k => v["field"] for (k, v) in f)
    for (named, expected) in facets, fig in (xy(; named...) * linear(interval=nothing), xy(; named...) * linear(interval=:confidence),
            xy(; named...) * smooth(), data(rows) * mapping(:x; named...) * visual(ECDFPlot))
        @test drawn(to_vegalite(fig)["facet"]) == expected
    end

    for analysis in (linear(interval=:confidence), smooth()), beside in (nothing, visual(Scatter))
        fig(; kw...) = isnothing(beside) ? xy(; kw...) * analysis : xy(; kw...) * (analysis + beside)
        vl = to_vegalite(fig(; col=:p, color=:g))
        @test all(r -> haskey(r, "p") && haskey(r, "g"), bands(vl))
        for p in ("p1", "p2"), g in ("a", "b")
            own = data(filter(r -> r.p == p && r.g == g, rows)) * mapping(:x, :y) * analysis
            @test values(filter(r -> r["p"] == p && r["g"] == g, bands(vl))) == values(bands(to_vegalite(own)))
        end
    end

    # A fit without the facet, beside a faceted layer, stays one fit.
    pooled = to_vegalite(xy() * linear(interval=:confidence) + xy(; col=:p) * visual(Scatter))
    @test Set(values(bands(pooled))) == Set(values(bands(to_vegalite(xy() * linear(interval=:confidence)))))

    # One distinct value in a panel is a jump there, drawn as a rule.
    jump = (; v=[1.0, 1.0, 2.0, 3.0, 4.0], p=["p1", "p1", "p2", "p2", "p2"])
    types = String[]
    A._foreach_mark_unit(u -> push!(types, A._layer_mark_type(u)), to_vegalite(data(jump) * mapping(:v; col=:p) * visual(ECDFPlot)))
    @test sort(types) == ["line", "rule"]
end
