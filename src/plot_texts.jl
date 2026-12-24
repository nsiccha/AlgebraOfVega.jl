"""
    PlotTexts

The words AoV's own plot chrome shows: the caption's "More" toggle, the
caption row's download menu and buttons and its Share button, the "Show data" preview and its
summary table, the channel picker's labels and help line, a frame player's play/pause button
(`config(frame=…)`), a coloured ribbon's "Ribbons | Intervals" switch
(`lineribbon(...; intervals=…)`), the accessible name of a plot or data table
that scrolls in its frame, the pager of a data table longer than 1,000 rows, a zoomed map's reset button, the line under a `signals=`-wired plot on a page with no server, and standalone HTML exports. Build one with [`plot_texts`](@ref) and
pass it as `texts=` to `with_plot_caption`, `to_html`, [`auto_remap_node`](@ref),
[`mapping_controls`](@ref), `caption_share_button`, `with_caption_share` or
`summary_share_button`.

A text in braces is a placeholder AoV fills in: `image` takes `{format}`
(`PNG`, `SVG`); `interval` takes `{point}` (the `median` or `mean` text) and
`{width}` (`95%`, or a `bands=` figure's bound columns when it states no
`probs=`); `lower` and `upper` take `{width}`; `overlap` takes `{score}` (`34%`),
and `overlap_auto` takes `{score}` and `{threshold}` (`10%`). A long data table's pager: `table_rows` takes `{from}`,
`{to}` and `{total}`, `table_page` takes `{page}`, `table_sorts_all` takes
`{total}`, and `table_csv` takes `{csv}` (the figure's CSV button's words).
`picker_hint` takes `{ungrouped}` and `{pooled}`, the names of those two lists.
"""
struct PlotTexts
    more::String            # the caption's toggle that opens its long text
    csv::String             # caption button: download the plot's data as CSV
    image::String           # caption button: download an image
    html::String            # caption button: download the card as one HTML file
    download::String        # caption button: opens the menu of the downloads above
    share::String           # caption Share button
    copied::String          # a Share button's flash after copying
    copy_link::String       # accessible name of a summary line's 🔗 button
    copy_link_hint::String  # tooltip of a summary line's 🔗 button
    show_data::String       # the data preview's disclosure
    show_summary::String    # the disclosure when only a summary table is shown
    pretty::String          # preview toggle: the summary table
    raw::String             # preview toggle: the raw rows
    no_data::String         # raw preview of a plot without data
    no_summary::String      # summary preview without summary rows
    render_error::String    # visible failure of the initial render or a redraw
    median::String          # the summary's point estimate
    mean::String            # the same, for a figure whose point is the mean (`point=:mean`)
    interval::String        # the summary table's caption
    lower::String           # heading of the raw rows' lower bound of an interval AoV computed
    upper::String           # the same, the upper bound
    value::String           # header of the summary's value column when the value has no name
    color::String           # channel picker labels
    row::String
    column::String
    ungrouped::String
    pooled::String
    picker_hint::String     # the help line above the channel picker; empty for none
    x::String
    y::String
    play::String            # frame player (`config(frame=…)`): the play button's name
    pause::String           # frame player: the button's name while playing
    ribbons::String         # ribbon switch: the ribbon drawing
    intervals::String       # ribbon switch: the point-interval drawing
    ribbon_view::String     # ribbon switch: the group's accessible name
    overlap::String         # ribbon switch tooltip: the measured band overlap
    overlap_auto::String    # the same, when `intervals=:auto` picked the start
    show_intervals::String  # the "Show intervals" switch: the pressed button that shows a figure's interval marks
    scrollable::String      # accessible name of a plot that scrolls in its frame; its title follows after ": "
    scrollable_table::String # the same for a data table that scrolls in its frame
    table_rows::String      # a long data table's pager: the rows the page shows, `{from}`–`{to}` of `{total}`
    table_pages::String     # the pager's accessible name
    previous_page::String   # the pager's button to the page before (its arrow is drawn apart)
    next_page::String       # the pager's button to the page after
    table_page::String      # accessible name of a page's button, `{page}` its number
    table_sorts_all::String # the line under a long table: a heading sorts all `{total}` rows
    table_csv::String       # the same line's addition when the figure has a CSV download, `{csv}` its button's words
    readout_keys::String    # accessible description of a plot whose arrow keys step the readout from x to x
    reset_zoom::String      # the button over a zoomed or moved map that brings back its fitted view
    select_hint::String     # a figure that follows a click selection (`config(select=(; …))`) while nothing is selected
    no_server::String       # under a `signals=`-wired plot on a page with no server (a saved card): a selection updates nothing else
    untitled::String        # title of a standalone HTML page without a caption title
    lang::String            # `lang` of a standalone HTML page
end

const _PLOT_TEXT_PLACEHOLDERS = (image = (:format,), interval = (:point, :width),
    lower = (:width,), upper = (:width,),
    overlap = (:score,), overlap_auto = (:score, :threshold), table_rows = (:from, :to, :total),
    table_page = (:page,), table_sorts_all = (:total,), table_csv = (:csv,),
    picker_hint = (:ungrouped, :pooled))

