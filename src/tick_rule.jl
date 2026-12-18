# --- Tick spacing in files and bare pages ---
#
# The browser runtime gives a continuous number axis ticks at least 90 px
# apart on x and 42 px apart on y, with the step rounded up to 1, 2 or 5 times
# a power of ten (`_tickRulePatch`, vendor/aov-runtime.js, which explains the
# rule; snag `i-compared-the-a-8c101254`, decision `1cvwe8d`). A `vsave` file
# and a bare `to_html(spec)` page load no runtime, so they take the same patch
# here: `vsave` compiles the figure to Vega (`vl2vg`), patches the Vega spec
# with `_tick_rule_patch!` and draws that (`vg2svg`, …); the bare page passes
# `_TICK_RULE_JS` to vega-embed as its `patch`. Before the compile, both drop
# the count the lowering wrote for an authored size (`_without_tick_caps`), as
# the runtime's `_capTicks` does, so the compiled axes carry Vega-Lite's own
# count, which the patch replaces; an axis the rule leaves alone gets the
# count it had before (`_tick_cap_expr`).
# LOCKSTEP: `_tickRulePatch`, `_tickRuleExpr`, `_tickCapExpr` and `_capTicks`
# (vendor/aov-runtime.js); test/tick_rule.jl checks all three write the same
# Vega.

# Vega-Lite's own count, `ceil(<size signal>/40)`, which the rule replaces.
const _TICK_RULE_DEFAULT = r"^ceil\([A-Za-z_$][\w$]*/40\)$"
const _TICK_RULE_TYPES = ("linear", "pow", "sqrt")
# The continuous axes the rule leaves alone, which keep the count they had.
const _TICK_RULE_CAPPED = ("time", "utc", "log", "symlog")
# An axis's orient: across (x) or up (y).
const _TICK_RULE_ORIENTS = Dict("bottom" => true, "top" => true, "left" => false, "right" => false)

# The count expression for an axis of scale `scale`: across (x) when `across`,
# else up (y); `fallback` is the count it replaces. The same text as
# `_tickRuleExpr`.
function _tick_rule_expr(scale::AbstractString, across::Bool, fallback::AbstractString)
    S = JSON.json(scale)
    D = "domain($S)"
    R = "abs(span($D))"
    L = "abs(span(range($S)))"
    n = across ? "max(3, floor($L / 90))" : "max(2, round($L / 42))"
    r = "($R / $n)"
    p = "pow(10, floor(log($r) / LN10))"
    m = "($r / $p)"
    j = "(($m > 1.000000001) + ($m > 2.000000001) + ($m > 5.000000001))"
    lo = "min($D[0], peek($D))"
    hi = "max($D[0], peek($D))"
    step(t) = "($p * $t[$j])"
    fits(s) = "(floor($hi / $s + 1e-9) - ceil($lo / $s - 1e-9) >= 1)"
    a, b, c = step("[1, 2, 5, 10]"), step("[0.5, 1, 2, 5]"), step("[0.2, 0.5, 1, 2]")
    "isFinite($r) && $r > 0 ? $R / ($(fits(a)) ? $a : $(fits(b)) ? $b : $c) : $fallback"
end

# The count of an axis of scale `scale` that the rule leaves alone: 7 across
# and 5 up (`_TICK_CAP`), or one per 40 px where fewer fit, as before the rule.
_tick_cap_expr(scale::AbstractString, across::Bool) =
    "min($(across ? _TICK_CAP.x : _TICK_CAP.y), ceil(abs(span(range($(JSON.json(scale))))) / 40))"

# The compile patch: every axis that takes Vega-Lite's count gets the rule,
# or the earlier count where the rule leaves it alone.
# Any AbstractDict: JSON.parse returns `JSON.Object`s, not `Dict`s.
function _tick_rule_patch!(vg::AbstractDict)
    function walk(g, scales)
        scales = copy(scales)
        for s in something(get(g, "scales", nothing), ())
            s isa AbstractDict && (name = get(s, "name", nothing)) isa AbstractString && (scales[name] = s)
        end
        for a in something(get(g, "axes", nothing), ())
            a isa AbstractDict || continue
            name, t = get(a, "scale", nothing), get(a, "tickCount", nothing)
            s = name isa AbstractString ? get(scales, name, nothing) : nothing
            orient = get(a, "orient", nothing)
            across = orient isa AbstractString ? get(_TICK_RULE_ORIENTS, orient, nothing) : nothing
            (isnothing(s) || isnothing(across) || haskey(a, "values")) && continue
            sig = t isa AbstractDict ? get(t, "signal", nothing) : nothing
            own = sig isa AbstractString && !isnothing(match(_TICK_RULE_DEFAULT, sig))
            type = something(get(s, "type", nothing), "linear")
            if own && type in _TICK_RULE_TYPES && !_tick_rule_truthy(get(s, "bins", nothing))
                a["tickCount"] = Dict{String,Any}("signal" => _tick_rule_expr(name, across, sig))
                continue
            end
            (own || !haskey(a, "tickCount")) && type in _TICK_RULE_CAPPED &&
                (a["tickCount"] = Dict{String,Any}("signal" => _tick_cap_expr(name, across)))
        end
        for m in something(get(g, "marks", nothing), ())
            m isa AbstractDict && get(m, "type", nothing) == "group" && walk(m, scales)
        end
    end
    walk(vg, Dict{String,Any}())
    vg
