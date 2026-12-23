using TestItemRunner

# The picker names a dimension as its figure does. A dimension given by its
# field name alone replaced the mapping's own label in the picker, the legend and
# the facet header ("dose_group" for "Nominal dose group"); a `fixed=` or
# `axes=true` field missing from `dims` did the same with its prettified name
# (snag `aov-channel-pick-aec30a4b`).
@testsnippet PickerLabelFixtures begin
    using AlgebraOfVega
    html(x) = sprint(show, MIME"text/html"(), x)
    rows = [(; t, y=t * (d == "10 mg" ? 1.0 : 2.0), dose_group=d, basis=b, study_site=s)
            for t in 1.0:4.0 for d in ("10 mg", "20 mg") for b in ("In-sample", "Population") for s in ("A", "B")]
    labelled = data(rows) * mapping(:t => "Time (days)", :y => "Level (ng/mL)";
        color=:dose_group => sorter(["20 mg", "10 mg"]) => "Nominal dose group",
        col=:basis => "Prediction basis") * visual(Scatter)
    # Each picker entry's text by its field, over every list.
    entries(node) = Dict(f => Set(m[2] for m in eachmatch(r"<option value=\"([^\"]+)\"[^>]*>([^<]*)</option>", node) if m[1] == f)
        for f in Set(m[1] for m in eachmatch(r"<option value=\"([^\"]+)\"", node)))
    # Every title the figure gives a field.
    function titles(node, field, out=Set{String}())
        if node isa AbstractDict
            get(node, "field", nothing) == field && haskey(node, "title") && push!(out, node["title"])
            foreach(v -> titles(v, field, out), values(node))
        elseif node isa AbstractVector
            foreach(v -> titles(v, field, out), node)
        end
        out
    end
    # The one name of `field` in the picker and in the figure.
    name(spec, field; kw...) = (only(entries(html(auto_remap_node("p", spec; kw...)))[field]),
        only(titles(to_vegalite(spec; auto_remap=(; kw...)), field)))
end

@testitem "the picker takes a dimension's label from the mapping" setup=[PickerLabelFixtures] tags=[:auto_remap, :regression] begin
    dose, basis = "Nominal dose group", "Prediction basis"
    @test name(labelled, "dose_group"; dims=[:dose_group, "basis"]) == (dose, dose)
    @test name(labelled, "basis"; dims=[:dose_group, "basis"]) == (basis, basis)
    @test name(labelled, "basis"; dims=[:dose_group], fixed=Dict(:column => "basis")) == (basis, basis)
    @test name(labelled, "t"; dims=[:dose_group], axes=true) == ("Time (days)", "Time (days)")
    # A label in `dims` is the caller's choice.
    @test name(labelled, "dose_group"; dims=["dose_group" => "Dose"]) == ("Dose", "Dose")
    # No label anywhere: the field's name, readable. A blank one names nothing.
    @test name(labelled, "study_site"; dims=["study_site"]) == ("Study Site", "Study Site")
    untitled = data(rows) * mapping(:t, :y; row=:basis => "") * visual(Scatter)
    @test name(untitled, "basis"; dims=[:basis]) == ("Basis", "Basis")

    # The first layer that labels a field names it, and combined channels join the labels.
    layered = data(rows) * mapping(:t, :y; color=:dose_group) * visual(Lines) + labelled
    @test name(layered, "dose_group"; dims=[:dose_group]) == (dose, dose)
    both = to_vegalite(labelled; auto_remap=(; dims=[:dose_group, :basis], pinned=:row, color=[], column=[]))
    @test titles(both, "__aov_row") == Set(["$dose / $basis"])

    @test resolve_channels([:dose_group, "basis" => "B"]; labels=Dict("dose_group" => dose)).dims ==
        ["dose_group" => dose, "basis" => "B"]
    @test resolve_channels([:dose_group]).dims == ["dose_group" => "Dose Group"]
end

@testitem "the picker's help line is a text of its own" setup=[PickerLabelFixtures] tags=[:auto_remap, :texts] begin
    help(texts) = (m = match(r"<small[^>]*>([^<]*)</small>", html(auto_remap_node("p", labelled; dims=[:dose_group], texts)));
        isnothing(m) ? nothing : m[1])
    en, de = help(plot_texts()), help(plot_texts(:de))
    @test startswith(en, "Choose what the colors, rows and columns stand for.")
    @test startswith(de, "Auswählen, wofür Farben, Zeilen und Spalten stehen.")
    # It names the last two lists as they are labelled.
    @test occursin("“Ungrouped”", en) && occursin("“Pooled”", en)
    @test occursin("„Ungruppiert“", de) && occursin("„Zusammengefasst“", de)
    @test occursin("“All in one”", help(plot_texts(; pooled="All in one")))
    @test help(plot_texts(; picker_hint="Pick a colour.")) == "Pick a colour."
    @test isnothing(help(plot_texts(; picker_hint="")))
end
