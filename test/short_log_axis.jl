using TestItemRunner

# A log axis lists 1, 2 and 5 times each power of ten. Under a decade few of
# them lie on the axis: 0.8–1.3 had the label 1 alone and 2.1–4.9 had none.
@testitem "a log axis of less than a decade has labels at round values" tags=[:axis, :log, :regression] begin
    using AlgebraOfVega
    log_axis(rows; kw...) = scales(X=(; scale=log10, kw...), Y=(; scale=log10, kw...))
    figure(lo, hi; kw...) = data((; x=[lo, sqrt(lo * hi), hi], y=[lo, sqrt(lo * hi), hi])) * mapping(:x, :y) *
        visual(Scatter) * config(scales=log_axis(nothing; kw...))
    listed(vl, ch="x") = vl["encoding"][ch]["axis"]["values"]
    on(v, lo, hi) = filter(t -> lo <= t <= hi, v)
    for (lo, hi, labels) in ((0.8, 1.3, [0.8, 1.0, 1.2]), (2.1, 4.9, [2.5, 3.0, 3.5, 4.0, 4.5]), (12.0, 29.0, [15.0, 20.0, 25.0]),
            (0.021, 0.049, [0.025, 0.03, 0.035, 0.04, 0.045]), (2100.0, 4900.0, [2500.0, 3000.0, 3500.0, 4000.0, 4500.0]))
        for vl in (to_vegalite(figure(lo, hi; nice=false)), to_vegalite(figure(lo / 2, hi * 2; domain=(lo, hi)))), ch in ("x", "y")
            @test on(listed(vl, ch), lo, hi) == labels
        end
        # Beyond the span the usual values stand ready for a zoom out or new rows.
        v = listed(to_vegalite(figure(lo, hi; nice=false)))
        @test issorted(v) && allunique(v) && issubset([1e-3, 5e-3, 1e4, 2e5], v)
    end
    usual = listed(to_vegalite(figure(10.0, 1000.0)))
    # Three usual values on the axis are enough, also where the axis is rounded
    # out to whole powers of ten.
    @test listed(to_vegalite(figure(0.9, 5.1; nice=false))) == usual
    @test listed(to_vegalite(figure(2.1, 4.9))) == usual
    # A domain narrower than its rows, which span decades.
    @test on(listed(to_vegalite(figure(1e-3, 1e4; domain=(0.8, 1.3)))), 0.8, 1.3) == [0.8, 1.0, 1.2]
    # Rounded out to powers of the scale's own base.
    two = data((; x=[2.1, 3.9], y=[1.0, 2.0])) * mapping(:x, :y) * visual(Scatter) * config(scales=scales(X=(; scale=log2)))
    @test on(listed(to_vegalite(two)), 2, 4) == [2.0, 3.0, 4.0]
    # A clamped scale lists nothing outside its domain.
    @test listed(to_vegalite(figure(1.0, 9.0; domain=(2.1, 4.9), clamp=true))) == [2.5, 3.0, 3.5, 4.0, 4.5]
    # One value has no span to divide.
    @test listed(to_vegalite(figure(3.0, 3.0; nice=false))) == usual
    # Ticks set on purpose stay.
    own = figure(2.1, 4.9; nice=false) * config(encoding=(; x=(; axis=(; values=[3, 4]))))
    @test listed(to_vegalite(own)) == [3, 4]
end
