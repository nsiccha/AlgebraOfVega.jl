@testitem "Exact-item runner contract" default_imports=false begin
    using Test

    # SelectiveTests tests how items are selected. What runtests.jl adds is this
    # package's root and the flag HTMXObjects' test page passes: list this item.
    key = "test/runner_contract.jl::Exact-item runner contract"
    environment = dirname(Base.active_project())
    command = `$(Base.julia_cmd()) --startup-file=no --project=$environment
        $(joinpath(@__DIR__, "runtests.jl")) --list --htmxo-test=$key`
    @test filter(contains("::"), readlines(command)) == [key]
end
