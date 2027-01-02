module AlgebraOfVegaHTMXObjectsExt

using AlgebraOfVega
using HTMXObjects
using HTMXObjects: CaptionSpec, render_caption, render_table,
    caption_style, sortable_table_js, sortable_table_styles, html_only, markdown_only,
    format_number, table_texts, TableTexts
using HTMX: h
import Tables
import Statistics
import AlgebraOfVega: with_plot_caption, draws_summary_table, vegafiles, _sanitize_id,
                      _summary_meta, _auto_remap_parts, to_node, to_html,
                      Layer, Layers, VegaSpec, VConcat, caption_share_button, _vl_json,
                      PlotTexts, _EN_PLOT_TEXTS, _page_texts, _plot_text, _runtime_texts_attrs,
                      _static_img, _MarkdownView, _ReportImage, _figure_sources, _with_row_names,
                      cell_charts, CellColumn,
                      _cell_column, _wire_spec, _vl_safe, _inline_script, _runtime_js_at,
                      _bound_binding, _bound_attrs, _caption_share_button, _control_aria

# HTMX 1.0 escapes attribute values itself (`&`, `"`, `'`, `<`, `>`), and the
# HTML parser decodes them back before JS/`dataset` ever sees them — so JSON
# payloads are passed through VERBATIM here. Escaping them again would emit
# `&amp;quot;` and break `JSON.parse` on the other side.

# Words left out speak the language of the page being answered. An HTMXObjects
# without `page_lang` leaves them English.
__init__() = isdefined(HTMXObjects, :page_lang) && (AlgebraOfVega._PAGE_LANG[] = HTMXObjects.page_lang)

vegafiles(mountdir::AbstractString="assets/aov"; headers::Vector=["Cache-Control" => "public, max-age=31536000, immutable"]) =
    HTMXObjects.staticfiles(vega_vendor_dir(), mountdir; headers)

# A layer drawn from `bound(p; columns)`: the rows a `semantic_app` page
# computes in the browser (src/bound_columns.jl). The plot's area is the
# element that shows them.
_bound_binding(b::HTMXObjects.BoundColumns) = b
_bound_attrs(b::HTMXObjects.BoundColumns, dataset::AbstractString) =
    HTMXObjects.bound_columns_attrs(b; dataset)

_as_nt_or_nothing(nt::NamedTuple) = nt
_as_nt_or_nothing(_) = nothing

_ci_str(s::Symbol) = string(s)
_ci_str(s) = s

