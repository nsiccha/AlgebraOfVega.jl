using TestItemRunner

# Shared imports — re-evaluated independently inside every test item that lists
# `AoVTestImports` in its `setup`. Test bodies stay isolated; each item module
# gets its own copy of these `using`s. `Test` is injected automatically.
@testsnippet AoVTestImports begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    using Tables
    using HTMX
    import Statistics
end

# --- Tests ---

"""
`classify_columns` buckets a Tables.jl source's columns into numeric vs
categorical, and the result is invariant to `Tables.columntable` normalization.
"""
@testitem "classify_columns" setup=[AoVTestImports] tags=[:columns] begin
    nt = AlgebraOfVega.sample_cars()
    cols = AlgebraOfVega.classify_columns(nt)
    @test "horsepower" in cols.numeric
    @test "mpg" in cols.numeric
    @test "origin" in cols.categorical
    @test "origin" ∉ cols.numeric
    @test Set(cols.all) == Set(vcat(cols.numeric, cols.categorical))

    ct = Tables.columntable(nt)
    cols2 = AlgebraOfVega.classify_columns(ct)
    @test cols2.numeric == cols.numeric
    @test cols2.categorical == cols.categorical

    rowtable = [(x=1.0, g="a"), (x=2.0, g="b")]
    original = copy(rowtable)
    expected = (all=("x", "g"), numeric=["x"], categorical=["g"])
    @test AlgebraOfVega.classify_columns(rowtable) == expected
    @test AlgebraOfVega.classify_columns(Tables.columntable(rowtable)) == expected
    @test AlgebraOfVega.classify_columns(empty(rowtable)) == expected
    @test rowtable == original

    # Classification only needs column types; lazy columns remain valid inputs.
    using FillArrays
    lazy = (x=1:3, g=Fill("a", 3))
    @test AlgebraOfVega.classify_columns(lazy) == expected
end

"""
`table_to_rows` converts any Tables.jl source into a `Vector{Dict{String,Any}}`,
one dict per row, preserving values by column name.
"""
@testitem "table_to_rows" setup=[AoVTestImports] tags=[:columns] begin
    nt = AlgebraOfVega.sample_tips()
    rows = AlgebraOfVega.table_to_rows(nt)
    @test length(rows) == length(nt.total_bill)
    @test rows[1] isa Dict{String,Any}
    @test rows[1]["total_bill"] == nt.total_bill[1]
    @test rows[1]["sex"] == nt.sex[1]

    # Regression: the element type must be concretely Dict{String,Any} even for
    # an EMPTY table or a column whose eltype is `Any`.
    # An untyped comprehension infers `Any` there and
    # returns a `Vector{Any}`, which misses `_ribbon_to_vl(::AbstractVector{<:AbstractDict{String}})`
    # and 500s a pre-aggregated lineribbon over an empty study.
    empty_rows = AlgebraOfVega.table_to_rows((x=Float64[], median=Float64[], lo=Float64[]))
    @test empty_rows isa Vector{Dict{String,Any}}
    @test isempty(empty_rows)
    anycol_rows = AlgebraOfVega.table_to_rows((study=Any[], x=Any[], median=Float64[]))
    @test anycol_rows isa Vector{Dict{String,Any}}

    rowtable = [(x=1.0, g="a"), (x=2.0, g="b")]
    original = copy(rowtable)
    expected = [Dict{String,Any}("x" => 1.0, "g" => "a"),
                Dict{String,Any}("x" => 2.0, "g" => "b")]
    @test AlgebraOfVega.table_to_rows(rowtable) == expected
    @test AlgebraOfVega.table_to_rows(Tables.columntable(rowtable)) == expected
    typed_empty_rows = AlgebraOfVega.table_to_rows(empty(rowtable))
    @test typed_empty_rows isa Vector{Dict{String,Any}}
    @test isempty(typed_empty_rows)
    @test rowtable == original

    using FillArrays
    backing = [10.0, 20.0, 30.0]
    lazy = (x=1:2, g=Fill("a", 2), value=view(backing, 1:2))
    lazy_rows = AlgebraOfVega.table_to_rows(lazy)
    @test lazy_rows == [Dict{String,Any}("x" => i, "g" => "a", "value" => 10.0i) for i in 1:2]
    @test backing == [10.0, 20.0, 30.0]
    lazy_rows[1]["value"] = -1.0
    @test backing == [10.0, 20.0, 30.0]

    special = [(value=missing,), (value=NaN,), (value=Inf,)]
    @test isequal(AlgebraOfVega.table_to_rows(special),
                  [Dict{String,Any}("value" => missing), Dict{String,Any}("value" => NaN),
                   Dict{String,Any}("value" => Inf)])
end

"""
`explorer_js` emits the client-side data-explorer runtime: channel selectors,
container sizing, independent-axis resolve, and default cell dimensions.
"""
@testitem "explorer_js" setup=[AoVTestImports] tags=[:explorer] begin
    js = AlgebraOfVega.explorer_js()
    @test occursin("ex-group", js)
    @test occursin("encoding.detail", js)
    @test occursin("ex-color", js)
    @test occursin("ex-x", js)
    @test occursin("'container'", js)
    @test occursin("height: 350", js)

    js2 = AlgebraOfVega.explorer_js(; namespace="Foo.", plot_selector="#myplot", spec_selector="#myspec")
    @test occursin("Foo.", js2)
    @test occursin("#myplot", js2)
    @test occursin("#myspec", js2)

    js3 = AlgebraOfVega.explorer_js(; width=800, height=500)
    @test occursin("width: 800", js3)
    @test occursin("height: 500", js3)
    @test !occursin("'container'", js3)

    @test occursin("var cellWidth = 250", js)
    @test occursin("Math.max(100, Math.floor((availWidth - 60) / nCols))", js)
    @test occursin("clientWidth", js)

    @test occursin("ex-indep-x", js)
    @test occursin("ex-indep-y", js)
    @test occursin("resolve", js)
    @test occursin("independent", js)
end

"""
`explorer_controls_html` renders the explorer's control panel — channel/mark
pickers, per-dataset defaults, and independent-axis toggles.
"""
@testitem "explorer_controls_html" setup=[AoVTestImports] tags=[:explorer] begin
    datasets = AlgebraOfVega.default_explorer_datasets()
    html = AlgebraOfVega.explorer_controls_html(datasets)
    @test occursin("ex-group", html)
    @test occursin("ex-color", html)
    @test occursin("ex-col", html)
    @test occursin("ex-row", html)
    @test occursin("ex-mark", html)
    @test occursin("Group:", html)

    # default dataset gets selected attribute
    @test occursin("<option value=\"penguins\" selected>", html)

    html2 = AlgebraOfVega.explorer_controls_html(datasets; default_ds="cars", default_x="mpg", default_y="horsepower", default_color="origin")
    @test occursin("<option value=\"cars\" selected>", html2)
    @test occursin("<option value=\"mpg\" selected>", html2)
    @test occursin("<option value=\"horsepower\" selected>", html2)
    @test occursin("<option value=\"origin\" selected>", html2)

    html3 = AlgebraOfVega.explorer_controls_html(datasets; marks=["point" => "scatter", "line" => "line"])
    @test occursin("scatter", html3)
    @test !occursin("boxplot", html3)

    html4 = AlgebraOfVega.explorer_controls_html(datasets; default_mark="line")
    @test occursin("<option value=\"line\" selected>", html4)

    @test occursin("ex-indep-x", html)
    @test occursin("ex-indep-y", html)
    @test occursin("Independent X", html)
    @test occursin("Independent Y", html)
end

"""
`explorer_widget` assembles the full explorer node; it returns a renderable for
a range of options (titles, spec visibility, defaults, custom marks).
"""
@testitem "explorer_widget" setup=[AoVTestImports] tags=[:explorer] begin
    datasets = AlgebraOfVega.default_explorer_datasets()

    w = AlgebraOfVega.explorer_widget(datasets)
    @test w !== nothing

    w2 = AlgebraOfVega.explorer_widget(datasets; title="My Explorer", subtitle="Custom subtitle")
    @test w2 !== nothing

    w3 = AlgebraOfVega.explorer_widget(datasets; title=nothing, subtitle=nothing)
    @test w3 !== nothing

    w4 = AlgebraOfVega.explorer_widget(datasets; show_spec=false)
    @test w4 !== nothing

    w5 = AlgebraOfVega.explorer_widget(datasets;
        default_x="mpg", default_y="horsepower", default_color="origin",
        default_mark="line", width=800, height=400)
    @test w5 !== nothing

    w6 = AlgebraOfVega.explorer_widget(datasets; marks=["point" => "scatter"])
    @test w6 !== nothing

    ws = string(w)
    @test occursin("ex-indep-x", ws)
    @test occursin("ex-indep-y", ws)
    @test occursin("Independent X", ws)
    @test occursin("Independent Y", ws)
end

"""
`explorer_data_init_js` serializes the explorer datasets + column metadata into
the client-side bootstrap globals `_explorerDatasets` / `_explorerColumns`.
"""
@testitem "explorer_data_init_js" setup=[AoVTestImports] tags=[:explorer] begin
    datasets = AlgebraOfVega.default_explorer_datasets()
    js = AlgebraOfVega.explorer_data_init_js(datasets)
    @test occursin("_explorerDatasets", js)
    @test occursin("_explorerColumns", js)

    rows = [(x=1.0, g="a"), (x=2.0, g="b")]
    @test AlgebraOfVega.explorer_data_init_js(Dict("rows" => rows)) ==
          AlgebraOfVega.explorer_data_init_js(Dict("rows" => Tables.columntable(rows)))
end

"""
The bundled sample datasets are well-formed Tables.jl sources: non-empty, with
every column the same length.
"""
@testitem "sample datasets" setup=[AoVTestImports] tags=[:datasets] begin
    for f in [AlgebraOfVega.sample_cars, AlgebraOfVega.sample_tips,
              AlgebraOfVega.sample_stocks, AlgebraOfVega.sample_temperatures]
        tbl = f()
        cols = Tables.columnnames(tbl)
        @test length(cols) > 0
        n = length(Tables.getcolumn(tbl, first(cols)))
        @test n > 0
        for c in cols
            @test length(Tables.getcolumn(tbl, c)) == n
        end
    end
end

"""
`_resolve_filter_include` normalizes the explorer's `filter_include` spec
(list, unary predicate, or `(col, val)` predicate) to `Dict{String,Vector{String}}`,
and `_filter_init_js` emits the matching client bootstrap.
"""
@testitem "filter_include" setup=[AoVTestImports] tags=[:explorer] begin
    datasets = AlgebraOfVega.default_explorer_datasets()
    tbl = datasets["cars"]

    @test AlgebraOfVega._resolve_filter_include(nothing, tbl) === nothing

    resolved = AlgebraOfVega._resolve_filter_include(Dict("origin" => ["USA", "Japan"]), tbl)
    @test resolved isa Dict{String, Vector{String}}
    @test Set(resolved["origin"]) == Set(["USA", "Japan"])

    resolved2 = AlgebraOfVega._resolve_filter_include(Dict("origin" => v -> v != "Europe"), tbl)
    @test resolved2 isa Dict{String, Vector{String}}
    @test "Europe" ∉ resolved2["origin"]
    @test length(resolved2["origin"]) > 0

    resolved3 = AlgebraOfVega._resolve_filter_include((col, val) -> col != "origin" || val != "Europe", tbl)
    @test resolved3 isa Dict{String, Vector{String}}
    @test "Europe" ∉ resolved3["origin"]

    @test AlgebraOfVega._filter_init_js(nothing, "AoV.") == ""

    js = AlgebraOfVega._filter_init_js(Dict("origin" => ["USA"]), "AoV.")
    @test occursin("_explorerFilterSelected", js)
    @test occursin("new Set", js)

    w = AlgebraOfVega.explorer_widget(datasets; default_filter_include=Dict("species" => ["Adelie"]))
    @test w !== nothing
end

"""
`_default_marks` is the explorer's canonical mark menu — seven entries, `point`
first, including the `line+ribbon` uncertainty mark.
"""
@testitem "_default_marks" setup=[AoVTestImports] tags=[:explorer] begin
    marks = AlgebraOfVega._default_marks()
    @test marks isa Vector{Pair{String,String}}
    @test length(marks) == 7
    @test first(first(marks)) == "point"
    @test any(p -> first(p) == "line+ribbon", marks)
end

"""
The explorer runtime supports per-axis log scales via the `ex-log-x` / `ex-log-y`
toggles.
"""
@testitem "explorer_js log scale" setup=[AoVTestImports] tags=[:explorer] begin
    js = AlgebraOfVega.explorer_js()
    @test occursin("ex-log-x", js)
    @test occursin("ex-log-y", js)
    @test occursin("type: 'log'", js)
    # Only a linear quantitative axis gets `zero: false`: Vega-Lite drops it, with
    # a console warning, from a log scale and from a nominal axis's band/point
    # scale (snag `log-scale-zero-w-7b997a94`).
    @test occursin("xType === 'quantitative' && mark !== 'bar' && !logX ? {zero: false} : {}", js)
    @test occursin("yType === 'quantitative' && mark !== 'bar' && !logY ? {zero: false} : {}", js)
end

"""
The explorer runtime implements the client-side line+ribbon summary (per-x
median + quantile bands) driven by the `ex-ribbon-levels` control.
"""
@testitem "explorer_js line+ribbon" setup=[AoVTestImports] tags=[:explorer] begin
    js = AlgebraOfVega.explorer_js()
    @test occursin("line+ribbon", js)
    @test occursin("_quantile", js)
    @test occursin("_median", js)
    @test occursin("ex-ribbon-levels", js)
    @test occursin("summaryData", js)
end

"""
The explorer control panel exposes the log-scale toggles and the (initially
hidden) ribbon-levels control, revealed for the `line+ribbon` mark.
"""
@testitem "explorer_controls_html log and ribbon" setup=[AoVTestImports] tags=[:explorer] begin
    datasets = AlgebraOfVega.default_explorer_datasets()
    html = AlgebraOfVega.explorer_controls_html(datasets)
    @test occursin("ex-log-x", html)
    @test occursin("ex-log-y", html)
    @test occursin("Log X", html)
    @test occursin("Log Y", html)
    @test occursin("ex-ribbon-levels", html)
    @test occursin("Ribbon levels:", html)
    @test occursin("id=\"ex-ribbon-levels-label\" class=\"u-hidden\"", html)

    html2 = AlgebraOfVega.explorer_controls_html(datasets; default_mark="line+ribbon")
    @test occursin("line + ribbon", html2)
end

"""
The dataset dropdown is hidden when only one dataset is present and shown
(labelled `Dataset:`) when several are.
"""
@testitem "explorer_controls_html dataset hiding" setup=[AoVTestImports] tags=[:explorer] begin
    single = Dict("mydata" => AlgebraOfVega.sample_cars())
    html = AlgebraOfVega.explorer_controls_html(single)
    @test occursin("<label class=\"u-hidden\">Dataset:", html)
    @test occursin("ex-dataset", html)

    multi = AlgebraOfVega.default_explorer_datasets()
    html2 = AlgebraOfVega.explorer_controls_html(multi)
    @test occursin("Dataset:", html2)
end

"""
The explorer accepts a bare (single) Tables.jl source in addition to a
`Dict` of datasets; `_wrap_datasets` normalizes a bare table under a `"data"` key.
"""
@testitem "bare table support" setup=[AoVTestImports] tags=[:explorer] begin
    tbl = AlgebraOfVega.sample_penguins()

    html = AlgebraOfVega.explorer_controls_html(tbl)
    @test occursin("ex-x", html)
    @test occursin("<label class=\"u-hidden\">Dataset:", html)

    w = AlgebraOfVega.explorer_widget(tbl;
        default_x="bill_length", default_y="bill_depth")
    @test w !== nothing

    d = Dict("a" => tbl)
    @test AlgebraOfVega._wrap_datasets(d) === d

    wrapped = AlgebraOfVega._wrap_datasets(tbl)
    @test wrapped isa Dict
    @test haskey(wrapped, "data")
end

"""
The assembled `explorer_widget` string carries the log-scale and ribbon-levels
controls end-to-end.
"""
@testitem "explorer_widget log and ribbon" setup=[AoVTestImports] tags=[:explorer] begin
    datasets = AlgebraOfVega.default_explorer_datasets()
    ws = string(AlgebraOfVega.explorer_widget(datasets))
    @test occursin("ex-log-x", ws)
    @test occursin("ex-log-y", ws)
    @test occursin("Log X", ws)
    @test occursin("Log Y", ws)
    @test occursin("ex-ribbon-levels", ws)
    @test occursin("Ribbon levels", ws)
end

"""
`pregrouped` builds a boxplot layer from parallel group/value vectors. Renamer
labels feed the nominal-x `sort` order; without a renamer, group keys stringify.
`is_pregrouped` detects the resulting layer.
"""
@testitem "pregrouped boxplot" setup=[AoVTestImports] tags=[:translation] begin
    # Basic pregrouped with renamer
    spec_obj = pregrouped(
        fill.(1:3, 10) => renamer(["A", "B", "C"]),
        [randn(10) for _ in 1:3]
    ) * visual(BoxPlot)
    vl = to_vegalite(spec_obj)
    @test vl["mark"] == "boxplot"
    @test haskey(vl, "data")
    @test length(vl["data"]["values"]) == 30  # 3 groups x 10 obs
    @test vl["encoding"]["x"]["type"] == "nominal"
    @test vl["encoding"]["y"]["type"] == "quantitative"
    @test vl["encoding"]["x"]["sort"] == ["A", "B", "C"]
    # Check that renamer labels are applied
    labels = Set(r["x"] for r in vl["data"]["values"])
    @test labels == Set(["A", "B", "C"])

    # Pregrouped without renamer
    spec_obj2 = pregrouped(
        fill.(1:2, 5),
        [randn(5) for _ in 1:2]
    ) * visual(BoxPlot)
    vl2 = to_vegalite(spec_obj2)
    @test vl2["mark"] == "boxplot"
    @test length(vl2["data"]["values"]) == 10
    labels2 = Set(r["x"] for r in vl2["data"]["values"])
    @test labels2 == Set(["1", "2"])

    # is_pregrouped detection
    layer = pregrouped(fill.(1:2, 5), [randn(5) for _ in 1:2])
    # pregrouped() returns a single Layer (data * mapping)
    @test AlgebraOfVega.is_pregrouped(layer)
    @test to_vegalite(layer)["mark"] == "boxplot"
end

"""
`vdata` is an alias for `data`; specs built with either lower to identical
Vega-Lite.
"""
@testitem "vdata alias" setup=[AoVTestImports] tags=[:translation] begin
    df = (; x=[1, 2, 3], y=[4, 5, 6])
    # vdata should work identically to data
    spec1 = data(df) * mapping(:x, :y) * visual(Scatter)
    spec2 = vdata(df) * mapping(:x, :y) * visual(Scatter)
    @test to_vegalite(spec1) == to_vegalite(spec2)
end

"""
Scalar Scatter `markersize` lowers to a Vega area that preserves the static
dot's screen extent (snag `aov-markersize-s-6a30216c`): Makie lengths vs
Vega-Lite px². `markersize=8` → `mark.size=32` (Vega draws √32 ≈ 5.7px,
matching the static ≈5.6px dot); a VL-spelled `size` passes through, mapped
(data-driven) sizes are untouched, and the static remap inverts.
"""
@testitem "scatter markersize lowers to Vega area" setup=[AoVTestImports] tags=[:translation] begin
    df = (; x=[1.0, 2.0, 3.0], y=[4.0, 5.0, 6.0])

    # Scalar markersize converts length → area (8²/2).
    vl = to_vegalite(data(df) * mapping(:x, :y) * visual(Scatter; markersize=8))
    @test vl["mark"]["type"] == "point"
    @test vl["mark"]["size"] ≈ 32.0
    vl6 = to_vegalite(data(df) * mapping(:x, :y) * visual(Scatter; markersize=6))
    @test vl6["mark"]["size"] ≈ 18.0
    @test AlgebraOfVega._markersize_to_vl_size(8) ≈ 32.0

    # VL-spelled `size` is already an area: untouched.
    vl_vl = to_vegalite(data(df) * mapping(:x, :y) * visual(Scatter; size=30))
    @test vl_vl["mark"]["size"] == 30

    # Non-scatter marks keep the old passthrough (a line `size` is a width).
    vl_line = to_vegalite(data(df) * mapping(:x, :y) * visual(ScatterLines; markersize=8))
    @test vl_line["mark"]["size"] == 8

    # Mapped (data-driven) sizes are data values, not lengths: untouched.
    dfm = (; x=[1.0, 2.0], y=[3.0, 4.0], w=[1.0, 2.0])
    vl_map = to_vegalite(data(dfm) * mapping(:x, :y; markersize=:w) *
                         visual(Scatter; opacity=0.5))
    @test vl_map["encoding"]["size"]["field"] == "w"
    @test !haskey(vl_map["mark"], "size")

    # Static remap inverts: Vega area → Makie length (√(2·32) = 8).
    @test AlgebraOfVega._vl_size_to_markersize(32) ≈ 8.0
    @test AlgebraOfVega._vl_size_to_markersize(0) == 0
    spec = data(df) * mapping(:x, :y) * visual(Scatter; size=32)
    lyr = spec isa AlgebraOfVega.Layer ? spec : only(spec.layers)
    fixed = AlgebraOfVega._fix_visual_attrs(lyr)
    attrs = Dict(pairs(AlgebraOfVega.extract_visual(fixed).attributes))
    @test attrs[:markersize] ≈ 8.0
    @test !haskey(attrs, :size)
end

"""
Makie `linestyle` symbols lower to Vega-Lite `strokeDash` arrays (snag
`data-rows-mappin-28e436a3`): a bare symbol serialized to a string ("dash")
that VL's `mark.strokeDash` (a `number[]`) ignores, so the line rendered solid
on `vdraw` while `sdraw` (Makie native) drew it dashed. Symbols now map to
dash/gap arrays whose proportions mirror Makie's `line_diff_pattern`; `:solid`
omits the property, and numeric arrays (the old call-site workaround) plus the
static path are untouched.
"""
@testitem "linestyle symbols lower to Vega strokeDash arrays" setup=[AoVTestImports] tags=[:translation, :regression] begin
    df = (; x=[1.0, 2.0, 3.0], y=[4.0, 5.0, 6.0])
    strokedash(ls) = begin
        m = to_vegalite(data(df) * mapping(:x, :y) * visual(Lines; linestyle=ls))["mark"]
        m isa AbstractDict ? get(m, "strokeDash", nothing) : nothing
    end

    # Makie linestyle symbols → VL dash arrays.
    @test strokedash(:dash) == [6, 6]
    @test strokedash(:dot) == [2, 4]
    @test strokedash(:dashdot) == [6, 6, 2, 6]
    @test strokedash(:dashdotdot) == [6, 6, 2, 4, 2, 6]

    # :solid ⇒ no strokeDash property (solid is VL's default).
    @test strokedash(:solid) === nothing

    # A numeric array is already a VL dash spec: the old workaround still passes through.
    @test strokedash([6, 4]) == [6, 4]

    # Unit-level converter.
    @test AlgebraOfVega._linestyle_to_strokedash(:dash) == [6, 6]
    @test AlgebraOfVega._linestyle_to_strokedash(:solid) === nothing
    @test AlgebraOfVega._linestyle_to_strokedash([6, 4]) == [6, 4]

    # Static (sdraw) path renders the symbol natively via Makie: _fix_visual_attrs
    # has no :strokeDash key to convert, so it leaves `linestyle=:dash` untouched
    # and vdraw/sdraw agree.
    spec = data(df) * mapping(:x, :y) * visual(Lines; linestyle=:dash)
    lyr = spec isa AlgebraOfVega.Layer ? spec : only(spec.layers)
    attrs = Dict(pairs(AlgebraOfVega.extract_visual(AlgebraOfVega._fix_visual_attrs(lyr)).attributes))
    @test attrs[:linestyle] === :dash
end

"""
Fixed Makie `marker` symbols lower to the Vega-Lite `shape` mark property (snag
`fixed-scatter-ma-9d262dde`): the AoG kwarg name passed through as
`mark.marker`, which VL ignores, so every fixed-marker layer rendered as a
circle on `vdraw` while `sdraw` (Makie native) drew the symbol — a silent
vdraw/sdraw divergence. Makie names with a Vega counterpart are renamed;
anything else passes through as its string form; the data-driven
`mapping(...; marker=:field)` shape encoding is untouched.
"""
@testitem "fixed marker lowers to Vega shape" setup=[AoVTestImports] tags=[:translation, :regression] begin
    df = (; x=[1.0, 2.0, 3.0], y=[4.0, 5.0, 6.0])
    shape(m) = begin
        mk = to_vegalite(data(df) * mapping(:x, :y) * visual(Scatter; marker=m))["mark"]
        mk isa AbstractDict ? get(mk, "shape", nothing) : nothing
    end

    # Exact-name symbols.
    @test shape(:circle) == "circle"
    @test shape(:diamond) == "diamond"
    @test shape(:cross) == "cross"

    # Renamed Makie symbols → Vega shape names.
    @test shape(:rect) == "square"
    @test shape(:utriangle) == "triangle-up"
    @test shape(:dtriangle) == "triangle-down"
    @test shape(:ltriangle) == "triangle-left"
    @test shape(:rtriangle) == "triangle-right"
    @test shape(:+) == "cross"

    # The reporter's exact spec: no `marker` key survives, `shape` carries it.
    vl = to_vegalite(data((; x=[1.0, 2.0], y=[1.0, 2.0])) * mapping(:x, :y) *
                     visual(Scatter; marker=:cross, color=:black, markersize=10);
                     interactive=false)
    @test vl["mark"]["shape"] == "cross"
    @test !haskey(vl["mark"], "marker")
    @test vl["mark"]["size"] ≈ 50.0

    # Symbols with no Vega counterpart pass through as strings — still keyed
    # `shape`, never `marker` (Vega ignores them, rendering a circle as before).
    @test shape(:star5) == "star5"
    @test shape(:xcross) == "xcross"

    # Unit-level converter.
    @test AlgebraOfVega._marker_to_shape(:utriangle) == "triangle-up"
    @test AlgebraOfVega._marker_to_shape(:diamond) == "diamond"
    @test AlgebraOfVega._marker_to_shape(:star5) == "star5"

    # Data-driven marker mapping is untouched (a `shape` encoding, not a mark prop).
    dfm = (; x=[1.0, 2.0], y=[3.0, 4.0], g=["a", "b"])
    vl_map = to_vegalite(data(dfm) * mapping(:x, :y; marker=:g) * visual(Scatter))
    @test vl_map["encoding"]["shape"]["field"] == "g"
    @test !haskey(vl_map["mark"], "shape")

    # Static (sdraw) path renders the symbol natively via Makie: _fix_visual_attrs
    # leaves `marker=:cross` untouched and vdraw/sdraw agree.
    spec = data(df) * mapping(:x, :y) * visual(Scatter; marker=:cross)
    lyr = spec isa AlgebraOfVega.Layer ? spec : only(spec.layers)
    attrs = Dict(pairs(AlgebraOfVega.extract_visual(AlgebraOfVega._fix_visual_attrs(lyr)).attributes))
    @test attrs[:marker] === :cross
end

"""
Fixed Makie Scatter outline attributes must use Vega-Lite mark-property names.
The VL-spelled workaround produces the same interactive mark, while Makie
spellings remain intact for the static path. Data-driven stroke remains an
encoding rather than a fixed mark property.
"""
@testitem "fixed Scatter outline lowers to Vega stroke" setup=[AoVTestImports] tags=[:translation, :regression] begin
    df = (; x=[1.0, 2.0], y=[2.0, 3.0], group=["a", "b"])
    spec = data(df) * mapping(:x, :y) *
           visual(Scatter; filled=true, strokecolor="black", strokewidth=1)
    mark = to_vegalite(spec; interactive=false)["mark"]
    @test mark["type"] == "point"
    @test mark["stroke"] == "black"
    @test mark["strokeWidth"] == 1
    @test !haskey(mark, "strokecolor")
    @test !haskey(mark, "strokewidth")

    vl_spelled = data(df) * mapping(:x, :y) *
                 visual(Scatter; filled=true, stroke="black", strokeWidth=1)
    @test mark == to_vegalite(vl_spelled; interactive=false)["mark"]
    symbol_color = data(df) * mapping(:x, :y) *
                   visual(Scatter; strokecolor=:black)
    @test to_vegalite(symbol_color)["mark"]["stroke"] == "black"

    mapped = data(df) * mapping(:x, :y; strokecolor=:group) * visual(Scatter)
    mapped_vl = to_vegalite(mapped)
    @test mapped_vl["encoding"]["stroke"]["field"] == "group"
    @test !haskey(mapped_vl["mark"], "stroke")

    layer = spec isa AlgebraOfVega.Layer ? spec : only(spec.layers)
    static_attrs = Dict(pairs(AlgebraOfVega.extract_visual(
        AlgebraOfVega._fix_visual_attrs(layer)).attributes))
    @test static_attrs[:strokecolor] == "black"
    @test static_attrs[:strokewidth] == 1
