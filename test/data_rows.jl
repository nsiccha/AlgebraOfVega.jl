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