"""
    with_plot_caption(plot_node, caption::CaptionSpec; plot_id,
                      data_download=true,
                      data_preview=true,
                      download_menu=true,
                      filename_base=nothing,
                      layer_labels=nothing,
                      extra_actions=(),
                      texts,
                      static_image=nothing, alt=nothing, id=nothing,
                      kind=:figure)

Wrap `plot_node` (the result of `to_node(spec; id=plot_id)` or
`auto_remap_node(plot_id, spec; ...)`) in a `<figure>` with a caption header.

The downloads below share one "⬇ Export ▾" button in the caption row, which
opens a menu of them, so they leave the caption's title its room. A figure with
a single download shows it as a plain button, and `download_menu=false` shows
each as its own button. The downloads, in order:
- "⬇ CSV" download (when `data_download=true`): the rows of each dataset that
  draws values. A text layer, an uncoloured region or outline, geometry
  looked up by key and a layer marked `config(data_export=false)` (context
  such as a reference line) draw none, so they get no file of their own,
  unless the figure draws nothing else; a marked layer gets none even then.
  When the plot draws several such datasets, the menu (or the caption row,
  with `download_menu=false`) has one "⬇ CSV · <name>" entry per dataset in
  its place, named by the name the page gave the table
  (`data(rows; name="R")`), else by source (`_s1`, `_s2`, … in layer order),
  or by `layer_labels`, and each entry downloads that dataset's file,
  `<filename_base>_R.csv` or `<filename_base>__s1.csv` (or
  `<filename_base>_<label>.csv`).
  One click starts one download because browsers limit the downloads a page
  starts at once: Chromium drops every download after the tenth within a
  second, and desktop Chrome asks the reader before a second download from one
  click.
- "⬇ PNG" / "⬇ SVG" image download per format in `images` (default `(:png, :svg)`).
  Pass `images=()` or `images=nothing` to disable, or e.g. `images=(:png,)` for one.
  A downloaded image is made for use outside the page: the PNG has twice the
  drawn size, and on a dark page both are drawn in the plot's light look (black
  text on white, the light category colours, the page's font and `--aov-*`
  look), with the plot's zoom, selections and rows as shown
  (`AoV.plotImageURL` in the browser).
- "⬇ HTML" standalone-page download (when `html_download=true`): the whole
  card as one `.html` file via `AoV.downloadPlotHtml`, client-side, no server
  round-trip.

Also added:
- A lazy "Show data" `<details>` rendered below the plot (when `data_preview=true`),
  populated on first expand via the Vega view, with the rows the CSV gives,
  1,000 at a time when there are more. Its rows, and the summary's, are
  hover-linked to the marks drawn from them (aov-use §11f): in the figure's
  `config(link=…)` group by its key, else in a group of the figure's own.
- "Share" clipboard button (when `share_url` is given): copies the absolute
  card URL; appended after `extra_actions` in the caption row.

Each of these controls, and those the browser adds to the figure (the "Show
intervals" switch, the Ribbons | Intervals switch, a map's "Reset zoom", the
frame player), is named after the figure for screen readers: its words without
their symbols, then the caption's title, so on a page of several figures the
Export button reads "Export: Weekly cases" and not "down arrow Export". A
caption without a title lends the figure's `alt`, or else its short summary.

The data tables read like the figure: a column is headed by the label the
figure gives it (its mapping's, a tooltip's or an axis title), else by its name,
and numbers are written in the figure's locale ([`locale_config`](@ref)), rounded
for reading. Sorting uses the exact values, and the CSV download holds them under
the data's column names.

The plot's own Vega-Lite title (if set) is preserved so PNG/SVG exports retain
it; the figcaption sits above the plot, which may visually duplicate. Callers
who don't want that should not set the VL title.

# Keyword arguments
- `plot_id::AbstractString` (required): the same id passed to `to_node` / `auto_remap_node`
- `data_download::Bool=true`: add the "⬇ CSV" download
- `data_preview::Bool=true`: add the lazy preview details below the plot. A table
  in it that is wider or longer than its place scrolls in a frame of its own, so
  the page keeps its width. A table of more than 1,000 rows shows 1,000 at a
  time, with a pager above and below it; a click on a column heading sorts all
  its rows, and the CSV download still gives every row
- `images=(:png, :svg)`: image formats to download; pass `()` / `nothing` to disable
- `html_download::Bool=true`: add the "⬇ HTML" standalone-page download
- `download_menu::Bool=true`: put the downloads into one "⬇ Export ▾" menu;
  `false` shows each as its own button in the caption row
- `share_url=nothing`: when given, append a "Share" clipboard button for this URL
- `filename_base`: base for downloaded filenames (defaults to `plot_id`)
- `layer_labels::Union{Nothing,Dict}=nothing`: map from a table (the name the
  page gave it with `data(rows; name)`, else `_s1`, `_s2`, … in layer order
  through the whole figure) → human label, used in download filenames, the CSV
  entries' names and preview headings. A named table is found by its name or by
  its `_sN` place. In a figure of two plots side by side, the second plot's
  tables count on from the first's (`_s3`, `_s4`). One without an entry of its
  own takes the entry for its number within its plot (`_s1`, `_s2`); a label that
  would then read the same twice gets a number, "Prediction 2".
- `table_columns=nothing`: the columns the "Show data" and "Show summary"
  tables show, in order, each a column name or `name => label`:
  `table_columns=[:year, :effect, :mean => "Mean"]`. Without it "Show summary"
  shows the columns the figure draws or names in a tooltip (and one more where
  rows would otherwise share their keys) and "Show data" every column. A figure
  with several tables takes one list for all, of which each table shows the
  columns it has, or a `Dict` of lists keyed as `layer_labels` is. In the raw
  rows of a summary AoV computed, the value column's name stands for the
  estimate and its bounds. The CSV download keeps every column.
- `extra_actions`: iterable of additional action nodes for the caption row,
  beside the menu
- `texts::PlotTexts`: the words of the caption's "More" toggle, the buttons and the
  menu, the data preview and its summary, and of a standalone HTML download. Left out,
  they are in the language the page declares (HTMXObjects' `__lang__`; German or English),
  and English outside a page. `plot_texts(:de; …)` words single ones (see
  [`plot_texts`](@ref)). The caption's own title, summary and long text are
  `caption`'s. A non-English "More" needs HTMXObjects' `caption_texts`
  (HTMXObjects `d344dfd` or later).
- `static_image=nothing`: the figure's image in a report built from the page's
  markdown, such as HTMXObjects' accessible (PDF/UA) `pdf_report`. By default
  (`nothing`) a report's markdown shows the caption and the figure itself, as
  `<img src="data:image/svg+xml;base64,…" alt=…>`: the SVG that
  `vsave(spec, "x.svg")` writes, rendered by the vl-convert tool while the
  report is written. An ordinary markdown read (`?plain`) keeps the plot's
  `PlotSummary` and renders nothing. A path, URL or `data:` URI shows that
  image instead, in every markdown view; it is the `src` as given, so it must
  resolve where the markdown is rendered. `false` keeps the `PlotSummary` in
  a report too. The browser (HTML) view is the same in every case.
- `alt=nothing`: the figure's text alternative, a description of what the
  figure shows. Defaults to the caption's title and short summary, joined by
  `" — "` when both are set, or whichever of them is set. It is the alt text of
  the figure's image in a report, which a report of a figure whose caption has
  neither needs. In the browser it is the live plot's accessible name: the
  runtime makes it the spec's `description`, which Vega writes as the
  `aria-label` of the plot's `role="graphics-document"` element, so a screen
  reader announces the plot by it. A spec that sets its own `description`
  (`config(description="…")`) keeps that name instead.
- `id=nothing`: the `<figure>`'s id, as in HTMXObjects' `with_caption`. In a
  `numbered` document the caption reads "Figure 3: …" and `ref(id)` cites the
  figure by that number, on the page, in the Markdown and in a `pdf_report`
  PDF. An id starting with `fig-` (`id="fig-posterior"`) is also the figure's
  label for Quarto. `plot_id` stays the id of the plot inside the figure, so
  the two must differ.
- `kind=:figure`: what a `numbered` document counts the caption as, as in
  HTMXObjects' `with_caption`. `kind=nothing` gives the figure no number: its
  caption reads its plain title and the next figure is still "Figure 1".
  `kind=:table` counts it as "Table N:". The figure keeps everything else (its
  report image, alt text and downloads). Outside a `numbered` document it
  changes nothing.
"""
function with_plot_caption(plot_node, caption::CaptionSpec;
                            plot_id::AbstractString,
                            data_download::Bool=true,
                            data_preview::Bool=true,
                            images=(:png, :svg),
                            html_download::Bool=true,
                            download_menu::Bool=true,
                            share_url::Union{Nothing,AbstractString}=nothing,
                            filename_base::Union{Nothing,AbstractString}=nothing,
                            layer_labels::Union{Nothing,AbstractDict}=nothing,
                            table_columns=nothing,
                            extra_actions=(),
                            summary_table=nothing,
                            texts::PlotTexts=_page_texts(),
                            static_image::Union{Nothing,Bool,AbstractString}=nothing,
                            alt::Union{Nothing,AbstractString}=nothing,
                            id::Union{Nothing,AbstractString}=nothing,
                            kind::Union{Nothing,Symbol}=:figure)
    plot_id = _sanitize_id(plot_id)
    _check_figure_id(id, plot_id)
    fname = something(filename_base, plot_id)
    labels_js = isnothing(layer_labels) ? "{}" : _vl_json(Dict(string(k) => string(v) for (k, v) in layer_labels))

    name = _controls_name(caption, alt)
    downloads = _downloads(plot_id, fname, labels_js, texts; data_download, images, html_download)
    actions = Any[_download_actions(downloads, plot_id, texts, download_menu, name)...]
    for ea in extra_actions
        push!(actions, ea)
    end
    if !isnothing(share_url)
        push!(actions, _caption_share_button(share_url, texts, texts.share, name))
    end

    body = Any[render_caption(caption; actions=tuple(actions...), id, kind, _caption_texts_kw(texts)...),
               _report_children(plot_node, caption, static_image, alt)...]

    has_pretty = !isnothing(summary_table)
    columns = _table_columns(table_columns)
    if data_preview || has_pretty
        raw_body = h.div(; class="aov-data-raw-body", id=plot_id * "-data-preview",
                         data_aov_plot_id=plot_id, data_aov_labels=labels_js,
                         (isnothing(columns) ? (;) : (; data_aov_columns=_vl_json(columns)))...)()
        if has_pretty && data_preview
            details = h.details(; class="aov-data-preview", data_mode="pretty",
                                ontoggle="if(this.open) AoV._lazyRenderDataView(this, 'pretty')")(
                h.summary(texts.show_data; _control_aria(texts.show_data, name)...),
                # Browser-only: the markdown view has no raw pane to switch to,
                # and would read the pressed button as "Pretty (pressed)".
                html_only(h.div(; role="group")(
                    h.button(texts.pretty; type="button", class="outline",
                        data_view="pretty", aria_pressed="true", _control_aria(texts.pretty, name)...,
                        onclick="AoV.toggleDataView(this, 'pretty')"),
                    h.button(texts.raw; type="button", class="outline",
                        data_view="raw", _control_aria(texts.raw, name)...,
                        onclick="AoV.toggleDataView(this, 'raw')"),
                )),
                h.div(; data_view="pretty")(summary_table),
                h.div(; data_view="raw")(raw_body),
            )
            push!(body, details)
        elseif has_pretty
            details = h.details(; class="aov-data-preview",
                                ontoggle="if(this.open) AoV._lazyRenderDataView(this, 'pretty')")(
                h.summary(texts.show_summary; _control_aria(texts.show_summary, name)...),
                summary_table,
            )
            push!(body, details)
        else
            details = h.details(; class="aov-data-preview",
                                ontoggle="if(this.open) AoV._lazyRenderDataView(this, 'raw')")(
                h.summary(texts.show_data; _control_aria(texts.show_data, name)...),
                raw_body,
            )
            push!(body, details)
        end
    end
    # The figure carries non-English `texts` for the runtime, which writes the
    # preview contents and the HTML download's `lang` and title.
    h.figure(; _figure_attrs(id)..., _plot_name_attrs(caption, alt)..., _controls_name_attrs(name)...,
               _runtime_texts_attrs(texts)...)(body...)
