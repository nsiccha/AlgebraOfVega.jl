@testitem "Exact-item runner contract" default_imports=false begin
    using Test

    # Exercise the actual entry point in a small independent package: none of
    # AoV's numerical, plotting, or export tests are executed by these children.
    runner = joinpath(@__DIR__, "runtests.jl")
    environment = dirname(Base.active_project())
    mktempdir() do root
        mkpath(joinpath(root, "test", "nested"))
        write(joinpath(root, "Project.toml"), """
        name = "RunnerContractFixture"
        uuid = "26d2cf20-86d4-45ee-a69e-0802e782fbea"
        version = "0.1.0"
        """)
        cp(runner, joinpath(root, "test", "runtests.jl"))
        first_file = joinpath(root, "test", "first.jl")
        write(first_file, raw"""
        @testmodule FixtureSetup begin
            const value = 41
        end
        @testitem "shared name" tags=[:fast] setup=[FixtureSetup] default_imports=false begin
            using Test
            @test FixtureSetup.value + 1 == 42
            println("fixture stdout first")
            println(stderr, "fixture stderr first")
            open(ENV["AOV_RUNNER_TRACE"], "a") do io
                println(io, "first")
            end
        end
        """)
        write(joinpath(root, "test", "nested", "second.jl"), raw"""
        @testitem "shared name" tags=[:slow] default_imports=false begin
            using Test
            @test true
            open(ENV["AOV_RUNNER_TRACE"], "a") do io
                println(io, "second")
            end
        end
        @testitem "third::exact" tags=[:fast] default_imports=false begin
            using Test
            @test true
            if get(ENV, "AOV_RUNNER_GATE", "0") == "1"
                open(ENV["AOV_RUNNER_TRACE"], "a") do io
                    println(io, "third")
                end
            end
        end
        """)
        first_key = "test/first.jl::shared name"
        second_key = "test/nested/second.jl::shared name"
        third_key = "test/nested/second.jl::third::exact"
        exact(key) = "--htmxo-test=" * key
        function run_case(args...; gate="1")
            trace = joinpath(root, "trace.txt")
            write(trace, "")
            # Julia 1.10 closes a redirected IOBuffer for writing when either
            # pipe reaches EOF. Give each stream its own file for the child.
            stdout_path = joinpath(root, "stdout.txt")
            stderr_path = joinpath(root, "stderr.txt")
            command = `$(Base.julia_cmd()) --startup-file=no --history-file=no --project=$environment $(joinpath(root, "test", "runtests.jl")) $args`
            process = run(pipeline(ignorestatus(addenv(command,
                "AOV_RUNNER_TRACE" => trace, "AOV_RUNNER_GATE" => gate));
                stdout=stdout_path, stderr=stderr_path))
            (; ok=success(process), stdout=read(stdout_path, String),
                stderr=read(stderr_path, String), ran=sort!(readlines(trace)))
        end
        function expect_streams(result)
            @test occursin("fixture stdout first", result.stdout)
            @test occursin("fixture stderr first", result.stderr)
        end
        diagnostics(result) = result.stdout * "\n" * result.stderr
        function expect_run(expected, args...; gate="1")
            result = run_case(args...; gate)
            @test result.ok
            @test result.ran == sort(expected)
            result
        end
        function expect_error(needle, args...; ran=String[])
            result = run_case(args...)
            @test !result.ok
            @test occursin(needle, lowercase(diagnostics(result)))
            @test result.ran == sort(ran)
            result
        end

        full = expect_run(["first", "second", "third"])
        expect_streams(full)
        expect_run(["first"], exact(first_key))
        expect_run(["first", "second"], exact(first_key), exact(second_key), exact(first_key))
        expect_run(["second"], exact(second_key))
        expect_run(["third"], "--htmxo-test", third_key)
        expect_run(["second"], exact(replace(second_key, '/' => '\\')))
        expect_run(["first", "second"], "--name=shared name")
        expect_run(["first", "third"], "--tag=fast")
        expect_run(["second", "third"], "--file=test\\nested\\second.jl")
        expect_run(["second"], exact(first_key), exact(second_key), "--tag=slow")
        expect_run(["first", "second"]; gate="0")

        listed = expect_run(String[], "--list")
        keys = filter(line -> startswith(line, "test/"), split(listed.stdout, '\n'))
        @test keys == sort([first_key, second_key, third_key])
        listed_one = expect_run(String[], "--list", exact(second_key))
        @test filter(line -> startswith(line, "test/"), split(listed_one.stdout, '\n')) == [second_key]
        # Listing a known but empty intersection has always been allowed.
        empty_list = expect_run(String[], "--list", exact(first_key), "--tag=slow")
        @test !any(startswith("test/"), split(empty_list.stdout, '\n'))
        expect_error("unknown", exact("test/missing.jl::absent"))
        expect_error("unknown", exact(first_key), exact("test/missing.jl::absent"); ran=["first"])
        expect_error("unknown", "--list", exact("test/missing.jl::absent"))
        expect_error("unknown name", "--name=missing")
        expect_error("unknown tag", "--tag=missing")
        expect_error("unknown file", "--file=missing.jl")
        expect_error("zero tests", exact(first_key), "--tag=slow")
        expect_error("zero tests", "--name=third::exact", "--file=test/first.jl")
        for args in (("--htmxo-test=",), ("--htmxo-test",),
                     ("--htmxo-test=broken",), ("--htmxo-test", "--list"))
            expect_error("file::name", args...)
        end

        # A fresh child must see source edits, report a real test failure with
        # its captured output, and recover after the source is restored.
        original = read(first_file, String)
        write(first_file, replace(original, "value + 1 == 42" => "value + 1 == 43"))
        failed = expect_error("test failed", exact(first_key); ran=["first"])
        expect_streams(failed)
        @test occursin("first.jl", diagnostics(failed))
        write(first_file, original)
        expect_run(["first"], exact(first_key))
    end
end