end

"""
Fixed Makie `Text` attributes must reach Vega-Lite under the names its text
mark reads (snag `aov-text-fontsiz-2339eeb1`): `fontsize` was emitted as
`fontsize`, which Vega-Lite drops, so every label drew at its 11 px default.
An attribute with no Vega-Lite mark counterpart is reported instead of being
emitted where Vega-Lite drops it without a word.
"""
@testitem "fixed Text attributes lower to Vega text-mark properties" setup=[AoVTestImports] tags=[:translation, :regression] begin
    Text = AlgebraOfVega.Makie.Text
    df = (; x=[1.0, 2.0], y=[2.0, 3.0], label=["a", "b"])
    labels(vis) = data(df) * mapping(:x, :y; text=:label) * vis
    mark(vis) = to_vegalite(labels(vis); interactive=false)["mark"]

    # The reporter's label layer, with no warning.
    @test (@test_logs mark(visual(Text; fontsize=18, color="#3a3a3a"))) ==
          Dict{String,Any}("type" => "text", "fontSize" => 18, "color" => "#3a3a3a")

    # Every Makie text attribute with a Vega-Lite counterpart.
    m = @test_logs mark(visual(Text; align=(:left, :center), rotation=π/2, offset=(4, 3),
                                font=:bold_italic, alpha=0.5))
    @test m["align"] == "left" && m["baseline"] == "middle"
    @test m["angle"] == -90  # Makie turns counter-clockwise by radians, Vega clockwise by degrees
    @test m["dx"] == 4 && m["dy"] == -3  # Makie's pixel offset points up, Vega's `dy` down
    @test m["fontWeight"] == "bold" && m["fontStyle"] == "italic"
    @test m["opacity"] == 0.5
    @test isempty(intersect(keys(m), ("fontsize", "rotation", "offset", "alpha")))
    @test mark(visual(Text; align=(:right, :baseline))) ==
          Dict{String,Any}("type" => "text", "align" => "right", "baseline" => "alphabetic")
    @test mark(visual(Text; align=(:center, :top)))["baseline"] == "top"
    @test mark(visual(Text; font="Arial"))["font"] == "Arial"
    @test mark(visual(Text; font=:bold)) == Dict{String,Any}("type" => "text", "fontWeight" => "bold")
    @test mark(visual(Text; font=:regular)) == "text"

    # The Vega-Lite spellings pass as written and draw the same mark.
    @test mark(visual(Text; fontSize=18, align="left", baseline="middle", angle=-90, dx=4, dy=-3)) ==
          mark(visual(Text; fontsize=18, align=(:left, :center), rotation=π/2, offset=(4, 3)))

    # No Vega-Lite counterpart: reported, and not emitted where Vega-Lite drops it.
    m = @test_logs (:warn, r"`visual\(Text\)` sets `glowcolor`, `word_wrap_width` with no Vega-Lite mark counterpart") mark(
        visual(Text; fontsize=9, glowcolor=:white, word_wrap_width=40))
    @test m == Dict{String,Any}("type" => "text", "fontSize" => 9)
    # A Makie value Vega-Lite cannot express is reported the same way.
    @test (@test_logs (:warn, r"`fontsize`, `align`") mark(visual(Text; fontsize=(9, 12), align=(0.3, :top)))) == "text"
    @test !haskey((@test_logs (:warn, r"`visual\(Scatter\)` sets `rasterize`") to_vegalite(
        data(df) * mapping(:x, :y) * visual(Scatter; rasterize=true); interactive=false)["mark"]), "rasterize")
    # `alpha` lowers to `opacity` on every mark.
    @test to_vegalite(data(df) * mapping(:x, :y) * visual(Scatter; alpha=0.3))["mark"]["opacity"] == 0.3

    # The static path keeps the Makie spellings, which Makie draws natively.
    layer = labels(visual(Text; fontsize=18, align=(:left, :center)))
    static_attrs = Dict(pairs(AlgebraOfVega.extract_visual(
        AlgebraOfVega._fix_visual_attrs(layer isa AlgebraOfVega.Layer ? layer : only(layer.layers))).attributes))
    @test static_attrs[:fontsize] == 18 && static_attrs[:align] == (:left, :center)
end

"""
A layer's `visual(...)` terms combine as AoG applies them (`Visual(::ProcessedLayer)`
in chain order): the specific plot type is kept and a later term's attributes win,
so a library can add `visual(; clip=true)` to an app's `visual(Scatter)` layer.
Before, only the outermost term was read, and `visual(Scatter) * visual(; color="red")`
failed with "Unsupported plot type for Vega-Lite: Makie.Plot{Makie.plot}"
(snag `lower-a-layer-wi-08f4cedd`).
"""
@testitem "composed visual terms combine as in AoG" setup=[AoVTestImports] tags=[:translation, :static, :regression] begin
    import Makie
    df = (; x=[1.0, 2.0], y=[2.0, 3.0])
    pts = data(df) * mapping(:x, :y)
    mark(vis) = to_vegalite(pts * vis; interactive=false)["mark"]
    lay(spec) = spec isa AlgebraOfVega.Layer ? spec : only(spec.layers)

    # The reporter's shapes: an attribute added to a Scatter layer.
    @test mark(visual(Scatter) * visual(; color="red")) == mark(visual(Scatter; color="red"))
    @test mark(visual(Scatter) * visual(; clip=true)) ==
          Dict{String,Any}("type" => "point", "filled" => true, "clip" => true)
    # Term order does not lose the plot type; a later attribute wins.
    @test mark(visual(; color="red") * visual(Scatter)) == mark(visual(Scatter; color="red"))
    @test mark(visual(Scatter; color="red", markersize=8) * visual(; color="blue")) ==
          mark(visual(Scatter; color="blue", markersize=8))
    # A later specific plot type replaces an earlier one, as Makie.plottype does.
    @test mark(visual(Scatter) * visual(Lines; color="red")) == mark(visual(Lines; color="red"))
    # Multiplying a sum reaches every summand, keeping each one's plot type.
    vl = to_vegalite((pts * visual(Scatter) + pts * visual(Lines)) * visual(; color="red"); interactive=false)
    @test [l["mark"] for l in vl["layer"]] == [mark(visual(Scatter; color="red")), mark(visual(Lines; color="red"))]

    # The combination is AoG's own: the plot type and attributes of AoG's
    # processed layer for the same chain (the layer converted to AoG's values by
    # the Makie extension).
    ext = Base.get_extension(AlgebraOfVega, :AlgebraOfVegaMakieExt)
    for spec in (pts * visual(Scatter) * visual(; color="red"),
                 pts * visual(; color="red") * visual(Scatter),
                 pts * visual(; markersize=8) * visual(Scatter; color="red") * visual(; color="blue"),
                 pts * visual(Scatter; markersize=8) * visual(Lines; linewidth=2))
        layer = lay(spec)
        vis, processed = AlgebraOfVega.extract_visual(layer), AlgebraOfGraphics.ProcessedLayer(ext._to_aog(layer))
        @test ext._makie_plottype(vis.plottype) == processed.plottype
        @test Dict(pairs(vis.attributes)) == Dict(pairs(processed.attributes))
    end
    single = visual(Scatter; color="red")
    @test AlgebraOfVega.extract_visual(lay(pts * single)) === single.transformation

    # Static path: each term is rewritten in place, so a VL spelling in an inner
    # term is renamed too (it used to reach Makie as `size`), and whether `size`
    # is a Scatter area comes from the combined plot type.
    static(spec) = AlgebraOfVega.extract_visual(AlgebraOfVega._fix_visual_attrs(lay(spec)))
    s = static(pts * visual(; size=50) * visual(Scatter; color=:ink))
    @test s.plottype == Scatter
    @test Dict(pairs(s.attributes)) ==
          Dict(:markersize => AlgebraOfVega._vl_size_to_markersize(50), :color => AlgebraOfVega._static_color(:ink))
    unchanged = lay(pts * visual(Scatter) * visual(; color="red"))
    @test AlgebraOfVega._fix_visual_attrs(unchanged) === unchanged
    fig = Makie.Figure()
    @test length(sdraw!(fig[1, 1], pts * visual(; size=50) * visual(Scatter) * visual(; color="red"))) == 1
end

@testitem "Band lowers to an unstacked absolute range" setup=[AoVTestImports] tags=[:translation, :regression] begin
    rows = (; x=[1.0, 2.0, 3.0, 1.0, 2.0, 3.0],
              lo=[0.1, 0.2, 0.3, 0.5, 0.6, 0.7],
              hi=[0.4, 0.5, 0.6, 0.8, 0.9, 1.0],
              category=["a", "a", "a", "b", "b", "b"])
    band = data(rows) * mapping(:x, :lo, :hi; color=:category) * visual(Band)
    vl = to_vegalite(band)

    @test vl["mark"] == "area"
    @test vl["encoding"]["y"]["field"] == "lo"
    @test vl["encoding"]["y2"]["field"] == "hi"
    @test isnothing(vl["encoding"]["y"]["stack"])
    @test isnothing(vl["encoding"]["y2"]["stack"])

    # Makie `Band` has absolute endpoints even without a colour grouping. Keep the
    # explicit `stack: null` there too so the translation does not change meaning
    # if a consumer adds a colour/detail grouping through a later layer operation.
    plain = to_vegalite(data(rows) * mapping(:x, :lo, :hi) * visual(Band))
    @test isnothing(plain["encoding"]["y"]["stack"])
    @test isnothing(plain["encoding"]["y2"]["stack"])
end

"""
`config(independent_scales=...)` lowers to a Vega-Lite `resolve.scale` block on a
faceted spec — `true` frees both axes, a `Symbol` or tuple frees the named ones.
Like `facet=(; linkxaxes, linkyaxes)`, which it is the deprecated spelling of, it
does nothing without a facet (snag an-unfaceted-col-b5f78313).
"""
@testitem "independent_scales config" setup=[AoVTestImports] tags=[:translation, :config] begin
    df = (; x=[1, 2], y=[3, 4], g=["a", "b"])

    # independent_scales=true → resolve both axes
    spec = data(df) * mapping(:x, :y, col=:g) * visual(Scatter) *
        config(independent_scales=true)
    vl = to_vegalite(spec)
    @test haskey(vl, "resolve")
    @test vl["resolve"]["scale"]["x"] == "independent"
    @test vl["resolve"]["scale"]["y"] == "independent"
    @test !haskey(to_vegalite(data(df) * mapping(:x, :y) * visual(Scatter) *
        config(independent_scales=true)), "resolve")

    # independent_scales=:x → only x
    spec2 = data(df) * mapping(:x, :y, col=:g) * visual(Scatter) *
        config(independent_scales=:x)
    vl2 = to_vegalite(spec2)
    @test vl2["resolve"]["scale"]["x"] == "independent"
    @test !haskey(vl2["resolve"]["scale"], "y")

    # independent_scales=(:x, :y) → explicit tuple
    spec3 = data(df) * mapping(:x, :y, col=:g) * visual(Scatter) *
        config(independent_scales=(:x, :y))
    vl3 = to_vegalite(spec3)
    @test vl3["resolve"]["scale"]["x"] == "independent"
    @test vl3["resolve"]["scale"]["y"] == "independent"
end

"""
A second `* config(...)` on an existing `VegaSpec` MERGES into the config already
there instead of replacing it. Replacing silently dropped every earlier prop — an
app helper appending `config(width=…, height=…)` after a caller's
`config(facet=…, title=…)` emitted no `resolve` and no `title`, with no warning
(and no `independent_scales` deprecation, since the props never reached
`to_vegalite`). Later-wins on conflict, matching `+`.
"""
@testitem "config accumulates under repeated `*`" setup=[AoVTestImports] tags=[:translation, :config] begin
    df = (; x=[1.0, 2.0], y=[3.0, 4.0], g=["a", "b"])
    base = data(df) * mapping(:x, :y, col=:g) * visual(Scatter)

    # Earlier props survive a later `* config(...)`.
    vl = to_vegalite(base * config(title="T", facet=(; linkyaxes=:none)) *
                     config(width=620, height=150))
    @test vl["resolve"]["scale"]["y"] == "independent"
    @test vl["title"] == "T"
    # width/height land inner on facet-operator specs, top-level otherwise.
    sized = get(vl, "spec", vl)
    @test sized["width"] == 620
    @test sized["height"] == 150

    # The deprecated spelling still reaches to_vegalite (and still warns).
    vl2 = (@test_logs (:warn, r"deprecated") match_mode=:any to_vegalite(
        base * config(independent_scales=true) * config(width=620)))
    @test vl2["resolve"]["scale"]["x"] == "independent"
    @test vl2["resolve"]["scale"]["y"] == "independent"

    # Later wins on conflict.
    vl3 = to_vegalite(base * config(title="first") * config(title="second"))
    @test vl3["title"] == "second"

    # Config on the left: the spec's own config comes later, so it wins.
    vl4 = to_vegalite(config(title="outer") * (base * config(title="inner")))
    @test vl4["title"] == "inner"
end

"""
The AoG-mirror `scales(...)` / `facet=(; linkxaxes/linkyaxes)` / `axis=(; limits, clamp)`
config sugar lowers to Vega-Lite encoding scale (`type`/`base`/`domain`/`clamp`)
and `resolve.scale`. Explicit user `encoding` always wins on conflict, and the
legacy `independent_scales=true` path still works (with a deprecation warning).
"""
@testitem "scales / facet config (AoG mirror)" setup=[AoVTestImports] tags=[:translation, :config] begin
    df = (; x=[1.0, 2.0], y=[3.0, 4.0], g=["a", "b"])

    # scales(Y=(; scale=log10)) → VL encoding y.scale.type == "log"
    spec = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(scales=scales(Y=(; scale=log10)))
    vl = to_vegalite(spec)
    @test vl["encoding"]["y"]["scale"]["type"] == "log"
    @test !haskey(vl["encoding"]["y"]["scale"], "base")

    # scales(X=(; scale=log2)) → base=2
    spec2 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(scales=scales(X=(; scale=log2)))
    vl2 = to_vegalite(spec2)
    @test vl2["encoding"]["x"]["scale"]["type"] == "log"
    @test vl2["encoding"]["x"]["scale"]["base"] == 2

    # scales + independent X+Y on both axes via facet= NamedTuple
    spec3 = data(df) * mapping(:x, :y, col=:g) * visual(Scatter) *
        config(scales=scales(Y=(; scale=log10)),
               facet=(; linkxaxes=:none, linkyaxes=:none))
    vl3 = to_vegalite(spec3)
    @test vl3["resolve"]["scale"]["x"] == "independent"
    @test vl3["resolve"]["scale"]["y"] == "independent"

    # facet=(; linkxaxes=:none) only → only x is independent
    spec4 = data(df) * mapping(:x, :y, col=:g) * visual(Scatter) *
        config(facet=(; linkxaxes=:none))
    vl4 = to_vegalite(spec4)
    @test vl4["resolve"]["scale"]["x"] == "independent"
    @test !haskey(vl4["resolve"]["scale"], "y")

    # Explicit user `encoding` overrides `scales` sugar on conflict
    spec5 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(scales=scales(Y=(; scale=log10)),
               encoding=Dict(:y => Dict("scale" => Dict("type" => "sqrt"))))
    vl5 = to_vegalite(spec5)
    @test vl5["encoding"]["y"]["scale"]["type"] == "sqrt"

    # Backwards compat: independent_scales=true still works (emits deprecation)
    spec6 = data(df) * mapping(:x, :y, col=:g) * visual(Scatter) *
        config(independent_scales=true)
    vl6 = (@test_logs (:warn, r"deprecated") match_mode=:any to_vegalite(spec6))
    @test vl6["resolve"]["scale"]["x"] == "independent"
    @test vl6["resolve"]["scale"]["y"] == "independent"

    # Without a facet there are no panels to unlink: as in AoG the setting does
    # nothing. A `resolve` beside `layer` would give the median line and each
    # band its own y scale and axis (snag an-unfaceted-col-b5f78313). The runtime
    # gets it as `_aovFacetResolve`, for a remap that facets the plot.
    bands = (; x=[1.0, 2.0, 1.0, 2.0], y=[1.0, 2.0, 10.0, 20.0], lo=[0.5, 1.0, 5.0, 10.0],
             hi=[2.0, 3.0, 20.0, 30.0], g=["a", "a", "b", "b"], r=["p", "q", "p", "q"])
    ribbon = data(bands) * mapping(:x, :y; color=:g) * lineribbon(bands=[:lo => :hi])
    flat = to_vegalite(ribbon * config(facet=(; linkyaxes=:none)))
    @test !haskey(flat, "resolve")
    @test flat["_aovFacetResolve"] == Dict("scale" => Dict("y" => "independent"))
    @test flat["layer"] == to_vegalite(ribbon)["layer"]
    # The ribbon's interval view, which the runtime can switch to, too.
    alt = flat["_aov"]["ribbonView"]["alt"]
    @test !haskey(alt, "resolve")
    @test alt["_aovFacetResolve"] == flat["_aovFacetResolve"]
    rowed = data(bands) * mapping(:x, :y; color=:g, row=:r) * lineribbon(bands=[:lo => :hi])
    rvl = to_vegalite(rowed * config(facet=(; linkyaxes=:none)))
    @test rvl["resolve"]["scale"] == Dict("y" => "independent")
    @test !haskey(rvl, "_aovFacetResolve")
    # The deprecated spelling is the same setting (the static path passes it to
    # AoG as `facet=`).
    flat6 = (@test_logs match_mode=:any to_vegalite(data(df) * mapping(:x, :y) *
        (visual(Scatter) + visual(Lines)) * config(independent_scales=true)))
    @test !haskey(flat6, "resolve")
    @test flat6["_aovFacetResolve"]["scale"] == Dict("x" => "independent", "y" => "independent")

    # axis=(; limits=((xlo, xhi), nothing)) → encoding.x.scale.domain
    spec7 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(axis=(; limits=((0.0, 10.0), nothing)))
    vl7 = to_vegalite(spec7)
    @test vl7["encoding"]["x"]["scale"]["domain"] == [0.0, 10.0]
    @test !haskey(vl7["encoding"]["y"], "scale") ||
        !haskey(vl7["encoding"]["y"]["scale"], "domain")

    # axis=(; limits=(nothing, (ylo, yhi)), clamp=true) → y domain + clamp only on y
    spec8 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(axis=(; limits=(nothing, (1.0, 5.0)), clamp=true))
    vl8 = to_vegalite(spec8)
    @test vl8["encoding"]["y"]["scale"]["domain"] == [1.0, 5.0]
    @test vl8["encoding"]["y"]["scale"]["clamp"] == true
    @test !haskey(get(vl8["encoding"]["x"], "scale", Dict()), "domain")

    # axis=(; limits=((x...), (y...))) both axes
    spec9 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(axis=(; limits=((0.0, 10.0), (1.0, 5.0))))
    vl9 = to_vegalite(spec9)
    @test vl9["encoding"]["x"]["scale"]["domain"] == [0.0, 10.0]
    @test vl9["encoding"]["y"]["scale"]["domain"] == [1.0, 5.0]

    # axis + scales compose: log y-scale with limits on x
    spec10 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(scales=scales(Y=(; scale=log10)),
               axis=(; limits=((0.0, 10.0), nothing)))
    vl10 = to_vegalite(spec10)
    @test vl10["encoding"]["y"]["scale"]["type"] == "log"
    @test vl10["encoding"]["x"]["scale"]["domain"] == [0.0, 10.0]

    # Explicit user `encoding` overrides `axis` sugar on conflict
    spec11 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(axis=(; limits=((0.0, 10.0), nothing)),
               encoding=Dict(:x => Dict("scale" => Dict("domain" => [-1.0, 1.0]))))
    vl11 = to_vegalite(spec11)
    @test vl11["encoding"]["x"]["scale"]["domain"] == [-1.0, 1.0]

    # scales(X=(; scale=symlog)) → VL encoding x.scale.type == "symlog".
    # symlog is linear near 0, log beyond — it renders genuine x=0 observations
    # that a plain `log` axis cannot (log(0) = -Inf collapses the whole axis).
    spec12 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(scales=scales(X=(; scale=symlog)))
    vl12 = to_vegalite(spec12)
    @test vl12["encoding"]["x"]["scale"]["type"] == "symlog"
    @test !haskey(vl12["encoding"]["x"]["scale"], "base")

    # scales(X=(; scale=symlog, constant=2)) → symlog + linear-region constant
    spec13 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(scales=scales(X=(; scale=symlog, constant=2)))
    vl13 = to_vegalite(spec13)
    @test vl13["encoding"]["x"]["scale"]["type"] == "symlog"
    @test vl13["encoding"]["x"]["scale"]["constant"] == 2

    # symlog keeps genuine zeros (linear region around 0) and is portable to the
    # sdraw/Makie path — it is Makie.pseudolog10, a native reversible axis scale.
    @test symlog(0.0) == 0.0
    @test symlog(100.0) > symlog(1.0) > 0.0
end

"""
Raw `config(encoding=…)` channel overrides deep-merge into the auto-generated
encodings: a sub-Dict like `y.scale` ADDS to the scale that `scales()` sugar set
(`zero=false` on top of `type=log`) instead of replacing it wholesale — which
silently demoted log axes back to linear. Same-key conflicts still resolve to
the later config value, and facet row/column channel overrides merge the same
way without losing the facet `field`.
Regression for snag `raw-encoding-con-2ef91c95`.
"""
@testitem "raw encoding config deep-merges into generated channels" setup=[AoVTestImports] tags=[:translation, :config, :regression] begin
    df = (; x=[1.0, 2.0], y=[3.0, 4.0], g=["a", "b"])

    rowof(vl) = begin
        enc = get(vl, "encoding", nothing)
        enc isa Dict && haskey(enc, "row") && return enc["row"]
        facet = get(vl, "facet", nothing)
        facet isa Dict && haskey(facet, "row") && return facet["row"]
        error("no row channel found in spec")
    end

    # scales() log + raw encoding zero=false → BOTH survive in y.scale
    spec = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(scales=scales(Y=(; scale=log10)),
               encoding=Dict(:y => Dict("scale" => Dict("zero" => false))))
    vl = to_vegalite(spec)
    @test vl["encoding"]["y"]["scale"]["type"] == "log"
    @test vl["encoding"]["y"]["scale"]["zero"] == false

    # Later config still wins on a same-key conflict (explicit type override)
    spec2 = data(df) * mapping(:x, :y) * visual(Scatter) *
        config(scales=scales(Y=(; scale=log10)),
               encoding=Dict(:y => Dict("scale" => Dict("type" => "sqrt"))))
    vl2 = to_vegalite(spec2)
    @test vl2["encoding"]["y"]["scale"]["type"] == "sqrt"

    # Facet row override merges into the facet channel without losing the field
    spec3 = data(df) * mapping(:x, :y, row=:g) * visual(Scatter) *
        config(encoding=Dict("row" => Dict("sort" => ["b", "a"])))
    vl3 = to_vegalite(spec3)
    row = rowof(vl3)
    @test row["field"] == "g"
    @test row["sort"] == ["b", "a"]
end

"""
Categorical `Color` scale override — `scales(Color=(palette=…, categories=…))` pins
the group order (domain) and palette (range) on a layered analysis. It is applied
ONLY to colour encodings that carry a `field`, so a `pointinterval()` median dot
(fixed white fill, NO colour field) is left untouched instead of being broadcast a
bare, VL-dropped colour encoding. Both the second-positional form
`to_vegalite(spec, scales(…))` (mirroring `AoG.draw(spec, scales(…))`) and the inline
`config(scales=scales(…))` form apply the same override.
Regression for snag `apply-the-aov-us-45aac295`.
"""
@testitem "categorical Color scale override (scoped to field-bearing layers)" setup=[AoVTestImports] tags=[:translation, :config, :tidybayes, :regression] begin
    pops = ["reference", "Female", "Male"]
    draws = (; param = repeat(["a", "b"], inner=300),
               population = repeat(repeat(pops, inner=100), outer=2),
               value = Float64.(1:600) ./ 100)
    spec = data(draws) * mapping(:value => "Effect", y=:param; color=:population) *
        pointinterval()
    palette = ["#bbbbbb", "#e41a1c", "#377eb8"]
    sc = scales(Color=(palette=palette, categories=pops))

    # --- Second-positional form: to_vegalite(spec, scales(Color=...)) ---
    vl = to_vegalite(spec, sc)
    layers = vl["layer"]
    # The last layer is the median-point layer: fixed white fill, NO colour field.
    median = layers[end]
    rule_layers = layers[1:end-1]
    @test !isempty(rule_layers)

    for lyr in rule_layers
        col = lyr["encoding"]["color"]
        @test col["field"] == "population"          # data-bearing colour encoding
        @test col["scale"]["domain"] == pops        # group ORDER pinned
        @test col["scale"]["range"] == palette      # palette pinned
    end
    # The field-less median layer must NOT gain a colour encoding (no dropped colour).
    @test !haskey(median["encoding"], "color")

    # --- Inline config form is identical ---
    vl_cfg = to_vegalite(spec * config(scales=sc))
    @test vl_cfg["layer"][1]["encoding"]["color"]["scale"] ==
          vl["layer"][1]["encoding"]["color"]["scale"]
    @test !haskey(vl_cfg["layer"][end]["encoding"], "color")

    # --- vdraw(spec, scales(...)) does not error ---
    @test vdraw(spec, sc) isa HTMX.Node

    # --- Named-scheme palette → scale.scheme; relabel-pair categories → domain values ---
    sc2 = scales(Color=(palette=:tableau10,
                        categories=["reference"=>"Ref", "Female"=>"F", "Male"=>"M"]))
    vl2 = to_vegalite(spec, sc2)
    c2 = vl2["layer"][1]["encoding"]["color"]["scale"]
    @test c2["scheme"] == "tableau10"
    @test c2["domain"] == pops

    # --- X axis + Color compose in one scales() call ---
    vl3 = to_vegalite(spec, scales(X=(; scale=log10), Color=(palette=palette, categories=pops)))
    @test vl3["layer"][1]["encoding"]["x"]["scale"]["type"] == "log"
    @test vl3["layer"][1]["encoding"]["color"]["scale"]["range"] == palette
    @test !haskey(vl3["layer"][end]["encoding"], "color")

    # --- Continuous colour keys do not describe this nominal colour ---
    # (colormap → scheme and colorrange → domain on a numeric colour: color_scale_clip.jl)
    # refused: AoG rejects colormap/colorrange on a categorical colour scale (decision `0qhmti5`)
    @test_throws ArgumentError to_vegalite(spec, scales(Color=(colormap=:viridis, colorrange=(0.0, 2.0))))
end

"""
Interval analyses (`pointinterval`, `pointinterval(bands=…)`, `gradient_interval`,
`dotinterval`) rebuild their colour/group encodings from field names, so a
`sorter`/`renamer` modifier on the `color=`/`y=` selector was silently discarded —
Vega then ordered the legend lexicographically ("45 mg" before "5 mg"). A plain
`Lines` layer preserves the order (it goes through `_apply_selector_modifier!`).
The fix threads the selector's `Renamer.uniquevalues` into the colour encoding, its
collision-driven group offset, and (for a `y=` sorter) the group axis as a VL `sort` array, and
`_field_label` now follows the `:x => fn => "L"` chain so the relabel survives too.
The field-less white median dot stays uncoloured; its offset still gets the sort.
Regression for snag `aov-color-catego-1130ae28`.
"""
@testitem "interval analyses preserve color/group sorter order" setup=[AoVTestImports] tags=[:translation, :tidybayes, :regression] begin
    # Dose groups whose lexicographic order ("45 mg" < "5 mg") differs from intent.
    order = ["5 mg", "45 mg"]
    preagg = (parameter = fill("theta", 2), dose_group = ["5 mg", "45 mg"], median = [1.0, 2.0],
              q025 = [0.5, 1.5], q975 = [1.5, 2.5])
    draws = (value = [1.0, 1.1, 0.9, 2.0, 2.1, 1.9],
             parameter = fill("theta", 6),
             dose_group = ["5 mg", "5 mg", "5 mg", "45 mg", "45 mg", "45 mg"])

    colorsel = :dose_group => sorter(order) => "Dominant dose"

    # --- Pre-aggregated pointinterval: sort + relabel reach every field-bearing layer ---
    vlp = to_vegalite(data(preagg) * mapping(:median, y=:parameter; color=colorsel) *
                      pointinterval(bands=[:q025 => :q975]))
    rule = vlp["layer"][1]
    @test rule["encoding"]["color"]["sort"] == order        # legend ORDER pinned
    @test rule["encoding"]["color"]["title"] == "Dominant dose"  # relabel survives
    @test rule["encoding"]["yOffset"]["sort"] == order      # offset follows the order
    # The median dot is a fixed-white, field-less colour layer — no colour encoding,
    # but its offset must still align with the colour order.
    median = vlp["layer"][end]
    @test !haskey(median["encoding"], "color")
    @test median["encoding"]["yOffset"]["sort"] == order

    # --- Computed pointinterval (probs) preserves it too ---
    vlc = to_vegalite(data(draws) * mapping(:value, y=:parameter; color=colorsel) *
                      pointinterval())
    @test vlc["layer"][1]["encoding"]["color"]["sort"] == order
    @test vlc["layer"][1]["encoding"]["color"]["title"] == "Dominant dose"

    # --- A `y=` (group) sorter drives the group axis, independently of colour ---
    vlg = to_vegalite(data(preagg) *
                      mapping(:median, y=(:dose_group => sorter(order)); color=colorsel) *
                      pointinterval(bands=[:q025 => :q975]))
    @test vlg["layer"][1]["encoding"]["y"]["sort"] == order

    # --- Matches the plain `Lines` reference behaviour ---
    linetbl = (x = [1.0, 2.0, 1.0, 2.0], y = [1.0, 1.5, 2.0, 2.5],
               dose_group = ["5 mg", "5 mg", "45 mg", "45 mg"])
    vll = to_vegalite(data(linetbl) * mapping(:x, :y; color=colorsel) * visual(Lines))
    @test vll["encoding"]["color"]["sort"] == order
    @test vll["encoding"]["color"]["title"] == "Dominant dose"

    # --- No sorter → no `sort` keys anywhere ---
    vln = to_vegalite(data(preagg) * mapping(:median, y=:dose_group; color=:dose_group) *
                      pointinterval(bands=[:q025 => :q975]))
    for lyr in vln["layer"], (_, e) in lyr["encoding"]
        e isa Dict && @test !haskey(e, "sort")
    end
