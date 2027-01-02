# number_text.jl: an estimate with its interval as the browser writes it, in a
# figure's number locale, for a consumer that renders its own table
# (`plot_summary_table`).
#
# The page writes numbers with d3-format in the locale the spec carries
# (`config.locale`, `locale_config`). AoV's core has no JavaScript and does not
# load HTMXObjects, whose `format_interval` states the same rule, so this file is
# the part of d3-format the runtime uses (`f` and `r`, with `,` and `~`) and the
# runtime's `_readoutText` on top of it.
# LOCKSTEP with vendor/aov-runtime.js: test/plot_summary_table.jl compares the
# two in Chrome, on figures and on numbers of every size.

# d3's number locale, the parts that write a plain number.
struct _NumberLocale
    decimal::String
    thousands::String
    grouping::Vector{Int}
    minus::String
    numerals::Union{Nothing,Vector{String}}
end

# The number locale of a lowered spec, as Vega reads it; en-US without one.
function _spec_number_locale(spec::AbstractDict)
    locale = _spec_get(_spec_get(spec, "config"), "locale")
    number = something(_spec_get(locale, "number"), _VEGA_LOCALES[:en]["number"])
    grouping, thousands = _spec_get(number, "grouping"), _spec_get(number, "thousands")
    numerals = _spec_get(number, "numerals")
    # d3 groups nothing for a locale without both.
    groups = isnothing(grouping) || isnothing(thousands) ? Int[] : Int[Int(g) for g in grouping]
    _NumberLocale(string(something(_spec_get(number, "decimal"), ".")), string(something(thousands, "")), groups,
        string(something(_spec_get(number, "minus"), "−")), isnothing(numerals) ? nothing : String[string(n) for n in numerals])
end

# One key of a spec object, which can hold a `config` author's NamedTuple.
_spec_get(d::AbstractDict, key) = get(d, key, nothing)
_spec_get(d::NamedTuple, key) = get(d, Symbol(key), nothing)
_spec_get(_, key) = nothing

# --- JavaScript's numbers ----------------------------------------------------

# A row's number as the browser holds it: JSON writes a `Float32` with its own
# shortest digits, which JavaScript reads as a double.
_js_float(x::Real) = Float64(x)
_js_float(x::Union{Float16,Float32}) = isfinite(x) ? parse(Float64, string(x)) : Float64(x)

_exact_pow10(k) = k >= 0 ? big(10)^k // big(1) : big(1) // big(10)^(-k)
# The decimal exponent of a finite, nonzero double, from its exact value.
function _decimal_exponent(f::Float64)
    exact = abs(Rational{BigInt}(f))
    e = floor(Int, log10(abs(f)))
    while exact >= _exact_pow10(e + 1)
        e += 1
    end
    while exact < _exact_pow10(e)
        e -= 1
    end
    e
