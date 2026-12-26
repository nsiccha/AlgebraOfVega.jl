using TestItemRunner

# A table with DataAPI column labels, as on a DataFrame.
@testmodule AoVLabelledColumns begin
    using Tables
    export Labelled
    struct Labelled{T,L} <: Tables.AbstractColumns
        columns::T
        labels::L
    end
    Tables.columnnames(t::Labelled) = Tables.columnnames(getfield(t, :columns))
    Tables.getcolumn(t::Labelled, n::Symbol) = Tables.getcolumn(getfield(t, :columns), n)
    Tables.getcolumn(t::Labelled, i::Int) = Tables.getcolumn(getfield(t, :columns), i)
    Tables.schema(t::Labelled) = Tables.schema(getfield(t, :columns))
    Tables.DataAPI.colmetadatasupport(::Type{<:Labelled}) = (read=true, write=false)
    Tables.DataAPI.colmetadatakeys(t::Labelled, n) = haskey(getfield(t, :labels), Symbol(n)) ? ("label",) : ()
    Tables.DataAPI.colmetadata(t::Labelled, n, key::AbstractString; kw...) = getfield(t, :labels)[Symbol(n)]
end

# `mapping(:x => f)` draws `f` of each row, as AlgebraOfGraphics does. `vdraw` drew
# the column itself, under the function's label.

@testsnippet AoVComputedColumns begin
    using AlgebraOfVega, Tables
    double(v) = 2v
    shout(s) = uppercase(s) * "!"
    rows = (; x=repeat([1.0, 2.0, 3.0]; inner=8), y=[sin(i) + i / 6 for i in 1:24],
        g=repeat(["a", "a", "b", "b"], 6), h=repeat(["u", "v"], 12))
    # The figure with the function, and the one whose table holds the column.
    same(f, table, by_function, by_column) =
        f(data(table) * by_function) == f(data(merge(table, by_column.table)) * by_column.mapping)
    column(m; table...) = (; mapping=m, table=(; table...))
    yy = (; y_computed=double.(rows.y))
    xx = (; x_computed=double.(rows.x))
    gg = (; g_computed=shout.(rows.g))
end

@testitem "a function in a mapping is applied on every channel" setup=[AoVComputedColumns] tags=[:translation, :regression] begin
    before = deepcopy(rows)
    s = to_vegalite(data(rows) * mapping(:x => double => "Twice", :y) * visual(Scatter))
    @test s["encoding"]["x"]["field"] == "x_computed" && s["encoding"]["x"]["title"] == "Twice"
    @test [r["x_computed"] for r in s["data"]["values"]] == 2 .* rows.x
    @test any(t -> t["field"] == "x_computed" && t["title"] == "Twice", s["encoding"]["tooltip"])
    @test rows == before
    # Without a label the title is the column's name, as in AlgebraOfGraphics.
    @test to_vegalite(data(rows) * mapping(:x => double, :y) * visual(Scatter))["encoding"]["x"]["title"] == "x"
    for ch in (:color, :marker, :row, :col, :layout, :text)
        named(sel) = mapping(:x, :y; NamedTuple{(ch,)}((sel,))...) * visual(ch === :text ? AlgebraOfVega.Makie.Text : Scatter)
        @test same(to_vegalite, rows, named(:g => shout => "Group"), column(named(:g_computed => "Group"); gg...))
        @test same(to_vegalite, rows, named(:g => shout), column(named(:g_computed => "g"); gg...))
    end
    # Row tables and tables without rows.
    for table in (Tables.rowtable(rows), (; x=Float64[], y=Float64[], g=String[], h=String[]))
        t = to_vegalite(data(table) * mapping(:x => double, :y) * visual(Scatter))
        @test [r["x_computed"] for r in t["data"]["values"]] == 2 .* Tables.getcolumn(Tables.columns(table), :x)
    end
    # A column with that name already is left alone.
    taken = merge(rows, (; x_computed=rows.y))
    t = to_vegalite(data(taken) * mapping(:x => double, :x_computed) * visual(Scatter))
    @test t["encoding"]["x"]["field"] == "x_computed_2" && t["encoding"]["y"]["field"] == "x_computed"
end

