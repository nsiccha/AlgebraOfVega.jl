using TestItemRunner

@testitem "share_params declares local links and finite bound variables" tags=[:link] begin
    using AlgebraOfVega
    line = data((x=1:2, y=2:3)) * mapping(:x, :y) * visual(Lines)
    mode = Dict("name"=>"viewMode", "value"=>"paths",
                "bind"=>Dict("input"=>"select", "options"=>["paths", "fitted"]))
    share = (; scope="review", names=[:viewMode], links=["../B.html"])
    spec = line * config(params=[mode])
    @test !haskey(get(to_vegalite(spec), "_aov", Dict()), "shareParams")
    vl = to_vegalite(spec * config(share_params=share))
    @test !haskey(vl, "share_params")
    @test vl["params"] == [mode]
    @test vl["_aov"]["shareParams"] == Dict("scope"=>"review", "names"=>["viewMode"], "links"=>["../B.html"])
    # A receiving page need not have an outgoing link.
    @test isempty(to_vegalite(spec * config(share_params=(; share..., links=String[])))["_aov"]["shareParams"]["links"])

    # Only the named local destinations may receive values. A variable
    # must identify one control with a finite list and a valid fallback.
    for bad in ((; names=share.names, links=share.links), (; share..., typo=1),
                (; share..., scope=" "), (; share..., names=[:a, "a"]),
                ((; share..., links=[path]) for path in ["https://example.org/B.html",
                    "//example.org/B.html", "\\B.html", "B.html?x=1", "#target"])...)
        @test_throws ArgumentError config(share_params=bad)
    end
    changed(pairs...) = [merge(mode, Dict(pairs...))]
    for params in ([mode, mode], changed("name"=>"other"), changed("expr"=>"42"),
                   changed("select"=>"point"), changed("bind"=>Dict("input"=>"range")),
                   changed("value"=>"absent"), changed("value"=>missing),
                   changed("value"=>true, "bind"=>Dict("input"=>"radio", "options"=>[1, 2])),
                   changed("value"=>1, "bind"=>Dict("input"=>"select", "options"=>[1, Inf])))
        @test_throws ArgumentError to_vegalite(line * config(; params, share_params=share))
    end
end

@testitem "linked offline reports carry only opted-in inputs" setup=[AoVChrome] tags=[:link, :browser, :regression] begin
    using AlgebraOfVega
    html(x) = sprint(show, MIME"text/html"(), x)
    function report(id, days, input, destinations)
        modes = ["fitted", "paths", "forward"]
        rows = [(; mode, day, x, y=100(i-1) + 10day + x)
                for day in days for (i, mode) in enumerate(modes) for x in 1:3]
        params = [
            Dict("name"=>"viewMode", "value"=>"fitted", "bind"=>Dict("input"=>input,
                "options"=>modes, "element"=>"#view")),
            Dict("name"=>"level", "value"=>1, "bind"=>Dict("input"=>"select", "options"=>[0, 1])),
            Dict("name"=>"dayIndex", "value"=>first(days), "bind"=>Dict("input"=>"range",
                "min"=>first(days), "max"=>last(days), "step"=>1, "element"=>"#day"))
        ]
        spec = data(rows) * mapping(:x, :y) * visual(Lines) * config(; params, height=170,
            transform=[Dict("filter"=>"datum.mode == viewMode && datum.day == dayIndex")])
        if !isempty(destinations)
            spec *= config(share_params=(; scope="review", names=[:viewMode, :level], links=destinations))
        end
        html(vdraw(spec; id, mount=:eager))
    end
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir() do dir
            cp(vega_vendor_dir(), joinpath(dir, "vendor"))
            head = join(html(n) for n in vega_head(; source=:vendor, base="vendor", runtime=:linked))
            for (id, days, input, dest) in [("A", 1:5, "select", "B.html"), ("B", 2:3, "radio", "A.html"),
                                            ("C", 1:5, "select", "B.html")]
                # The list may name every page of the family, the open one included.
                body = report(id, days, input, id == "C" ? String[] : ["A.html", "B.html"])
                write(joinpath(dir, "$id.html"), """<!doctype html><meta charset="utf-8">$head
                    <body><div id="view"></div><div id="day"></div>$body
                    <a id="next" href="./$dest?other=a%26b#view">Next</a>
                    <a href="elsewhere.html">Other</a><a href="https://example.org/$dest">External</a>
                    <a download href="$dest">Download</a>
                    <nav><a href="#view">Place</a><a href="#">Top</a><a href="$id.html#view">Named place</a>
                    <a href="$id.html">This page</a></nav></body>""")
            end
            driver = joinpath(@__DIR__, "shared_params.mjs")
            node = something(Sys.which("node"))
            output = chrome_output(`$node $driver $chrome $(joinpath(dir, "A.html")) $(joinpath(dir, "profile"))`,
                                   joinpath(dir, "chrome.log"))
            @test occursin("linked reports passed", output)
        end
    end
end
