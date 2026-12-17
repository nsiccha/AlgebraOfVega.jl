using TestItemRunner

"""
An in-place width correction keeps every row's tooltip and aria description.

Regression (snag `in-place-width-c-ef30b93b`): `_refitOnRelayout` corrects a
fitted figure by running its mounted view again at another plot width. Vega
then encodes every mark again, and most of that time went into formatting each
row's tooltip and description, which no width changes: the correction cost half
to nearly all of the first drawing. `_keepTextsPatch` marks the texts that read
only their own row, and `_runWidth` keeps them for that one pulse. The driver
counts the rows formatted, compares each corrected figure with one drawn at its
final width, and checks the cases where nothing may be kept: a change queued on
the view, a text or a row computed from the width.
"""
@testitem "in-place width correction keeps row texts" setup=[AoVBrowserServer] tags=[:browser, :regression] begin
    using AlgebraOfVega, HTMXObjects, JSON

    outputs = ["Concentration (ng/mL)", "Effect (%)", "Marker (U/L)"]
    scenarios = ["Regimen A (baseline)", "Regimen B (compared)"]
    function rows(; level=10.0, scenarios=scenarios)
        r = (; scenario=String[], panel=String[], day=Float64[], lo=Float64[], mid=Float64[], hi=Float64[])
        for (oi, o) in enumerate(outputs), (si, s) in enumerate(scenarios), d in 0.0:0.5:14.0
            m = level * oi * (1.2 + sin(d / (1 + si)))
            push!(r.scenario, s); push!(r.panel, o); push!(r.day, d)
            push!(r.lo, 0.7m); push!(r.mid, m); push!(r.hi, 1.4m)
        end
        r
    end
    only_panel(r, o) = (; (k => v[r.panel .== o] for (k, v) in pairs(r))...)
    colour = (; color=:scenario => sorter(scenarios) => "Scenario")
    function stack(; kw...)
        r = rows(; kw...)
        vconcat(map(outputs) do o
            sub = only_panel(r, o)
            (data(sub) * mapping(:day => "Time (days)", :mid => o; colour...) * lineribbon(bands=[:lo => :hi]) +
             data(sub) * mapping(:day => "Time (days)", :mid => o; colour...) * visual(Scatter)) * config(height=120)
        end...)
    end
    points(facet; kw...) = data(rows(; kw...)) * mapping(:day => "Time (days)", :mid => "Value"; colour..., facet...) *
        (visual(Lines) + visual(Scatter)) * config(height=130)
    lines(facet; kw...) = data(rows(; kw...)) * mapping(:day => "Time (days)", :mid => "Value"; colour..., facet...) *
        visual(Lines)
    own_y = config(height=130, scales=scales(Y=(; scale=Dict(outputs[1] => log10))))
    shapes = Dict(
        "vconcat" => (; kw...) -> stack(; kw...),
        "top" => (; kw...) -> points((;); kw...),
        "facet" => (; kw...) -> points((; col=:panel); kw...),
        "encfacet" => (; kw...) -> lines((; col=:panel); kw...) * config(height=130),
        "hconcat" => (; kw...) -> lines((; col=:panel); kw...) * own_y,
        "concat" => (; kw...) -> lines((; layout=:panel); kw...) * own_y,
    )
    embedded(spec) = AlgebraOfVega._embed_spec(spec)
    html(x) = sprint(show, MIME"text/html"(), x)
    # `wide` has the same structure with longer y tick labels, though not so
    # long in a row of narrow panels that its legend would move above it.
    wide(k) = k == "hconcat" ? 100.0 : 3000.0
    fixtures = Dict(k => Dict("base" => embedded(f()), "wide" => embedded(f(; level=wide(k)))) for (k, f) in shapes)
    driver = read(joinpath(@__DIR__, "width_correction_texts.js"), String)

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-aov-width-texts-") do dir
            head = join(html.(vega_head(; source=:vendor, base="/vendor")))
            write(joinpath(dir, "page.html"), """
                <!DOCTYPE html>
                <html><head><meta charset="utf-8"><link rel="icon" href="data:,">$head
                <style>body{margin:0} #wrap{width:1000px}</style></head>
                <body><div id="wrap"></div>
                <pre id="aov-width-texts-results"></pre>
                <script>window.AOV_FIXTURES = $(replace(JSON.json(fixtures), "</" => "<\\/"));</script>
                <script>$driver</script>
                </body></html>
                """)
            with_page_server(dir) do root
                output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                    --user-data-dir=$(joinpath(dir, "profile")) --window-size=1440,1400
                    --virtual-time-budget=120000 --dump-dom $(root * "/page.html")`,
                    stderr=joinpath(dir, "chrome.log")), String)
                result = match(r"<pre id=\"aov-width-texts-results\">([^<]+)</pre>", output)
                @test !isnothing(result)
                if !isnothing(result)
                    report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                        "&gt;" => ">", "&amp;" => "&"))
                    @test report["checks"] >= 100
                    @test isempty(report["failures"])
                    @info "width correction text checks" checks=report["checks"]
                    foreach(println, report["failures"])
                end
            end
        end
    end
end
