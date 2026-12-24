using TestItemRunner

# The words of captions, menus and pickers were English on every page, so each
# German app passed `plot_texts(:de)` at every figure.
@testmodule AoVWords begin
    using AlgebraOfVega, HTMXObjects
    export words, WordsApp
    const T = (; x=[1.0, 2, 3, 4], y=[2.0, 1, 4, 3], g=["a", "a", "b", "b"])
    const SPEC = data(T) * mapping(:x, :y; color=:g) * visual(Scatter)
    const NODE = to_node(SPEC; id="s")
    html(x) = sprint(show, MIME"text/html"(), x)
    # Everything that writes words of its own, with `texts` given or left out.
    words(; kw...) = join([
        html(with_plot_caption(SPEC, "Titel"; plot_id="p", share_url="/f", auto_remap=(; dims=[:g => "Gruppe"]), kw...)),
        html(with_plot_caption(NODE, "Titel"; plot_id="s", kw...)),
        html(with_plot_caption(nothing, "Titel"; plot_id="q", kw...)),
        html(auto_remap_node("r", SPEC; dims=[:g => "Gruppe"], kw...)),
        html(caption_share_button("/f"; kw...)),
        html(with_caption_share(NODE, "/f"; kw...)),
        html(summary_share_button("/f"; kw...)),
        to_html(SPEC * config(), "Titel"; plot_id="p", kw...),
        to_html(NODE, "Titel"; plot_id="s", kw...),
        to_html(NODE; kw...)], "\n")
    @htmx struct WordsApp
        __lang__ = "de"
        @get left_out() = HTTP.Response(200, words())
        @get given() = HTTP.Response(200, words(; texts=plot_texts(:en)))
    end
end

@testitem "captions, menus and pickers speak the page's language" setup=[AoVWords] tags=[:caption, :auto_remap, :regression] begin
    using AlgebraOfVega, HTMXObjects
    using .AoVWords
    route!(WordsApp())
    answer(url; kw...) = String(dispatch(:GET, url; kw...).body)
    en, de = words(; texts=plot_texts(:en)), words(; texts=plot_texts(:de))
    @test en != de
    @test words() == en                              # outside a page
    @test answer("/left_out") == de                  # the page declares German
    @test answer("/left_out"; lang="de-AT") == de
    @test answer("/left_out"; lang="fr") == en       # AoV has no French words
    @test answer("/given") == en                     # given words win
end
