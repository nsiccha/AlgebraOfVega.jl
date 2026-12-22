using TestItemRunner

# A figure's rows keep the column order of the table they come from, through
# lowering, the faceted merge, facet pads and the columnar wire. The browser
# lists a dataset's columns as its rows give them, in ⬇ CSV and "Show data"
# alike (`AoV._rowColumns`; test/plot_data_export.js checks both). Each row used
# to be a `Dict`, so its columns left in hash order, which changes with the set
# of columns and between Julia versions: a map's
# `(geokey, name, value, value_text, last_case, zoom)` was exported as
# `name,geokey,zoom,value_text,value,last_case` (snag export-column-or-b0b632be,
# reporter OutbreakNow:app:review.ux-fable).
@testitem "a table's rows keep its column order through lowering" tags=[:unit, :translation, :regression] begin
    using AlgebraOfVega, JSON
    import AlgebraOfGraphics
    keys_of(row) = collect(keys(row))

    # The reporter's map table, and one with a column added in the middle.
    map_rows = (; geokey=["DE1", "DE2"], name=["Bayern", "Berlin"], value=[1.5, 2.5],
        value_text=["1,5", "2,5"], last_case=["2026-12-01", "2026-12-02"], zoom=["z1", "z2"])
    given = ["geokey", "name", "value", "value_text", "last_case", "zoom"]
    rows = AlgebraOfVega.data_to_vl(map_rows)["values"]
    @test all(r -> keys_of(r) == given, rows)
    wider = (; geokey=map_rows.geokey, level=["Land", "Land"], name=map_rows.name, value=map_rows.value)
    @test keys_of(AlgebraOfVega.data_to_vl(wider)["values"][2]) == ["geokey", "level", "name", "value"]
    # The JSON the page reads lists them so.
    @test AlgebraOfVega._vl_json(rows[1:1]) ==
        """[{"geokey":"DE1","name":"Bayern","value":1.5,"value_text":"1,5","last_case":"2026-12-01","zoom":"z1"}]"""
    # A typed-empty table is still a vector of rows (`_ribbon_to_vl` dispatches on it).
    @test AlgebraOfVega.data_to_vl((; a=Float64[], b=String[]))["values"] isa AbstractVector{<:AbstractDict{String}}

    # In a figure: the report's interval rows, location first, the bounds last.
    estimates = (; location=["A", "B"], date=["2026-12-01", "2026-12-01"], median=[1.0, 2.0],
        lo95=[0.5, 1.5], hi95=[1.5, 2.5], lo50=[0.8, 1.8], hi50=[1.2, 2.2])
    order = ["location", "date", "median", "lo95", "hi95", "lo50", "hi50"]
    vl = to_vegalite(data(estimates) * mapping(:median; y=:location) *
        pointinterval(bands=[:lo95 => :hi95, :lo50 => :hi50], probs=[0.95, 0.5]))
    @test all(r -> keys_of(r) == order, vl["data"]["values"])

    # A faceted figure merges its layers' tables into one: each keeps its order,
    # with the `__src` tag after its columns.
    obs = (; x=[1.0, 2.0], y=[1.0, 2.0], g=["a", "b"])
    model = (; g=["a", "b"], x=[1.0, 2.0], m=[3.0, 4.0])
    fvl = to_vegalite(data(obs) * mapping(:x, :y; col=:g) * visual(Scatter) +
                      data(model) * mapping(:x, :m; col=:g) * visual(Lines))
    merged = fvl["data"]["values"]
    @test [keys_of(r) for r in merged if r["__src"] == "_s1"] == fill(["x", "y", "g", "__src"], 2)
    @test [keys_of(r) for r in merged if r["__src"] == "_s2"] == fill(["g", "x", "m", "__src"], 2)

    # A sparse grid's pads are copies of a given row (`_pad_row`): the grid still
    # fills, and the real rows keep their order.
    sparse = (; x=[1.0, 2.0], y=[10.0, 0.5], lesion=["L1", "L2"], source=["size", "ratio"])
    svl = to_vegalite(data(sparse) * mapping(:x, :y; row=:lesion, col=:source) * visual(Scatter) *
        config(scales=scales(Column=(categories=["size", "ratio"],))))
    pads = [r for r in svl["data"]["values"] if get(r, "__aov_pad", false) === true]
    real = [r for r in svl["data"]["values"] if get(r, "__aov_pad", false) !== true]
    @test length(pads) == 2
    @test all(r -> keys_of(r) == ["x", "y", "lesion", "source"], real)

    # The page's copy goes out column by column (`to_node`'s wire) in the same
    # order, and reads back so.
    wire = AlgebraOfVega._wire_rows(rows)
    @test collect(keys(wire["columns"])) == given
    back = AlgebraOfVega._rows_from_wire(JSON.parse(AlgebraOfVega._vl_json(wire)))
    @test all(r -> keys_of(r) == given, back)
end

# The rows a `bands=` ribbon writes are the table's own (`data_to_vl`), and its
# single-x glyph marks those very rows in Julia: the mark must reach the spec.
@testitem "a bands= ribbon's single-x mark reaches its ordered rows" tags=[:unit, :translation, :regression] begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    # Group "b" sits at a single x.
    t = (; x=[1.0, 2.0, 1.0], m=[1.0, 2.0, 3.0], lo=[0.5, 1.5, 2.5], hi=[1.5, 2.5, 3.5], g=["a", "a", "b"])
    vl = to_vegalite(data(t) * mapping(:x, :m; color=:g) * lineribbon(bands=[:lo => :hi]))
    datas = Any[]
    walk(x) = x isa AbstractDict ? (haskey(x, "values") && x["values"] isa AbstractVector && push!(datas, x["values"]);
        foreach(walk, values(x))) : x isa AbstractVector ? foreach(walk, x) : nothing
    walk(vl)
    marked = [r for vals in datas for r in vals if r isa AbstractDict && get(r, "__single_x__", false) === true]
    @test !isempty(marked)
    @test all(r -> r["g"] == "b", marked)
    @test all(r -> collect(keys(r))[1:5] == ["x", "m", "lo", "hi", "g"], marked)
