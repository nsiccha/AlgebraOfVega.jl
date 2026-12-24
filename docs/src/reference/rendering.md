# Rendering

## Figures and specifications

```@docs
vdraw
to_node
to_vegalite
to_json
to_html
vsave
sdraw
sdraw!
sdraw_file
plot_size
```

## Fixed mark colours

Fixed marks can follow their background with `:background`. For example,
`visual(Scatter; color="#1f6fb5", strokecolor=:background, strokewidth=1.5)`
keeps its blue fill and draws a 1.5 px outline in the background colour.
`color`, `strokecolor` (or `stroke`) and `fill` accept this token. Use
`color=:ink` for the foreground text colour.

In a host-themed browser plot, `:background` follows the local solid page
background, compositing translucent ancestor colours. An explicit
`config(config=Dict("background" => "#182025"))` takes precedence; an explicit
`config.view.fill` supplies the surface inside the plotting area. Theme
changes refresh both foreground and background paint; after changing a
wrapper's CSS, call `AoV.refreshTheme()`. Saved HTML resolves its own page's
background.

A captioned figure's PNG/SVG download is made for use outside the page, in a
document, a slide or print. On a light page it is the figure as shown, on the
same resolved surface. On a dark page it is drawn in the figure's light look:
black text, Vega's default greys and light category colours on white, with the
page's font and `--aov-*` look (a `light-dark()` colour takes its light side).
It keeps the figure's layout and state as shown: its size, its zoom (a pan or
zoom, a legend zoom, a facet panel's own zoom), its legend selection, frame and
rows, and its reference labels in their rows. `:background` paint is white
there. A PNG has twice the drawn size. In the browser,
`AoV.downloadPlotImage(id, format, name, options)` and
`AoV.plotImageURL(id, format, options)` take `options.scale` (pixels per drawn
pixel, default 2 for PNG and 1 for SVG) and `options.theme` (`'light'`, the
default, or `'page'` for the page's own colours).

`vsave`, report images, bare-spec HTML and `theme=:none` use the configured
plot background, white by default. `sdraw` uses the Makie axis background;
`sdraw!` uses the destination axis, including an explicitly configured
`backgroundcolor`. Existing literal colours, `:ink` and palettes keep their
meaning. `:background` is a fixed solid paint, not a palette entry or a
per-pixel eraser over an image, gradient, grid line or another mark.

## Browser assets

```@docs
vega_head
vega_runtime
vega_controls
vega_cdn_urls
vega_sri_hashes
vega_vendor_dir
vegafiles
vega_base
write_vitepress_head
```

## Data updates

```@docs
update_data
append_data
replace_data
remove_data
update_spec
embedded_spec
```

## Channel controls

```@docs
auto_remap_node
mapping_controls
resolve_channels
refine_channels
```

## Captions and summaries

Caption and table integration requires `using HTMXObjects`.

```@docs
with_plot_caption
draws_summary_table
cell_charts
plot_summary_md
PlotSummary
plot_summary_table
plot_texts
PlotTexts
```

## Sharing and downloads

```@docs
clean_share_url
caption_action_inject
caption_share_button
with_caption_share
with_caption_download
summary_share_button
```
