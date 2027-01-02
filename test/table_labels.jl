using TestItemRunner

# A captioned figure's data tables read like the figure: headed by its labels, in
# its locale, rounded, with the exact value in the cell for sorting and in the CSV
# (snag `show-data-tables-17203faa`: a German figure's tables read `wert`, `q50`,
# `1943.4406779661017` and `-0.079 [-0.12, -0.038]`; design decision `0pu1l34`).
# `plot_summary_table`, the same summary for a consumer's own table, is held to the
# pane by test/plot_summary_table.jl.
@testitem "a figure's data tables read like the figure" setup=[AoVChrome] tags=[:regression, :browser, :caption, :summary, :locale] begin
    using AlgebraOfVega, HTMXObjects, JSON
    html(x) = sprint(show, MIME"text/html"(), x)
    de = plot_texts(:de)
    size = config(width=240, height=140)

    effects = (; art=fill("baujahr", 3), wert=[1918.0, 1943.4406779661017, 1997.0], mean=[-0.048, -0.0795, 0.33],
        q025=[-0.086, -0.12, 0.25], q50=[-0.048, -0.0785, 0.33], q975=[-0.008, -0.038, 0.40])
    effect = data(effects) * mapping(:wert => "Baujahr", :q50 => "Effekt auf die Miete (log)") *
        lineribbon(bands=[:q025 => :q975]) * locale_config(:de) * size
    # Columns a figure does not draw (`n`, `jahr`, `rest`), an empty cell, and a
    # region code it colours by.
    flats = (; id=["b", "a", "c"], miete=[8.211301333333333, 1234567.25, -0.00003812], flaeche=[70.123456, 65.5, 9999.4],
        n=[120345, 77, 9999], jahr=[2015, 2016, 2014], gemeinde=[11000, 12000, 13000], rest=[missing, 1.5, 12345.678])
    points = data(flats) * mapping(:flaeche => "Fläche (m²)", :miete => "Miete (€/m²)"; color=:gemeinde => nonnumeric => "Gemeinde") *
        visual(Scatter) * locale_config(:de) * size
    many = (; x=[Float64(mod(37i, 1200)) for i in 1:1200], n=[mod(7919i, 100_003) * 13 for i in 1:1200])
    long = data(many) * mapping(:x, :n => "Einwohner") * visual(Scatter) * locale_config(:de) * size
    draws = (; value=vcat(collect(10.0:34.0), collect(100.0:10.0:340.0)), parameter=repeat(["a", "b"]; inner=25),
        chain=repeat(["c1", "c2"], 25))
    interval = data(draws) * mapping(:value => "Effect"; y=:parameter => "Parameter") * pointinterval() * size
    obs = (; dose=[1.0, 2.0], y=[3.0, 4.0], note=["p", "q"])
    band = (; dose=[1.0, 2.0], m=[3.0, 4.0], lo=[2.0, 3.0], hi=[4.0, 5.0])
    two = data(obs; name=:obs) * mapping(:dose => "Dose (mg)", :y => "Response") * visual(Scatter) +
        data(band) * mapping(:dose => "Dose (mg)", :m => "Response") * lineribbon(bands=[:lo => :hi])
    # A faceted figure merges its layers' rows under the names `_s1`, `_s2`; the line's come first.
    alone = data(draws) * mapping(:value; y=:parameter, col=:chain) * pointinterval() + mapping([20.0]) * visual(VLines)
    cap(spec, id; kw...) = with_plot_caption(spec, "Figure"; plot_id=id, kw...)
    # Two plots in one figure (snag `side-by-side-plo-e4adf7d9`): `value` and `t`
    # have a label in one of them only.
    side(spec) = Dict{String,Any}(k => v for (k, v) in to_vegalite(spec; interactive=false) if !(k in ("\$schema", "config", "_aov")))
    beside(specs...) = AlgebraOfVega.VegaSpec(Dict{String,Any}("hconcat" => [side(s) for s in specs]), nothing)
    marks = (; t=[1.0, 2.0], value=[3.0, 4.0], g=["a", "b"])
    points_only = data(marks) * mapping(:t, :value; col=:g) * visual(Scatter)
    effects_beside = data(draws) * mapping(:value => "Effect"; y=:parameter => "Parameter", col=:chain) * pointinterval() +
        data(merge(marks, (; chain=["c1", "c2"]))) * mapping(:value => "Effect"; y=:g => "Group", col=:chain) * visual(Scatter)
    # Two plots of the same rows would share one table, so each line has its own.
    line(value, labels...) = data(merge(marks, (; value))) * mapping(labels...) * visual(Lines) * size
    lines_stacked(; kw...) = vconcat(line([3.0, 4.0], :t, :value), line([5.0, 6.0], :t => "Time (h)", :value => "Dose"); kw...)

    # `table_columns` is checked where it is given.
    ok = [:wert, :q50, :mean => "Mittelwert"]
    @test occursin("data-aov-columns", html(cap(effect, "tl-ok"; table_columns=ok)))
    @test !occursin("data-aov-columns", html(cap(effect, "tl-none")))
    err(spec, columns) = try cap(spec, "tl-err"; table_columns=columns); "" catch e; e isa ArgumentError ? e.msg : rethrow() end
    @test occursin("names \"q5\", which no table of this figure has", err(effect, [:wert, :q5]))
    @test occursin("\"q50\"", err(effect, [:wert, :q5]))
    # A figure without a summary, and one whose table stays as its columns.
    @test isempty(err(points, [:miete, :n => "Wohnungen"])) && occursin("names \"q5\"", err(points, [:miete, :q5]))
    @test occursin("its columns are \"x\", \"n\"", err(long, [:q5]))
    @test occursin("names \"q5\"", err(two, Dict(:obs => [:dose], "_s1" => [:q5])))
    @test occursin("a column twice", err(effect, [:wert, "wert" => "Jahr"]))
    @test occursin("lists no column", err(effect, Symbol[]))
    @test occursin("list of column names", err(effect, [:wert, 3])) && occursin("list of column names", err(effect, :wert))
    # The column AoV summarised is known by its name, a raw-draws figure's others too.
    @test isempty(err(interval, [:parameter, :value]))
    @test occursin("\"value\"", err(interval, [:parameter, :chain]))
    # A consumer's own table takes the figure's headings from the same summary.
    t = only(plot_summary_table(effect))
    own = html(render_table(t.table; t.caption, t.columns))
    @test occursin("Effekt auf die Miete (log)", own) && occursin("−0,079 (−0,120 bis −0,038)", own) && !occursin(">q50<", own)
    # The form of the list is checked without a plot as well.
    @test_throws ArgumentError with_plot_caption(nothing, "None"; plot_id="tl-nothing", table_columns=[1])
    @test with_plot_caption(nothing, "None"; plot_id="tl-nothing", table_columns=ok) !== nothing
    # Rows Julia does not hold are not checked here; the console names the column.
    @test isempty(err(to_node(effect; id="tl-err"), [:q5]))

    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        mktempdir(prefix="kb-table-labels-") do dir
            cards = h.div(
                cap(effect, "tl-effect"; texts=de),
                cap(effect, "tl-chosen"; texts=de, table_columns=ok),
                cap(points, "tl-points"; texts=de),
                cap(points, "tl-points-chosen"; texts=de, table_columns=[:n => "Wohnungen", :miete]),
                cap(long, "tl-long"; texts=de),
                cap(interval, "tl-interval"),
                cap(interval, "tl-interval-chosen"; table_columns=[:value, :parameter => "Which"]),
                cap(two, "tl-two"),
                cap(two, "tl-two-chosen"; table_columns=Dict("obs" => [:y => "Seen", :dose], "_s1" => [:m])),
                cap(alone, "tl-alone"),
                cap(alone, "tl-alone-labelled"; layer_labels=Dict("_s2" => "Model")),
                cap(data(draws) * mapping(:value => "Effect"; y=:parameter, color=:chain) * pointinterval() * size, "tl-picker";
                    auto_remap=(; dims=["chain" => "Chain", "parameter" => "Parameter"], pinned=:row)),
                cap(to_node(effect; id="tl-unknown"), "tl-unknown"; table_columns=[:wert, :q5]),
                cap(beside(points_only, effects_beside), "tl-beside"),
                cap(beside(points_only, effects_beside), "tl-beside-chosen"; table_columns=Dict("_s1" => [:t => "Time"], "_s3" => [:value => "Seen"])),
                cap(lines_stacked(), "tl-stack"),
                cap(lines_stacked(linkxaxes=:none), "tl-stack-own"),
            )
            copy_vendorfiles(dir; packages=(:pico,), runtime=false)
            head = html(HTMXObjects.caption_style()) * html(HTMXObjects.sortable_table_js())
            page = to_html(cards; title="Tables", source=:inline, head_extra="<link rel=\"stylesheet\" href=\"pico.min.css\">" * head)
            driver = read(joinpath(@__DIR__, "table_labels.js"), String)
            cut = first(findlast("</body>", page))
            write(joinpath(dir, "page.html"), page[1:prevind(page, cut)] * "<script>" * driver * "</script>" * page[cut:end])
            output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1400,1000
                --virtual-time-budget=60000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                joinpath(dir, "chrome.log"))
            result = match(r"<pre id=\"aov-table-labels-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] == 42
                @test isempty(report["failures"])
                @info "table label browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