end

"""
Analyses rebuild facet encodings from field/label names, which dropped a facet
selector's explicit `sorter` order even though the plain-mark path preserved it.
AoG facet-scale `categories` (`Row`, `Col`, or the one-channel `Layout` case) is
also translated now, so both documented APIs pin nominal row/column order.
Regression for snag `facet-row-order-6e4f10d0`.
"""
@testitem "analysis facets preserve sorter and facet scale order" setup=[AoVTestImports] tags=[:translation, :tidybayes, :regression] begin
    order = ["5 mg", "10 mg", "20 mg", "40 mg"]
    tbl = (x = repeat([1.0, 2.0], 4), median = collect(1.0:8.0),
           lo = collect(0.5:7.5), hi = collect(1.5:8.5),
           dose = repeat(order; inner=2))
    spec = data(tbl) * mapping(:x, :median => "Response";
                               row=:dose => sorter(order) => "Dose") *
           lineribbon(bands=[:lo => :hi])
    vl = to_vegalite(spec)
    @test vl["facet"]["row"]["field"] == "dose"
    @test vl["facet"]["row"]["sort"] == order
    @test vl["facet"]["row"]["title"] == "Dose"

    # `scales(...)` is the AoG-mirror override for a mapping that has no sorter.
    plain = data(tbl) * mapping(:x, :median => "Response"; row=:dose) *
            lineribbon(bands=[:lo => :hi])
    vl_row = to_vegalite(plain, scales(Row=(; categories=order)))
    @test vl_row["facet"]["row"]["sort"] == order
    vl_layout = to_vegalite(plain, scales(Layout=(; categories=order)))
    @test vl_layout["facet"]["row"]["sort"] == order
    # A raw facet-channel encoding override reaches the facet operator, not an inert sublayer.
    vl_config = to_vegalite(plain * config(encoding=Dict("row" => Dict("sort" => order))))
    @test vl_config["facet"]["row"]["sort"] == order

    # AoG spells the column scale `Col`; an override replaces a mapping sorter.
    coltbl = (x = tbl.x, median = tbl.median, lo = tbl.lo, hi = tbl.hi, dose = tbl.dose)
    colspec = data(coltbl) * mapping(:x, :median => "Response";
                                     col=:dose => sorter(reverse(order)) => "Dose") *
              lineribbon(bands=[:lo => :hi])
    vl_col = to_vegalite(colspec, scales(Col=(; categories=order)))
    @test vl_col["facet"]["column"]["sort"] == order

    # `Layout` is deliberately refused (with a warning) when it could mean either grid axis.
    bothspec = data((x = tbl.x, median = tbl.median, lo = tbl.lo, hi = tbl.hi,
                     dose = tbl.dose, group = repeat(["A", "B"]; outer=4))) *
              mapping(:x, :median => "Response"; row=:dose, col=:group) *
              lineribbon(bands=[:lo => :hi])
    @test_logs (:warn, r"ambiguous with both row= and col=") begin
        vl_both = to_vegalite(bothspec, scales(Layout=(; categories=order)))
        @test !haskey(vl_both["facet"]["row"], "sort")
        @test !haskey(vl_both["facet"]["column"], "sort")
    end

    # No explicit order leaves the emitted facet channel untouched.
    vl_plain = to_vegalite(plain)
    @test !haskey(vl_plain["facet"]["row"], "sort")
end

"""
Interval colour is not synonymous with dodge intent. A one-to-one colour used as
metadata stays centered even when other facets use other colours; multiple colour
levels at the same categorical position still dodge automatically. The existing
`dodge_y`/`dodge_x` mappings provide an explicit, independently sortable dodge
field and are retained through draw summarization.
Regression for the subject-interval offset reported in brief `1emioaj`.
"""
@testitem "interval color only dodges colliding estimates" setup=[AoVTestImports] tags=[:translation, :tidybayes, :regression] begin
    function channel_encodings(node, channel)
        found = Any[]
        if node isa AbstractDict
            enc = get(node, "encoding", nothing)
            enc isa AbstractDict && haskey(enc, channel) && push!(found, enc[channel])
            for child in values(node)
                append!(found, channel_encodings(child, channel))
            end
        elseif node isa AbstractVector
            for child in node
                append!(found, channel_encodings(child, channel))
            end
        end
        found
    end

    # The same subject has a different metadata colour in each facet, but only
    # one interval occupies each subject/facet position. A global offset scale
    # must not shift either interval away from the row center.
    metadata_draws = (
        value = [0.8, 1.0, 1.1, 1.2, 1.8, 2.0, 2.1, 2.2],
        subject = fill("S1", 8),
        dose = vcat(fill("5 mg", 4), fill("45 mg", 4)),
        panel = vcat(fill("A", 4), fill("B", 4)),
    )
    for vertical in (false, true)
        analyses = vertical ?
            (pointinterval(orientation=:vertical), gradient_interval(orientation=:vertical), dotinterval(orientation=:vertical)) :
            (pointinterval(), gradient_interval(), dotinterval())
        m = vertical ? mapping(:subject, :value; color=:dose, col=:panel) :
                       mapping(:value; y=:subject, color=:dose, col=:panel)
        offset_key = vertical ? "xOffset" : "yOffset"
        for analysis in analyses
            vl = to_vegalite(data(metadata_draws) * m * analysis)
            @test isempty(channel_encodings(vl, offset_key))
            @test !isempty(channel_encodings(vl, "color"))
        end
    end

    metadata_summary = (
        median = [1.0, 2.0], lo = [0.8, 1.8], hi = [1.2, 2.2],
        subject = fill("S1", 2), dose = ["5 mg", "45 mg"], panel = ["A", "B"],
    )
    for vertical in (false, true)
        m = vertical ? mapping(:subject, :median; color=:dose, col=:panel) :
                       mapping(:median; y=:subject, color=:dose, col=:panel)
        vl = to_vegalite(data(metadata_summary) * m *
            pointinterval(bands=[:lo => :hi], orientation=vertical ? :vertical : :horizontal))
        @test isempty(channel_encodings(vl, vertical ? "xOffset" : "yOffset"))
    end

    # Several colour groups at the same categorical position still need the
    # convenient automatic dodge used by shared-effect interval plots.
    regimes = ["Prior", "PK only", "Joint"]
    collision_draws = (
        value = repeat([-0.1, 0.0, 0.1, 0.2], 3) .+ repeat([-0.3, 0.0, 0.3], inner=4),
        margin = fill("Random-effect SD", 12),
        regime = repeat(regimes, inner=4),
    )
    for analysis in (pointinterval(), gradient_interval(), dotinterval())
        vl = to_vegalite(data(collision_draws) *
            mapping(:value; y=:margin, color=:regime) * analysis)
        offsets = channel_encodings(vl, "yOffset")
        @test !isempty(offsets)
        @test all(e -> e["field"] == "regime", offsets)
    end

    # Explicit dodge remains independent of colour and its field survives the
    # Julia-side summary grouping.
    dodge_sel = :regime => sorter(regimes)
    explicit_draws = merge(collision_draws, (source=fill("Estimate", 12),))
    for vertical in (false, true)
        m = vertical ? mapping(:margin, :value; color=:source, dodge_x=dodge_sel) :
                       mapping(:value; y=:margin, color=:source, dodge_y=dodge_sel)
        analysis = pointinterval(orientation=vertical ? :vertical : :horizontal)
        vl = to_vegalite(data(explicit_draws) * m * analysis)
        offsets = channel_encodings(vl, vertical ? "xOffset" : "yOffset")
        @test !isempty(offsets)
        @test all(e -> e["field"] == "regime" && e["sort"] == regimes, offsets)
        @test length(vl["data"]["values"]) == 3
    end
end

"""
The low-level Vega-Lite helpers: `vl_enc` builds an encoding dict (dropping
`nothing` fields), `vl_mark` returns a bare string or a props dict, and
`vl_tooltips` collects the field-bearing channels in channel order (x, y, …,
color, …; unlisted channels alphabetically), never in the encoding `Dict`'s
hash order, which differs between Julia versions.
"""
@testitem "VL helpers" setup=[AoVTestImports] tags=[:translation] begin
    # vl_enc
    enc = AlgebraOfVega.vl_enc(:x; type="quantitative", title="X axis")
    @test enc["field"] == "x"
    @test enc["type"] == "quantitative"
    @test enc["title"] == "X axis"

    # vl_enc filters nothing
    enc2 = AlgebraOfVega.vl_enc(:y; type=nothing)
    @test enc2["field"] == "y"
    @test !haskey(enc2, "type")

    # vl_mark — string when no kwargs
    @test AlgebraOfVega.vl_mark("point") == "point"

    # vl_mark — dict with kwargs
    m = AlgebraOfVega.vl_mark("line"; strokeWidth=2, color="red")
    @test m["type"] == "line"
    @test m["strokeWidth"] == 2
    @test m["color"] == "red"

    # vl_tooltips
    encoding = Dict{String,Any}(
        "x" => Dict{String,Any}("field" => "hp", "type" => "quantitative"),
        "y" => Dict{String,Any}("field" => "mpg", "type" => "quantitative"),
        "color" => Dict{String,Any}("field" => "origin", "type" => "nominal"),
        "opacity" => Dict{String,Any}("value" => 0.5),  # no field → skipped
        "y2" => Dict{String,Any}("field" => "mpg_hi"),
        "zz" => Dict{String,Any}("field" => "unlisted_z"),
        "aa" => Dict{String,Any}("field" => "unlisted_a"),
    )
    tt = AlgebraOfVega.vl_tooltips(encoding)
    @test [d["field"] for d in tt] == ["hp", "mpg", "mpg_hi", "origin", "unlisted_a", "unlisted_z"]
    @test tt[1]["type"] == "quantitative" && !haskey(tt[3], "type")
end

"""
`extract_transformation` pulls a layer's analysis of a requested type (tidybayes
`LineRibbonAnalysis`, AoG `DensityAnalysis`, …) and returns `nothing` for a
mismatched type or a plain visual layer.
"""
@testitem "extract_transformation generic" setup=[AoVTestImports] tags=[:translation] begin
    # TidybayesAnalysis
    layer = data((; x=[1.0], y=[1.0])) * mapping(:x, :y, group=:x) * lineribbon()
    a = AlgebraOfVega.extract_transformation(layer, AlgebraOfVega.TidybayesAnalysis)
    @test a isa AlgebraOfVega.LineRibbonAnalysis

    # DensityAnalysis
    layer2 = data((; x=[1.0])) * mapping(:x) * density()
    a2 = AlgebraOfVega.extract_transformation(layer2, AlgebraOfVega.DensityAnalysis)
    @test !isnothing(a2)

    # Returns nothing for wrong type
    a3 = AlgebraOfVega.extract_transformation(layer, AlgebraOfVega.DensityAnalysis)
    @test isnothing(a3)

    # Plain visual layer → no analysis
    layer3 = data((; x=[1.0])) * mapping(:x) * visual(Scatter)
    a4 = AlgebraOfVega.extract_transformation(layer3, AlgebraOfVega.TidybayesAnalysis)
    @test isnothing(a4)
end

@testitem "plain layers default to filled Scatter" setup=[AoVTestImports] tags=[:translation, :regression] begin
    df = (; x=[1, 2, 3], y=[2, 1, 3], g=["a", "b", "a"])
    pts = data(df) * mapping(:x, :y)
    vl(spec) = to_vegalite(spec; interactive=false)
    scatter = pts * visual(Scatter)
    @test vl(pts)["mark"] == Dict("type" => "point", "filled" => true)
    @test vl(pts) == vl(pts * visual()) == vl(scatter)
    @test vl(pts * visual(; color=:red) * visual(; markersize=8)) ==
          vl(pts * visual(Scatter; color=:red, markersize=8))

    # A layer's fill wins over figure-wide defaults in both spellings.
    theme = config(config=(; point=(; filled=false)))
    @test vl(pts * theme) == vl(scatter * theme)
    @test vl(pts * theme)["mark"]["filled"] === true
    @test vl(pts * visual(; filled=false)) == vl(pts * visual(Scatter; filled=false))
    @test vl(pts * visual(; filled=false))["mark"]["filled"] === false

    lines = pts * visual(Lines)
    @test vl(pts + lines) == vl(scatter + lines)
    panels = data(df) * mapping(:x, :y; color=:g, col=:g)
    @test vl(panels) == vl(panels * visual(Scatter))
    # A density with y groups has a separate path for its point overlays.
    grouped = data(df) * mapping(:x; y=:g)
    @test vl(grouped * density() + grouped) == vl(grouped * (density() + visual(Scatter)))
end

"""
`to_vegalite` dispatches each layer kind to its handler — plain marks, density
(`transform`), histogram (`bin`), lineribbon (`layer`), ECDF (`step-after`) —
and emits `\$schema` only at the top level, never in sublayers.
"""
@testitem "layer_to_vl dispatch" setup=[AoVTestImports] tags=[:translation] begin
    # Plain layer
    df = (; x=[1, 2], y=[3, 4])
    vl = to_vegalite(data(df) * mapping(:x, :y) * visual(Scatter))
    @test vl["mark"] == Dict{String,Any}("type" => "point", "filled" => true)
    @test haskey(vl, "\$schema")

    # Density → dispatched correctly
    vl2 = to_vegalite(data(df) * mapping(:x) * density())
    @test haskey(vl2, "transform")

    # Histogram → dispatched correctly
    vl3 = to_vegalite(data(df) * mapping(:x) * histogram())
    @test vl3["mark"] == "bar"
    @test vl3["encoding"]["x"]["bin"] == true

    # Lineribbon → dispatched correctly
    pred = (; x=[1.0, 1.0, 2.0, 2.0], y=[3.0, 4.0, 5.0, 6.0], d=[1, 2, 1, 2])
    vl4 = to_vegalite(data(pred) * mapping(:x, :y, group=:d) * lineribbon())
    @test haskey(vl4, "layer")

    # ECDF → dispatched correctly
    vl5 = to_vegalite(data(df) * mapping(:x) * visual(ECDFPlot))
    @test vl5["mark"]["interpolate"] == "step-after"

    # Schema only at top level, not in sublayers
    layers = data(df) * mapping(:x, :y) * (visual(Scatter) + visual(Lines))
    vl6 = to_vegalite(layers)
    @test haskey(vl6, "\$schema")
    for sl in vl6["layer"]
        @test !haskey(sl, "\$schema")
    end
end

"""
`ecdf_grid` renders a grid of ECDF panels (one per parameter) as an `HTMX.Node`,
optionally grouped by a color column.
"""
@testitem "ecdf_grid" setup=[AoVTestImports] tags=[:analysis] begin
    tbl = (; alpha=collect(1.0:10.0), beta=collect(11.0:20.0), chain=repeat(1:2, 5))
    grid = ecdf_grid(tbl, [:alpha, :beta]; group=:chain)
    @test grid isa HTMX.Node
    s = string(grid)
    @test occursin("alpha", s)
    @test occursin("beta", s)

    # Without group
    grid2 = ecdf_grid(tbl, [:alpha])
    @test grid2 isa HTMX.Node
end

"""
`ppc_overlay` builds a posterior-predictive-check layer stack (`Layers`) over
observed + predicted data, optionally adding a truth layer and a model-comparison
color channel; it composes with `config`.
"""
@testitem "ppc_overlay" setup=[AoVTestImports] tags=[:tidybayes] begin
    obs = (; x=[1.0, 2.0, 3.0], y=[4.0, 5.0, 6.0])
    pred = (; x=[1.0, 1.0, 2.0, 2.0, 3.0, 3.0], y=[3.5, 4.5, 4.5, 5.5, 5.5, 6.5], draw=[1, 2, 1, 2, 1, 2])

    # Basic overlay returns Layers
    layers = ppc_overlay(obs, pred; x=:x, y=:y, group=:draw)
    @test layers isa AlgebraOfVega.Layers

    # Composable with config. The overlay has no facet, so unlinking facet axes
    # does nothing there (as in AoG); with `col=` it unlinks the panels.
    unlink = config(width=300, height=200, facet=(; linkxaxes=:none, linkyaxes=:none))
    vl = to_vegalite(layers * unlink)
    @test vl["width"] == 300
    @test !haskey(vl, "resolve")
    cols = ppc_overlay(merge(obs, (; p=["a", "b", "a"])), merge(pred, (; p=repeat(["a", "b", "a"], inner=2)));
                       x=:x, y=:y, group=:draw, col=:p)
    @test to_vegalite(cols * unlink)["resolve"]["scale"] == Dict("x" => "independent", "y" => "independent")

    # With truth data
    truth = (; x=[1.0, 2.0, 3.0], y=[4.1, 5.1, 6.1])
    layers2 = ppc_overlay(obs, pred; x=:x, y=:y, group=:draw, truth=truth)
    @test layers2 isa AlgebraOfVega.Layers
    # truth adds a third layer
    @test length(layers2.layers) == length(layers.layers) + 1

    # With color (model comparison)
    pred2 = (; x=pred.x, y=pred.y, draw=pred.draw, model=repeat(["A"], 6))
    layers3 = ppc_overlay(obs, pred2; x=:x, y=:y, group=:draw, color=:model)
    @test layers3 isa AlgebraOfVega.Layers
end

"""
`VL_SCHEMA` is the pinned Vega-Lite v5 schema URL, stamped as `\$schema` on every
top-level spec.
"""
@testitem "VL_SCHEMA constant" setup=[AoVTestImports] tags=[:translation] begin
    @test AlgebraOfVega.VL_SCHEMA == "https://vega.github.io/schema/vega-lite/v6.json"

    # All top-level specs should have schema
    df = (; x=[1], y=[2])
    vl = to_vegalite(data(df) * mapping(:x, :y) * visual(Scatter))
    @test vl["\$schema"] == AlgebraOfVega.VL_SCHEMA
end

"""
`interactive=false` removes only AoV-generated Vega-Lite parameters, including
the nested zoom parameter of a faceted spec. Explicit user parameters remain,
and the second-positional `scales(...)` form accepts the same keyword.
"""
@testitem "noninteractive Vega-Lite lowering" setup=[AoVTestImports] tags=[:translation, :config] begin
    has_params(x) = x isa AbstractDict ?
        (haskey(x, "params") || any(has_params, values(x))) :
        (x isa AbstractVector && any(has_params, x))

    tbl = (; x=1:4, y=[1.0, 2.0, 4.0, 8.0], group=["a", "a", "b", "b"])
    spec = data(tbl) * mapping(:x, :y; color=:group) * visual(Scatter) *
        config(title="Interactive by default")
    @test has_params(to_vegalite(spec))
    @test !has_params(to_vegalite(spec; interactive=false))

    faceted = data(tbl) * mapping(:x, :y; col=:group) * visual(Scatter) *
        config(width=180)
    @test has_params(to_vegalite(faceted))
    @test !has_params(to_vegalite(faceted; interactive=false))

    explicit = data(tbl) * mapping(:x, :y) * visual(Scatter) * config(
        params=[Dict("name" => "chosen", "value" => 1)],
    )
    quiet_explicit = to_vegalite(explicit; interactive=false)
    @test quiet_explicit["params"] == [Dict("name" => "chosen", "value" => 1)]

    selected = data(tbl) * mapping(:x, :y) * visual(Scatter) * config(select=:group)
    quiet_selected = to_vegalite(selected; interactive=false)
    @test any(p -> p["name"] == "select_group", quiet_selected["params"])
    @test haskey(quiet_selected, "transform")

    sc = scales(Y=(; scale=log10))
    @test !has_params(to_vegalite(spec, sc; interactive=false))
    @test to_vegalite(Dict("mark" => "point"); interactive=false) == Dict("mark" => "point")
end

"""
`sdraw!` composes independently configured static AoV panels in one Makie
figure. Per-spec axis settings, including a log-y scale, reach separate axes.
"""
@testitem "sdraw! static panel composition" setup=[AoVTestImports] tags=[:static, :config] begin
    import Makie

    tbl = (; x=1:4, y=[1.0, 2.0, 4.0, 8.0])
    linear = data(tbl) * mapping(:x, :y) * visual(Scatter) *
        config(axis=(; title="Linear y"))
    logged = data(tbl) * mapping(:x, :y) * visual(Scatter) *
        config(axis=(; title="Log y"), scales=scales(Y=(; scale=log10)))

    fig = Makie.Figure(size=(600, 300))
    left = sdraw!(fig[1, 1], linear)
    right = sdraw!(fig[1, 2], logged)

    @test length(left) == 1
    @test length(right) == 1
    @test left[1].axis.title[] == "Linear y"
    @test right[1].axis.title[] == "Log y"
    @test right[1].axis.yscale[] === log10
end

"""
Static `lineribbon` lowering preserves `mapping` display labels: the
precomputed `bands=` x/median labels reach every rebuilt Band + Lines layer,
and colour/facet labels survive alongside the fields.
"""
@testitem "sdraw ribbon label preservation" setup=[AoVTestImports] tags=[:static] begin
    rows = [(; t=i, m=sin(i / 5), lo=sin(i / 5) - 0.5, hi=sin(i / 5) + 0.5,
              g=(i % 2 == 0 ? "a" : "b")) for i in 1:10]
    spec = data(rows) *
        mapping(:t => "Time (ms)", :m => "Response"; color=:g => "Group") *
        lineribbon(bands=[:lo => :hi])
    converted = AlgebraOfVega._convert_drawable(first(AlgebraOfVega._extract_drawable(spec)))
    @test converted isa AlgebraOfVega.Layers
    @test length(converted.layers) == 2  # one band + median line
    band, line = converted.layers
    @test band.positional[1] == (:t => "Time (ms)")
    @test band.positional[2] == (:lo => "Response")
    @test band.positional[3] == (:hi => "Response")
    @test line.positional == Any[:t => "Time (ms)", :m => "Response"]
    @test band.named[:color] == (:g => "Group")
    @test line.named[:color] == (:g => "Group")

    # Unlabeled specs keep bare symbols; a single band still lowers.
    plain = data(rows) * mapping(:t, :m) * lineribbon(bands=[:lo => :hi])
    converted_plain = AlgebraOfVega._convert_drawable(first(AlgebraOfVega._extract_drawable(plain)))
    @test converted_plain.layers[1].positional[1] == :t
    @test isempty(converted_plain.layers[1].named)
end

"""
The dispatch tables: `plottype_to_mark` (`_MARK_MAP`), `plottype_to_mark_props`
(`_MARK_PROPS`), `aog_named_to_vl_channel` (`_CHANNEL_MAP`, with passthrough),
and `selector_to_field`. Unsupported plot types throw.
"""
@testitem "lookup tables" setup=[AoVTestImports] tags=[:translation] begin
    # _MARK_MAP coverage
    @test AlgebraOfVega.plottype_to_mark(Scatter) == "point"
    @test AlgebraOfVega.plottype_to_mark(Lines) == "line"
    @test AlgebraOfVega.plottype_to_mark(BarPlot) == "bar"
    @test AlgebraOfVega.plottype_to_mark(BoxPlot) == "boxplot"
    @test AlgebraOfVega.plottype_to_mark(ECDFPlot) == "line"
    @test_throws ErrorException AlgebraOfVega.plottype_to_mark(Int)  # unsupported

    # _MARK_PROPS
    @test AlgebraOfVega.plottype_to_mark_props(ScatterLines) == Dict{String,Any}("point" => true)
    @test AlgebraOfVega.plottype_to_mark_props(Stairs) == Dict{String,Any}("interpolate" => "step-after")
    @test AlgebraOfVega.plottype_to_mark_props(Scatter) == Dict{String,Any}("filled" => true)

    # _CHANNEL_MAP
    @test AlgebraOfVega.aog_named_to_vl_channel(:color) == "color"
    @test AlgebraOfVega.aog_named_to_vl_channel(:col) == "column"
    @test AlgebraOfVega.aog_named_to_vl_channel(:row) == "row"
    @test AlgebraOfVega.aog_named_to_vl_channel(:group) == "detail"
    @test AlgebraOfVega.aog_named_to_vl_channel(:stack) === nothing
    @test AlgebraOfVega.aog_named_to_vl_channel(:unknown_thing) == "unknown_thing"  # passthrough

    # selector_to_field dispatch
    @test AlgebraOfVega.selector_to_field(:foo)["field"] == "foo"
    @test AlgebraOfVega.selector_to_field(3)["field"] == "column_3"
    p = AlgebraOfVega.selector_to_field(:col => "Label")
    @test p["field"] == "col"
    @test p["title"] == "Label"
end

"""
`ScatterLines` lowers to a line with point markers but never sets Vega-Lite's
`filled` mark property, which would close each colored line into a polygon.
"""
@testitem "ScatterLines stays unfilled" setup=[AoVTestImports] tags=[:translation, :regression] begin
    tbl = (;
        x=[1, 2, 3, 1, 2, 3],
        y=[1.0, 2.0, 1.5, 3.0, 2.5, 4.0],
        subject=["a", "a", "a", "b", "b", "b"],
    )
    vl = to_vegalite(
        data(tbl) * mapping(:x, :y; color=:subject) * visual(ScatterLines),
    )

    @test vl["mark"] == Dict{String,Any}("type" => "line", "point" => true)
    @test !haskey(vl["mark"], "filled")
end

"""
The `ECDFPlot` mark lowers to a stepped line over the `__ecdf__` field its `transform`s
compute; a color channel adds the matching window `groupby`.
"""
@testitem "ECDFPlot" setup=[AoVTestImports] tags=[:translation] begin
    # Basic ECDF
    df = (; x=collect(1.0:10.0))
    spec_obj = data(df) * mapping(:x) * visual(ECDFPlot)
    vl = to_vegalite(spec_obj)
    @test vl["mark"]["type"] == "line"
    @test vl["mark"]["interpolate"] == "step-after"
    @test haskey(vl, "transform")
    @test [only(intersect(keys(t), ("filter", "window", "calculate", "fold"))) for t in vl["transform"]] ==
        ["filter", "window", "window", "calculate", "calculate", "fold", "filter"]
    @test vl["encoding"]["x"]["field"] == "x"
    @test vl["encoding"]["y"]["field"] == "__ecdf__"
    @test vl["encoding"]["y"]["type"] == "quantitative"

    # Grouped ECDF with color
    df2 = (; x=[1.0, 2.0, 3.0, 4.0], c=["a", "a", "b", "b"])
    spec_obj2 = data(df2) * mapping(:x, color=:c) * visual(ECDFPlot)
    vl2 = to_vegalite(spec_obj2)
    @test haskey(vl2["encoding"], "color")
    @test vl2["encoding"]["color"]["field"] == "c"
    # Check that groupby is set on window transforms
    @test vl2["transform"][2]["groupby"] == ["c"]
    @test vl2["transform"][3]["groupby"] == ["c"]
end