const _PLOT_TEXT_LOCALES = (
    en = (
        more = "More",
        csv = "⬇ CSV",
        image = "⬇ {format}",
        html = "⬇ HTML",
        download = "⬇ Export",
        share = "Share",
        copied = "Copied!",
        copy_link = "Copy shareable link",
        copy_link_hint = "Copy a shareable link to this view",
        show_data = "Show data",
        show_summary = "Show summary",
        pretty = "Pretty",
        raw = "Raw",
        no_data = "(no data available)",
        no_summary = "(no summary data available)",
        render_error = "Plot could not be rendered",
        median = "Median",
        mean = "Mean",
        interval = "{point} ({width} credible interval)",
        lower = "{width} lower",
        upper = "{width} upper",
        value = "value",
        color = "Color",
        row = "Row",
        column = "Column",
        ungrouped = "Ungrouped",
        pooled = "Pooled",
        picker_hint = "Choose what the colors, rows and columns stand for. Ctrl- or ⌘-click picks several entries in one list, which are then combined. An entry picked in no list goes to the list with the filled circle. “{ungrouped}” keeps an entry's groups apart without coloring them; “{pooled}” draws them together as one.",
        x = "X",
        y = "Y",
        play = "Play",
        pause = "Pause",
        ribbons = "Ribbons",
        intervals = "Intervals",
        ribbon_view = "Drawing",
        overlap = "Bands overlap {score} of the y range",
        overlap_auto = "Bands overlap {score} of the y range; intervals above {threshold}",
        show_intervals = "Show intervals",
        scrollable = "Scrollable plot",
        scrollable_table = "Scrollable table",
        table_rows = "Rows {from}–{to} of {total}",
        table_pages = "Table pages",
        previous_page = "Previous",
        next_page = "Next",
        table_page = "Page {page}",
        table_sorts_all = "A click on a column heading sorts all {total} rows.",
        table_csv = "{csv} holds every row.",
        readout_keys = "The left and right arrow keys read out the values",
        reset_zoom = "Reset zoom",
        select_hint = "Click an item to show it here",
        no_server = "In the live app, a selection in this plot updates the page from its server. This page has no server: a selection here changes only the plot.",
        untitled = "AoV plot",
        lang = "en",
    ),
    de = (
        more = "Mehr",
        csv = "⬇ CSV",
        image = "⬇ {format}",
        html = "⬇ HTML",
        download = "⬇ Export",
        share = "Teilen",
        copied = "Kopiert!",
        copy_link = "Teilbaren Link kopieren",
        copy_link_hint = "Einen teilbaren Link zu dieser Ansicht kopieren",
        show_data = "Daten anzeigen",
        show_summary = "Zusammenfassung anzeigen",
        pretty = "Übersicht",
        raw = "Rohdaten",
        no_data = "(keine Daten verfügbar)",
        no_summary = "(keine Zusammenfassung verfügbar)",
        render_error = "Grafik konnte nicht gezeichnet werden",
        median = "Median",
        mean = "Mittelwert",
        interval = "{point} ({width}-Kredibilitätsintervall)",
        lower = "{width} untere Grenze",
        upper = "{width} obere Grenze",
        value = "Wert",
        color = "Farbe",
        row = "Zeile",
        column = "Spalte",
        ungrouped = "Ungruppiert",
        pooled = "Zusammengefasst",
        picker_hint = "Auswählen, wofür Farben, Zeilen und Spalten stehen. Strg- oder ⌘-Klick wählt mehrere Einträge einer Liste; sie werden dann kombiniert. Ein Eintrag, der in keiner Liste gewählt ist, kommt in die Liste mit dem gefüllten Kreis. „{ungrouped}“ hält die Gruppen eines Eintrags getrennt, ohne sie einzufärben; „{pooled}“ zeichnet sie gemeinsam als eine.",
        x = "X",
        y = "Y",
        play = "Abspielen",
        pause = "Pause",
        ribbons = "Bänder",
        intervals = "Intervalle",
        ribbon_view = "Darstellung",
        overlap = "Die Bänder überlappen sich auf {score} des y-Bereichs",
        overlap_auto = "Die Bänder überlappen sich auf {score} des y-Bereichs; Intervalle ab {threshold}",
        show_intervals = "Intervalle zeigen",
        scrollable = "Scrollbare Grafik",
        scrollable_table = "Scrollbare Tabelle",
        table_rows = "Zeilen {from}–{to} von {total}",
        table_pages = "Tabellenseiten",
        previous_page = "Zurück",
        next_page = "Weiter",
        table_page = "Seite {page}",
        table_sorts_all = "Ein Klick auf eine Spaltenüberschrift sortiert alle {total} Zeilen.",
        table_csv = "{csv} enthält jede Zeile.",
        readout_keys = "Die Pfeiltasten links und rechts lesen die Werte ab",
        reset_zoom = "Zoom zurücksetzen",
        select_hint = "Ein Element anklicken, um es hier zu zeigen",
        no_server = "In der laufenden Anwendung aktualisiert eine Auswahl in dieser Grafik die Seite über ihren Server. Diese Seite hat keinen Server: Eine Auswahl ändert hier nur die Grafik.",
        untitled = "AoV-Grafik",
        lang = "de",
    ),
)

