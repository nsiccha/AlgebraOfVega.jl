using TestItemRunner

@testsnippet AoVLogPositions begin
    using AlgebraOfVega, JSON, HTMX, HTMXObjects, Base64
    html(x) = sprint(show, MIME"text/html"(), x)
    function logplot(mark, values; axis=:y, log=true)
        t = (; x=axis == :x ? values : Float64.(eachindex(values)),
            y=axis == :y ? values : Float64.(eachindex(values)), label=string.(values))
        m = mark == AlgebraOfVega.Makie.Text ? mapping(:x, :y; text=:label) : mapping(:x, :y)
        figure = data(t) * m * visual(mark)
        log ? figure * config(scales=scales(; (axis == :x ? :X : :Y) => (; scale=log10))) : figure
    end
end

@testitem "Nonpositive raw positions cannot poison logarithmic scales across marks" setup=[AoVLogPositions] tags=[:regression, :browser] begin
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-log-positions-") do dir
            cases = Dict{String,Any}()
            for (name, mark) in (("scatter", Scatter), ("line", Lines), ("text", AlgebraOfVega.Makie.Text)),
                    axis in (:x, :y), (mode, values) in (("control", [1.,10.,100.]), ("invalid", [1.,10.,100.,0.,-1.]))
                cases["$name-$axis-$mode"] = (; spec=to_vegalite(logplot(mark, values; axis); interactive=false),
                    count=3, axis, values=[1.,10.,100.])
            end
            mixed = [1.,10.,100.,0.,-1.]
            # Only one layer states the log type; its siblings share the scale.
            shared = logplot(Scatter, mixed) + logplot(Lines, mixed; log=false)
            cases["shared"] = (; spec=to_vegalite(shared; interactive=false), count=6, axis=:y,
                values=sort(repeat([1.,10.,100.], 2)))
            independent = vconcat(logplot(Scatter, mixed), logplot(Scatter, mixed; log=false))
            cases["independent"] = (; spec=to_vegalite(independent; interactive=false), count=8)
            faceted = logplot(Scatter, mixed) * mapping(; row=:label)
            cases["facets"] = (; spec=to_vegalite(faceted; interactive=false), count=3)
            remote = (; x=collect(1.:5.), y=mixed)
            address = "data:application/json;base64," * base64encode(JSON.json(AlgebraOfVega.data_to_vl(remote)["values"]))
            fetched = data(by_url(remote,address)) * mapping(:x,:y) * visual(Scatter) * config(scales=scales(Y=(;scale=log10)))
            cases["fetched"] = (; spec=to_vegalite(fetched;interactive=false), count=3, axis=:y, values=[1.,10.,100.])
            t = (; x=[1.,2.,3.], lo=[1.,0.,2.], hi=[2.,3.,-1.])
            ranged = data(t) * mapping(:x,:lo,:hi) * visual(Rangebars) * config(scales=scales(Y=(; scale=log10)))
            cases["range"] = (; spec=to_vegalite(ranged; interactive=false), count=1)
            # Aggregate inputs must not be filtered: the displayed mean is 22,
            # not the mean of just the positive inputs (37).
            agg = data((; x=ones(5), y=mixed)) * mapping(:x,:y) * visual(Scatter) *
                config(scales=scales(Y=(;scale=log10)), encoding=(; y=(;aggregate="mean"), tooltip=nothing))
            cases["aggregate"] = (; spec=to_vegalite(agg; interactive=false), count=1, axis=:y, values=[22.])
            # An internal-looking caller column is still an ordinary position.
            named = data((; x=collect(1.:5.), __aov_fillto=mixed)) * mapping(:x,:__aov_fillto) * visual(Scatter) *
                config(scales=scales(Y=(;scale=log10)))
            cases["column-name"] = (; spec=to_vegalite(named; interactive=false), count=3, axis=:y, values=[1.,10.,100.])
            live = logplot(Lines, [1.,10.,100.]) * config(width=300, height=160)
            head = join(html(n) for n in vega_head(; source=:inline))
            write(joinpath(dir,"page.html"), "<!doctype html><meta charset='utf-8'><link rel='icon' href='data:,'>" *
                head * "<body>" * html(vdraw(live; id="log-live")) *
                "<script>window.LOG_POSITION_CASES=" * JSON.json(cases) * ";</script><script>" *
                read(joinpath(@__DIR__,"log_positions.js"),String) * "</script></body>")
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir,"profile")) --window-size=1200,900
                --virtual-time-budget=20000 --dump-dom $("file://" * joinpath(dir,"page.html"))`,
                stderr=joinpath(dir,"chrome.log")),String)
            write(joinpath(dir,"output.html"),output)
            result = match(r"<pre id=\"aov-log-positions\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report=JSON.parse(replace(result[1],"&quot;"=>"\"","&lt;"=>"<","&gt;"=>">","&amp;"=>"&"))
                @info "log positions browser checks" checks=report["checks"] failures=report["failures"]
                @test report["checks"] >= 94
                @test isempty(report["failures"])
            end
            haskey(ENV,"AOV_LOG_EVIDENCE") && cp(dir,ENV["AOV_LOG_EVIDENCE"];force=true)
        end
    end
end

@testitem "Log-position filtering preserves caller inputs and is idempotent" setup=[AoVLogPositions] tags=[:translation, :regression] begin
    t=(;x=[1.,2.,3.,4.],y=[1.,10.,100.,0.])
    before=deepcopy(t)
    vl=to_vegalite(data(t)*mapping(:x,:y)*visual(Scatter)*config(scales=scales(Y=(;scale=log10))))
    original=deepcopy(vl)
    AlgebraOfVega._apply_log_domain_filters!(vl)
    @test vl == original
    @test t == before
    @test vl["data"]["values"] == AlgebraOfVega.data_to_vl(t)["values"]
    linear=to_vegalite(data(t)*mapping(:x,:y)*visual(Scatter))
    @test !haskey(linear,"transform")
end
