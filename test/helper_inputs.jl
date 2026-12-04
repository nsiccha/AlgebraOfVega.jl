using TestItemRunner

@testitem "ecdf grids accept row tables without changing their inputs" tags=[:analysis, :regression] begin
    using AlgebraOfVega, Tables, HTMX
    columns = (; alpha=[3., 1., 2.], beta=[6., 4., 5.], chain=[2, 1, 2])
    rows = Tables.rowtable(columns)
    html(node) = sprint(show, MIME"text/html"(), node)
    for table in (columns, rows, empty(rows), (; alpha=1:3, beta=4:6, chain=1:3))
        before = deepcopy(table)
        for group in (nothing, :chain)
            grid = ecdf_grid(table, [:beta, :alpha]; group, width=170, height=90)
            reference = ecdf_grid(Tables.columntable(table), [:beta, :alpha]; group, width=170, height=90)
            @test grid isa HTMX.Node
            @test html(grid) == html(reference)
            @test first(findfirst("beta", html(grid))) < first(findfirst("alpha", html(grid)))
        end
        @test table == before
        @test ecdf_grid(table, Symbol[]) isa HTMX.Node
    end
end

@testitem "cell charts resolve integer selectors before reading keys and parts" tags=[:cells, :regression] begin
    using AlgebraOfVega, Tables, HTMXObjects
    columns = (; site=[1, 1, 2], cat=["b", "a", "b"], value=[3., 2., 4.])
    for table in (columns, Tables.rowtable(columns))
        before = deepcopy(table)
        indexed = data(table) * mapping(2 => sorter("b", "a") => "Class", Int32(3) => "Count";
                                       layout=1 => "Site") * visual(BarPlot)
        named = data(table) * mapping(:cat => sorter("b", "a") => "Class", :value => "Count";
                                     layout=:site => "Site") * visual(BarPlot)
        positions, channels = copy(indexed.positional), copy(indexed.named)
        cells, reference = cell_charts(indexed), cell_charts(named)
        for key in fieldnames(AlgebraOfVega.CellColumn)
            @test getfield(cells.column, key) == getfield(reference.column, key)
        end
        @test cells.column.parts[1] == ["b" => 3., "a" => 2.]
        @test cells.column.totals == Dict(1 => 5., 2 => 4.)
        @test indexed.positional == positions && indexed.named == channels
        @test table == before

        counted = cell_charts(data(table) * mapping(2; layout=1) * frequency())
        @test counted.column.totals == Dict(1 => 2., 2 => 1.)
        for index in (0, 4)
            @test_throws BoundsError cell_charts(data(table) * mapping(index, 3; layout=1) * visual(BarPlot))
            @test_throws BoundsError cell_charts(data(table) * mapping(2, 3; layout=index) * visual(BarPlot))
        end
    end

    # Each source resolves its own column order; layer metadata survives.
    swapped = (; value=columns.value, site=columns.site, cat=columns.cat)
    function figure(a, b)
        first = data(columns) * a * visual(BarPlot) *
            config(transform=[Dict("filter" => "datum.value >= 0")])
        second = data(swapped) * b * visual(Scatter) *
            config(encoding=Dict("opacity" => Dict("value" => 0.6)))
        (first + second) * config(width=150, height=30, scales=scales(Y=(; zero=false)))
    end
    indexed = figure(mapping(2, 3; layout=1), mapping(3, 1; layout=2))
    named = figure(mapping(:cat, :value; layout=:site), mapping(:cat, :value; layout=:site))
    metadata = deepcopy((indexed.layer_encodings, indexed.layer_transforms))
    cells, reference = cell_charts(indexed), cell_charts(named)
    @test cells.column.vl == reference.column.vl
    @test cells.column.parts == reference.column.parts
    @test (indexed.layer_encodings, indexed.layer_transforms) == metadata
end

@testitem "cell category preparation preserves sparse ordering and missing values" tags=[:cells, :regression] begin
    using AlgebraOfVega
    table = (; site=[1, 1, 1, 2, 2, 3, 3, missing],
             cat=["b", "a", "b", "c", "a", missing, "b", "a"],
             value=[2., 3., 4., 5., 0., 8., NaN, 10.])
    before = deepcopy(table)
    layer = data(table) * mapping(:cat => sorter("c", "b", "absent"), :value; layout=:site) * visual(BarPlot)
    order, rows, parts, totals = AlgebraOfVega._cell_parts(layer, "site")
    @test order == [1, 2, 3]
    @test parts[1] == ["b" => 6., "a" => 3.]
    @test parts[2] == ["c" => 5., "a" => 0.]
    @test isempty(parts[3])
    @test totals == Dict(1 => 9., 2 => 5., 3 => 0.)
    @test isequal(table, before)
    @test AlgebraOfVega._cell_category_order(:cat, ["b", "a", "b"]) == ["a", "b"]
    @test AlgebraOfVega._cell_category_order(:cat, Any["b", 1, "b"]) == Any["b", 1]
    @test AlgebraOfVega._cell_category_order(:cat => sorter("b", "b", "a"), ["a", "b"]) == ["b", "b", "a"]
    repeated = data((; site=[1, 1], cat=["a", "b"], value=[2., 3.])) *
        mapping(:cat => sorter("b", "b", "a"), :value; layout=:site) * visual(BarPlot)
    @test AlgebraOfVega._cell_parts(repeated, "site")[3][1] == ["b" => 3., "b" => 3., "a" => 2.]
end

@testitem "sparse cell preparation avoids all-category scans per row" tags=[:cells, :regression] begin
    using AlgebraOfVega
    # Count key operations rather than wall time: shared-host load cannot hide
    # the former quadratic scans over every category for each cell/order entry.
    const operations = Ref(0)
    struct CountedCategory
        value::Int
    end
    Base.hash(c::CountedCategory, h::UInt) = (operations[] += 1; hash(c.value, h))
    Base.isequal(a::CountedCategory, b::CountedCategory) = (operations[] += 1; isequal(a.value, b.value))
    Base.isless(a::CountedCategory, b::CountedCategory) = isless(a.value, b.value)
    for n in (128, 256)
        cats = CountedCategory.(1:n)
        layer = data((; site=1:n, cat=cats, value=ones(n))) * mapping(:cat, :value; layout=:site) * visual(BarPlot)
        operations[] = 0
        _, _, parts, totals = AlgebraOfVega._cell_parts(layer, "site")
        @test operations[] < 40n
        @test sum(length, values(parts)) == n
        @test all(==(1.), values(totals))
        operations[] = 0
        order = AlgebraOfVega._cell_category_order(:cat => sorter(reverse(cats)), cats)
        @test operations[] < 20n
        @test order == reverse(cats)
    end
end