"""
The pipeline accepts a bare, non-DataFrame Tables.jl source — a `NamedTuple` of
vectors carrying a lazy `TiledCol` coordinate column and a `FillArrays.Fill`
constant — through both a plain mark and a grouped tidybayes lineribbon.
It also pins the empirical `Tables.columntable` question: `Fill` and `TiledCol`
survive the round-trip without densifying. Stand-in for TreeArrays' `TreeData`.
"""
@testitem "non-DataFrame Tables source (NamedTuple + Fill + tiled lazy column)" setup=[AoVTestImports] tags=[:tables, :tidybayes] begin
    using FillArrays

    # Lazy ND->1D tiled column (mirrors `repeat(vals; inner, outer)` without
    # materializing) — a stand-in for TreeArrays' `TreeData` axis-coordinate
    # columns, which flatten combinatorially and must stay lazy until the JSON
    # `values` boundary.
    struct TiledCol{T} <: AbstractVector{T}
        vals::Vector{T}
        inner::Int
        outer::Int
    end
    Base.size(t::TiledCol) = (length(t.vals) * t.inner * t.outer,)
    function Base.getindex(t::TiledCol, i::Int)
        @boundscheck checkbounds(t, i)
        blocklen = length(t.vals) * t.inner
        p = mod1(i, blocklen)
        j = fld(p - 1, t.inner) + 1
        @inbounds t.vals[j]
    end

    # Bare, non-DataFrame Tables.jl source: a plain `NamedTuple` of vectors,
    # with a constant `FillArrays.Fill` column and a lazy `TiledCol` coordinate
    # column — no DataFrames anywhere in this file. Factored out so TreeArrays'
    # real `TreeData` can later be dropped in as a second case (swap the body
    # for `src = tree_data`) exercising the identical asserts below.
    function _nondf_source(; n_x=5, n_draws=8, cats=["a", "b"])
        n = n_x * n_draws * length(cats)
        xs = TiledCol(collect(1:n_x), n_draws, length(cats))
        draw = repeat(1:n_draws, outer=n_x * length(cats))
        cat = repeat(cats, inner=n_x * n_draws)
        ys = Float64.(collect(xs)) .+ Float64.(mod1.(1:n, 7))
        (; x=xs, y=ys, draw=draw, cat=cat, model=FillArrays.Fill("m1", n)), n
    end

    function _assert_nondf_pipeline(src, n)
        # 1. Plain mark over the bare source.
        vl1 = to_vegalite(data(src) * mapping(:x, :y) * visual(Scatter))
        @test vl1["mark"]["type"] == "point"
        @test haskey(vl1, "encoding")
        @test length(vl1["data"]["values"]) == n

        # 2. Tidybayes lineribbon, grouped: `draw` (8 samples per (x, cat) cell)
        # is the AoG tidybayes sample dimension `compute_ribbon_summary`
        # aggregates over; `cat` is the varying group/color column that must
        # actually partition the data — this exercises `_group_indices` for real
        # (multi-row groups), including grouping BY the lazy `TiledCol` `x`.
        vl2 = to_vegalite(data(src) * mapping(:x, :y, group=:draw, color=:cat) * lineribbon())
        @test haskey(vl2, "layer")
        @test length(vl2["layer"]) >= 2
    end

    src, n = _nondf_source()
    @test src isa NamedTuple
    _assert_nondf_pipeline(src, n)

    ct = Tables.columntable(src)

    # 3. THE EMPIRICAL QUESTION: does Tables.columntable preserve `Fill`
    # (O(1) storage) or densify it into a plain Vector?
    fill_type = typeof(ct.model)
    println("Tables.columntable(src).model :: ", fill_type)
    @test ct.model isa FillArrays.Fill
    @test collect(ct.model) == collect(src.model)

    # 4. Same empirical question for the lazy tiled coordinate column.
    tiled_type = typeof(ct.x)
    println("Tables.columntable(src).x :: ", tiled_type)
    @test ct.x isa TiledCol
    @test collect(ct.x) == collect(src.x)
end

"""
Ungrouped point/gradient/dot interval analyses emit summary data instead of an
empty plot, while explicitly grouped data still yields one row per group.
"""
@testitem "ungrouped interval analyses emit a summary row" setup=[AoVTestImports] tags=[:tidybayes, :regression] begin
    # Regression: with NO group/color/facet/detail field, `_group_indices` used
    # to return an empty Dict, so the interval summaries produced zero rows and
    # the spec serialized as `data.values: []` — a blank plot, no error.
    v = collect(range(-2.0, 2.0; length=64))
    tbl = (; value=v)

    for an in (pointinterval(), gradient_interval())
        vl = to_vegalite(data(tbl) * mapping(:value) * an)
        rows = vl["data"]["values"]
        @test length(rows) == 1
        @test rows[1]["__point__"] ≈ Statistics.quantile(v, 0.5)
        @test rows[1][AlgebraOfVega._vl_prob_field("lo", 0.95)] ≈ Statistics.quantile(v, 0.025)
        @test rows[1][AlgebraOfVega._vl_prob_field("hi", 0.95)] ≈ Statistics.quantile(v, 0.975)
    end

    # dotinterval carries its rows on per-layer data instead of a top-level one.
    dvl = to_vegalite(data(tbl) * mapping(:value) * dotinterval())
    layer_rows = [length(l["data"]["values"]) for l in dvl["layer"] if haskey(l, "data")]
    @test !isempty(layer_rows)
    @test all(>(0), layer_rows)

    # Grouping still works and is unaffected.
    g = (; value=vcat(v, v), grp=vcat(fill("a", 64), fill("b", 64)))
    gvl = to_vegalite(data(g) * mapping(:value; color=:grp) * pointinterval())
    @test length(gvl["data"]["values"]) == 2
end

"""
A pre-aggregated `lineribbon(bands=...)` over an EMPTY table serializes to an
empty ribbon (`data.values: []`) rather than 500-ing — e.g. a single-study
facet page whose study has no rows after dropping NaNs.
"""
@testitem "pre-aggregated lineribbon over an empty table" setup=[AoVTestImports] tags=[:tidybayes, :regression] begin
    # Regression: preaggregate() formerly emitted `Any`-eltype group-key columns, so an
    # empty result made `table_to_rows` infer `Vector{Any}`, which missed
    # `_ribbon_to_vl(::Vector{<:Dict{String}})` — MethodError, a 500 on valid
    # (empty) input.
    agg = AlgebraOfVega.preaggregate((study=String[], x=Float64[], y=Float64[]);
                                     y=:y, group_keys=[:study, :x], probs=[0.025, 0.5, 0.975])
    med = Symbol(AlgebraOfVega._quantile_colname(0.5))
    lo = Symbol(AlgebraOfVega._quantile_colname(0.025))
    hi = Symbol(AlgebraOfVega._quantile_colname(0.975))

    # no colour and colour-grouped both used to throw; both must now serialize.
    vl = to_vegalite(data(agg) * mapping(:x, med => "Response") * lineribbon(bands=[lo => hi]))
    @test isempty(vl["data"]["values"])
    vlc = to_vegalite(data(agg) * mapping(:x, med => "Response", color=:study) * lineribbon(bands=[lo => hi]))
    @test isempty(vlc["data"]["values"])

    # Non-empty is unaffected: one row per (study, x) cell.
    ne = AlgebraOfVega.preaggregate((study=["A", "A", "B", "B"], x=[1.0, 2.0, 1.0, 2.0], y=[0.1, 0.2, 0.3, 0.4]);
                                    y=:y, group_keys=[:study, :x], probs=[0.025, 0.5, 0.975])
    nvl = to_vegalite(data(ne) * mapping(:x, med => "Response", color=:study) * lineribbon(bands=[lo => hi]))
    @test length(nvl["data"]["values"]) == 4
end

"""
Non-finite cells in a pre-aggregated `bands=` table — a statistic undefined in
every draw (`NaN`), an unbounded interval (`±Inf`) — serialize as JSON `null`,
which Vega-Lite renders as a gap, on every path that writes JSON for the browser.
"""
@testitem "pre-aggregated bands with non-finite cells serialize as null" setup=[AoVTestImports] tags=[:tidybayes, :regression] begin
    # Regression: JSON.jl ≥ 1 throws `ArgumentError: NaN not allowed to be
    # written in JSON spec` where JSON.jl 0.21 wrote `null`, so one undefined
    # cell made the whole figure fail to render.
    import JSON
    html(x) = sprint(show, MIME"text/html"(), x)
    t = (; g=["a", "b", "c"], x=[1.0, 2.0, 3.0], m=[1.0, NaN, 2.0], lo=[0.5, NaN, -Inf], hi=[1.5, NaN, Inf])
    nulls(s) = count("null", s)
    for spec in (data(t) * mapping(:m, y=:g) * pointinterval(bands=[:lo => :hi]),
                 data(t) * mapping(:x, :m) * lineribbon(bands=[:lo => :hi]))
        s = to_json(spec)
        @test JSON.parse(s) isa AbstractDict      # strict JSON: no NaN/Infinity tokens
        @test !occursin("NaN", s) && !occursin("Infinity", s)
        @test nulls(s) >= 4                        # m, lo, hi of "b" plus the infinite bounds of "c"
        @test occursin("null", to_json(spec; pretty=true))  # kwargs still pass through
        for out in (html(vdraw(spec; id="nf")), html(update_spec("nf", spec)), to_html(spec; id="nf"))
            @test !occursin("NaN", out) && !occursin("Infinity", out) && occursin("null", out)
        end
    end
    rows = (; x=[1.0, 2.0], y=[NaN, Inf])
    # Rows travel column by column (test/columnar_wire.jl); non-finite cells stay null.
    @test occursin("{\"n\":2,\"columns\":{\"x\":[1.0,2.0],\"y\":[null,null]}}", html(update_data("nf", rows)))
    @test occursin("\"y\":[null,null]", html(append_data("nf", rows)))
    @test occursin("\"y\":null", html(append_data("nf", (; x=[1.0, 2.0, 3.0], y=fill(NaN, 3)))))
end

"""
Interval analyses reject a non-numeric default value channel with a useful
orientation hint; both documented vertical spellings remain valid.
"""
@testitem "interval analyses reject a non-numeric value column" setup=[AoVTestImports] tags=[:tidybayes, :regression] begin
    # Regression: `mapping(category, value)` is the :vertical form. Under the
    # default :horizontal it summarized the CATEGORY column, which used to blow
    # up as `MethodError: isfinite(::String)` from inside Statistics.
    tbl = (; parameter=repeat(["a", "b"], inner=8), value=randn(16))

    err = try
        to_vegalite(data(tbl) * mapping(:parameter, :value; color=:parameter) * pointinterval())
        nothing
    catch e
        e
    end
    @test err isa ErrorException
    @test occursin("parameter", err.msg)
    @test occursin("orientation=:vertical", err.msg)

    # Both documented spellings keep working.
    @test length(to_vegalite(data(tbl) * mapping(:value; y=:parameter) * pointinterval())["data"]["values"]) == 2
    @test length(to_vegalite(data(tbl) * mapping(:parameter, :value) * pointinterval(orientation=:vertical))["data"]["values"]) == 2
end

"""
The structural `plot_size` estimator computes `(width, height)` from a Vega-Lite
spec Dict — continuous vs discrete axes, title/axis chrome, facet operator and
row/column shorthand, `config.view.step` / `config.facet.spacing` overrides,
`width:"container"` fallback, and explicit numeric sizes. The `Layer`/`VegaSpec`
convenience method lowers through `to_vegalite` into the same estimator.
"""
@testitem "plot_size structural estimator" setup=[AoVTestImports] tags=[:plotsize] begin
    # Unit tests over hand-built VL spec Dicts — the four geometries plot_size
    # claims to handle, plus the config overrides and the width:"container"
    # guard. Exact px follow deterministically from the named VL-default +
    # chrome-overhead constants (continuous 200, discrete step 20, facet spacing
    # 20, axis 40, title 30, facet-header 20). See plot_size.jl.
    D(kv...) = Dict{String,Any}(kv...)
    vals(v) = D("values" => v)
    q(f) = D("field" => f, "type" => "quantitative")
    nom(f) = D("field" => f, "type" => "nominal")

    # 1. plain continuous scatter → 200 + 40 (axis) each way.
    @test plot_size(D("mark" => "point", "encoding" => D("x" => q("a"), "y" => q("b")),
                      "data" => vals([D("a" => 1, "b" => 2)]))) == (; width = 240.0, height = 240.0)

    # 2. title band adds 30 to height only.
    @test plot_size(D("mark" => "point", "title" => "T", "encoding" => D("x" => q("a"), "y" => q("b")),
                      "data" => vals([D("a" => 1, "b" => 2)]))) == (; width = 240.0, height = 270.0)

    # 3. categorical-y (4 nominal bands) → 4*20 tall panel; +30 title.
    @test plot_size(D("mark" => "bar", "title" => "T", "encoding" => D("x" => q("v"), "y" => nom("g")),
                      "data" => vals([D("g" => "a", "v" => 1), D("g" => "b", "v" => 2),
                                      D("g" => "c", "v" => 3), D("g" => "d", "v" => 4)]))) ==
        (; width = 240.0, height = 150.0)

    # 4. facet operator, single field, columns:1, N=3, inner explicit 500x60; +title.
    @test plot_size(D("title" => "T", "facet" => nom("grp"), "columns" => 1,
                      "spec" => D("width" => 500, "height" => 60,
                                  "layer" => [D("mark" => "area", "encoding" => D("x" => q("v")))]),
                      "data" => vals([D("grp" => "a"), D("grp" => "b"), D("grp" => "c")]))) ==
        (; width = 540.0, height = 310.0)

    # 5. facet operator, single field, columns:3, N=6 → wraps to 2 rows x 3 cols.
    @test plot_size(D("facet" => nom("grp"), "columns" => 3,
                      "spec" => D("encoding" => D("x" => q("v"), "y" => q("w"))),
                      "data" => vals([D("grp" => string(i)) for i in 1:6]))) ==
        (; width = 700.0, height = 480.0)

    # 6. encoding-shorthand row(2) x column(3) facet; +title.
    @test plot_size(D("mark" => "point", "title" => "T",
                      "encoding" => D("x" => q("a"), "y" => q("b"), "row" => nom("r"), "column" => nom("c")),
                      "data" => vals([D("r" => ri, "c" => ci, "a" => 1, "b" => 2)
                                      for ri in ["x", "y"] for ci in ["p", "q", "s"]]))) ==
        (; width = 700.0, height = 510.0)

    # 7. config.view.step override honoured on a discrete axis (5 bands * 30).
    @test plot_size(D("encoding" => D("y" => D("field" => "g", "type" => "ordinal"), "x" => q("v")),
                      "config" => D("view" => D("step" => 30)),
                      "data" => vals([D("g" => string(i), "v" => i) for i in 1:5]))) ==
        (; width = 240.0, height = 190.0)

    # 8. explicit numeric top-level width/height win over the structural model.
    @test plot_size(D("width" => 400, "height" => 300, "encoding" => D("x" => q("a")),
                      "data" => vals(Any[]))) == (; width = 440.0, height = 340.0)

    # 9. width:"container" is non-numeric → continuous fallback, no crash.
    @test plot_size(D("width" => "container", "encoding" => D("x" => q("a"), "y" => q("b")),
                      "data" => vals([D("a" => 1, "b" => 2)]))) == (; width = 240.0, height = 240.0)

    # 10. config.facet.spacing override changes the inter-panel gap (3 panels → 2 gaps).
    @test plot_size(D("facet" => nom("grp"), "columns" => 1,
                      "spec" => D("width" => 500, "height" => 60,
                                  "layer" => [D("mark" => "area", "encoding" => D("x" => q("v")))]),
                      "config" => D("facet" => D("spacing" => 40)),
                      "data" => vals([D("grp" => "a"), D("grp" => "b"), D("grp" => "c")]))) ==
        (; width = 540.0, height = 320.0)

    # 11. cardinality scan dedupes: repeated facet-field values count once.
    @test plot_size(D("facet" => nom("grp"), "columns" => 1,
                      "spec" => D("width" => 500, "height" => 60,
                                  "layer" => [D("mark" => "area", "encoding" => D("x" => q("v")))]),
                      "data" => vals([D("grp" => "a"), D("grp" => "a"), D("grp" => "b")]))).height ==
        plot_size(D("facet" => nom("grp"), "columns" => 1,
                    "spec" => D("width" => 500, "height" => 60,
                                "layer" => [D("mark" => "area", "encoding" => D("x" => q("v")))]),
                    "data" => vals([D("grp" => "a"), D("grp" => "b")]))).height  # 2 distinct panels either way

    # 12. destructuring + field-access contract.
    let s = D("mark" => "point", "encoding" => D("x" => q("a"), "y" => q("b")),
              "data" => vals([D("a" => 1, "b" => 2)]))
        w, h = plot_size(s)
        @test w == 240.0 && h == 240.0
        @test plot_size(s).width == 240.0
        @test plot_size(s).height == 240.0
    end

    # Integration: the Layer/Layers/VegaSpec convenience method lowers via
    # to_vegalite, so real emission flows through the same estimator.
    # Invariants only here (not exact px): the exact structural model is pinned
    # by the Dict-method cases above; this just proves the convenience method
    # lowers a real spec through to_vegalite and out the same estimator.
    df = (; x = [1.0, 2.0, 3.0], y = [4.0, 5.0, 6.0], g = ["a", "b", "c"])
    plain = plot_size(data(df) * mapping(:x, :y) * visual(Scatter))
    @test plain isa NamedTuple && plain.width > 0 && plain.height > 0

    # A col-faceted spec is wider than the same single-panel spec (more columns).
    faceted = plot_size(data(df) * mapping(:x, :y, col=:g) * visual(Scatter))
    @test faceted.width > plain.width
end

"""
A plot node's `text/markdown` rendering (the `?plain` channel) is non-empty and
structurally faithful, while its HTML rendering is unchanged.

Regression: `to_node` emits an empty `<div>` plus a `<script>`; HTMX's markdown
renderer recurses transparently through `<div>` and skips `<script>`, so a
figure-only route served a 0-byte `?plain` body — making "renders a correct
figure" byte-indistinguishable from "renders nothing" for every non-browser
consumer.
"""
@testitem "plot nodes render a bounded markdown summary" setup=[AoVTestImports] tags=[:markdown, :regression] begin
    md(x) = sprint(show, MIME"text/markdown"(), x)
    html(x) = sprint(show, MIME"text/html"(), x)

    D(ps...) = Dict{String,Any}(ps...)
    q(f) = D("field" => f, "type" => "quantitative")
    nom(f) = D("field" => f, "type" => "nominal")

    # --- Dict-level: the summary content is pinned exactly. ---
    spec = D("mark" => "bar",
             "encoding" => D("y" => q("count"), "x" => nom("species"), "color" => nom("island")),
             "width" => 400, "height" => 300,
             "data" => D("values" => [D("species" => "a", "count" => 1, "island" => "x")]))
    s = plot_summary_md(spec; id="vega-abc")
    @test occursin("**Vega-Lite figure** `vega-abc`", s)
    @test occursin("- mark: `bar`", s)
    @test occursin("- data: 1 rows × 3 columns (inline)", s)
    @test occursin("- size: 400 × 300", s)
    # Canonical channel order (x before y before color), not Dict iteration order.
    let ix = first(findfirst("| x |", s)),
        iy = first(findfirst("| y |", s)),
        ic = first(findfirst("| color |", s))
        @test ix < iy < ic
    end
    @test occursin("| color | island | nominal |", s)
    # Data VALUES are never emitted — only counts.
    @test !occursin("\"a\"", s)

    # Faceted specs: the partition channel is reported, and the nested
    # `spec.width` is found.
    fac = D("facet" => D("column" => nom("island")),
            "spec" => D("width" => 200, "mark" => "point", "encoding" => D("x" => q("v"))),
            "data" => D("values" => [D("island" => "x", "v" => 1)]))
    @test occursin("- facet: `island`", plot_summary_md(fac))
    @test occursin("- size: 200 × auto", plot_summary_md(fac))

    # Layered specs list every distinct mark and the layer count.
    lay = D("layer" => [D("mark" => "line", "encoding" => D("x" => q("a"))),
                        D("mark" => "point", "encoding" => D("y" => q("b")))])
    @test occursin("- mark: `line` + `point` (2 layers)", plot_summary_md(lay))

    # Multi-field channels (tooltip) list field names, not the raw container.
    tip = D("mark" => "bar",
            "encoding" => D("tooltip" => [nom("g"), q("v")]))
    @test occursin("| tooltip | g, v |", plot_summary_md(tip))
    @test !occursin("Dict", plot_summary_md(tip))

    # Bounded: a wide encoding elides, and says so.
    wide = D("mark" => "point",
             "encoding" => D(string("c", i) => q("f$i") for i in 1:30))
    ws = plot_summary_md(wide)
    @test occursin("more channels elided", ws)
    @test count("\n| ", ws) <= 16  # header + separator + 12 rows + elision row

    # A spec with no encoding at all still names its mark (never empty).
    bare = plot_summary_md(D("mark" => "rect"))
    @test occursin("- mark: `rect`", bare)
    @test occursin("no encoding channels", bare)

    # --- Integration: through the real node. ---
    df = (; x = [1.0, 2.0, 3.0], y = [4.0, 5.0, 6.0], g = ["a", "b", "c"])
    node = vdraw(data(df) * mapping(:x, :y, color=:g) * visual(Scatter))
    @test !isempty(md(node))
    @test occursin("**Vega-Lite figure**", md(node))
    @test occursin("`point`", md(node))

    # The summary is markdown-ONLY: it must contribute ZERO bytes of HTML, so
    # the rendered page is byte-identical to the same node without it.
    @test !occursin("Vega-Lite figure", html(node))
    @test !occursin("| channel |", html(node))
    let kids = HTMX.children(node)
        @test last(kids) isa PlotSummary
        @test html(node) == html(HTMX.Node(HTMX.tag(node), HTMX.attrs(node), kids[1:end-1]))
    end

    # The property that actually matters: a route rendering a real figure is not
    # byte-identical to one rendering nothing, nor to a different figure.
    @test md(node) != ""
    @test md(node) != md(h.div())
    @test md(node) != md(vdraw(data(df) * mapping(:x, :y) * visual(BarPlot)))

    # A spec returned directly (no `vdraw`) gets the same summary rather than
    # falling to HTMX's `string(val)` catch-all.
    vs = data(df) * mapping(:x, :y) * visual(Scatter) * config(width=300)
    @test occursin("**Vega-Lite figure**", md(vs))
    @test occursin("- mark: `point`", md(vs))
end

"""
`density()` honours the `col=` / `row=` / `layout=` facet channels, like every
other analysis. It used to read only `y=` and `color=`, so a faceted density
emitted a FLAT spec with no facet operator at all — one KDE pooled over every
panel's rows, rendered as a single plausible-looking curve.

A faceted density is now PREAGGREGATED in Julia (`compute_density_summary`), so
the emitted spec carries `data.values` of `{val, dens, <group fields>}` rows and
no `density` transform. The grouping key is asserted here through those rows;
the per-panel extents that motivated the preaggregation are the next item.
"""
@testitem "density honours col=/row=/layout= faceting" setup=[AoVTestImports] tags=[:translation, :regression] begin
    # Every group must have enough rows for a KDE, so the grid case (col= × row=)
    # needs a real cell population — hence chains × draws, not one row per cell.
    params = ["a", "b", "c"]
    ndraw = 40
    tbl = (; parameter = repeat(params, inner=2ndraw),
             chain     = repeat(repeat([1, 2], inner=ndraw), outer=3),
             value     = vcat((randn(2ndraw) .+ 10i for i in 1:3)...))

    # group field → sorted distinct levels present in the emitted KDE rows
    levels(vl, field) = sort(unique(r[field] for r in vl["data"]["values"]))
    rowkeys(vl) = sort(collect(keys(first(vl["data"]["values"]))))

    # --- The reported case: col= produced a flat, pooled, single-curve spec. ---
    vl = to_vegalite(vdata(tbl) * mapping(:value; col=:parameter) * density())
    @test vl["facet"]["column"]["field"] == "parameter"
    @test haskey(vl, "spec")                      # the facet OPERATOR, not encoding.column
    @test !haskey(vl, "mark")                     # mark moved inside `spec`
    @test !haskey(vl["spec"], "transform")        # preaggregated: no VL density transform
    @test vl["spec"]["mark"]["type"] == "area"
    @test vl["data"]["values"] isa AbstractVector  # data stays OUTSIDE the facet
    @test rowkeys(vl) == ["dens", "parameter", "val"]
    @test levels(vl, "parameter") == params

    # --- row= takes the other grid channel. ---
    rvl = to_vegalite(vdata(tbl) * mapping(:value; row=:parameter) * density())
    @test rvl["facet"]["row"]["field"] == "parameter"
    @test levels(rvl, "parameter") == params

    # --- layout= is the WRAP form, so a sibling `columns` actually governs. ---
    lvl = to_vegalite(vdata(tbl) * mapping(:value; layout=:parameter) * density() * config(columns=3))
    @test lvl["facet"]["field"] == "parameter"    # wrap form: facet:{field,type}
    @test !haskey(lvl["facet"], "column")
    @test lvl["columns"] == 3
    @test levels(lvl, "parameter") == params

    # --- col= AND row= together: both grid channels, both in the grouping key. ---
    gvl = to_vegalite(vdata(tbl) * mapping(:value; col=:parameter, row=:chain) * density())
    @test gvl["facet"]["column"]["field"] == "parameter"
    @test gvl["facet"]["row"]["field"] == "chain"
    @test rowkeys(gvl) == ["chain", "dens", "parameter", "val"]
    @test levels(gvl, "chain") == [1, 2]
    @test levels(gvl, "parameter") == params

    # --- col= plus color=: both are grouping fields, and NOT duplicated when
    #     they name the same field (a repeated key would double every curve).
    cvl = to_vegalite(vdata(tbl) * mapping(:value; col=:parameter, color=:chain) * density())
    @test rowkeys(cvl) == ["chain", "dens", "parameter", "val"]
    @test cvl["spec"]["encoding"]["color"]["field"] == "chain"
    same = to_vegalite(vdata(tbl) * mapping(:value; col=:parameter, color=:parameter) * density())
    @test rowkeys(same) == ["dens", "parameter", "val"]
    @test length(same["data"]["values"]) == 3 * 200   # 3 groups, not 3 groups twice over

    # --- `config(facet=(; linkxaxes=:none))` now lands on a spec that HAS a
    #     facet to resolve against — the reported spec carried it over nothing.
    fvl = to_vegalite(vdata(tbl) * mapping(:value; col=:parameter) * density() *
                      config(width=160, height=180, facet=(; linkxaxes=:none)))
    @test fvl["resolve"]["scale"]["x"] == "independent"
    @test haskey(fvl, "facet")
    @test fvl["spec"]["width"] == 160             # size routes INTO the inner spec
    @test fvl["spec"]["height"] == 180

    # --- Unfaceted output is untouched: it KEEPS the VL density transform (one
    #     shared axis wants one shared extent, and the curve stays live under a
    #     brush selection). Bare density has no groupby at all; colour-only keeps
    #     exactly the single-field groupby it always had.
    bare = to_vegalite(vdata(tbl) * mapping(:value) * density())
    @test !haskey(bare["transform"][1], "groupby")
    @test bare["transform"][1]["density"] == "value"
    @test !haskey(bare, "facet")
    conly = to_vegalite(vdata(tbl) * mapping(:value; color=:parameter) * density())
    @test conly["transform"][1]["groupby"] == ["parameter"]
    @test !haskey(conly, "facet")

    # --- The `y=` ridgeline already owns the facet operator and VL cannot nest
    #     two, so a sibling col= is named in a warning rather than dropped mute.
    ridge = @test_logs (:warn,) match_mode=:any to_vegalite(
        vdata(tbl) * mapping(:value; y=:parameter, col=:chain) * density())
    @test ridge["facet"]["field"] == "parameter"   # ridgeline preserved
    @test ridge["columns"] == 1

    # --- Multi-layer (`+`): the density sublayer's precomputed rows are merged
    #     into the shared faceted dataset behind a `__src` filter, and they carry
    #     the facet field so the lifted facet has something to partition on.
    mvl = to_vegalite((vdata(tbl) * mapping(:value; col=:parameter) * density()) +
                      (vdata(tbl) * mapping(:value; col=:parameter) * visual(Scatter)))
    @test mvl["facet"]["column"]["field"] == "parameter"
    dens_sub = only(l for l in mvl["spec"]["layer"] if l["mark"]["type"] == "area")
    @test !any(haskey(t, "density") for t in dens_sub["transform"])
    dens_tag = match(r"'(\w+)'", only(t for t in dens_sub["transform"])["filter"])[1]
    dens_rows = [r for r in mvl["data"]["values"] if r["__src"] == dens_tag]
    @test length(dens_rows) == 3 * 200
    @test sort(unique(r["parameter"] for r in dens_rows)) == params
end

