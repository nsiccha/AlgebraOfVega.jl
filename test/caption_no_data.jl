using TestItemRunner

"""
A captioned figure with nothing to draw: a spec builder that returns `nothing`
when it has no usable rows hands that straight to `with_plot_caption` (snag
`with-plot-captio-9d663f51`). Before, `nothing` fell into the node method and
drew a caption with an Export menu and a "Show data" preview for a plot that
did not exist; their buttons only logged `AoV.downloadPlotData: no data for …`
to the console, and nothing on the page or in its Markdown said there was no
data. Each app drew its own empty figure instead. The caption and the figure
are written by HTMXObjects and HTMX, so the Markdown checks compare against
their output rather than pinning its spelling.
"""
@testitem "with_plot_caption(nothing, …) draws the no-data figure" tags=[:caption, :markdown, :regression] begin
    using AlgebraOfVega, HTMXObjects
    using HTMX: h
    @test !isnothing(Base.get_extension(AlgebraOfVega, :AlgebraOfVegaHTMXObjectsExt))
    md(x) = sprint(show, MIME"text/markdown"(), x)
    html(x) = sprint(show, MIME"text/html"(), x)
    DE = plot_texts(:de)
    cap = CaptionSpec(; title="Zitationen je Personenjahr", short="Median und Quartile.", long="Quelle: OpenAlex.")

    fig = with_plot_caption(nothing, cap; plot_id="avh-obs-cit", texts=DE)
    x, m = html(fig), md(fig)
    # The caption is the one a plot's figure has, its German "More" included.
    @test occursin(html(render_caption(cap; texts=HTMXObjects.caption_texts(; more=DE.more))), x)
    @test startswith(x, "<figure class=\"captioned\">")
    # The note stands where the plot would, with the plot's id.
    @test occursin("<p id=\"avh-obs-cit\" class=\"aov-no-data\">(keine Daten verfügbar)</p>", x)
    # Nothing to export or show: no downloads, no preview, no runtime words.
    for absent in ("⬇", "AoV.", "aov-data-preview", "caption-actions", "data-aov-")
        @test !occursin(absent, x)
    end
    # The Markdown view, a report's included, has the caption and the note.
    @test occursin("(keine Daten verfügbar)", m)
    @test occursin("**Zitationen je Personenjahr** — Median und Quartile. — Quelle: OpenAlex.", m)
    @test !occursin("Vega-Lite figure", m)
    # English by default; `no_data` rewords it.
    @test occursin(">(no data available)</p>", html(with_plot_caption(nothing, cap; plot_id="p")))
    worded = plot_texts(:de; no_data="Für diese Darstellung sind keine Beobachtungen vorhanden.")
    w = with_plot_caption(nothing, cap; plot_id="p", texts=worded)
    @test occursin(">Für diese Darstellung sind keine Beobachtungen vorhanden.</p>", html(w))
    @test occursin("Für diese Darstellung sind keine Beobachtungen vorhanden.", md(w))

    # Every caption form takes `nothing`, and so does `to_html`.
    @test html(with_plot_caption(nothing, "T"; plot_id="p")) ==
          html(with_plot_caption(nothing, CaptionSpec(; title="T"); plot_id="p"))
    @test html(with_plot_caption(nothing; title="T", short="S", plot_id="p")) ==
          html(with_plot_caption(nothing, CaptionSpec(; title="T", short="S"); plot_id="p"))
    @test occursin("<p id=\"page\" class=\"aov-no-data\">(no data available)</p>", to_html(nothing, "T"; plot_id="page"))
end

@testitem "with_plot_caption(nothing, …) keeps its number, id and caption row" tags=[:caption, :markdown, :regression] begin
    using AlgebraOfVega, HTMXObjects
    using HTMX: h
    md(x) = sprint(show, MIME"text/markdown"(), x)
    html(x) = sprint(show, MIME"text/html"(), x)
    rows = (; x=[1.0, 2.0, 3.0], y=[2.0, 3.0, 1.0])
    spec = data(rows) * mapping(:x, :y) * visual(Scatter)

    # Numbered with the plots around it, and cited by its number, as a plot's
    # figure is: an empty panel does not renumber the figures after it.
    doc = numbered(
        h.p("See ", ref("fig-empty"), " and ", ref("fig-after"), "."),
        with_plot_caption(nothing, "Empty"; plot_id="empty", id="fig-empty"),
        with_plot_caption(spec, "After"; plot_id="after", id="fig-after"))
    x, m = html(doc), md(doc)
    @test occursin("""<a href="#fig-empty" class="htmxo-ref">Figure 1</a>""", x)
    @test occursin("""<a href="#fig-after" class="htmxo-ref">Figure 2</a>""", x)
    @test occursin("""<figure class="captioned" id="fig-empty">""", x)
    @test occursin("See [Figure 1](#fig-empty) and [Figure 2](#fig-after).", m)
    target = only(match(r"(::: \{#fig-empty[^}]*\})", md(numbered(h.p(ref("fig-empty")),
        with_caption("Empty", h.p("NOTE"); id="fig-empty")))).captures)
    @test occursin(target, m)
    unnumbered = html(numbered(with_plot_caption(nothing, "Empty"; plot_id="empty", kind=nothing)))
    @test !occursin("htmxo-caption-number", unnumbered)
    # The figure's id and the plot's id stay apart, as on a plot's figure.
    @test_throws ArgumentError with_plot_caption(nothing, "Empty"; plot_id="same", id="same")

    # Share and the caller's own actions stay in the caption row.
    row = html(with_plot_caption(nothing, "Empty"; plot_id="e", share_url="/p/e",
        extra_actions=(h.button("Mine"; type="button", class="outline caption-action"),)))
    @test occursin("caption-actions", row) && occursin(">Mine<", row) && occursin(">Share<", row)
    @test first(findfirst(">Mine<", row)) < first(findfirst(">Share<", row))
    @test !occursin("⬇", row)

    # One call site draws either state: the plot's keywords are accepted and
    # change nothing, while an unknown keyword still throws.
    plot_kw = (; auto_remap=(; dims=[:x]), summary_table=:auto, summary_ci=0.8, summary_sigfigs=3,
               static_image="figs/x.png", alt="A figure.", layer_labels=Dict("_s1" => "A"),
               filename_base="x", data_download=false, data_preview=false, images=nothing,
               html_download=false, download_menu=false)
    @test html(with_plot_caption(nothing, "Empty"; plot_id="e", plot_kw...)) ==
          html(with_plot_caption(nothing, "Empty"; plot_id="e"))
    @test md(with_plot_caption(nothing, "Empty"; plot_id="e", plot_kw...)) ==
          md(with_plot_caption(nothing, "Empty"; plot_id="e"))
    @test_throws MethodError with_plot_caption(nothing, "Empty"; plot_id="e", no_such_keyword=1)

    # A spec whose data has no rows is still a plot: the typed-empty start of a
    # figure that `append_data` fills, so it keeps its downloads and preview.
    empty_rows = data((; x=Float64[], y=Float64[])) * mapping(:x, :y) * visual(Scatter)
    typed = html(with_plot_caption(empty_rows, "Typed empty"; plot_id="typed"))
    @test occursin("⬇ Export", typed) && occursin("aov-data-preview", typed)
    @test !occursin("aov-no-data", typed)
end
