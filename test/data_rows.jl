using TestItemRunner

# A table read column by column becomes the plot's rows a column at a time
# (`_table_rows`): every row is a copy of one row holding the table's keys, and
# each column is copied by a loop over its own element type. Building every row
# from the table's `NamedTuple` rows, with a fresh key string per value, took
# 41% of web-sim's cached Time course redraw (138 of 339 profile samples; 32 ms
# for its 17,289 rows, now under 5 ms). The columnar wire then reads each row's
# values in the row's own order instead of hashing every key again (snag
# data-to-vl-build-e5ba7163, reporter Bruno:brmixr:simulator:responsiveness).
@testitem "a column table's rows equal its rows read one by one" tags=[:unit, :translation, :regression] begin
    using AlgebraOfVega, Dates, FillArrays, JSON
    const AoV = AlgebraOfVega
    same_rows(a, b) = length(a) == length(b) && all(eachindex(a)) do i
        collect(keys(a[i])) == collect(keys(b[i])) &&
            all(k -> isequal(a[i][k], b[i][k]) && typeof(a[i][k]) === typeof(b[i][k]), keys(a[i]))
    end

    tables = [
        (; s=["a", "b", "c", "d"], x=[1.0, NaN, Inf, -2.5], i=[1, 2, 3, 4], b=[true, false, true, false],
            m=[1.0, missing, 3.0, missing], d=Date(2024, 1, 1) .+ Day.(0:3), sym=[:p, :q, :r, :s],
            f32=Float32[1, -Inf, 2, NaN], any=Any[1, "x", 2.5, missing]),
        (; scenario=Fill("Daily 100%", 5), day=range(0, 28, length=5), n=1:5),
        (; x=Float64[], y=String[]),
    ]
    for t in tables
        rows = AoV.data_to_vl(t)["values"]
        @test rows isa Vector{AoV._Row}
        # The same rows, keys in the table's order and values as given
        # (non-finite numbers as `nothing`), as converting each row does.
        @test same_rows(rows, AoV._rows_by_row(t))
        if length(rows) >= 2
            rows[1]["s" in keys(rows[1]) ? "s" : "scenario"] = "changed"
            @test !isequal(rows[2][first(keys(rows[2]))], "changed")
        end
    end
    # A table read row by row is converted as before.
    @test same_rows(AoV.data_to_vl([(a=1, b="x"), (a=2.5, b=missing)])["values"],
        AoV._rows_by_row([(a=1, b="x"), (a=2.5, b=missing)]))
    # A column shorter than the first is an error, not truncated rows.
    @test_throws DimensionMismatch AoV.data_to_vl((; a=[1, 2, 3], b=[1, 2]))

    # No key string or growing row per value: well under half of what
    # converting row by row allocates (measured: 11.6 against 31.9 MiB).
    big = (; scenario=repeat(["A", "B"], inner=1000), label=fill("Concentration", 2000),
        day=collect(range(0, 28, length=2000)), q2_5=rand(2000), q50=rand(2000), q97_5=rand(2000))
    AoV.data_to_vl(big); AoV._rows_by_row(big)
    @test (@allocated AoV.data_to_vl(big)) < (@allocated AoV._rows_by_row(big)) / 2

    # The wire reads a row by position when its keys come in the part's order,
    # and by key when they do not; both read back as the rows.
    R = AoV._Row
    for rows in (Any[R("a" => 1, "b" => "x"), R("b" => "y", "a" => 2), R("a" => 3, "b" => "z")],
                 [Dict{String,Any}("k$j" => i * j for j in 1:12) for i in 1:20],
                 AoV.data_to_vl(big)["values"])
        back = AoV._rows_from_wire(JSON.parse(JSON.json(AoV._wire_rows(rows))))
        @test length(back) == length(rows)
        @test all(i -> all(k -> isequal(back[i][k], rows[i][k]), keys(rows[i])), eachindex(rows))
    end
end

