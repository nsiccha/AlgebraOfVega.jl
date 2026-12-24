using TestItemRunner

# `smooth()` drew a 90% band for its default level of 0.95: `1 - 0.95` is a hair
# above 0.05, and four fixed factors stood in for Student's t. Its standard error
# counted every point of the window as a whole one, whatever its weight.

@testitem "a smooth() band covers a flat truth as often as its level says" tags=[:translation, :regression] begin
    using AlgebraOfVega, Random, Statistics
    band(xs, ys; kw...) = AlgebraOfVega.compute_smooth_ci(xs, ys; npoints=3, kw...)
    rng, xs, n = Xoshiro(20261224), collect(range(0, 1; length=40)), 4000
    draws = [randn(rng, length(xs)) for _ in 1:n]
    for level in (0.5, 0.8, 0.9, 0.95, 0.99)
        # The band in the middle and at both ends of the data.
        for i in 1:3
            covered = mean(draws) do ys
                row = band(xs, ys; level)[i]
                row["y_lo"] <= 0 <= row["y_hi"]
            end
            @test covered ≈ level atol = 4 * sqrt(level * (1 - level) / n) + 0.01
        end
    end
    # A level between two of the old factors has a width of its own.
    widths = [(r = band(xs, first(draws); level)[2]; r["y_hi"] - r["y_lo"]) for level in (0.90, 0.92, 0.94, 0.95, 0.96, 0.99)]
    @test issorted(widths) && allunique(widths)
    # One point outweighs the two at the window's edge: no band there, rather
    # than one that dwarfs the data.
    lone = band([0.0, 0.37, 0.374, 0.9, 0.95, 1.0], [1.0, 2.0, 1.5, 1.0, 2.0, 1.2])
    @test all(r -> r["x"] > 0 && r["y_hi"] - r["y_lo"] < 100, lone) && !isempty(lone)
    # The figure asks for the level it was given.
    rows(; kw...) = only(l["data"]["values"] for l in
        to_vegalite(data((; x=xs, y=first(draws))) * mapping(:x, :y) * smooth(; kw...))["layer"] if haskey(l, "data"))
    @test rows() == rows(level=0.95) == AlgebraOfVega.compute_smooth_ci(xs, first(draws); level=0.95) != rows(level=0.9)
end