@testitem "a function in a mapping reaches every analysis" setup=[AoVComputedColumns] tags=[:translation, :analysis, :regression] begin
    fx, fy, fg = :x => double => "X", :y => double => "Y", :g => shout => "G"
    cx, cy, cg = :x_computed => "X", :y_computed => "Y", :g_computed => "G"
    all_three = merge(xx, yy, gg)
    for term in (visual(Lines), linear(), smooth(), expectation(), lineribbon(), ribbon(), visual(BoxPlot), visual(BarPlot))
        @test same(to_vegalite, rows, mapping(fx, fy; color=fg) * term, column(mapping(cx, cy; color=cg) * term; all_three...))
        @test same(to_vegalite, rows, mapping(fx, fy; col=fg) * term, column(mapping(cx, cy; col=cg) * term; all_three...))
    end
    only_y = merge(yy, gg)
    for term in (density(), histogram(), visual(ECDFPlot))
        @test same(to_vegalite, rows, mapping(fy; color=fg) * term, column(mapping(cy; color=cg) * term; only_y...))
        @test same(to_vegalite, rows, mapping(fy; row=fg) * term, column(mapping(cy; row=cg) * term; only_y...))
    end
    @test same(to_vegalite, rows, mapping(fg) * frequency(), column(mapping(cg) * frequency(); gg...))
    @test same(to_vegalite, rows, mapping(fy; y=fg) * density(), column(mapping(cy; y=cg) * density(); only_y...))
    for term in (pointinterval(), gradient_interval(), dotinterval())
        @test same(to_vegalite, rows, mapping(fy; y=fg) * term, column(mapping(cy; y=cg) * term; only_y...))
    end
    # A map's shapes and the two forms of scales.
    geo = Dict("type" => "FeatureCollection", "features" => [Dict("type" => "Feature", "properties" => Dict("id" => i),
        "geometry" => Dict("type" => "Polygon", "coordinates" => [[[i, 0], [i, 1], [i + 1, 1], [i, 0]]])) for i in 1:2])
    towns = (; id=[1, 2], v=[3.0, 4.0])
    @test to_vegalite(data(towns) * mapping(:id; color=:v => double => "V") * geoshape(geo; key="id")) ==
        to_vegalite(data(merge(towns, (; v_computed=[6.0, 8.0]))) * mapping(:id; color=:v_computed => "V") * geoshape(geo; key="id"))
    sc = scales(Color=(; categories=["B!", "A!"]))
    @test same(v -> to_vegalite(v * visual(Scatter), sc), rows, mapping(fx, fy; color=fg), column(mapping(cx, cy; color=cg); all_three...))
    # The channel picker.
    remap = (; dims=["h" => "H"], pinned=:row)
    picked(v) = to_vegalite(v * visual(Scatter); auto_remap=remap)
    @test same(picked, rows, mapping(fx, fy; color=:h), column(mapping(cx, cy; color=:h); merge(xx, yy)...))
end

@testitem "functions of several columns, direct values and composed helpers" setup=[AoVComputedColumns] tags=[:translation, :regression] begin
    enc(m) = to_vegalite(data(rows) * m * visual(Scatter))
    values(s, ch) = [r[s["encoding"][ch]["field"]] for r in s["data"]["values"]]
    s = enc(mapping((:x, :y) => (+) => "Sum", (:x, :y) => (a, b) -> a / b))
    @test values(s, "x") == rows.x .+ rows.y && s["encoding"]["x"]["title"] == "Sum"
    @test values(s, "y") == rows.x ./ rows.y && s["encoding"]["y"]["title"] == ""
    @test s["encoding"]["x"]["field"] != s["encoding"]["y"]["field"]
    @test values(enc(mapping((1, 2) => (+), :y)), "x") == rows.x .+ rows.y
    # Several columns alone are their tuples, a category.
    s = enc(mapping(:x, :y; color=(:g, :h)))
    @test s["encoding"]["color"]["type"] == "nominal" && Set(values(s, "color")) == Set(string.(tuple.(rows.g, rows.h)))
    # Values that are no column of the table, and one value for every row.
    @test values(enc(mapping(direct(collect(1.0:24)) => double, :y)), "x") == 2 .* (1:24)
    @test values(enc(mapping(direct(collect(1.0:24)) => "Index", :y)), "x") == 1:24
    @test enc(mapping(direct(4) => double, :y))["encoding"]["x"]["datum"] == 8
    @test values(enc(mapping((:x, direct(10)) => (+), :y)), "x") == rows.x .+ 10
    # AoV's own helpers after a function, or composed with it.
    for sel in (:x => nonnumeric ∘ double, :x => double => nonnumeric)
        local s = enc(mapping(sel, :y))
        @test s["encoding"]["x"]["type"] == "nominal" && values(s, "x") == 2 .* rows.x
    end
    s = enc(mapping(:x, :y; color=:g => sorter("B!", "A!") ∘ shout))
    @test s["encoding"]["color"]["sort"] == ["B!", "A!"] && Set(values(s, "color")) == Set(["A!", "B!"])
    # Types convert, missing values stay missing for a function that keeps them.
    @test enc(mapping(:x => string, :y))["encoding"]["x"]["type"] == "nominal"
    holes = (; x=[1.0, missing, 3.0], y=[1, 2, 3])
    m = to_vegalite(data(holes) * mapping(:x => double, :y) * visual(Scatter))
    @test isequal([r["x_computed"] for r in m["data"]["values"]], [2.0, missing, 6.0])
    allmissing = to_vegalite(data((; x=[missing, missing], y=[1, 2])) * mapping(:x => double, :y) * visual(Scatter))
    @test all(r -> ismissing(r["x_computed"]) || isnothing(r["x_computed"]), allmissing["data"]["values"])
    # A selector that maps no function is the same object, not a copy.
    plain = data(rows) * mapping(:x => "X", :y; color=:g => sorter("b", "a") => "G", row=:h => nonnumeric, text=:g => verbatim)
    @test AlgebraOfVega._resolve_column_selectors(plain) === plain