end

# `table_columns` as the runtime reads it: `[[name, label or null], …]`, or one
# such list per table name.
_table_columns(::Nothing) = nothing
_table_columns(tables::Union{AbstractDict,NamedTuple}) =
    Dict{String,Any}(string(name) => _table_column_list(list) for (name, list) in pairs(tables))
_table_columns(list) = _table_column_list(list)
function _table_column_list(list::Union{AbstractVector,Tuple})
    isempty(list) && throw(ArgumentError("with_plot_caption: `table_columns` lists no column; name the columns " *
        "the data tables show, or leave it out to show them as they are"))
    columns = [_table_column(c) for c in list]
    allunique(first.(columns)) || throw(ArgumentError(
        "with_plot_caption: `table_columns` names a column twice: $(join(repr.(first.(columns)), ", "))"))
    columns
end
_table_column_list(x) = _table_columns_error(x)
_table_column(name::Union{Symbol,AbstractString}) = Any[string(name), nothing]
_table_column((name, label)::Pair{<:Union{Symbol,AbstractString},<:AbstractString}) = Any[string(name), String(label)]
_table_column(x) = _table_columns_error(x)
_table_columns_error(x) = throw(ArgumentError("with_plot_caption: `table_columns` is a list of column names and " *
    "`name => label` pairs, such as [:year, :mean => \"Mean\"], or a Dict of such lists keyed by table; got $(repr(x))"))

# A name no table of the figure has is refused where Julia holds its rows
# (`names`, `_with_row_names`); the runtime says it in the console for others.
_check_table_columns(::Nothing, names, value) = nothing
_check_table_columns(columns, ::Nothing, value) = nothing
_check_table_columns(columns::AbstractDict, names::AbstractVector, value) =
    foreach(list -> _check_table_columns(list, names, value), values(columns))
