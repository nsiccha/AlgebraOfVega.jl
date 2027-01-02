# The pristine d3 definitions and their licenses live in vendor/locales/.
const _VEGA_LOCALE_NAMES = Dict(:de => "de-DE", :en => "en-US")
const _VEGA_LOCALES = Dict(lang => Dict(kind => let
    path = joinpath(@__DIR__, "..", "vendor", "locales", package, "$name.json")
    Base.include_dependency(path)
    JSON.parse(read(path, String); dicttype=Dict{String,Any})
end for (kind, package) in ("number" => "d3-format", "time" => "d3-time-format"))
    for (lang, name) in _VEGA_LOCALE_NAMES)

# The words an interval's numbers are written in from `from` (10,000) up, by the
# size of the largest: `22.4k (21.5–23.3k)`, German `2,24 Mio. (1,96–2,55 Mio.)`
# after a no-break space (user decision `028wwxo` on HTMXObjects' todo
# `0d6os6z`, principle `german-compact-numbers`). They are HTMXObjects'
# `table_texts(lang).compact_thousand` … `compact_from` (0.1.243), which AoV's core
# cannot read without loading HTMXObjects; test/compact_numbers.jl pins them to
# those texts. `locale_config` carries them as `config.locale.compact`, where the
# tooltip row (`_apply_estimate_units!`) and the readout (`_compactWords` in
# vendor/aov-runtime.js) read them. LOCKSTEP: `_COMPACT_EN` in the runtime.
const _COMPACT_WORDS = Dict(
    :en => Dict{String,Any}("thousand" => "{number}k", "million" => "{number}M",
        "billion" => "{number}B", "trillion" => "{number}T", "from" => 10_000),
    :de => Dict{String,Any}("thousand" => "{number} Tsd.", "million" => "{number} Mio.",
        "billion" => "{number} Mrd.", "trillion" => "{number} Bio.", "from" => 10_000))
const _COMPACT_UNITS = ((3, "thousand"), (6, "million"), (9, "billion"), (12, "trillion"))

# The compact words a lowered spec's numbers are written in: its locale's
# `compact`; English without a locale (Vega's own is en-US); none, so every
# number is written in full, for a number locale that brings no words (a d3
# definition composed by hand), whose language AoV cannot tell.
# LOCKSTEP: `_compactWords` in vendor/aov-runtime.js.
function _spec_compact_words(spec::AbstractDict)
    cfg = get(spec, "config", nothing)
    loc = cfg isa AbstractDict ? get(cfg, "locale", nothing) : nothing
    loc isa AbstractDict || return _COMPACT_WORDS[:en]
    words = get(loc, "compact", nothing)
    words isa AbstractDict && return words
    haskey(loc, "number") ? nothing : _COMPACT_WORDS[:en]
end

# The words AoV itself writes into a figure. `median`, `mean` and `interval` say
# what an estimate's tooltip row holds, `median (95% interval)`, German
# `Median (95%-Intervall)`, after the value's label; their names and placeholders
# are `PlotTexts`', whose texts word a summary's caption and are the page's, not the
# figure's. `to` stands between an interval's bounds where one is negative, `−3 (−10
# to 2)`, as in HTMXObjects' `table_texts(lang).interval_signed` (decision
# `0gdrk47`; test/compact_numbers.jl pins it). The others name a predictive
# histogram's tooltip rows, legend entries and axes. `locale_config` carries them as `config.locale.words`.
const _LOCALE_WORDS = Dict(
    :en => Dict{String,Any}("median" => "median", "mean" => "mean", "interval" => "{point} ({width} interval)", "to" => "to",
        "bin" => "Bin", "observed" => "Observed", "predictive_median" => "Predictive median", "band" => "{width} interval",
        "value" => "Value", "count" => "Count"),
    :de => Dict{String,Any}("median" => "Median", "mean" => "Mittelwert", "interval" => "{point} ({width}-Intervall)", "to" => "bis",
        "bin" => "Klasse", "observed" => "Beobachtet", "predictive_median" => "Prädiktiver Median", "band" => "{width}-Intervall",
        "value" => "Wert", "count" => "Anzahl"))
const _LOCALE_WORD_PLACEHOLDERS = Dict("interval" => (:point, :width), "band" => (:width,))

# The words a lowered spec's locale names, English for each it does not name.
function _spec_locale_words(spec::AbstractDict)
    cfg = get(spec, "config", nothing)
    loc = cfg isa AbstractDict ? get(cfg, "locale", nothing) : nothing
    own = loc isa AbstractDict ? get(loc, "words", nothing) : nothing
    own isa AbstractDict || return _LOCALE_WORDS[:en]
    for (name, text) in own
        haskey(_LOCALE_WORDS[:en], name) || throw(ArgumentError(string("config.locale.words has no word ", repr(name),
            "; words are ", join(sort!(collect(keys(_LOCALE_WORDS[:en]))), ", "))))
        text isa AbstractString || throw(ArgumentError(string("config.locale.words.", name, " must be a text; got ", repr(text))))
        _check_placeholders("config.locale.words." * name, text, get(_LOCALE_WORD_PLACEHOLDERS, name, ()))
    end
    merge(_LOCALE_WORDS[:en], own)
end

# One of those words, `width` a `band`'s (`87.5%`), its decimal mark the locale's.
_locale_word(words, name, width="", decimal=".") = replace(words[name], "{width}" => replace(width, "." => decimal))
function _spec_decimal(spec::AbstractDict)
    at(d, k) = d isa AbstractDict ? get(d, k, nothing) : nothing
    mark = at(at(at(at(spec, "config"), "locale"), "number"), "decimal")
    mark isa AbstractString ? mark : "."