"""
A faceted `density()` samples each panel over its OWN `[min, max]`.

Vega-Lite's `density` transform computes ONE extent for the whole dataset even
when it carries a `groupby`. Measured against a headless Vega render, two groups
drawn from `N(0,1)` and `N(1000,50)` both came back spanning the pooled
`[-2.62, 1136.16]`, so the tight group occupied a fraction of a percent of its
own panel — and `resolve.scale.x = independent` cannot repair it, because the
shared quantity is the DATA extent, not the scale.

`compute_density_summary` replaces the transform for faceted specs. It matches
vega-statistics exactly where it can (`bandwidthNRD`; verified to ~2e-15 relative
against `vega.randomKDE`) and differs only in the one place that is the point:
the grid is per group.
"""
@testitem "density computes per-panel KDE extents" setup=[AoVTestImports] tags=[:translation, :regression] begin
    n = 200
    # Three parameters on wildly different scales — the shape that made the
    # shared extent visible in the first place.
    tbl = (; parameter = repeat(["tight", "mid", "wide"], inner=n),
             value     = vcat(0.5 .+ 0.1 .* randn(n),
                              3.0 .+ 0.4 .* randn(n),
                              1000.0 .+ 50.0 .* randn(n)))
    raw = Dict(p => [tbl.value[i] for i in eachindex(tbl.value) if tbl.parameter[i] == p]
               for p in unique(tbl.parameter))

    vl = to_vegalite(vdata(tbl) * mapping(:value; col=:parameter) * density())
    rows = vl["data"]["values"]
    @test length(rows) == 3 * 200          # npoints=200 per group (AoG's default, Vega's maxsteps)

    # `stack: null` is part of the fix, not tidiness: a stacked VL `area` imputes
    # every series out to the UNION of all series' x values, and it does so before
    # the facet split — which put the pooled extent straight back into every panel.
    @test haskey(vl["spec"]["encoding"]["y"], "stack")
    @test isnothing(vl["spec"]["encoding"]["y"]["stack"])
    # The unfaceted path keeps the VL transform but is unstacked too — densities
    # overlay, they do not stack (user decision `1ceow72`). Both spellings, since
    # only the colour-grouped one had anything to stack in the first place.
    unf = to_vegalite(vdata(tbl) * mapping(:value) * density())
    @test haskey(unf["encoding"]["y"], "stack") && isnothing(unf["encoding"]["y"]["stack"])
    @test haskey(unf, "transform")   # …and it is still the transform, not preaggregated rows
    unf_c = to_vegalite(vdata(tbl) * mapping(:value; color=:parameter) * density())
    @test haskey(unf_c["encoding"]["y"], "stack") && isnothing(unf_c["encoding"]["y"]["stack"])
    @test haskey(unf_c, "transform")

    for (p, vals) in raw
        grid = [r["val"] for r in rows if r["parameter"] == p]
        dens = [r["dens"] for r in rows if r["parameter"] == p]
        @test length(grid) == 200
        # The panel's grid is EXACTLY its own group's observed range — the same
        # convention the VL transform's default extent uses, applied per group.
        @test minimum(grid) == minimum(vals)
        @test maximum(grid) == maximum(vals)
        @test issorted(grid)
        @test all(>=(0), dens)
        # A pdf on its own support: the truncated trapezoid area is just under 1.
        area = sum((grid[i+1] - grid[i]) * (dens[i+1] + dens[i]) / 2 for i in 1:199)
        @test 0.9 < area <= 1.0
    end

    # The three extents are disjoint — under the old shared extent all three
    # spanned the pooled range and this test could not tell them apart.
    ext(p) = extrema(r["val"] for r in rows if r["parameter"] == p)
    @test ext("tight")[2] < ext("mid")[1]
    @test ext("mid")[2] < ext("wide")[1]

    # A group with no computable KDE (every value identical, or a single row) is
    # dropped with a warning rather than emitting a spike or a NaN curve.
    degen = (; parameter = ["a", "a", "a", "b", "b", "b"],
               value     = [1.0, 1.0, 1.0, 2.0, 3.0, 4.0])
    dvl = @test_logs (:warn, r"no computable KDE") match_mode=:any to_vegalite(
        vdata(degen) * mapping(:value; col=:parameter) * density())
    @test sort(unique(r["parameter"] for r in dvl["data"]["values"])) == ["b"]

    # The `y=` ridgeline is preaggregated too. With the VL transform this
    # single-sublayer spec was hoisted above the facet split: one pooled curve,
    # and — the transform having dropped the level field — a single panel.
    rvl = to_vegalite(vdata(tbl) * mapping(:value; y=:parameter) * density())
    @test rvl["facet"]["field"] == "parameter"
    @test rvl["columns"] == 1
    rrows = rvl["data"]["values"]
    @test length(rrows) == 3 * 200
    @test sort(collect(keys(first(rrows)))) == ["dens", "parameter", "val"]
    @test !haskey(only(rvl["spec"]["layer"]), "transform")
    @test isnothing(only(rvl["spec"]["layer"])["encoding"]["y"]["stack"])
    for (p, vals) in raw
        grid = [r["val"] for r in rrows if r["parameter"] == p]
        @test minimum(grid) == minimum(vals)
        @test maximum(grid) == maximum(vals)
    end
end

"""
`auto_remap` must not silently mis-facet when a `fixed=` facet field collides
with a DIFFERENT field the base `mapping(...)` already assigns to that channel.
Both a default channel kw and a fixed channel kw would then target the same AoG
key; the base default wins the `_rebuild_layer` merge, dropping the pinned field
and mis-faceting the plot with no signal. `refine_channels` now raises a clear
error for that case (only for fixed fields that actually vary), while leaving
the legitimate `fixed=` uses — a field absent from the base mapping, or the same
field the base already assigns — untouched.
"""
@testitem "auto_remap fixed-channel conflict" setup=[AoVTestImports] tags=[:auto_remap, :regression] begin
    # Two-value facet fields so nothing is refined out.
    band = (dose = repeat([1.0, 10.0]; outer=8),
            median = collect(1.0:16.0),
            study = repeat(["S1", "S2"]; inner=8),
            assay = repeat(["A1", "A2"]; inner=4, outer=2),
            outcome = repeat(["Full", "Linear"]; inner=2, outer=4),
            source = repeat(["p1", "p2"]; outer=8))
    obs = (dose = [1.0, 10.0, 1.0, 10.0],
           qoi = [1.0, 2.0, 3.0, 4.0],
           study = ["S1", "S1", "S2", "S2"],
           assay = ["A1", "A2", "A1", "A2"])
    dims = ["source" => "Source", "outcome" => "Outcome",
            "assay" => "Assay", "study" => "Study"]

    # CONFLICT: base puts col=:assay, fixed puts :outcome on the same column
    # channel → clear error naming both fields and the channel.
    bands = data(band) * mapping(:dose, :median; row=:study, col=:assay, color=:source) * visual(Band)
    observed = data(obs) * mapping(:dose, :qoi; row=:study, col=:assay) * visual(Scatter; color="black")
    conflict = (bands + observed) * config(height=200)
    @test_throws "already assigns" AlgebraOfVega._auto_remap_parts(
        "c", conflict; dims=dims, fixed=Dict(:column => "outcome"), pinned=:row)
    @test_throws ":column" AlgebraOfVega._auto_remap_parts(
        "c", conflict; dims=dims, fixed=Dict(:column => "outcome"), pinned=:row)

    # LEGIT (absent from base): base has no col=, fixed pins :assay to column.
    legit = (data(band) * mapping(:dose, :median; row=:study, color=:source) * visual(Band) +
             data(obs) * mapping(:dose, :qoi; row=:study) * visual(Scatter; color="black")) * config(height=200)
    @test AlgebraOfVega._auto_remap_parts(
        "l", legit; dims=dims, fixed=Dict(:column => "assay"), pinned=:row) isa Tuple

    # LEGIT (same field): base col=:assay AND fixed column=assay agree — no error.
    @test AlgebraOfVega._auto_remap_parts(
        "a", conflict; dims=dims, fixed=Dict(:column => "assay"), pinned=:row) isa Tuple
end

"""
A color field mapped by only one layer (snag `auto-remap-unenc-6146618c`):
`auto_remap` must not cartesian-broadcast it into layers that never encode
it. Prediction ribbons and dosing rules missing the scatter-only `status`
keep their exact row counts (varying the status count cannot inflate them)
and carry no color encoding, while the legitimate facet broadcast —
observations across the `basis` panels they lack — is retained in full.
"""
@testitem "auto_remap scatter-only color does not multiply other layers" setup=[AoVTestImports] tags=[:auto_remap, :regression] begin
    _rows_for(n_status) = begin
        statuses = ["S$i" for i in 1:n_status]
        pred = (x=repeat(collect(1.0:6.0), outer=4),
                median=collect(1.0:24.0),
                lo=collect(1.0:24.0) .- 0.5,
                hi=collect(1.0:24.0) .+ 0.5,
                basis=repeat(["B1", "B2", "B3", "B4"], inner=6))
        dose = (x=repeat([2.0, 4.0], outer=4),
                basis=repeat(["B1", "B2", "B3", "B4"], inner=2))
        obs = (x=[1.5, 2.5, 3.5, 4.5, 5.5],
               y=[1.0, 2.0, 3.0, 4.0, 5.0],
               status=[statuses[mod1(i, n_status)] for i in 1:5])
        spec = (data(pred) * mapping(:x, :median; row=:basis) *
                    lineribbon(bands=[:lo => :hi]) +
                data(dose) * mapping(:x; row=:basis) * visual(VLines) +
                data(obs) * mapping(:x, :y; color=:status) * visual(Scatter)) *
               config(height=200)
        _, _, vl = AlgebraOfVega._auto_remap_parts(
            "unenc", spec;
            dims=["status" => "Status", "basis" => "Basis"], pinned=:row)
        vl
    end

    for n_status in (2, 3)
        vl = _rows_for(n_status)
        @test get(get(vl, "facet", Dict()), "row", Dict())["field"] == "basis"
        vals = vl["data"]["values"]
        # Identify each source by its columns, not by __src numbering.
        pred_rows = [r for r in vals if haskey(r, "median")]
        obs_rows = [r for r in vals if haskey(r, "status")]
        dose_rows = [r for r in vals if !haskey(r, "median") && !haskey(r, "status")]
        # Prediction and dose rows are NEVER multiplied by the status count…
        @test length(pred_rows) == 24
        @test length(dose_rows) == 8
        # …while the legitimate facet broadcast retains every observation in
        # every basis panel.
        @test length(obs_rows) == 5 * 4
        @test sort(unique(r["status"] for r in obs_rows)) == ["S$i" for i in 1:n_status]
        @test sort(unique(r["basis"] for r in obs_rows)) == ["B1", "B2", "B3", "B4"]
        # No two prediction rows share an (x, basis) cell: nothing differs
        # only in an unencoded status value.
        cells = [(r["x"], r["basis"]) for r in pred_rows]
        @test length(unique(cells)) == length(cells)
        # Only the scatter encodes the scatter-only color field.
        for l in vl["spec"]["layer"]
            mark = l["mark"] isa Dict ? l["mark"]["type"] : l["mark"]
            enc = get(l, "encoding", Dict())
            if mark == "point"
                @test get(get(enc, "color", Dict()), "field", nothing) == "status"
            else
                @test !haskey(enc, "color")
            end
        end
    end
end

@testitem "interval categorical median markers" setup=[AoVTestImports] tags=[:translation, :tidybayes, :regression] begin
    include(joinpath(@__DIR__, "interval_markers.jl"))
end

"""
Faceted multi-source layers merge into one `__src`-tagged dataset with a
per-layer source filter (snag `layered-area-y-y-4e8a879f`): Vega connects
line/area paths only through consecutive defined tuples, so a path layer that
inherited a merged dataset unfiltered would see foreign rows (null/absent
path fields) interleaved between its own and paint zero pixels with zero
warnings. The filter pairing is what keeps AoV-emitted specs immune to that
silent blank.
"""
@testitem "faceted merge pairs every layer with a __src filter" setup=[AoVTestImports] tags=[:translation, :regression] begin
    bands = (; x=[1.0, 2.0, 3.0, 1.0, 2.0, 3.0], y=[1.0, 2.0, 3.0, 1.5, 2.5, 3.5],
               f=["a", "a", "a", "b", "b", "b"])
    pts = (; x=[1.5, 2.5, 1.5, 2.5], y=[1.2, 2.2, 1.7, 2.7], f=["a", "a", "b", "b"])
    spec = (data(bands) * mapping(:x, :y; col=:f) * visual(Lines) +
            data(pts) * mapping(:x, :y; col=:f) * visual(Scatter))
    vl = to_vegalite(spec; interactive=false)
    # Facet lifted to the top; one merged dataset tagged per source table.
    @test haskey(vl, "facet")
    vals = vl["data"]["values"]
    @test length(vals) == length(bands.x) + length(pts.x)
    tags = Set(r["__src"] for r in vals)
    @test length(tags) == 2
    # Every inner layer routes to exactly one source tag — no layer inherits
    # the merged dataset unfiltered (the silent-blank shape).
    @test length(vl["spec"]["layer"]) == 2
    seen = Set{String}()
    for l in vl["spec"]["layer"]
        flts = [t["filter"] for t in get(l, "transform", []) if haskey(t, "filter")]
        srcflts = filter(f -> occursin("__src", f), flts)
        @test length(srcflts) == 1
        m = match(r"datum\.__src === '([^']+)'", only(srcflts))
        @test !isnothing(m) && m.captures[1] in tags
        push!(seen, m.captures[1])
    end
    @test seen == tags
end

"""
`to_html(::HTMX.Node)` serializes a rendered picker + plot fragment as ONE
standalone `.html` document: doctype/head/body, the exact `vega_head()` CDN +
runtime set, picker controls, and inlined spec/data — with no
server-relative action URLs, so the saved file works with no server.
"""
@testitem "standalone HTML fragment page" setup=[AoVTestImports] tags=[:standalone, :regression] begin
    df = (; x=[11.5, 22.5, 33.5, 44.5], y=[1.0, 2.0, 3.0, 4.0],
            g=["alpha", "beta", "alpha", "beta"], h=["up", "up", "down", "down"])
    spec = data(df) * mapping(:x, :y; color=:g) * visual(Scatter)
    node = auto_remap_node("frag-plot", spec;
        dims=["g" => "Group", "h" => "Half"], pinned=:row)
    page = to_html(node; title="Frag test")

    @test startswith(page, "<!DOCTYPE html>")
    @test occursin("<title>Frag test</title>", page)
    @test occursin("</html>", page)
    # The exact vega_head() CDN set, by construction.
    for u in vega_cdn_urls()
        @test occursin(u, page)
    end
    # The inlined window.AoV.* runtime, incl. the download helpers.
    @test occursin("window.AoV = window.AoV ||", page)
    @test occursin("remapEncoding", page)
    @test occursin("downloadPlotData", page)
    @test occursin("renderPrettySummary", page)
    @test occursin("downloadPlotHtml", page)
    # Picker controls for this card.
    @test occursin("aov-remap-color-frag-plot", page)
    @test occursin("_aovRemap_frag_plot", page)
    @test occursin("aov-pin-frag-plot", page)
    # Plot boots from inlined spec/data.
    @test occursin("AoV.embed('frag-plot'", page)
    @test occursin("alpha", page)
    @test occursin("11.5", page)
    @test occursin("Group", page)
    # No server-relative action URLs: no HTMX attrs, no signal-wiring calls
    # (the runtime DEFINES signalToHtmx — `signalToHtmx: function(` — which the
    # call-shaped regex below deliberately does not match).
    @test !occursin("hx-get", page)
    @test !occursin("hx-post", page)
    @test !occursin(r"signalToHtmx\('", page)
end

"""
The upstreamed caption share/download actions: `force=`/`plot_height=` param
stripping, the find-or-create `.caption-actions` scaffold, absolute-URL
clipboard copy, and the no-toggle `🔗` summary button.
"""
@testitem "caption share/download actions" setup=[AoVTestImports] tags=[:caption, :regression] begin
    html(x) = sprint(show, MIME"text/html"(), x)

    @test clean_share_url("/p/Slug/analysis?force=1&plot_height=300") == "/p/Slug/analysis"
    @test clean_share_url("/a?x=1&force=0") == "/a?x=1"
    @test clean_share_url("/a?force=1&x=2") == "/a?x=2"
    @test clean_share_url("/plain") == "/plain"

    for (url, expected) in (
        "/a?x=2&force=1#detail" => "/a?x=2#detail",
        "/a?force=1&x=2#detail" => "/a?x=2#detail",
        "/a?plot_height=300#detail" => "/a#detail",
        "/a?force=1&plot_height=300#detail" => "/a#detail",
        "/a#detail?force=1&plot_height=300" => "/a#detail?force=1&plot_height=300",
        "/a?force=1#detail?force=2&plot_height=300" => "/a#detail?force=2&plot_height=300",
        "/a&force=1" => "/a&force=1",
        "/a?x=a%26b%23c+%20&force=1&x=2" => "/a?x=a%26b%23c+%20&x=2",
        "/a?forceful=1&force=&plot_height=&y=3" => "/a?forceful=1&y=3",
        "/a?force&plot_height" => "/a?force&plot_height",
        "/a?" => "/a",
        "/a?#" => "/a#",
        "?force=1#part" => "#part",
        "https://example.test/雪?force=1&x=2#章" => "https://example.test/雪?x=2#章",
    )
        @test clean_share_url(url) == expected
    end

    btn = html(caption_share_button("/r?force=1"))
    @test occursin("Share", btn)
    @test occursin("data-url=\"/r\"", btn)
    # In an inline handler a bare `URL` is `document.URL`, a string.
    @test occursin("new window.URL(", btn) && !occursin("new URL(", btn)
    @test occursin("window.location.href", btn)
    @test occursin("Copied!", btn)

    inj = html(with_caption_share(h.div("card"), "/r?plot_height=9"))
    @test occursin("figure.captioned", inj)
    @test occursin("caption-actions", inj)
    @test occursin("caption-header", inj)
    @test occursin("sc.remove()", inj)
    @test occursin("clipboard", inj)
    @test occursin("dataset.url", inj)

    dl = html(with_caption_download(h.div("card"), "/data.json", "⬇ JSON", "data.json"))
    @test occursin("caption-actions", dl)
    @test occursin("download", dl)
    @test occursin("data.json", dl)
    @test occursin("⬇ JSON", dl)

    summ = html(summary_share_button("/r?force=1"))
    @test occursin("🔗", summ)
    @test occursin("stopPropagation", summ)
    @test occursin("data-url=\"/r\"", summ)
end

"""
Offline degradation never throws: `signalToHtmx` sends nothing without HTMX
(and says so under the plot, `_serverNote`; browser check in
test/server_note.jl), and picker URL persistence survives a `file://` page
where `history.replaceState` may be unavailable.
"""
@testitem "standalone runtime degrades without throwing" setup=[AoVTestImports] tags=[:standalone, :regression] begin
    rt = sprint(show, MIME"text/html"(), vega_runtime())
    @test occursin("typeof htmx === 'undefined'", rt)
    @test occursin("_serverNote", rt)
    @test occursin("downloadPlotHtml", rt)

    picker = sprint(show, MIME"text/html"(),
        mapping_controls("p1", ["g" => "G", "h" => "H"]; pinned=:row))
    @test occursin("try { history.replaceState", picker)
end

"""
`to_node` preserves `_aov` keys the spec already carries when it injects the
responsive-sizing hint.

Regression (snag `faceted-plot-fit-ca4efca3`): the fit-width block overwrote
`vl["_aov"]` wholesale, silently dropping `maxWidth` from
`config(max_width=...)` — a per-plot cap that then never reached the browser.
The hint now merges: `nFacetCols` is added alongside the stored keys, and the
caller's nested Dict is never mutated (`_as_vl_dict` is a shallow copy).
"""
@testitem "to_node preserves _aov responsive hints" setup=[AoVTestImports] tags=[:responsive, :regression] begin
    html(x) = sprint(show, MIME"text/html"(), x)
    D(ps...) = Dict{String,Any}(ps...)

    df = (; x=[1.0, 2.0, 3.0, 4.0], y=[4.0, 5.0, 6.0, 7.0], g=["a", "b", "a", "b"])

    # Operator-faceted (multi-layer) + per-plot cap: both keys reach the
    # embedded spec.
    f1 = data(df) * mapping(:x, :y; col=:g) * visual(Scatter)
    f2 = data(df) * mapping(:x, :y; col=:g) * visual(Lines)
    fspec = (f1 + f2) * config(max_width=600)
    fh = html(to_node(fspec; id="m"))
    @test occursin("\"maxWidth\":600", fh)
    @test occursin("\"nFacetCols\":2", fh)

    # Encoding-faceted (single-layer `col=`) + per-plot cap: VL sizes
    # top-level width per cell here, so the column count rides along too.
    espec = data(df) * mapping(:x, :y; col=:g) * visual(Scatter) * config(max_width=600)
    eh = html(to_node(espec; id="m"))
    @test occursin("\"maxWidth\":600", eh)
    @test occursin("\"nFacetCols\":2", eh)

    # Layered + per-plot cap: maxWidth survives without nFacetCols.
    l1 = data(df) * mapping(:x, :y) * visual(Scatter)
    l2 = data(df) * mapping(:x, :y) * visual(Lines)
    lspec = (l1 + l2) * config(max_width=500)
    lh = html(to_node(lspec; id="m"))
    @test occursin("\"maxWidth\":500", lh)
    @test !occursin("nFacetCols", lh)

    # No cap: the faceted hint is just the column count.
    plain = data(df) * mapping(:x, :y; col=:g) * visual(Scatter)
    ph = html(to_node(plain; id="m"))
    @test occursin("\"nFacetCols\":2", ph)
    @test !occursin("maxWidth", ph)

    # Dict input carrying _aov: merged, and the caller's Dict is untouched.
    d = D("facet" => D("column" => D("field" => "g", "type" => "nominal")),
          "spec" => D("mark" => "point"),
          "data" => D("values" => [D("g" => "a"), D("g" => "b")]),
          "_aov" => D("maxWidth" => 700))
    dh = html(to_node(d; id="m"))
    @test occursin("\"maxWidth\":700", dh)
    @test occursin("\"nFacetCols\":2", dh)
    @test d["_aov"] == D("maxWidth" => 700)

    # hconcat/vconcat stay unmarked: VL ignores top-level width there, so AoV
    # leaves them to raw-VL sizing (measured: 100/400/default render equal px).
    u1 = D("mark" => "point", "encoding" => D("x" => D("field" => "x", "type" => "quantitative")))
    @test !occursin("_aov", html(to_node(D("hconcat" => [u1, u1]); id="m")))
    @test !occursin("_aov", html(to_node(D("vconcat" => [u1, u1]); id="m")))
end

"""
Incremental plots: `append_data` inserts rows into a live view (optionally as a
sliding window) and `update_spec` re-embeds a plot in place with the same
responsive sizing `to_node` applies. The runtime keeps the rows added after
embedding across re-embeds and replaces, rather than leaks, a re-embedded view.
"""
@testitem "append_data and update_spec" setup=[AoVTestImports] tags=[:incremental] begin
    html(x) = sprint(show, MIME"text/html"(), x)
    df = (; x=[1.0, 2.0], y=[3.0, 4.0], g=["a", "b"])

    a = html(append_data("my plot", df))
    @test occursin("AoV.appendData('my-plot', {\"n\":2,\"columns\":", a)
    @test occursin("\"x\":[1.0,2.0]", a) && occursin("\"g\":[\"a\",\"b\"]", a)
    @test occursin("'source_0', null);", a)
    @test occursin("'src', 100);", html(append_data("p", df; name="src", max_rows=100)))

    spec = data(df) * mapping(:x, :y, color=:g) * visual(Scatter)
    # Same embedded spec as the initial `to_node`, refreshed under the same ID
    embedded(h) = match(r"AoV\.(?:embed|updateSpec)\('p', (\{.*\}), \{actions", h).captures[1]
    u = html(update_spec("p", spec))
    @test occursin("AoV.updateSpec('p', ", u)
    @test embedded(u) == embedded(html(to_node(spec; id="p")))
    layered = spec + data(df) * mapping(:x, :y) * linear()
    @test embedded(html(update_spec("p", layered))) == embedded(html(to_node(layered; id="p")))

    rt = html(vega_runtime())
    @test occursin("appendData: function", rt)
    @test occursin("updateSpec: function", rt)
    @test occursin("whenReady: function", rt)
    @test occursin("_withLiveRows(id, embedOpts, gen, s)", rt)
    @test occursin(".finalize()", rt)
end

"""
Plots are torn down through the runtime: `AoV.dispose(id)` finalizes the view via
vega-embed's own `finalize` and clears every per-plot map; `AoV.disposeWithin(root)`
does so for every plot whose element is inside a subtree; and a plot whose element
leaves the document is disposed automatically (one `MutationObserver` sweep,
matched on element identity so a same-id re-render is untouched).

Regression (snag `no-documented-vi-57f028dc`): removing a plot's element freed
nothing. Measured in headless Chrome, 5 pages of 48 removed figures kept all 240
views, elements and canvases alive (JS heap +26 MB per page). Three holders: the
per-plot maps; the Vega view's own `window`/`document` listeners, which only
`finalize` removes; and the per-embed `console.warn`/`console.error` save/restore,
which concurrent embeds left as a growing chain of wrappers. Re-embeds called
`View.finalize` alone, so the actions menu's `document` listener kept every
replaced view alive (20 of 20 after 20 re-embeds). With the fix: 0 of 48 per
removed page, heap flat.
"""
@testitem "runtime tears plots down" setup=[AoVTestImports] tags=[:incremental, :regression] begin
    rt = sprint(show, MIME"text/html"(), vega_runtime())
    @test occursin("dispose: function(id)", rt)
    @test occursin("disposeWithin: function(root)", rt)
    # Every map the runtime keys by plot id is listed for dispose() to clear
    # (the in-flight counter and render queue clear themselves when settled;
    # disposal must not let a replacement overlap an unfinished render).
    listed = Set(m.captures[1] for m in eachmatch(r"'(views|_[A-Za-z]+)'",
        match(r"_perPlotState: \[([^\]]*)\]", rt).captures[1]))
    keyed = Set(m.captures[1] for m in eachmatch(r"(?:self|this)\.(views|_[A-Za-z]+)\[id\]\s*=", rt))
    @test "_origSpecs" in keyed && "views" in keyed
    @test setdiff(keyed, ["_inFlight", "_renderJobs"]) ⊆ listed
    # Views are finalized through vega-embed's result (drops the actions-menu
    # document listener), never View.finalize alone.
    @test occursin("if (r) r.finalize(); else if (v) v.finalize();", rt)
    @test !occursin("self.views[id].finalize()", rt)
    # An embed superseded by a newer one, or by dispose(), is finalized on resolve;
    # one disposed in flight releases the drawing it left (test/view_retention.jl).
    @test occursin(r"if \(self\._gens\[id\] !== gen \|\| self\._embedTok\[id\] !== tok\) \{\s*result\.finalize\(\);", rt)
    @test occursin("if (self._els[id] !== el) self._releaseDrawing(id, el);", rt)
    # One permanent console tagger instead of per-embed save/restore.
    @test occursin("_tagConsole: function()", rt)
    @test !occursin("var _warn = console.warn", rt)
    # Removal disposes: every embed installs (once) the removal sweep, which
    # disposes plots whose recorded element is no longer in the document.
    @test occursin("self._watchRemovals();", rt)
    @test occursin("if (el && !el.isConnected) self.dispose(id);", rt)
    @test occursin("observe(document.documentElement, {childList: true, subtree: true})", rt)
end

"""
Incremental plots that start from a typed-empty table with a color mapping:
the runtime drops the empty legend at embed and restores it on the first
data change.

Regression (snag `incremental-empt-d6d1e330`): Vega renders a legend whose
scale domain is empty as a zero-item legend group with inverted bounds, and
the legend layout folds those bounds into the view origin, collapsing the
whole canvas to 0x0 (vega 5.33.1 / vega-lite 5.23.0). Every documented §11b
incremental-plot first render (typed-empty table, data streams in later) hit
this on any colored plot: the embed painted nothing, and appended rows
arrived into a 0x0 view. The runtime now drops legends whose scale domain
resolves empty (literal `[]`, or data-driven — including multi-layer union
`fields` domains — with an empty source chain) in the compiled-spec patch,
records the drop per plot, and the first `appendData`/`updateData` re-embeds
once with live rows (original embed options preserved) so the legend comes
back bound to the real domain. Plots with non-empty or pinned domains are
untouched.
"""
@testitem "runtime drops empty-domain legends until data arrives" setup=[AoVTestImports] tags=[:incremental, :regression] begin
    rt = sprint(show, MIME"text/html"(), vega_runtime())
    @test occursin("_droppedLegends: {}", rt)
    @test occursin("_dropEmptyLegends: function", rt)
    @test occursin("_legendDomainEmpty: function", rt)
    @test occursin("_maybeRestoreLegends: function", rt)
    # Union `fields` domains (multi-layer shared scales) resolve empty only
    # when every field source resolves empty.
    @test occursin("domainSpec.fields", rt)
    # The restore re-embed keeps appended rows and the original embed options.
    @test occursin("self._embedOpts[id] = opts", rt)
    @test occursin("self._embed(id, self._origSpecs[id], self._embedOpts[id], true)", rt)
    # update_data, append_data, replace_data and remove_data all restore: each applies its
    # change through `_applyRows`, which fires the hook after the change.
    @test count(line -> occursin("self._applyRows(id, view, name,", line), split(rt, "\n")) == 4
    at = last(findfirst("_applyRows: function", rt))
    @test occursin("this._maybeRestoreLegends(id);", rt[at:last(findnext("this._dataChanged(id);", rt, at))])
