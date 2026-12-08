using TestItemRunner

# `config(data_export=false)` marks a layer as context, such as a reference line:
# it is drawn, but a captioned figure's ⬇ CSV and "Show data" leave its table out
# (co-report e3a4661b of snag export-column-or-b0b632be, design decision
# `1u1i2e5`). The automatic rule counts a reference line, since it maps a column
# onto a position; each of its marks is styled `aov-context`, which that rule
# skips (`_markDrawsValues`, vendor/aov-runtime.js; the browser side is checked in
# test/plot_data_export.js). Like `config(encoding=…)`, it belongs to the summand
# it is multiplied onto, and to every layer when it configures the whole figure.
@testitem "config(data_export=false) marks its own layers as context" tags=[:unit, :translation] begin
    using AlgebraOfVega
    import AlgebraOfGraphics
    # The style of each mark, by mark type.
    function styles(vl)
        out = Dict{String,Vector{Any}}()
        AlgebraOfVega._foreach_mark_unit(vl) do u
            m = u["mark"]
            push!(get!(out, m isa AbstractDict ? m["type"] : m, Any[]), m isa AbstractDict ? get(m, "style", nothing) : nothing)
        end
        out
    end
    context(style) = style == "aov-context" || (style isa AbstractVector && "aov-context" in style)
    marked(vl, type) = all(context, styles(vl)[type])
    unmarked(vl, type) = !any(context, styles(vl)[type])

    obs = data((; x=[1.0, 2.0], y=[1.2, 1.4])) * mapping(:x, :y) * visual(Scatter)
    ref = data((; level=[1.0])) * mapping(:level) * visual(HLines)

    # On a summand: only its layers, whichever side of the `+` it is on.
    vl = to_vegalite(obs + ref * config(data_export=false))
    @test marked(vl, "rule") && unmarked(vl, "point")
    vl = to_vegalite(ref * config(data_export=false) + obs)
    @test marked(vl, "rule") && unmarked(vl, "point")
    # A further term keeps it on its layers, as it keeps a summand's encoding.
    vl = to_vegalite((ref * config(data_export=false) + obs) * config(width=300))
    @test marked(vl, "rule") && unmarked(vl, "point")
    # On the whole figure: every layer.
    vl = to_vegalite((obs + ref) * config(data_export=false))
    @test marked(vl, "rule") && marked(vl, "point")
    # `true`, the default, writes nothing, and the key never reaches Vega-Lite.
    vl = to_vegalite(obs + ref * config(data_export=true))
    @test unmarked(vl, "rule") && unmarked(vl, "point")
    @test !occursin("data_export", AlgebraOfVega._vl_json(to_vegalite(obs + ref * config(data_export=false))))
    # A passive layer keeps its own style beside it.
    vl = to_vegalite(obs + ref * visual(; inspectable=false) * config(data_export=false))
    @test all(s -> s isa AbstractVector && "aov-passive" in s && "aov-context" in s, styles(vl)["rule"])

    # A faceted figure: the reference line is copied into every panel, as context.
    panels = data((; x=[1.0, 2.0], y=[1.2, 1.4], g=["a", "b"])) * mapping(:x, :y; col=:g) * visual(Scatter)
    vl = to_vegalite(panels + ref * config(data_export=false))
    @test marked(vl, "rule") && unmarked(vl, "point")

    @test_throws ArgumentError config(data_export="no")
end
