using TestItemRunner

@testitem "bound inputs survive redraws of the same plot" setup=[AoVChrome] tags=[:browser, :regression] begin
    using AlgebraOfVega
    html(x) = sprint(show, MIME"text/html"(), x)
    params = [
        Dict("name" => "displayMode", "value" => "fitted", "bind" => Dict(
            "input" => "radio", "options" => ["fitted", "paths", "forward"], "element" => "#mode")),
        Dict("name" => "dayIndex", "value" => 1, "bind" => Dict(
            "input" => "range", "min" => 1, "max" => 83, "step" => 1)),
    ]
    function series(mode, offset)
        rows = [(; panel="Row $k", day, x, mode, y=offset + day + k*x)
                for k in 1:5 for day in 1:83 for x in 1:3]
        data(rows) * mapping(:x, :y; row=:panel) * visual(Lines) *
            config(transform=[Dict("filter" => "datum.day == dayIndex"),
                              Dict("filter" => "datum.mode == displayMode")])
    end
    spec = (series("fitted", 0) + series("paths", 100) + series("forward", 200)) *
        config(; params, height=100, scales=scales(Y=(; domain=(0, 300))))
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir() do dir
            head = join(html(n) for n in vega_head(; source=:inline))
            body = html(vdraw(spec; id="daily", mount=:eager))
            other = data((; x=[1, 2], y=[1, 2])) * mapping(:x, :y) * visual(Lines) *
                config(height=100, params=[
                    Dict("name" => "enabled", "value" => true, "bind" => Dict("input" => "checkbox")),
                    Dict("name" => "unbound", "value" => 1)])
            deferred = html(vdraw(other; id="other", mount=:viewport))
            page = joinpath(dir, "page.html")
            write(page, """<!doctype html><meta charset="utf-8">
                <style>body{color:#222;background:white}
                @media(prefers-color-scheme:dark){body{color:#eee;background:#111}}</style>
                $head<body><div id="mode"></div>$body<section>$deferred</section></body>""")
            node = something(Sys.which("node"))
            driver = joinpath(@__DIR__, "bound_inputs.mjs")
            output = chrome_output(`$node $driver $chrome $page $(joinpath(dir, "profile"))`,
                                   joinpath(dir, "chrome.log"))
            @test occursin("bound inputs passed", output)
        end
    end
end
