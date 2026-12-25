using TestItemRunner

# With `config(facet=(; linkyaxes=:none))` each panel is as high as its own
# categories need, 20 px each. Vega-Lite counted them on all of the panel's
# rows: a reference line's row added an empty step, and a column name with a
# `.` was read as a path, which left the panels 0 px high (snag
# `facet-panel-heig-ae6cca9c`). The repair is in the pinned compilers.
@testsnippet AoVFacetPanelSizeFixtures begin
    using AlgebraOfVega, JSON
    # Panel A has 8 lines, B has 6 and C has 4.
    lines = [(; name, x=0.1c, line="line $c", value=Float64(c)) for (name, n) in ("A" => 8, "B" => 6, "C" => 4) for c in 1:n]
    renamed = [NamedTuple{(:name, :x, Symbol("a.b"), :value)}(values(r)) for r in lines]
    own_y = config(facet=(; linkyaxes=:none))
    reference = data((; x=[0.35])) * mapping(:x) * visual(VLines)
    figures = Dict(
        "plain" => data(lines) * mapping(:x, :line; row=:name) * visual(Scatter) * own_y,
        "reference line" => (data(lines) * mapping(:x, :line; row=:name) * visual(Scatter) + reference) * own_y,
        "name with a dot" => data(renamed) * mapping(:x, Symbol("a.b"); row=:name) * visual(Scatter) * own_y,
        "colour bar" => data(lines) * mapping(:x, :line; row=:name, color=:value) * visual(Scatter) * own_y,
        "all of them" => (data(renamed) * mapping(:x, Symbol("a.b"); row=:name, color=:value) * visual(Scatter) + reference) * own_y,
    )
end

@testitem "facet panels are as high as their own categories need" setup=[AoVFacetPanelSizeFixtures] tags=[:translation, :facet, :regression] begin
    node = Sys.which("node")
    if isnothing(node)
        @test_skip "node is not installed"
    else
        mktempdir() do dir
            specs = Dict("$k, interactive=$interactive" => to_vegalite(fig; interactive)
                for (k, fig) in figures, interactive in (true, false))
            write(joinpath(dir, "specs.json"), AlgebraOfVega._vl_json(specs))
            script = joinpath(@__DIR__, "facet_panel_size.js")
            vendor = joinpath(pkgdir(AlgebraOfVega), "vendor")
            drawn = JSON.parse(read(`$node $script $vendor $(joinpath(dir, "specs.json"))`, String))
            @test length(drawn) == length(specs)
            @testset "$k" for (k, d) in drawn
                @test isempty(d["errors"])
                @test d["heights"] == [160, 120, 80]
            end
        end
    end
end

@testitem "facet panels in an exported file are as high as their own categories need" setup=[AoVFacetPanelSizeFixtures] tags=[:static, :vsave, :facet, :regression] begin
    # Older vl-convert builds report the same version but lack this repair, so
    # compare the compiler commit. CI pins the converter and never skips.
    exe = something(get(ENV, "AOV_VL_CONVERT", nothing), Sys.which("vl-convert"), "")
    readme = read(joinpath(pkgdir(AlgebraOfVega), "vendor", "README.md"), String)
    compiler = match(r"source commit\s+`([0-9a-f]{40})`", readme)[1]
    build = isempty(exe) ? "" : joinpath(dirname(realpath(exe)), "aov-build.json")
    current = isfile(build) && JSON.parsefile(build)["compiler_source_commit"] == compiler
    if !current && !haskey(ENV, "CI")
        @test_skip "vl-convert with Vega-Lite source $compiler is not installed"
    else
        mktempdir() do dir
            @testset "$k" for (k, fig) in figures
                svg = read(vsave(fig, joinpath(dir, "panels.svg")), String)
                # Each panel's frame, the only backgrounds with a width and a height.
                frames = eachmatch(r"class=\"background\"[^>]* d=\"M[\d.,]+h(?!0v)[\d.]+v(?!0h)([\d.]+)h", svg)
                @test [parse(Float64, m[1]) for m in frames] == [160, 120, 80]
            end
        end
    end
end
