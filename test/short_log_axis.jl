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

@testitem "log ticks follow the drawn decades beyond the usual range" tags=[:axis, :log, :regression] begin
    using AlgebraOfVega
    function ticks(domain; nice=false, clamp=true)
        rows = (; dose=[5.0, 45.0], y=domain)
        plot = data(rows) * mapping(:dose, :y) * visual(Lines) *
            config(scales=scales(Y=(; scale=log10, nice, clamp, domain)))
        to_vegalite(plot)["encoding"]["y"]["axis"]["values"]
    end

    # A missing decade in the standard list used to trigger even steps over
    # the top decade alone, or cut off a list partway through the axis.
    @test ticks([3e46, 2e52]; nice=true) == [1e46, 1e47, 1e48, 1e49, 1e50, 1e51, 1e52, 1e53]
    @test ticks([3e-52, 2e-46]; nice=true) == [1e-52, 1e-51, 1e-50, 1e-49, 1e-48, 1e-47, 1e-46, 1e-45]
    @test ticks([1e14, 1e18]) == [1e14, 1e15, 1e16, 1e17, 1e18]
    @test ticks([1e-17, 1e-15]) == [1e-17, 2e-17, 5e-17, 1e-16, 2e-16, 5e-16, 1e-15]
    @test ticks([1e50, 1e52]) == [1e50, 2e50, 5e50, 1e51, 2e51, 5e51, 1e52]
    @test ticks([2.1e-310, 4.9e-310]) == [2.5e-310, 3e-310, 3.5e-310, 4e-310, 4.5e-310]

    # An unclamped, data-driven x axis keeps the usual ticks for zooming.
    plot = data((; x=[3e46, 2e52], y=[1, 2])) * mapping(:x, :y) * visual(Lines) *
        config(scales=scales(X=(; scale=log10)))
    xs = to_vegalite(plot)["encoding"]["x"]["axis"]["values"]
    @test filter(>=(1e46), xs) == ticks([3e46, 2e52]; nice=true)
    @test issubset(AlgebraOfVega._LOG_TICKS_10, xs)
    # Rounding outwards at the Float64 limits must not put zero or infinity
    # in the list, even when a power of ten itself is out of range.
    limits = ticks([nextfloat(0.0), floatmax(Float64)]; nice=true, clamp=false)
    @test issorted(limits) && allunique(limits) && all(v -> 0 < v < Inf, limits)
    @test extrema(limits) == (1e-323, 1e308)
end
