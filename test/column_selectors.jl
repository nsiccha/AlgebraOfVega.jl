using TestItemRunner

@testsnippet AoVColumnSelectorFixtures begin
    using AlgebraOfVega, Tables
    rows = (; x=repeat([1.0, 2.0, 3.0]; inner=4),
              y=[1.0, 1.4, 1.2, 1.6, 2.0, 2.5, 2.3, 2.8, 3.0, 3.6, 3.4, 3.9],
              g=repeat(["a", "a", "b", "b"], 3), draw=repeat(1:4, 3))
end

@testitem "integer column selectors follow table order without changing inputs" setup=[AoVColumnSelectorFixtures] tags=[:translation, :regression] begin
    for table in (rows, Tables.rowtable(rows), (; x=Float64[], y=Float64[], g=String[], draw=Int[]))
        before = deepcopy(table)
        indexed = data(table) * mapping(1 => "Position", Int32(2); color=3 => sorter("b", "a") => "Group") * visual(Scatter)
        named = data(table) * mapping(:x => "Position", :y; color=:g => sorter("b", "a") => "Group") * visual(Scatter)
        positions = copy(indexed.positional)
        channels = copy(indexed.named)
        @test to_vegalite(indexed) == to_vegalite(named)
        @test indexed.positional == positions
        @test indexed.named == channels
        @test table == before
    end

    # Column order belongs to each table, including a reordered table.
    swapped = (; y=rows.y, x=rows.x, g=rows.g)
    @test to_vegalite(data(swapped) * mapping(1, 2) * visual(Scatter)) ==
        to_vegalite(data(swapped) * mapping(:y, :x) * visual(Scatter))
    # A numeric datum and numeric selector modifiers are not column indices.
    @test to_vegalite(data(rows) * mapping(direct(2), 2; color=4 => nonnumeric => "Draw") * visual(Scatter)) ==
        to_vegalite(data(rows) * mapping(direct(2), :y; color=:draw => nonnumeric => "Draw") * visual(Scatter))
    for index in (0, -1, 5)
        @test_throws BoundsError to_vegalite(data(rows) * mapping(index, 2) * visual(Scatter))
        @test_throws BoundsError to_vegalite(data(rows) * mapping(1, 2; color=index) * visual(Scatter))
    end
end

@testitem "integer column selectors reach analyses layers ribbons and pickers" setup=[AoVColumnSelectorFixtures] tags=[:translation, :regression] begin
    for table in (rows, Tables.rowtable(rows))
        for analysis in (linear(), smooth(), expectation(), lineribbon(), ribbon())
            @test to_vegalite(data(table) * mapping(1, 2; color=3) * analysis) ==
                to_vegalite(data(table) * mapping(:x, :y; color=:g) * analysis)
        end
        for analysis in (density(), histogram(), visual(ECDFPlot))
            @test to_vegalite(data(table) * mapping(2; color=3) * analysis) ==
                to_vegalite(data(table) * mapping(:y; color=:g) * analysis)
        end
        @test to_vegalite(data(table) * mapping(3) * frequency()) ==
            to_vegalite(data(table) * mapping(:g) * frequency())
        @test to_vegalite(data(table) * mapping(2; y=3) * pointinterval()) ==
            to_vegalite(data(table) * mapping(:y; y=:g) * pointinterval())
        @test to_vegalite(data(table) * mapping(2; y=3) * (density() + visual(Scatter))) ==
            to_vegalite(data(table) * mapping(:y; y=:g) * (density() + visual(Scatter)))
        @test to_vegalite(data(table) * mapping(1, 2; col=3) * (visual(Scatter) + visual(Lines))) ==
            to_vegalite(data(table) * mapping(:x, :y; col=:g) * (visual(Scatter) + visual(Lines)))

        remap = (; dims=["g" => "Group"], pinned=:row)
        for term in (visual(Scatter), lineribbon(), pointinterval())
            imap, nmap = term.transformation isa AlgebraOfVega.PointIntervalAnalysis ?
                (mapping(2; y=3), mapping(:y; y=:g)) :
                (mapping(1, 2; color=3), mapping(:x, :y; color=:g))
            @test to_vegalite(data(table) * imap * term; auto_remap=remap) ==
                to_vegalite(data(table) * nmap * term; auto_remap=remap)
        end
    end
    # Mixed tables resolve their own positions before a composite is lowered.
    a = data(rows) * mapping(1, 2) * visual(Scatter)
    b = data((; y=rows.y, x=rows.x)) * mapping(2, 1) * visual(Lines)
    @test to_vegalite(a + b) == to_vegalite(
        data(rows) * mapping(:x, :y) * visual(Scatter) +
        data((; y=rows.y, x=rows.x)) * mapping(:x, :y) * visual(Lines))

    bands = (; x=[1.0, 2.0], m=[2.0, 3.0], lo=[1.0, 2.0], hi=[3.0, 4.0])
    for term in (lineribbon(bands=[:lo => :hi]), ribbon(bands=[:lo => :hi]))
        @test to_vegalite(data(bands) * mapping(1, 2 => "Median") * term) ==
            to_vegalite(data(bands) * mapping(:x, :m => "Median") * term)
    end
end

@testitem "integer column selectors preserve addressed tables and map coordinates" setup=[AoVColumnSelectorFixtures] tags=[:translation, :regression] begin
    addressed = by_url(rows, "/rows.json")
    for term in (visual(Scatter), linear(), expectation())
        @test to_vegalite(data(addressed) * mapping(1, 2; color=3) * term) ==
            to_vegalite(data(addressed) * mapping(:x, :y; color=:g) * term)
    end
    @test_throws ArgumentError to_vegalite(data(addressed) * mapping(1, 2) * lineribbon())

    geo = Dict("type" => "FeatureCollection", "features" => [
        Dict("type" => "Feature", "properties" => Dict("g" => "a"),
             "geometry" => Dict("type" => "Polygon", "coordinates" =>
                 [[[0.0, 0.0], [0.0, 5.0], [5.0, 5.0], [5.0, 0.0], [0.0, 0.0]]]))])
    area = data((; g=["a"], value=[1.0])) * mapping(:g; color=:value) * geoshape(geo)
    @test to_vegalite(area + data(rows) * mapping(1, 2) * visual(Scatter)) ==
        to_vegalite(area + data(rows) * mapping(:x, :y) * visual(Scatter))
end

@testitem "posterior sample columns have three n rows for every count" tags=[:regression] begin
    using AlgebraOfVega
    for n in (0, 1, 2, 3, 4, 5, 7, 8, 500)
        rows = sample_posterior_draws(; n)
        @test length(rows.parameter) == length(rows.value) == length(rows.chain) == 3n
        @test rows.parameter == vcat(fill("α", n), fill("β", n), fill("σ", n))
        @test rows.chain == [j % 4 + 1 for _ in 1:3 for j in 0:(n - 1)]
        @test length(table_to_rows(rows)) == 3n
    end
    @test length(sample_posterior_draws().chain) == 1500
end