function _check_table_columns(columns::AbstractVector, names::AbstractVector, value)
    unknown = [name for (name, _) in columns if !(name in names) && name != value]
    isempty(unknown) && return
    known = filter(n -> !startswith(n, "__"), names)
    isnothing(value) || value in known || push!(known, value)
    throw(ArgumentError("with_plot_caption: `table_columns` names $(join(repr.(unknown), ", ")), " *
        "which no table of this figure has; its columns are $(join(repr.(known), ", "))"))
end

# The figure encloses the plot, so a figure with the plot's id is the element
# `document.getElementById(plot_id)` finds, and the downloads and the data
# preview would read the figure instead of the plot.
_check_figure_id(id, plot_id) = id == plot_id && throw(ArgumentError(
    "with_plot_caption: `id` is the figure's id, which `ref` cites, and `plot_id` is the id of " *
    "the plot inside it; give the figure another id, such as id=\"fig-$(plot_id)\""))

# Without `id` the figure has no id attribute.
_figure_attrs(id) = isnothing(id) ? (; class="captioned") : (; class="captioned", id)

"""
    with_plot_caption(nothing, caption; plot_id, texts, id=nothing,
                      kind=:figure, extra_actions=(), share_url=nothing, kwargs...)

The figure of a plot with nothing to draw, so a spec builder that returns
`nothing` when it has no usable rows can hand that straight to
`with_plot_caption`. The figure keeps its caption (title, short summary and the
"More" text), its `id` and its number in a `numbered` document, and in place of
the plot it shows `texts.no_data`: "(no data available)", or with
`plot_texts(:de)` "(keine Daten verfügbar)". The note reads the same in the
browser and in the markdown view, a report's included. Change its words with
`plot_texts(:de; no_data="…")`, which also words a plot's empty data preview.

The note is a `<p class="aov-no-data">` with the id `plot_id`, so a link to the
plot still lands in its figure. The figure has no downloads and no "Show data"
preview, as there is nothing to export or show; `extra_actions` and `share_url`
stay in its caption row. The plot's other keywords (`auto_remap`,
`summary_table`, `static_image`, `alt`, `layer_labels`, `table_columns`, the
download switches and the rest) are accepted and have nothing to act on, so one
call draws either state. An unknown keyword still throws.

A spec whose data has no rows is still drawn as a plot, with its axes and no
marks: such a spec can be the typed-empty start of a figure that `append_data`
or `update_data` fills, or draw rows the page computes in the browser.
"""
function with_plot_caption(::Nothing, caption::CaptionSpec;
                            plot_id::AbstractString,
                            texts::PlotTexts=_page_texts(),
                            id::Union{Nothing,AbstractString}=nothing,
                            kind::Union{Nothing,Symbol}=:figure,
                            extra_actions=(),
                            share_url::Union{Nothing,AbstractString}=nothing,
                            # The plot's keywords, with no plot to act on.
                            data_download::Bool=true, data_preview::Bool=true, images=(:png, :svg),
                            html_download::Bool=true, download_menu::Bool=true,
                            filename_base::Union{Nothing,AbstractString}=nothing,
                            layer_labels::Union{Nothing,AbstractDict}=nothing,
                            table_columns=nothing,
                            summary_table=nothing, auto_remap=nothing,
                            summary_ci=:outer, summary_sigfigs::Union{Nothing,Int}=nothing,
                            static_image::Union{Nothing,Bool,AbstractString}=nothing,
                            alt::Union{Nothing,AbstractString}=nothing)
    plot_id = _sanitize_id(plot_id)
    _check_figure_id(id, plot_id)
    _table_columns(table_columns)       # its form, as with a plot
    actions = Any[extra_actions...]
    isnothing(share_url) || push!(actions, _caption_share_button(share_url, texts, texts.share, _controls_name(caption, alt)))
    h.figure(; _figure_attrs(id)...)(
        render_caption(caption; actions=tuple(actions...), id, kind, _caption_texts_kw(texts)...),
        h.p(texts.no_data; id=plot_id, class="aov-no-data"))
end

# The name of the figure's live plot (snag `live-plots-carry-c4d08c5d`): the
# figure's text alternative, `alt` or else the caption's title and short
# summary, as the report image's alt text reads. The runtime gives it to each
# plot in the figure as its spec's `description`, which Vega makes the
# accessible name (`aria-label`) of the plot's `role="graphics-document"`
# element; a spec that has its own `description` keeps it. A caption with
# neither a title nor a summary names nothing.
_plot_name_attrs(caption, alt) = let name = _report_alt(caption, alt)
    isnothing(name) ? (;) : (; data_aov_description=name)
end

# The name a figure gives the controls AoV draws for it, so a page of several
# figures has no two "Export" buttons alike (snag `aov-figure-chrom-1490d03d`;
# the naming rule is `_control_label` in src/caption_actions.jl): the caption's
# title, else the figure's text alternative (`alt`, or the caption's short
# summary). The figure carries it as `data-aov-name` for the controls the
# runtime adds (Show intervals, Ribbons | Intervals, Reset zoom, the frame
# player, a CSV entry per dataset). A figure with none of them names nothing,
# and its controls read their own words.
function _controls_name(caption, alt)
    for text in (caption.title, something(alt, ""), caption.short)
        _caption_blank(text) || return String(strip(text))
    end
    nothing
end
_controls_name_attrs(name) = isnothing(name) ? (;) : (; data_aov_name=name)

