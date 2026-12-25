using TestItemRunner

@testitem "mark passes visit composition children without touching data or metadata" tags=[:translation, :intervals] begin
    using AlgebraOfVega
    const A = AlgebraOfVega
    unit(name, props...) = Dict{String,Any}("mark" => name, props...)
    # Explicit targets, including a marked parent, every composition form,
    # and empty/scalar children. The passes share these drawing boundaries.
    targets = [unit(name) for name in ("area", "point", "rule", "line", "bar", "rect")]
    spec = targets[1]
    spec["layer"] = Any[targets[2], nothing, Dict("layer" => Any[])]
    spec["spec"] = targets[3]
    spec["hconcat"] = [targets[4]]
    spec["vconcat"] = [targets[5]]
    spec["concat"] = [targets[6]]
    decoy = unit("text", "layer" => [unit("point")])
    spec["data"] = Dict("values" => [deepcopy(decoy)])
    spec["datasets"] = Dict("source" => [deepcopy(decoy)])
    spec["config"] = deepcopy(decoy)
    spec["_aov"] = Dict("ribbonView" => Dict("alt" => deepcopy(decoy)))
    saved = deepcopy(spec)

    visited = String[]
    result = A._map_marks!(spec) do mark
        push!(visited, mark)
        Dict("type" => mark, "clip" => true)
    end
    @test result === nothing
    @test visited == ["area", "point", "rule", "line", "bar", "rect"]
    @test all(u -> u["mark"]["clip"] === true, targets)
    @test A._interval_unit_counts(spec) == (; intervals=0, others=6, fixed=0)
    @test A._tag_interval!(spec) === spec
    @test all(u -> u["_aovInterval"] === true, targets)
    @test A._interval_unit_counts(spec) == (; intervals=6, others=0, fixed=0)
    for key in ("data", "datasets", "config", "_aov")
        @test spec[key] == saved[key]
    end

    # Invisible helper units do not offer the switch by themselves. A
    # conditional visible mark does, and interval tags still count at opacity 0.
    hidden = unit("point", "encoding" => Dict("opacity" => Dict("value" => 0)))
    visible = unit("point", "encoding" => Dict("opacity" =>
        Dict("value" => 0, "condition" => Dict("value" => 1))))
    interval = A._tag_interval!(deepcopy(hidden))
    nodes = Any[hidden, visible, interval, nothing]
    @test A._interval_unit_counts(nodes) == (; intervals=1, others=1, fixed=0)
    @test A._tag_interval!(nodes) === nodes
    @test A._interval_unit_counts(nodes) == (; intervals=3, others=0, fixed=0)
    @test A._tag_interval!(nothing) === nothing
end