"""
    plot_texts(locale::Symbol=:en; texts...) -> PlotTexts

The [`PlotTexts`](@ref) for `locale` (`:en` or `:de`), with any of its texts
replaced by keyword. A figure needs them only to reword a text, or to speak another
language than its page: with no `texts`, HTMXObjects' `__lang__` decides.

An unknown locale or text name, or a placeholder the text does not take
(`"{fromat}"`), throws an `ArgumentError`.
"""
function plot_texts(locale::Symbol=:en; texts...)
    haskey(_PLOT_TEXT_LOCALES, locale) || throw(ArgumentError(string("plot_texts: unknown locale ",
        repr(locale), "; available: ", join(repr.(keys(_PLOT_TEXT_LOCALES)), ", "))))
    names = fieldnames(PlotTexts)
    for name in keys(texts)
        name in names || throw(ArgumentError(string("plot_texts: unknown text ", repr(name),
            "; texts are ", join(names, ", "))))
    end
    merged = merge(getfield(_PLOT_TEXT_LOCALES, locale), (; (k => string(v) for (k, v) in pairs(texts))...))
    for name in names
        _check_placeholders(string("plot_texts: ", name), merged[name], get(_PLOT_TEXT_PLACEHOLDERS, name, ()))
    end
    PlotTexts((merged[name] for name in names)...)
end

# Refuse a placeholder the text `what` names does not take.
function _check_placeholders(what, text, allowed)
    for m in eachmatch(r"\{([A-Za-z_]+)\}", text)
        Symbol(m[1]) in allowed || throw(ArgumentError(string(what, " has no placeholder {",
            m[1], "}", isempty(allowed) ? "" : string("; it takes ", join(("{$p}" for p in allowed), ", ")))))
    end
end

const _EN_PLOT_TEXTS = plot_texts(:en)

# The words written where none are given: in the language of the page being
# answered, which the HTMXObjects extension reads (`nothing` outside a page).
# English for a language without words here.
const _PAGE_LANG = Ref{Any}(Returns(nothing))
_page_texts() = _page_texts(_PAGE_LANG[]())
_page_texts(::Nothing) = _EN_PLOT_TEXTS
function _page_texts(lang::AbstractString)
    locale = Symbol(lowercase(first(split(lang, '-'))))
    haskey(_PLOT_TEXT_LOCALES, locale) ? plot_texts(locale) : _EN_PLOT_TEXTS
end

# A text with its placeholders filled in. The runtime's `AoV._text` fills the
# same templates the same way.
_plot_text(texts::PlotTexts, name::Symbol; values...) =
    replace(getfield(texts, name), r"\{([A-Za-z_]+)\}" => m -> string(values[Symbol(m[2:end-1])]))

# The texts the browser runtime writes itself (preview contents, a long table's
# pager, the frame player, the ribbon switch, a scroll frame's name, a readout's key hint, a map's reset button, a selection follower's hint, the no-server line under a `signals=`-wired plot, the HTML export). LOCKSTEP: `_TEXTS_EN` in `vendor/aov-runtime.js` holds their
# English values; `test/plot_texts.jl` pins the two together.
const _RUNTIME_TEXT_NAMES = (:no_data, :no_summary, :render_error, :median, :mean, :interval, :lower, :upper, :value, :untitled, :lang, :play, :pause,
    :ribbons, :intervals, :ribbon_view, :overlap, :overlap_auto, :show_intervals, :scrollable, :scrollable_table, :reset_zoom,
    :select_hint, :no_server, :table_rows, :table_pages, :previous_page, :next_page, :table_page, :table_sorts_all, :table_csv, :readout_keys)

_runtime_texts_json(texts::PlotTexts) =
    _vl_json(NamedTuple{_RUNTIME_TEXT_NAMES}(getfield.(Ref(texts), _RUNTIME_TEXT_NAMES)))

# Attributes for the element that carries a card's texts to the runtime:
# none for English, so existing output stays byte-identical.
_runtime_texts_attrs(texts::PlotTexts) = texts == _EN_PLOT_TEXTS ? (;) :
    (; data_aov_texts=_runtime_texts_json(texts))

# The picker's label for a channel.
const _CHANNEL_TEXTS = Dict("color" => :color, "row" => :row, "column" => :column,
    "detail" => :ungrouped, "off" => :pooled, "x" => :x, "y" => :y)

_channel_label(texts::PlotTexts, ch::AbstractString) =
    haskey(_CHANNEL_TEXTS, ch) ? getfield(texts, _CHANNEL_TEXTS[ch]) : uppercasefirst(ch)