# A figure's downloads in row order, each its button's words, its action and the
# attributes the runtime reads. The CSV button's mark it for the runtime, which
# turns it into one entry per dataset when the plot draws several
# (`AoV._syncCsvEntries`), so that a click starts one download.
function _downloads(plot_id, fname, labels_js, texts; data_download, images, html_download)
    downloads = Tuple{String,String,NamedTuple}[]
    data_download && push!(downloads,
        (texts.csv, "AoV.downloadPlotData('$(plot_id)', '$(fname)', $(labels_js))",
         (; data_aov_csv=plot_id, data_aov_csv_base=fname, data_aov_labels=labels_js)))
    for fmt in something(images, ())
        fmt_str = lowercase(String(fmt))
        push!(downloads, (_plot_text(texts, :image; format=uppercase(fmt_str)),
            "AoV.downloadPlotImage('$(plot_id)', '$(fmt_str)', '$(fname)')", (;)))
    end
    html_download && push!(downloads, (texts.html, "AoV.downloadPlotHtml('$(plot_id)', '$(fname)')", (;)))
    downloads
end

# The downloads as caption-row nodes: one button that opens a menu of them, or,
# for a single download or `download_menu=false`, a button each. The menu is an
# auto popover, so the browser opens and closes it (the button, a click
# elsewhere, Escape, a chosen format) and no scroll box or sticky pane clips it.
function _download_actions(downloads, plot_id, texts, download_menu, name=nothing)
    (download_menu && length(downloads) > 1) || return [h.button(label;
        type="button", class="outline caption-action", _control_aria(label, name)..., onclick, attrs...)
        for (label, onclick, attrs) in downloads]
    menu_id = plot_id * "-download-menu"
    rows = [h.button(label; type="button", _control_aria(label, name)..., popovertarget=menu_id,
                     popovertargetaction="hide", onclick, attrs...)
            for (label, onclick, attrs) in downloads]
    [html_only(h.button(texts.download, " ", h.span("▾"; aria_hidden="true");
         type="button", class="outline caption-action", _control_aria(texts.download, name)..., popovertarget=menu_id)),
     html_only(h.div(rows...; id=menu_id, class="aov-download-menu", popover="auto",
         onbeforetoggle="AoV._downloadMenuToggle(this, event)"))]
end

# The caption's own word ("More") is HTMXObjects' `caption_texts`, which
# HTMXObjects has carried since `d344dfd`. English passes none, so a consumer
# on an older HTMXObjects keeps rendering English captions.
_caption_texts_kw(texts::PlotTexts) = texts.more == _EN_PLOT_TEXTS.more ? (;) :
    (; texts=HTMXObjects.caption_texts(; more=texts.more))

# A pre-rendered plot passed as a tuple of nodes is spliced in, as
# `HTMXObjects.with_caption` does.
_figure_children(plot_node) = (plot_node,)
_figure_children(plot_node::Tuple) = plot_node

# What the figure shows in each view (snag `plot-markdown-st-242cdfc9`, design
# decision `0wwdtwg`, option 1):
# - by default the plot in the browser and its `PlotSummary` in an ordinary
#   markdown read, while a report's markdown (HTMXObjects' `pdf_report`) shows
#   the figure itself as an SVG image with alt text, rendered as `vsave` renders
#   it when the report is written;
# - with a static image, the plot in the browser and the image in every
#   markdown view;
# - with `static_image=false`, the plot and its `PlotSummary` everywhere.
function _report_children(plot_node, caption, ::Nothing, alt)
    children = _figure_children(plot_node)
    sources = _figure_sources(children)
    if isempty(sources)
        isnothing(alt) || throw(ArgumentError(
            "with_plot_caption: `alt` describes the image of the figure in a report, and this " *
            "node holds no AlgebraOfVega plot to draw one from; pass the figure's `static_image`"))
        return children
    end
    alt = _report_alt(caption, alt)
    images = [_ReportImage(s, alt) for s in sources]
    report = length(images) == 1 ? only(images) : h.div(images...)
    (report_view(first(children), report), (report_view(c, nothing) for c in children[2:end])...)
end
_report_children(plot_node, caption, static_image::AbstractString, alt) =
    (map(html_only, _figure_children(plot_node))...,
     _MarkdownView(_static_img(static_image, _figure_alt(caption, alt))))
function _report_children(plot_node, caption, static_image::Bool, alt)
    static_image && throw(ArgumentError(
        "with_plot_caption: `static_image` is an image's path, URL or data: URI, or `false` to keep " *
        "the summary table in a report; leave it out to show the figure itself"))
    # No report image, so `alt` only names the live plot (`_plot_name_attrs`).
    _figure_children(plot_node)
end

# A figure is never decorative, so its alt text, which also names its live
# plot, must say something.
_figure_alt(caption, ::Nothing) = _figure_alt(caption, _caption_alt(caption))
_figure_alt(caption, alt::AbstractString) = isempty(strip(alt)) ? throw(ArgumentError(
    "with_plot_caption: the figure's alt text is empty; pass `alt` describing what the figure shows")) : alt
# The caption's text: its title and short summary, joined by " — " when both say
# something. A blank one (whitespace only) is left out with its " — ", so a
# caption of a summary alone gives that summary, never a leading or trailing
# dash (snag `aov-caption-alt-9b2b65c1`, design decision `0no56j1`, option 1),
# as HTMXObjects' `render_caption` shows it.
_caption_alt(caption) = join(filter(!_caption_blank, [caption.title, caption.short]), " — ")
_caption_blank(s::AbstractString) = all(isspace, s)

