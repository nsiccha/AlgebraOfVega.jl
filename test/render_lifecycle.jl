using TestItemRunner

@testitem "renders serialize, dispose and report failures in the browser" setup=[AoVChrome] tags=[:browser, :regression] begin
    using AlgebraOfVega, JSON
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-render-lifecycle-") do dir
            html(x) = sprint(show, MIME"text/html"(), x)
            head = join(html(n) for n in vega_head(source=:inline))
            driver = read(joinpath(@__DIR__, "render_lifecycle.js"), String)
            path = joinpath(dir, "test.html")
            write(path, "<!doctype html><meta charset='utf-8'>" * head *
                "<body><script>" * driver * "</script></body>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1400,1000
                --virtual-time-budget=30000 --dump-dom $("file://" * path)`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-render-lifecycle-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
                @test length(report["checks"]) >= 40
                failures = filter(x -> !x["pass"], report["checks"])
                isempty(failures) || println(JSON.json(failures))
                @test isempty(failures)
                @info "render lifecycle browser checks" checks=length(report["checks"])
            end
            if haskey(ENV, "AOV_RENDER_EVIDENCE")
                dest = ENV["AOV_RENDER_EVIDENCE"]
                mkpath(dest)
                cp(path, joinpath(dest, "page.html"); force=true)
                write(joinpath(dest, "output.html"), output)
                cp(joinpath(dir, "chrome.log"), joinpath(dest, "chrome.log"); force=true)
            end
        end
    end
end