end
# JavaScript's truthiness of a scale's `bins`, which the runtime tests.
_tick_rule_truthy(x) = !(isnothing(x) || x === false || (x isa Real && (iszero(x) || isnan(x))) || x == "")

# A copy of the lowered spec `vl` without the tick counts the lowering wrote
# for an authored size (`_apply_tick_cap!`, recorded in `_aov.tickCap`), as
# `_capTicks` drops them; an authored count stays. Copies what it changes:
# the spec may be the caller's.
_without_tick_caps(vl) = vl
function _without_tick_caps(vl::AbstractDict)
    aov = get(vl, "_aov", nothing)
    cap = aov isa AbstractDict ? get(aov, "tickCap", nothing) : nothing
    cfg = get(vl, "config", nothing)
    (cap isa AbstractDict && cfg isa AbstractDict) || return vl
    out, outcfg = nothing, nothing
    for (key, count) in cap
        g = get(cfg, key, nothing)
        (g isa AbstractDict && haskey(g, "tickCount") && g["tickCount"] == count) || continue
        if isnothing(out)
            out = copy(vl)
            outcfg = out["config"] = copy(cfg)
        end
        g = copy(g)
        delete!(g, "tickCount")
        isempty(g) ? delete!(outcfg, key) : (outcfg[key] = g)
    end
    something(out, vl)
end

# Whether a number or time position could take the rule or keep its earlier
# count, so the bare embed carries `_TICK_RULE_JS`.
_may_take_tick_rule(vl) = _encodes_type(vl, ("x", "y"), ("quantitative", "temporal"))

# The bare page's twin of the runtime patch (see above).
const _TICK_RULE_JS = raw"function (vg) { " *
    raw"var DEFAULT = /^ceil\([A-Za-z_$][\w$]*\/40\)$/, TYPES = ['linear', 'pow', 'sqrt'], CAPPED = ['time', 'utc', 'log', 'symlog'], " *
    "CAP = {x: $(_TICK_CAP.x), y: $(_TICK_CAP.y)}, " *
    raw"ORIENTS = {bottom: true, top: true, left: false, right: false}; " *
    raw"var expr = function (scale, across, fallback) { " *
    raw"var S = JSON.stringify(scale), D = 'domain(' + S + ')', R = 'abs(span(' + D + '))'; " *
    raw"var L = 'abs(span(range(' + S + ')))'; " *
    raw"var n = across ? 'max(3, floor(' + L + ' / 90))' : 'max(2, round(' + L + ' / 42))'; " *
    raw"var r = '(' + R + ' / ' + n + ')', p = 'pow(10, floor(log(' + r + ') / LN10))', m = '(' + r + ' / ' + p + ')'; " *
    raw"var j = '((' + m + ' > 1.000000001) + (' + m + ' > 2.000000001) + (' + m + ' > 5.000000001))'; " *
    raw"var lo = 'min(' + D + '[0], peek(' + D + '))', hi = 'max(' + D + '[0], peek(' + D + '))'; " *
    raw"var step = function (t) { return '(' + p + ' * ' + t + '[' + j + '])'; }; " *
    raw"var fits = function (s) { return '(floor(' + hi + ' / ' + s + ' + 1e-9) - ceil(' + lo + ' / ' + s + ' - 1e-9) >= 1)'; }; " *
    raw"var a = step('[1, 2, 5, 10]'), b = step('[0.5, 1, 2, 5]'), c = step('[0.2, 0.5, 1, 2]'); " *
    raw"return 'isFinite(' + r + ') && ' + r + ' > 0 ? ' + R + ' / (' + fits(a) + ' ? ' + a + ' : ' + fits(b) + ' ? ' + b + ' : ' + c + ') : ' + fallback; }; " *
    raw"(function walk(g, scales) { scales = Object.assign({}, scales); " *
    raw"(g.scales || []).forEach(function (s) { if (s && typeof s.name === 'string') scales[s.name] = s; }); " *
    raw"(g.axes || []).forEach(function (a) { var t = a.tickCount, s = scales[a.scale], across = ORIENTS[a.orient]; " *
    raw"if (!s || across === undefined || a.values !== undefined) return; " *
    raw"var own = t && typeof t.signal === 'string' && DEFAULT.test(t.signal), type = s.type || 'linear'; " *
    raw"if (own && TYPES.indexOf(type) !== -1 && !s.bins) { a.tickCount = {signal: expr(a.scale, across, t.signal)}; return; } " *
    raw"if ((own || t === undefined) && CAPPED.indexOf(type) !== -1) " *
    raw"a.tickCount = {signal: 'min(' + CAP[across ? 'x' : 'y'] + ', ceil(abs(span(range(' + JSON.stringify(a.scale) + '))) / 40))'}; }); " *
    raw"(g.marks || []).forEach(function (m) { if (m.type === 'group') walk(m, scales); }); })(vg, {}); return vg; }"