end

@testitem "layers share one table and a function runs once" setup=[AoVComputedColumns] tags=[:translation, :layers, :regression] begin
    calls = Ref(0)
    counted(v) = (calls[] += 1; 2v)
    layered = data(rows) * mapping(:x, :y => counted => "Y") * (visual(Scatter) + visual(Lines))
    s = to_vegalite(layered)
    @test calls[] == length(rows.x)
    @test haskey(s["data"], "values") && !any(l -> haskey(l, "data"), s["layer"])
    # Also with a layer of the same table that maps no function.
    s = to_vegalite(data(rows) * (mapping(:x, :y => double) * visual(Scatter) + mapping(:x, :y) * visual(Lines)))
    @test [l["encoding"]["y"]["field"] for l in s["layer"]] == ["y_computed", "y"]
    @test !any(l -> haskey(l, "data"), s["layer"])
    # Each table computes its own.
    other = (; x=[1.0, 2.0], y=[5.0, 6.0])
    s = to_vegalite(data(rows) * mapping(:x, :y => double) * visual(Scatter) +
        data(other) * mapping(:x, :y => double) * visual(Lines))
    @test [r["y_computed"] for r in s["layer"][2]["data"]["values"]] == [10.0, 12.0]
    calls[] = 0
    vdraw(layered; id="once")
    @test calls[] == length(rows.x)
end

@testitem "computed columns keep their order and distinguish callable instances" setup=[AoVComputedColumns] tags=[:translation, :regression] begin
    # Equal keys can still be different callables. Only the same one shares its output.
    struct Shift
        by::Int
    end
    (s::Shift)(v) = v + s.by
    Base.isequal(::Shift, ::Shift) = true
    Base.hash(::Shift, h::UInt) = hash(Shift, h)
    function first_use(table)
        plus, minus = Shift(1), Shift(-1)
        fig = data(table) * mapping(:x => plus, :x => minus; color=:x => plus) * visual(Scatter)
        cols = AlgebraOfVega.extract_data(AlgebraOfVega._resolve_column_selectors(fig))
        @test Tables.columnnames(cols) == [:x, :x_computed, :x_computed_3, :x_computed_2, :x_computed_4]
        @test Tables.getcolumn(cols, 4) == table.x .+ 1
        @test Tables.getcolumn(cols, :x_computed_4) == table.x .- 1
        @test Tables.getcolumn(cols, 2) === table.x_computed
    end
    first_use((; x=[1, 2], x_computed=[9, 8], x_computed_3=[7, 6]))
end

@testitem "a function in a mapping that cannot run is refused" setup=[AoVComputedColumns] tags=[:translation, :regression] begin
    message(f) = try f(); "" catch e; e isa ArgumentError ? e.msg : rethrow() end
    fig(d) = d * mapping(:x => double, :y) * visual(Scatter)
    # The page fetches or sends these rows itself.
    @test occursin("/rows.json", message(() -> to_vegalite(fig(data(by_url(rows, "/rows.json"))))))
    @test occursin("losses", message(() -> to_vegalite(fig(data(rows; name="losses")))))
    bands = (; x=[1.0, 2.0], m=[2.0, 3.0], lo=[1.0, 2.0], hi=[3.0, 4.0])
    for term in (lineribbon(bands=[:lo => :hi]), ribbon(bands=[:lo => :hi]))
        @test occursin("`lo`–`hi`", message(() -> to_vegalite(data(bands) * mapping(:x, :m => double) * term)))
        # A function on x moves the line and its bands together.
        @test to_vegalite(data(bands) * mapping(:x => double => "X", :m) * term) ==
            to_vegalite(data(merge(bands, (; x_computed=[2.0, 4.0]))) * mapping(:x_computed => "X", :m) * term)
    end
    @test occursin("`lo`–`hi`", message(() -> to_vegalite(data(bands) * mapping(:m => double; y=:x) * pointinterval(bands=[:lo => :hi]))))
    @test occursin("does not have", message(() -> to_vegalite(data(rows) * mapping(:nope => double, :y) * visual(Scatter))))
    @test occursin("one function", message(() -> to_vegalite(data(rows) * mapping(:x => double => double, :y) * visual(Scatter))))
    @test occursin("right after its column", message(() -> to_vegalite(data(rows) * mapping(:x => nonnumeric => double, :y) * visual(Scatter))))