end

# Rows AoV computes itself have no given order to keep, so each builder writes
# them in a reader's: the keys as mapped (position, colour, facets), the
# estimate, then each interval's lower and upper bound, and a helper such as
# `__single_x__` after them. They were `Dict`s, so ⬇ CSV and "Show data" listed
# them in hash order, which differs between Julia 1.10 and 1.13 (todo `076s2fg`,
# after snag export-column-or-b0b632be).
@testitem "computed summaries write a reader's column order" tags=[:unit, :translation, :regression] begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    # The first row's columns of every dataset a lowered figure holds.
    function columns_of(fig)
        out = Vector{String}[]
        walk(x) = if x isa AbstractDict
            v = get(x, "values", nothing)
            v isa AbstractVector && !isempty(v) && first(v) isa AbstractDict && push!(out, collect(keys(first(v))))
            foreach(walk, values(x))
        elseif x isa AbstractVector
            foreach(walk, x)
        end
        walk(to_vegalite(fig))
        out
    end
    has(fig, cols) = cols in columns_of(fig)

    draws = (; parameter=repeat(["mu", "tau"]; inner=40), method=repeat(["z", "b"]; outer=40),
        value=collect(range(-1.0, 1.0; length=80)))
    @test has(data(draws) * mapping(:value; y=:parameter, color=:method) * pointinterval(probs=[0.9, 0.5]),
        ["parameter", "method", "__point__", "lo_0_9_", "hi_0_9_", "lo_0_5_", "hi_0_5_"])
    dots = data(draws) * mapping(:value; y=:parameter, color=:method) * dotinterval()
    @test has(dots, ["parameter", "method", "quantile"])
    @test has(dots, ["parameter", "method", "__point__", "lo_0_95_", "hi_0_95_", "lo_0_5_", "hi_0_5_"])
    @test has(data(draws) * mapping(:value; col=:parameter) * density(), ["parameter", "val", "dens"])

    # A ribbon over draws; with a colour group at a single x, its mark comes last.
    ts = (; t=repeat(1.0:4.0; outer=20), y=collect(range(0.0, 3.0; length=80)), draw=repeat(1:20; inner=4),
        g=repeat(["a", "b"]; inner=40))
    ribbon = ["t", "g", "__median__", "lo_0_9_", "hi_0_9_", "lo_0_5_", "hi_0_5_"]
    @test has(data(ts) * mapping(:t, :y; group=:draw, color=:g) * lineribbon(probs=[0.9, 0.5]), ribbon)
    single = (; t=vcat(ts.t, fill(2.0, 4)), y=vcat(ts.y, [1.0, 1.1, 1.2, 1.3]), draw=vcat(ts.draw, 1:4),
        g=vcat(ts.g, fill("c", 4)))
    @test has(data(single) * mapping(:t, :y; group=:draw, color=:g) * lineribbon(probs=[0.9, 0.5]),
        [ribbon..., "__single_x__"])

    # `linear()` and `smooth()` bands: the colour, then the band.
    xy = (; x=collect(1.0:10.0), y=collect(1.0:10.0) .+ repeat([0.1, -0.2], 5), g=repeat(["p", "q"]; inner=5))
    @test has(data(xy) * mapping(:x, :y; color=:g) * linear(interval=:confidence), ["g", "x", "y_hat", "y_lo", "y_hi"])
    @test has(data(xy) * mapping(:x, :y; color=:g) * smooth(interval=:confidence), ["g", "x", "y_hat", "y_lo", "y_hi"])
    @test has(data(xy) * mapping(:x, :y) * linear(interval=:confidence), ["x", "y_hat", "y_lo", "y_hi"])
    # A colour that shares a band column's name still sets that column, as before.
    keyed = AlgebraOfVega._keyed_rows(AlgebraOfVega.compute_linear_ci([1.0, 2.0, 3.0], [1.0, 2.5, 2.9]; npoints=3),
        ["x"], ("k",))
    @test all(r -> collect(keys(r)) == ["x", "y_hat", "y_lo", "y_hi"] && r["x"] == "k", keyed)

    # Pregrouped data: x, then y.
    @test has(pregrouped(fill.(1:2, 5), [collect(1.0:5.0) for _ in 1:2]), ["x", "y"])

    # The figure's Markdown summary counts these rows' columns, as it does a
    # given table's (both `_Row`s; it counted only `Dict` rows).
    @test occursin("- data: 4 rows × 7 columns (inline)",
        plot_summary_md(to_vegalite(data(draws) * mapping(:value; y=:parameter, color=:method) *
            pointinterval(probs=[0.9, 0.5]); interactive=false)))
    @test occursin("- data: 2 rows × 2 columns (inline)",
        plot_summary_md(to_vegalite(data((; a=[1.0, 2.0], b=[3.0, 4.0])) * mapping(:a, :b) * visual(Scatter))))

    # The static path's column table keeps the rows' order.
    rows = AlgebraOfVega.compute_ribbon_summary(ts, "t", "y", "draw", [0.9]; color_field="g")
    @test keys(AlgebraOfVega._rows_to_columntable(rows)) == (:t, :g, :__median__, :lo_0_9_, :hi_0_9_)
end