# The alt text of the figure's own image in a report. A caption with neither a
# title nor a summary leaves it `nothing`, which fails when a report draws the
# figure, naming `alt`, so a page that never becomes a report is not refused
# for it.
_report_alt(caption, ::Nothing) = let a = _caption_alt(caption)
    isempty(strip(a)) ? nothing : a
end
_report_alt(caption, alt::AbstractString) = _figure_alt(caption, alt)

# Convenience: also accept a NamedTuple/kwargs form so callers don't need to
# import CaptionSpec just to label one plot.
with_plot_caption(plot_node; title, short="", long=nothing, kwargs...) =
    with_plot_caption(plot_node, CaptionSpec(; title, short, long); kwargs...)

with_plot_caption(plot_node, caption::AbstractString; kwargs...) =
    with_plot_caption(plot_node, CaptionSpec(; title=caption); kwargs...)

"""
    with_plot_caption(spec::VegaSpec, caption; plot_id,
                      auto_remap=nothing, summary_table=:auto,
                      summary_ci=:outer, summary_sigfigs=nothing, kwargs...)

Spec-aware dispatch: takes the original `Layer`, `Layers`, `VegaSpec`, or
`VConcat` (not a pre-rendered node), builds the plot internally, and can:

- auto-wire `auto_remap_node` via `auto_remap=(; dims=..., fixed=..., pinned=...)`
  — controls are hoisted **above** the `<figure>` so they appear before the
  caption rather than between caption and plot.
- emit a lazy pretty-summary shell that the AoV runtime fills client-side
  from the live Vega view's already-aggregated columns (`__median__` +
  `lo_<prob>_` / `hi_<prob>_`), when the spec has a PointInterval /
  GradientInterval / DotInterval / LineRibbon analysis (`summary_table=:auto`,
  the default). Pass `summary_table=nothing` to disable, or an explicit node
  to bypass the lazy mechanism.

`texts` (a [`PlotTexts`](@ref)) also sets the channel picker's labels.

`summary_ci` controls which interval is shown: `:outer` (default — widest
band, typically 95%), `:inner` (narrowest), or a `Float64` like `0.8` (closest
prob match — auto path only). A cell is written as the figure's tooltip writes
it, `22 (13–34)`, its digits set by the interval's width, or by each number's own
size where a positive one would read 0, `0.2 (0.02–40)`; `summary_sigfigs=N`
rounds each number to N significant figures instead.

A name in `table_columns` that no table of the figure has throws an
`ArgumentError`. The browser console names it instead when Julia does not hold
the rows: a table read from a URL or still empty, or a pre-rendered plot node.

`id` gives the `<figure>` the id `ref` cites in a `numbered` document, as in
the `plot_node` method; with `auto_remap` the picker stays outside that figure.
`kind=nothing` leaves the figure unnumbered there, as in the `plot_node` method.

`static_image` and `alt` work as in the `plot_node` method; a report draws a
picker figure as `vsave(spec, path; auto_remap)` writes it. The channel picker
is left out of a report's markdown, and of every markdown view when
`static_image` names an image.

Use `mount=:viewport` for long reports, as in `to_node`. The caption and
controls stay in the document while a distant drawing is released.
Remaining `kwargs` are forwarded to the `plot_node` method.
"""
function with_plot_caption(spec::Union{Layer,Layers,VegaSpec,VConcat}, caption::CaptionSpec;
                            plot_id::AbstractString,
                            mount=:eager,
                            auto_remap=nothing,
                            summary_table=:auto,
                            summary_ci=:outer,
                            summary_sigfigs::Union{Nothing,Int}=nothing,
                            table_columns=nothing,
                            texts::PlotTexts=_page_texts(),
                            static_image::Union{Nothing,Bool,AbstractString}=nothing,
                            kwargs...)
    plot_id_s = _sanitize_id(plot_id)

    build() = if isnothing(auto_remap)
        nothing, to_node(spec; id=plot_id_s, mount)
    else
        remap_kw = something(_as_nt_or_nothing(auto_remap), (;))
        _auto_remap_parts(plot_id_s, spec; texts, remap_kw..., mount)
    end
    columns = _table_columns(table_columns)
    controls, plot_node = if isnothing(columns)
        build()
    else
        parts, names = _with_row_names(build)
        meta = _summary_meta(spec)
        _check_table_columns(columns, names, isnothing(meta) ? nothing : get(meta, "value_label", nothing))
        parts
    end

    resolved_summary = if summary_table === :auto
        meta = _summary_meta(spec)
        if isnothing(meta)
            nothing
        else
            opts = merge(meta, Dict{String,Any}("ci" => _ci_str(summary_ci)))
            isnothing(summary_sigfigs) || (opts["sigfigs"] = summary_sigfigs)
            isnothing(columns) || (opts["table_columns"] = columns)
            ll = get(kwargs, :layer_labels, nothing)
            if !isnothing(ll)
                opts["labels"] = Dict(string(k) => string(v) for (k, v) in ll)
            end
            h.div(; class="aov-data-pretty-body",
                  id="$(plot_id_s)-pretty",
                  data_aov_plot_id=plot_id_s,
                  data_aov_summary_opts=_vl_json(opts))()
        end
    else
        summary_table
    end

    figure = with_plot_caption(plot_node, caption;
        plot_id=plot_id_s, summary_table=resolved_summary, table_columns, texts, static_image, kwargs...)

    # `data-aov-fragment` marks the whole card (controls + figure) so the
    # client-side "⬇ HTML" download can clone exactly this subtree.
    isnothing(controls) ? figure :
        h.div(; data_aov_fragment=plot_id_s)(_report_controls(controls, static_image), figure)
