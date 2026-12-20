using TestItemRunner

@testitem "picker combinations follow live rows and refreshed specifications" setup=[AoVChrome] tags=[:auto_remap, :browser, :regression] begin
    using AlgebraOfVega, HTMXObjects, JSON
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        rows = (; x=[1., 2., 3., 4.], y=[2., 3., 4., 5.],
            a=["A", "B", "A", "B"], b=["C", "C", "D", "D"], panel=["P", "P", "Q", "Q"])
        base = data(rows) * mapping(:x, :y)
        cfg = config(width=220, height=100)
        plain = base * visual(Scatter) * cfg
        layered = base * (visual(Scatter) + visual(Lines)) * cfg
        panels = data(rows) * mapping(:x, :y; col=:panel) * visual(Scatter) *
            config(width=160, height=100, scales=scales(Y=(; scale=Dict("P" => log10))))
        cross = (base * visual(Scatter) + data((; x=[2.5])) * mapping(:x) * visual(VLines)) * cfg
        dims = ["a" => "Arm", "b" => "Batch"]
        plots = [auto_remap_node(id, spec; dims, pinned=:detail, color=["a"])
            for (id, spec) in (("control", plain), ("live", plain), ("layered", layered), ("cross", cross))]
        push!(plots, auto_remap_node("panels", panels; dims, pinned=:detail, color=["a"], fixed=Dict(:column => "panel")))
        mktempdir(prefix="kb-picker-combos-") do dir
            html(x) = sprint(show, MIME"text/html"(), x)
            head = join(html(n) for n in vega_head(source=:inline))
            driver = read(joinpath(@__DIR__, "picker_live_combos.js"), String)
            path = joinpath(dir, "test.html")
            write(path, "<!doctype html><meta charset='utf-8'>" * head * join(html(p) for p in plots) *
                "<script>" * driver * "</script>")
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1600,1200
                --virtual-time-budget=30000 --dump-dom $("file://" * path)`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-picker-combos-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<", "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 35
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
                @test isempty(report["failures"])
                @info "live picker browser checks" checks=report["checks"]
            end
            if haskey(ENV, "AOV_PICKER_EVIDENCE")
                mkpath(ENV["AOV_PICKER_EVIDENCE"])
                for (name, value) in (("page.html", read(path, String)), ("output.html", output),
                        ("chrome.log", read(joinpath(dir, "chrome.log"), String)))
                    write(joinpath(ENV["AOV_PICKER_EVIDENCE"], name), value)
                end
            end
        end
    end
end