end

"""
The responsive JS sizes faceted/layered cells from the container, corrects for
rendered chrome, and contains floored plots in-frame.

Regression (snag `faceted-plot-fit-ca4efca3`): the cell-width formula reserved
only a fixed 30px padding while real facet chrome (row headers, per-panel
axes, spacing, legends) runs past 100px, so faceted canvases overshot their
column by a constant at every viewport; the explorer's min-100px floor had no
cap or containment, so high-cardinality facets rendered a fixed wide canvas
that pushed the whole page sideways. The runtime now measures the rendered
canvas and re-embeds once with chrome-corrected cells (`_fitCorrection`),
floors panels at a readable 100px minimum, caps single-view specs at
`max_width`, and the plot frame scrolls in-frame instead of pushing the page.
The explorer routes faceted embeds through the same `AoV.embed` machinery.
"""
@testitem "responsive JS fits chrome-aware cells" setup=[AoVTestImports] tags=[:responsive, :regression] begin
    rt = sprint(show, MIME"text/html"(), vega_runtime())
    @test occursin("_fitCorrection", rt)
    @test occursin("Math.max(minCell", rt)
    @test occursin("style.maxWidth", rt)
    @test occursin("_computedWidths", rt)
    @test occursin("_correctedRegime", rt)

    head = join(sprint(show, MIME"text/html"(), n) for n in vega_head())
    @test occursin("overflow-x: auto", head)
    @test occursin("max-width: 100%", head)

    js = AlgebraOfVega.explorer_js()
    @test occursin("window.AoV.embed('explorer-plot'", js)
    @test occursin("_aov: aovHint", js)
    # A non-#id selector cannot address AoV.embed: raw vegaEmbed fallback.
    js_cls = AlgebraOfVega.explorer_js(; plot_selector="div.plot")
    @test occursin("vegaEmbed('div.plot'", js_cls)
    @test !occursin("AoV.embed(", js_cls)
end

"""
Single-view `width: "container"` plots size their own embed element, so they
fill the container on any page — not only pages that load HTMXObjects' shell.

Regression (snag `container-fitted-53476128`): `to_node`'s plot element got its
`width: 100%` only from `class="u-w-full"`, a utility class AoV never defines
(HTMXObjects' `htmxo_utility_styles`). vega-embed makes the element
`display: inline-block`, so on any page without that stylesheet — a bare
`vega_head()` page, a `to_html(to_node(spec))` file, a runtime-only docs embed —
the element shrink-wrapped to 0px and every container-fitted plot rendered 0px
wide (headless Chrome: canvas 0×260; 1068px after the fix). `AoV.embed` now sets
the element's width for container specs itself.
"""
@testitem "container-width specs size their embed element" setup=[AoVTestImports] tags=[:responsive, :regression] begin
    html(x) = sprint(show, MIME"text/html"(), x)
    spec = data((; x=[1.0, 2.0], y=[3.0, 4.0], g=["a", "b"])) *
        mapping(:x, :y, color=:g) * visual(Lines)
    @test occursin("\"width\":\"container\"", html(to_node(spec; id="p")))
    @test !occursin("\"width\":\"container\"", html(to_node(spec * config(width=500); id="p")))

    fill = "if (spec.width === 'container' && el) el.style.width = '100%';"
    @test occursin(fill, html(vega_runtime()))
    # The standalone page carries no HTMXObjects stylesheet; the runtime it
    # inlines is what sizes the element.
    page = to_html(to_node(spec; id="p"))
    @test !occursin(".u-w-full", page)
    @test occursin(fill, page)
end

# --- Per-column Y scales (snag `mixed-log-and-li-a69d2f23`) -------------------

"""
`scales(Y=(; scale=Dict(...)))` keyed by column-facet VALUE re-lowers a multi-layer
faceted spec into an `hconcat` of one facet view per column, each with its own Y
scale type. This is the only Vega-Lite shape that can vary the scale TYPE per
facet column (the facet operator shares one encoding across columns).
"""
@testitem "per-column Y scales lower to hconcat of per-column facet views" setup=[AoVTestImports] tags=[:translation, :config, :regression] begin
    rows = vcat(
        [Dict("t" => t, "val" => 10.0^t, "lo" => 10.0^t - 1, "hi" => 10.0^t + 1,
              "endpoint" => "Tumor size (mm)", "basis" => "prior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 350.0 + t, "lo" => 340.0 + t, "hi" => 360.0 + t,
              "endpoint" => "QTcF", "basis" => "prior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => t * 10, "lo" => t * 10 - 2, "hi" => t * 10 + 2,
              "endpoint" => "Tumor size (mm)", "basis" => "posterior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 360.0 + t, "lo" => 350.0 + t, "hi" => 370.0 + t,
              "endpoint" => "QTcF", "basis" => "posterior") for t in 0.0:1.0:2.0],
    )
    spec = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * lineribbon() +
           data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter)
    full = spec * config(facet=(; linkyaxes=:none)) *
           config(scales=scales(Y=(; scale=Dict("Tumor size (mm)" => log10))))
    vl = to_vegalite(full)

    @test haskey(vl, "hconcat")
    children = vl["hconcat"]
    @test length(children) == 2  # one view per column value
    @test haskey(vl, "data")     # data stays hoisted/shared at the top
    @test vl["_aov"]["nFacetCols"] == 2

    ytype(ch) = begin
        scales = [get(get(l["encoding"]["y"], "scale", Dict()), "type", "linear")
                  for l in ch["spec"]["layer"]
                  if haskey(get(l, "encoding", Dict()), "y")]
        unique(scales)
    end
    filters = [ch["transform"][1]["filter"] for ch in children]
    @test any(occursin("Tumor size (mm)", f) for f in filters)
    @test any(occursin("QTcF", f) for f in filters)
    for ch in children
        occursin("Tumor size (mm)", ch["transform"][1]["filter"]) && (@test ytype(ch) == ["log"])
        occursin("QTcF", ch["transform"][1]["filter"]) && (@test ytype(ch) == ["linear"])
        # the row facet moves into each view
        @test ch["facet"]["row"]["field"] == "basis"
        # child-level column filter + per-sublayer __src filters coexist
        @test length(ch["transform"]) >= 1
    end
    # row headers repeat per column — only the first view keeps them
    @test haskey(children[1]["facet"]["row"], "header") == false ||
        children[1]["facet"]["row"]["header"] !== nothing
    @test children[2]["facet"]["row"]["header"] === nothing
end

@testitem "per-column Y scales: sort order, positional form, single-layer col=" setup=[AoVTestImports] tags=[:translation, :config] begin
    rows = vcat(
        [Dict("t" => t, "val" => 10.0^t, "endpoint" => "Tumor", "basis" => "prior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 350.0 + t, "endpoint" => "QTcF", "basis" => "prior") for t in 0.0:1.0:2.0],
    )
    sc = scales(Y=(; scale=Dict("Tumor" => log10)), Col=(; categories=["QTcF", "Tumor"]))

    # explicit Col categories drive the hconcat child order
    spec = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter) *
           config(facet=(; linkyaxes=:none)) * config(scales=sc)
    vl = to_vegalite(spec)
    @test occursin("'QTcF'", vl["hconcat"][1]["transform"][1]["filter"])
    @test occursin("'Tumor'", vl["hconcat"][2]["transform"][1]["filter"])

    # second-positional Scales form applies the identical lowering
    spec_b = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter) *
             config(facet=(; linkyaxes=:none))
    vl_b = to_vegalite(spec_b, scales(Y=(; scale=Dict("Tumor" => log10))))
    @test haskey(vl_b, "hconcat")
    tumor_b = only(ch for ch in vl_b["hconcat"] if occursin("'Tumor'", ch["transform"][1]["filter"]))
    @test get(tumor_b["spec"]["layer"][1]["encoding"]["y"]["scale"], "type", "linear") == "log"

    # single-layer col= (encoding-level facet) normalizes into the operator form
    spec_c = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter) *
             config(facet=(; linkyaxes=:none)) *
             config(scales=scales(Y=(; scale=Dict("Tumor" => log10))))
    vl_c = to_vegalite(spec_c)
    @test haskey(vl_c, "hconcat")
    @test length(vl_c["hconcat"]) == 2
    tumor_c = only(ch for ch in vl_c["hconcat"] if occursin("'Tumor'", ch["transform"][1]["filter"]))
    y2 = tumor_c["spec"]["layer"][1]["encoding"]["y"]
    @test get(get(y2, "scale", Dict()), "type", "linear") == "log"
end

@testitem "per-panel Y scales fail loudly on unsupported shapes" setup=[AoVTestImports] tags=[:translation, :config] begin
    rows = (t=[0.0, 1.0], val=[1.0, 2.0], endpoint=["a", "b"], basis=["p", "q"])
    colsc = scales(Y=(; scale=Dict("a" => log10)))

    # non-faceted spec: no facet to key panels by — refuse instead of guessing
    spec1 = data(rows) * mapping(:t, :val) * visual(Scatter) * config(scales=colsc)
    @test_throws ArgumentError to_vegalite(spec1)

    # wrapped `layout=` facet: keyed by the wrap values since 0.2.73
    # (test/per_wrap_y.jl); a key no panel has does nothing.
    spec3 = data(rows) * mapping(:t, :val; layout=:basis) * visual(Scatter) * config(scales=colsc)
    @test haskey(to_vegalite(spec3), "concat")

    # row-only facet: keyed by the row values since 0.2.69 (test/per_row_y.jl);
    # a key no row has does nothing, as for columns.
    spec2 = data(rows) * mapping(:t, :val; row=:basis) * visual(Scatter) * config(scales=colsc)
    @test haskey(to_vegalite(spec2), "vconcat")
end

"""
With `col=` but no `row=`, each hconcat child facets its one filtered column
value through a headerless column facet, so it is a facet view like the
row×column children. Before, every child was a `spec` with no `facet` beside
it, which Vega-Lite rejects as an invalid specification, so the figure never
embedded.
"""
@testitem "per-column Y scales with col= but no row= emit valid hconcat children" setup=[AoVTestImports] tags=[:translation, :config, :auto_remap, :regression] begin
    pts = (; x=[1.0, 2, 3, 1, 2, 3], y=[1.5, 2.5, 2.5, 1.0, 2.0, 3.5],
           g=["a", "b", "a", "b", "a", "b"], p=repeat(["P1", "P2"], inner=3))
    ysc = scales(Y=(; scale=Dict("P1" => log10)))
    unlink = config(facet=(; linkyaxes=:none))
    # Vega-Lite accepts a `spec` only beside a `facet` operator.
    spec_without_facet(d) = d isa AbstractDict ?
        (haskey(d, "spec") && !haskey(d, "facet")) || any(spec_without_facet, values(d)) :
        d isa AbstractVector && any(spec_without_facet, d)
    ytypes(ch) = unique(get(get(l["encoding"]["y"], "scale", Dict()), "type", "linear")
                        for l in ch["spec"]["layer"] if haskey(get(l, "encoding", Dict()), "y"))
    function check_children(vl; unlinked)
        children = vl["hconcat"]
        @test length(children) == 2
        @test !spec_without_facet(vl)
        for ch in children
            @test collect(keys(ch["facet"])) == ["column"]
            @test ch["facet"]["column"]["field"] == "p"
            @test ch["facet"]["column"]["header"] === nothing
            # the facet-level resolve keeps its meaning inside the facet view
            @test get(ch, "resolve", nothing) ==
                  (unlinked ? Dict("scale" => Dict("y" => "independent")) : nothing)
        end
        @test [ch["transform"][1]["filter"] for ch in children] ==
              ["datum.p === 'P1'", "datum.p === 'P2'"]
        @test ytypes(children[1]) == ["log"]
        @test ytypes(children[2]) == ["linear"]
    end

    # Single-layer (encoding-level facet) and `+`-layered (operator facet),
    # with linked and unlinked y axes.
    single = data(pts) * mapping(:x, :y; col=:p, color=:g) * visual(Scatter)
    layered = data(pts) * mapping(:x, :y; col=:p) * visual(Lines) +
              data(pts) * mapping(:x, :y; col=:p, color=:g) * visual(Scatter)
    for spec in (single, layered), unlinked in (false, true)
        base = unlinked ? spec * unlink : spec
        vl = to_vegalite(base * config(scales=ysc))
        check_children(vl; unlinked)
        @test [ch["title"]["text"] for ch in vl["hconcat"]] == ["P1", "P2"]
        @test vl["title"]["text"] == "p"
        @test haskey(vl, "data")
        @test vl["_aov"]["nFacetCols"] == 2
        # the second-positional Scales form lowers identically
        @test to_vegalite(base, ysc) == vl
    end

    # The column field still partitions the figure, so a layer without it is
    # broadcast across every column, as in the facet form.
    vl = to_vegalite(layered * config(scales=ysc))
    @test "p" in AlgebraOfVega._facet_fields(vl)
    @test AlgebraOfVega.plot_size(vl).width > AlgebraOfVega.plot_size(vl["hconcat"][1]).width

    # The channel picker re-lowers to the same valid shape.
    _, _, rvl = AlgebraOfVega._auto_remap_parts("percol-col-only", layered * unlink * config(scales=ysc);
        dims=["g" => "Group"], fixed=Dict(:column => "p"), pinned=:detail)
    check_children(rvl; unlinked=true)
end

"""
`to_vegalite(spec, scales(...))` re-runs the legend pass after the per-column
lowering, which needs the first pass's `_aovLegend` record on each unit. The
single-layer (encoding-facet) normalization used to copy only mark / encoding /
transform / params into the view, so the record was lost: the re-run could not
clear its first pass, leaving a duplicated `legend_selection` param and a stale
highlight. The same allow-list silently dropped `config(width=, height=)`.
"""
@testitem "per-column Y scales: positional and config Scales forms lower identically" setup=[AoVTestImports] tags=[:translation, :config, :regression] begin
    pts = (; x=[1.0, 2, 3, 1, 2, 3], y=[1.5, 2.5, 2.5, 1.0, 2.0, 3.5],
           g=["a", "b", "a", "b", "a", "b"], p=repeat(["P1", "P2"], inner=3),
           r=repeat(["R1", "R2"], 3))
    ysc = scales(Y=(; scale=Dict("P1" => log10)))
    units(vl) = AlgebraOfVega._legend_units!(Any[], vl)
    legend_params(vl) = [p for info in units(vl) for p in get(info.unit, "params", Any[])
                         if get(p, "bind", nothing) == "legend"]
    for row in (true, false), layered in (false, true), sized in (false, true)
        m = row ? mapping(:x, :y; col=:p, row=:r, color=:g) : mapping(:x, :y; col=:p, color=:g)
        spec = layered ? data(pts) * m * visual(Lines) + data(pts) * m * visual(Scatter) :
               data(pts) * m * visual(Scatter)
        sized && (spec = spec * config(width=90, height=120))
        vl = to_vegalite(spec * config(scales=ysc))
        @test to_vegalite(spec, ysc) == vl
        # one legend-bound selection, owned by one unit, every unit undoable
        @test length(legend_params(vl)) == 1
        @test all(info -> haskey(info.unit, "_aovLegend"), units(vl))
        before = deepcopy(vl)
        AlgebraOfVega._add_auto_legend_interactivity!(vl)
        @test vl == before  # a re-run clears its own pass instead of accumulating
        # per-cell size reaches every column view's inner spec
        for ch in vl["hconcat"]
            @test get(ch["spec"], "width", nothing) == (sized ? 90 : nothing)
            @test get(ch["spec"], "height", nothing) == (sized ? 120 : nothing)
        end
    end
end

"""
With `row=` and `col=`, each hconcat child carries the same headerless column
facet beside its row facet, so the column field stays a declared partition.
Before, row×col children faceted only by row: the cross-source broadcast never
replicated a layer without the column field (a reference `HLines` vanished from
every column), and a picker row-clear left `facet: {}` beside `spec`.
"""
@testitem "per-column Y row×col children keep the column partition" setup=[AoVTestImports] tags=[:translation, :config, :auto_remap, :regression] begin
    pts = (; x=repeat([1.0, 2, 3], 4), y=[1.5, 2.5, 2.5, 1.0, 2.0, 3.5, 2.0, 3.0, 4.0, 1.5, 2.5, 3.0],
           g=repeat(["a", "b"], 6), p=repeat(["P1", "P2"], inner=3, outer=2), r=repeat(["R1", "R2"], inner=6))
    ysc = config(scales=scales(Y=(; scale=Dict("P1" => log10))))
    colcell = Dict("field" => "p", "type" => "nominal", "header" => nothing)
    function check_children(vl)
        children = vl["hconcat"]
        @test length(children) == 2
        for (i, ch) in enumerate(children)
            @test ch["facet"]["column"] == colcell
            @test ch["facet"]["row"]["field"] == "r"
            # only the first view keeps the row header
            @test (get(ch["facet"]["row"], "header", missing) === nothing) == (i > 1)
        end
        @test [ch["transform"][1]["filter"] for ch in children] ==
              ["datum.p === 'P1'", "datum.p === 'P2'"]
    end

    # A reference line without either facet field is broadcast to every
    # (row, column) cell, as in the facet form.
    fig = (data(pts) * mapping(:x, :y; col=:p, row=:r) * visual(Scatter) +
           data((; y0=[2.0])) * mapping(:y0) * visual(HLines)) * ysc
    vl = to_vegalite(fig)
    check_children(vl)
    # Vega-Lite would align a row × column facet's rows (`align: "all"`) where
    # the row-only facet with an independent y left them unaligned, so the
    # children pin the row-only layout; linked y already used `"all"`.
    @test all(ch -> !haskey(ch, "align"), vl["hconcat"])
    uvl = to_vegalite(fig * config(facet=(; linkyaxes=:none)))
    check_children(uvl)
    @test [ch["align"] for ch in uvl["hconcat"]] == ["none", "none"]
    @test issubset(["r", "p"], AlgebraOfVega._facet_fields(vl))
    AlgebraOfVega._broadcast_cross_source_layers!(vl)
    refs = [v for v in vl["data"]["values"] if haskey(v, "y0")]
    @test sort([(v["r"], v["p"]) for v in refs]) ==
          [("R1", "P1"), ("R1", "P2"), ("R2", "P1"), ("R2", "P2")]

    # The channel picker lowers an authored row facet to the same shape, and
    # removing the row facet (what the runtime's row-clear does to each child)
    # leaves the valid col-only child.
    layered = data(pts) * mapping(:x, :y; col=:p, row=:r) * visual(Lines) +
              data(pts) * mapping(:x, :y; col=:p, row=:r) * visual(Scatter)
    _, _, rvl = AlgebraOfVega._auto_remap_parts("percol-rowcol", layered * ysc;
        dims=["g" => "Group", "r" => "Run"], fixed=Dict(:column => "p"), pinned=:detail, row="r")
    check_children(rvl)
    for ch in rvl["hconcat"]
        delete!(ch["facet"], "row")
        @test ch["facet"] == Dict("column" => colcell)
    end
end

@testitem "per-column Y scales survive auto_remap" setup=[AoVTestImports] tags=[:auto_remap, :translation, :regression] begin
    rows = vcat(
        [Dict("t" => t, "val" => 10.0^t, "lo" => 10.0^t - 1, "hi" => 10.0^t + 1,
              "endpoint" => "Tumor size (mm)", "basis" => "prior", "source" => "pred") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 350.0 + t, "lo" => 340.0 + t, "hi" => 360.0 + t,
              "endpoint" => "QTcF", "basis" => "prior", "source" => "pred") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 10.0^t, "lo" => 10.0^t - 1, "hi" => 10.0^t + 1,
              "endpoint" => "Tumor size (mm)", "basis" => "prior", "source" => "obs") for t in 0.0:2.0:2.0],
        [Dict("t" => t, "val" => 350.0 + t, "lo" => 340.0 + t, "hi" => 360.0 + t,
              "endpoint" => "QTcF", "basis" => "prior", "source" => "obs") for t in 0.0:2.0:2.0],
    )
    spec = data(rows) * mapping(:t, :val; color=:source, row=:basis, col=:endpoint) * lineribbon() +
           data(filter(r -> r["source"] == "obs", collect(rows))) *
           mapping(:t, :val; color=:source, row=:basis, col=:endpoint) * visual(Scatter)
    full = spec * config(facet=(; linkyaxes=:none)) *
           config(scales=scales(Y=(; scale=Dict("Tumor size (mm)" => log10))))

    controls, plot, vl = AlgebraOfVega._auto_remap_parts("ppc-col-test", full;
        dims=["source" => "Source", "basis" => "Prediction basis"],
        fixed=Dict(:column => "endpoint"),
        pinned=:row)

    @test haskey(vl, "hconcat")
    @test length(vl["hconcat"]) == 2
    ytype(ch) = unique([get(get(l["encoding"]["y"], "scale", Dict()), "type", "linear")
                        for l in ch["spec"]["layer"] if haskey(get(l, "encoding", Dict()), "y")])
    @test [ytype(ch) == ["log"] for ch in vl["hconcat"]] == [true, false] ||
          [ytype(ch) == ["log"] for ch in vl["hconcat"]] == [false, true]
    @test any(ytype(ch) == ["linear"] for ch in vl["hconcat"])

    # the independent-resolve scrubber must not treat the concat as unfaceted
    resolve_before = get(vl["hconcat"][1], "resolve", nothing)
    AlgebraOfVega._scrub_independent_resolve_if_unfaceted!(vl)
    @test get(vl["hconcat"][1], "resolve", nothing) == resolve_before

    # both controls and plot node render
    @test !isempty(sprint(show, MIME("text/html"), controls))
    @test !isempty(sprint(show, MIME("text/html"), plot))
end

