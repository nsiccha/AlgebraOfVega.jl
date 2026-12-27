using TestItemRunner

"""
`ribbon_view(spec)`: the Julia-side reading of a ribbon's "Ribbons |
Intervals" switch (src/ribbon_view.jl) — whether the figure carries it, which
drawing it starts in, the overlap score and threshold the tooltip shows, and
otherwise the condition the figure misses. A consumer pins the automatic pick
in its own tests and calibrates `intervals=` from a script with it (snag
`no-julia-query-f-77c6d213`). The fixtures are `test/ribbon_view.jl`'s.
"""

@testitem "ribbon_view reads the switch's decision" setup=[AoVRibbonViewFixtures] tags=[:translation, :ribbon] begin
    over = ribbon_view(ribbon_fig(overlapping()))
    @test over.offered && isnothing(over.why_not)
    @test over.start === :intervals && over.threshold == 0.1
    @test over.score ≈ 0.5 atol=0.01
    # The facts the finished spec carries for the browser's switch.
    rv = view_meta(to_vegalite(ribbon_fig(overlapping())))
    @test over.score == rv["score"] && over.threshold == rv["threshold"]

    sig = ribbon_view(ribbon_fig(sigmoids()))
    @test sig.offered && sig.start === :ribbons && sig.score < 0.05

    # A fixed start keeps its score; only :auto has a threshold.
    fixed = ribbon_view(ribbon_fig(sigmoids(); intervals=true))
    @test fixed.start === :intervals && fixed.score == sig.score && isnothing(fixed.threshold)
    @test ribbon_view(ribbon_fig(overlapping(); intervals=0.9)) ==
        (; offered=true, why_not=nothing, start=:ribbons, score=over.score, threshold=0.9)

    # The positional scales form: a fixed y domain ten times wider scores a tenth.
    wide = ribbon_view(ribbon_fig(overlapping()), scales(Y=(; domain=(-450, 450))))
    @test wide.offered
    @test wide.score ≈ over.score * 90 / 900 atol=0.005
end

@testitem "ribbon_view names the condition a figure without the switch misses" setup=[AoVRibbonViewFixtures] tags=[:translation, :ribbon] begin
    using Dates
    function why(spec; kw...)
        v = ribbon_view(spec; kw...)
        @test !v.offered && isnothing(v.start) && isnothing(v.score) && isnothing(v.threshold)
        v.why_not
    end
    t = overlapping()
    @test why(data(t) * mapping(:dose, :med; color=:group) * visual(Scatter)) === :no_ribbon
    @test why(ribbon_fig(overlapping()) + ribbon_fig(sigmoids())) === :several_ribbons
    @test why(data(t) * mapping(:dose, :med; color=:group) * lineribbon(bands=BANDS, detail=[:group])) === :detail
    # A date x, and a text x.
    t4 = overlapping(; doses=[5, 10, 20, 40])
    days = Date(2026, 1, 1) .+ Day.(0:3)
    dated = merge(t4, (; day=[days[findfirst(==(d), [5, 10, 20, 40])] for d in t4.dose]))
    @test why(data(dated) * mapping(:day, :med; color=:group) * lineribbon(bands=BANDS)) === :not_numeric_x
    texted = merge(t4, (; label=string.(t4.dose, " mg")))
    @test why(data(texted) * mapping(:label, :med; color=:group) * lineribbon(bands=BANDS)) === :not_numeric_x
    # A typed-empty table, before the first rows stream in.
    empty_rows = (; (k => similar(getproperty(t, k), 0) for k in keys(t))...)
    @test why(ribbon_fig(empty_rows)) === :no_x_values
    forced = ribbon_fig(empty_rows; intervals=true)
    @test why(forced) === :no_x_values
    pending = view_meta(to_vegalite(forced))
    @test pending["view"] == "ribbons" && pending["live"]["empty"]
    @test pending["live"]["start"] == "intervals"
    @test isempty(pending["alt"]["data"]["values"])
    @test isnothing(view_meta(to_vegalite(ribbon_fig(merge(empty_rows, (; dose=String[]))))))
    # A dense x grid (a time course).
    @test why(ribbon_fig(overlapping(; doses=1:13))) === :too_many_x
    @test why(data(overlapping(; groups=("A",), doses=1:13)) * mapping(:dose, :med) * lineribbon(bands=BANDS)) === :too_many_x
    # Off-grid observations work on numeric axes, but not the slot fallback.
    off_grid = ribbon_fig(t) + data((; dose=[7], y=[1.0])) * mapping(:dose, :y) * visual(Scatter)
    @test ribbon_view(off_grid).offered && isnothing(ribbon_view(off_grid).why_not)
    @test why(off_grid * config(encoding=Dict("x" => Dict("scale" => Dict("type" => "sqrt"))))) === :x_off_slots
