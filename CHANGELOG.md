# Changelog

All notable changes to AlgebraOfVega.jl are documented here, newest first.
Changes before 0.2.1 are recorded in the git history only.

Every landing that adds or changes public API (an export, a keyword, a method,
or documented behaviour a dependant can rely on) bumps the patch digit in
`Project.toml` and adds its entry under a new heading at the top of this file.
An entry that breaks something a dependant relies on says **Breaking:** and
what to change. The minor digit is the breaking one in
[semantic versioning](https://semver.org/) before 1.0.
A package or app that calls that API states the version as its floor, for
example `[compat] AlgebraOfVega = "0.2.1"`. An environment that pins an older
AlgebraOfVega commit is then refused when it resolves, with
`Unsatisfiable requirements detected for package AlgebraOfVega`, instead of
failing at run time with a `MethodError`.

## 0.2.239

- **A ribbon that a page fills draws a line with one x value.** A group with a
  single x has no line or band, so `lineribbon` and `ribbon` draw it as a point
  with its intervals (`single_x_glyph`). Julia chose those groups and marked
  their rows, so a `bands=` table with such a group was refused when it had a
  name, came from `by_url` or held bound columns, and a table filled later drew
  nothing for the group. The browser now chooses them from the rows it draws.
  The glyph follows every `AoV.updateData`, and the Intervals drawing shows each
  group once. The rows no longer carry a `__single_x__` column, in the figure,
  "Show data" or ⬇ CSV. An unnamed table drawn with rows, none of them such a
  group, is lowered as before, without the glyph's layers.

## 0.2.238

- **A very narrow interval no longer gets a long row of digits.** A ratio that is 1
  up to a solver's tolerance read `1.00000000 (1.00000000–1.00000010)`. An interval
  narrower than 1/100,000 of its largest number now has at most four significant
  digits, `1.000 (1.000–1.000)`. The tooltip, the readout, "Show summary" and
  `plot_summary_table` agree. Every wider interval keeps its digits.
- **`config(max_sigdigits=N)`** (1 to 15) sets the most significant digits of all
  intervals of a figure in those four places, as `max_sigdigits` does for
  `HTMXObjects.format_interval`. A number above four shows more of a very narrow
  interval. In a `vconcat` stack, one panel's number holds for all panels. Counts,
  estimates without an interval, `summary_sigfigs` and `sigfigs` are not affected.
- **A word stands before a negative bound instead of a dash:** `−3 (−10 to 2)` in
  place of `−3 (−10 – 2)`, and `−3 (−10 bis 2)` with `locale_config(:de)`, as in
  HTMXObjects' tables. A locale of your own can name the word in
  `config.locale.words.to`. Code or a test that compares these texts has to expect
  the word.

## 0.2.237

- **A positive estimate or bound no longer reads 0 beside its interval.** The
  width of an interval sets one rounding place for its three numbers, so a
  median of 0.2 with bounds 0.02 and 40 read `0 (0–40)`. Where that would write
  a positive number of a positive interval as 0, each number now keeps the
  digits its own size needs: `0.2 (0.02–40)`, as
  `HTMXObjects.format_interval(…; log = true)` writes it. The tooltip, the
  readout, "Show summary" and `plot_summary_table` agree, each row on its own.
  All other rows keep their digits, and so do counts, intervals with a zero or
  negative bound, `summary_sigfigs` and `sigfigs`. Data, downloads and sorting
  keep the exact numbers.

## 0.2.236

- **A table without intervals is no longer captioned as one.** In a figure of a
  `bands=` ribbon or interval and another layer that shares its estimate's
  column, such as lines or observations, "Show data" and "Show summary" wrote
  "Median (95% credible interval)" above the other layer's table too, where each
  cell is one number. That table now has no caption, and its `caption` from
  `plot_summary_table` is `""`.

## 0.2.235

- **Values that differ only by rounding get the axis of one value.** A change
  from baseline of −100% computed in two ways can give −100.00000000000001 and
  −99.99999999999999. The y axis then read −100.00000000000001,
  −100.00000000000000, −99.99999999999999. It now reads −200 to 0, as for two
  values of exactly −100. The same holds for an x axis and a continuous
  colour, in `vdraw`, `vsave` and bare `to_html(spec)` pages. Values count as
  one when they lie within 2.2e-13 of each other relative to the larger.

## 0.2.234

- **Keyboard readouts keep dates on the right day.** When a date column
  has a name such as `time.day`, `focus` and `stops` now use the same time
  zone as the plotted dates. Choosing many stops on a chart also avoids
  searching every row for each stop.

## 0.2.233

- **A plot kept across a swap takes the new figure's name.** When an htmx
  swap brings a figure of the same plot id and structure, the plot stays and
  only its rows change. A screen reader went on announcing it by the caption
  of the figure it was first drawn in: over 1 posterior draw, beside a caption
  that said 2. The plot is now named as a new drawing in that figure would be:
  by the spec's own `description`, or else the figure's `alt` or caption. An
  `update_spec` that changes only rows reads the name again too.

## 0.2.232

- **A colour legend highlights interval bars with their series.** When
  `Rangebars` or `Errorbars` share a colour field and legend with a line or
  point layer, selecting a group dims the other groups' bars and whiskers to
  15% of their usual opacity. Clearing the selection restores each part's
  original opacity. A figure made entirely of interval bars still has no
  automatic legend selection.

## 0.2.231

- **A ribbon filled in the browser can switch to intervals.** A
  `lineribbon(bands=…)` or `ribbon(bands=…)` with a typed empty numeric x
  column offers **Ribbons | Intervals** once it has 1 to 12 distinct x values.
  Row updates refresh group spacing and overlap, including on figures that
  already had the switch. The `intervals=` rule chooses the drawing after
  each update until the reader picks one. Empty or denser batches show
  ribbons alone and keep the reader's choice for when the switch returns.
  Julia's `ribbon_view` still reports the drawing available at export.

## 0.2.230

- **Text after a chart stays visible when a label contains `<!-- <script>`.**
  Browsers could read the rest of the page as part of the chart's script.
  The label now keeps its exact value on the page and in saved HTML cards,
  including cards with rows fetched by URL.

## 0.2.229

- **A step chart can show every series at any x.** With `config(readout=(; hold=true))`
  the readout lists the value each `step-after` line or band holds at the
  pointer, also between rows and after a line's last row. Before, two lines that
  jump at different x were listed one at a time. The page still gets each row
  once. A row whose y is missing ends its line's value.
- **The arrow keys can stop at chosen x values.** `stops=[10, 60, 300]` in the same
  options replaces the stop at every row, and `focus=60` opens the readout there
  when the keyboard reaches the plot. An open readout then also survives a resize.
- **A column's text can follow a value in the readout.** `note=:count` turns
  `Start: 63.2` into `Start: 63.2 · 24/38`.
- **A line's missing value no longer reads as `0`.** The readout listed a row
  whose y is missing as zero. It now reads the nearest row that has a value.

## 0.2.228

- **Wide tooltips stay in view.** When a plot's default tooltip fits the
  window but neither side of the pointer, the runtime shifts it inside the
  visible area. This works on the page and in an open dialog.

## 0.2.227

- **A ribbon's interval view describes each point and interval at its observed x.**
  On linear and log axes, `lineribbon` and `ribbon` space groups apart for
  readability. The accessible labels in the browser and in SVG exports now
  give the same forecast step for every series at that step. The spacing,
  tooltips and any explicit `description` encoding are unchanged.

## 0.2.226

- **A figure drawn on approach reserves space for the rows that fit its frame.**
  With `mount=:viewport`, the browser adjusts the initial `plot_size` estimate
  for panels that wrap or reflow, including when the frame changes width before
  the first draw. Following a link past a narrow figure could otherwise move
  the destination by several screens. Labels and legends can still change the
  final height. Once drawn, the figure keeps its measured space when off screen.

## 0.2.225

- **A `bands=` figure that states only its widths names its point in the tooltip.** With
  `lineribbon(bands=[:q025 => :q975], probs=[0.95])` the tooltip read `Stays: q50 (95% interval)`,
  the centre column's name beside the worded interval. It now reads `Stays: median (95% interval)`,
  as for raw draws and as the summary caption already did (snag `bands-probs-with-2ad7b879`). The
  same holds for `pointinterval` and `ribbon`. A centre column that holds anything but a median
  needs `point=:mean`, or no `probs=`: without it the tooltip names the columns, as before.
- **A centre column called `mean` is a mean without `point=:mean`,** in the tooltip and in the
  summary caption, which called it the median. Both follow the locale (`Mittelwert`).
- **An empty axis title leaves no colon in the tooltip.** `mapping(:month, :q50 => "")` read
  `: q50 (95% interval)`, and now `median (95% interval)`. Raw draws too.

## 0.2.224

- **Dodged marks stay side by side when each panel has its own category axis.**
  With `config(facet=(; linkyaxes=:none))` and a fixed panel height, the colours
  of a horizontal `pointinterval` could land on one line away from the label.
  Each panel now spaces the groups around its own label. The same applies to
  `linkxaxes=:none` with a fixed or fitted width and to explicit dodges.

## 0.2.223

- **Two plots side by side: each ⬇ CSV entry saves its own table.** When a figure held two plots
  (`hconcat`, `vconcat` or `concat` in one spec) and one had facets, two tables could both be called
  `_s1`. The second one's entry then saved the first one's rows, under the same file name. Tables are
  now numbered through the whole figure, as they already were without facets: the first plot's stay
  `_s1`, `_s2`, and the next plot's are `_s3`, `_s4`. The CSV entries, the file names, "Show data",
  "Show summary", `layer_labels`, `table_columns` and `plot_summary_table`'s `labels` all use these
  names (snag `side-by-side-plo-e4adf7d9`).
- **Breaking for a figure whose faceted plot comes before another table:** that table's number moves
  up. Tables that were `_s1`, `_s2`, `_s2`, `_s3` are now `_s1` to `_s4`, so an entry `"_s3"` in
  `layer_labels` or `table_columns` names the third table, not the fourth. Figures of one plot with
  one dataset, and figures without facets, keep their names.
- A table that counts on and has no `layer_labels` entry of its own still takes the one for its number
  within its plot, as before. Two tables that would read alike are told apart by a number:
  "Prediction" and "Prediction 2", `plot_Prediction.csv` and `plot_Prediction_2.csv`.
- **A table's columns are headed by the labels of its own plot.** A column without a label was headed
  by the label the same column had in the plot beside it. It now keeps its name, in the browser and in
  `plot_summary_table`. Stacked panels that share their x axis still share its title.

## 0.2.222

- **A facet the channel picker leaves alone is drawn as authored.** Every pick, a recolour too,
  rewrote the row and column facets, so they lost their authored header settings
  (`config(encoding=Dict("row" => Dict("header" => …)))`), their title and their panel order
  (`sorter(…)`), and each column of a figure with a Y scale per column got row headings of its own.
  A facet that still shows its authored field, or its authored combination of fields, now keeps all
  of these. Another field takes its picker label and default headings, as before. An axis title
  that all panels share, and a heading that `config(facet=(; ylabels, xlabels))` moves to the axes,
  no longer disappear when a pick changes that facet or axis (snag `remap-repeats-ro-8de07437`).

## 0.2.221

- **Facet panels with their own categories have the size those categories need.** With
  `config(facet=(; linkyaxes=:none))`, a reference line such as `visual(VLines)` made every panel one
  empty 20 px step too high, and a category column with a `.`, `[`, `]`, `'`, `"` or `\` in its name
  made the panels 0 px high. The same held for widths with `linkxaxes=:none`. Both are right now, in
  `vdraw` and in `vsave` (snag `facet-panel-heig-ae6cca9c`).
- **Such a facet can have a colour bar.** The figure failed to draw. The bar, which all panels share,
  has its normal full length.
- **`vsave` needs the vl-convert build
  [`aov-legend-35501b45e807`](https://github.com/nsiccha/vl-convert/releases/tag/aov-legend-35501b45e807)
  for this.** The repair is in the Vega-Lite compiler, so AoV no longer patches these panels itself. An
  older build draws the wrong sizes, and fails for such a facet with a layer that has no y.
- The default title of an `argmax` or `argmin` encoding shows the column's name without the
  backslashes that escape it.

## 0.2.220

- **An axis title no longer runs through a long label.** Labels are drawn whole, but Vega puts an
  axis title at most 200 px from its axis, so beside a longer category label the title was drawn
  across the text, in `vdraw` and `vsave`, on every side of the plot. The title now stands beyond
  the longest label, and such a figure is wider, or higher, by about the title's height. Figures
  whose labels end within 200 px are unchanged. An authored `maxExtent` is kept, for example
  `config(config=(; axis=(; maxExtent=200)))` (snag `axis-title-over-441df974`).

## 0.2.219

- **Long row headings no longer run into each other.** In the browser (`vdraw`), the turned heading
  of a `row=` panel that is longer than the panel and the gap below it now breaks at its spaces into
  as few lines as fit there. Where a heading would take more than three lines, or one of its words is
  longer than the panel is high, all of the figure's row headings stand level beside their panels, as
  with the 20 px panels of a single category. No word is cut, headings that fit are drawn as before,
  and an authored header `labelAngle` or `labelLimit` is kept (an upright `labelAngle` still breaks).
  `vsave` files and `sdraw` are unchanged (snag `row-facet-headin-b5e7ed9f`).

## 0.2.218

- **A facet with its own categories in each panel is drawn at its default height.** With
  `config(facet=(; linkyaxes=:none))` and a category y axis, a scatter plot without a `height` was
  blank in `vdraw` and on a `to_html(spec)` page, and the console said `datum is not defined`. The
  same held for `linkxaxes=:none` with a category x axis and no `width`. The panels are now drawn,
  each as high as its categories need, and the pointer finds the nearest point in each.
- **Such a facet can have a layer without a y.** A text layer with only an x failed with
  `Unrecognized signal name: "child_height"`, also in `vsave`. Its texts stand at half the panel's
  height, as in other facets.

## 0.2.217

- **An ECDF leaves out rows without a known value.** `visual(ECDFPlot)` in `vdraw` counted a
  `missing`, `NaN` or infinite value as the smallest one: for `missing, 1, 2` the curve was at 0.67
  at the value 1, where half of the known values lie. The shares are now those of the known values,
  as `linear()` and `smooth()` leave such rows out, so **a figure of data with missing values
  shows different shares**. This also holds for rows from `by_url` and `update_data`. A group
  without any known value has no curve and no legend entry.
- **Picking another X column for an ECDF draws that column's curve.** The channel picker kept the
  order and the shares of the column before.
- **The y axis of an ECDF in panels spans the curves again.** From 0.2.216 on it was fitted to the
  figure's other layers alone: beside points of one height all curves were flat.

## 0.2.216

- **An ECDF curve rises from 0.** `visual(ECDFPlot)` in `vdraw` began each curve in mid-air, at the
  share of its smallest value: at 0.5 for a group of two. It now starts with a vertical rise from 0
  there, as in `sdraw`, so the share axis starts at 0 too; it began at the lowest first share. The
  readout still gives the share at the smallest value.
- **An ECDF group whose rows all hold one value is drawn as the other curves are.** Its jump was a
  separate, thinner `rule` mark. It now takes the line's width, dash and tooltip, and the readout
  lists it. A figure with such groups is one `line` unit instead of a `layer` of two, so code that
  reads the ECDF out of `to_vegalite(...)["layer"]` finds it at the top level.
- **An ECDF with `col=`, `row=` or `layout=` and no colour is drawn.** Vega-Lite could not compile it.

## 0.2.215

- **An interval's column name no longer joins a labelled axis title.** With a point
  mapped as `:mid => "Difference (%)"` and unlabelled `Rangebars` on the same axis, the
  title read "Difference (%), lo". It now reads "Difference (%)". This holds for
  `Rangebars`, `Errorbars` and `BoxPlot` in `vdraw` and `vsave`, as it already did for
  other marks: once a layer labels a shared axis, layers without a label add nothing.
  Two different labels are still joined, and tooltips still name the columns (snag
  `layer-a-labelled-978a5924`).

## 0.2.214

- **A link to a place in the open page no longer loads the page again under `share_params`.** When
  `links` named the open page itself, the browser runtime added the shared values to `#term`, `#`
  and `A.html#term` on `A.html`. The first click then loaded the page again and reset every input
  that is not shared. Such a link now keeps the address the page already has, so `links` may list
  every page of a report family. A link that names the open page without a fragment still loads it,
  with the shared values.

## 0.2.213

- **`config(intervals=false)` leaves the "Show intervals" switch out of a figure** whose
  intervals are part of its message, such as a finished figure captured as a picture. The
  intervals stay drawn, and a ribbon keeps its Ribbons | Intervals switch. The switch stays
  the default everywhere else. In a `vconcat` stack a panel with it keeps its intervals
  while the switch hides the other panels'. `intervals_switch(spec)` reports it as
  `why_not=:turned_off` (snag `draw-a-finished-2da96c6a`).
- **A printed page leaves out a figure's buttons**, which paper cannot press: "Show
  intervals", Ribbons | Intervals, the caption row's buttons ("⬇ Export ▾"), the frame
  player's ▶ and slider, a map's "Reset zoom" and a data table's page buttons. The frame's
  label and the pager's "Rows 1–1,000" stay.

## 0.2.212

- **`config(encoding=…)` settings reach only the layers that have the channel.** An
  override that only adjusts a channel (`axis`, `scale`, `title`, …) was written into
  every layer. Beside a `VLines` rule, `config(encoding=(; y=(; axis=(; ticks=false))))`
  gave the rule a `y` without a field, and Vega-Lite logged `Dropping … from channel "y"`
  on every render (snag `config-encoding-1f94e488`). `scales(X/Y=…)` and
  `config(axis=(; limits))` already worked this way. An override that defines its channel
  (`field`, `datum`, `value`, `condition`, `signal` or `aggregate="count"`), a `tooltip`
  list and `nothing` still reach every layer. A setting for a channel that no layer has is
  still written, so Vega-Lite's warning names it.

## 0.2.211

- **A fitted figure fills its frame when its axes need little room.** The browser
  runtime sets aside 30 px for each panel and 30 px for the row before it has drawn
  anything. It narrowed a figure that needed more, but never widened one that needed
  less: two maps side by side without axes left 56 px of a 656 px frame empty, and
  heatmaps with one-digit tick labels 28 px (snag `on-algebraofvega-02179d03`). Such a
  figure now widens to its frame after its first drawing, so **its panels are a few
  pixels wider than before**, and with an `aspect` a little higher too. A figure that
  already filled its frame, one with an authored width, and one whose authored height
  caps its `aspect` are drawn as before.

## 0.2.210

- **An ECDF group whose rows all hold one value has the colour of the other curves.** Its vertical
  jump was black, and hard to see on a dark page. A colour set or mapped in the figure still wins.

## 0.2.209

- **The category axis of an interval chart takes its title.** `pointinterval`, `gradient_interval`
  and `dotinterval` drew that axis without a title, whatever the figure said. Now it shows the
  mapping's label (`mapping(:dose => "Dose (mg)", :v)`), a scale's `label`,
  `config(axis=(; xlabel, ylabel))`, `config(facet=(; xlabels, ylabels))` or a raw
  `config(encoding=…)` title, as on every other plot. **A figure whose mapping labels its
  categories gets an axis title it did not have**; `y=:parameter => ""` hides it. Categories
  without a label stay untitled, until a reader picks another column for that axis.
- The point-interval drawing of `ribbon` and `lineribbon` titles its x axis as the ribbon does. It
  took the mapping's label and dropped a title from `scales`, `config(axis=…)` or
  `config(encoding=…)`.

## 0.2.208

- **The band of `linear()` follows its line in the channel picker.** A pick that groups the points
  differently or changes an axis, and new rows from the page, left the band where the old rows had
  put it. The line and the band now both come from GLM.jl, as those of `smooth()` come from
  Loess.jl. After such a change the browser fits the line anew and the band goes.
- **Panels picked for a coloured `smooth()` hold their own curve.** In a figure drawn without
  panels, each new panel drew the curves and bands of all groups (since 0.2.206).
- The line of `linear()` moves with an axis the reader picks. It stayed on the old variable.
- `linear()` with a band leaves out missing, `NaN` and infinite values. It stopped with an error.
- **`linear()`, `smooth()` and `density()` refuse `weights=` in `vdraw`.** They drew the
  unweighted figure without a message. **Breaking:** a call that passes them now stops with an
  error. Leave them out, or use `sdraw`, which weights `linear()` and `density()`.

## 0.2.207

- **Captions, menus and channel pickers speak the page's language.** On a page that declares
  German (HTMXObjects' `__lang__ = "de"`), their words are German without `texts=plot_texts(:de)`.
  Any other language, and a figure drawn outside a page, gets the English words. `texts=` still wins.
- **`density()` takes its options in `vdraw`.** `bandwidth`, `npoints`, `datalimits` and
  `direction` were ignored without a message, while `sdraw` used them. A curve with a function
  as `datalimits` is computed in Julia and takes new rows through `update_spec` only. `vdraw`
  refuses a `kernel` other than the normal one.
- A `density()` in panels leaves out missing, `NaN` and infinite values. It stopped with an error.
- **Short log axes have labels.** Where fewer than three of the values 1, 2 and 5 times a power of
  ten lie on a log axis, it is labelled in even steps: 0.8, 1, 1.2 over 0.8–1.3 (it had the label 1
  alone) and 2.5, 3, … 4.5 over 2.1–4.9 (it had none). Listed tick values stay as they are.
- **The tooltip of a plot in an open dialog shows.** It lay behind a dialog opened with `showModal()`,
  a popover or a full-screen element. A dialog closed from the keyboard takes its tooltip along.
  A page that moved or raised `#vg-tooltip-element` itself can stop doing so.
- **`vegafiles()` and `vega_base(assets)`.** An HTMXObjects app serves AoV's browser files at
  `assets/aov`, cached for a year, with `vegafiles()`. `vega_base(assets)` gives their address
  beside HTMXObjects' own files, for `vega_head(; source=:vendor, base, runtime=:linked)`.
- **`pointinterval(continuous=true)`** draws each interval at its own number or date, on an axis
  that takes a log scale, zooms, and is shared with a line or points over the same column. Without
  it, categories stay evenly spaced, numbers and dates too. Colours at one position lie over each
  other there; `dodge_x` and `dodge_y` are refused.
- **`pointinterval(linewidth=(1.5, 4))`** sets the width of the interval lines in px, widest
  interval first; one number sets all.
- **`vsave(…; config=…)`** draws the file in a given look, a Vega-Lite config such as a page's
  theme. What the figure sets itself wins.

## 0.2.206

- **The band of `smooth()` lies around its line in `vdraw`.** The band was an estimate of its
  own and could miss the line where y changes steeply or the points are unevenly spread in x.
  Loess.jl now computes both, so `vdraw` draws the line and the band `sdraw` draws, and
  `degree` and `npoints` reach `vdraw` too. **Every `smooth()` line changes a little and
  every band changes.** Rows with a missing or infinite value are left out, and a group too
  small to estimate its scatter has a line without a band. The axes are titled by the columns
  mapped, no longer "y, y_lo, y_hi".
- **After a pick or new rows, the browser fits the line and the band goes.** A page cannot run
  Loess.jl. When a reader regroups the points or changes an axis in the channel picker, or the
  page sends rows (`append_data`, `update_data`), the line is the browser's own fit, as it was
  before, and the band is removed instead of staying where the old rows put it. The authored
  pick, and `update_spec`, bring both back. An animated figure, one with `config(select=…)` or
  `config(transform=…)`, one that follows a click selection, a layer with its own transform, a
  table the page computes, and a faceted figure of a `by_url` or named table have the browser's
  line, without a band, from the start.
- **A `linear()` or `smooth(interval=nothing)` drawn alone in facets has its line in every
  panel**, also after a pick. It drew one line per colour over all rows, in a panel without a name.
- A faceted `smooth(interval=nothing)` drawn alone refuses `append_data` and `update_data` with an
  error in the browser's console, as a faceted `smooth()` with its band already did. Send
  `update_spec`.
- After another x or y is picked, the `smooth()` line is fitted over that axis. It vanished.
- AlgebraOfVega needs Loess.jl from <https://github.com/nsiccha/Loess.jl> (branch `dogfood`)
  for bands of many points: the registered 0.6.6 needs memory that grows with the square of
  their number, about 500 MB at 4,000 points, and is inaccurate for x far from zero. An
  environment on Julia 1.10, which ignores `[sources]`, adds that branch itself.

## 0.2.205

- **The band of `smooth()` has the level it is given.** The default 95 % band used the
  factor of a 90 % one, every level was rounded to one of four factors, and the standard
  error counted each point of the window in full, whatever its weight. On flat simulated
  data the default band held the true value about 80 % of the time; it now does so 95 %
  of the time, and other levels match theirs. **Every figure with a `smooth()` band gets
  a wider band.** Its centre and the line are unchanged, so the band can still miss the
  line where y changes steeply or the points are unevenly spread in x. Where a single
  point carries nearly all the weight, the band is left out.
- **Breaking:** `config(facet=(; linkxaxes, linkyaxes))` with a value that `vdraw` cannot
  draw is an `ArgumentError`. It was ignored, so `linkyaxes=:rowwise` or a typing error
  drew one shared axis. Use `:all` (or `true`) for one axis in every panel and `:none`
  (or `false`) for one per panel. `sdraw` still takes `:rowwise`, `:colwise` and `:minimal`.
- **Breaking:** `write_explorer_assets` is gone. It wrote an older copy of the data
  explorer's browser code. Use `explorer_widget`, or `explorer_js` with
  `explorer_data_init_js`.

## 0.2.204

- **A plain mark's tooltip rounds its numbers.** Hovering a point, line, bar or
  range wrote every number at up to twelve significant digits, `68.8924938596`.
  A tooltip number without a format now reads as the readout and the tables
  under a figure write a plain value: a whole number exactly, `2,243,517`, any
  other at four significant digits, `68.89`, and from 10,000 on in its unit,
  `22.43k`, German `22,43 Tsd.`. A year stays `2015`. This covers generated and
  hand-written tooltip rows of `"type": "quantitative"`, cell charts, bare
  `to_html(spec)` pages and the mark descriptions screen readers read (snag
  `aov-plain-mark-t-e9c27e85`).
- A row's own `format` stays, and so do the edges of a histogram's bins. For a
  whole figure, `config(config=(; tooltipFormat=(; numberFormat=".6~r")))` sets
  another format, and `".12~g"` gives the former digits.
- The rows, the ⬇ files and the lowered spec keep the exact values, so a page
  that draws the spec without AoV's runtime shows Vega-Lite's own digits.

## 0.2.203

- **The channel picker names its dimensions as the figure's mapping does.** A
  dimension given to `auto_remap_node`, or in `auto_remap=(; dims)`, by its
  field name alone takes the mapping's label (`color=:dose => "Dose group"`), as
  do a `fixed` field and an `axes=true` field that `dims` does not list. The
  picker, the legend and the facet headers all show it. The first showed the
  bare field name and the others "Dose", the first two in the figure as well. A
  field without a label reads as its name does, `dose_group` as "Dose Group". A
  label written in `dims` is used as before.
- `resolve_channels` has `labels`, a `Dict` of field name to label for the
  dimensions and `fixed` fields given without one.
- **The picker's help line is written for the figure's readers** and follows
  `texts`, in German with `plot_texts(:de)`; it was English in every locale.
  `plot_texts(; picker_hint="…")` replaces it and an empty one leaves it out.

## 0.2.202

- **`vdraw` draws a list of columns.** `mapping(:x, [:a, :b]; color=dims(1))` wrote the
  list itself as a constant position; it now draws every column, as AlgebraOfGraphics
  and `sdraw` do. `dims(1)` works on every named channel (`color`, `col`, `row`,
  `layout`, …) and takes a `renamer` and a label, and two lists draw side by side or,
  with a row `[:c :d]`, in every combination. The plot's rows are a long table with the
  columns `value` and `column`. A list that cannot be drawn is an `ArgumentError` that
  says why: over a `by_url`, named or `bound(…)` table, of numbers with categories,
  beside `bands=`, and in a summary such as `density()` without `dims(…)`.
- **A column's own label titles it in `vdraw`.** The `label` metadata of a column
  (`colmetadata!(df, :x, "label", "Dose (mg)")` of DataFrames) titles its axis, legend,
  panels and tooltip row, as in `sdraw`, where `vdraw` showed the column's name. A
  label in the mapping still wins; `:x => "x"` keeps the name.

## 0.2.201

- **`vdraw` applies a function in a mapping.** `mapping(:dose => log10 => "log10 dose")`
  drew the dose itself under the label "log10 dose"; it now draws the logarithm, as
  AlgebraOfGraphics and `sdraw` do. This holds for every channel (`x`, `y`, `color`,
  `text`, `col`, `row`, `layout`, …), for the analyses, the channel picker and
  `vsave`. `(:a, :b) => f` maps several columns, `(:a, :b)` alone draws them as
  categories, and `direct(values)` with one value per row draws those values. The
  plot's rows hold the result as a column, `dose_computed`; without a label the title
  stays the column's name.
- **Breaking:** a function that cannot reach the drawn rows is an `ArgumentError`,
  where the plain column was drawn: over a `by_url` or named table and, at render, a
  `bound(…)` one, whose rows the page brings, and on the value of a `bands=` summary,
  whose bands are columns of their own. Compute the column in the table instead. So is
  a second function in one selector, `:x => f => g`: compose them, `:x => (g ∘ f)`.

## 0.2.200

- **A figure of one labelled reference layer keeps its panels.**
  `data(refs) * mapping(:level; text=:name, col=:site) * visual(HLines)` drew
  one panel with every site's line and label in it. It now draws one panel per
  site, each with its own line and label, as it does beside a second layer. The
  same holds for `VLines`, `HSpan` and `VSpan`, and for `row=` and `layout=`.

## 0.2.199

- **A summary table lists its rows in the order the figure draws them.** Where
  the figure states an order for a key's values, "Show summary" and
  `plot_summary_table` follow it: a `sorter`, `renamer` or `presorted` mapping,
  `scales(…=(; categories))`, or a Vega-Lite `sort` (a list, `null`,
  `"descending"` or a column to sort by). They sorted the values by their text,
  so a table of building years began with "1910–1934" under a chart that begins
  with "bis 1909". Tables of figures that state no order are unchanged.

## 0.2.198

- **A one-layer plot split only into rows fits its frame.** With
  `mapping(…; row=:s) * visual(Scatter)` the plot was drawn wider than its frame
  by the row labels and the y axis, 80px in a 607px frame, and scrolled
  sideways. Its panels now narrow to make room for them, as they did with two
  layers.

## 0.2.197

- **The label of an `HLines` or `HSpan` layer stands at the right end of each
  panel in a faceted figure**, as it does in an unfaceted one. With `col=`,
  `row=` or `layout=` it stood at every panel's left edge, over the y axis tick
  labels.

## 0.2.196

- **A predictive histogram's axes and bin ranges are in the figure's language too.**
  `ppc_histogram(...) * locale_config(:de)` titles its axes "Wert" and "Anzahl",
  where they read "Value" and "Count", and writes a bin's range as `[0,5; 1)`,
  where it read `[0.5, 1)`. English figures are unchanged, and a title
  the figure sets, with `config(axis=(; xlabel, ylabel))` or a scale's `label`, is
  never replaced. The words are `value` and `count` of `config.locale.words`.

## 0.2.195

- **A predictive histogram's tooltip and legend are in the figure's language.**
  `ppc_histogram(...) * locale_config(:de)` reads "Klasse", "Beobachtet",
  "Prädiktiver Median" and "95%-Intervall", where it read "Bin", "Observed",
  "Predictive median" and "95% interval" over German numbers. The tooltip and the
  legend use the same words. English figures are unchanged, and a label written
  with `visual(label=…)` is never replaced. The words are `bin`, `observed`,
  `predictive_median` and `band` of `config.locale.words`, which a figure can
  replace: `config(config=(; locale=(; words=(; observed="Survey"))))`.

## 0.2.194

- **An interval or ribbon tooltip's title is in the figure's language**, as its
  numbers are. With `locale_config(:de)` the estimate row reads
  `Level (cm): Mittelwert (95%-Intervall)` or `Level (cm): Median (95%-Intervall)`,
  where it read `Level (cm): mean (95% interval)`. English figures are unchanged,
  and a `bands=` figure that does not state `probs=` and `point=` still names its
  columns, `Level (cm): q50 (q025–q975)`. The words are `config.locale.words`
  (`median`, `mean`, `interval`), which a figure can replace:
  `config(config=(; locale=(; words=(; interval="{point} ({width} credible interval)"))))`.

## 0.2.193

- **A captioned figure's "Show data" and "Show summary" tables read like the
  figure.** A column is headed by the label the figure gives it (its mapping's,
  a tooltip's or an axis title), else by its name; the columns AoV computes read
  "Median", "95% lower", "95% upper". Numbers are written in the figure's locale
  (`locale_config`) at four significant digits, and whole units are never cut:
  `8,211`, `1.234.567`, a year `2015`. A category's number code is not grouped,
  and two keys of a summary that would read alike get more digits. Sorting uses
  the exact values. The ⬇ CSV files keep the data's column names and exact
  values.
- **Breaking:** a summary's cells are written as the figure's tooltip writes
  them, `22 (11–33)` and German `−0,079 (−0,120 – −0,038)`, in place of
  `22 [11, 33]`, in the pane and in `plot_summary_table`. The interval's width
  sets the digits, and a compact unit is used where the tooltip uses one. A cell
  without an estimate reads `–`, and one without both bounds shows the estimate
  alone. The caption reads "Median (95% credible interval)". `summary_sigfigs`
  and `sigfigs` now default to `nothing`; a number still rounds each value to
  that many significant digits.
- **Breaking:** "Show summary" and `plot_summary_table` list the columns the
  figure draws or names in a tooltip, and one more where rows would otherwise
  share their keys. They listed every column of the rows.
- New `with_plot_caption(…; table_columns=[:year, :effect, :mean => "Mean"])`
  chooses, orders and labels the columns of both tables. A figure with several
  tables takes one list for all or a `Dict` of lists keyed as `layer_labels` is.
  A name no table of the figure has is an `ArgumentError`.
- `plot_summary_table`'s entries have a new last field `columns`, each column's
  name and its heading in the figure, for `render_table(t.table; t.columns)`.
  `table` keeps the data's names and exact keys. `label` is `nothing` for a
  merged figure's only summary, which had the internal name `_s1`.
- A figure's only table has no `_s1` above it, unless `layer_labels` names it.
  "Show summary" leaves out the rows of a faceted figure's reference line, as
  "Show data" does. An open table is built again after a channel pick.
- `plot_texts` has `lower` and `upper`, the headings of a computed interval's
  bounds; both take `{width}`.

## 0.2.192

- `write_vitepress_head(path, public_dir)` sets up a VitePress or
  DocumenterVitepress site for figures in one call. It copies the runtime and
  stylesheet into the site and writes the TypeScript module whose
  `vegaHead(base)` returns the `head` entries for `config.mts`.
  `source=:vendor` copies the Vega scripts too, so the site needs no CDN. A
  figure card saved from such a site carries the runtime and stylesheet, which
  hand-written entries without `data-aov-vendor` leave out.

## 0.2.191

- `linear()`, `smooth()` and `visual(ECDFPlot)` follow their layer's `col=`,
  `row=` and `layout=`. Alone, they drew one figure over every panel's rows.
  Beside a faceted layer, each panel's line had a confidence band computed over
  all panels. A panel with too few rows for a `linear()` band is refused, as a
  colour already was.
- Layers beside a ridgeline (`density()` with `y=`: a half-eye or a raincloud)
  keep their colour, `bands=`, `point=:mean`, quantile dots, labels and own
  table. The curves fit their panels, and the median point has the size of any
  other interval's. The curves are computed in Julia, as a ridgeline's alone
  are, so such a figure refuses `data(by_url(…))`.
- The channel picker keeps a layered figure's `layout=` wrap, and a chosen row
  or column takes its place. Fitted curves, densities and ECDFs regroup by the
  chosen colour, and a faceted histogram takes it. The confidence bands of
  `linear()` and `smooth()` do not follow a pick yet.
- `gradient_interval()` takes a single probability. Interval, ribbon and
  `preaggregate` summaries take a group column with `missing` values.
- The explorer summarises a faceted line and ribbon per panel. A faceted figure
  of counts or means no longer logs a zoom warning in the browser console.

## 0.2.190

- The readout works by finger and from the keyboard. A finger sliding
  sideways over the plot moves it to the nearest x until the finger lifts,
  and a tap on empty plot space shows it there. Vertical swipes still scroll
  the page. A sideways swipe keeps scrolling where it has something to
  scroll: a plot wider than its frame, or a page the reader zoomed into. A
  figure with a brush also keeps its swipe.
- A plot with a readout is a tab stop with an accessible name. Left and
  right arrow keys step through its x values, Home and End go to the first
  and last, and Escape or leaving the plot hides the readout. The hint read
  to screen readers is the new plot text `readout_keys`.

## 0.2.189

- **A legend symbol can look different from its marks.** As in
  AlgebraOfGraphics, `visual(Scatter; markersize=5, legend=(; markersize=15))`
  draws small points with a large symbol in the legend. It works for a
  `label=` entry and for a mapped color, marker or line style, and takes
  `markersize`, `linewidth`, `strokewidth`, `linestyle`, `color`,
  `strokecolor` and `alpha`. `legend=(; visible=false)` leaves the layer out
  of the legend. Before, `vdraw` and `vsave` ignored `legend` with a warning.
- **A legend above or below the plot starts at the figure's left edge**, in line
  with the y labels or a level y title. It started at the plot's left edge,
  indented by the width of the y labels. Its height and the figure's size are
  unchanged. A legend layout that sets `frame` or `anchor` keeps its place;
  `config(config=(; legend=(; layout=(; top=(; frame="group")))))` starts a
  legend above the plot at the plot's edge again.

## 0.2.188

- When Back or Forward restores a plot's input controls, the plot and its
  outgoing report links now follow the restored values. This also works for
  controls outside the plot and for plots without `share_params`.

## 0.2.187

- Carry selected dropdown and radio values between offline reports with
  `config(share_params=(; scope="review", names=[:viewMode], links=["B.html"]))`.
  Only links to the listed pages carry the choices. Each destination checks
  the values against its own options. Other controls keep their own defaults.

## 0.2.186

- Captioned browser plots leave a clear row below letters such as `y` in
  the x-axis title. The bottom padding now accounts for Vega's half-pixel
  axis offset. Matching plots keep the same height when the title wording
  changes. Explicit padding and uncaptioned plots are unchanged.

## 0.2.185

- Resizing a plot or switching the page theme keeps the reader's choices in
  scalar Vega-Lite input controls and the marks they filter. A focused slider
  or radio button stays usable from the keyboard. Viewport plots also restore
  the values on return. A fresh embed starts from its own defaults.

## 0.2.184

- Swipe sideways over a wide plot to scroll to the legend and back. On plots
  with automatic axis zoom, a wheel gesture scrolls when it moves farther
  sideways than vertically. Wheel gestures with at least as much vertical
  movement still zoom, as do trackpad pinches and Ctrl+wheel. Drag to pan.

## 0.2.183

- **Long browser reports can draw just the figures near the viewport.**
  Pass `mount=:viewport` to `vdraw`, `to_node` or the specification form of
  `with_plot_caption` and give each figure a distinct id. Distant figures
  keep their space while releasing the Vega view and drawing. Scrolling
  back restores zoom, legend selections and interval visibility at the
  current width and theme. Existing calls stay eager.

## 0.2.182

- **The pointer readout keeps tiny values visible.** Plain series values
  and numeric x headings use powers of ten (for example, `5.522·10⁻¹⁶¹`)
  when their absolute value rounds to less than 0.0001. Zero stays `0`.
  The box wraps long labels inside the visible plot frame without adding
  horizontal scroll.

## 0.2.181

- **Breaking:** `lineribbon()`, `ribbon()`, `pointinterval()` and
  `gradient_interval()` now draw 95% and 50% intervals by default. To keep
  the 80% interval as well, pass `probs=[0.95, 0.8, 0.5]` to the analysis.
  Explicit `probs` and precomputed `bands` are unchanged. `ppc_overlay`
  uses the new `lineribbon()` default. `dotinterval()` and `ppc_histogram`
  already used these two intervals.

## 0.2.180

- **A captioned figure's "Show data" and "Show summary" tables are
  hover-linked to the figure, with nothing to set.** Hovering a table row
  lights the marks drawn from that row and dims the rest of its table's
  marks, as a link group does. Hovering a mark lights its rows. On a figure
  with a readout (a line or ribbon), a row shows the readout at the row's x,
  and the readout lights the rows at the x it shows. A bar that Vega-Lite
  counts in the browser lights the rows it counts. The tables use
  HTMXObjects' link-group mechanism. A figure with `config(link=(; group, key))` puts
  its tables in that group, keyed by that column, so a row also lights the
  group's other plots and tables. Any other figure puts them in a group of
  its own, `aov:<plot id>`. `AoV.showPlotData` tables into a page's own
  container are linked the same way. A standalone `to_html(spec, caption)`
  page and a ⬇ HTML card carry HTMXObjects' table CSS that lights a row.
  Before this, the tables took no part in hover linking, and a page had to
  build a linked table of its own (snag `aov-show-data-ta-25e99381`).

## 0.2.179

- **A `signals=`-wired plot on a page with no server says so under the plot.**
  A card saved with "⬇ HTML", or a page from `to_html(plot_node, caption)`,
  loads no HTMX, so its `to_node(...; signals=…)` requests are never sent.
  Before, a brush there changed only the plot and nothing told the reader. Now
  a line under the plot says that in the live app a selection updates the page
  from its server, and that here it changes only the plot. The plot keeps its
  own selection. A page that loads HTMX is unchanged. The line is the new
  `no_server` text of `plot_texts` (English and German), so `texts=` sets its
  words.

## 0.2.178

- **`config(encoding=Dict("facet" => …))` configures a `layout=` wrap drawn
  with several layers or by an analysis** (such as `lineribbon()`), as it
  already did a single-mark wrap: its `header`, `sort` and other keys reach the
  wrap's facet, wherever the override is written. Before, only `row` and
  `column` overrides reached a facet operator, and a `facet` override was
  silently dropped. A `row`, `column` or `facet` override no longer also adds a
  field-less copy of that channel to each layer of a faceted figure, where
  Vega-Lite ignored it.

## 0.2.177

- **Plain point layers default to `visual(Scatter)`.** With no plot type,
  `vdraw` and `vsave` now fill points as `sdraw` does. You can also style
  the points with `visual(; color=:red)`. **Breaking:** A Vega-Lite theme
  with `point.filled=false` or `mark.filled=false` no longer makes these
  points hollow. Use `visual(Scatter; filled=false)` for outlines.

## 0.2.176

- **`flatten` on a column whose name contains a dot, bracket, quote or
  backslash draws the flattened values.** For lists in a column `a.b`, write
  `config(transform=[Dict("flatten" => ["a\\.b"])])` and map `Symbol("a.b")`.
  Vega-Lite named the result by its escaped spelling before, so the chart read
  the unflattened lists. For `vsave`, install the matching
  [vl-convert build `aov-legend-233307bc0b84`](https://github.com/nsiccha/vl-convert/releases/tag/aov-legend-233307bc0b84);
  older builds report the same version but lack the repair.
- **Breaking:** flattening one element of a list without `as`, such as
  `Dict("flatten" => ["list[0]"])`, names the result `list.0`, as `regression`
  does. It was `list[0]`, so a chart that maps `Symbol("list[0]")` finds
  no values now. Name the result instead:
  `Dict("flatten" => ["list[0]"], "as" => ["item"])`, and map `:item`.
- **`to_html` and `vsave` preserve the rounded y range requested by
  `Dict("nice" => true)` in a hand-written Vega-Lite spec.** A scale typed
  as `Dict{String,Bool}` could previously make export fail. The original
  dictionary stays unchanged. A facet inside a concatenated figure can
  also contain a single chart without a `layer` list.

## 0.2.175

- **In a faceted figure each `visual(...; label=…)` entry is drawn like its
  own layer,** as without facets: a blue line and orange points read as a blue
  stroke and an orange dot. The labels shared one legend before, drawn like
  the first label's mark, so every entry was a blue stroke. Each label now has
  a legend of its own, drawn once for the figure, in layer order. Labels that
  look alike but for their dash, opacity or point size still share one, and so
  do fixed colours where a figure has more labels than Vega-Lite has channels
  to draw them with. Only labels that differ in more than that then get no
  entry, with a warning that names them. A label beside a `linestyle` or
  `opacity` mapping now gets its entry. Unfaceted figures are unchanged.

## 0.2.174

- **A number y axis shows its data's range plus 5% at each end that is not at
  zero, no longer rounded out to round numbers,** as the hand-made explainer
  pictures and Makie (`sdraw`) draw it. The range is the rows' extent, with
  zero where the scale includes it (bars, and `scales(Y = (; zero = true))`),
  and an end at zero stays there, so bars and densities still stand on the
  frame. Ticks
  are then picked on that range, so a chart of −0.095 to 0.089 at 162 px
  reads −0.1 and 0.0, where it read −0.10, −0.05, …, 0.10 on a range rounded
  out to ±0.1. Expect every figure's y range to change slightly: the top
  and bottom ticks no longer sit on the frame edge, and a tall plot can get
  fewer ticks (a 400 px plot of 0–100 reads 0, 20, …, 100). Points at the
  data's ends now stand inside the frame. `config(axis = (; yautolimitmargin
  = (lo, hi)))`, Makie's key, sets the two shares; `(0, 0)` draws the exact
  extent. An authored `scales(Y = (; nice = …))`, `domain` or `limits` keeps
  the range as before, and so do log, time, binned and category scales, raw
  Vega specs and framed plots (`frame`), whose frames share one range.
- **The x axis line stands at y = 0 where the y range holds zero above its
  bottom edge,** as in the pictures; the tick marks and labels stay at the
  bottom. Charts of deviations, residuals and effects get their baseline at
  zero without an `HLines`; a scatter crossing zero gets a solid line
  through it. Where the range stays above zero, nothing changes. Each facet
  row draws its own line where the rows share their y scale (rows with their
  own, `linkyaxes = :none`, keep the line at the bottom), and the line
  follows new rows and a resize. `config(axis = (; xaxisposition = :bottom))`
  keeps the line at the bottom; `:top` is drawn by `sdraw` only, and the browser says so. Any other
  value of either key is refused with an `ArgumentError`.
- Both apply in the browser, in `vsave` files and on a bare `to_html(spec)`
  page. `to_vegalite` output is unchanged except for `_aov.yAir` and
  `_aov.zeroLine`, which record the two settings when a figure sets them.

## 0.2.173

- **A plot in a captioned figure (`with_plot_caption`) keeps below its lowest
  text only the room that text's letters need,** instead of Vega's 5 px. The
  runtime measures how far the page font's letters (descenders such as g, p,
  y and brackets) reach below the box Vega lays text out in, for every font
  and text size the plot uses, and keeps that much plus 1 px for edge
  smoothing: 2 px with a common sans-serif, 1 px with Lato, 3 px with DejaVu
  Serif. So a captioned plot ends 2 to 4 px higher, as far from the next
  heading as the hand-made pictures such figures replace, and nothing is cut.
  The space above the plot and at its sides stays 5 px. A plot that states
  its own `config(padding = …)` keeps it; a browser that cannot measure text
  keeps 5 px. The image a dark page downloads has the shown plot's size.
  Uncaptioned plots, `vsave` files and report images are unchanged.


## 0.2.172

- **`visual(VLines; text_position = :inside)`, and the same on `VSpan`, puts
  a reference label inside the plot area.** The label of a `text` mapping
  then stands below the plot's top edge, with its baseline 12 px down and
  its text 4 px right of the line (or of a span's start). Labels close
  together still go into rows, which here step 14 px down into the plot. A
  label that would run past the plot's right edge stands left of its line,
  and a line on the right edge itself keeps its label. The browser measures
  the labels for both, so a `vsave` image keeps every label in the first row
  and right of its line; an image downloaded from the page keeps the page's. Use it when other
  text stands above the plot, such as a y-axis title drawn level there
  (`config(config = (; axisY = (; titleAngle = 0, titleY = -9, …)))`):
  a label above the plot can print over that title. The default,
  `text_position = :above`, keeps every existing figure unchanged. Any
  value other than `:above` or `:inside` (a Symbol or a String) is refused
  with an `ArgumentError`. `sdraw` drops the setting together with the
  label text, which Makie's `vlines` and `vspan` cannot draw.

## 0.2.171

- **Number axes space their ticks by their drawn length, as the hand-made
  explainer pictures do:** at most one tick per 90 px across (at least 3) and
  one per 42 px up (at least 2), with the step rounded *up* to 1, 2 or 5 times
  a power of ten, and the next finer step where fewer than two ticks would
  show. Before, AoV asked Vega for 7 ticks on x and 5 on y (one per 40 px on a
  smaller plot), and Vega rounds the step to the *nearest* such number, so a
  chart could draw twice the ticks it asked for: a 162 px plot of 0–1.15 read
  0, 0.2, …, 1.2, where the picture reads 0, 0.5, 1. Short and narrow plots
  now get fewer ticks and large ones more (a 1,400 px plot of 0–100 reads 0,
  10, …, 100 across, where it read 0, 20, …, 100), and the count follows a
  resize, a zoom and new rows. This applies in the browser, in `vsave` files
  and on a bare `to_html(spec)` page. A figure that sets its own `tickCount`
  or tick `values` keeps them, and so do log, time, binned and category axes;
  `sdraw` keeps Makie's ticks. `to_vegalite` output is unchanged except for
  `_aov.tickCap`, which records the 7 and 5 it still writes for an authored
  size as the counts of a renderer without AoV's patches.

## 0.2.170

- **Legend entries of `visual(...; label=…)` stand on one line above or below
  the plot,** whatever their marks. Before, a dashed line's entry stood about
  5.5 px lower than a solid line's or a point's, because its symbol is drawn
  longer to show the dash and Vega made its row as tall as the symbol is long.
  Now every entry has the same row height, set by the tallest symbol, and the
  line symbols of one figure are equally long. Beside the plot, a dashed
  entry's row is therefore as tall as the others, about 11 px less than before.
  A mapped colour legend drawn with dashed lines gets the same shorter rows.
  Legends whose entries already had equal rows are unchanged.

## 0.2.169

- **A hover estimate that rounding changed keeps its zeros** where no interval
  width sets its digits, as HTMXObjects' `format_interval` does from 0.1.300
  on: 1.0004 reads `1.00` (before, `1`), 0.4096 reads `0.410` (before, `0.41`),
  and at zero width 999,700 reads `1.00M (1.00–1.00M)`. A number that three
  digits state exactly stays short, `7`, `0.1`, `12.5`, so `1` now means one
  and `1.00` about one. An estimate without bounds from 10,000 on is unchanged,
  `22k`, and so is every interval with a width.

## 0.2.168

- **A hover writes an estimate without bounds at three significant digits,** as
  HTMXObjects' `format_interval` does from 0.1.297 on, so a tooltip and a table
  cell show the same text: `12.3` (before, `12.35`), `0.0912` (before,
  `0.09123`). Whole units are never cut, `1,235`, and from 10,000 on the number
  keeps its unit, `22k`. This holds in the tooltip row of `pointinterval` and
  `lineribbon` figures and in the readout.
- **An interval of zero width is written the same way,** `65.9 (65.9–65.9)` and
  `22.4k (22.4–22.4k)`, also where the width is only rounding error. Before, it
  took two decimals at any size: `0.00 (0.00–0.00)` for 0.00312 and
  `22.43012k (22.43012–22.43012k)` for 22,430.123.

  A plain line's value without an interval keeps four significant digits.

## 0.2.167

- **A figure with an upright colour bar, the default, carries no expression for
  its labels.** `to_vegalite` writes `legend.encoding.labels.dx` only where the
  bar lies across (a legend above or below the plot, in a corner, or with a
  horizontal direction), because only there can a label hang past the bar's
  end. A default heatmap or continuously coloured scatter lowered with
  `interactive=false` is now plain data, so hosts that refuse expressions
  accept it. Exports and pages keep whole labels. Where a narrow page moves an
  upright bar above the plot, the browser runtime fits its labels, also for a
  spec that carries no `dx`.

## 0.2.166

- **Show histogram bins and counts in the shared readout beside overlaid curves.**
  When a `histogram()` (unfaceted, wrapped, or faceted) is layered with a
  continuous curve, area, or ribbon, the shared readout now includes the
  containing bin's range and count across its horizontal span (listing every
  category in a coloured stack and bolding a directly hovered bar first),
  inherits the x-axis title from the histogram layer, and falls back to the bin
  range as heading when no curve vertex lies inside the bin (including
  standalone `histogram() * config(readout=true)`).

## 0.2.165

- **Hover a histogram bar to see its bin and count.** On a coloured stack
  the tooltip shows the category and its own count. Row, column and wrapped
  facets also show both bin edges. Explicit tooltips and opt-outs still win.

## 0.2.164

- **Continuous colour bars render at full colormap opacity and legend titles
  are no longer truncated by default.** `to_vegalite` now defaults
  `config.legend.gradientOpacity = 1` and `config.legend.titleLimit = 0`, so
  colour bars show the colormap's true colours even when the first layer is
  translucent (or a default-opacity scatter layer), matching Makie's
  `Colorbar`, and legend titles longer than 180 px keep their full text
  instead of ending in `…`. Authored `config(config=(; legend=…))` and
  per-encoding `legend` values still win. In container-sized browser figures,
  a legend title that still overflows a narrow frame breaks at spaces into
  balanced lines before the frame scrolls.

## 0.2.163

- `ppc_histogram(observed, replicated; bins)` compares observed counts with
  the predictive median and central 50% and 95% intervals. Each simulated
  dataset contributes one count per bin, including zeros. Steps follow the
  supplied edges and hovering anywhere in a bin shows the full comparison.

## 0.2.162

- **The shared readout shows the scatter point under the pointer first
  in its panel.** Hovering a point selects its x and highlights its value
  once, even when several observations in the same group share that x.
  Other series and their intervals stay visible. Between points the
  readout compares series as before. If no comparison is available,
  the point keeps its own tooltip.
- **On pages with dark text, `theme=:host` deepens the default categorical
  orange (`#d67400`) and red (`#b2182b`).** These colours make small groups
  easier to see on white. Explicit palettes, including `:tableau10`, keep
  their original colours.

## 0.2.161

- **A `Color`, `Marker` or `LineStyle` scale's `label` titles its legend on
  the Vega-Lite path.** For example, `scales(Color=(; label="Cohort"))`
  replaces the mapping's title on a categorical legend or a continuous
  colour bar. Use `label=""` to hide the title and keep the entries.
  When colour and marker or line style map the same column, matching
  titles share one legend and different titles draw separate legends.
  Previously `vdraw`, `to_vegalite` and `vsave` warned and ignored these labels.

## 0.2.160

- **Move directly to a mark beneath an open tooltip.** The default Vega
  tooltip lets the pointer through to the next mark, including in bare
  `to_html` fragments. Previously the tooltip could catch the move and
  disappear, leaving the next value hidden until the mouse moved again.

## 0.2.159

- **A scale's `label` and the axis attributes `xlabel`/`ylabel` title the axis
  on the Vega-Lite path, as in AlgebraOfGraphics.** `scales(Y=(; label="Draws"))`,
  through `config(scales=…)` or as the second argument of `to_vegalite`,
  `vdraw` or `vsave`, titles the y axis in place of the mapping's label, and so
  titles the count axis of a `histogram()` or `frequency()`, which no mapping
  labels. `config(axis=(; ylabel="Draws"))` and `xlabel=` do the same and win
  over a scale's `label`; a raw `config(encoding=…)` title beside
  `config(scales=…)` still wins over both. An empty label hides the title,
  and a generated tooltip row names the
  column by the new title. Before, `label` was dropped with an "unknown `Y`
  scale option" warning and `xlabel`/`ylabel` with "not lowered yet", so the
  count axis read `Count of Records` unless the raw encoding was written
  (snag `give-a-histogram-608bb036`). `sdraw` already drew both through
  AlgebraOfGraphics.
- **`to_vegalite(drawable, scales(…))` gives facet panels AoG's single axis
  title.** On a bare `Layer`/`Layers` with a hidden facet header
  (`row=:p => ""`), the positional form left a title on every panel where
  `to_vegalite(drawable)` and the `config(scales=…)` form draw one title in
  the header; it now draws the same.

## 0.2.158

- **A layer with no rows in a facet panel stays quiet.** With independent
  axes, the browser runtime used to log an `Infinite extent` warning for
  each panel missing a layer, such as flags present in only one panel.
  The other layers still set the axis. A layer with rows whose positions
  are all missing or non-finite still warns.

## 0.2.157

- **Tooltips keep rows with identical titles.** A bar with status and
  percentage both titled `Progress (%)` now shows both values on hover.
  Automatic tooltips also retain separate fields with the same mapping
  label. Previously Vega-Lite used the title as a key and silently dropped
  later rows from the tooltip and the mark's accessible description.
  AlgebraOfVega makes repeated keys distinct with invisible suffixes
  (U+2060 and U+200C). The first key stays unchanged. Code reading
  `encoding.tooltip` or `item.tooltip` sees those suffixes.
  This applies to lowered plots, browser remaps and raw Vega-Lite dictionaries
  rendered in the browser or with `to_html`. The raw dictionary passed to
  `to_vegalite` alone still passes through unchanged.

## 0.2.156

- **A `vsave` file and a bare `to_html(spec)` page widen a single-value
  domain as the browser does.** A continuous scale whose rows all hold one
  value v now takes the domain AoV's runtime gives it since 0.2.138 in these
  two outputs too, which load no runtime: a colour [0, v] or [v, 0] ([0, 1]
  when v is 0), a position or a diverging colour at its `mid` centred on v
  ([v - |v|, v + |v|], or [-1, 1] at 0). An all-zero choropleth fills every
  region with the colour of 0 and its legend reads 0 to 1; a lone reference
  rule at 1 sits on a 0 to 2 axis. Before, both drew Vega's [v, v]: the
  scheme's middle colour, the value mid-axis and labels such as `0.000000`
  (todo `0ks5qvf`). A stated domain, a non-linear scale and a figure whose
  rows hold more than one value draw as before. `vsave` now compiles the
  figure to Vega (`vl2vg`) and draws that (`vg2svg`, `vg2png`, `vg2pdf`)
  with the same vl-convert build.

## 0.2.155

- **A faceted `dotinterval()` draws its panels.** `dotinterval()` with
  `col=`, `row=` or `layout=` now draws each panel's dots, medians and
  intervals, sparse panels included (a panel missing a colour draws the
  groups it has). Its dots and its summary are two tables, and a Vega-Lite
  facet splits only the rows its layers inherit, so they now go into the
  facet's one table, each layer keeping its own rows by a `__src` tag, as a
  faceted figure of several layers already did. Before, a faceted
  `dotinterval()` on its own drew an empty figure; beside another faceted
  layer it already drew (todo `1fe7qpn`).

## 0.2.154

- **A fixed `visual(...)` attribute reaches the bars of `histogram()`,
  `frequency()` and `expectation()`.** `histogram() * visual(; color=:ink,
  alpha=0.35)` now draws theme-ink bars at 0.35 opacity, as AlgebraOfGraphics
  does, and `color`, `alpha`, `strokecolor` and `strokewidth` lower as on a
  plain `visual(BarPlot; …)` layer. Before, these analyses drew a bare bar mark
  and dropped every fixed attribute without a word, so the bars stayed
  Vega-Lite's default blue in both themes (snag `style-a-histogra-35b2da11`).
  A `color=` mapping still wins over a fixed colour. The analysis places and
  sizes its own bars, so `width`, `gap`, `direction`, `fillto` and `dodge_gap`
  are reported in a warning and not applied. Only the Vega-Lite path changes;
  `sdraw` hands these layers to AlgebraOfGraphics itself and is unchanged.

## 0.2.153

- **A zoomed figure the runtime sizes to its column keeps its view and zoom
  across a rows swap.** A stack (`vconcat`, a `row=` facet with per-panel Y
  scales) or a wrapped or column facet with per-panel Y scales, zoomed so
  that its axis labels narrow or widen, now keeps its element, Vega view and
  the reader's zoom when a same-id swap or `update_spec` brings new rows:
  the swap lays it out again and sets the width it corrects on the view, as
  a single plot already did. Before, that correction embedded the figure
  afresh twice and the zoom was lost, whatever the rows (todo `0fpgozy`). On
  an unzoomed stack the Ribbons | Intervals switch no longer embeds afresh
  either (todo `0vc06ig`). Clearing a zoom now lays the plot out again, so
  after a data change made under a zoom that narrowed the y labels, the full
  labels and the y title fit once the zoom is cleared; before, the title
  stood partly outside the figure until the next data change.

## 0.2.152

- **A fixed scale domain that follows the rows is updated in place.** A
  figure whose scale states its domain as two numbers it takes from its own
  rows, such as a clamped log axis cut six decades below the highest value it
  draws (`config(scales=scales(Y=(; scale=log10, domain=(lo, hi), clamp=true,
  nice=false)))`), is now updated in place when a same-id swap or
  `update_spec` brings other rows and another domain: the plot keeps its
  element and Vega view, the reader's zoom and pan, the legend selection and
  the Ribbons | Intervals choice, and the axis spans the new domain once the
  zoom is cleared. Each embed holds a continuous scale's two-number domain in
  a view signal the scale reads (`aov_domain_<scale>`), and the swap sets it
  with the rows. An authored x domain, which a ribbon's Intervals drawing
  widens by half its dodge step, now follows a new dose ladder the same way.
  Before, a new domain made the change structural: the figure embedded
  afresh and the reader's zoom was reset, although only data had changed
  (snag `fixed-scale-doma-0329bebf`). A domain written as anything but two
  numbers (a list of categories, dates) still embeds afresh. One case still
  loses the zoom, as a swap of rows alone does: in a stack the runtime sizes
  to its column (`vconcat`), a zoom that narrows an axis's labels makes the
  swap re-fit the width by an embed (todo `0fpgozy`, fixed in 0.2.153).

## 0.2.151

- Vega-Lite region selections now work in browser plots, including offline
  HTML. Drag a lasso around points to select them and double-click to clear.
  The brush has valid SVG path data even when the selection is empty.
  For `vsave` exports of the initial state, install the matching
  [vl-convert build `aov-legend-27202c641a2c`](https://github.com/nsiccha/vl-convert/releases/tag/aov-legend-27202c641a2c).
  Both builds use Vega-Lite source `124fcc0198caadab6d9368084007ae1d2ec132e4`.

## 0.2.150

- Conditional colour rules on a continuous colour scale (`nan_color`, `lowclip`,
  `highclip` — lowered via `config.scale.invalid` and value conditions on
  field-encoded `color`/`fill`/`stroke`) no longer leak into unrelated symbol
  legends (`marker`, `markersize`, `opacity`, `linestyle`, `linewidth`) in
  browser rendering or static `vsave` exports (decision `0wz4vud`).
  - Updated the pinned browser compiler (`vendor/vega-lite.min.js`,
    `VEGALITE_REVISION = "19e920df48191c179c54c23184a9816de1e6e8e3"`,
    `VEGALITE_SRI`) to the maintained `nsiccha/vega-lite` build from source
    `db9e0d106540096830f2af7ec1cc1454439e68f3`, so unrelated symbol legends
    keep host-theme ink on light and dark pages (and default Vega ink under
    `theme=:none` / static export) while data marks keep their configured
    `nan_color` / `lowclip` / `highclip` paints and legend-owned conditional
    rules still apply.
  - Static export (`vsave`) pins the matching maintained `vl-convert` release
    `aov-legend-e2c97a40060d` (source `e2c97a40060d398a33961d7687affa9e573860a6`,
    embedded Vega-Lite source `db9e0d106540096830f2af7ec1cc1454439e68f3`).

## 0.2.149

- Non-colour legends beside a colour mapping (for example `marker`, `markersize`,
  `linestyle`, `linewidth`, or `opacity` mapped to a different field from `color`;
  fixed transparency stays `visual(...; alpha=…)`)
  now draw their symbols in the host theme's ink colour on light and dark pages
  (snag `marker-only-lege-f315131b`). Previously Vega-Lite drew filled marks'
  non-colour legend symbols in literal black (nearly invisible on dark surfaces)
  and Vega drew stroke marks' non-colour legend symbols in `#888`.
  - `AoV.hostThemeConfig` sets `legend.symbolBaseFillColor` and
    `legend.symbolBaseStrokeColor` to the resolved text colour; `_themedOpts`
    strips the host-supplied `symbolBaseFillColor` from the compiled Vega
    config after Vega-Lite bakes it into filled marks' non-fill legends, so
    stroke-only legends (`Lines`, `Rule`, `symbolType: "circle"`) keep Vega's
    transparent base fill.
  - Colour-encoded legends, literal mark colours (`visual(Scatter; color="black")`),
    authored `config.legend` / per-encoding symbol colours, and `theme=:none`
    are unchanged. On a dark page, default light PNG/SVG downloads draw these
    symbols in black on white, while `{theme: 'page'}` keeps the page's ink.

## 0.2.148

- Figures draw on an HTMXObjects page made with `htmx(...; scripts=:after_paint)`
  (HTMXObjects 0.1.258), where the head's scripts, `vega_head()`'s Vega
  scripts and AoV runtime included, run after the page's first paint. Before,
  the script AoV writes beside each figure ran while the page parsed and threw
  `ReferenceError: AoV is not defined`, so every figure on such a page stayed
  empty (todo `1awdn5j`, from HTMXObjects snag `static-page-head-9be07279`).
  - Every script AoV writes into a page that calls the runtime now waits for
    it through `htmxoReady`: the figure's embed, `update_data`,
    `append_data`, `replace_data`, `remove_data`, `update_spec`, the channel
    picker, cell charts, the explorer widget and `vega_controls()`. A page
    in the default mode, an older HTMXObjects and a page without HTMXObjects
    run each one at once, as before; the only change to their HTML is that
    wait, written `(window.htmxoReady||function(f){f()})(function(){…})`.
  - No new compat floor: the wrapper works with any HTMXObjects. Using the
    mode needs HTMXObjects 0.1.258.
  - Code that reads the call out of these scripts finds it inside the
    wrapper: `AoV.embed('<id>', …)` and the other calls are unchanged there.

## 0.2.147

- On a dark page, a figure's light "⬇ PNG" / "⬇ SVG" (0.2.144) keeps three
  more things as the page shows them (co-report `0677e91e` on snag
  `png-export-scale-4d6b72bd`):
  - **Reference labels.** Labels of `VLines` / `VSpan` / `HLines` layers that
    the page stacks in rows (`_layoutRefLabels`) stand in the same rows. The
    image also has the page's height again: before, the labels overprinted
    on one row and the image was one label row (14 px) shorter.
  - **Legend zoom.** A `config(legend_zoom=true)` figure zoomed to the
    selected legend entries.
  - **A facet panel's own zoom.** A panel zoomed on its own, in a facet that
    unlinks its axes.

  Vega's `setState` does not mark the signals it sets as changed, so the
  image's second view kept what it had drawn from their first values. The
  image view now runs once after `setState`, then sets again:
  - each top-level signal that holds only a value (one the runtime or a
    bound input sets after a draw);
  - each facet cell's zoom signals.

  It is then sized again (`_carrySignals`).

## 0.2.146

- ⬇ CSV and "Show data" list the columns of a summary AoV computes itself
  in one fixed order, the same on every Julia version: the keys as mapped
  (position, colour, facets, details), then the estimate, then each
  interval's lower and upper bound, then helper columns such as
  `__single_x__`. A raw-draws `pointinterval` with `y=:parameter,
  color=:method` exports `parameter,method,__point__,lo_0_9_,hi_0_9_,…`; a
  raw-draws `lineribbon` exports `t,g,__median__,lo_0_9_,hi_0_9_,…`. This
  covers interval, ribbon and density summaries, `dotinterval`'s quantile
  dots, `linear()` and `smooth()` bands (colour first) and `pregrouped`
  rows (`x`, then `y`). Previously these rows were `Dict`s, so their
  columns came in hash order, which differs between Julia 1.10 and 1.13.
  The summary pane ("Show summary", `plot_summary_table`) keeps its
  documented order.
- `plot_summary_md` counts the columns of a lowered figure's rows again
  ("- data: 3 rows × 2 columns (inline)"). Since 0.2.145 it left out the
  "× M columns" part for any table given in Julia.

## 0.2.145

- ⬇ CSV and "Show data" list a table's columns in the order its rows give
  them, and both list the same columns in the same order. A table given in
  Julia keeps its column order (`data(table)`, `by_url` rows written inline,
  `bands=` tables); rows a page sends with `AoV.updateData` keep their keys'
  order; a column only a later row has comes after the others. Previously
  each row of a Julia table became a `Dict`, so its columns left in hash
  order, which changed with the set of columns and between Julia versions
  (a map's `(geokey, name, value, value_text, last_case, zoom)` exported as
  `name,geokey,zoom,value_text,value,last_case`), and "Show data" sorted
  them, text columns first, each group alphabetical, so the pane and the
  file disagreed. The rows `data_to_vl` writes are now `OrderedDict`s
  (OrderedCollections, already loaded through Tables). The summary pane
  ("Show summary", `plot_summary_table`) keeps its order, and rows AoV
  computes itself (interval, ribbon and density summaries) are unchanged.
- A figure that draws several tables heads a table the page named
  (`data(rows; name="R")`, the name `AoV.updateData` fills it by) by that
  name: its "⬇ CSV · R" entry, its file `<plot>_R.csv` and its "Show data"
  heading, where it was `_s1`, `_s2`, … by place. `layer_labels` takes the
  name as a key too, and still takes the place (`"_s2"`). Unnamed tables keep
  their place. A page that downloads `<plot>__s1.csv` from such a figure
  looks for `<plot>_<name>.csv` now (co-report `e3a4661b` of snag
  `export-column-or-b0b632be`, decision `1u1i2e5`).
- `config(data_export=false)` on a layer marks it as context, such as a
  reference line: it is drawn as before, but ⬇ CSV and "Show data" give no
  table of its own, which they did because it maps a column onto a position:
  `spec + data(ref) * mapping(:level) * visual(HLines) * config(data_export=false)`.
  A marked layer is left out also where a figure draws no values and gives
  what it draws, and it keeps its place, so the `_sN` of the tables after it
  stay as they were. On a whole figure it marks every layer, and the figure
  gives an empty file, as one without rows does (`data_download=false`
  removes the entry). Static rendering ignores it.

## 0.2.144

- A figure's image download is made for use outside the page (snag
  `png-export-scale-4d6b72bd`, design decision `00liyra`):
  - "⬇ PNG" saves twice the drawn size (`toImageURL`'s scale factor). An SVG
    is unchanged in size.
  - On a dark page, "⬇ PNG" and "⬇ SVG" draw the figure in its light look:
    black text, Vega's default greys and light category colours on white,
    with the page's font and `--aov-*` look (a `light-dark()` colour takes its
    light side). The image is a second, off-screen drawing of the same spec,
    with the figure's size, rows, zoom and legend selection as shown; the
    shown figure is not changed. On a light page the image is the figure as
    shown, as before.
  - **Behaviour change:** a dark page's download used to be dark (the page's
    background, light text). `AoV.downloadPlotImage(id, format, name, options)`
    and `AoV.plotImageURL(id, format, options)` take
    `{theme: 'page'}` for that, and `{scale: n}` for another size; they refuse
    other values.

## 0.2.143

- A map zoomed back to its fitted view is at rest again, also when rounding
  leaves the zoom a hair off it: after one wheel notch in and one out the
  zoom is `k = 1.0000000000000002`, `x`, `y` about 1e-14 px, and the "Reset
  zoom" button stayed shown, the map's marks stayed cut at its frame, and a
  re-embed kept that zoom, until a further notch down. A zoom with `k`
  within 1e-9 of 1 and `x`, `y` within 1e-6 px of 0 now counts as the fitted
  view for the button, the kept zoom and the cut (`_mapZoomAtRest`,
  `_MAP_MOVED`), on a bare `to_html` map's cut too (`_MAP_ZOOM_MOVED`). The
  wheel rule of 0.2.142 already left a turn down there to the page. The
  `aov_zoom` signal itself still holds the rounded value (todo `0lnn0mq`).

## 0.2.142

- A wheel turn over a map that the map cannot follow scrolls the page: a turn
  down at the fitted view, a turn up at the closest zoom (1000×) and a
  sideways swipe are no longer cancelled, so a page whose map stays in view
  (a sticky side pane) scrolls with the pointer over the map. A turn that
  changes the zoom is still the map's, the one back to the fitted view
  included, and a trackpad pinch (a wheel with `ctrlKey`) never zooms the
  page over a map, as a two-finger touch does not. Previously every turn over
  a map was cancelled, so on such a page scrolling down from over the map did
  nothing at all. Vega's own cancel of the spec's wheel handler (`consume`)
  is unconditional, since an event filter cannot read the zoom, and it waits
  for any running redraw, so the runtime drops it from the compiled spec
  (`_mapWheelPatch`) and decides on the plot element in the capture phase,
  before Vega applies the turn (`_mapWheelTaken`). A bare `to_html` map gets
  the same rule from its embed script (`_MAP_WHEEL_PATCH_JS`,
  `_MAP_WHEEL_JS`); before, a turn there was cancelled only when no redraw
  was running, so the page could scroll under a zooming map. A raw
  `to_vegalite` spec in an embed of one's own still cancels every turn over
  the map (snag `map-wheel-at-res-64de3e2b`).

## 0.2.141

- A data address (a `geoshape(url)` geometry, a `geobox` box table at a URL,
  a `by_url` table) is fetched, parsed and rewound once per page in the
  browser: every layer and figure naming it, shown or hidden, and every
  re-embed of a plot (a resize, `update_spec`, a fit correction) share that
  load. Previously each view's dataset loaded the address again, and each
  load parsed the file twice (the rewind parsed Vega's text, then Vega
  parsed it again); the HTTP cache, when it answered, saved only the
  transfer. A page like OutbreakNow's, three choropleths of three layers
  each on one 1.5 MB boundary file (two of them hidden), loaded it 6 times
  to draw them and 8 times after one switch of the map shown: 16 parses and
  8 rewinds, 0.25 s of main-thread work (0.7–0.8 s at a 4× CPU slowdown),
  and 8 requests when the cache did not answer. Now it is 1 request, 1 parse
  and 1 rewind. Each view still gets its own copy of the parsed objects
  (Vega writes into a dataset's tuples); only GeoJSON coordinates are
  shared, so a copy of that file takes about 1 ms, and each view takes its
  copy in a task of its own, so the views do not draw in one long task. A
  load that fails is asked again by the next embed. A saved card's preloaded JSON is parsed
  once too (snag `geoshape-url-par-afecfe2d`).

## 0.2.140

- On a touch screen, the tooltip a tap opens lets touches through: a tap or
  long press where it covers another mark means that mark, as if the tooltip
  were not drawn (a tap moves the tooltip and hover there, a long press sends
  that mark's `aov:click`), and elsewhere it is a tap on empty plot space or
  a press outside the plot. Previously the finger landed on the tooltip
  itself, which closed it and sent nothing, so on a map of small neighbouring
  regions a long press on the region just above the last tapped one usually
  had to be repeated. The runtime's `_placeTouchTip` sets
  `pointer-events: none` on vega-tooltip's element; a mouse's tooltip sits
  beside the pointer and is unaffected (snag `touch-tooltip-ta-73201237`).

## 0.2.139

- Each control of a captioned figure is named after the figure for screen
  readers: its words without the symbols that decorate them, then the
  caption's title. On a page of several figures the Export button reads
  "Export: Weekly cases", its menu rows "CSV: Weekly cases", "PNG: Weekly
  cases", …, and the "Show intervals" switch "Show intervals: Weekly cases",
  so a reader who lists the page's buttons or tabs to one can tell which figure
  it acts on, and no longer hears the ⬇ as "down arrow Export". Before, every
  figure's controls had the same name (WCAG 2.4.6, 4.1.2; snag
  `aov-figure-chrom-1490d03d`). This covers the controls `with_plot_caption`
  draws (the Export button and its rows, or the separate download buttons
  with `download_menu=false`, Share, "Show data" and its Pretty | Raw switch)
  and those the browser adds to the figure (a CSV entry per dataset, "Show
  intervals", Ribbons | Intervals, a map's "Reset zoom", the frame player's
  button and slider). A caption without a title lends the figure's `alt`, or
  else its short summary; the figure carries the name as `data-aov-name`. The
  visible words are unchanged. A test that finds a control by its accessible
  name, such as Playwright's `getByRole('button', { name: 'Export' })`, now
  matches one per figure and names the figure: `{ name: 'Export: Weekly
  cases' }`. A plot without a caption keeps its controls' words, and
  `caption_share_button` used on its own is unchanged.

## 0.2.138

- A continuous scale whose rows all hold one value draws in the browser as
  `sdraw` draws it. Vega kept such a domain at [v, v]: it painted every mark
  in the middle colour of the scheme, so a choropleth whose 21-day counts
  were all 0 read as "many cases", put v in the middle of its axis, and
  labelled it with six decimals (`0.000000`, `1.000000`). A colour now takes
  AlgebraOfGraphics' limits, [0, v] or [v, 0], and [0, 1] when v is 0, so
  all-zero counts take the colour of 0; a position, and a diverging colour
  whose rows all hold its `mid`, is centred on v as Makie centres a singular
  axis, [v - |v|, v + |v|], and [-1, 1] when v is 0, so a lone `HLines` at 1
  sits in the middle of a 0 to 2 axis. The labels are then those of any
  such domain. Rows that `AoV.updateData` brings decide it afresh, a domain
  the figure states (`colorrange`, `limits`) is kept, and the reader's zoom
  still overrides it. `vsave` files and a bare `to_html(spec)` page still
  draw [v, v] (snag `single-value-dom-27693810`).

## 0.2.137

- A container-sized figure whose rows change while its container is hidden
  (`display: none`, such as a `hidden` sibling panel or an inactive tab) is
  fitted to its frame once shown again, with its legend inside the figure,
  and revealing a hidden plot fires no `ResizeObserver loop completed with
  undelivered notifications` error event. Previously, a relayout while
  hidden ran `_fitCorrection` against a `clientWidth` of `0`, which read as
  a `-budget` shortfall and widened a previously fitted plot back to its
  uncorrected width (pushing its continuous colour legend past the right
  edge, with later data updates unable to restore it once shown), or missed
  a new overflow; and revealing a hidden plot called `_resizeReembed`
  synchronously inside the `ResizeObserver` callback, mutating the observed
  container's height mid-delivery. `_fitCorrection` (and `_refitLabelAngles`)
  now treat a `0`-width drawing as unmeasured and clear its stale sizing
  record so `_measurableAgain` re-sizes it afresh once shown, and
  `_observeResize` schedules that reveal re-embed on a `0 ms` task after
  the observer pass completes (snag `hidden-geoshape-50930aa6`).

## 0.2.136

- A figure in the browser is fitted to its frame also on a page whose
  stylesheet limits canvas or svg boxes, such as a CSS reset's `canvas, svg
  { max-width: 100% }` or a card's `.card canvas { max-width: 100% }`. Such
  a rule outranked the width Vega writes on its drawing: the box stopped at
  the frame while Vega still drew the whole figure into it, squeezed
  sideways, and the fit, which measures that box, found nothing to narrow.
  A figure too wide for its frame was squeezed instead of scrolling in it.
  The runtime now writes `max-width: none` and `max-height: none` on its
  drawing at each embed, which outranks every page rule that is not
  `!important`, so such a page draws the figures as a page without the rule
  does (snag `render-portfolio-7f2798e5`).

## 0.2.135

- A single view drawn while its container offers no width (a hidden tab
  panel, such as an HTMXObjects `tabset` panel not shown yet, or a closed
  `<details>`) logs no Vega-Lite warning. Such a plot kept `width:
  "container"` beside the padded autosize AoV gives single views, so the
  page logged `WARN Width "container" only works well with autosize "fit"
  or "fit-x".` once per embed, which fails a page check that allows no
  console warnings, and the plot was drawn 0px wide. While hidden it is now
  drawn at the same 400px fallback as a layered or faceted plot, and it
  still fills its container as soon as the container is shown. A single
  view in a container that shrink-wraps it (an `inline-block`) keeps that
  400px fallback too, as a layered plot there does, where it was drawn at
  whatever width Vega-Lite read from the wrapper.

## 0.2.134

- Heatmap cells are stroked in their own colour also when the colour scale
  reads another layer's continuous colour. The stroke AoV gives heatmap cells
  so that no seams show between them, and a `strokecolor=` on the `color=`
  column, have a Vega-Lite scale of their own, which read only the cells'
  column, while the cells' fill scale also read the other column: in
  `mapping(x, y, :value) * visual(Heatmap) + mapping(x, y; color=:w) *
  visual(Scatter)` the fill's domain spanned `value` and `w`, the stroke's
  `value` alone, and every cell was outlined in another colour, a dark
  lattice over the heatmap. Such a stroke's scale now reads the fill scale's
  domain (`"domainRaw": {"expr": "domain('<fill scale>')"}` on its `stroke`
  encoding), in layers, panels and `vconcat`, in `vdraw`, `vsave` and the
  Vega-Lite JSON alike, and after the page re-draws a figure with a remapped
  colour. A written `colorrange` and figures without another continuous
  colour on the scale look as before (snag `heatmap-seam-str-266612f1`).

## 0.2.133

- A continuous colour bar is drawn once when its fill has a stroke of the
  same colour beside a layer coloured by category. Two strokes paint what
  the fill paints: the stroke AoV gives heatmap cells so that no seams show
  between them, and a `strokecolor=` on the `color=` column, as in a
  seamless map (`mapping(:k; color=:v, strokecolor=:v)`). Vega-Lite drew a
  second, identical colour bar for that stroke when the figure also had a
  categorical colour, as in `mapping(x, y, :value) * visual(Heatmap) +
  mapping(x, y; color=:kind) * visual(Lines)`, or a map with stations
  coloured by kind. Such a stroke now draws no colour bar of its own
  (`"legend": null` on its `stroke` encoding), and the figure looks as
  before otherwise. A stroke that differs from its fill in anything but its
  legend, or whose legend is written, keeps its own, and a categorical one
  keeps the merged symbol legend (snag `rendered-portfol-820ec3a2`).

## 0.2.132

- `presorted` keeps a categorical column in the order its rows bring the
  values, as its docstring and AlgebraOfGraphics say: `mapping(:q50,
  :parameter => presorted)` lowers to Vega-Lite's `"sort": null`, so `vdraw`
  and `vsave` draw `mu`, `log_tau`, `theta[1]` in that order, also for rows a
  page sends later (`AoV.updateData`, a table filled by name, `update_spec`),
  and also when those rows only reorder the categories the plot already draws:
  Vega keeps the place of a category that is in the data before and after one
  update, so for such a plot the runtime empties the dataset in an update of
  its own before it inserts the new rows (both before the browser paints).
  This holds on plain marks, on the interval analyses (their category axis,
  colour, dodge offset and marker), on `row`/`col`/`layout` facets, on a
  ribbon's colour (also when rows bring a new colour group) and in cell
  charts. A numeric column under `presorted` is categorical, as in
  AlgebraOfGraphics. Before, the Vega path dropped `presorted` and Vega-Lite
  sorted the values ascending; `sdraw` already kept the order.
- A summary AoV computes from draws (an interval, a ribbon, a faceted density)
  writes its groups in the order the rows bring them, no longer in hash order,
  which differed between Julia versions. A figure without `presorted` draws
  its categories as before, sorted by Vega-Lite; only the order of the lowered
  rows changes.

## 0.2.131

- In the browser (`vdraw`), the labels of a categorical x axis that
  Vega-Lite stands upright by default are now drawn level when each fits its
  category with 4 px to spare. Groups "1" to "5", short codes and short
  months now read level, as `sdraw` draws them. Longer labels stay upright.
  The page measures them after the first paint, so the figure is drawn twice.
  It measures them again when the frame is resized or rows arrive
  (`update_data`, `append_data`). Labels that then overlap, or no longer fit
  their category, stand upright again. This covers every top or bottom axis
  of a band or point scale, in each facet panel, whether the page sizes the
  figure or the figure has an authored width. A figure that sets an x label
  angle of its own keeps it: `config(axis=(; xticklabelrotation))`, a
  `labelAngle` in `config(config=…)`, or a `labelAngle` on an encoding's
  axis. Number, date and y axes keep their labels' angles. `vsave` files,
  `to_vegalite` output and bare `to_html(spec)` pages have no runtime to
  measure with, so they keep Vega-Lite's upright labels; write
  `config(axis=(; xticklabelrotation=0))` to draw them level there too (snag
  `aov-x-label-angl-ade320d5`, design decision `08nuoo5`).

## 0.2.130

- `pointinterval(bands=…)` and `lineribbon(bands=…)`/`ribbon(bands=…)` draw the
  table's own rows, so their table takes a name (`data(table; name)`), an
  address (`by_url`) and a binding (`bound(…)`) as a plain layer's does (snag
  `aov-pointinterva-686fb49a`). A page that computes each parameter's
  quantiles can draw the figure typed-empty and fill it with
  `AoV.updateData(id, rows, "summary")`. Before, a name there was refused
  (since 0.2.125), and so was an address (since 0.2.14), as if AoV had
  computed the rows; a `bound(…)` table was refused at render, although the
  refusal itself named `lineribbon(bands=…)` as the way to draw one. A figure
  without a name, address or binding lowers exactly as before.
- A `bands=` ribbon with a group at a single x marks its rows in Julia
  (`__single_x__`, for that group's point-and-interval glyph), and rows a page
  sends lack that mark. A name or address on such a table is still refused,
  naming `single_x_glyph=false`, which leaves the rows as given; a bound one is
  refused at render.
- Summaries of raw draws (`pointinterval()`, `gradient_interval()`,
  `dotinterval()`, `lineribbon()`/`ribbon()` without `bands=`) still refuse a
  name, an address and a binding.

## 0.2.129

- A number without an interval in a hover, beside 0.2.128's intervals
  (decision `0n8bisj`, whose recommendations the user left to AoV):
  - an estimate whose bounds are missing at that point (the tooltip row, and
    the readout of a series with a band) is written as `format_interval`
    writes one, from 10,000 on at two significant digits in its unit:
    `1,4 Mio.`, `263 Tsd.`, `1,0 Mio.` for 999,700. Before, `1.437.000`.
  - in the readout, a line or point without any interval shows a whole number
    exactly (`2.243.517`, before `2.244.000`) and any other value at four
    significant digits, from 10,000 on in its unit (`2,238 Mio.`, before
    `2.238.000`).
  - below 10,000 both keep four significant digits, as before.

## 0.2.128

- From 10,000 on, an estimate with its interval is written in the unit of its
  largest number in the interval tooltip row and the readout, as HTMXObjects'
  `format_interval` writes it (0.1.243): `2,24 Mio. (1,96–2,55 Mio.)` and
  `22,4 Tsd. (21,5–23,3 Tsd.)` with `locale_config(:de)`, `2.24M (1.96–2.55M)`
  and `22.4k (21.5–23.3k)` in English and without a locale. The digits are those
  the interval's width already kept; the unit only moves the decimal point.
  Before, `2.240.000 (1.960.000–2.550.000)`. Below 10,000, a number written
  alone, the ⬇ download and the raw data view are unchanged.
- `locale_config` puts the unit words in `config.locale.compact`
  (`thousand`, `million`, `billion`, `trillion`, each a text with one
  `{number}`, and `from`). A spec may set its own words and threshold there;
  a d3 number locale composed by hand without them writes every number in
  full. A unit text without one `{number}` is refused with an `ArgumentError`.
- The tooltip row is now four `calculate` transforms at the front of the
  layer's list (`__aov_estimate_place`, `__aov_estimate_size`,
  `__aov_estimate_unit`, `__aov_estimate`) where it was one; the row's field is
  still `__aov_estimate`.

## 0.2.127

- `config(axis=(; xticklabelrotation, yticklabelrotation))`, AlgebraOfGraphics'
  tick-label rotation, now turns the labels in the browser and in `vsave` files
  as `sdraw` turns them: `xticklabelrotation=0` draws the labels of a
  categorical x axis level, where Vega-Lite would stand them upright. As in
  Makie, the angle is counter-clockwise in radians (`π/4` slants the labels
  upward to the right, `π/2` stands them upright). It reaches every x (y) axis
  of the figure, facet panels and a ribbon's Intervals view included, as
  Vega-Lite's `labelAngle` in `config.axisX` (`axisY`); a `labelAngle` written
  in `config(config=…)` or on an encoding's own axis wins. A value that is not
  a finite number is an `ArgumentError`. Before, `vdraw` and `vsave` dropped it
  without a word.
- Any other `config(axis=(; …))` attribute that the Vega-Lite path does not
  lower (it lowers `limits`, `clamp`, `aspect` and the two rotations) logs a
  warning naming it, once per attribute, instead of being ignored silently;
  `sdraw` still hands it to Makie's `Axis`.

## 0.2.126

- A colour scale can diverge from a midpoint: `scales(Color=(; mid=0))` draws 0
  in the scale's middle colour and stretches each side to its own end colour,
  on the fill and on a heatmap's seam stroke, whatever the data's range, also
  when every value has one sign. `mid` is AoV's own `Color` attribute, since
  AlgebraOfGraphics has no midpoint; `sdraw` refuses it by name (use `vdraw` or
  `vsave`). With a `colormap` the scale draws that colormap around `mid`; with a
  `colorrange`, `mid` must lie inside it.
- Without a `colormap`, a scale with `mid` draws the page's
  `--aov-diverging: <low>, <middle>, <high>` colours, read for each plot like
  `--aov-category`, so it follows light and dark themes. A page that sets none
  keeps Vega's default diverging colours.
- Colours AoV supplies to a continuous scale, a colour-vector `colormap` or the
  `--aov-diverging` colours, are mixed in RGB, as Makie mixes a colormap, so a
  pure white or black middle colour is drawn as given. Vega-Lite's default HCL
  mixing would draw it in its neighbour's hue (white between blue and red as
  `rgb(255, 178, 123)`).
- `colormap` and a named `palette` take the ColorBrewer names as
  AlgebraOfGraphics spells them: `colormap=:RdBu` draws Vega's `redblue`, and
  `:BrBG`, `:PuOr`, `:RdYlBu`, `:YlGnBu` and the others their Vega
  counterparts. Vega's own scheme names work as before. A colour vector
  (`colormap=["#2166ac", "#f7f7f7", "#b2182b"]`) is the scale's colours. Any
  other name is an `ArgumentError` when the figure is lowered. Before, the name
  was passed on as written, and a figure with `colormap=:RdBu` or a colour
  vector drew nothing in the browser (snag `aov-diverging-co-83edb257`).

## 0.2.125

- `data(table; name="losses")` names a table's Vega dataset, so a page that
  draws a figure typed-empty and fills it in the browser addresses each table:
  `AoV.updateData(id, rows, "losses")`, or `update_data(id, rows; name="losses")`
  from Julia (snag `aov-figure-table-ddcf1230`). The table lowers to
  `{"name": "losses", "values": [...]}` wherever it lands: the figure's top
  level, a layer, a `vconcat` panel, both the rule and the label layer of a
  labelled `VLines`/`HLines`, a faceted figure's one table, a `by_url` address
  (`{"name", "url"}`) and a `bound(…)` table, whose plot area then names that
  dataset. `vdata` takes the keyword too. Before, only the top-level table had
  a name a page could know (`source_0`); every other table was an anonymous
  `{"values": [...]}`, and Vega-Lite merged equal ones, so two typed-empty
  tables were one dataset.
- A name starts with a letter and holds letters, digits, `_` and `-`;
  `source_<n>`, `data_<n>` and `aov_…` are Vega-Lite's and AoV's own. Other
  names are an `ArgumentError`, and so are two different tables under one
  name in a figure or a `vconcat` stack.
- A table whose drawn rows AoV computes in Julia cannot be named
  (`ArgumentError`, naming `update_spec`), where `by_url` is refused too:
  `pointinterval`, `gradient_interval`, `dotinterval`, `lineribbon`/`ribbon`
  (also with `bands=`), a faceted or ridgeline `density()`, `cell_charts`, the
  channel picker (`auto_remap`), and a faceted figure that would merge the
  named table with other layers' rows. `sdraw` draws a named table as it draws
  the table.
- In a figure that names a table, an unnamed table whose rows equal a named
  one's (typed-empty ones do) gets a dataset name of its own, `aov_table_…`,
  so Vega-Lite does not merge them. A figure without names lowers as before.
- Runtime: `AoV.updateData`, `appendData`, `replaceData` and `removeData`
  without a name, or with `"source_0"`, address the figure's top-level table
  under whatever name it carries, so `update_data(id, rows)` keeps filling it
  beside named tables.

## 0.2.124

- A category label that a container-sized figure breaks onto two lines before
  its frame scrolls (0.2.114: a left or right axis's labels) is now centred on
  its tick, and the plot grows taller when its bands are too low for it: each
  band is raised until every broken label has 4 px to spare above and below
  its neighbours. An authored height grows by that ratio, and so does
  Vega-Lite's default 20 px band. In a facet every panel grows alike. A wider
  frame, where the labels stand on one line, draws the plot at its authored
  height, so desktop widths are drawn as before, and bands that already hold
  two lines keep their height. Before, Vega drew a broken label's second line
  below its band, over the next one's label: a 13-row panel 230 px high drew
  "Grafschaft" / "Bentheim-Emsland-Osnabrücker Land" on top of "Ostfriesland"
  on a phone.

## 0.2.123

- A layer without the facet field, such as a reference `VLines` with no panel
  column, is now drawn in every panel of a `layout=` wrap, as it already was
  in a `row=` or `col=` facet on the page. Before, the wrap drew it in an extra
  panel titled "undefined", with empty axes, and in none of the others.
  `to_html(spec)` pages and `vsave` files now also draw such a layer in every
  panel of a `row=` or `col=` facet; before, they drew the extra panel too.
  The rows `to_vegalite` returns are unchanged (snag
  `a-wrapped-facet-b4224030`).

## 0.2.122

- Interval and ribbon tooltips (the `__aov_estimate` row) and the readout now
  round an estimate and its interval at the second significant digit of the
  interval's width at every magnitude, as documented and as HTMXObjects'
  `IntervalEstimate` and `format_interval` round them: an interval 586,019
  wide reads `2,240,000 (1,960,000–2,550,000)`, German
  `2.240.000 (1.960.000–2.550.000)`. Halves round away from zero, and a width
  of exactly 1,000 rounds at the hundreds. A value shown without an interval
  (a line in the readout, an estimate whose bounds are missing) keeps its four
  significant digits and is now grouped like the interval's numbers:
  `1,437,000`, German `1.437.000`. Before, an interval 100 or wider kept every
  digit, `2,237,982 (1,961,148–2,547,167)`, and a lone value had no grouping,
  `1437000` (snag `interval-tooltip-12d2eef3`).

## 0.2.121

- A container-sized figure whose category texts run into each other now
  makes room for them, whether or not it fits its frame. Labels on a top or
  bottom axis of a band or point scale that the author set horizontal
  (`labelAngle = 0` on the axis, or in `config.axisX` or `config.axis`) and
  that overlap their neighbours are drawn upright, at 270°, Vega-Lite's own
  angle for a category axis. Texts that are still wider than their categories
  widen the plot until each fits with 4 px to spare: a heat map's values
  placed by `x` on the band scale, or upright labels in categories narrower
  than one line. The layouts of 0.2.114 to 0.2.120 then run, and the frame
  scrolls sideways by what remains. A wider frame tries the labels horizontal
  again. Figures whose texts fit their categories are drawn as before,
  desktop widths included. Before, a phone drew ten horizontal "0–10%"
  labels on top of each other under a 265 px plot, and a seven-column heat
  map's values ("0.073", "65 (2 of 3)") in 18 px columns.

## 0.2.120

- The layouts a container-sized figure tries before its frame scrolls
  sideways (0.2.114, 0.2.119) now also cover a faceted figure's titles. The x
  title a row of panels shares (`col=` with an empty facet title, drawn once
  below the panels) and a facet's own column title break at their spaces
  into as few lines as fit under the panels, each about as long as the
  others, as an x axis title does. Then a panel's label that is wider than its
  panel and reaches past the frame breaks onto two lines at the space nearest
  its middle, as long legend and category labels do. Every word stays. A
  figure that fits its frame is drawn as before, desktop widths included.
  Before, a phone scrolled a two-panel figure whose 72-character shared x
  title kept it 414 px wide in a 336 to 388 px frame after its panels had
  moved into one column.

## 0.2.119

- Two more layouts come before the frame of a container-sized figure scrolls
  sideways (0.2.114), in this order after legends beside the plot have moved
  above it. First, an x axis title (at the bottom or top of the plot) that is
  wider than its plot and makes the figure wider breaks at its spaces into as
  few lines as fit the frame, each about as long as the others, every word
  kept. Then a legend above or below the plot that still reaches past the
  frame starts at the figure's left edge, under the y axis and its labels,
  instead of at the plot's; this applies to a legend whose `orient` the
  figure sets too, which stays above or below. Long labels then break onto
  two lines as before. A y axis title, a title under 12 characters or
  without a space, and a faceted figure's shared x title stay on one line. A
  figure that fits its frame is drawn as before, desktop widths included.
  Before, a phone scrolled a figure whose legend below the plot started
  right of a wide column of row names (164 to 380 px in a 336 px frame), and
  one whose 93-character x title was 515 px wide.

## 0.2.118

- In the browser, a row of facet panels whose columns are the author's (`col=`
  without `row=`, or `layout=` with `wrapped(cols = N)` or `config(columns = N)`)
  now reflows into fewer columns where it would not fit its frame even with
  every panel at the 100 px floor (a phone, a narrow column). Before, the
  frame scrolled sideways. The row becomes the wrap that `layout=` +
  `wrapped(cols = N)` draws, with as many columns as fit and never more than
  it had; every panel draws its own x axis. If one column still does not fit,
  legends move above the plot and long labels break, as since 0.2.114. Authored
  panel widths stay, and only the columns change. A figure that fits is drawn
  exactly as before, and a wider frame tries the authored row again. A grid
  with both `row=` and `col=`, and a row with per-column y scales, keep their
  columns. `vsave` files and `sdraw` figures keep the authored grid (snag
  `facet-panels-do-c5e27bab`, decision `011uy8g`).

## 0.2.117

- Legends that AlgebraOfVega places beside a container-sized plot (the
  default, when the figure sets no legend `orient`) now move above it as soon
  as the plot, or each panel of a facet grid, would get narrower than 200 px
  beside them, Vega-Lite's default plot width. Before, they moved only when
  the figure would not fit even with a 100 px plot, so a frame just wide
  enough kept them beside a plot squeezed to between 100 and 200 px. A square
  map (`config(axis=(; aspect=1))`) with a 231 px key was drawn 121 px wide in
  a 423 px frame, while a narrower 383 px frame drew it 330 px wide with the
  key above (snag `legend-beside-sq-8c1be884`). A plot that keeps 200 px
  beside its legends is drawn as before, a legend whose `orient` the figure
  sets stays where it is, an automatic `layout=` wrap still narrows and drops
  columns first, and a frame that widens again tries the legends beside the
  plot again.
- A size legend above or below a fitted plot now wraps its entries into as
  many columns as fit the frame, as the plot's other symbol legends have since
  0.2.111. Its symbols of different sizes stand at different heights in their
  row, so the runtime did not see the row and left it running past the frame.

## 0.2.116

- A container-sized figure is corrected until it fits its frame exactly.
  The correction after the first paint left a figure up to 2 px wider than
  its frame, so the frame scrolled sideways by those 2 px and showed a
  scrollbar under the figure on a desktop with classic scrollbars (a map
  405 px wide in a 403 px column at 980 px, charts 368 px wide in 366 px
  frames on a phone). Such a figure now takes one more correction, about
  2 px off its plot. A figure that already fitted is drawn as before.

## 0.2.115

- On a touch screen the "Show data" bar under a captioned figure (and its
  "Show summary" form) is at least 44 px high too, with its chevron and label
  centred in it, as the figure's other controls have been since 0.2.112. On an
  HTMXObjects page, whose disclosure look pads a 24 px line by 0.6 rem, it was
  43.2 px. With a mouse it keeps the page's disclosure look.

## 0.2.114

- A container-sized figure that would not fit its frame even with its plot at
  the 100 px floor (a phone's frame, or a narrow desktop column) now changes
  its layout before the frame scrolls sideways. First, legends beside the
  plot move above it, stacked one under another, and their entries wrap into
  as many columns as fit (0.2.111). Then long labels break onto two lines at
  the space nearest their middle: the category labels of a left or right axis,
  and legend labels, every word kept. A legend whose `orient` the figure sets
  stays where it is (its labels may still break). Axis titles, tick numbers
  and labels under 12 characters stay on one line. A figure that fits its
  frame is drawn as before, desktop widths included, and a figure whose
  frame widens again tries without these layouts.
- When narrowing the plot no longer narrows the figure (a legend entry or a
  title wider than the frame is what sticks out), the plot keeps the width it
  had instead of dropping to the 100 px floor, and the frame scrolls by what
  sticks out. Before, a phone drew such plots 100 px wide. A drawing that
  grew while its plot narrowed (rows that arrived in between) is no longer
  read as such a shrink: its overflow is corrected afresh, where before the
  plot dropped to 100 px for a moment.
- Faceted panels share one axis title, as AlgebraOfGraphics draws them
  (`config(facet=(; singlexlabel, singleylabel))`, `automatic` by default):
  a `col=` grid or a `layout=` wrap draws its x title once below the panels,
  and a `row=` grid its y title once beside them, when every panel has the
  same title and the facet's own header title is hidden (`col=:method => ""`).
  Before, every column repeated the x title, and narrow panels' titles ran
  into each other. `singlexlabel=false` (or `singleylabel=false`) keeps one
  title per panel, as in AoG. A visible facet title (the field's name or
  label), per-panel titles (`xlabels=`, `ylabels=`) and a wrap's y titles
  stay as they were; `sdraw` is unchanged.
- `config(axis=(; aspect=…))` now works on `vdraw` and `vsave`, as it already
  did on `sdraw`: a number `r` or Makie's `AxisAspect(r)` gives the plot area
  height = width / r, and `DataAspect()` makes one data unit as long on both
  axes. In the browser the height follows the plot's fitted width; an
  authored `height` caps it, and the plot narrows instead. `vsave` uses the
  authored or default width, and for `DataAspect()` the ratio of
  `axis=(; limits=…)` on both axes. Before, the Vega-Lite path dropped
  `aspect` without a word. Any other value is an `ArgumentError`.

## 0.2.113

- A faded frame (a plot or data table that scrolls sideways, 0.2.112) changes
  nothing drawn outside it. With 0.2.112, Chromium drew a translucent element
  after a faded frame, such as a figure caption at `opacity: .85`, in a layer
  of its own, and that element's text lost its subpixel smoothing: lighter
  strokes on Linux and Windows desktops. `aov.css` now gives a faded frame
  paint containment (`contain: paint`; a data table's frame keeps its
  `inline-size` containment beside it, and a printout drops both with the
  fade). The frame already clips what it holds, so nothing is clipped that was
  shown before.

## 0.2.112

- On a touch screen (a coarse primary pointer: a phone or a tablet, in its
  mobile or its desktop view) every control AoV adds to a figure is at least
  44 px high: the Ribbons | Intervals and "Show intervals" switches, the frame
  player's ▶ (also 44 px wide) and its slider, the rows of a caption's download
  menu, a map's reset button and a data table's pager. Before, they were 20 to
  28 px high on a phone. Vega's tooltip, which a tap opens, is set at 14 px
  (its title at 16 px) instead of 11 px (13 px). With a mouse every control and
  the tooltip keep their size. The caption row's own buttons ("⬇ Export ▾")
  take HTMXObjects' caption look and size.
- A plot or data table that scrolls sideways in its frame fades out at each
  edge it continues past, so a cut figure no longer looks complete on a screen
  that draws no scrollbar until the reader scrolls (a phone, or an overlay
  scrollbar). The runtime keeps the frame's `data-aov-continues` attribute
  (`"left"`, `"right"` or `"left right"`) current as the reader scrolls and as
  the container or the plot changes width; `aov.css` fades those edges. A
  focused frame and a printout show no fade, and a frame that fits carries no
  attribute.

## 0.2.111

- A container-sized plot's top or bottom symbol legend
  (`config(config=(; legend=(; orient="top")))`) lays its entries out in as
  many columns as fit the container, and the plot keeps the container's width.
  Before, a row of entries wider than the container shrank the plot to its
  100 px floor and still ran past the frame: a map with a seven-group top
  legend in a 405 px column was drawn 100 px wide. A resize lays the legend out
  again for the new width, and so does a data change that adds entries. An
  authored legend `columns` or a vertical `direction` is kept; a legend beside
  the plot still takes its room from the plot.

## 0.2.110

- `sdraw`, `sdraw_file` and `sdraw!` draw four Vega-Lite spellings that
  AlgebraOfGraphics spells differently, and refuse three it cannot draw, with
  an `ArgumentError` that points to `vdraw` and `vsave`. Before, each failed
  inside AlgebraOfGraphics or Makie, and nine gallery examples had no static
  PNG.
  - `mapping(:x, :y, color=:value) * visual(Heatmap)` draws as AoG's
    `mapping(:x, :y, :value)`. A `Heatmap` with no value column is refused.
  - `visual(Band)` with only x and y draws an area filled from Vega-Lite's
    baseline: 0 when the y values span it, otherwise their minimum. A
    `stack` on `y` in a `config(encoding=…)` override is refused.
  - `mapping(:value; y=:level) * density()` (a ridgeline) draws one `row=`
    panel per level, each curve over that level's own range. A ridgeline
    layered with other marks (a raincloud) is refused.
  - `visual(Scatter; filled=false)` draws hollow markers outlined in the
    marker's colour; a `color=` mapping colours the outlines.
    `filled=true` is Makie's default.

## 0.2.109

- `with_plot_caption(nothing, caption; plot_id, texts)` draws the figure of a
  plot with nothing to draw, so a spec builder that returns `nothing` when it
  has no usable rows passes that straight through. The figure keeps its
  caption (title, short summary, "More" text), `id` and number in a `numbered`
  document, and shows the `no_data` text ("(no data available)", German
  "(keine Daten verfügbar)") where the plot would be, in the browser and in
  the Markdown view. It has no downloads and no "Show data" preview; Share
  and `extra_actions` stay. The plot's other keywords are accepted and change
  nothing, so one call site draws either state. Before, `nothing` drew an
  Export menu and a data preview for a plot that did not exist, and said
  nothing about the missing data. A spec with zero rows is still drawn as a
  plot.

## 0.2.108

- Grouped point, gradient and dot intervals use their declared colour domain
  for otherwise unspecified offsets in both orientations. Their rules and
  median points share one order without Vega-Lite's conflicting-sort warning.
  Explicit offset sorts/domains take precedence; other dodge fields default
  to ascending order. Declared but absent colour categories retain their slots.

## 0.2.107

- Table column names containing dots, brackets, quotes or backslashes remain
  literal keys through mappings, facets, analyses, maps, picker remaps and live
  row updates. Integer selectors retain the same meaning. Caller-authored raw
  Vega-Lite field paths keep their path syntax, and source rows are unchanged.
- Browser and static export use the matching maintained Vega-Lite repair for
  escaped fields, regression/loess output keys and quoted tooltip/ARIA labels.
  Static export requires the `aov-legend-84f001ffebf1` vl-convert build.

## 0.2.106

- `linear(interval=:confidence)` uses GLM's Student-t intervals, correcting the
  approximate band widths, especially for small groups. `level` is respected
  continuously; `interval=:prediction` now includes new-observation uncertainty.
  Bands honour `npoints` (default 200) and pass `dropcollinear` to GLM. The
  default and `interval=nothing` retain Vega-Lite regression.
- **Breaking:** bands reject groups without positive residual degrees of
  freedom or a full-rank design instead of emitting invalid coordinates.
  Supply at least three observations with varying x per group, or omit the band.

## 0.2.105

- Automatic summary tables preserve numeric row keys, including years and
  fractional identifiers. `sigfigs` rounds only estimates and interval bounds,
  in both the browser summary pane and `plot_summary_table`.

## 0.2.104

- Plot renders are serialized per id, coalescing pending theme, sizing and
  specification changes to the latest request. Disposal cancels queued redraws
  and finalizes late results; independent plots can still render concurrently.
- Initial rendering and redraw failures appear as accessible text in the plot
  and emit a bubbling `aov:error` event with `detail.id` and `detail.error`.
  Successful retries clear the notice. `plot_texts` includes `render_error`.
- Host-themed plots resolve `currentColor` in Vega-Lite configuration colour
  properties on every render, including composite boxplot parts. Explicit
  colours and caller-owned specifications and options are preserved.

## 0.2.103

- Multi-field channel-picker selections recompute their combined values when
  raw rows change in the browser. Colour and facet combinations follow
  `update_data`, `append_data`, `replace_data`, `remove_data`, `update_spec`
  and `data(bound(...))` updates, including selections made after an update.

## 0.2.102

- Nonpositive raw positional values are excluded from logarithmic drawings
  before they can poison the scale domain. Positive Scatter, Lines and Text
  marks remain visible, including layers sharing a log scale; independent
  linear panels keep their rows. Range endpoints are checked too. Filtering
  follows fetched and live rows while leaving the source data unchanged.
  Lines connects the remaining valid samples. Aggregate and binned encoding
  inputs are not filtered, since that would change the calculation; use
  `symlog` when zero or negative observations must remain visible.

## 0.2.101

- `Errorbars` uses Makie's relative-error semantics: `mapping(:x, :y, :error)`
  draws `y ± error`, and a fourth positional supplies the upper error distance
  independently. `direction=:x` applies those distances along x while keeping
  the same x/y centre coordinates. `Rangebars` keeps its absolute endpoints;
  its horizontal form takes the y position followed by the lower and upper x
  bounds. Both forms preserve linewidths and whiskers in browser and SVG output.
- **Breaking:** callers that used `Errorbars` for absolute lower/upper bounds
  must use `Rangebars`. Earlier interactive output incorrectly treated the
  third Errorbars positional as an absolute endpoint and ignored the fourth.

## 0.2.100

- ECDF plots partition point-mass jumps and ordinary stepped curves by the
  complete mapped group, including combined color, linestyle and detail/group
  mappings. Mixed distributions no longer draw spurious jumps for ordinary
  groups when more than one grouping field is mapped.

## 0.2.99

- Continuous fill and stroke mappings with the same paint scale share one
  gradient colour bar, including heatmaps with automatic seam outlines.
  The maintained Vega-Lite compiler preserves explicit guides and categorical
  legend interactions. AoV no longer rewrites scale domains or hides a stroke
  legend to obtain this result; disabling one channel's legend leaves the
  other channel's guide visible.
- **Breaking:** `vsave` now selects Vega-Lite 6.5.0 explicitly and requires the
  maintained [vl-convert build](https://github.com/nsiccha/vl-convert/releases)
  with the same legend repair as the browser renderer. Replace the former
  1.9.0 executable on `PATH`, or point `AOV_VL_CONVERT` at the maintained build.

## 0.2.98

- Refresh package, gallery, docs and test dependency contracts to the current
  maintained Julia package lines. Both gallery manifests record current exact
  ecosystem commits and updated registered dependencies; Julia 1.10 remains
  supported through the reviewed PrecompileTools 1.4 compiler adapter in
  app, docs and test environments. The gallery and its examples use the
  package's `preaggregate` helper.
- Upgrade the browser runtime to Vega 6.4.0, Vega-Lite 6.5.0 and Vega-Embed
  7.4.0. Generated specifications use the Vega-Lite 6 schema; CDN, vendored
  and inline output share the same verified bytes and integrity hashes.
  AoV explicitly keeps its canvas renderer and 200 px continuous-view defaults;
  callers can still select SVG and override plot dimensions.
  Notebook integrations can request `application/vnd.vegalite.v6+json`; the
  existing v5 MIME entry point remains an alias for the current JSON output.
- Refresh docs tooling and GitHub Actions, keep a reproducible npm lockfile,
  and run macOS tests on the runner's native architecture. Public dependency
  setup no longer needs a personal access token.
- Keep runtime and locale asset bytes stable on Windows checkouts, and align
  report-caption and legend-fit checks with the current renderer contracts.

## 0.2.97

- Categorical X/Y axes accept `value => label` entries in
  `scales(X/Y=(; categories=[...]))` on `vdraw`, `to_vegalite`, and `vsave`.
  Distinct values keep separate ordered slots even when their labels match
  or are blank. Source rows, tooltips, and linked-selection keys retain
  their original values. Axis remapping releases these labels with the old
  field and restores them when returning to it.

## 0.2.96

- Integer column selectors resolve through the input table's column order in
  Vega-Lite plots, including analyses, layered plots and channel pickers.
  Positional and named selectors retain their modifiers and display labels;
  invalid indices fail when the table's column names are indexed. Caller
  tables and mappings are unchanged.
- `sample_posterior_draws(n=...)` returns equally sized columns even when `n`
  is not divisible by four. It produces `n` draws per parameter, with chain
  IDs cycling through 1:4 within each parameter; random draws are unchanged.

## 0.2.95

- Caption share links remove `force=` and `plot_height=` only from the query,
  preserving URL fragments, path text and unrelated parameters.
- Caption share/download actions preserve quotes, backslashes, line breaks
  and Unicode in labels, copied feedback and download filenames by emitting
  complete JSON string literals in their JavaScript.

## 0.2.94

- `classify_columns` and `table_to_rows` accept row-oriented Tables.jl sources,
  including vectors of named tuples and typed empty row tables. They normalize
  through `Tables.columns` once per call, preserving column classification,
  lazy column support and the `Vector{Dict{String,Any}}` row output.

## 0.2.93

- `preaggregate` preserves each grouping column's element type, including for
  empty inputs. Numeric grouping coordinates now give plain marks quantitative
  axes, and `Date`/`DateTime` grouping coordinates give plain marks and ribbons
  temporal axes. Quantile values, column names and group ordering are unchanged.
  Use `nonnumeric` explicitly when a numeric grouping coordinate should be
  categorical.

## 0.2.92

- Cell charts keep their aligned totals, styling and shared column axis when
  HTMXObjects renders a cell as a row header (`th`). The HTMXObjects floor is
  now 0.1.216, whose row headers the browser tests exercise.

- **A captioned figure names its live plot.** Vega names the element a
  plot draws into (`role="graphics-document"`) from the spec's
  `description`, and AoV set none, so every live plot carried Vega's
  default name, "Vega visualization", and a screen reader announced each
  figure the same way (WCAG 2.2 1.1.1 Non-text Content and 4.1.2 Name,
  Role, Value). Now `with_plot_caption` (both forms, a picker figure, and
  `to_html(spec, caption; …)`) gives each plot in the figure the figure's
  text alternative as its name: `alt`, or else the caption's title and
  short summary joined by " — ", the text a report already uses as the
  figure image's alt text. The figure carries it as `data-aov-description`
  and the runtime writes it into the embedded copy of the spec on every
  embed, so a re-embed or an `update_spec` keeps it. A spec with its own
  `description` (`config(description="…")`, or a hand-written spec's
  top-level `"description"`) keeps that name; outside a captioned figure
  `config(description="…")` is how a plot gets one. The page needs this
  version's runtime (`vega_head`).
- **`alt` with `static_image=false` names the live plot** instead of
  being an `ArgumentError`; the Markdown views are unchanged.
- **`config(description="…")` reaches the plot when per-panel Y scales
  split a facet into panels.** A `col=`, `row=` or `layout=` facet with a
  per-panel Y scale (`scales(Y=(; scale=Dict(…)))`, or a per-panel
  `domain`/`clamp`), which AoV draws as a concat of its panels, dropped the
  spec's top-level `description`; it now keeps it.

## 0.2.91

- **Each panel of a facet with unlinked axes zooms on its own.** In a
  facet with `config(facet=(; linkxaxes=:none))` or `linkyaxes=:none`, a
  wheel zoom or a drag over one panel used to move every panel to that
  interval, far from most panels' data (a QT interval near 400 ms beside
  coefficients near 0). Now it moves only that panel's unlinked axes. An
  axis the panels share still zooms in every panel, and a double-click
  still resets them all. The figure keeps its facet: headers, the readout,
  sizing, the channel picker, the legend, the caption and the CSV are
  unchanged. This holds for `row=`, `col=` and wrapped `layout=` facets,
  with or without `config(legend_zoom=true)` (a legend selection replaces
  a panel's own zoom, as it replaces a shared one), in `vdraw` pages, saved
  HTML cards and the bare `to_html(spec)` page. Static output (`vsave`,
  `sdraw`, report images) is unchanged.

## 0.2.90

- **A filled mark's shape or size legend keeps its symbols in the
  browser.** A Vega-Lite spec embedded with `AoV.embed` (a hand-written
  one, such as a KB brief's chart) whose `point` mark has `filled: true`
  and that encodes `shape` or `size` beside `color` drew that legend's
  labels with no symbol at all, on light and dark pages; bare `vegaEmbed`
  drew them. The keyed highlight (`AoV.highlight`) gives every layer
  without an opacity encoding a dimming condition, and that condition had
  no else value: Vega-Lite reads a legend's symbol opacity as the largest
  value the encoding names, which was `NaN`. The condition now carries the
  opacity Vega-Lite draws the layer at, found as Vega-Lite finds it (the
  mark's `opacity`, the spec's `config` styles, `config.<mark>`,
  `config.mark`, else 0.7 for unaggregated points and 1 otherwise), so
  every such legend is drawn as bare `vegaEmbed` draws it, and a colour
  legend keeps Vega-Lite's 0.7 on scatter points instead of drawing at
  full strength. The highlight now dims a layer whose `config` sets its
  opacity to 15 % of that opacity, not of 0.7. One difference remains:
  when only a `config` sets the marks' opacity, the legend is drawn at
  that opacity, where bare `vegaEmbed` draws it at full strength.

## 0.2.89

- **A chart that follows a click selection logs no `Infinite extent`
  warning while it has no rows to draw.** A figure with
  `config(select=(; field, group, initial))` opened from an address naming
  another key (`?<group>=<key>`) carries the `initial` keys' rows, which the
  selection leaves out while the named key's `by_url` rows are fetched;
  Vega then warned `Infinite extent for field "<f>": [Infinity, -Infinity]`
  for every axis field, as it did for a chart with nothing selected. Rows a
  selection leaves out now count as no rows, as an empty layer has since
  0.2.64. Rows the selection keeps that hold no finite value still warn.
  The CSV and data panes of such a chart now also leave out a row whose
  key is the empty string, as its drawing already did.

## 0.2.88

- **A click on a map item chooses what other charts draw, in the browser.**
  `config(link=(; group, key, on=:click))` makes a click, or a long press on a
  touch screen, select the mark's key for its link group (Shift-click adds or
  removes one; hovering still dims as before). A figure with
  `config(select=(; field, group, initial))` draws only the rows whose `field`
  is a selected key, refitting its unpinned axes, with no request and no
  re-embed, so a static export keeps the drill-down. `initial` is shown
  before any click; with nothing selected the figure shows the `plot_texts`
  word `select_hint`. The clicked map outlines its selected marks; the
  selection is kept in the page address (`?<group>=<key>`, opt out with
  `address=false`), survives re-embeds, reaches charts embedded later, and
  the CSV, data preview and saved HTML cards follow it. Page script uses
  `AoV.select(group, keys)` and `AoV.selected(group)`, and hears
  `aov:select` on `document`.
- **`by_url(rows, "…/{field}.json")`**: on a figure that follows a selection
  on `field`, the page carries only the initial keys' rows and the browser
  fetches each selected key's rows from its own address once. A `{column}`
  placeholder on a figure that follows no selection on it is an
  `ArgumentError`.
- `config(select=:field)` keeps its dropdown meaning. `sdraw`, `cell_charts`,
  a `vconcat` panel and `config(frame=…)` refuse the selection form with an
  `ArgumentError`, as does a summary computed from raw draws whose table has
  the key column (snag `click-a-map-key-a85f71a9`).

## 0.2.87

- **A figure with error bars or box plots pans and zooms, with no console
  warning.** AoV puts its automatic zoom/pan selection on a layer that can
  hold one: a composite mark (`Rangebars`, `Errorbars`, `BoxPlot`, which
  Vega-Lite draws as `errorbar` and `boxplot`) is passed over, and its marks
  zoom with the layer beside it through the scales they share. The selection
  zooms only the axes that layer draws, and a figure of composite marks alone
  gets none. Before, a faceted figure whose first layer was a `Rangebars`
  logged `WARN Selection not supported for errorbar yet.` and Vega-Lite
  dropped the selection, so the figure had no pan or zoom, and an unfaceted
  figure with any composite layer had none either. Moving a `Scatter` first
  in the sum to avoid the warning is no longer needed.

## 0.2.86

- **The readout keeps each layer's series apart.** A layer coloured by a
  constant (`mapping(...; color=direct("Fit"))`, or `"color": {"datum": "Fit"}`
  and its `fill`/`stroke` spellings in hand-written Vega-Lite), a one-entry
  legend, is named by that entry, as a `visual(...; label=…)` layer is. Layers of one name that plot different columns (an observed mean and a
  fitted curve under one y title) are one row each, and an interval layer
  (`y2`: a band, a rule) goes with the value layer drawn next after it. A
  layer's y title is read from `axis.title` too. Before, every uncoloured
  layer of one y title was one row: a hand-written mean ± 2 SE rule, its mean
  point and a fitted step line read `19.9 (17.3–23.4)`, the fit's value with
  the rule's interval, and the mean was not shown.
- **A line with points is read.** `visual(ScatterLines)`, and any line, area,
  trail or rule drawn with a point overlay (`mark.point`, or an area's
  `mark.line`), is in the readout; before, Vega-Lite's name for the overlaid
  mark was not found, so such a layer was left out, and a figure whose only
  line had points showed no readout.

## 0.2.85

- **A `vconcat` stack answers the MIME `show` methods a figure answers.**
  `show(io, MIME"application/vnd.vegalite.v5+json"(), stack)` writes the
  stack's Vega-Lite JSON (`to_json(stack)`, with each panel's own zoom), and
  `text/html` and `text/markdown` write its page fragment (`to_html`) and its
  `?plain` summary (`plot_summary_md`), as for one figure. A report that reads
  a figure's Vega-Lite through the MIME, for its Markdown page or a PDF export
  through vl-convert, raised a `MethodError` on a stack before.

## 0.2.84

- **`vconcat(a, b; linkxaxes=:none)` stacks panels that each keep their own x.**
  Every panel keeps its own x scale, draws its own x axis and pans and zooms on
  its own, and the readout follows the panel under the pointer. The colour
  legend and its selection stay one for the stack. Use it for panels in
  different units, such as a forest of QT parameters near 400 ms over one of
  coefficients near 0. `linkxaxes` is AlgebraOfGraphics' keyword: `:all` (the
  default) keeps one x scale and zoom for every panel, as before, and
  `:colwise`/`:minimal` read as `:all`/`:none` for one column of panels.
- **A zoom in one panel of a composition moves only that panel's own axes.**
  AoV's automatic pan/zoom was one selection named `grid` in every panel, and
  Vega-Lite merges same-named selections across the panels of a composition,
  so every panel's scale read one selection. A zoom in one panel then moved:
  - the y of the other panels of a `vconcat` stack that plot the same y column;
  - the y of every panel of a row, wrap or column figure with per-panel Y
    scales (`scales(Y=(; scale=Dict(...)))`).

  An axis the panels share still zooms in every panel. Each panel's own axes
  zoom through its own selection, `grid_p<k>`. A stack hand-built from
  `to_vegalite` figures (`VegaSpec(Dict("vconcat" => …))`) still shares one
  zoom across its panels: write `vconcat(…; linkxaxes=:none)` instead.
- **A `vconcat` stack offers the "Show intervals" switch** when a panel draws
  interval marks beside other marks, as each panel does alone.
- **A lowered figure lowered again keeps its one zoom.** Passing an edited
  `to_vegalite` Dict on as `VegaSpec(dict, nothing)` (also as a `vconcat`
  panel) used to add a second zoom selection beside the first; Vega-Lite
  merged them, so only the emitted spec showed it. `vconcat` also lowers such
  a panel from a copy, leaving the caller's Dict as it was.

## 0.2.83

- **A click on blank plot space clears a legend selection on facet panels and
  tooltip scatters too.** With a colour legend's entries selected, a click on
  an empty part of a facet panel, or anywhere on a scatter with tooltips away
  from the points, now clears the selection, and with `config(legend_zoom=true)`
  brings back the full view, as the documentation said. Before, Vega-Lite read
  such a click as a click on a mark (the panel's background, or the
  nearest-point overlay that answers the tooltips) and set the selection to the
  last clicked legend entry again: nothing cleared, and a selection of several
  entries shrank to that one entry, zoom included. A click on a mark's own
  shape, a pan, and a click with Shift held now leave the selection as it is
  (Shift with a click there used to drop the last clicked entry). This holds on
  every figure with legend selection, with or without `legend_zoom`; a click
  outside the plot areas and a click on an entry still work as before. Static
  output (`vsave`, `sdraw`) is unchanged.

## 0.2.82

- **A "Show intervals" switch on every figure with interval marks.** A figure
  that draws `Rangebars`, `Errorbars`, `Band`, the rules of `pointinterval`,
  `gradient_interval` or `dotinterval`, the bands of `lineribbon`/`ribbon` (in
  both drawings of its Ribbons | Intervals switch) or the `interval=` bands of
  `linear()`/`smooth()`, beside other marks, now gets a pressed button that
  hides and shows them; they are shown by default. While they are hidden, an
  axis whose range they set refits to the marks still drawn, so wide intervals
  no longer flatten the estimates; an authored domain or axis `limits` stays.
  Hiding changes nothing else in the view (zoom, legend selection), and the
  reader's choice survives a resize, a theme switch, a picker change, the
  Ribbons | Intervals switch, `update_spec` and `replace_data`. The button sits
  in a captioned figure's action row, else after the plot; its text is
  `plot_texts(...).show_intervals` ("Show intervals", German "Intervalle
  zeigen"). It works through `vdraw`/`to_node`, `with_plot_caption`,
  `to_html(spec, caption; …)` and saved HTML cards; `vsave`, `sdraw` and
  report images draw every interval, as before. `AoV.setIntervals(id, shown)`
  sets it from page code, and the new `intervals_switch(spec)` says from Julia
  whether a figure offers it (`:no_intervals`, `:only_intervals` otherwise).
  `PlotTexts` gains the field `show_intervals`.

## 0.2.81

- **`config(legend_zoom=true)`: a legend selection zooms the axes to it.**
  Opt-in. Selecting entries of a categorical colour legend (click, shift-click)
  then also zooms each panel's x and y axes to the marks of the selected
  entries, with a 5 % margin so edge points are drawn whole; clicking blank
  plot space brings back the full view, and a double-click reset behaves as
  before. Only layers coloured by the legend's field count: an uncoloured
  layer (a dashed identity line, `HLines`/`VLines` rules, a reference band)
  does not hold the range and is cut at the frame, as during a zoom. In a
  facet with independent scales (`config(facet=(; linkxaxes=:none,
  linkyaxes=:none))`) each panel zooms to its own selected marks; with shared
  scales every panel takes their common extent; a panel with no selected marks
  keeps its range. An authored domain or axis `limits` is kept. A new
  selection replaces the reader's own pan/zoom, a wheel zoom then starts from
  the zoomed view, and panning keeps the selection (the click that ends a drag
  no longer clears it on these figures). It works through `vdraw`/`to_node`,
  `with_plot_caption`, the channel picker, `update_spec` (an active zoom
  re-fits to the new rows) and saved HTML cards. `vsave`, `sdraw` and report
  images are unchanged, and so is every figure without the setting: a legend
  selection there only dims.

## 0.2.80

- **`visual(...; clip=true)` cuts an analysis's marks at the frame.** The
  attribute reached a plain mark only: an analysis builds its marks itself, so
  `pointinterval()`, `pointinterval(bands=…)`, `gradient_interval()`,
  `dotinterval()`, `lineribbon()`, `ribbon()`, `density()`, `histogram()`,
  `linear()`, `smooth()`, `frequency()` and `expectation()` drew every mark
  unclipped. The interval and ribbon analyses logged "ignoring `clip`" once a
  session, and the others said nothing. On an interactive page, pan and zoom
  then drew each mark whole until the reader zoomed, so a forest of
  `pointinterval(bands=…)` with an x domain narrower than its intervals grew a
  canvas wide enough to hold them (23,612 px on a report, with the plot pushed
  out of sight). Now every mark such a layer draws carries the authored
  `clip`, and the page keeps it cut from the start, as `vsave` does: the
  intervals end at the frame and the figure keeps its width. `clip=false` is
  written as authored and keeps the marks whole even once zoomed. On `sdraw`,
  Makie cuts every plot at its axis anyway, so `clip=true` holds there and
  `clip=false` on a ribbon logs a warning that it is ignored (snag
  `pointinterval-ma-10864d08`).

## 0.2.79

- **A colour legend over a band and a line draws its swatch like the line.**
  Vega-Lite draws a merged colour legend's swatch like the first layer coloured
  by it, and for a coloured `lineribbon()` that is the outer band at 20 %
  opacity: every swatch was a pale tint of its median line, neighbouring palette
  colours were hard to tell apart (10, 50 and 60 mg in a five-dose figure), and
  on a dark page each was a dark dot on dark. Clicking an entry also dimmed the
  legend backwards: the chosen entry stayed at 0.2 while the others rose to 0.35.
  Now, when a legend's first layer is fainter than another layer under it, each
  swatch is drawn like the strongest line among them, a full-strength stroke with
  the line's width and dash (as a `visual(...; label=…)` entry is drawn like its
  line), or else at the strongest layer's opacity (a `ribbon()` without a line:
  its 60 % band). This covers `lineribbon()` and `ribbon()` with raw draws or
  `bands=`, and a band layered under a line such as
  `visual(Band; alpha=0.3) + visual(Lines)`, in light and dark mode, on `vdraw`
  and `vsave`; a click now keeps the chosen entry at full strength and dims the
  others. The channel picker keeps the look on the colour it moves in, also onto
  an uncoloured ribbon. A legend key the figure sets
  (`config(encoding=Dict("color" => Dict("legend" => …)))`) wins. Legends whose
  first layer is already the strongest (lines, scatter, `linear()`, the
  Intervals drawing of a ribbon) are unchanged, and so are the bands themselves
  (snag `color-legend-swa-8625457a`).

## 0.2.78

- **Bars start at zero, as in Makie.** `frequency()`, `expectation()` and
  `histogram()` now draw every bar from 0 on a linear value axis, as
  AlgebraOfGraphics' `barplot` draws it (`fillto` 0) on `sdraw`. Before, AoV's
  no-zero default fitted such an axis to the bar tops: the smallest bar had no
  length, and bars of equal height (three groups of 40 counts) drew an empty
  plot with no error. Vega-Lite brings 0 into a bar's axis only through its
  stack, and it stacks no aggregated bar without a colour, or whose colour is
  also its `dodge_x`; the stacked and raw `visual(BarPlot)` bars drew from 0
  already and draw exactly as before (snag `drew-counts-with-18a45731`).
  `to_vegalite` now writes `scale.zero: true` on the value axis of every bar
  that has no base of its own (`fillto`, a range, a log axis), and on every
  layer sharing that scale, where it wrote `false`: a test that pins a bar
  figure's spec sees the new value. Points, lines and the axis bars stand on
  keep the no-zero default, a `zero` the caller writes is kept (and on a bar's
  scale, its other layers take it), and `config(scales=scales(Y=(; zero=true)))`
  added only to make bars start at zero can be deleted.

## 0.2.77

- **AlgebraOfGraphics' `dodge` mapping draws grouped bars.**
  `mapping(:cap, :share; color=:scheme, dodge=:scheme) * visual(BarPlot)` now
  dodges the bars along the axis they stand on, as AlgebraOfGraphics does:
  `xOffset` for vertical bars, `yOffset` for `direction=:x` or a value-first
  mapping drawn horizontally. That is the channel `dodge_x`/`dodge_y` lower to,
  so the figure is the one `dodge_x=:scheme` gives. `frequency()` and
  `expectation()` bars dodge the same way, and `visual(BoxPlot)`, `Violin` and
  `CrossBar`, the other plot types with AoG's own `dodge`, take it on their
  category axis. Before, the spec carried an encoding channel named `dodge`,
  which Vega-Lite drops without an error, so the bars were stacked (snag
  `aov-emits-aog-do-6019d128`). Bars on a continuous axis, a `histogram()`'s
  bins among them, still lose the offset in Vega-Lite, as with `dodge_x` (todo
  `0bpqsx8`).
- **A mapping keyword that lowers to no Vega-Lite channel is an
  `ArgumentError`**, as AlgebraOfGraphics refuses a mapped attribute outside a
  plot type's aesthetic mapping. Such a keyword used to reach the spec under its
  own name, and the figure was drawn without it. The message names the keyword,
  the layer's plot type and the keywords AlgebraOfVega lowers. `dodge` on a plot
  type AoG gives none (`Scatter`, `Lines`, …) names `dodge_x`/`dodge_y`, and
  `dodge` together with the `dodge_x` (or `dodge_y`) of the same axis is
  refused, as in AoG. Vega-Lite channel names (`x2`, `y2`, `size`, `opacity`,
  `order`, `tooltip`, …) still pass as written. Upgrading: a figure that wrote
  such a keyword now raises; remove it or spell what it meant.
- **A column mapped twice is listed in the automatic tooltip under its label**,
  whichever mapping gives it: `color=:g => "Group", dodge_x=:g` reads "Group",
  where the unlabelled offset channel, which the tooltip lists first, used to
  leave the raw column name.

## 0.2.76

- **`using AlgebraOfVega` no longer loads Makie or AlgebraOfGraphics.**
  AlgebraOfGraphics cannot load without Makie, and the two were most of the
  load time of a consumer that only draws in the browser. AlgebraOfVega now
  defines the algebra itself (`data`, `mapping`, `visual`, `dims`, the selector
  helpers `renamer`, `sorter`, `nonnumeric`, `verbatim`, `presorted`,
  `direct`, `scale`, `scales`, `pregrouped`, `wrapped`, the analyses
  `density`, `histogram`, `linear`, `smooth`, `expectation`, `frequency`, and
  the plot-type names `Scatter`, `Lines`, `Band`, … and the unexported
  `Text`), with AlgebraOfGraphics 0.13's spelling, fields and defaults.
  Vega-Lite output is unchanged. `AlgebraOfVega.Makie` is now an alias of these plot-type names
  (`AlgebraOfVega.PlotTypes`), so `visual(AlgebraOfVega.Makie.Text)` keeps
  working; it is no longer the Makie package.
- **`sdraw`, `sdraw!` and `sdraw_file` need AlgebraOfGraphics and a Makie
  backend loaded**, for example `import AlgebraOfGraphics, CairoMakie`. They
  are the new `AlgebraOfVegaMakieExt` extension, and their drawings are
  unchanged. Without it, calling one is a `MethodError` that names what to
  load. With the extension, AlgebraOfGraphics' own `sorter`, `nonnumeric`,
  `wrapped`, … keep their meaning inside an AoV spec, and
  `AlgebraOfGraphics.draw`/`draw!` accept an AoV spec.
- **Makie alone is enough for Makie's own names in a spec:** with Makie (or
  CairoMakie) loaded, `visual(Makie.Text)` and `visual(Makie.Scatter)` read as
  AoV's plot types, `Makie.automatic` as `automatic` and
  `scale=Makie.pseudolog10` as `symlog` (the `AlgebraOfVegaMakiePlotTypesExt`
  extension).
- **Breaking:** code that writes `using CairoMakie`, `using Makie` or
  `using AlgebraOfGraphics` next to `using AlgebraOfVega` now gets ambiguous
  names (`Scatter`, `Lines`, `data`, `mapping`, …), because both packages
  export their own. Import them instead:
  `import AlgebraOfGraphics` and `using CairoMakie: Figure, save`, or
  qualify the names (`CairoMakie.Figure`).
- New dependencies: Colors (colour values read as Makie reads them) and
  Dictionaries (the algebra's keyword tables, as in AlgebraOfGraphics).

## 0.2.75

- **Listed axis tick values follow the rows in place.** A figure whose axis
  lists its tick values, such as
  `config(encoding=(; x=(; axis=(; values=ticks))))` with `ticks` the doses
  drawn plus the dose a marker shows, or the 1-2-5 values AoV lists on a log
  axis, is now updated in place when a same-id swap or `update_spec` brings
  other rows and another tick list: the plot keeps its element and Vega view,
  zoom and pan, the legend selection and the reader's Ribbons | Intervals
  choice, and the axis shows the new ticks, every one of them (the tick count
  beside them follows too). Each embed holds a scale's listed values in a view
  signal its axes read, and the swap sets it with the rows. Lists of numbers,
  strings, booleans and dates (`DateTime` values on a time axis) are covered.
  Before, a new tick list made the change structural: the figure embedded
  afresh, the zoom was reset and the reader's drawing went back to the
  starting one, although only data had changed (snag `same-id-figure-w-ca30c584`).
  A changed axis title, format or other axis property still embeds afresh.
- **A new dose ladder keeps a ribbon's interval drawing in place.** The
  intervals of a coloured ribbon's point-interval drawing are dodged by a step
  that is a share of the smallest gap between x values, so another set of
  doses brings another step. That step is now held in a view signal too, so a
  same-id swap or `update_spec` with a new ladder keeps the Intervals drawing,
  its view and the reader's zoom, and draws each interval where a fresh embed
  would. An authored x domain, which the dodge widens by half the step, still
  makes a new step structural.

## 0.2.74

- **Each facet panel can take its own Y `domain` and `clamp`.** Every
  `scales(Y=(; …))` key (`scale`, `domain`, `clamp`, `nice`, `zero`,
  `constant`) may be a `Dict` keyed by the panel's facet value, as `scale`
  already could:
  `scales(Y=(; scale=Dict(p => log10 for p in panels), domain=Dict("Ctrough (ng/mL)" => (0.3, 3e5)), clamp=Dict("Ctrough (ng/mL)" => true)))`
  draws every row on a log axis and cuts the Ctrough row's at 0.3, its lower
  values drawn on the axis edge, while the other rows fit their own ranges.
  It works on `row=`, `col=` and wrapped `layout=` facets, in both drawings of
  the Ribbons | Intervals switch, `vdraw`, `with_plot_caption` and `vsave`;
  `sdraw` refuses it, as it refuses per-panel scale types. The rows are not
  changed, so tooltips, the readout and the CSV keep their values. A per-panel
  key alone (a `domain` `Dict` with no `scale` `Dict`) re-lowers the facet to
  one view per panel too. Before, only `scale` was read per panel: a `Dict`
  on another key reached Vega-Lite as an object it cannot read.
- **Shared Y keys survive a per-panel `Dict`.** A key given as a plain value
  beside a per-panel one reaches every panel: `scales(Y=(; scale=Dict(…),
  domain=(1, 3), nice=false))` keeps the domain and `nice`. Before, a `scale`
  `Dict` dropped every other Y key without a warning.
- A `Dict` on an `X` (or `Z`) scale key is an `ArgumentError`: the panels
  share their x scale. Before, `scales(X=(; scale=Dict(…)))` dropped every X
  key without a warning.
- The Ribbons | Intervals switch's overlap score measures each panel on its
  own Y scale (type and fixed domain), per-column panels included, and a
  clamped domain as drawn, with the bands cut to it. A log y axis with a fixed
  domain of at most two decades is labelled at 1, 2 and 5 times each power of
  ten, whatever span its rows have.

## 0.2.73

- **Each panel of a wrapped `layout=` facet can take its own Y scale type.**
  `config(scales=scales(Y=(; scale=Dict("Cmax (ng/mL)" => log10, "AUC₂₄ (ng/mL·h)" => log10))))`
  on a figure faceted by `layout=` draws the listed panels on a log y axis
  and the others on a linear one, as the same `Dict` does for the rows of a
  `row=` facet and the columns of a `col=` facet. Before, a wrapped facet
  given the `Dict` was an `ArgumentError`. The panels become a Vega-Lite
  `concat` wrapped `columns` to a row: each panel keeps its own x axis on the
  shared x scale (its own x scale with `linkxaxes=:none`) and its own y axis,
  its value is its title, and the figure keeps its Ribbons | Intervals
  switch, legend, caption, CSV, link group, `ylabels` axis titles and picker
  colour remaps. The column count is the authored one (`config(columns=N)`,
  `scales(Layout=(; palette=wrapped(cols=N)))`), else AoG's near-square
  grid, which the browser replaces with as many panels as fit the plot's
  width and re-wraps when the width changes, as for a facet. Its readout
  follows the hovered panel, as a facet's does. A figure without a facet
  given a `Dict` is still an `ArgumentError`, now naming `layout=` too.

## 0.2.72

- **`embedded_spec(html, plot_id)` reads the spec a page hands the browser
  for a plot, with its rows.** It takes an HTML string or anything with a
  `text/html` `show` (a `vdraw`/`to_node` node, a `with_plot_caption`
  figure, an `update_spec` fragment) and returns the Vega-Lite spec AoV's
  runtime receives for that plot id, every inline dataset expanded to row
  objects as the runtime expands it. Its rows equal those of `to_json` for
  the same figure and `auto_remap` options. Use it in a test that checks
  what the browser receives: the page sends rows in an internal column form
  (since commit `b4e6407` also a faceted figure's merged tables, as parts),
  which a test reading `data.values` from the page text cannot compare. Throws an
  `ArgumentError` when the HTML holds no spec, or several, for the id.

## 0.2.71

- **A figure swapped in under the same plot id with the same structure is
  updated in place.** When a fragment brings a new figure under the id of
  the plot on the page (an htmx answer to a control change, a part sent
  ahead with `send_ahead`, the finished answer after such parts) and the new
  spec differs from the shown one only in its inline rows, the plot keeps
  its element and Vega view and the new rows are swapped in, as
  `update_spec` does: zoom and pan, the legend selection and the reader's
  Ribbons | Intervals choice stay, and the swap costs a data change instead
  of a full embed (measured on a three-panel time course: 298 → 134 ms to
  the last drawing, median of 12). The caption, tables and everything else
  come from the new fragment, as before. A changed structure, a channel
  picker, signals wired with `to_node(...; signals)`, a map (which starts at
  its fitted view, as a drill-down to other regions needs) and a framed plot
  still embed afresh. The plot element is the kept one, not the one the
  fragment brings, so a listener belongs on the document or an ancestor
  (`aov:click` and `aov:hover` bubble); no app on record attaches one to the
  element itself.

## 0.2.70

- **A table several layers draw is written once.** In a figure that layers an
  analysis (a `lineribbon`/`ribbon`, an interval) with other layers, the
  analysis's summary is now the figure's top-level `data`, which its layers
  inherit, as when it is drawn alone. Before, each of its layers carried its
  own copy: one reference line beside a three-colour ribbon (9 layers) wrote
  the table 9 times, 8.4 times the JSON of the ribbon alone, and `to_node` and
  `update_spec` sent the same multiple to the page. What Vega draws is
  unchanged: Vega-Lite merged the copies into one source.
- **A layered ribbon grows colour groups from data.** Its rows are now the
  plot's top-level rows (`source_0`), so `append_data`/`replace_data` rows that
  bring a new colour group draw it, as on a lone ribbon, instead of logging a
  console warning. The second of two ribbons in one figure still keeps a copy
  per layer and draws only the groups of its first render.

## 0.2.69

- **Each row of a `row=` facet can take its own Y scale type.**
  `config(scales=scales(Y=(; scale=Dict("Cmax (ng/mL)" => log10, "AUC₂₄ (ng/mL·h)" => log10))))`
  on a figure faceted by `row=` alone draws the listed rows on a log y axis
  and the others on the shared one (linear by default), as the same `Dict`
  already did for the columns of a `col=` facet. The panels become a stack
  on one shared x (Vega-Lite `vconcat`, as `vconcat(a, b)` draws it): their
  plot areas line up, the x axis is labelled under the bottom panel, and the
  figure keeps its Ribbons | Intervals switch, legend, caption, CSV, link
  group, `ylabels` axis titles and picker colour remaps. Its readout lists
  every panel's series under the panel's title, as a stack's does. A figure
  with a column facet still keys the `Dict` by column; a wrapped `layout=`
  facet, or a figure without a facet, given a `Dict` is an `ArgumentError`
  naming `row=`/`col=` (before, every figure without a column facet failed
  with "per-column Y scales need a column facet").

## 0.2.68

- **Each facet panel can title its own axis.** `config(facet=(; linkyaxes=:none,
  ylabels=:quantity))` titles each panel's y axis with the panel's value of a
  column that holds one value per panel (`xlabels=` does the same for x).
  Naming the facet column itself (`ylabels=:panel`) titles each axis with the
  panel's header text and leaves the header out; naming another column keeps
  the header, so it can name an output and the axis its quantity and unit.
  The figure stays one facet: the Ribbons | Intervals switch, wrapped
  `layout=` panels, the legend, caption, CSV and link group are unchanged.
  The tooltip's estimate row and a mark's value row read
  `Cmax (ng/mL): median (95% interval)` and `Cmax (ng/mL)` in place of the
  mapping's label, and the readout names a panel's uncoloured series by it.
  Each panel draws its own axis on that side. The titles follow data changes,
  render in `vsave` files, and `sdraw` labels each Makie axis. A panel whose
  rows hold two values of the column is an `ArgumentError` naming it; a
  figure without a facet ignores the setting. Before this, every panel showed
  the mapping's one label.

## 0.2.67

- **A stack's readout lists each panel's series under its y title.** In a
  `vconcat` stack whose panels are coloured by one field (two scenarios in
  each of three panels), the readout box keyed its rows by series name
  alone, so a name shared by panels was one row with the last panel's median
  and the widest panel's interval: `Scenario 1: −50 (11–115)`, a median in %
  beside a ng/mL interval. Each panel's series is now its own row, the
  panels are listed top to bottom, and a panel's rows sit indented under its
  y title. A panel whose only series is already named by that title (one
  uncoloured series) reads as before, without a heading. An uncoloured
  layer is no longer named by the first panel's colour field. Figures that
  are not stacks are unchanged.

## 0.2.66

- **A long data preview shows 1,000 rows at a time.** "Show data" (and the
  summary pane's table) built every row when it opened: on a 120,802-row
  animated map that took the tab from 0.4 to 7.1 GiB and 20 s, and a sort
  another 25 s. A table of more than 1,000 rows now shows one page of them,
  with a pager above and below it ("Rows 1–1,000 of 120,802 · ‹ Previous ·
  1 2 3 … 121 · Next ›"). A click on a column heading sorts all rows, in the
  order the table would get as a whole, and shows the first page. A line
  under the table says so and, when the figure has a CSV download, that it
  holds every row. On that map the preview now opens in 0.2 s at 0.5 GiB.
  Tables of 1,000 rows or fewer are built exactly as before. `PlotTexts`
  gains the pager's words: `table_rows`, `table_pages`, `previous_page`,
  `next_page`, `table_page`, `table_sorts_all` and `table_csv`, in English
  and German.

## 0.2.65

- **Axis limits reach only the layers drawn with that axis.**
  `config(axis=(; limits=(nothing, (0, 100))))` sets the y domain on every
  layer that draws a y, and no longer gives a layer drawn without that axis
  (a `VLines` rule has no y, an `HLines` rule no x) a field-less
  `"y": {"scale": …}` (or `"x"`). Vega-Lite
  dropped that with a console warning (`Dropping {"scale":{"domain":[0,100],…}}
  from channel "y" since it does not contain any data field, datum, value, or
  signal.`) on every render. The drawn figure is unchanged: layers share the
  axis scale, so the limits still hold for the rule. This matches the X/Y
  `scales` keys, which have reached only such layers since 0.2.28 (snag
  `axis-limits-inje-a456c174`).

## 0.2.64

- **A reference with no rows logs nothing.** A layer whose rows are empty,
  such as `data(bound(p; columns=(:patient_exposure,)))` drawn as `VLines`
  while `patient_exposure` is `Float64[]`, draws no mark. It no longer makes
  Vega warn `Infinite extent for field "patient_exposure": [Infinity,
  -Infinity]` on each update. The other layers set the shared axis, as before.
  Rows whose positions are all missing or non-finite still warn.
- A plot's own Vega warnings now carry its id (`[plot-id] WARN …`). Before,
  they carried the id of whichever plot was being drawn at that moment.

## 0.2.63

- **Constant reference labels follow their rows.** A reference line or span
  labelled with `mapping(...; text=direct("Detection limit"))` now draws
  its label, including after bound-data updates and in standalone HTML and
  report images. Empty rows remove both the reference and its label. Scalar
  strings, symbols, numbers and dates in `direct(...)` lower as data values,
  preserving scales without adding columns to the source table.

## 0.2.62

- Fixed mark colours accept **`:background`**: for example,
  `visual(Scatter; color="#1f6fb5", strokecolor=:background, strokewidth=1.5)`
  draws a blue point with an outline matching its plotting background. It
  works for `color`, `strokecolor`/`stroke` and `fill`. Browser plots follow
  their local solid page background through theme changes; an explicit plot
  background wins. Translucent ancestor colours are composited, and PNG/SVG
  downloads use the same surface. Saved HTML resolves its own page; `vsave`
  and bare exports use the configured background, white by default. Makie
  output resolves the destination axis background. Literal colours and
  `:ink` keep their existing meaning; palettes are unchanged. This is a
  solid colour, not an eraser over images or gradients (snag
  `preserve-the-cae-8de323c1`).

## 0.2.61

- **Captioned plots work without a `config` term.** `with_plot_caption`
  accepts bare `Layer` and `Layers` through the same rendering path as a
  `VegaSpec`: reports get the plot's SVG and alt text, the browser gets its
  automatic summary table, and `auto_remap` works. This applies to string
  captions, `CaptionSpec` captions and `title=` alike. Previously a bare
  layer was treated as an already-rendered node, losing those features.

## 0.2.60

- **`with_plot_caption(…; kind=nothing)` leaves a figure unnumbered** in an
  HTMXObjects `numbered(…)` document, as `with_caption(…; kind=nothing)` does:
  its caption reads its plain title, and the next figure is still "Figure 1".
  It keeps everything else `with_plot_caption` gives it: the report's image of
  the plot, its alt text and the downloads. Both forms and
  `to_html(spec, caption; …)` take `kind`, as they take `id`; `kind=:table`
  counts the caption as "Table N:". The default, `kind=:figure`, is unchanged,
  and outside a `numbered` document `kind` changes nothing. Before,
  `with_plot_caption` took no `kind`, so `kind=nothing` threw a `MethodError`
  (snag `give-one-with-pl-086d49f0`). Needs no newer HTMXObjects: every
  HTMXObjects that `[compat] HTMXObjects = "0.1.129"` admits takes
  `render_caption(…; kind)`.

## 0.2.59

- **Bars on a numeric or time axis are as wide as Makie draws them.**
  `visual(BarPlot)` over a continuous x drew every bar 5 px wide on `vdraw`,
  `with_plot_caption` and `vsave`, whatever the plot's width: Vega-Lite's
  `continuousBandSize`. Hourly bars 27 px apart read as separate sticks and a
  one-hour shower as a thin line. Each bar is now `width * (1 - gap)` wide in
  data units, centred on its position, as Makie and AlgebraOfGraphics draw it:
  `width` is the smallest step between the bars' positions (over the layer's
  rows; 1 when there is one position) and `gap` 0.2, so hourly bars are 0.8 h
  wide. They follow the plot's width, its zoom, `update_data`/`append_data`,
  rows a page computes (`data(bound(…))`), rows read `by_url` and a `vconcat`
  panel. `visual(BarPlot; width=w, gap=g)` sets them as in Makie, in the
  position axis's units (a time span such as `Hour(1)` on a time axis);
  a negative width or a gap outside `[0, 1)` is an `ArgumentError`.
  Horizontal bars (`direction=:x`) on a numeric y take the same thickness.
  **Visible on upgrade:** every bar chart on a continuous axis draws wide bars
  instead of 5 px ones. Before, `width=N` on a bar reached Vega-Lite as a
  width in pixels; a number is now Makie's data-units width. A width in
  pixels is Vega-Lite's `continuousBandSize`:
  `visual(BarPlot; continuousBandSize=8)` keeps Vega-Lite's drawing at 8 px,
  as does a Vega-Lite `width` object. Bars on a categorical axis, dodged, binned or
  aggregated bars, and `sdraw` are unchanged; `width`/`gap` on a categorical
  axis log a warning and are not applied. The channel picker's axis remap
  (`auto_remap_node(...; axes=true)`) is off for a figure with such bars, as for
  interval analyses and maps (snag `draw-hourly-amou-2b963e4e`).

## 0.2.58

- **A layer drawn with `visual(...; inspectable=false)` is left out of the
  readout**, as Makie's DataInspector skips such a plot. So a `Band` from 0 to a
  line's value is a wash under the line, and the line reads as a line:
  `data(rows) * (mapping(:hour, :base, :added) * visual(Band; alpha=0.35,
  inspectable=false) + mapping(:hour, :added) * visual(Lines))`, with `base`
  0 in every row, reads `Added dose rate: 0.4096` at the pointer's hour.
  - **Before**, the readout read the wash as the line's interval when the two
    shared a name, `0.41 (0.00–0.41)` (the value also rounded at the
    interval's width instead of four significant digits), or as a series of
    its own, `nSv/h: 0.0–2.6`, beside the line, whatever `inspectable` said.
  - **Also changes:** a ribbon or line drawn with `inspectable=false` (so that
    hover reaches the observations under it) leaves the readout too, and a
    figure whose only line or area is passive no longer gets a readout by
    default; `config(readout=true)` still gives one to its other layers.
  - **Unchanged:** an inspectable `Band` under a line of the same name is that
    line's interval, as before (snag `draw-a-line-with-66afe965`).

## 0.2.57

- **A figure's height is its plot area's, with one mark layer as with several,
  and a long y title no longer empties a low figure.**
  - **The defect.** `mapping(:hour => "Hour", :fall => "Precipitation (mm per hour)") *
    visual(BarPlot) * config(height=130)` drew no bars and no y ticks, only the
    x axis and a cut title.
    - A figure with one mark layer and no facets was sized by Vega-Lite's
      `autosize: "fit"`, where the height is the whole figure's.
    - Its rotated y title, centred on the plot area and longer than it, stuck
      out above and below, and Vega took that from the plot area.
    - Each layout pass (every `update_data`, `append_data`, `replace_data`,
      `remove_data`, `update_spec`, rows computed in the browser with
      `data(bound(…))`, and container resizes) measured it again around the
      smaller plot area: 73, then 36, then 0 px. A title such as
      "Exposure (ng/mL·h)" did the same at `height=80`.
  - **The change.** Such a figure now fits only its width to the container
    (`autosize: "fit-x"`). `config(height=…)` is the plot area's height, as it
    already was for layered, faceted and `vconcat` figures, in `vsave` files and
    in `plot_size`, and the canvas grows to hold the axes and titles.
  - **What looks different.** Every figure with one mark layer drawn by `vdraw`,
    `to_node` or `with_plot_caption` is taller than before by its axes, about
    50 px. A 130 px figure is now a 130 px plot area on a 179–187 px canvas, and
    an unsized scatter's canvas grows from 200 to 249 px. To keep a figure's
    old size, lower its `height` by about 50 px.
  - **Other effects.** Adding a layer no longer changes the plot area's height.
    A data change no longer leaves such a figure a few pixels shorter than a
    fresh render of the same rows. Figures with an authored width
    (`config(width=…)`, `fit_width=false`) keep Vega-Lite's own sizing, as before
    (snag `draw-a-low-figur-e0c74bcc`).

## 0.2.56

- **An axis that lists its tick values draws each of them.**
  `config(encoding=(; x=(; axis=(; values=[11, 42, 70, 101]))))` draws a tick,
  a grid line and a label at every listed value. Vega halves a listed set until
  it fits the axis's tick count, and AoV's default count (7 on x, 5 on y, since
  0.2.40) reached such an axis: twelve monthly values drew six, every second
  one, with no warning. AoV now states the number of listed values as that
  axis's `tickCount`, so a count set in `config` (AoV's default, or an authored
  `config.axisX`/`axisY`/`axis`) no longer thins them. The values AoV lists on
  a log axis are covered too: a log y axis taller than 200 px drew
  `0.01 0.05 0.2 1` and now draws `0.01 0.02 0.05 0.1 0.2 0.5 1`. A list that a
  signal computes (`values=(; signal="…")`) is kept as well. A `tickCount`
  written beside the values on the same axis is kept and thins them as before,
  and an axis that lists no values is unchanged. A `tickCount` that was
  repeated beside `values` only to keep them all can be deleted
  (snag `draw-a-line-figu-9ca9fcd0`).

## 0.2.55

- **The central point of an interval can be sized: `visual(; markersize=…)`.**
  `pointinterval(…) * visual(; markersize=2)` (raw draws or `bands=`) and
  `gradient_interval() * visual(; markersize=2)` draw the median or mean point
  2 px in size, as `visual(Scatter; markersize=2)` draws a dot (Vega area
  `markersize²/2`), on `vdraw` and in `vsave` files. Its white fill and dark
  ring stay; the ring thins with a point smaller than the default, so a small
  point still reads white over its interval. Use it where the intervals are only
  a few pixels long and the default point (8.9 px across) would cover them.
  It combines with a fixed `color`. A `markersize` that is not one positive
  number is an `ArgumentError`. Without `markersize` the output is unchanged.
  `dotinterval()` still reports a `markersize` as not applied, since it could
  mean its quantile dots. Before 0.2.55, `markersize` was dropped with the
  warning "applies only a fixed `color`" (snag `pointinterval-na-6aea7e31`).

## 0.2.54

- **A pre-aggregated interval figure states its widths and point:
  `probs=` and `point=` beside `bands=`.**
  `pointinterval(bands=[:q025 => :q975, :q25 => :q75], probs=[0.95, 0.5], point=:mean)`
  states that the bands hold the central 95 % and 50 % and that the centre
  column holds the mean; `lineribbon(bands=…)` and `ribbon(bands=…)` take the
  same two keywords. A captioned plot's summary caption then reads as for raw
  draws, "Mean [95% credible interval]" (German "Mittelwert
  [95%-Kredibilitätsintervall]"), `summary_ci=0.5` picks the 50 % band, and the
  tooltip reads "Change: mean (95% interval)". `probs` takes one probability
  per band, in the bands' order (widest first); a different count, a value
  outside (0, 1) or one that does not shrink is an `ArgumentError`. No number
  or row changes. Before, `bands=` ignored both keywords without a word.
- **A `bands=` summary caption uses the `interval` text.** It is
  `texts.interval` in every case, so `plot_texts(:de)` and an `interval=`
  override reach it. Without `probs=`, `{width}` is the widest band's columns:
  "Median [q025–q975 credible interval]", where 0.2.53 wrote
  "Median [q025/q975]" in every language.
- **A summary of means says "Mean".** `pointinterval`, `gradient_interval` and
  `dotinterval` with `point=:mean`, and a `bands=` figure with `point=:mean`,
  caption their summary with the new `PlotTexts` word `mean` ("Mean",
  German "Mittelwert"). Before, every summary caption said "Median".
- **An unknown `point` is refused.** `point` is `:median` or `:mean` on every
  form; before, the raw forms drew the median for any other value. A raw
  `lineribbon` or `ribbon` always draws the median, so `point=` there without
  `bands=` is an `ArgumentError`.

## 0.2.53

- **One ⬇ CSV click starts one download.** A captioned plot that draws
  several datasets (a curve and a separate reference value, observations and a
  model line, a map's value points) now lists one "⬇ CSV · <name>" entry per
  dataset in its Export menu, or in its caption row with
  `download_menu=false`, in place of the single "⬇ CSV". Each entry downloads
  that dataset's file under the same name and with the same rows as before
  (`<plot>__s1.csv`, or `<plot>_<label>.csv` through `layer_labels`), and the
  entry is named the way the "Show data" pane heads that table. A plot that
  draws one dataset keeps its single "⬇ CSV". Before, one click started one
  download per dataset: Chromium drops every download a page starts after the
  tenth within a second, so a figure with more than ten datasets lost every
  file after the tenth with no warning, and desktop Chrome asks the reader
  before a second download from one click. The entries are rebuilt after
  every embed and data change and when the menu opens, so a script that
  clicks them in a closed menu finds them. `AoV.downloadPlotData(id, base,
  labels, part)` takes the optional dataset name `part` (`"_s1"`, …) and then
  downloads that dataset only; without it, it still downloads every dataset.
  **For browser tests:** a test that clicks `name=/CSV/` on such a figure now
  matches one entry per dataset, so name the entry, for example
  `CSV · _s1`. A test that starts more than ten downloads within a second
  still loses downloads in Chromium, whatever AoV does.

## 0.2.52

- **A captioned plot can be cited by its number: `with_plot_caption(…; id)`.**
  Both forms (spec and pre-rendered node) and `to_html(spec, caption; …)` take
  `id`, the `<figure>`'s id, as HTMXObjects' `with_caption` does. In a
  `numbered(…)` document the caption reads "Figure 1: …" and `ref(id)` reads as
  a link "Figure 1" to the figure, on the page, in the Markdown and in a
  `pdf_report` PDF:
  `numbered(h.p("See ", ref("fig-posterior"), "."), with_plot_caption(spec, "Posterior"; plot_id="posterior", id="fig-posterior"))`.
  Before, the caption was numbered but carried no id, so `ref` threw
  `ArgumentError: ref: nothing numbered in this document has the id …`.
  `plot_id` stays the id of the plot inside the figure; an `id` equal to it is
  an `ArgumentError`. Without `id` the output is unchanged.
- `[compat]` states HTMXObjects' floor, `0.1.129`, the first version with
  `numbered`, `ref` and `render_caption(…; id)`.

## 0.2.51

- **Reference lines and periods name themselves through AoG's `text` mapping**
  on their own layer: `mapping(:t; text=:name) * visual(VLines)`, and likewise
  `VSpan` (`mapping(:from, :to; text=:name)`), `HLines` and `HSpan`.
  - The label of a vertical reference stands just above the plot area at its
    line (a span's start), left-aligned.
  - Labels close together go into rows, so they never overprint: the browser
    measures the drawn labels and gives each the first row where it clears the
    label before it, again after a resize, a data change or a zoom.
  - A label whose line is out of view (past the x limits, or zoomed away) is
    hidden.
  - A horizontal reference is labelled at the plot's right end, just above its
    line.
  - The labels take the line's colour (`color=:ink` follows the page's light or
    dark ink) and let the pointer through to the marks beneath.
  - Before, the `text` channel of a rule or rect drew nothing, and a
    hand-placed `Makie.Text` layer at a data height overprinted its neighbours.
  - `sdraw` leaves the labels out with a warning, since Makie's `vlines` and
    `vspan` take no text. `vsave` draws them in their first rows.
- `vconcat`: a value parameter of a panel (one without `select`) moves to the
  stack's top, where Vega-Lite defines it; before, a labelled reference in a
  panel failed with "Unrecognized signal name".

## 0.2.50

- **A plot follows every `bound(p; columns)` table it draws.** A figure may now
  draw several tables a `semantic_app` page computes in the browser, such as a
  property's curves and its outputs of another length, here a one-element
  vector `mark` drawn as a rule:
  `data(bound(p; columns = (:water, :share))) * mapping(:water, :share) * visual(Lines) +
  data(bound(p; columns = (:mark,))) * mapping(:mark) * visual(VLines)`. Each
  place a bound table's rows are drawn is a dataset of its own (`source_0` for
  the plot's top-level rows, then `aov_bound`, `aov_bound_2`, …), and the page
  replaces each with the browser's columns. The plot area carries the first
  binding, as before, and an empty `<span hidden data-aov-bound-for=…>` inside
  it carries each further one. Before, a second bound table was an
  `ArgumentError` ("a plot follows one table the browser computes"). A figure
  with one bound table, and a plot of ordinary tables, emits the same markup as
  before. A figure whose rows AoV computes from a bound table in Julia is
  refused as before.

## 0.2.49

- **`vconcat(a, b, …)` stacks figures on one shared x as one plot**, such as a
  water level chart over the hourly precipitation. Each panel is an ordinary
  figure with its own `config(height=…)`, scales and legends.
  - The panels share the x scale and are laid out by their plot areas, so the
    plot areas line up to the pixel whatever the y axes' label widths. The x
    axis is labelled once, under the bottom panel. `spacing=` sets the gap
    (default 8 px).
  - In the browser the stack spans its container like any AoV plot.
  - One readout runs across the panels. Its rule goes through all of them, and
    one box lists every panel's series at the x under the pointer, from
    whichever panel the pointer is over. A link-group announcement (a table row)
    shows it too.
  - A zoom on a quantitative x zooms every panel.
  - It works in `vdraw`, `to_node`, `with_plot_caption`, `vsave`, `plot_size`
    and `to_vegalite`.
  - Refused with an `ArgumentError`: one panel, a faceted panel (or a frame
    animation, or a cell column), panels with different link groups, the
    channel picker, and `sdraw`. For Makie output, use `sdraw!` and
    `Makie.linkxaxes!`.
  - A ribbon panel draws the drawing it starts in, without the Ribbons |
    Intervals switch.
  - Before, the two figures could not line up: in the comparison preview their
    plot areas were 1,427 and 1,384 px wide, so 18:00 sat 40 px apart.
- The runtime's tick cap (`_capTicks`) also applies to a stack's panels.

## 0.2.48

- `caption_share_button`, and so the Share button of
  `with_plot_caption(...; share_url=...)`, copies its link. Since the button
  was added (0.2.0) its inline click handler wrote `new URL(...)`,
  and in an inline handler a bare `URL` is the page's `document.URL`, a string,
  so every click threw `URL is not a constructor` and copied nothing. It now writes
  `new window.URL(...)` and copies the URL resolved against the page's current
  address: an empty URL copies that address with its query, so a page whose
  inputs keep their state in the query shares that state. `with_caption_share`
  and `summary_share_button` were not affected.

## 0.2.47

- A captioned figure's default alt text leaves out a blank caption tier with
  its `" — "`: a caption of a summary alone, `CaptionSpec(; title="", short=text)`,
  gives the alt text `text`, and a title with a blank (whitespace-only) summary
  gives the title. Before, they gave `" — text"` and `"title —   "`, so a
  report of a summary-only figure was written with alt text that starts with a
  dash. Only a caption with neither a title nor a summary needs `alt`; a report
  of that figure is an `ArgumentError` naming `alt`, as before.

## 0.2.46

- **A `cell_charts` column shows its shared x axis in the header.** When the
  cells share a continuous x (a value or a time, as in a column of intervals
  per row), the browser draws that axis once, at the bottom of the column's
  header cell. It uses the cells' own scale (the shared domain after nice and
  zero) and starts where their plot area starts, so a value's tick sits where
  the cells draw it. It has about one label per 60 px, flush at both ends, in
  the plot's look and host theme. The figure's own axis `values` or `format`
  are kept.
  - It is drawn on a canvas, so the header's text, which the table's sorting and
    CSV export read, is unchanged; the header keeps room for it in its bottom
    padding, below the sort caret.
  - It is realigned when the totals, the fonts or the column width change, and
    redrawn on a theme switch.
  - A categorical x, or an x the figure unlinks (`config(facet=(; linkyaxes=…))`),
    has no single axis and gets none. `cell_charts(…; axis=false)` leaves it out.
  - Before, the cells compared rows on one scale but showed no values.

## 0.2.45

- A layer drawn from HTMXObjects' `bound(p; columns)`, inside an `@htmx` struct
  whose property `p` a `semantic_app` page computes in the browser
  (`@browser`), follows the browser: `to_node`, `vdraw` and `with_plot_caption`
  mark the plot, and after each input change the page replaces the plot's rows
  with the columns the browser computed, with no request. So `export_site`
  exports a page whose AoV plots show browser-computed data, and the exported
  page keeps following its inputs offline. This works for plain marks, the
  analyses Vega-Lite computes, layers that draw the bound table beside other
  rows, panels of one table (`col=`, `row=`, `layout=`) and the channel picker
  when it leaves the rows as they are. A figure whose rows AoV computes from the
  table in Julia (an interval or ribbon summary of raw draws, a faceted or
  ridgeline `density()`, a faceted figure whose layers draw different tables,
  the picker's combined columns) raises an `ArgumentError` naming
  `update_spec`. Needs HTMXObjects 0.1.125.

## 0.2.44

- **`visual(...; label="Observed")`** gives a layer without a colour mapping a
  legend entry, as in AlgebraOfGraphics. The entry is drawn in the layer's own
  style: a stroke with the line's or rule's colour, dash and width, the point's
  own symbol and colour, a square at a band's or span's colour and opacity. The
  entries form an untitled legend after the mapped scales' legends, in layer
  order. Layers that share a label share one entry, drawn like their line (else
  their point).
  - `color=:ink` entries follow the page's light or dark ink.
  - In a faceted figure the labels share one legend, drawn like the first
    label's mark, each entry with its own dash or opacity, and it comes in layer
    order. Separate legends would repeat in every panel.
  - The readout names a labelled layer's series by its label (`Observed: 118.6`)
    where it used the y title.
  - A text layer gets no entry. A label whose entry would use a channel that a
    mapping already uses (`linestyle` or `opacity` mapped to a column) gets none,
    with a warning.
  - Before, AoV ignored `label` with a warning ("no Vega-Lite mark
    counterpart"). `sdraw` already passed it to AlgebraOfGraphics, which draws
    its own legend.

## 0.2.43

- **Interval and ribbon tooltips** (`pointinterval`, `gradient_interval`,
  `dotinterval`, `lineribbon`, `ribbon`, their `bands=` forms and a ribbon's
  interval drawing) show the estimate with its widest interval as one row:
  `Level (cm): median (95% interval)` reads `139.2 (134.8–144.4)`.
  - All three numbers are rounded at the second significant digit of the
    interval's width, as HTMXObjects' `IntervalEstimate` cells and the readout
    round them, in the plot's number locale: `locale_config(:de)` gives
    `139,2 (134,8–144,4)`.
  - A bound below zero is set off by a spaced dash: `−0.2 (−0.9 – 0.4)`.
  - With `bands=` the title names the columns: `Level (cm): q50 (q025–q975)`.
  - The row's field is `__aov_estimate`, a `calculate` on each layer that shows
    the tooltip, so it follows the rows after `update_data`.
  - Before, these tooltips listed `median`, `q025` and `q975` (or `95% lo` and
    `95% hi`) in separate rows, unrounded: `125.057600736`.
- **A temporal tooltip keeps its time of day** when the rows hold one. The
  field is written with `config.timeFormat` (Vega-Lite's default is
  `%b %d, %Y`) plus ` %H:%M`, or ` %H:%M:%S` with seconds. A date-only field
  and an authored `format` are unchanged. Before, an hourly series read
  `Mar 15, 2026` at every point.

## 0.2.42

- A data change that makes a plot's axis labels a few pixels wider or
  narrower now resizes the mounted view instead of embedding the plot again.
  `replace_data`, `remove_data`, `append_data` and `update_data` keep the
  view, its canvas, its zoom and hover state, as documented. The plot's width
  is corrected through its width signal (`width`, or a facet's
  `child_width`), so the drawing still fits its column.
- Before, a correction of more than 2 px re-embedded the plot. With the larger
  axis labels of 0.2.40, removing one group of a pinned-colour Band + Lines
  plot did that (y labels `-1 … 4` became `2.0 … 4.5`). The same happened
  already before 0.2.40 to plots whose labels changed more, for example
  removing a scenario from a faceted ribbon.
- A wrap count, and a horizontal concatenation, are still corrected by a new
  embed.

## 0.2.41

- A report built from a page's markdown draws each captioned figure itself.
  In HTMXObjects' `pdf_report(value, …)`, `dispatch(…; report=true)` and
  `to_markdown_string(x; report=true)`, `with_plot_caption` shows the caption
  and `<img src="data:image/svg+xml;base64,…" alt=…>`: the SVG that
  `vsave(spec, "x.svg")` writes (with the picker's `auto_remap` for a picker
  figure), rendered by the vl-convert tool while the report is written. Its
  alt text is the caption's title and short summary, or `alt`. The channel
  picker and the `PlotSummary` table are left out of the report. Before, a
  report showed the `PlotSummary` table unless the caller rendered each figure
  with `vsave` and passed it as `static_image`.
- Ordinary markdown reads (`?plain`, `?markdown`, `to_markdown_string(x)`) and
  the browser are unchanged, and render no image.
- `static_image=false` keeps the `PlotSummary` table in a report; a path, URL
  or `data:` URI is shown as before. `alt` no longer needs `static_image`.
  `static_image=true`, and `alt` with `static_image=false` or with a node
  that holds no AlgebraOfVega plot, are an `ArgumentError`. A report of a
  figure whose caption has no title is an `ArgumentError` naming `alt`.
- Needs HTMXObjects 0.1.121 (`report_view`, `page_report`), now the
  `[compat]` floor. `Base64` is a dependency.

## 0.2.40

- AoV's own look defaults, so a figure gets a quieter page look with no
  `config(config=…)`. Every figure looks a little different; each key below
  can be set back through `config(config=…)`.
  - **Type.** Axis labels are 11 px and axis titles 12 px in normal weight;
    legend and facet labels and titles are 12 px; a plot title is 14 px.
    Vega-Lite drew 10–11 px throughout, with bold axis titles. Neighbouring
    axis labels keep 4 px apart (`labelSeparation`).
  - **`config(font_scale=…)`** scales these sizes, so `font_scale=2` gives
    22 px axis labels, where it gave 20 px before.
  - **Tick counts.** An axis asks for 7 ticks on x and 5 on y. Vega-Lite asked
    for one per 40 px, so a plot 1,400 px wide got 35 ticks and grid lines.
    Vega rounds the count to a nice step: 0–100 gets 6 ticks. This holds for
    an authored size and, in the browser, for a plot sized to its container.
    An authored tick count is kept, and a binned axis keeps Vega-Lite's ticks
    at its bin edges.
  - **Log axes.** A log axis is labelled at 1, 2 and 5 times each power of ten
    when the plotted rows span at most two decades, and at the powers of ten
    beyond that. Vega-Lite labelled every multiple (`25 30 40 50 60 70 80 90100`)
    and drew a grid line at each.
    - The rows the figure carries, including a band's upper bound and both
      drawings of a ribbon, decide between the two; the axis carries the whole
      sequence and Vega draws the values inside its domain, so zooming,
      streamed rows and a data-only `update_spec` keep the same ticks.
    - An authored axis `values` or `tickCount` is kept.
    - Rows read from an address keep Vega-Lite's ticks.
    - When the channel picker moves the axis to another field, the values are
      dropped with it.

## 0.2.39

- A figure with a line or area layer on a continuous x (a time series, a
  ribbon, a curve over a sample size), and a ribbon's point-interval drawing,
  get a readout in the browser: while the pointer is over a plot area, a rule
  marks the nearest x that has data and one box lists every series there, a
  series with an interval as its median with the widest interval,
  `142 (138–148)`, rounded at the second significant digit of the interval's
  width, and a line or a single point as its value. In a faceted figure it
  follows the panel under the pointer, and the box stands in for the mark
  tooltip while it shows. `config(readout=false)` turns it off;
  `config(readout=true)` gives one to any figure with a continuous x (bars
  over time, a scatter).
- When a figure's `config(link=(; group, key))` key is its x field, the
  readout announces the x it shows to the link group, so the table row of
  that time lights, and another member's announcement of one x (a hovered
  table row) shows the readout there instead of dimming every line and band.
- A link group keyed by a `Date` or `DateTime` column now links. Vega holds
  such a field as epoch milliseconds, so a plot announced `"1773568800000"`
  where a table keys its rows by `string(t)`, `"2026-03-15T17:00:00"`: no
  row lit from a mark, and a hovered row dimmed every mark of the plot. The
  plot now announces and compares the key as Julia writes it
  (`_aov.link.temporal`).

## 0.2.38

- A categorical colour palette takes `:ink` as an entry:
  `scales(Color=(; categories=["reference", "other"], palette=[:ink, "#e03131"]))`
  draws the `reference` category in the page's text colour, as
  `visual(; color=:ink)` draws a fixed mark, while the other entries stay
  fixed. Its marks and its legend symbol follow light/dark switches, in every
  layer, both drawings of a ribbon and the channel picker. `vsave` and a bare
  `to_vegalite` export draw it in `#333`, `sdraw` in the Makie theme's text
  colour. Before, the entry reached Vega-Lite as the colour name `"ink"`,
  which no renderer draws as the page's ink.
- `lowclip=:ink`, `highclip=:ink` and `nan_color=:ink` on a `Color` scale are
  an `ArgumentError` naming the palette and fixed-mark forms. They reached
  Vega-Lite as the colour name `"ink"` before.

## 0.2.37

- New map term `geobox(boxes; key, projection)`: each table row draws the
  longitude/latitude box its key names, as one Vega-Lite `rect` placed by
  `longitude`/`latitude`/`longitude2`/`latitude2` through the map's
  projection. It is the counterpart of `geoshape` for a grid of cells, such
  as census grid squares: `data(rows) * mapping(:cell; color=:value) *
  geobox(boxes)`. `boxes` is a table with the key column and the columns
  `west`, `south`, `east` and `north` (degrees), given inline, as
  `by_url(table, url)`, or as the URL of its JSON rows (`rows_json`), so the
  boxes are loaded once and only the value rows travel with each figure.
  Everything a geoshape layer takes works the same: `color=` and
  `strokecolor=` on one colour scale and legend, `col=`/`row=`/`layout=`
  facets, `config(frame=…)`, a fixed `visual(...)`, the shared projection
  (its `fit` included), other layers on the map, tooltips, hover links,
  `aov:click`, pan and zoom, the CSV download and `vsave`. Boxes draw the
  same picture several times faster than the same cells as GeoJSON
  polygons: on a 16,129-cell map in headless Chrome, 201 instead of 656 ms
  to draw and 96 instead of 544 ms to redraw (a resize or a zoom step). A
  box is exact through projections that keep longitude and latitude lines
  straight and at right angles, such as the default Mercator.

## 0.2.36

- A drag that starts on a data mark no longer sends `aov:click`. Dragging pans
  every AoV x/y plot, and a pan moves the mark along with the pointer, so the
  release often landed on the same mark and Vega reported a click on it. A pan
  of a scatter clicked the point it started on. On a map that a page made
  pannable, 2 of 3 pans drilled into the region they started on. Now a mouse
  press whose pointer moves more than 4 px before release is a drag, not a
  click, even if the pointer comes back to its start. A pen gets 10 px, as a
  finger does for its long press. A click where the hand jitters by a pixel or
  two still reports the mark. Touch input is unchanged: a long press is the
  click and a tap is not. A double-click still sends two `aov:click`s.

## 0.2.35

- Every map pans and zooms by default, as x/y plots do. A figure drawn
  through a projection (a `geoshape`, with any longitude/latitude layers on
  it) zooms around the pointer on the mouse wheel and pans on a left-button
  drag. On touch, two fingers pinch-zoom and pan the map, while one finger
  still scrolls the page and taps and long presses keep their meaning. Every
  layer moves under the one projection, facet panels zoom together, and
  marks are cut at the map's frame only once it is zoomed or moved. While the
  map is zoomed or moved, a "Reset zoom" button over its top-left corner
  brings back the fitted view; it is not a double-click, which on a
  click-to-drill map would also be two `aov:click`s. The zoom survives the
  runtime's re-embeds (container resize, theme, `update_spec`). `AoV.resetZoom(id)`
  resets it from app code, and `plot_texts` has a new `reset_zoom` text
  ("Zoom zurücksetzen" in `:de`). `interactive=false`, a figure with its own
  `params`, and a projection placed with `scale`/`translate`/`extent`/`size`
  keep the map still. Previously wheel and drag did nothing on a map.

## 0.2.34

- A ribbon's Intervals drawing keeps its linear or log x axis even when some
  x values are close together. Previously a spacing heuristic changed the axis
  to equally spaced categories, losing the source scale and printing long raw
  numeric labels in narrow facets. The colour-group offsets still use 70% of
  the closest gap, and observations keep their true positions. Closely spaced
  marks can overlap; the numeric axis and its zoom remain available. This also
  works when colour groups are sampled at different x values.

## 0.2.33

- Fixed colours accept Makie's `(colour, alpha)` tuples and `Colorant` values on
  `vdraw` and `vsave`, including non-RGB colour spaces. For example,
  `visual(BarPlot; color=(:red, 0.1), strokecolor=:red, strokewidth=2)` draws a
  faint red fill with an opaque red outline, as `sdraw` does. The conversion
  also reaches fixed ribbon and interval colours, `fill`/`stroke`, categorical
  colour palettes, and `lowclip`/`highclip`/`nan_color`. Alpha stays in the
  colour and combines with the mark's own opacity. CSS strings, plain colour
  symbols and theme-following `:ink` keep their existing output. Previously,
  Julia's printed colour values reached Vega as unreadable CSS and could draw
  solid black.

## 0.2.32

- AoV's automatic tooltips name each mapped column by its mapping label, the name its
  axis, legend or facet header shows: hovering a cell of
  `mapping(:east => "East (km)", :north => "North (km)", :value => "Field value") * visual(Heatmap)`
  reads "East (km) | 55 | North (km) | 5 | Field value | −0.31", not
  "east | 55 | north | 5 | value | −0.31". This holds for plain marks of every kind, marks on
  a map, `visual(ECDFPlot)`, the interval analyses (`pointinterval`, `gradient_interval`,
  `dotinterval`, also with `bands=`), both drawings of a coloured `lineribbon`/`ribbon`,
  `geoshape` maps, and the colour field the channel picker moves in. An unlabelled column,
  and one labelled `""` (a facet header hidden with `row=:time => ""`), keeps its own name.
  A column mapped on two channels (`color=:v, strokecolor=:v`) is listed once.
  Vega keys a drawn item's tooltip by these names, so page or test code that reads one
  (`item.tooltip.value`) finds a labelled column under its label
  (`item.tooltip["Field value"]`). A tooltip written with
  `config(encoding=Dict(:tooltip => …))` is unchanged. Before, every automatic tooltip
  listed raw column names, so it disagreed with the axes and legend of its own figure.

## 0.2.31

- A `lineribbon`/`ribbon` **without** a `color=` mapping over at most 12 numeric x values
  (a dose ladder) gets the "Ribbons | Intervals" switch, as a coloured one does. Its
  interval drawing has one point-interval per x, at the true x on the ribbon's own linear
  or log axis (evenly spaced slots where the x values are too unevenly spaced on it), in
  the ribbon's one colour: its `visual(; color=…)`, `:ink` included, or the default mark
  colour. It starts as ribbons under `intervals=:auto`, because one group has no bands to
  overlap; `intervals=true` starts it as intervals. When a reader moves a field onto
  Colour in the channel picker, the intervals dodge by it. Before, such a figure drew
  ribbons only (web-sim's single-scenario dose views).
- `ribbon_view(spec)` no longer returns `why_not=:no_color`: such a figure is offered,
  with `start=:ribbons` and `score=0.0`. The score is `0.0` whenever no two colour groups
  share an x in a facet panel, a colour with one value included, and the switch's
  tooltip then leaves the overlap out.

## 0.2.30

- `mapping(:x, :y, :z) * visual(Heatmap)` draws as in AlgebraOfGraphics: the third
  positional colours each cell, with a colour legend and the value in the tooltip, and on
  a numeric axis each row is a cell on the grid of the distinct x and y values, reaching
  halfway to its neighbours (the first and last half a step beyond, a lone value ±0.5),
  as Makie draws it, cut at the plot frame as Makie cuts it (which matters under axis
  `limits` inside the outer cells). Each facet panel has its own grid. The edges are computed in the
  browser, so `update_data`/`append_data`, rows read `by_url` and `config(frame=…)` keep
  working, and the rows and their CSV download stay as given. A categorical axis keeps one
  band per value, and a heatmap coloured through `config(encoding=…)` (a 2D histogram
  binned there) is unchanged. Before, the third positional was dropped without a word,
  and each cell reached from the axis origin to its value, so the figure was one block of
  Vega's default blue with no legend.

## 0.2.29

- An interactive plot (`vdraw`, `to_node`, `with_plot_caption`, a bare `to_html(spec)`)
  draws every mark whole until the reader zooms or pans, as its `vsave` file does: text
  placed outside the plot frame shows, for example labels above a schedule's lines
  (`visual(Text; offset=(0, 12))`) or a direct label past the right edge, and Vega
  reserves room for it, so an authored `padding` takes effect. Once the reader zooms or
  pans, marks are cut at the frame only along the zoomed axes: zooming x alone cuts at
  the left and right edges and keeps what lies above and below the frame. A double-click
  reset draws everything whole again. A layer that authors `visual(...; clip=true)` keeps
  its clip. Before, AoV's automatic pan/zoom made Vega-Lite cut every mark at the frame
  from the start, so such labels were missing on the page while the `vsave` file showed
  them, with no warning. `sdraw` (Makie) still cuts them: Makie clips every plot in an
  axis to the axis area.
- A plot the runtime sizes to its column (layered, faceted) widens back to the column
  when a data change leaves it needing less room than its last size correction made,
  for example once no point sits on the edge of the axis any more. Before, the
  correction only ever narrowed the plot, so a figure filled row by row could end a few
  pixels narrower than the same rows drawn at once.

## 0.2.28

- `scales(Y=(; categories))` and `scales(X=(; categories))` fix a categorical axis's
  levels and their order, as in AlgebraOfGraphics, including a level no layer draws:
  a Gantt figure keeps a blank spacer row. They become `scale.domain` and `sort` on
  the nominal and ordinal encodings of that axis. Before, the key was dropped with
  the warning "unknown `Y` scale option `categories`". `categories` on a numeric axis
  is an `ArgumentError` naming the field, as in AlgebraOfGraphics; a function-valued
  `categories` is an `ArgumentError`; a `value => label` pair puts the value on the
  axis and warns that the label is not drawn yet. Write it without a `sorter` on the
  same column: AlgebraOfGraphics' own `draw`, and so `sdraw`, refuses the two together.
- An `X` or `Y` scale (`scale`, `domain`, `nice`, `zero`, `clamp`, `constant`) reaches
  only the layers drawn with that axis. Before, a `VLines` rule, which has no `y`, was
  given a `y` holding only the scale, and Vega-Lite dropped it with a console warning
  on every render. Layers that have the axis take the same scale as before.

## 0.2.27

- Makie's axis fractions draw on `vdraw` and `vsave`, as they already did on `sdraw`:
  `visual(VLines; ymin=0.0, ymax=0.9)` is a rule from the bottom of the plot to 90 %
  of its height, `visual(HLines; xmin, xmax)` the same along the width, and
  `visual(VSpan; ymin, ymax)` / `visual(HSpan; xmin, xmax)` a band over that part of
  the plot. The fractions are of each facet panel's or concat cell's own size, also
  after the plot is resized. Each lowers to the mark's own `y`/`y2` (`x`/`x2`),
  a Vega expression on the size of the group the mark is drawn in
  (`item.mark.group.height`). Makie's whole-axis default (0 and 1) adds nothing.
  Before, any other fraction was left out with a "no Vega-Lite mark counterpart"
  warning and the line or band spanned the whole axis. A value that is not one
  finite number (a vector, `NaN`) is still left out with that warning.

## 0.2.26

- `visual(...; fillOpacity=a)` fades only the fill, as Vega-Lite's `fillOpacity`
  does, so `visual(BarPlot; fillOpacity=0, stroke="red", strokeWidth=2)` draws a red
  frame with no fill. `strokeOpacity` already passed as written. Makie's `alpha` and
  Vega-Lite's `opacity` still fade the whole mark, outline included. Before,
  `fillOpacity` reached Vega-Lite as `opacity`, so the outline faded with the fill:
  an outline-only bar drew nothing, and a map background written
  `visual(; color=:ink, fillOpacity=0.08, stroke=…)` drew its borders at 8 %, with
  no warning. Such a background now draws its borders at full strength.
- On a box plot, `fillOpacity` is a property its Vega-Lite mark does not read, so it
  is left out with the warning that names it; before, it faded the whole box plot.
  Fade the box's fill with `box=(; fillOpacity=a)`, or the whole box plot with `alpha`.

## 0.2.25

- `visual(VSpan)` and `visual(HSpan)` draw on `vdraw` and `vsave`, as Makie's `vspan`
  and `hspan` do on `sdraw`: `mapping(:from, :to) * visual(VSpan)` is a band from
  `from` to `to` on x over the whole plot height, also over a nominal y, and `HSpan`
  the same on y over the whole width. Both lower to a Vega-Lite `rect` positioned on
  that one axis (`x`/`x2` or `y`/`y2`); the tooltip names both edges, and `color`,
  `alpha`, `strokecolor` and `strokewidth` apply as on other marks. Makie's whole-axis
  default `ymin = 0`, `ymax = 1` (`xmin`/`xmax` for `HSpan`) is accepted; another
  fraction is left out with a warning. `VSpan` and `HSpan` are exported with the
  other Makie plot types. Before, both failed with
  `Unsupported plot type for Vega-Lite`.

## 0.2.24

- Error bars take Makie's line attributes. `visual(Rangebars; linewidth=w)` and
  `visual(Errorbars; linewidth=w)` draw each bar `w` wide on `vdraw` and `vsave`, as
  `sdraw` does. `whiskerwidth=w` draws Makie's whiskers: a cap `w` long at both ends
  of each bar, as thick as the bar and in its colour (Makie's default `0` draws none).
  `linestyle` dashes the bar, not the whiskers, as in Makie. Before, `linewidth`
  reached Vega-Lite as `strokeWidth`, which its error bar does not read, so a thick
  50 % bar beside a thin 95 % bar drew both at the default width, with no warning;
  `whiskerwidth` was ignored with a warning.
- A `visual(...)` attribute that the Vega-Lite mark of a box plot or error bar does
  not read is left out with the warning that names it, as one with no Vega-Lite
  counterpart is. These marks take only their colour, opacity and own properties, so
  `visual(BoxPlot; strokewidth=2)` or `strokecolor` on `Rangebars` used to be dropped
  by Vega-Lite without a word. The drawing is unchanged.

## 0.2.23

- Bars on a log-scaled value axis are drawn. A `visual(BarPlot)` whose value axis
  is log (`scales(X=(; scale=log10))` or `Y`) starts each bar at half the smallest
  positive value it draws, in each facet panel, which is Makie's own default there,
  so `vdraw` and `vsave` draw what `sdraw` draws. A zero or negative value is left
  out of the bar layer, where Makie draws it as a bar of no length. Before, Vega-Lite
  stacked the bars from zero, the 0 entered the log axis and every bar's position was
  undefined: the figure showed its axes and labels and no bars, with no error. A bar
  given its own base (`fillto`, below) or `stack` keeps it. Bars that Vega-Lite
  aggregates, `frequency()`, `expectation()` and an unfaceted `histogram()`, were
  drawn before and still start at the axis edge, so their smallest bar has no length
  when it equals the axis minimum.
- `visual(BarPlot; direction=:x)` draws horizontal bars as in AlgebraOfGraphics: the
  first positional is where each bar stands (the y axis), the second how far it
  reaches (the x axis), and a lone positional is the length. Before, `direction` was
  ignored with a warning, so `mapping(:method, :seconds) * visual(BarPlot;
  direction=:x)` drew vertical bars. The value-first spelling
  `mapping(:seconds, :method) * visual(BarPlot; direction=:x)` drew horizontal bars
  only because `direction` was ignored. AlgebraOfGraphics draws it as bars standing
  at the `seconds` values with the categories' positions 1, 2, 3 as their lengths, so
  it is now an `ArgumentError` that names the spelling that draws the bars. Bar
  figures without `direction` are unchanged.
- `visual(BarPlot; fillto=b)` starts every bar at `b` (Vega-Lite `x2`/`y2` datum),
  and `mapping(...; fillto=:col)` each bar at its row's value, as in Makie. Before,
  a fixed `fillto` was ignored with a warning and a mapped one emitted a channel
  Vega-Lite does not read.

## 0.2.22

- `visual(...; inspectable=false)`, Makie's switch that hides a plot from its
  `DataInspector`, now lets the pointer through every mark the layer draws on the
  interactive plot. Hover, tooltips, `aov:click`, `aov:hover`, touch taps and long
  presses, and link groups reach the mark beneath, as Makie's `DataInspector` shows
  the plot beneath. The layer is drawn as before. Use it for labels and other marks
  drawn over the data, such as region names over a map's cells. Before, there was no
  way to make one layer let the pointer through: a name over a map showed its own
  tooltip, or none with `tooltip = []`, and never the cell's value beneath it. Vega-Lite
  has no mark property for this, so `to_vegalite` gives each such mark the style
  `aov-passive`, and AoV's runtime, its cell charts and a bare `to_html(spec)` page
  make those marks non-interactive. `sdraw` hands `inspectable` to Makie as before.
  `vsave` files are unchanged. Before 0.2.22, `inspectable` was left out of the
  interactive plot with a warning.

## 0.2.21

- Every label of a continuous colour's gradient legend lies within the gradient,
  so the canvas no longer cuts it. Before, on a horizontal gradient (`"orient" =>
  "bottom"` or `"top"`) with no y axis beside it, a lowest tick just inside the colour
  domain lost its first characters at the left edge and the legend stated a false
  number, with no error: `−3,35` read `3,35`, `−102,5 Tsd.` read `2,5 Tsd.`. A highest
  tick did the same at the right edge of a figure fitted to its column with an
  authored `gradientLength` close to that width.
- A label that hangs past an end of the gradient now moves just far enough to lie
  within it. This also applies where nothing was cut, such as beside a y axis. A
  label's width is estimated at 0.54 em per character, which errs wide for `.`, `,`
  and spaces, so a label that fits by less than that error also moves a few pixels
  in. A moved label can bring Vega's `labelOverlap` to drop its neighbour. Every
  other label draws as before, and so does a vertical gradient.
- `to_vegalite` adds `legend.encoding.labels.dx` to each continuous colour, fill or
  stroke encoding. An authored `dx` and `legend: null` are kept.

## 0.2.20

- A data table in a captioned plot's preview, or one `AoV.showPlotData` writes,
  scrolls in a frame of its own when it is wider or longer than its place, at most
  70% of the window high, so its horizontal scrollbar stays in reach. Before, a
  wide table widened the whole page and lay over whatever sat beside the figure. A
  heading above a table stays in view, a `summary_table=` table the caller wrote
  gets the same frame, and a grid or flex column around the figure keeps its width.
- While it scrolls, the frame is a tab stop named "Scrollable table: <title>", as a
  plot's frame is. The word is the new `plot_texts` text `scrollable_table` (German
  "Scrollbare Tabelle").

## 0.2.19

- A captioned plot's ⬇ CSV and "Show data" give every dataset that draws values,
  on a figure without facets too. Before, such a figure gave only its first
  layer's rows, so observations under a model line lost the line, and a map whose
  first layer was its region names exported only those names. The rule also holds
  for a merged faceted dataset's sources:
  - A dataset counts when a mark that is not text reads a column on a channel that
    shows values, such as position, colour or size. A name label, an uncoloured
    region or outline and geometry looked up by key do not count. A figure with
    nothing that counts gives what it draws.
  - One dataset keeps the file name `<plot>.csv`. Several give one file each, named
    by source, `<plot>__s1.csv`, `<plot>__s2.csv`, … in layer order, or through
    `layer_labels`, as on a faceted figure. Browsers may ask before they save
    several files from one click.
  - So a figure without facets that has two value layers now gives two files,
    under new names, where it gave one under the plot's name, and a faceted
    figure's text layer no longer gets a file when other layers draw values.

## 0.2.18

- New `plot_summary_table(vl; ci, sigfigs, texts, labels)`: a figure's automatic
  summary as Tables.jl tables, the rows and labels its captioned plot's "Show
  summary" pane shows, for code that renders its own table. It works from the
  Vega-Lite `to_vegalite` returns, also after JSON and back, and is `nothing` for
  a figure without an interval or ribbon summary. For this, `to_vegalite` records
  what a summary needs under a new top-level key, `_aovSummary`, on those figures.
- The "Show summary" pane sorts its rows along their key columns. Before, they
  came in the hash order of Julia's summary computation, which differs between
  Julia versions.
- The "Show summary" pane finds the summary of a figure whose interval or ribbon
  layer is not the first, such as observations layered under a ribbon. Before, it
  listed the first layer's rows raw.
- The "Show data" and "Show summary" panes and the CSV download leave out the
  internal rows that keep a sparse row × column grid's empty cells in place. Before,
  they read as data, with a real row's values on a combination that has no data.

## 0.2.17

- `AoV.dispose` and `AoV.disposeWithin` free the Vega view of a plot whose
  element stays in the page. Before, such a plot kept its whole view (data,
  dataflow and scenegraph) reachable through its drawing: Vega's listeners on
  the canvas, the svg nodes' scenegraph items and the actions menu's export
  links all hold the finalized view. Now the drawing is swapped for a static
  copy that shows the same last frame (a new `<canvas>` with the same pixels, or
  a clone of the `<svg>`), and the actions menu is removed. Code that kept a
  reference to the old `<canvas>` or `<svg>` across `dispose` now holds a
  detached node; look the drawing up again after `dispose`. A plot whose
  element has left the page is unaffected.

## 0.2.16

- A plot element keeps no Vega view but its current one. Before, every plot
  element kept the view of its first embed reachable for as long as it stayed
  in the page: a live plot held two views (data, dataflow and scenegraph) after
  any re-embed (a container resize, a picker change, a theme switch,
  `update_spec`), and a plot released with `AoV.dispose` / `AoV.disposeWithin`
  whose element stayed in the page kept one. A long report that releases its
  offscreen plots and keeps their snapshots ran Chromium out of memory at
  4 GB of JS heap. Touch input is unchanged.

## 0.2.15

- `locale_config(:de)` supplies the standard d3 German (`de-DE`) number and
  time locale. It composes with plots and other `config` terms using `*`.
  `locale_config(:en)` (also the default) explicitly selects US English.
  Both use bundled upstream definitions, including the German nonbreaking
  space before `€` and `Mrz` for abbreviated March. Axis/legend settings,
  date format patterns and caption texts remain separately configurable.

## 0.2.14

- `data(by_url(rows, url))` draws `rows` read by the browser from `url`. The
  plot's Vega-Lite carries `"data": {"url": url, "format": {"type": "json"}}`
  instead of the rows, so pages that draw the same rows share one file.
  `rows_json(rows)` is the JSON the address serves. Julia keeps the rows for
  the encodings' types, AoV's checks, `sdraw` and `vsave`, which writes them
  into the file. Layers sharing one `by_url` table share it, faceted too.
- A layer whose drawn rows AoV computes in Julia refuses a `by_url` table with
  an `ArgumentError`: the interval and ribbon analyses (`bands=` included), a
  faceted or ridgeline `density()`, `cell_charts`, the channel picker, and a
  faceted figure whose layers draw different tables.
- A captioned plot's "⬇ HTML" card carries the text of every data URL its plot
  loads (a `by_url` table, a `geoshape(url)` geometry), and the saved file reads
  them from there. Before, the saved file loaded them from their addresses
  again, so it drew them only where those addresses still answered.

## 0.2.13

- A resolve of AlgebraOfVega's own project now gets an HTMXObjects that its
  extension can load. `[sources.HTMXObjects]` names `rev = "devibe"`. Without a
  rev it followed GitHub's default branch, whose 0.1.0 has no `CaptionSpec`, so
  the extension failed to load and `with_plot_caption` raised a `MethodError`.
- `[compat]` states HTMXObjects' floor, `0.1.1`. An environment with an older
  HTMXObjects is now refused when it resolves, with `Unsatisfiable requirements
  detected for package HTMXObjects`, instead of failing at run time on a commit
  that lacks `CaptionSpec`. HTMXObjects stayed stamped 0.1.0 until 2026-10-27, so
  the floor also refuses older commits the extension can load: an app that pins
  one moves that pin in the same run that takes this version.

## 0.2.12

- `config(transform=…)` on one summand of a `+` sum stays on that summand's
  layers, and each summand may carry its own: `a * config(transform=T) + b`
  runs `T` on `a`'s rows only, as `config(encoding=…)` does. Before, the later
  summand's transform replaced the earlier one's, without a word.
- A transform on the whole figure, `(a + b) * config(transform=T)`, reaches
  every layer, also one with its own table, and runs before a layer's own.
  Before, it reached only layers that share the figure's table, so on a map it
  reached none.
- A transform keeps what AoV generated: on a lone `geoshape` or `density()` it
  runs before the lookup or density. Before, it replaced them, and the map
  painted nothing.
- `config(transform=…)` takes one transform as well as a list, and `nothing`
  emits none. Any other value is an `ArgumentError`.
- A figure that wanted a summand's transform on its other layers too writes
  `(a + b) * config(transform=T)`. A figure's filter on a column that a layer's
  table lacks now removes that layer's rows, so write it on the layers that have
  the column, `a * config(transform=T) + b`.

## 0.2.11

- A plot that scrolls inside its frame is a named tab stop for the keyboard:
  while it is wider than the frame, the frame takes the focus under the name
  "Scrollable plot", followed by the caption's or spec's title, and the arrow
  keys scroll it. A plot that fits adds no tab stop. `plot_texts` has the new
  text `scrollable` (German "Scrollbare Grafik"); as with the frame player, a
  plot without `texts=` uses the English word.

## 0.2.10

- `with_plot_caption` and the captioned `to_html` show a figure's downloads in
  one "⬇ Export ▾" menu instead of a button per format, so they leave the
  caption's title its room. The menu holds the same CSV, PNG, SVG and HTML
  downloads and works with the keyboard, a mouse and touch, in light and dark,
  and in a saved "⬇ HTML" page. A scroll box or sticky pane around the figure
  does not clip it. Markdown and PDF output do not change.
- `download_menu=false` shows a button per format, as before. A figure with a
  single download keeps a plain button. Share, `extra_actions`, the ribbon
  switch and `with_caption_download` links stay in the caption row.
- `plot_texts` gains `download`, the menu button's word (`"⬇ Export"`). Pass
  `plot_texts(:de; download="⬇ Herunterladen")` for your own.
- The format buttons keep their words and stay inside `.caption-actions`, but
  are no longer its direct children and no longer carry `caption-action`. A
  stylesheet or test that reads `.caption-actions > button` or `.caption-action`
  to find them selects `.caption-actions button` instead, or passes
  `download_menu=false`.

## 0.2.9

- `scales(Color=…)` also reaches a mapped `strokecolor=`, as AlgebraOfGraphics'
  one `Color` scale does: `colormap`, `colorrange`, `categories`, `palette`,
  `scale`, `lowclip`, `highclip` and `nan_color`. So
  `mapping(:k; color=:v, strokecolor=:v) * geoshape(geo) * visual(; strokeWidth=0.7)`
  strokes each cell in its own fill colour, which removes the hairlines between
  adjacent polygons. A continuous stroke on the fill's column adds no legend: the
  two draw the fill's colour bar, with or without a `Color` scale. Before, the
  scale reached the fill only: the stroke kept Vega-Lite's default colours and a
  second legend, and a figure with only a stroke lost the scale without a word.
- The `Color` scale's kinds count a mapped stroke, as they count a colour: a
  figure with only a categorical `strokecolor=` refuses `colormap`/`colorrange`
  with an `ArgumentError`, as AlgebraOfGraphics does (use `palette`), and a
  numeric stroke beside a categorical colour takes them.

## 0.2.8

- A plot whose rows change in the browser (`append_data`, `update_data`,
  `replace_data`, `remove_data`, and `update_spec` when only the rows differ)
  is laid out again for its new rows, as a render of the same rows is: the
  room around the plot grows to fit the axis labels, so the axis titles and
  labels stay inside the figure. Before, the figure kept the layout of the
  rows it was drawn with: a plot drawn from a typed-empty table, the §11b
  streaming pattern, lost both axis titles once its first rows arrived and
  cut off the left of its y labels, and rows with wider labels than the first
  ones were cut off the same way. A plot sized to its container that the new
  labels widen past its column is narrowed to fit, as at its first render.

## 0.2.7

- `visual(...; stroke = :ink)` (or Makie's `strokecolor = :ink`) and
  `visual(...; fill = :ink)` paint that side of the mark in the theme-following
  ink, as `color = :ink` paints the mark: the page's text colour in the
  browser, and `#333` in `vsave` files and bare `to_vegalite` exports. The
  other side keeps its own colour, so `visual(; fill = nothing, stroke = :ink)`
  draws a map outline in the ink with no fill. `sdraw` takes
  `strokecolor = :ink` as the Makie theme's text colour. Before, only
  `color = :ink` was understood: `stroke = :ink` and `fill = :ink` reached
  Vega-Lite as the colour name `"ink"`, which is no CSS colour, so that side
  was not painted in any colour the figure asked for, with no warning.

## 0.2.6

- `config(facet = (; linkxaxes = :none, linkyaxes = :none))` unlinks the axes
  of facet panels and does nothing on a figure without a facet, as in
  AlgebraOfGraphics, so one config can serve faceted and unfaceted figures.
  Before, an unfaceted figure with several layers (a `lineribbon` and its
  bands, `Scatter` + `Lines`) got `resolve.scale.y = "independent"` beside
  its layers, and Vega-Lite gave every layer its own y scale and axis: a band
  filled the plot, the y axis stopped short of the data, and extra y axes
  stacked at the right edge. The deprecated `config(independent_scales = …)`
  follows the same rule. A remap that adds or removes a facet in the browser
  (the channel picker, `AoV.remapEncoding`) now adds or removes the unlinked
  axes with it; removing a facet used to leave the same per-layer axes.

## 0.2.5

- A configured spec takes further algebra terms. A `visual(...)`, `data(...)`
  or `mapping(...)` term multiplied onto a spec that already carries
  `config(...)` reaches its layers as AlgebraOfGraphics distributes `*` over
  `+`, and each summand keeps its own `config(encoding = …)` override:
  `(a * config(encoding = E) + b) * visual(; clip = true)` draws exactly like
  `a * visual(; clip = true) * config(encoding = E) + b * visual(; clip = true)`.
  The term may stand on either side, and may itself carry a config
  (`layer * (visual(...) * config(...))`); configs still merge left to right,
  the later one winning a conflicting key. So library code can add a mark
  property to an app's layers that show their own tooltip, and a config
  written before the algebra terms applies like one written last. Before,
  such a product threw
  `MethodError: no method matching *(::AlgebraOfVega.VegaSpec, ::AlgebraOfGraphics.Layer)`.

## 0.2.4

- Plots answer touch input. On the default canvas renderer a finger tap
  used to report no mark at all: no `aov:click` (so no map drill-down on a
  phone), no `aov:hover`, and a tooltip only while a finger dragged over the
  mark, under the finger. Now a **tap** on a data mark opens its tooltip
  above the finger and hovers its row (`aov:hover`, `config(link=…)`
  groups); both stay after the finger lifts, follow the tapped spot when the
  page scrolls, and end (`aov:hoverend`) on a tap on empty plot space, a
  press outside the plot, a finger drag on the plot, or when the spot leaves
  the window. A **long press** (about half a second, the finger held still)
  is the mark's click: one `aov:click`, whose `detail.event` is the
  `touchstart`, with the context menu over the mark suppressed. A tap never
  sends `aov:click`, so the tooltip can be read before an app acts on the
  mark. Scrolling and pinch zoom that start on a plot keep working. Mouse
  input is unchanged.

## 0.2.3

- A spec's HTML fragment (`to_html(spec)`, which is also the spec's
  `text/html` `show` and so what HTMXObjects' `SemanticPlot` writes) draws
  when it is inserted into a page that has already loaded, such as an htmx
  swap into a page without `vega_head()`. The browser runs a swapped inline
  script before the Vega `<script src>` tags above it have downloaded, so the
  first such figure used to stay empty with only a
  `ReferenceError: vegaEmbed is not defined` in the console. The embed now
  waits for its own Vega scripts. If one of them fails to load, the plot's
  container and the console say which, and name `vega_head()`.

## 0.2.2

- A `geoshape` layer that leaves `projection=` out draws through the map's
  projection: the one another geoshape layer of the same map sets, else
  `:mercator` as before. The default is now `automatic` instead of
  `:mercator`. A choropleth fitted with
  `projection=(; type="mercator", fit=region)` plus an outline geoshape with no
  `projection=` now draws, where it was refused with
  `got mercator, mercator.`; setting the projection once is enough, and
  repeating it on every geoshape still works and emits the same spec.
- Two geoshape layers that set different projections are still refused, and
  the `ArgumentError` now names the properties they differ in, lists each
  layer's projection (a GeoJSON `fit` by its GeoJSON type) and says how to
  fix it.
- A table column can show a small chart in each row, on a scale the whole
  column shares: `cell_charts(spec)`. `spec` is a figure faceted by the table's
  row key, for example
  `data(rows) * mapping(:klasse, :n; layout=:vb_nr) * visual(BarPlot)`. With
  HTMXObjects loaded, `cells = cell_charts(spec; texts=table_texts(:de))` gives
  `cells[key]`, the `<td>` of that row: its total, then a 120×24 px chart with
  no axes or legend and a tooltip on each mark (`config(width=…, height=…)`
  sets the size). The cell sorts and exports to CSV by its total, and the
  Markdown view (and so a `pdf_report`) shows it as text, such as
  `4 (200–499: 3; 1000–2499: 1)`. The browser parses the column's chart once
  and gives each cell a light view of its own rows, drawing the cells near the
  viewport first.
  `config(facet=(; linkyaxes=:none))` lets each cell fit its own y axis, and
  `total=`, `label=` and `text=` replace the total, its shown text and the
  Markdown text.

## 0.2.1

- Two configs compose into one. For two `config(...)` terms `a` and `b`,
  `a * b` is the config that `spec * a * b` applies (object-valued properties
  deep-merged, the right one winning a conflicting key), so
  `spec * (a * b) == spec * a * b`. An app extends a shared config with its
  own settings once, `const GERMAN = SHARED * config(config = …)`, and uses
  `spec * GERMAN` wherever it used `spec * SHARED`. Before, `Config * Config`
  threw a `MethodError`.