end

@testitem "vdraw and sdraw draw the same values for a mapped function" setup=[AoVComputedColumns, AoVLabelledColumns] tags=[:static, :translation, :regression] begin
    import AlgebraOfGraphics, Makie
    function drawn(spec, P)
        fig = Makie.Figure()
        sdraw!(fig[1, 1], spec)
        axes = [c for c in fig.content if c isa Makie.Axis]
        points = [Tuple(q) for ax in axes for p in ax.scene.plots if p isa P for q in p[1][]]
        (; label=axes[1].xlabel[], points=sort!(points), panels=length(axes))
    end
    # `sdraw` with the function, and with the column in the table.
    function agrees(by_function, by_column, P)
        a = drawn(data(rows) * by_function, P)
        b = drawn(data(merge(rows, xx, yy, gg)) * by_column, P)
        @test !isempty(a.points) && isequal(a, b)
        a
    end
    a = agrees(mapping(:x => double => "Twice", :y => double) * visual(Scatter), mapping(:x_computed => "Twice", :y_computed) * visual(Scatter), Makie.Scatter)
    @test a.label == "Twice" && a.points == sort!(collect(zip(2 .* rows.x, 2 .* rows.y)))
    @test agrees(mapping(:x, :y; col=:g => shout) * visual(Scatter), mapping(:x, :y; col=:g_computed) * visual(Scatter), Makie.Scatter).panels == 2
    # AoV computes these in Julia for `sdraw` too.
    agrees(mapping(:x => double => "X", :y => double) * lineribbon(), mapping(:x_computed => "X", :y_computed) * lineribbon(), Makie.Lines)
    agrees(mapping(:y => double => "Y"; color=:g => shout) * density(), mapping(:y_computed => "Y"; color=:g_computed) * density(), Makie.Lines)
    # Text, with AoV's `verbatim` composed; both renderers write `f`'s strings.
    label = :g => verbatim ∘ shout
    words = mapping(:x, :y; text=label) * visual(Makie.Text)
    fig = Makie.Figure()
    sdraw!(fig[1, 1], data(rows) * words)
    shown = [string(s) for p in only(c for c in fig.content if c isa Makie.Axis).scene.plots if p isa Makie.Text for s in p.text[]]
    v = to_vegalite(data(rows) * words)
    @test sort(shown) == sort(shout.(rows.g)) == sort([r[v["encoding"]["text"]["field"]] for r in v["data"]["values"]])
    # The title `sdraw` gives a column from its table's metadata stays.
    frame = Labelled(rows, (; x="Dose (mg)"))
    for sel in (:x, :x => double)
        local fig = Makie.Figure()
        sdraw!(fig[1, 1], data(frame) * mapping(sel, :y) * visual(Scatter))
        @test only(c for c in fig.content if c isa Makie.Axis).xlabel[] == "Dose (mg)"
    end
    # `sdraw` has a `by_url` table's rows, and draws them.
    @test drawn(data(by_url(rows, "/rows.json")) * mapping(:x => double, :y) * visual(Scatter), Makie.Scatter).points ==
        sort!(collect(zip(2 .* rows.x, rows.y)))
end

@testitem "a page's rows without the computed column are refused in the browser" setup=[AoVChrome, AoVComputedColumns] tags=[:browser, :updates, :regression] begin
    using JSON
    include(joinpath(@__DIR__, "browser_checks.jl"))
    small = (; x=[1.0, 2.0, 3.0], y=[1.0, 2.0, 3.0])
    figure = data(small) * mapping(:x => double => "Twice", :y) * visual(Scatter)
    browser_checks(html(vdraw(figure; id="computed")), joinpath(@__DIR__, "computed_columns.js"),
        "aov-computed-results"; min_checks=5)
end
