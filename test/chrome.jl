using TestItemRunner

# Every headless Chrome of the test suite runs through `chrome_output`, which
# gives it a limit in real time. `--virtual-time-budget` bounds the page's
# virtual time only: a Chrome that hung held a CI job until GitHub cancelled it
# after 6 hours (run 50342811599).
@testmodule AoVChrome begin
import Test
export chrome_output

# Seconds. A check takes a few; this leaves room for a busy shared host.
const LIMIT = 300

"""
    chrome_output(cmd, log; limit=LIMIT)

What `cmd`, a headless Chrome or a Node driver of one, prints to stdout. Its
stderr goes to the file `log`. If `cmd` fails or is not done after `limit`
seconds, throw an error that names the running test and ends with the last lines
of `log`. A `cmd` that is not done is stopped along with its child processes;
the error then also says how much it had printed and what its processes did.
"""
function chrome_output(cmd, log; limit=LIMIT)
    out = Pipe()
    # `detach` makes `cmd` the leader of a process group, so that all of Chrome
    # can be stopped at once. The `google-chrome` launcher prints through a child
    # process, so the output is complete at end of file, not when `cmd` exits.
    proc = run(pipeline(Sys.isunix() ? detach(cmd) : cmd; stdout=out, stderr=log); wait=false)
    pid = getpid(proc)  # also the group's id; not available once `cmd` has exited
    close(out.in)
    printed = IOBuffer()
    text = @async (write(printed, out); String(take!(printed)))
    done = false
    state = ""
    try
        done = timedwait(() -> istaskdone(text) && process_exited(proc), limit; pollint=0.05) === :ok
        done || (state = processes(pid, printed.size))
    finally
        done || stop(proc, pid, out)
    end
    done || error("Chrome was stopped because it was not done after $limit s", where(log), state)
    success(proc) || error("Chrome failed (exit code $(proc.exitcode), signal $(proc.termsignal))", where(log))
    return fetch(text)
end

function stop(proc, pid, out)
    if Sys.isunix()
        ccall(:kill, Cint, (Cint, Cint), -pid, Base.SIGKILL)
    else
        kill(proc, Base.SIGKILL)
    end
    timedwait(() -> process_exited(proc), 10)
    close(out)
end

# What a hung Chrome was doing. A page that computes for ever uses CPU time
# between the two readings; one that waits does not. A dump that has begun shows
# that the page itself was done.
function processes(group, printed)
    Sys.isunix() || return ""
    # Columns: process, group, state, CPU time, command line.
    list() = filter(split(read(`ps -axww -o pid= -o pgid= -o stat= -o time= -o command=`, String), '\n')) do line
        fields = split(line)
        length(fields) > 1 && fields[2] == string(group)
    end
    short(line) = first(replace(line, r"^(\s*(?:\S+\s+){4})(\S*/)?(\S+)(?:.*?(\s--type=\S+))?.*$" => s"\1\3\4"), 160)
    before = list()
    sleep(3)
    return "\nIt had printed $printed bytes. Its processes (process, group, state, CPU time, command):\n" *
        join(short.(before), '\n') * "\n3 s later:\n" * join(short.(list()), '\n')
end

function where(log)
    lines = split(read(log, String), '\n'; keepempty=false)
    tail = isempty(lines) ? "it is empty" : join(last(lines, 20), '\n')
    return " in the test \"$(Test.get_testset().description)\". End of $(basename(log)):\n$tail"
end
end

@testitem "a Chrome that never exits is stopped and fails its test" setup=[AoVChrome] tags=[:browser, :regression] begin
    if !Sys.isunix()
        @test_skip "the stand-in for Chrome is a shell script"
    else
        mktempdir() do dir
            log = joinpath(dir, "chrome.log")
            # Like the `google-chrome` launcher, the stand-in has a child process
            # that holds its stdout open.
            stand_in = joinpath(dir, "chrome")
            write(stand_in, """
                #!/bin/sh
                echo "stand-in started" >&2
                case "\$1" in
                    hang) sleep 600 & echo \$! > "\$2"; wait ;;
                    orphan) sleep 600 & echo \$! > "\$2" ;;
                    fail) exit 3 ;;
                    late) (sleep 1; echo "<pre>late</pre>") & ;;
                esac
                """)
            chmod(stand_in, 0o755)
            message(args...; kw...) = try
                chrome_output(`$stand_in $args`, log; kw...)
                "no error"
            catch e
                sprint(showerror, e)
            end
            # Gone, or dead and waiting for its new parent to collect it.
            ended(pid) = startswith(readchomp(ignorestatus(`ps -o stat= -p $pid`)) * "Z", "Z")
            item = "in the test \"a Chrome that never exits is stopped and fails its test\""

            # `orphan` exits, but the child it leaves behind keeps stdout open.
            for mode in ("hang", "orphan")
                child = joinpath(dir, mode)
                seconds = @elapsed text = message(mode, child; limit=2)
                @test 2 <= seconds < 30
                @test occursin("not done after 2 s", text)
                @test occursin(item, text)
                @test occursin("End of chrome.log:\nstand-in started\nIt had printed 0 bytes.", text)
                pid = parse(Int, readchomp(child))
                # The hung process is listed in both readings, with its CPU time.
                @test count(Regex("^ *$pid +\\d+ +\\S+ +[\\d:.]+ +sleep", "m"), text) == 2
                @test timedwait(() -> ended(pid), 10) === :ok
            end

            text = message("fail")
            @test occursin("exit code 3", text)
            @test occursin(item, text)
            @test endswith(text, "stand-in started")

            # Output that a child prints after the launcher has exited is kept.
            @test chrome_output(`$stand_in late`, log) == "<pre>late</pre>\n"
        end
    end
end

@testitem "browser tests run Chrome through chrome_output" tags=[:regression] begin
    for file in readdir(@__DIR__; join=true)
        endswith(file, ".jl") && basename(file) != "chrome.jl" || continue
        code = read(file, String)
        commands = count(r"`\$\w*chrome\s|`\$node \$\w*driver \$chrome\s", code)
        limited = count(r"chrome_output\(", code)
        @test (basename(file), limited) == (basename(file), commands)
    end
end