end
# The integer `n` for which `n * 10^e` is nearest the double's exact value, a
# tie going to the larger magnitude: the rounding of `toFixed`, `toPrecision`
# and `toExponential`.
_decimal_digits(f::Float64, e::Int) = floor(BigInt, abs(Rational{BigInt}(f)) / _exact_pow10(e) + big(1) // big(2))

# `toExponential(p - 1)`: the `p` digits and the exponent.
function _js_exponential(f::Float64, p::Int)
    iszero(f) && return "0"^p, 0
    e = _decimal_exponent(f)
    digits = string(_decimal_digits(f, e - p + 1))
    length(digits) > p ? (digits[1:p], e + 1) : (digits, e)
end

# `parseFloat(x.toPrecision(p))`: the `p`-digit decimal nearest the double.
# `round(x; sigdigits=p)` does neither: it rounds a tie to even and works on an
# inexact scaled value.
function _js_round(x::Real, p::Integer)
    f = _js_float(x)
    (iszero(f) || !isfinite(f)) && return f
    digits, e = _js_exponential(f, Int(p))
    # Rounding the largest doubles up leaves the range; `parseFloat` says Infinity.
    copysign(something(tryparse(Float64, string(digits, "e", e - p + 1)), Inf), f)
end

# --- d3-format ---------------------------------------------------------------

# The digits of |x|: type `f` with `digits` decimals, type `r` at `p` significant digits.
function _fixed_digits(f::Float64, digits::Int)
    abs(f) >= 1e21 && return _js_number_string(abs(f))
    n = lpad(string(_decimal_digits(f, -digits)), digits + 1, '0')
    digits == 0 ? n : n[1:end-digits] * "." * n[end-digits+1:end]
end
function _rounded_digits(f::Float64, p::Int)
    c, e = _js_exponential(f, p)
    e < 0 ? "0." * "0"^(-e - 1) * c : length(c) > e + 1 ? c[1:e+1] * "." * c[e+2:end] : c * "0"^(e + 1 - length(c))
end
_trim_zeros(s) = occursin('.', s) && !occursin('e', s) ? rstrip(rstrip(s, '0'), '.') : s

function _localise(loc::_NumberLocale, digits::AbstractString, negative::Bool, group::Bool)
    i = findfirst(c -> !('0' <= c <= '9'), digits)
    whole, rest = isnothing(i) ? (digits, "") : (digits[1:i-1], digits[i:end])
    startswith(rest, '.') && (rest = loc.decimal * rest[2:end])
    group && !isempty(loc.grouping) && (whole = _group_digits(whole, loc))
    # A number that rounds to zero has no sign.
    sign = negative && any(c -> '1' <= c <= '9', digits) ? loc.minus : ""
    text = sign * whole * rest
    isnothing(loc.numerals) ? text : replace(text, r"[0-9]" => d -> loc.numerals[parse(Int, d)+1])
end
function _group_digits(whole, loc)
    parts, i, k = String[], length(whole), 1
    while i > 0 && loc.grouping[k] > 0
        g = loc.grouping[k]
        pushfirst!(parts, whole[max(1, i - g + 1):i])
        i -= g
        k = mod1(k + 1, length(loc.grouping))
    end
    join(parts, loc.thousands)
end

# `format(',.<digits>f')` and `format(',.<p>r')`, with `~` for `trim`.
function _d3_fixed(loc, x, digits; trim=false, group=true)
    s = _fixed_digits(Float64(x), digits)
    _localise(loc, trim ? _trim_zeros(s) : s, signbit(x), group)
end
function _d3_rounded(loc, x, p; trim=false, group=true)
    s = _rounded_digits(Float64(x), clamp(Int(p), 1, 21))
    _localise(loc, trim ? _trim_zeros(s) : s, signbit(x), group)
end

const _SUPERSCRIPTS = ('⁰', '¹', '²', '³', '⁴', '⁵', '⁶', '⁷', '⁸', '⁹')
# `_powerText`: `3,81·10⁻⁵`, or `nothing` for one that rounds up to 10⁻⁴.
function _power_text(loc, x::Float64, p)
    c, e = _js_exponential(x, p)
    e == -4 && return nothing
    mantissa = _localise(loc, _trim_zeros(p > 1 ? c[1:1] * "." * c[2:end] : c), signbit(x), false)
    string(mantissa, "·10", e < 0 ? "⁻" : "", join(_SUPERSCRIPTS[d-'0'+1] for d in string(abs(e))))
end

# --- an estimate with its interval -------------------------------------------

_js_round_up(x::Float64) = round(x, RoundNearestTiesUp)     # `Math.round` of x ≥ 0
_decade(a::Float64) = floor(Int, log(a) / log(10.0) + 1e-12)
_at_place(a::Float64, e::Int) = e > 0 ? _js_round_up(a / 10.0^e) : _js_round_up(a * 10.0^(-e))

# `_compactUnit`: the unit the numbers `vals`, rounded at 10^e, are written in,
# as (power, before, after), or `nothing` in full.
_compact_unit(vals, e, ::Nothing) = nothing
function _compact_unit(vals, e::Int, words::AbstractDict)
    a = maximum(abs, vals)
    s = e > 0 ? _at_place(a, e) * 10.0^e : _at_place(a, e) / 10.0^(-e)
    from = get(words, "from", nothing)
    (from isa Real && isfinite(s) && from <= s < 1e15) || return nothing
    k = _decade(s)
    i = findlast(((power, _),) -> k >= power, _COMPACT_UNITS)
    isnothing(i) && return nothing
    power, key = _COMPACT_UNITS[i]
    (power, _compact_template(words, key)...)
end

# `_shortText`: three significant digits that never cut a whole unit.
function _short_text(loc, v::Float64)
    100 <= abs(v) < 1e15 && return _d3_fixed(loc, v, 0)
    w = v * 1.000000000000001
    exact = _d3_rounded(loc, w, 12; trim=true, group=false) == _d3_rounded(loc, w, 3; trim=true, group=false)
    _d3_rounded(loc, w, 3; trim=exact)
end

# `_lonePlace` and `_loneText`: an estimate whose bounds are missing.
function _lone_place(a::Float64, d::Int)
    u0 = d < 3 ? 0 : min(3 * fld(d, 3), 12)
    p0 = min(d - 1, u0)
    carry = _js_round_up(a / 10.0^p0) * 10.0^p0 >= 10.0^(d + 1)
    carry && (d + 1) % 3 == 0 && d + 1 <= 12 ? d : carry && p0 < u0 ? p0 + 1 : p0
end
function _lone_text(loc, words, v::Float64)
    iszero(v) && return _d3_rounded(loc, v, 4; trim=true)
    a = abs(v)
    e = _lone_place(a, _decade(a))
    unit = _compact_unit((v,), e, words)
    isnothing(unit) && return _short_text(loc, v)
    power, before, after = unit
    before * _d3_fixed(loc, (v < 0 ? -1 : 1) * _at_place(a, e) * 10.0^(e - power), max(0, power - e)) * after
end

_interval_separator(lo, hi, to) = lo < 0 || hi < 0 ? " $to " : "–"

# `_digitLimit`: the most significant digits of an interval's numbers, and
# `_limitPlace`, the place of the largest one's last digit then.
_digit_limit(sets, width, largest, limit) = something(limit, !sets ? 0 : width < 1e-5 * largest ? 4 : 99)
_limit_place(largest, k) = _decade(largest / (1 - 10.0^(-k) / 2)) - k + 1

# `_logDigits`: the significant digits of each number of a positive interval
# whose width's place 10^e would write one of them as 0, else 0.
function _log_digits(point, lo, hi, e)
    reads_zero(v) = e > 0 ? iszero(_at_place(v, e)) : iszero(_decimal_digits(v, e))
    lo > 0 && point > 0 && (reads_zero(lo) || reads_zero(point)) || return 0
    # A ratio past the largest double is infinite, and so are its decades.
    decades = log(hi / lo) / log(10.0)
    isfinite(decades) ? clamp(1 - _decade(decades), 1, 15) : 1
end

# `_readoutText`: the three numbers rounded at the second significant digit of
# the interval's width, from 10,000 on in the unit of the largest. Where that
# would write a positive number of a positive interval as 0, each keeps the
# significant digits the interval's ratio supports. All within `limit`, the
# figure's `max_sigdigits`, or four digits in an interval of negligible width.
function _estimate_text(loc, words, point::Float64, lo::Float64, hi::Float64; counts=false, limit=nothing, to="to")
    width, largest = hi - lo, max(abs(point), abs(lo), abs(hi))
    sets = isfinite(width) && width > 1e-12 * max(abs(lo), abs(hi))
    top = isfinite(point) ? largest : max(abs(lo), abs(hi))
    k = counts ? 99 : _digit_limit(sets, width, top, limit)
    e = sets ? max(-10, _decade(width) - 1, _limit_place(top, k)) : largest > 0 ? _decade(largest) - 2 : -2
    digits = counts ? 0 : min(14, k, sets ? _log_digits(point, lo, hi, e) : k)
    # A little more, so that a decimal half rounds up (`_short_text`); a fifteenth
    # digit would show it.
    digits > 0 && return _estimate_text(loc, words, point * 1.000000000000001, (lo, hi) .* 1.000000000000001, digits; unit_powers=false, to)
    unit = _compact_unit((point, lo, hi), e, words)
    power, before, after = something(unit, (0, "", ""))
    signed(v) = (v < 0 ? -1 : 1) * _at_place(abs(v), e)
    write = if !sets
        v -> _short_text(loc, v / 10.0^power)
    elseif !isnothing(unit)
        v -> _d3_fixed(loc, signed(v) * 10.0^(e - power), max(0, power - e); trim=counts)
    else
        v -> _d3_fixed(loc, e > 0 ? signed(v) * 10.0^e : v, clamp(-e, 0, 10); trim=counts)
    end
    string(before, write(point), after, " (", write(lo), _interval_separator(lo, hi, to), before, write(hi), after, ")")
end

# `_sigfigsText`: the same form with each number at `sigfigs` significant digits,
# one below 10⁻⁴ as a power of ten; `unit_powers=false` writes it out beside a
# unit, as HTMXObjects does.
function _estimate_text(loc, words, point::Float64, bounds, sigfigs::Integer; unit_powers=true, to="to")
    p = min(15, Int(sigfigs))
    rounded(v) = _js_round(v, sigfigs)
    unit = _compact_unit(map(rounded, (point, bounds...)), 0, words)
    power, before, after = something(unit, (0, "", ""))
    function write(v)
        x = rounded(v) / 10.0^power
        small = 0 < abs(x) < 1e-4 && (unit_powers || isnothing(unit)) ? _power_text(loc, x, p) : nothing
        isnothing(small) ? _d3_rounded(loc, x, p; trim=true) : small
    end
    text = string(before, write(point), after)
    isempty(bounds) && return text
    lo, hi = bounds
    string(text, " (", write(lo), _interval_separator(lo, hi, to), before, write(hi), after, ")")
end

# A cell of a summary's value column (`_summaryCell`): without both bounds the
# estimate alone, `–` without an estimate, and values that are no numbers as they
# are. `limit` and `to` are the figure's (`_intervalForm`).
function _summary_cell(loc, words, point, lo, hi; sigfigs=nothing, counts=false, limit=nothing, to="to")
    isnothing(point) && return "–"
    banded = !isnothing(lo) && !isnothing(hi)
    if any(v -> !isnothing(v) && !_summary_is_number(v), (point, lo, hi))
        return _summary_text(point) * (banded ? string(" (", _summary_text(lo), "–", _summary_text(hi), ")") : "")
    end
    bounds = banded ? (_js_float(lo), _js_float(hi)) : ()
    point = _js_float(point)
    isnothing(sigfigs) || return _estimate_text(loc, words, point, bounds, sigfigs; to)
    banded ? _estimate_text(loc, words, point, bounds...; counts, limit, to) : _lone_text(loc, words, point)
end