@testitem "plot_size measures per-column concat" setup=[AoVTestImports] tags=[:plot_size, :translation] begin
    rows = vcat(
        [Dict("t" => t, "val" => 10.0^t, "endpoint" => "Tumor", "basis" => "prior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 350.0 + t, "endpoint" => "QTcF", "basis" => "prior") for t in 0.0:1.0:2.0],
    )
    spec = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * lineribbon() *
           config(facet=(; linkyaxes=:none), height=200) *
           config(scales=scales(Y=(; scale=Dict("Tumor" => log10))))
    vl = to_vegalite(spec)
    sz = AlgebraOfVega.plot_size(vl)
    # two children side by side must be wider than one child's height-sized figure
    @test sz.width > sz.height
    single = AlgebraOfVega.plot_size(vl["hconcat"][1])
    # the figure is one child tall plus the concat's own column-field title
    # band (each labeled child already prices its own title band inside
    # `single`, so the delta is exactly one title overhead, not zero or two)
    @test sz.height ≈ single.height + AlgebraOfVega._SIZE_TITLE_OVERHEAD
end

@testitem "unknown positional-axis scale option warns" setup=[AoVTestImports] tags=[:translation, :config] begin
    df = (; x=[1.0, 2.0], y=[3.0, 4.0])
    # a misplaced Col inside the Y NamedTuple must not be silently swallowed
    spec = data(df) * mapping(:x, :y) * visual(Scatter) *
           config(scales=scales(Y=(; scale=log10, Col=(; categories=["a", "b"]))))
    vl = (@test_logs (:warn, r"unknown `Y` scale option `Col`") match_mode=:any to_vegalite(spec))
    @test vl["encoding"]["y"]["scale"]["type"] == "log"
end

"""
Per-column Y lowering must keep the facet form's column chrome: every hconcat
child carries its column VALUE as a facet-header-styled title, and the column
field title sits once on the concat. Only the Y scale type may differ between
the two forms (snag `per-column-y-sca-894ada18`).
"""
@testitem "per-column Y scales label each child with its column value" setup=[AoVTestImports] tags=[:translation, :config, :regression] begin
    rows = vcat(
        [Dict("t" => t, "val" => 10.0^t, "endpoint" => "Tumor size (mm)", "basis" => "prior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 350.0 + t, "endpoint" => "QTcF", "basis" => "prior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 10.0^t, "endpoint" => "Tumor size (mm)", "basis" => "posterior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 360.0 + t, "endpoint" => "QTcF", "basis" => "posterior") for t in 0.0:1.0:2.0],
    )
    spec = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * lineribbon() +
           data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter)
    colysc = config(scales=scales(Y=(; scale=Dict("Tumor size (mm)" => log10))))
    vl = to_vegalite(spec * config(facet=(; linkyaxes=:none)) * colysc)

    @test haskey(vl, "hconcat")
    children = vl["hconcat"]
    @test length(children) == 2
    # every child — listed-scale or plain-linear — names its own column, in
    # facet-header label styling (AoV's 12 px regular header labels, _TYPE_DEFAULTS)
    seen = Set{String}()
    for ch in children
        @test haskey(ch, "title")
        title = ch["title"]
        @test title isa Dict
        @test title["fontSize"] == 12
        @test title["fontWeight"] == "normal"
        push!(seen, title["text"])
        # the title names the same column the child's filter selects
        @test occursin(title["text"], ch["transform"][1]["filter"])
    end
    @test seen == Set(["Tumor size (mm)", "QTcF"])
    # the column field title sits once on the concat (AoV's 12 px header title,
    # bold as VL facet header titles)
    @test vl["title"] isa Dict
    @test vl["title"]["text"] == "endpoint"
    @test vl["title"]["fontSize"] == 12
    @test vl["title"]["fontWeight"] == "bold"

    # an explicit figure title is never clobbered: the field title rides as subtitle
    vl_t = to_vegalite(spec * config(title="PPC by endpoint", facet=(; linkyaxes=:none)) * colysc)
    @test vl_t["title"]["text"] == "PPC by endpoint"
    @test vl_t["title"]["subtitle"] == "endpoint"
    # ... and an explicit subtitle wins over the derived field title
    vl_s = to_vegalite(spec *
                       config(title=Dict("text" => "PPC", "subtitle" => "mine"), facet=(; linkyaxes=:none)) * colysc)
    @test vl_s["title"]["subtitle"] == "mine"
    # ... including an explicit null subtitle, which stays respected
    vl_sn = to_vegalite(spec *
                        config(title=Dict("text" => "PPC", "subtitle" => nothing), facet=(; linkyaxes=:none)) * colysc)
    @test vl_sn["title"]["text"] == "PPC"
    @test vl_sn["title"]["subtitle"] === nothing

    # numeric column values render JS-style ("20", not "20.0")
    nrows = vcat(
        [Dict("t" => t, "val" => t, "dose" => 5, "basis" => "prior") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 10t, "dose" => 20.0, "basis" => "prior") for t in 0.0:1.0:2.0],
    )
    nspec = data(nrows) * mapping(:t, :val; row=:basis, col=:dose) * visual(Scatter) +
            data(nrows) * mapping(:t, :val; row=:basis, col=:dose) * visual(Lines)
    nvl = to_vegalite(nspec * config(facet=(; linkyaxes=:none)) *
                      config(scales=scales(Y=(; scale=Dict(5 => log10)))))
    @test Set(ch["title"]["text"] for ch in nvl["hconcat"]) == Set(["5", "20"])
end

@testitem "per-column Y scales honor column header config" setup=[AoVTestImports] tags=[:translation, :config, :regression] begin
    rows = vcat(
        [Dict("t" => t, "val" => 10.0^t, "endpoint" => "Tumor") for t in 0.0:1.0:2.0],
        [Dict("t" => t, "val" => 350.0 + t, "endpoint" => "QTcF") for t in 0.0:1.0:2.0],
    )
    spec = data(rows) * mapping(:t, :val; col=:endpoint) * visual(Scatter) +
           data(rows) * mapping(:t, :val; col=:endpoint) * visual(Lines)
    ysc = config(scales=scales(Y=(; scale=Dict("Tumor" => log10))))
    lowered(col_override) = to_vegalite(spec * config(facet=(; linkyaxes=:none)) *
                                        config(encoding=Dict("column" => col_override)) * ysc)

    # header label settings map onto each child title; unset props keep defaults
    vl = lowered(Dict("header" => Dict("labelFontSize" => 14, "labelColor" => "red")))
    @test length(vl["hconcat"]) == 2
    for ch in vl["hconcat"]
        @test ch["title"]["fontSize"] == 14
        @test ch["title"]["color"] == "red"
        @test ch["title"]["fontWeight"] == "normal"
    end

    # an explicit header title overrides the field title on the concat
    @test lowered(Dict("header" => Dict("title" => "Endpoint")))["title"]["text"] == "Endpoint"

    # header title null suppresses the concat field title only
    vl_nt = lowered(Dict("header" => Dict("title" => nothing)))
    @test !haskey(vl_nt, "title")
    @test all(haskey(ch, "title") for ch in vl_nt["hconcat"])

    # labels:false suppresses the child titles only
    vl_nl = lowered(Dict("header" => Dict("labels" => false)))
    @test all(!haskey(ch, "title") for ch in vl_nl["hconcat"])
    @test vl_nl["title"]["text"] == "endpoint"

    # header:null suppresses both
    vl_nh = lowered(Dict("header" => nothing))
    @test all(!haskey(ch, "title") for ch in vl_nh["hconcat"])
    @test !haskey(vl_nh, "title")

    # channel title:null suppresses the concat field title only
    vl_ct = lowered(Dict("title" => nothing))
    @test !haskey(vl_ct, "title")
    @test all(haskey(ch, "title") for ch in vl_ct["hconcat"])

    # a relabeled column field heads the concat under its label
    lspec = data(rows) * mapping(:t, :val; col=:endpoint => "Study endpoint") * visual(Scatter) +
            data(rows) * mapping(:t, :val; col=:endpoint => "Study endpoint") * visual(Lines)
    vl_lab = to_vegalite(lspec * config(facet=(; linkyaxes=:none)) * ysc)
    @test vl_lab["title"]["text"] == "Study endpoint"

    # font_scale flows through: sizes consult config.header like real headers
    vl_fs = to_vegalite(spec * config(facet=(; linkyaxes=:none), font_scale=2) * ysc)
    # (AoV's default header sizes, 12 px labels and titles, scaled: _TYPE_DEFAULTS)
    @test vl_fs["hconcat"][1]["title"]["fontSize"] == 24
    @test vl_fs["title"]["fontSize"] == 24
end

"""
Facet sorts arriving via `scales()` densify sparse row×column grids.

Vega-Lite positionally mis-binds panels when a facet channel carries an
explicit `sort` array and the cross-product is sparse. AoV's densifier
(`_densify_facet_sort!`, `1bd60c6`) originally ran only inside the
`Layer`/`Layers` lowering — but sorts from `scales(Row/Col/Layout=categories)`
(and raw `encoding.sort` overrides) are applied AFTER, in the `VegaSpec`
config layer, so a sparse grid still met the sort (snag
`facet-column-sor-9904da1f`, fixed by re-running the densifier after config).
The re-run's fillers nulled their measures — but Vega-Lite hoists the
invalid-value filter above the facet in single-layer specs, so null-measure
fillers never reach faceting and fix nothing at render time (snag
`facet-densify-fi-62fd2dbf`). Pads now keep VALID, in-distribution measures
and their marks are suppressed instead (`opacity`/`size`/`strokeWidth`
zero-conditions on filter-less units, plus a `detail` carry-through on
composite marks). The guarded block at the end renders the emitted spec with
vl-convert when available and asserts mark→cell binding geometrically — the
values-array assertions alone cannot catch a mis-binding.
"""
@testitem "facet sorts from scales() densify sparse grids" setup=[AoVTestImports] tags=[:translation, :config, :regression] begin
    using JSON
    # Sparse diagonal 2×2: (L1,size) and (L2,ratio) present; the other two cells empty.
    tbl = (x=[1.0, 2.0], y=[10.0, 0.5], lesion=["L1", "L2"],
           source=["Tumor size (mm)", "Tumor size change from baseline (ratio)"])
    cats = ["Tumor size (mm)", "Tumor size change from baseline (ratio)"]
    full_cells = Set(((r, c) for r in ["L1", "L2"] for c in cats))
    base = data(tbl) * mapping(:x, :y; row=:lesion, col=:source) * visual(Scatter)
    cells(vals) = Set((r["lesion"], r["source"]) for r in vals)
    pads(vals) = [r for r in vals if get(r, "__aov_pad", false) === true]
    PADTEST = "datum.__aov_pad"
    # The pad test is present on the channel (bare-condition form or merged
    # into an array/dict alongside pre-existing conditions).
    function has_pad_cond(enc, ch)
        c = get(enc, ch, nothing)
        c === nothing && return false
        c isa Dict && haskey(c, "condition") || return false
        cur = c["condition"]
        cur isa Dict && return get(cur, "test", nothing) == PADTEST
        cur isa AbstractVector || return false
        return any(x -> x isa Dict && get(x, "test", nothing) == PADTEST, cur)
    end
    issuppressed(enc) = all(ch -> has_pad_cond(enc, ch), ("opacity", "size", "strokeWidth"))

    # 1. config(scales=...) spelling (the reported path): the sort arrives after
    # the inner lowering — the grid must still densify, with VALID pads whose
    # marks are suppressed (single-point columns here, so one pad per combo).
    vl = to_vegalite(base * config(scales=scales(Column=(categories=cats,))))
    @test vl["encoding"]["column"]["sort"] == cats
    @test cells(vl["data"]["values"]) == full_cells
    fp = pads(vl["data"]["values"])
    @test length(fp) == 2
    @test Set((r["lesion"], r["source"]) for r in fp) ==
        Set([("L1", cats[2]), ("L2", cats[1])])
    for r in fp
        @test r["x"] isa Number && r["y"] isa Number  # valid, in-distribution
        @test !haskey(r, "__src")
    end
    @test issuppressed(vl["encoding"])
    @test all(!haskey(r, "__aov_pad") for r in vl["data"]["values"] if r ∉ fp)

    # 2. Second-positional Scales form applies the identical repair.
    vl_b = to_vegalite(base, scales(Column=(categories=cats,)))
    @test cells(vl_b["data"]["values"]) == full_cells
    bp = pads(vl_b["data"]["values"])
    @test length(bp) == 2
    @test all(r["x"] isa Number && r["y"] isa Number for r in bp)

    # 3. sorter() + scales() do not double-fill (the re-run is idempotent).
    srt = data(tbl) * mapping(:x, :y; row=:lesion, col=:source => sorter(cats)) * visual(Scatter)
    vl_c = to_vegalite(srt * config(scales=scales(Column=(categories=cats,))))
    @test length(vl_c["data"]["values"]) == 4

    # 4. Multi-layer operator facet: pads keep every sublayer measure VALID
    # (no nulls anywhere) and carry no `__src`, so `__src`-filtered sublayers
    # drop them while filter-less units suppress them.
    btbl = (x=[1.0, 2.0], median=[10.0, 0.5], q025=[9.0, 0.4], q975=[11.0, 0.6],
            lesion=["L1", "L2"],
            source=["Tumor size (mm)", "Tumor size change from baseline (ratio)"])
    vl_d = to_vegalite(data(btbl) * mapping(:x, :median; row=:lesion, col=:source) *
                       lineribbon(bands=[:q025 => :q975]) *
                       config(scales=scales(Column=(categories=cats,))))
    @test vl_d["facet"]["column"]["sort"] == cats
    @test cells(vl_d["data"]["values"]) == full_cells
    dp = pads(vl_d["data"]["values"])
    @test length(dp) == 2
    for r in dp, mf in ("median", "q025", "q975", "x")
        @test r[mf] isa Number
    end
    @test all(!haskey(r, "__src") for r in dp)
    for sub in vl_d["spec"]["layer"]
        enc = get(sub, "encoding", nothing)
        enc === nothing && continue
        hassrc = any(t -> occursin("__src", string(get(t, "filter", ""))),
                     get(sub, "transform", []))
        if hassrc
            @test !issuppressed(enc)  # untouched: its filter drops pads
        else
            @test issuppressed(enc)
        end
    end

    # 5. Unsorted specs stay sparse — the repair only fires with a sort.
    vl_e = to_vegalite(base)
    @test length(vl_e["data"]["values"]) == 2
    @test isempty(pads(vl_e["data"]["values"]))
    @test !issuppressed(vl_e["encoding"])

    # 6. Null-measure rows neither cover their combo nor invent headers: the
    # (L1,size) null shares its combo with a valid row (covered), (L2,size)
    # and (L1,ratio) are padded, and null-only L3 owns no slot.
    ntbl = (x=[1.0, 2.0, 3.0, 4.0], y=[10.0, nothing, 0.5, nothing],
            lesion=["L1", "L1", "L2", "L3"], source=[cats[1], cats[1], cats[2], cats[1]])
    vl_f = to_vegalite(data(ntbl) * mapping(:x, :y; row=:lesion, col=:source) *
                       visual(Scatter) * config(scales=scales(Column=(categories=cats,))))
    @test vl_f["encoding"]["column"]["sort"] == cats
    nfp = pads(vl_f["data"]["values"])
    @test Set((r["lesion"], r["source"]) for r in nfp) ==
        Set([("L1", cats[2]), ("L2", cats[1])])
    @test all(!("L3" == r["lesion"]) for r in nfp)
    @test count(r -> isnothing(r["y"]), vl_f["data"]["values"]) == 2  # real nulls kept

    # 7. Corner pairs: a column with x/y range pads each missing combo twice
    # (diagonal corners), keeping shared domains bit-identical.
    ctbl = (x=[1.0, 2.0, 3.0, 4.0, 5.0], y=[1.0, 2.0, 3.0, 4.0, 5.0],
            lesion=["L1", "L2", "L1", "L2", "L3"],
            source=[cats[1], cats[1], cats[2], cats[2], cats[1]])
    vl_g = to_vegalite(data(ctbl) * mapping(:x, :y; row=:lesion, col=:source) *
                       visual(Scatter) * config(scales=scales(Column=(categories=cats,))))
    gp = [r for r in pads(vl_g["data"]["values"]) if (r["lesion"], r["source"]) == ("L3", cats[2])]
    @test length(gp) == 2
    @test Set((r["x"], r["y"]) for r in gp) == Set([(3.0, 3.0), (4.0, 4.0)])

    # 8. Boxplot units merge the pad marker into `detail` so it survives the
    # boxplot aggregation (else the pad box renders a visible sliver).
    vl_h = to_vegalite(data(tbl) * mapping(:x, :y; row=:lesion, col=:source) *
                       visual(BoxPlot) * config(scales=scales(Column=(categories=cats,))))
    hp = pads(vl_h["data"]["values"])
    @test length(hp) == 2
    @test issuppressed(vl_h["encoding"])
    det = get(vl_h["encoding"], "detail", nothing)
    detlist = det isa Dict ? Any[det] : det isa AbstractVector ? Any[det...] : Any[]
    @test any(d -> d isa Dict && get(d, "field", nothing) == "__aov_pad", detlist)

    # 8b. A pre-existing `detail` (AoV `group`) is kept as the first group key.
    gtbl = (x=[1.0, 2.0], y=[10.0, 0.5], lesion=["L1", "L2"], grp=["a", "b"],
            source=[cats[1], cats[2]])
    vl_h2 = to_vegalite(data(gtbl) * mapping(:x, :y; row=:lesion, col=:source, group=:grp) *
                        visual(BoxPlot) * config(scales=scales(Column=(categories=cats,))))
    det2 = get(vl_h2["encoding"], "detail", nothing)
    det2list = det2 isa Dict ? Any[det2] : det2 isa AbstractVector ? Any[det2...] : Any[]
    @test any(d -> d isa Dict && get(d, "field", nothing) == "grp", det2list)
    @test any(d -> d isa Dict && get(d, "field", nothing) == "__aov_pad", det2list)

    # 9. A user opacity override survives as the else-branch (pad test merged
    # alongside, never clobbering).
    vl_i = to_vegalite(base * config(scales=scales(Column=(categories=cats,)),
                                     encoding=Dict("opacity" => Dict("value" => 0.5))))
    @test issuppressed(vl_i["encoding"])
    @test vl_i["encoding"]["opacity"]["value"] == 0.5
    # Concretely-typed user condition vectors widen too (the pad test merges
    # first without throwing on the narrow eltype).
    vl_j = to_vegalite(base * config(scales=scales(Column=(categories=cats,)),
                                     encoding=Dict("size" => Dict("condition" => [Dict("test" => "datum.x > 1")],
                                                                  "value" => 30))))
    sc = vl_j["encoding"]["size"]["condition"]
    @test sc isa AbstractVector && length(sc) == 2
    if sc isa AbstractVector && length(sc) == 2
        @test sc[1]["test"] == "datum.__aov_pad"
        @test sc[2] == Dict("test" => "datum.x > 1")
    end

    # 10. Rendered cell geometry (vl-convert when available — never in CI):
    # every real mark binds under its sorted header and every pad mark is
    # invisible. Values-array assertions alone cannot catch a mis-binding.
    vlc = Sys.which("vl-convert")
    if vlc !== nothing
        ver = try
            readchomp(`$vlc --version`)
        catch
            ""
        end
        if startswith(ver, "vl-convert 1.")
            # Minimal SVG scan: accumulate <g transform="translate"> nesting,
            # record aria-labelled paths under `role-mark` groups with their
            # cell origin, opacity, and datum label. No absolute pixels are
            # asserted — cells are ranked, so layout shifts don't churn.
            function svg_marks(svg::String)
                svg = replace(svg, r"<style>.*?</style>"s => "")
                svg = replace(svg, r"<defs>.*?</defs>"s => "")
                out = Tuple{Tuple{Float64,Float64},String,String}[]
                stack = [(x=0.0, y=0.0, marks=false, cell=(0.0, 0.0))]
                for m in eachmatch(r"<(/?)(\w+)([^>]*)>", svg)
                    closing, tag, attrs = m.captures[1], m.captures[2], m.captures[3]
                    if tag == "g" && closing == ""
                        top = stack[end]
                        tm = match(r"translate\(([-\d\.eE]+)[,\s]+([-\d\.eE]+)\)", attrs)
                        dx = tm === nothing ? 0.0 : parse(Float64, tm.captures[1])
                        dy = tm === nothing ? 0.0 : parse(Float64, tm.captures[2])
                        ismarks = occursin("role-mark", attrs)
                        newtop = (x=top.x + dx, y=top.y + dy, marks=top.marks || ismarks,
                                  cell=ismarks ? (top.x + dx, top.y + dy) : top.cell)
                        endswith(attrs, "/") || push!(stack, newtop)
                    elseif tag == "g"
                        length(stack) > 1 && pop!(stack)
                    elseif tag == "path" && stack[end].marks
                        lab = match(r"aria-label=\"([^\"]*)\"", attrs)
                        lab === nothing && continue
                        op = match(r"opacity=\"([^\"]*)\"", attrs)
                        push!(out, (stack[end].cell, op === nothing ? "1" : op.captures[1],
                                    lab.captures[1]))
                    end
                end
                return out
            end
            y_of(lab) = parse(Float64, match(r"y: ([\d\.\-eE]+)", lab).captures[1])
            function check_binding(vlspec, realvals::Dict)
                # realvals: expected y per real cell (:topleft, :bottomright).
                mktempdir() do dir
                    specfile = joinpath(dir, "spec.json")
                    svgfile = joinpath(dir, "out.svg")
                    open(specfile, "w") do io
                        JSON.print(io, vlspec)
                    end
                    run(`$vlc vl2svg -i $specfile -o $svgfile`)
                    marks = svg_marks(read(svgfile, String))
                    xs = sort!(unique!([c[1] for (c, _, _) in marks]))
                    ys = sort!(unique!([c[2] for (c, _, _) in marks]))
                    colidx = Dict(x => i for (i, x) in enumerate(xs))
                    rowidx = Dict(y => i for (i, y) in enumerate(ys))
                    # Expected grid: cols cats[1..2] left-to-right (the sort),
                    # rows L1/L2 top-to-bottom (ascending default = data order).
                    expect = Dict{Tuple{Int,Int},String}(
                        (1, 1) => "real", (2, 1) => "pad",
                        (1, 2) => "pad", (2, 2) => "real")
                    bycell = Dict{Tuple{Int,Int},Vector{Tuple{String,String}}}()
                    for (c, op, lab) in marks
                        k = (colidx[c[1]], rowidx[c[2]])
                        push!(get!(bycell, k, []), (op, lab))
                    end
                    @test sort!(collect(keys(bycell))) ==
                        [(1, 1), (1, 2), (2, 1), (2, 2)]
                    for (k, kind) in expect
                        @test haskey(bycell, k)
                        haskey(bycell, k) || continue
                        if kind == "pad"
                            @test all(op -> op == "0", [op for (op, _) in bycell[k]])
                        else
                            @test all(op -> op != "0", [op for (op, _) in bycell[k]])
                            vs = [y_of(lab) for (_, lab) in bycell[k]]
                            want = k == (1, 1) ? realvals[:topleft] : realvals[:bottomright]
                            @test want in vs
                        end
                    end
                end
            end
            # (L1,size) carries y=10.0 top-left; (L2,ratio) carries y=0.5 bottom-right.
            check_binding(vl, Dict(:topleft => 10.0, :bottomright => 0.5))
            check_binding(vl_h, Dict(:topleft => 10.0, :bottomright => 0.5))
        end
    end
end

"""
Sparse row×column cross-products must not misalign hconcat children: each
child facets only ITS column's rows while children 2..N draw no row headers,
so a column missing a row value used to pack its remaining rows from the top
beside the WRONG labels (snag `per-column-y-sca-ad6baf40`). The lowering now
pads the shared dataset with two fillers per missing (row, column) combo
(diagonal range corners), so every child facets the full row domain and
empty cells render empty.
"""
@testitem "per-column Y scales pad sparse row sets so children stay aligned" setup=[AoVTestImports] tags=[:translation, :config, :regression] begin
    # "bravo" is the ASCENDING-middle row value: without padding, the sparse
    # child's "charlie" rows pack into the "bravo" slot beside the wrong header.
    rows = vcat(
        vec([Dict("t" => t, "val" => 10.0^t, "endpoint" => "Tumor", "basis" => b)
             for b in ["alpha", "charlie"], t in 0.0:1.0:2.0]),
        vec([Dict("t" => t, "val" => 350.0 + t, "endpoint" => "QTcF", "basis" => b)
             for b in ["alpha", "bravo", "charlie"], t in 0.0:1.0:2.0]),
    )
    ysc = config(scales=scales(Y=(; scale=Dict("Tumor" => log10))))
    spec = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * lineribbon() +
           data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter)
    vl = to_vegalite(spec * config(facet=(; linkyaxes=:none)) * ysc)

    @test haskey(vl, "hconcat")
    @test length(vl["hconcat"]) == 2
    vals = vl["data"]["values"]
    pads = [r for r in vals if get(r, "__aov_pad", false) === true]
    real = [r for r in vals if get(r, "__aov_pad", false) !== true]
    # exactly the missing (row, column) combo is padded, nothing else — with
    # TWO pads at the diagonal corners of the column's x/y range, so the
    # pad cells' axes render full top-and-bottom labels (a single-datum
    # domain renders a one-label axis that shrinks row pitch).
    @test length(pads) == 2
    tumor_child = only(ch for ch in vl["hconcat"]
                       if occursin("'Tumor'", ch["transform"][1]["filter"]))
    bounds_enc = tumor_child["spec"]["layer"][end]["encoding"]
    xf, yf = bounds_enc["x"]["field"], bounds_enc["y"]["field"]
    for p in pads
        @test p["basis"] == "bravo"
        @test p["endpoint"] == "Tumor"
        # `__src` REMOVED: every hoisted sublayer filter drops pads, so real
        # pipelines stay pristine. Pads surface only in the hidden bounds
        # sublayer (same x/y fields) and in filter-less units.
        @test !haskey(p, "__src")
        # measures stay VALID: a nulled measure never materializes a cell in
        # single-layer specs, and same-column donors keep the bounds
        # sublayer's shared domains bit-identical.
        @test !any(v -> v === nothing || ismissing(v), values(p))
    end
    samecol = [d for d in real if isequal(d["endpoint"], "Tumor")]
    @test !isempty(samecol)
    # donor clone apart from facet fields, marker, and the spanned x/y
    strip(r) = Dict(k => v for (k, v) in r if k ∉ ("basis", "endpoint", "__src", "__aov_pad", xf, yf))
    @test any(d -> isequal(strip(d), strip(pads[1])), samecol)
    @test isequal(strip(pads[1]), strip(pads[2]))
    # ... and the two pads span the column's x/y range diagonally
    xs = sort!([p[xf] for p in pads])
    ys = sort!([p[yf] for p in pads])
    rxs = sort!([d[xf] for d in samecol if haskey(d, xf)])
    rys = sort!([d[yf] for d in samecol if haskey(d, yf)])
    @test xs == [first(rxs), last(rxs)]
    @test ys == [first(rys), last(rys)]
    @test (pads[1][xf] == first(rxs)) == (pads[1][yf] == first(rys))
    has_pad_cond(enc, ch) = begin
        haskey(enc, ch) || return false
        d = enc[ch]
        d isa Dict || return false
        haskey(d, "condition") || return false
        c = d["condition"]
        conds = c isa AbstractVector ? c : Any[c]
        !isempty(conds) || return false
        first = conds[1]
        first isa Dict && get(first, "test", nothing) == "datum.__aov_pad" &&
            get(first, "value", nothing) == 0
    end
    # baseline sublayer count from the facet form (same pipeline, no hconcat)
    facet_vl = to_vegalite(spec * config(facet=(; linkyaxes=:none)))
    nreal = length(facet_vl["spec"]["layer"])
    @test nreal >= 1
    for ch in vl["hconcat"]
        layers = ch["spec"]["layer"]
        padded = occursin("'Tumor'", ch["transform"][1]["filter"])
        if !padded
            # complete child: exact unpadded shape, zero pad references
            # (snag `per-column-y-pad-0c9e8b2a` — the bounds sublayer used to
            # ride every child and plot real rows visibly).
            @test length(layers) == nreal
            @test !occursin("__aov_pad", sprint(show, ch))
            continue
        end
        # the hidden bounds sublayer: last, point mark, pad-filter transform
        # (real rows never reach it) + unconditional value-0 opacity
        # (condition-only would fall back to default — the phantom-points
        # bug), no tooltip (hovering it shows nothing).
        @test length(layers) == nreal + 1
        @test layers[end]["mark"]["type"] == "point"
        @test has_pad_cond(layers[end]["encoding"], "opacity")
        @test layers[end]["encoding"]["opacity"]["value"] == 0
        @test any(occursin("__aov_pad", get(t, "filter", ""))
                  for t in get(layers[end], "transform", []))
        @test !haskey(layers[end]["encoding"], "size")
        @test !haskey(layers[end]["encoding"], "tooltip")
        # ... and no real sublayer gained a pad condition or guard: `__src`
        # filters drop pads, so real pipelines are untouched.
        for sl in layers[1:end-1]
            enc = get(sl, "encoding", Dict())
            @test !has_pad_cond(enc, "opacity")
            @test !has_pad_cond(enc, "size")
            @test !has_pad_cond(enc, "strokeWidth")
            for t in get(sl, "transform", [])
                @test !occursin("__aov_pad", get(t, "filter", ""))
            end
        end
    end
    # every child now covers the full row domain under its own column filter
    union_rows = Set(["alpha", "bravo", "charlie"])
    for ch in vl["hconcat"]
        col = occursin("'Tumor'", ch["transform"][1]["filter"]) ? "Tumor" : "QTcF"
        seen = Set(r["basis"] for r in vals if isequal(r["endpoint"], col))
        @test seen == union_rows
        # per-column scale types are unaffected by the padding
        ytypes = unique([get(get(l["encoding"]["y"], "scale", Dict()), "type", "linear")
                         for l in ch["spec"]["layer"] if haskey(get(l, "encoding", Dict()), "y")])
        @test ytypes == (col == "Tumor" ? ["log"] : ["linear"])
    end
    # header suppression on later children is now CORRECT (rows are aligned),
    # so it stays: labels still drawn once, on the first view.
    @test vl["hconcat"][2]["facet"]["row"]["header"] === nothing

    # complete cross-products pad nothing: no fillers, no suppression churn.
    full_rows = vcat(
        vec([Dict("t" => t, "val" => 10.0^t, "endpoint" => "Tumor", "basis" => b)
             for b in ["alpha", "bravo", "charlie"], t in 0.0:1.0:2.0]),
        vec([Dict("t" => t, "val" => 350.0 + t, "endpoint" => "QTcF", "basis" => b)
             for b in ["alpha", "bravo", "charlie"], t in 0.0:1.0:2.0]),
    )
    full_spec = data(full_rows) * mapping(:t, :val; row=:basis, col=:endpoint) * lineribbon() +
                data(full_rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter)
    full_vl = to_vegalite(full_spec * config(facet=(; linkyaxes=:none)) * ysc)
    @test !any(r -> get(r, "__aov_pad", false) === true, full_vl["data"]["values"])
    # no pads, no conditions, no bounds sublayer anywhere in the emitted spec
    @test !occursin("__aov_pad", sprint(show, full_vl))

    # a sort-listed column with NO data at all is skipped: pads need a
    # same-column donor, and the facet form shows no panel for it either.
    ghost_sc = scales(Y=(; scale=Dict("Tumor" => log10)), Col=(; categories=["QTcF", "Tumor", "Ghost"]))
    gvl = to_vegalite(spec * config(facet=(; linkyaxes=:none)) * config(scales=ghost_sc))
    @test length(gvl["hconcat"]) == 3
    @test !any(r -> isequal(get(r, "endpoint", nothing), "Ghost"),
               gvl["data"]["values"])

    # single-layer col= form: pads carry no `__src` (nothing tags them). The
    # filter-less unit suppresses via all three conditions (bounds come from
    # the dummy) — never via a transform guard on the unit itself (unit
    # transforms hoist pre-facet) — and the bounds sublayer rides along for
    # pitch with its own pad filter (safe: it filters per-cell inside the
    # operator-facet child).
    single = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter)
    # explicit column sort + sparse single-layer rows: `_densify_facet_sort!`
    # pads the facet form with NULL-measure fillers first, and those must
    # NOT suppress our pads (Vega-Lite drops nulls before faceting in
    # single-layer specs, so they materialize no cell — presence is
    # validity-aware).
    sortedysc = config(scales=scales(Y=(; scale=Dict("Tumor" => log10)),
                                     Col=(; categories=["QTcF", "Tumor"])))
    dvl = to_vegalite(single * config(facet=(; linkyaxes=:none)) * sortedysc)
    dvals = dvl["data"]["values"]
    dpads = [r for r in dvals if get(r, "__aov_pad", false) === true]
    @test length(dpads) == 2
    @test all(p -> isequal(p["basis"], "bravo") && isequal(p["endpoint"], "Tumor"), dpads)
    # ours valid (on post-merge main the densifier's null fillers coexist as
    # dead rows; presence is validity-aware so they never suppress ours)
    @test all(p -> p["val"] !== nothing && !ismissing(p["val"]), dpads)
    # same mechanism, directly: a RAW null-measure row for the missing combo
    # (equivalent to a densifier filler) must not suppress our pads either.
    nullrows = vcat(rows, [Dict("t" => 1.0, "val" => nothing,
                                "endpoint" => "Tumor", "basis" => "bravo")])
    nullsingle = data(nullrows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter)
    nvl = to_vegalite(nullsingle * config(facet=(; linkyaxes=:none)) * ysc)
    npads = [r for r in nvl["data"]["values"] if get(r, "__aov_pad", false) === true]
    @test length(npads) == 2
    @test all(p -> p["val"] !== nothing && !ismissing(p["val"]), npads)
    svl = to_vegalite(single * config(facet=(; linkyaxes=:none)) * ysc)
    spads = [r for r in svl["data"]["values"] if get(r, "__aov_pad", false) === true]
    @test length(spads) == 2
    @test all(p -> !haskey(p, "__src"), spads)
    svals = svl["data"]["values"]
    sreal = [r for r in svals if get(r, "__aov_pad", false) !== true]
    stumor = [d["t"] for d in sreal if isequal(d["endpoint"], "Tumor")]
    sval = [d["val"] for d in sreal if isequal(d["endpoint"], "Tumor")]
    @test sort!([p["t"] for p in spads]) == [minimum(stumor), maximum(stumor)]
    @test sort!([p["val"] for p in spads]) == [minimum(sval), maximum(sval)]
    for ch in svl["hconcat"]
        slayers = ch["spec"]["layer"]
        if !occursin("'Tumor'", ch["transform"][1]["filter"])
            # complete child: the lone unit, zero pad references.
            @test length(slayers) == 1
            @test !occursin("__aov_pad", sprint(show, ch))
            continue
        end
        @test length(slayers) == 2
        unit = slayers[1]
        uenc = get(unit, "encoding", Dict())
        @test has_pad_cond(uenc, "opacity")
        @test has_pad_cond(uenc, "size")
        @test has_pad_cond(uenc, "strokeWidth")
        # ... and no `detail` carry-through: primitive marks match the raw
        # row directly, so only composite units gain one (snag
        # `hconcat-pads-mis-96d5cb25`).
        @test !haskey(uenc, "detail")
        for t in get(unit, "transform", [])
            @test !occursin("__aov_pad", get(t, "filter", ""))
        end
        @test slayers[end]["mark"]["type"] == "point"
        @test has_pad_cond(slayers[end]["encoding"], "opacity")
        @test slayers[end]["encoding"]["opacity"]["value"] == 0
        @test any(occursin("__aov_pad", get(t, "filter", ""))
                  for t in get(slayers[end], "transform", []))
    end

    # boxplot inner unit (snag `hconcat-pads-mis-96d5cb25`): a boxplot
    # aggregates per group and the aggregate datum keeps only groupby keys
    # plus computed stats, so the bare pad conditions above never match —
    # without a `detail` carry-through the pad box renders a visible sliver
    # in the empty cell. Several reps per group so real boxes aggregate
    # over multiple observations, like the reporter's probe.
    boxrows = vcat(
        vec([Dict("t" => t, "val" => 10.0^t + 0.01 * r, "endpoint" => "Tumor", "basis" => b)
             for b in ["alpha", "charlie"], t in 0.0:1.0:2.0, r in 1:6]),
        vec([Dict("t" => t, "val" => 350.0 + t + r, "endpoint" => "QTcF", "basis" => b)
             for b in ["alpha", "bravo", "charlie"], t in 0.0:1.0:2.0, r in 1:6]),
    )
    boxspec = data(boxrows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(BoxPlot)
    bvl = to_vegalite(boxspec * config(facet=(; linkyaxes=:none)) * ysc)
    bpads = [r for r in bvl["data"]["values"] if get(r, "__aov_pad", false) === true]
    @test length(bpads) == 2
    @test all(p -> isequal(p["basis"], "bravo") && isequal(p["endpoint"], "Tumor"), bpads)
    has_pad_detail(enc) = begin
        haskey(enc, "detail") || return false
        dd = enc["detail"]
        defs = dd isa AbstractVector ? dd : Any[dd]
        any(d -> d isa Dict && get(d, "field", nothing) == "__aov_pad", defs)
    end
    for ch in bvl["hconcat"]
        if !occursin("'Tumor'", ch["transform"][1]["filter"])
            # complete child: exact unpadded shape, zero pad references.
            @test !occursin("__aov_pad", sprint(show, ch))
            continue
        end
        bunit = ch["spec"]["layer"][1]
        @test AlgebraOfVega._mark_type(get(bunit, "mark", nothing)) == "boxplot"
        buenc = get(bunit, "encoding", Dict())
        @test has_pad_cond(buenc, "opacity")
        @test has_pad_cond(buenc, "size")
        @test has_pad_cond(buenc, "strokeWidth")
        @test has_pad_detail(buenc)
    end
    # complete boxplot cross-products pad nothing: no marker anywhere.
    fullboxrows = vcat(
        vec([Dict("t" => t, "val" => 10.0^t + 0.01 * r, "endpoint" => "Tumor", "basis" => b)
             for b in ["alpha", "bravo", "charlie"], t in 0.0:1.0:2.0, r in 1:6]),
        vec([Dict("t" => t, "val" => 350.0 + t + r, "endpoint" => "QTcF", "basis" => b)
             for b in ["alpha", "bravo", "charlie"], t in 0.0:1.0:2.0, r in 1:6]),
    )
    fullbox = data(fullboxrows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(BoxPlot)
    full_bvl = to_vegalite(fullbox * config(facet=(; linkyaxes=:none)) * ysc)
    @test !occursin("__aov_pad", sprint(show, full_bvl))

    # Rendered pad-cell invisibility (vl-convert when available — never in
    # CI): the padded cell's box marks are all hidden (opacity 0) while
    # every other cell keeps visible boxes. Structure assertions above
    # cannot catch a suppression condition that never matches.
    using JSON
    vlc = Sys.which("vl-convert")
    if vlc !== nothing
        ver = try
            readchomp(`$vlc --version`)
        catch
            ""
        end
        if startswith(ver, "vl-convert 1.")
            # Minimal SVG scan (same idiom as the densifier's geometry
            # block): accumulate <g transform="translate"> nesting, record
            # aria-labelled paths under `role-mark` groups with their cell
            # origin and opacity. Only aggregate box rects (whose labels
            # carry the boxplot stats) are recorded — the hidden bounds
            # sublayer's points carry aria-labels too and are not at issue
            # here. Origins are rounded: cells are tens of px apart, so
            # rounding absorbs sub-pixel cross-child wobble.
            function svg_box_marks(svg::String)
                svg = replace(svg, r"<style>.*?</style>"s => "")
                svg = replace(svg, r"<defs>.*?</defs>"s => "")
                out = Tuple{Tuple{Int,Int},String}[]
                stack = [(x=0.0, y=0.0, marks=false, cell=(0.0, 0.0))]
                for m in eachmatch(r"<(/?)(\w+)([^>]*)>", svg)
                    closing, tag, attrs = m.captures[1], m.captures[2], m.captures[3]
                    if tag == "g" && closing == ""
                        top = stack[end]
                        tm = match(r"translate\(([\-\d\.eE]+)[,\s]+([\-\d\.eE]+)\)", attrs)
                        dx = tm === nothing ? 0.0 : parse(Float64, tm.captures[1])
                        dy = tm === nothing ? 0.0 : parse(Float64, tm.captures[2])
                        ismarks = occursin("role-mark", attrs)
                        newtop = (x=top.x + dx, y=top.y + dy, marks=top.marks || ismarks,
                                  cell=ismarks ? (top.x + dx, top.y + dy) : top.cell)
                        endswith(attrs, "/") || push!(stack, newtop)
                    elseif tag == "g"
                        length(stack) > 1 && pop!(stack)
                    elseif tag == "path" && stack[end].marks
                        lab = match(r"aria-label=\"([^\"]*)\"", attrs)
                        lab === nothing && continue
                        occursin("Median of val", lab.captures[1]) || continue
                        op = match(r"opacity=\"([^\"]*)\"", attrs)
                        cell = stack[end].cell
                        push!(out, ((round(Int, cell[1]), round(Int, cell[2])),
                                      op === nothing ? "1" : op.captures[1]))
                    end
                end
                return out
            end
            mktempdir() do dir
                specfile = joinpath(dir, "spec.json")
                svgfile = joinpath(dir, "out.svg")
                open(specfile, "w") do io
                    JSON.print(io, bvl)
                end
                run(`$vlc vl2svg -i $specfile -o $svgfile`)
                marks = svg_box_marks(read(svgfile, String))
                # 17 box marks in 6 cells: 5 real cells × 3 t-groups plus
                # the padded cell's 2 pad groups.
                @test length(marks) == 17
                bycell = Dict{Tuple{Int,Int},Vector{String}}()
                for (c, op) in marks
                    push!(get!(bycell, c, String[]), op)
                end
                @test length(bycell) == 6
                hidden = [ops for ops in values(bycell) if all(==("0"), ops)]
                @test length(hidden) == 1
                @test length(hidden[1]) == 2
                for ops in values(bycell)
                    all(==("0"), ops) && continue
                    @test all(!=("0"), ops)
                end
            end
        end
    end
end

"""
The hidden pad bounds sublayer must draw NOTHING (snag `per-column-y-pad-0c9e8b2a`):
`21b86b0` mounted it on EVERY hconcat child with a condition-only opacity and no
transform, so it plotted every real row at default opacity — phantom points in
complete columns that needed no padding. It now restricts its data to pad rows,
hides every mark unconditionally, and rides only padded children.
"""
@testitem "pad bounds sublayer draws nothing and rides only padded children" setup=[AoVTestImports] tags=[:translation, :config, :regression] begin
    rows = vcat(
        vec([Dict("t" => t, "val" => 10.0^t, "endpoint" => "Tumor", "basis" => b)
             for b in ["alpha", "charlie"], t in 0.0:1.0:2.0]),
        vec([Dict("t" => t, "val" => 350.0 + t, "endpoint" => "QTcF", "basis" => b)
             for b in ["alpha", "bravo", "charlie"], t in 0.0:1.0:2.0]),
    )
    ysc = config(scales=scales(Y=(; scale=Dict("Tumor" => log10))))
    colof(ch) = occursin("'Tumor'", ch["transform"][1]["filter"]) ? "Tumor" : "QTcF"
    padfiltered(sl) = any(occursin("__aov_pad", get(t, "filter", ""))
                          for t in get(sl, "transform", []))

    # --- multi-layer: every mark's data is restricted; the bounds layer is invisible ---
    spec = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * lineribbon() +
           data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter)
    vl = to_vegalite(spec * config(facet=(; linkyaxes=:none)) * ysc)
    facet_vl = to_vegalite(spec * config(facet=(; linkyaxes=:none)))
    nreal = length(facet_vl["spec"]["layer"])
    for ch in vl["hconcat"]
        layers = ch["spec"]["layer"]
        if colof(ch) != "Tumor"
            # complete child: exact unpadded shape — the phantom-points fix.
            @test length(layers) == nreal
            @test !occursin("__aov_pad", sprint(show, ch))
            continue
        end
        @test length(layers) == nreal + 1
        bounds = layers[end]
        @test bounds["mark"]["type"] == "point"
        # pad rows only, hidden unconditionally (a condition-only opacity
        # falls back to the default for real rows — the reported bug).
        @test padfiltered(bounds)
        @test bounds["encoding"]["opacity"]["value"] == 0
        # no mark without a `__src`/pad filter exists in a padded child:
        # real pipelines filter by `__src`, the bounds layer by pad.
        for sl in layers
            srcfiltered = any(occursin("__src", get(t, "filter", ""))
                              for t in get(sl, "transform", []))
            @test srcfiltered || padfiltered(sl)
        end
    end

    # --- single-layer: the filter-less unit shows real rows (correct) while the
    # bounds layer stays filtered + invisible; complete children stay pristine ---
    single = data(rows) * mapping(:t, :val; row=:basis, col=:endpoint) * visual(Scatter)
    svl = to_vegalite(single * config(facet=(; linkyaxes=:none)) * ysc)
    for ch in svl["hconcat"]
        layers = ch["spec"]["layer"]
        if colof(ch) != "Tumor"
            @test length(layers) == 1
            @test !occursin("__aov_pad", sprint(show, ch))
            continue
        end
        @test length(layers) == 2
        @test padfiltered(layers[end])
        @test layers[end]["encoding"]["opacity"]["value"] == 0
    end
end

@testitem "pad condition merge preserves existing channel content" setup=[AoVTestImports] tags=[:translation, :config] begin
    merge!(d, ch="opacity") = (AlgebraOfVega._merge_pad_condition!(d, ch); d["opacity"])
    # missing channel: bare condition (falls back to mark/default for real rows)
    @test merge!(Dict{String,Any}()) == Dict{String,Any}(
        "condition" => Dict{String,Any}("test" => "datum.__aov_pad", "value" => 0))
    # shorthand value: kept as the else-branch
    @test merge!(Dict{String,Any}("opacity" => 0.5)) == Dict{String,Any}(
        "value" => 0.5,
        "condition" => Dict{String,Any}("test" => "datum.__aov_pad", "value" => 0))
    # existing Dict without condition: condition added, rest preserved
    m = merge!(Dict{String,Any}("opacity" => Dict{String,Any}("field" => "v", "type" => "quantitative")))
    @test m["field"] == "v"
    @test m["condition"]["value"] == 0
    # single existing condition: demoted behind the pad test (pad first)
    m2 = merge!(Dict{String,Any}("opacity" => Dict{String,Any}(
        "condition" => Dict{String,Any}("param" => "sel", "value" => 1), "value" => 0.2)))
    @test m2["condition"][1]["test"] == "datum.__aov_pad"
    @test m2["condition"][2] == Dict{String,Any}("param" => "sel", "value" => 1)
    @test m2["value"] == 0.2
    # existing condition array: pad test prepended, idempotent on re-merge
    enc = Dict{String,Any}("opacity" => Dict{String,Any}(
        "condition" => Any[Dict{String,Any}("param" => "sel", "value" => 1)]))
    AlgebraOfVega._merge_pad_condition!(enc, "opacity")
    AlgebraOfVega._merge_pad_condition!(enc, "opacity")
    @test length(enc["opacity"]["condition"]) == 2
    @test enc["opacity"]["condition"][1]["test"] == "datum.__aov_pad"
end

@testitem "pad detail carry-through preserves existing detail content" setup=[AoVTestImports] tags=[:translation, :config] begin
    carry!(d) = (AlgebraOfVega._merge_pad_detail!(d); d["detail"])
    paddef = Dict{String,Any}("field" => "__aov_pad", "type" => "nominal")
    # missing detail: bare pad def
    @test carry!(Dict{String,Any}()) == paddef
    # existing Dict def: kept as the first group key
    m = carry!(Dict{String,Any}("detail" => Dict{String,Any}("field" => "g", "type" => "nominal")))
    @test m == Any[Dict{String,Any}("field" => "g", "type" => "nominal"), paddef]
    # shorthand field name: kept as the first group key
    m = carry!(Dict{String,Any}("detail" => "g"))
    @test m == Any[Dict{String,Any}("field" => "g"), paddef]
    # existing vector: pad def appended, idempotent on re-carry
    enc = Dict{String,Any}("detail" => Any[Dict{String,Any}("field" => "g")])
    AlgebraOfVega._merge_pad_detail!(enc)
    AlgebraOfVega._merge_pad_detail!(enc)
    @test length(enc["detail"]) == 2
    @test enc["detail"][2] == paddef
    # concretely-typed user vector: widened before pushing (else MethodError)
    enc = Dict{String,Any}("detail" => [Dict("field" => "g")])
    AlgebraOfVega._merge_pad_detail!(enc)
    @test enc["detail"] isa Vector{Any}
    @test length(enc["detail"]) == 2
    # an existing pad def is left alone
    enc = Dict{String,Any}("detail" => deepcopy(paddef))
    AlgebraOfVega._merge_pad_detail!(enc)
    @test enc["detail"] == paddef
    enc = Dict{String,Any}("detail" => Any[Dict{String,Any}("field" => "g"), deepcopy(paddef)])
    AlgebraOfVega._merge_pad_detail!(enc)
    @test length(enc["detail"]) == 2
end

# --- Offline Vega trio (snag `render-aov-plots-7a1ef498`) --------------------

"""
The Vega/Vega-Lite/Vega-Embed trio is exact-pinned (a CDN-side release inside
a major line used to change rendering with zero repo diff), SRI-hashed, and
vendored byte-identical under `vendor/`. The sha256 table below locks the
vendored bytes; the sha384 check ties the SRI constants to those same bytes,
so a trio bump that forgets either side fails loudly. All three builds are
free of `</script`, so `source=:inline` output stays well-formed HTML.
"""
@testitem "vendored vega trio pins and hashes" setup=[AoVTestImports] tags=[:standalone, :regression] begin
    using SHA, Base64
    V, L, E = AlgebraOfVega.VEGA_VERSION, AlgebraOfVega.VEGALITE_VERSION,
        AlgebraOfVega.VEGA_EMBED_VERSION

    # Exact pins, not major-only.
    for v in (V, L, E)
        @test count(==('.'), v) == 2
    end
    @test occursin(r"^[0-9a-f]{40}$", AlgebraOfVega.VEGALITE_REVISION)
    @test vega_cdn_urls() == [
        "https://cdn.jsdelivr.net/npm/vega@$V",
        "https://cdn.jsdelivr.net/gh/nsiccha/vega-lite@$(AlgebraOfVega.VEGALITE_REVISION)/build/vega-lite.min.js",
        "https://cdn.jsdelivr.net/npm/vega-embed@$E",
    ]
    sris = vega_sri_hashes()
    @test length(sris) == 3
    for s in sris
        @test startswith(s, "sha384-")
    end

    # Vendored bytes, locked by content hash (see vendor/README.md).
    dir = vega_vendor_dir()
    @test isdir(dir)
    locked = [
        "vega.min.js" => "8f6a3587cf8d4f42c7e08120e3eb05d067e746d554e39d2dcf52acc0bd5ba28f",
        "vega-lite.min.js" => "f9d7040d2a13858b9d4392b3691aa6c08d64cc1f4ed750bcbcb26f1f47fa49e7",
        "vega-embed.min.js" => "ce2af3455101e8c854181c62547064904b4c1f2ad5350c1dee9d7aff8119c4de",
    ]
    for (i, (file, sha)) in enumerate(locked)
        bytes = read(joinpath(dir, file))
        @test bytes2hex(sha256(bytes)) == sha
        @test "sha384-" * base64encode(sha384(bytes)) == sris[i]
        @test !occursin(r"</script"i, String(copy(bytes)))
    end
end

@testitem "standalone functions share the runtime asset cache" tags=[:standalone, :regression] begin
    using AlgebraOfVega
    A = AlgebraOfVega
    asset = A._vendor_asset("aov-runtime.js")
    @test asset.patches === A._vendor_asset("aov-runtime.js").patches
    @test Set(keys(asset.patches)) ==
        Set(["_singularDomainPatch", "_tickRulePatch", "_clampedLogTicksPatch", "_zeroLinePatch", A._TOOLTIP_NUMBER_FUNCTIONS...])
    @test isempty(A._vendor_asset("vega.min.js").patches)
    # A missing end marker or a repeated name must not silently change a patch.
    block = "/* standalone */ f: function(vg) { return vg; } /* end standalone */"
    @test_throws ErrorException A._standalone_patches("/* standalone */ f: function(vg) {}")
    @test_throws ErrorException A._standalone_patches(block * ", " * block)
end

"""
`vega_head` / `to_html` serve the trio from three origins: `:cdn` (default,
exact-pinned tags with integrity), `:vendor` (same-origin `<base>/<file>`
tags for an app serving `vega_vendor_dir()`), and `:inline` (vendored bytes
inlined — a standalone file that renders with no network at all). Version
overrides apply only to `:cdn`; anything else fails explicitly.

AoV's own runtime and stylesheet are files in `vega_vendor_dir()` too: by
default they are inlined, byte for byte; `runtime=:linked` (with
`source=:vendor`) references them by URL instead, so a full page no longer
repeats the runtime (snag `cacheable-aov-ru-114438c0`). Every vendor
URL carries `?v=<content hash>`, which changes exactly when the file does.
"""
@testitem "vega script source modes" tags=[:standalone, :regression] begin
    using AlgebraOfVega, SHA
    html(x) = sprint(show, MIME"text/html"(), x)
    head(; kwargs...) = join(html(n) for n in vega_head(; kwargs...))

    # Default: exact-pinned CDN tags with subresource integrity + the runtime.
    dflt = head()
    for u in vega_cdn_urls()
        @test occursin(u, dflt)
    end
    for s in vega_sri_hashes()
        @test occursin("integrity=\"$s\"", dflt)
    end
    @test occursin("crossorigin=\"anonymous\"", dflt)
    @test occursin("window.AoV = window.AoV ||", dflt)

    # Vendor mode: same-origin, content-versioned trio tags; no CDN. AoV's
    # runtime + stylesheet stay inline unless linked.
    dir = vega_vendor_dir()
    version(f) = bytes2hex(sha256(read(joinpath(dir, f))))[1:16]
    tag(f) = "<script src=\"/vendor/$f?v=$(version(f))\" data-aov-vendor=\"$f\"></script>"
    vend = head(; source=:vendor)
    for f in ("vega.min.js", "vega-lite.min.js", "vega-embed.min.js")
        @test occursin(tag(f), vend)
    end
    @test !occursin("cdn.jsdelivr.net", vend)
    @test occursin("window.AoV = window.AoV ||", vend)
    @test !occursin("aov-runtime.js", vend)

    # Linked runtime: AoV's runtime + stylesheet by URL too — no inline
    # runtime/CSS bytes, a few hundred bytes of head in all.
    linked = head(; source=:vendor, runtime=:linked)
    for f in ("vega.min.js", "vega-lite.min.js", "vega-embed.min.js", "aov-runtime.js")
        @test occursin(tag(f), linked)
    end
    @test occursin("<link rel=\"stylesheet\" href=\"/vendor/aov.css?v=$(version("aov.css"))\" data-aov-vendor=\"aov.css\">", linked)
    @test !occursin("window.AoV = window.AoV ||", linked)
    @test !occursin("<style>", linked)
    @test ncodeunits(linked) < 1_000
    # Page settings stay explicit and inline, after the runtime.
    lset = head(; source=:vendor, runtime=:linked, zoom=1.5, theme=:none)
    @test occursin("<style>.vega-embed { zoom: 1.5; }</style>", lset)
    @test findfirst("aov-runtime.js", lset)[1] < findfirst("window.AoV = Object.assign", lset)[1]
    custom = head(; source=:vendor, runtime=:linked, base="/static/js/")
    @test occursin("src=\"/static/js/vega.min.js?v=", custom)
    @test occursin("src=\"/static/js/aov-runtime.js?v=", custom)
    @test !occursin("//vega.min.js", custom)
    @test occursin("src=\"assets/vendor/aov-runtime.js?v=",
        head(; source=:vendor, runtime=:linked, base="assets/vendor"))
    # Linking needs the vendor mount; unknown modes fail explicitly.
    @test_throws ArgumentError vega_head(; runtime=:linked)
    @test_throws ArgumentError vega_head(; source=:inline, runtime=:linked)
    @test_throws ArgumentError vega_head(; source=:vendor, runtime=:cdn)

    # One source: the inline runtime/CSS of :cdn are the served files' bytes.
    runtime_bytes = read(joinpath(dir, "aov-runtime.js"), String)
    style_bytes = read(joinpath(dir, "aov.css"), String)
    @test html(vega_runtime()) == "<script>" * runtime_bytes * "</script>"
    @test occursin("<style>" * style_bytes * "</style>", dflt)
    @test occursin("<script>" * runtime_bytes * "</script>", dflt)
    # Both are inlined by :cdn/:inline, so neither spells a closing tag that
    # ends its element early or that a proxy rewrites (`_inline_text`).
    @test !occursin(AlgebraOfVega._INLINE_CLOSING_TAG, runtime_bytes)
    @test !occursin("<!--", runtime_bytes)
    @test !occursin(AlgebraOfVega._INLINE_CLOSING_TAG, style_bytes)

    # Inline mode: the vendored bytes, in full (closing tags written `<\/`),
    # and no external scripts.
    inlined = head(; source=:inline)
    for f in ("vega.min.js", "vega-lite.min.js", "vega-embed.min.js")
        @test occursin(AlgebraOfVega._inline_text(read(joinpath(dir, f), String)), inlined)
    end
    @test !occursin("cdn.jsdelivr.net", inlined)
    @test !occursin("<script src=", inlined)

    # The spec form shares the same core: inline output embeds everything.
    df = (; x=[1.0, 2.0], y=[3.0, 4.0])
    spec = data(df) * mapping(:x, :y) * visual(Scatter)
    bare = to_html(spec; source=:inline)
    @test occursin("vegaEmbed('#vega-", bare)
    @test !occursin("cdn.jsdelivr.net", bare)
    for f in ("vega.min.js", "vega-lite.min.js", "vega-embed.min.js")
        @test occursin(read(joinpath(dir, f), String)[1:200], bare)
    end

    # The node form threads source (and runtime) through to the same head set.
    @test occursin("/vendor/aov-runtime.js?v=",
        to_html(to_node(spec; id="src-plot"); source=:vendor, runtime=:linked))
    page = to_html(to_node(spec; id="src-plot"); source=:inline)
    @test startswith(page, "<!DOCTYPE html>")
    @test !occursin("cdn.jsdelivr.net", page)
    @test occursin("window.AoV = window.AoV ||", page)

    # A custom version opts out of SRI (the hash would not match) but keeps CDN.
    pinned = head(; vega_version="5.32.0")
    @test occursin("https://cdn.jsdelivr.net/npm/vega@5.32.0", pinned)
    @test !occursin("integrity=", pinned[1:findfirst("vega-lite", pinned)[1]])

    # Vendored modes serve the fixed trio: overrides and unknown modes throw.
    @test_throws ArgumentError vega_head(; source=:inline, vega_version="5.32.0")
    @test_throws ArgumentError vega_head(; source=:vendor, vega_embed_version="6.0.0")
    @test_throws ArgumentError vega_head(; source=:bogus)
    @test_throws ArgumentError to_html(spec; source=:bogus)
end

"""
Every inline `<script>`/`<style>` body AoV emits is free of the closing tags
that end the element early (`</script`, `</style`) or that a text-substituting
proxy rewrites (`</head>`, `</body>`, `</html>` — nginx `sub_filter` with
`sub_filter_once off`, injected analytics/livereload snippets): a match splices
markup into the middle of the script and every plot on the page dies (snag
`serve-a-page-tha-ebb4d298`). `_inline_text` writes them as `<\\/` — the same
JS/CSS string value — and leaves any other `</` alone, because a bare `</` can
be a regex's `<` and its closing `/` (vega's `.replace(/</g, …)`). The
standalone-export browser item serves real pages through such a filter.
"""
@testitem "inline script bodies never spell a closing tag" tags=[:standalone, :regression] begin
    using AlgebraOfVega, HTMX
    rule = AlgebraOfVega._inline_text
    closers(s) = [lowercase(m.match) for m in eachmatch(r"</(?:script|style|head|body|html)\b"i, s)]
    html(x) = sprint(show, MIME"text/html"(), x)

    # Closing tags for those five names in any case.
    @test rule("a</script>b</HEAD></Body ></html>c</style>") ==
        "a<\\/script>b<\\/HEAD><\\/Body ><\\/html>c<\\/style>"
    for kept in ("x.replace(/</g, '&lt;')", "'</div>'", "</header>", "</scriptx", "a <\\/head>")
        @test rule(kept) == kept
    end
    # A comment opener followed by a script opener hides the real closing
    # tag from the HTML parser, even inside a quoted label.
    @test rule("x <!-- <script> y") == "x \\u003c!-- <script> y"
    @test rule("/<!--/u") == "/\\u003c!--/u"
    @test rule("<!-- </style>"; script=false) == "<!-- <\\/style>"
    escaped = rule("<!-- </script></head> <!--")
    @test rule(escaped) == escaped

    # The pinned trio: only vega-embed spells such tags, once each, inside the
    # two template literals of its source-view page, where `<\/` is the same
    # string. A trio bump must re-check every rewritten site: inside a
    # `String.raw` template or a bare comparison it would change meaning.
    dir = vega_vendor_dir()
    for f in ("vega.min.js", "vega-lite.min.js", "vega-embed.min.js")
        bytes = read(joinpath(dir, f), String)
        @test closers(bytes) == (f == "vega-embed.min.js" ? ["</head", "</body", "</html"] : String[])
        @test !occursin("<!--", bytes)
        @test !occursin("String.raw", bytes)
        inline = AlgebraOfVega._vega_vendor_inline(f)
        @test isempty(closers(inline))
        @test ncodeunits(inline) == ncodeunits(bytes) + length(closers(bytes))
    end
    embed = read(joinpath(dir, "vega-embed.min.js"), String)
    @test occursin("`<html><head>\${t}</head><body><pre><code class=\"json\">`", embed)
    @test occursin("`</code></pre>\${n}</body></html>`", embed)

    # Spec and data JSON: a value spelling those tags crosses as `<\/`, so a
    # fragment carries only its elements' own closers.
    label = "m <!-- </script></head></body></html>"
    rows = (; x=[1.0, 2.0], y=[3.0, 4.0], g=["a", label])
    spec = data(rows) * mapping(:x, :y; color=:g) * visual(Scatter)
    fragments = [
        to_node(spec; id="tag-plot"),
        update_spec("tag-plot", spec),
        update_data("tag-plot", rows),
        append_data("tag-plot", rows),
        replace_data("tag-plot", rows; key=:g),
        remove_data("tag-plot", label; key=:g),
        caption_action_inject(HTMX.h.span(), "acts.title = '<!-- </script></head>';"),
    ]
    for frag in html.(fragments)
        @test count(r"<script\b"i, frag) == count(r"</script>"i, frag) >= 1
        @test !occursin(r"</(?:head|body|html)\b"i, frag)
        @test !occursin("<!--", frag)
        @test occursin("<\\/script><\\/head>", frag)
    end
    for frag in fragments[1:2]
        @test embedded_spec(frag, "tag-plot")["data"]["values"][2]["g"] == label
    end
    @test occursin(label, to_json(spec))
    @test occursin(label, rows_json(rows))
    @test occursin("\\u003c!-- <\\/script><\\/head>", to_html(spec))

    # Whole pages, in every head mode: each document tag exactly once.
    for (source, runtime) in ((:cdn, :inline), (:vendor, :inline), (:vendor, :linked), (:inline, :inline))
        page = to_html(to_node(spec; id="tag-plot"); source, runtime)
        for tag in ("</head>", "</body>", "</html>")
            @test count(tag, page) == 1
        end
    end
    page = to_html(to_node(spec; id="tag-plot"); source=:vendor, runtime=:inline)
    @test occursin("<script>" * read(joinpath(dir, "aov-runtime.js"), String) * "</script>", page)
end
