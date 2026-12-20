@testitem "literal table names retain their geometry in static exports" setup=[AoVLiteralFields] tags=[:static, :vsave, :regression] begin
    if isnothing(Sys.which("vl-convert")) && !haskey(ENV, "AOV_VL_CONVERT")
        @test_skip "vl-convert is not installed"
    else
        function marks(path)
            out = String[]
            for m in eachmatch(r"<path\b[^>]*>", read(path, String))
                occursin("aria-roledescription=", m.match) || continue
                attrs = map(("d", "transform", "fill", "stroke")) do key
                    attribute = match(Regex("\\b" * key * "=\"([^\"]*)\""), m.match)
                    isnothing(attribute) ? "" : attribute[1]
                end
                push!(out, join(attrs, "|"))
            end
            out
        end
        mktempdir() do dir
            plot(rows, x) = data(rows) * mapping(x, :y) * visual(Scatter)
            normal = plot((; x=[1., 2.], y=[3., 4.]), :x)
            expected = marks(vsave(normal, joinpath(dir, "normal.svg")))
            @test length(expected) == 2
            for (i, name) in enumerate(("a.b", "a[0]", "a\\b", "a\\.b", "a['b']", "a\"b", "a'b", "中文.项"))
                rows = NamedTuple{(Symbol(name), :y)}(([1., 2.], [3., 4.]))
                before = deepcopy(rows)
                @test marks(vsave(plot(rows, Symbol(name)), joinpath(dir, "literal-$i.svg"))) == expected
                @test rows == before
            end
            for (i, build) in enumerate((c -> data(c.rows) * mapping(c.x, c.y; color=c.g) * linear(),
                                        c -> data(c.rows) * mapping(c.y; color=c.g) * density(),
                                        c -> data(c.rows) * mapping(c.y; color=c.g) * visual(ECDFPlot)))
                expected = marks(vsave(build(literal_context(false)), joinpath(dir, "normal-analysis-$i.svg")))
                @test !isempty(expected)
                @test marks(vsave(build(literal_context(true)), joinpath(dir, "literal-analysis-$i.svg"))) == expected
            end
            rows = NamedTuple{(Symbol("a\\b"), :y)}(([1., 2.], [3., 4.]))
            figure = plot(rows, Symbol("a\\b"))
            @test startswith(read(vsave(figure, joinpath(dir, "literal.pdf")), String), "%PDF-")
            @test read(vsave(figure, joinpath(dir, "literal.png")))[1:8] == UInt8[0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]
            if haskey(ENV, "AOV_LITERAL_ARTIFACTS")
                dest = joinpath(ENV["AOV_LITERAL_ARTIFACTS"], "exports")
                mkpath(dest)
                for file in readdir(dir)
                    cp(joinpath(dir, file), joinpath(dest, file); force=true)
                end
            end
        end
    end
end

@testitem "flattened columns with punctuation in their names export their values" setup=[AoVLiteralFields] tags=[:static, :vsave, :regression] begin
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
            marks(literal) = [m[1] for m in eachmatch(r"aria-roledescription=\"(?:point|circle)\"([^>]*)>",
                read(vsave(flattened_points(literal_context(literal)), joinpath(dir, "flatten-$literal.svg")), String))]
            @test length(marks(false)) == 24
            @test marks(true) == marks(false)
        end
    end
end
