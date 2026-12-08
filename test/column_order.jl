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