end

@testitem "dense precomputed ribbons stop at the thirteenth x without reading bands" setup=[AoVRibbonViewFixtures] tags=[:translation, :ribbon] begin
    struct TrackedColumn <: AbstractVector{Float64}
        values::Vector{Float64}
        reads::Vector{Int}
    end
    Base.size(c::TrackedColumn) = size(c.values)
    function Base.getindex(c::TrackedColumn, i::Int)
        push!(c.reads, i)
        c.values[i]
    end

    t = overlapping(; groups=("A",), doses=1000:-1:1)
    dose = TrackedColumn(Float64.(t.dose), Int[])
    lo = TrackedColumn(t.q025, Int[])
    fig = ribbon_fig(merge(t, (; dose, q025=lo)))
    # Isolate the optional check. The ribbon itself still needs every row.
    @test AoV._ribbon_view_source(fig) === :too_many_x
    @test dose.reads == 1:13
    @test isempty(lo.reads)
    vl = to_vegalite(fig)
    @test isnothing(view_meta(vl))
    @test [r["dose"] for r in vl["data"]["values"]] == t.dose
    @test [r["q025"] for r in vl["data"]["values"]] == t.q025
end

@testitem "precomputed ribbon slots count finite positions across panels before filtering bands" setup=[AoVRibbonViewFixtures] tags=[:translation, :ribbon] begin
    function faceted(xs)
        n = length(xs)
        t = overlapping(; groups=("A",), doses=1:n)
        panel = [isodd(i) ? "left" : "right" for i in 1:n]
        lo = [t.q025[1:end-1]; NaN]
        data(merge(t, (; dose=xs, panel, q025=lo))) * mapping(:dose, :med; row=:panel) * lineribbon(bands=BANDS)
    end
    # Float64 merges the last two integers. The first original value wins,
    # but every row with a valid band still contributes its own cell, in order.
    big = Int64(2)^53
    xs = Any[missing, nothing, false, "text", NaN, Inf, -Inf, (11:-1:1)..., big + 1, big]
    src = AoV._ribbon_view_source(faceted(xs))
    @test src.slots == [1:11; big + 1]
    @test [c.x for c in src.cells] == [11:-1:1; Float64(big)]
    @test first(src.cells).panel == ("right",)
    @test last(src.cells).panel == ("left",)
    # Each panel has fewer than 13 positions. The last x counts even with a NaN bound.
    @test ribbon_view(faceted(collect(1:13))).why_not === :too_many_x
    @test AoV._ribbon_view_source(faceted([1:11; -0.0; 0.0])) === :too_many_x
    @test AoV._ribbon_view_source(faceted(Any[missing, nothing, Inf, -Inf, NaN])) === :no_x_values
    @test AoV._ribbon_view_source(faceted(Any[missing, false, "text"])) === :not_numeric_x
end

@testitem "ribbon_view reads the picker's figure under auto_remap" setup=[AoVRibbonViewFixtures] tags=[:translation, :ribbon, :auto_remap] begin
    t = overlapping()
    t2 = merge(t, (; study=fill("S1", length(t.dose))))
    spec = data(t2) * mapping(:dose, :med; color=:group) * lineribbon(bands=BANDS)
    remap = (; dims=["group" => "Group", "study" => "Study"], pinned=:row)
    v = ribbon_view(spec; auto_remap=remap)
    @test v.offered && v.start === Symbol(view_meta(to_vegalite(spec; auto_remap=remap))["start"])
    # The picker starts with the groups on facet rows (the pinned channel takes
    # them): one ribbon per panel, no colour groups, so it starts as ribbons.
    rows = (; remap..., color=String[])
    moved = ribbon_view(spec; auto_remap=rows)
    @test moved == (; offered=true, why_not=nothing, start=:ribbons, score=0.0, threshold=0.1)
    @test view_meta(to_vegalite(spec; auto_remap=rows))["pairs"] === false
    @test ribbon_view(spec).offered
end