end

# The picker's labels and options are noise in a report: left out of every
# markdown view of a figure with a static image, and of a report's markdown
# when the report draws the figure itself.
_report_controls(controls, ::Nothing) = report_view(controls, nothing)
_report_controls(controls, ::AbstractString) = html_only(controls)
_report_controls(controls, ::Bool) = controls

with_plot_caption(spec::Union{Layer,Layers,VegaSpec,VConcat}; title, short="", long=nothing, kwargs...) =
    with_plot_caption(spec, CaptionSpec(; title, short, long); kwargs...)

with_plot_caption(spec::Union{Layer,Layers,VegaSpec,VConcat}, caption::AbstractString; kwargs...) =
    with_plot_caption(spec, CaptionSpec(; title=caption); kwargs...)

# Head extras a captioned fragment needs beyond `vega_head()`: caption-row
# CSS plus the global `sortTable` the lazy "Show data" tables call into, and
# the table CSS that lights the rows of a hovered mark (the tables are linked
# to their figure, `_tableLink` in vendor/aov-runtime.js).
function _caption_head_extra(head_extra::AbstractString)
    io = IOBuffer()
    show(io, MIME"text/html"(), caption_style())
    show(io, MIME"text/html"(), sortable_table_styles())
    show(io, MIME"text/html"(), sortable_table_js())
    String(take!(io)) * head_extra
end

"""
    to_html(spec::VegaSpec, caption; plot_id, auto_remap=nothing, summary_table=:auto,
            title=caption title, head_extra="", kwargs...) -> String

Serialize a full captioned + auto-remap fragment — the `with_plot_caption`
spec form (channel picker + plot + `CaptionSpec` + CSV/PNG/SVG/HTML download
menu + summary table + raw-data preview) — as ONE standalone `.html`
document string. Opening the saved file with no server keeps working: picker
re-facets, CSV/PNG/SVG download, caption/summary render. `kwargs` forward to
`with_plot_caption` (e.g. `filename_base`, `share_url`, `html_download`).

The node form `to_html(plot_node, caption; plot_id, ...)` wraps a
pre-rendered node instead; use it for `signals=`-wired nodes. The page has no
server, so their `htmx.ajax` requests are never sent: the plot still draws its
selections, and a line under it (the `no_server` text of `texts`) says that a
selection here changes only the plot.
`source`, `base` and `runtime` select the `<head>` as in `vega_head`;
`source=:inline` inlines AoV's vendored Vega builds, so the saved file renders
with no network at all. `texts` (a [`PlotTexts`](@ref)) sets the card's
words, as in `with_plot_caption`, and the page's `<html lang>`.
"""
function to_html(spec::VegaSpec, caption::CaptionSpec;
                 plot_id::AbstractString,
                 auto_remap=nothing,
                 summary_table=:auto,
                 title::Union{Nothing,AbstractString}=nothing,
                 head_extra::AbstractString="",
                 source::Symbol=:cdn,
                 base::AbstractString="/vendor",
                 runtime::Symbol=:inline,
                 texts::PlotTexts=_page_texts(),
                 kwargs...)
    frag = with_plot_caption(spec, caption;
        plot_id=plot_id, auto_remap=auto_remap, summary_table=summary_table, texts, kwargs...)
    to_html(frag; title=something(title, caption.title), texts,
            head_extra=_caption_head_extra(head_extra), source=source, base=base, runtime=runtime)
end

to_html(spec::VegaSpec, caption::AbstractString; kwargs...) =
    to_html(spec, CaptionSpec(; title=caption); kwargs...)

function to_html(plot_node, caption::CaptionSpec;
                 plot_id::AbstractString,
                 title::Union{Nothing,AbstractString}=nothing,
                 head_extra::AbstractString="",
                 source::Symbol=:cdn,
                 base::AbstractString="/vendor",
                 runtime::Symbol=:inline,
                 texts::PlotTexts=_page_texts(),
                 kwargs...)
    figure = with_plot_caption(plot_node, caption; plot_id=plot_id, texts, kwargs...)
    to_html(figure; title=something(title, caption.title), texts,
            head_extra=_caption_head_extra(head_extra), source=source, base=base, runtime=runtime)
end

to_html(plot_node, caption::AbstractString; kwargs...) =
    to_html(plot_node, CaptionSpec(; title=caption); kwargs...)

