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

# What an estimate's tooltip row says its numbers are, `median (95% interval)`,
# German `Median (95%-Intervall)`, after the value's label. The names and
# placeholders are `PlotTexts`', whose texts word a summary's caption and are the
# page's, not the figure's. `locale_config` carries them as `config.locale.words`.
const _LOCALE_WORDS = Dict(
    :en => Dict{String,Any}("median" => "median", "mean" => "mean", "interval" => "{point} ({width} interval)"),
    :de => Dict{String,Any}("median" => "Median", "mean" => "Mittelwert", "interval" => "{point} ({width}-Intervall)"))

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
        _check_placeholders("config.locale.words." * name, text, name == "interval" ? _PLOT_TEXT_PLACEHOLDERS.interval : ())
    end
    merge(_LOCALE_WORDS[:en], own)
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
`Level (cm): mean (95% interval)` otherwise. For a particular date or tick layout, compose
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
