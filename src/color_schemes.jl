# Named colour schemes on the Vega-Lite path: `scales(Color=(; colormap=:RdBu))` and
# a named `palette`. AlgebraOfGraphics and Makie take ColorSchemes.jl's names, where
# Vega has its own: ColorSchemes' `:RdBu` is Vega's `redblue`, and Vega knows no
# `rdbu`. Before, AoV wrote the name into `scale.scheme` as it was given, so such a
# figure drew nothing in the browser (`Unrecognized scheme name: RdBu`) and lowering
# raised no error (snag `aov-diverging-co-83edb257`, decision `1rcay14`).

# Every scheme name the vendored Vega registers (6.4.0, `vega.scheme(name)`, which
# lowercases the name it looks up). `test/color_diverging.js` checks each one
# resolves in the vendored Vega.
const _VEGA_SCHEMES = (
    # categorical
    "accent", "category10", "category20", "category20b", "category20c", "dark2",
    "observable10", "paired", "pastel1", "pastel2", "set1", "set2", "set3",
    "tableau10", "tableau20",
    # sequential, one hue
    "blues", "tealblues", "teals", "greens", "browns", "oranges", "reds", "purples",
    "warmgreys", "greys",
    # sequential, several hues
    "viridis", "magma", "inferno", "plasma", "cividis", "turbo", "bluegreen",
    "bluepurple", "goldgreen", "goldorange", "goldred", "greenblue", "orangered",
    "purplebluegreen", "purpleblue", "purplered", "redpurple", "yellowgreenblue",
    "yellowgreen", "yelloworangebrown", "yelloworangered",
    # for dark backgrounds, for light backgrounds
    "darkblue", "darkgold", "darkgreen", "darkmulti", "darkred",
    "lightgreyred", "lightgreyteal", "lightmulti", "lightorange", "lighttealblue",
    # diverging
    "blueorange", "brownbluegreen", "purplegreen", "pinkyellowgreen", "purpleorange",
    "redblue", "redgrey", "redyellowblue", "redyellowgreen", "spectral",
    # cyclical
    "rainbow", "sinebow")

# The ColorBrewer schemes whose ColorSchemes.jl name (AlgebraOfGraphics' and Makie's
# spelling), keyed lowercase, differs from Vega's name for the same palette. Both run
# from the first ColorBrewer colour at the low end (`:RdBu` and `redblue` are red
# there). ColorSchemes spells one `:BrBg`; ColorBrewer's own `BrBG` is the same key.
# The rest (`:Blues`, `:Spectral`, `:Set1`, `:Paired`, …) have Vega's name already.
const _COLORBREWER_VEGA = Dict{String,String}(
    "brbg" => "brownbluegreen", "prgn" => "purplegreen", "piyg" => "pinkyellowgreen",
    "puor" => "purpleorange", "rdbu" => "redblue", "rdgy" => "redgrey",
    "rdylbu" => "redyellowblue", "rdylgn" => "redyellowgreen",
    "bugn" => "bluegreen", "bupu" => "bluepurple", "gnbu" => "greenblue",
    "orrd" => "orangered", "pubu" => "purpleblue", "pubugn" => "purplebluegreen",
    "purd" => "purplered", "rdpu" => "redpurple", "ylgn" => "yellowgreen",
    "ylgnbu" => "yellowgreenblue", "ylorbr" => "yelloworangebrown", "ylorrd" => "yelloworangered")

"""The Vega scheme name for a named `colormap` or `palette` (`key` names the attribute
in the error): a ColorBrewer name as AlgebraOfGraphics spells it (`:RdBu`) becomes
Vega's name for it (`redblue`), and a Vega scheme name passes through, lowercased.
Any other name is an `ArgumentError`, since Vega would draw nothing for it."""
function _vega_scheme_name(key::Symbol, name::Union{Symbol,AbstractString})
    k = lowercase(string(name))
    haskey(_COLORBREWER_VEGA, k) && return _COLORBREWER_VEGA[k]
    k in _VEGA_SCHEMES && return k
    throw(ArgumentError("AlgebraOfVega: `$key=$(repr(name))` names no colour scheme the " *
        "browser can draw. Vega knows the ColorBrewer schemes by the names AlgebraOfGraphics " *
        "uses (`:RdBu`, `:BrBG`, `:PuOr`, `:Spectral`, `:YlGnBu`, …) and its own schemes: " *
        join(("`$n`" for n in _VEGA_SCHEMES), ", ") * ". For any other colours, give `$key` " *
        "a colour vector, for example `$key=[\"#2166ac\", \"#f7f7f7\", \"#b2182b\"]`."))
end