# While `to_node`, `vdraw` or `update_spec` lower a figure, a column table's
# rows stay its columns (`_TableRows`): the columnar wire writes them from the
# columns, and they are built as rows only when a pass reads them as rows. One
# `OrderedDict` per row read back into `Vector{Any}` columns was about 15.8 of
# the 54 MB web-sim's Time course allocated per redraw (snag
# inline-data-rows-b948f8e9, reporter Bruno:brmixr:simulator:responsiveness).
@testitem "a column table drawn by to_node stays its columns" tags=[:unit, :translation, :regression] begin
    using AlgebraOfVega, Dates, FillArrays, JSON
    const AoV = AlgebraOfVega
    same_rows(a, b) = length(a) == length(b) && all(eachindex(a)) do i
        collect(keys(a[i])) == collect(keys(b[i])) &&
            all(k -> isequal(a[i][k], b[i][k]) && typeof(a[i][k]) === typeof(b[i][k]), keys(a[i]))
    end
    unbuilt(rows) = rows isa AoV._TableRows && !isnothing(AoV._columns_if_unbuilt(rows))
    wire(rows) = AoV._vl_json(something(AoV._wire_rows(rows), rows))

    tables = [
        (; s=["a", "b", "c", "d"], x=[1.0, NaN, Inf, -2.5], i=[1, 2, 3, 4], b=[true, false, true, false],
            m=[1.0, missing, 3.0, missing], d=Date(2024, 1, 1) .+ Day.(0:3), sym=[:p, :q, :r, :s],
            f32=Float32[1, -Inf, 2, NaN], any=Any[1, "x", 2.5, missing], nan=[NaN, -Inf, nothing, NaN]),
        (; scenario=Fill("Daily 100%", 5), day=range(0, 28, length=5), n=1:5, c=fill(2.5, 5)),
        (; t=collect(0.0:0.25:10.0), k=repeat(["a", "b"], inner=41)[1:41], v=sin.(0.0:0.25:10.0)),
        (; x=Float64[], y=String[]),
    ]
    for t in tables
        lazy = AoV._keep_columns(() -> AoV.data_to_vl(t))["values"]
        built = AoV.data_to_vl(t)["values"]
        @test built isa Vector{AoV._Row}
        @test unbuilt(lazy)
        # The wire from the columns is the built rows' wire, byte for byte,
        # and writing it builds nothing.
        @test wire(lazy) == wire(built)
        @test AoV._row_width(lazy) == AoV._row_width(built)
        @test isequal(collect(AoV._field_values(lazy, "s")), collect(AoV._field_values(built, "s")))
        @test unbuilt(lazy)
        # As rows it is the built rows: the same keys, values and types, and JSON.
        @test same_rows(lazy, built)
        @test AoV._vl_json(lazy) == AoV._vl_json(built)
        @test !unbuilt(lazy) || isempty(built)  # no row to read, none built
    end
    @test_throws DimensionMismatch AoV._keep_columns(() -> AoV.data_to_vl((; a=[1, 2, 3], b=[1, 2])))

    # A pass that changes the rows: the wire writes the rows as they then are.
    t = (; x=[1.0, 2.0, 3.0], g=["a", "b", "c"])
    rows = AoV._keep_columns(() -> AoV.data_to_vl(t))["values"]
    rows[2]["x"] = 20.0
    push!(rows, AoV._Row("x" => 4.0, "g" => "d"))
    back = AoV._rows_from_wire(JSON.parse(wire(rows)))
    @test [r["x"] for r in back] == [1.0, 20.0, 3.0, 4.0] && length(rows) == 4
    @test copy(rows) isa Vector{AoV._Row} && t.x == [1.0, 2.0, 3.0]

    # Whether a ribbon has a group at a single x is read from the columns, as from
    # the rows. An x that is missing or not finite does not count.
    for (t, groups, single) in (((; x=[1, 1, 2, 3, NaN, NaN], g=["a", "a", "b", "b", "c", "c"]), ["g"], true),
                                ((; x=[1.0, 2.0, 3.0], g=["a", "b", "c"]), ["g", "absent"], true),
                                ((; x=[1.0, NaN, 2.0, 3.0], g=["a", "a", "b", "b"]), ["g"], true),
                                ((; x=[1.0, missing], g=["a", "a"]), String[], true),
                                ((; x=[NaN, missing], g=["a", "a"]), ["g"], false),
                                ((; x=[1.0, 2.0, 3.0], g=["a", "a", "a"]), ["g"], false))
        lazy = AoV._keep_columns(() -> AoV.data_to_vl(t))["values"]
        built = AoV.data_to_vl(t)["values"]
        @test AoV._has_single_x_group(lazy, "x", groups) == AoV._has_single_x_group(built, "x", groups) == single
        @test unbuilt(lazy)
        @test wire(lazy) == wire(built)
        @test same_rows(lazy, built)
    end

    # Whole figures: the page `to_node` writes is the one built rows give
    # (`to_vegalite`'s spec drawn as a Dict), byte for byte. (The pages are
    # compared as HTML: a node's `string` also prints the closure that redraws
    # it, which differs between a figure and a Dict.)
    n = 400
    day = collect(range(0.0, 20.0; length=n))
    band = (; scenario=fill("100% q 24", n), day, q2_5=day .* 0.5, q25=day .* 0.8, q50=day, q75=day .* 1.2,
        q97_5=day .* 1.6, output_label=fill("Concentration", n))
    spread = (; day=repeat(day, 2), q50=repeat(day, 2) .* repeat([0.6, 1.4], inner=n),
        line=repeat(["5th", "95th"], inner=n))
    panel(o) = (AoV.data(band) * mapping(:day => "Time (days)", :q50 => "Output $o") *
        lineribbon(bands=[:q2_5 => :q97_5, :q25 => :q75], probs=[0.95, 0.5]) * visual(; color=:ink) +
        AoV.data(spread) * mapping(:day => "Time (days)", :q50 => "Output $o"; group=:line) *
        visual(Lines; linestyle=:dash, linewidth=1, inspectable=false, color=:ink)) *
        config(; link=(; group="tc", key=:output_label))
    single = (; x=[1, 1, 2, 3], y=[1.0, 2.0, 3.0, 4.0], lo=[0.5, 1.5, 2.5, 3.5], hi=[1.5, 2.5, 3.5, 4.5],
        g=["a", "a", "b", "b"])
    figures = [
        vconcat(panel(1), panel(2), panel(3)),
        AoV.data(single) * mapping(:x, :y; color=:g) * lineribbon(bands=[:lo => :hi]),
        AoV.data(tables[1]) * mapping(:i, :x; color=:s) * visual(Scatter),
        AoV.data(tables[2]) * mapping(:day, :c) * visual(Lines) + AoV.data(tables[3]) * mapping(:t, :v) * visual(Scatter),
        AoV.data(tables[3]) * mapping(:t, :v; col=:k) * visual(Lines),
        AoV.data(band; name="bands") * mapping(:day, :q50) * visual(Lines),
        # A layer beside a coloured one: the legend asks whether its rows carry the colour.
        AoV.data(tables[2]) * mapping(:day, :c) * visual(Lines) +
            AoV.data(tables[3]) * mapping(:t, :v; color=:k) * visual(Scatter),
    ]
    html(x) = sprint(show, MIME"text/html"(), x)
    for fig in figures
        @test html(to_node(fig; id="p")) == html(to_node(to_vegalite(fig); id="p"))
        @test html(update_spec("p", fig)) == html(update_spec("p", to_vegalite(fig)))
    end
    # Drawing the Time course shape builds none of its tables' rows: every pass
    # `to_node` runs reads them as columns.
    tables_in(x, acc=AoV._TableRows[]) = (x isa AoV._TableRows ? push!(acc, x) :
        x isa AbstractDict ? foreach(v -> tables_in(v, acc), values(x)) :
        x isa AbstractVector ? foreach(v -> tables_in(v, acc), x) : nothing; acc)
    for fig in figures[[1, 2, 3, 7]]
        vl = AoV._keep_columns(() -> to_vegalite(fig))
        held = tables_in(vl)
        @test !isempty(held) && all(unbuilt, held)
        html(to_node(vl; id="p")); html(update_spec("p", vl))
        @test all(unbuilt, held)
    end
    # And allocates well under half of what building them would.
    fig = first(figures)
    to_node(fig; id="p"); AoV._keep_columns(() -> AoV.data_to_vl(band)["values"])
    lowered = to_vegalite(fig)
    @test (@allocated to_node(fig; id="p")) < (@allocated to_node(lowered; id="p")) +
        (@allocated to_vegalite(fig)) / 2
end