end

# A default text of AoV's own, a predictive histogram's axis titles, tooltip rows and
# legend labels, by its word's name (and a `band`'s width). Until the figure's locale
# is known it reads as its English text. A title or label the author sets replaces it
# like any other string, so `_word_texts!` words only what is still AoV's.
struct _LocaleText <: AbstractString
    name::String
    width::String
    english::String
    _LocaleText(name, width="") = new(name, width, _locale_word(_LOCALE_WORDS[:en], name, width))
end
Base.ncodeunits(t::_LocaleText) = ncodeunits(t.english)
Base.codeunit(t::_LocaleText) = codeunit(t.english)
Base.codeunit(t::_LocaleText, i::Integer) = codeunit(t.english, i)
Base.isvalid(t::_LocaleText, i::Integer) = isvalid(t.english, i)
Base.iterate(t::_LocaleText, i::Integer=1) = iterate(t.english, i)
Base.String(t::_LocaleText) = t.english

# Write those texts, and a predictive histogram's bin ranges (`_bin_range`), in the
# figure's locale. First of a figure's last passes, so the legends, the summary's
# headings and the shared axis titles are made from the final words.
_word_texts!(spec) = spec
function _word_texts!(spec::Dict)
    words, decimal = _spec_locale_words(spec), _spec_decimal(spec)
    word!(_) = nothing
    word!(d::Dict) = for (k, v) in d
        v isa _LocaleText && (d[k] = _locale_word(words, v.name, v.width, decimal))
    end
    word!(v::AbstractVector) = foreach(word!, v)
    _each_encoded(spec) do node, _
        word!(node)
        enc = node["encoding"]
        enc isa Dict && foreach(word!, values(enc))
        last_edge = pop!(node, _AOV_BINS, nothing)
        isnothing(last_edge) || for t in node["transform"]
            get(t, "as", nothing) == "bin" && (t["calculate"] = _bin_range(last_edge, decimal))
        end
    end
    spec
end

# The expression of a bin's range, `[0.5, 1)`, its last bin closed, `[2.5, 3]`. A
# locale whose decimal mark is a comma separates the edges by a semicolon, `[0,5; 1)`.
# The bins' unit is tagged with the last edge until that locale is known.
const _AOV_BINS = "_aovBins"
function _bin_range(last_edge, decimal=".")
    edge(f) = decimal == "." ? "datum.$f" : "replace('' + datum.$f, '.', $(_vl_json(decimal)))"
    sep = decimal == "." ? ", " : "; "
    "'[' + $(edge("left")) + '$sep' + $(edge("right")) + (datum.right === $last_edge ? ']' : ')')"
end

# A unit's text, `{number}` and what goes before and after it.
function _compact_template(words::AbstractDict, key::String)
    t = get(words, key, nothing)
    parts = t isa AbstractString ? split(t, "{number}") : String[]
    length(parts) == 2 || throw(ArgumentError(string("config.locale.compact.", key,
        " must be a text with one {number} in it, such as \"{number}k\"; got ", repr(t))))
    String(parts[1]), String(parts[2])
end

"""
    locale_config(lang::Symbol=:en) -> Config

Number and time locale for Vega plots: `:de` selects d3's German (`de-DE`)
definitions, `:en` selects US English (`en-US`, Vega's default). Unknown names
throw `ArgumentError`. The definitions are bundled; no download is needed.

Multiply it with a plot or another [`config`](@ref), for example
`spec * locale_config(:de) * config(config=(; legend=(; orient="top")))`.
It sets `config.locale.number` and `config.locale.time`, leaving axis, legend,
and format choices to the plot. `:en` explicitly restores English when composed
after `:de`. Each call owns its data, so editing one config affects no other.

The locale supplies decimal/group separators, currency, day/month names and
the `%x`/`%X`/`%c` time formats. It also names the units an estimate with its
interval is written in, in the interval tooltip row and the readout, from
10,000 up (`config.locale.compact`): `2,24 Mio. (1,96–2,55 Mio.)` and
`22,4 Tsd. (21,5–23,3 Tsd.)` with `:de`, `2.24M (1.96–2.55M)` and
`22.4k (21.5–23.3k)` with `:en` and without a locale, as HTMXObjects'
`format_interval` writes them. The same row's title is worded by
`config.locale.words`, whose `median`, `mean` and `interval` a plot may replace:
`Level (cm): Mittelwert (95%-Intervall)` with `:de`,
`Level (cm): mean (95% interval)` otherwise. Its `to` stands between the bounds of an
interval that reaches below 0: `−3 (−10 to 2)`, `−3 (−10 bis 2)` with `:de`. `bin`, `observed`,
`predictive_median` and `band` name the tooltip rows and legend entries of
[`ppc_histogram`](@ref), and `value` and `count` its axes: "Klasse",
"Beobachtet", "Prädiktiver Median", "95%-Intervall", "Wert" and "Anzahl" with
`:de`. For a particular date or tick layout, compose
`config(config=(; timeFormat="%d.%m.%Y", axisTemporal=(; format="%d.%m.%Y")))`.
Caption and control labels use [`plot_texts`](@ref) separately. This is a Vega
setting (`vdraw`, `to_vegalite`, `vsave`); Makie's `sdraw` ignores it.
"""
function locale_config(lang::Symbol=:en)
    locale = get(_VEGA_LOCALES, lang) do
        throw(ArgumentError("locale_config: unknown locale :$lang; use :de or :en"))
    end
    config(config=(; locale=merge(locale,
        Dict{String,Any}("compact" => _COMPACT_WORDS[lang], "words" => _LOCALE_WORDS[lang]))))
end