"""
    draws_summary_table(table; value, outcome, group_cols=Symbol[], ci_level=0.95,
                        digits=2, caption=nothing, kwargs...)

Build a "median [lo, hi]" summary table from long-format draws data.

Groups `table` by `[group_cols..., outcome]`, computes `median`, `lo` and `hi`
quantiles of the `value` column at the requested `ci_level`, and pivots wide
so each unique value of `outcome` becomes a column. Each cell renders as
`"median [lo, hi]"` rounded to `digits` decimals.

Column order: `group_cols` in provided order, then outcome columns sorted
alphabetically. Extra `kwargs` are forwarded to `render_table`.
"""
function draws_summary_table(table;
                              value::Symbol,
                              outcome::Union{Nothing,Symbol}=nothing,
                              group_cols::Vector{Symbol}=Symbol[],
                              ci_level::Float64=0.95,
                              digits::Int=2,
                              caption=nothing,
                              kwargs...)
    cols = Tables.columns(table)
    vals = Tables.getcolumn(cols, value)
    group_vecs = [Tables.getcolumn(cols, c) for c in group_cols]

    α = (1 - ci_level) / 2
    fmt(x) = string(round(x; digits=digits))

    if isnothing(outcome)
        groups = Dict{Tuple,Vector{Int}}()
        order = Tuple[]
        n = length(vals)
        for i in 1:n
            key = ntuple(j -> group_vecs[j][i], length(group_cols))
            idxs = get!(groups, key) do
                push!(order, key)
                Int[]
            end
            push!(idxs, i)
        end
        cells = String[]
        for key in order
            draws = [vals[i] for i in groups[key]]
            med = Statistics.median(draws)
            lo = Statistics.quantile(draws, α)
            hi = Statistics.quantile(draws, 1 - α)
            push!(cells, "$(fmt(med)) [$(fmt(lo)), $(fmt(hi))]")
        end
        col_pairs = Pair{Symbol,Any}[]
        for (j, c) in enumerate(group_cols)
            push!(col_pairs, c => [gkey[j] for gkey in order])
        end
        push!(col_pairs, value => cells)
        return render_table((; col_pairs...); caption, kwargs...)
    end

    outs = Tables.getcolumn(cols, outcome)

    groups = Dict{Tuple,Vector{Int}}()
    order = Tuple[]
    n = length(vals)
    for i in 1:n
        key = (ntuple(j -> group_vecs[j][i], length(group_cols))..., outs[i])
        idxs = get!(groups, key) do
            push!(order, key)
            Int[]
        end
        push!(idxs, i)
    end

    cell_by_key = Dict{Tuple,String}()
    outcome_set = Set{Any}()
    group_keys = Tuple[]
    seen_groups = Set{Tuple}()
    for key in order
        gkey = key[1:length(group_cols)]
        ocol = key[end]
        push!(outcome_set, ocol)
        if !(gkey in seen_groups)
            push!(seen_groups, gkey)
            push!(group_keys, gkey)
        end
        idxs = groups[key]
        draws = [vals[i] for i in idxs]
        med = Statistics.median(draws)
        lo = Statistics.quantile(draws, α)
        hi = Statistics.quantile(draws, 1 - α)
        cell_by_key[key] = "$(fmt(med)) [$(fmt(lo)), $(fmt(hi))]"
    end

    outcome_cols = sort!(collect(outcome_set); by=string)

    col_pairs = Pair{Symbol,Any}[]
    for (j, c) in enumerate(group_cols)
        push!(col_pairs, c => [gkey[j] for gkey in group_keys])
    end
    for oc in outcome_cols
        push!(col_pairs, Symbol(string(oc)) => [get(cell_by_key, (gkey..., oc), "") for gkey in group_keys])
    end
    pivoted = (; col_pairs...)

    render_table(pivoted; caption, kwargs...)
end

# --- Cell charts (`cell_charts`, src/cell_charts.jl) ---

"""
    CellCharts

The cells of one `cell_charts` column: `cells[key]` is the `<td>` of the row
`key`. The column's figure goes into the first cell built; every cell after it
refers to it by the column's id, so the figure is sent once per page.
"""
mutable struct CellCharts
    column::CellColumn
    texts::TableTexts
    sigdigits::Int
    total::Any
    label::Any
    text::Any
    sent::Bool
end

Base.keys(c::CellCharts) = c.column.keys
Base.haskey(c::CellCharts, key) = haskey(c.column.rows, key)
Base.length(c::CellCharts) = length(c.column.keys)

function cell_charts(spec, scales=nothing; texts::TableTexts=table_texts(), sigdigits::Integer=3,
                     id=nothing, total=nothing, label=nothing, text=nothing, axis::Bool=true)
    CellCharts(_cell_column(spec, scales; id, axis), texts, sigdigits, total, label, text, false)
end

# A total as the sort value and the CSV field: the exact number, an integral
# one without a decimal point.
_cell_number(x::Real) = isinteger(x) && abs(x) < 1e15 ? string(round(Int, x)) : string(x)

_cell_shown(c::CellCharts, x) =
    isnothing(c.label) ? format_number(x; texts=c.texts, sigdigits=c.sigdigits) : string(c.label(x))

function _cell_text(c::CellCharts, key, rows)
    isnothing(c.text) || return string(c.text(rows))
    parts = get(c.column.parts, key, Pair{Any,Float64}[])
    join(("$(cat): $(format_number(v; texts=c.texts, sigdigits=c.sigdigits))" for (cat, v) in parts if v != 0), "; ")
end

function Base.getindex(c::CellCharts, key)
    col = c.column
    rows = get(col.rows, key, Any[])
    x = isnothing(c.total) ? get(col.totals, key, 0.0) : Float64(c.total(rows))
    shown = _cell_shown(c, x)
    text = _cell_text(c, key, rows)
    chart = h.span(; class="aov-cell", data_aov_cells=col.id, data_aov_key=_vl_json(_vl_safe(key)),
        role="img", aria_label=isempty(text) ? shown : text,
        style="display:inline-block;width:$(col.width)px;height:$(col.height)px;vertical-align:middle")
    js = "AoV.cell(s.previousElementSibling);"
    c.sent || (js = "AoV.cellColumn($(_vl_json(col.id)), $(_vl_json(_wire_spec(col.vl))));" * js)
    c.sent = true
    h.td(; class="aov-cells", data_sort_value=_cell_number(x), data_htmxo_number=_cell_number(x))(
        h.span(; class="aov-cell-total")(shown), " ",
        html_only(h.span(; class="aov-cell-chart")(chart, _inline_script(_runtime_js_at(js)))),
        markdown_only(isempty(text) ? "" : "($text)"))
end

end # module
