# --- A single-value continuous domain in files and bare pages ---
#
# The browser runtime widens a continuous scale whose rows all hold one value
# (`_singularDomainPatch`, vendor/aov-runtime.js, which explains the rule).
# A `vsave` file and a bare `to_html(spec)` page load no runtime, so they take
# the same patch here: `vsave` compiles the figure to Vega (`vl2vg`), patches
# the Vega spec with `_singular_domain_patch!` and draws that (`vg2svg`, …);
# the bare page passes `_singular_domain_js(vl)` to vega-embed as its `patch`.
# Both write the same scales and signals as the runtime, so the widening still
# holds a value only while the rows hold one. With `air` (`_y_air`, src/y_range.jl)
# the patch also gives a y axis the y range of the hand-made pictures.
# LOCKSTEP: `_singularDomainPatch`, `_SINGULAR_POSITION` and `_SINGULAR_PAINT`
# (vendor/aov-runtime.js); test/singular_domain.jl and test/y_range.jl check
# all three write the same Vega.
const _SINGULAR_POSITION = ("x", "x2", "xc", "y", "y2", "yc")
const _SINGULAR_PAINT = ("fill", "stroke")

function _singular_domain_patch!(vg::AbstractDict, air=nothing)
    roles = Dict{String,String}()
    ys = Set{String}()
    aired = false
    function role!(g)
        for m in something(get(g, "marks", nothing), ())
            m isa AbstractDict || continue
            get(m, "type", nothing) == "group" && role!(m)
            # Any AbstractDict: JSON.parse returns `JSON.Object`s, not `Dict`s.
            enc = get(m, "encode", nothing)
            u = enc isa AbstractDict ? get(enc, "update", nothing) : nothing
            u isa AbstractDict || continue
            for (props, role) in ((_SINGULAR_POSITION, "position"), (_SINGULAR_PAINT, "paint")), p in props
                rules = get(u, p, nothing)
                for e in (rules isa AbstractVector ? rules : (rules,))
                    e isa AbstractDict && (s = get(e, "scale", nothing)) isa AbstractString || continue
                    haskey(roles, s) || (roles[s] = role)
                    p in ("y", "y2", "yc") && push!(ys, s)
                end
            end
        end
    end
    role!(vg)
    function widen!(g)
        scales = get(g, "scales", nothing)
        if scales isa AbstractVector
            out = Any[]
            for s in scales
                role = s isa AbstractDict ? get(roles, get(s, "name", nothing), nothing) : nothing
                d = isnothing(role) ? nothing : get(s, "domain", nothing)
                if !isnothing(role) && something(get(s, "type", nothing), "linear") == "linear" &&
                        d isa AbstractDict && !haskey(d, "signal") &&
                        isnothing(get(s, "domainMin", nothing)) && isnothing(get(s, "domainMax", nothing))
                    natural = Dict{String,Any}("name" => s["name"] * "_aov_natural", "type" => "linear",
                        "domain" => deepcopy(d), "range" => Any[0, 1])
                    haskey(s, "zero") && (natural["zero"] = s["zero"])
                    isnothing(get(s, "domainMid", nothing)) || (natural["domainMid"] = s["domainMid"])
                    push!(out, natural)
                    D = "domain(" * JSON.json(natural["name"]) * ")"
                    v = D * "[0]"
                    one = "isFinite($v) && $v === peek($D) ? "
                    centred = role == "position" || !isnothing(get(s, "domainMid", nothing))
                    lo = centred ? "($v === 0 ? -1 : $v - abs($v))" : "min($v, 0)"
                    hi = centred ? "($v === 0 ? 1 : $v + abs($v))" : "($v === 0 ? 1 : max($v, 0))"
                    otherwise_lo = otherwise_hi = "null"
                    if !isnothing(air) && role == "position" && s["name"] in ys && get(s, "nice", nothing) === true &&
                            !_tick_rule_truthy(get(s, "bins", nothing)) && isnothing(get(s, "domainMid", nothing))
                        w = "peek($D)"
                        span = "($w - $v)"
                        spread = "isFinite($v) && isFinite($w) && $v < $w ? "
                        otherwise_lo = spread * "($v === 0 ? 0 : $v - $_Y_AIR[0] * $span) : null"
                        otherwise_hi = spread * "($w === 0 ? 0 : $w + $_Y_AIR[1] * $span) : null"
                        s["nice"] = false
                        aired = true
                    end
                    s["domainMin"] = Dict{String,Any}("signal" => one * lo * " : " * otherwise_lo)
                    s["domainMax"] = Dict{String,Any}("signal" => one * hi * " : " * otherwise_hi)
                end
                push!(out, s)
            end
            g["scales"] = out
        end
        for m in something(get(g, "marks", nothing), ())
            m isa AbstractDict && get(m, "type", nothing) == "group" && widen!(m)
        end
    end
    widen!(vg)
    if aired && !any(sig -> sig isa AbstractDict && get(sig, "name", nothing) == _Y_AIR, something(get(vg, "signals", nothing), ()))
        haskey(vg, "signals") || (vg["signals"] = Any[])
        push!(vg["signals"], Dict{String,Any}("name" => _Y_AIR, "value" => Any[air...]))
    end
    vg
end

# The bare page's twin of the runtime patch (see above), a function of the Vega
# spec and the air; `_singular_domain_js` gives it the figure's.
const _SINGULAR_DOMAIN_JS = raw"function (vg, air) { " *
    "var A = '$_Y_AIR'; " *
    raw"var roles = {}, ys = {}, aired = false, ROLES = [[['x', 'x2', 'xc', 'y', 'y2', 'yc'], 'position'], [['fill', 'stroke'], 'paint']]; " *
    raw"(function walk(g) { (g.marks || []).forEach(function (m) { " *
    raw"if (m.type === 'group') walk(m); var u = (m.encode && m.encode.update) || {}; " *
    raw"ROLES.forEach(function (r) { r[0].forEach(function (p) { [].concat(u[p] || []).forEach(function (e) { " *
    raw"if (e && typeof e.scale === 'string' && !roles[e.scale]) roles[e.scale] = r[1]; " *
    raw"if (e && typeof e.scale === 'string' && (p === 'y' || p === 'y2' || p === 'yc')) ys[e.scale] = true; }); }); }); }); })(vg); " *
    raw"(function walk(g) { if (Array.isArray(g.scales)) g.scales = g.scales.reduce(function (out, s) { " *
    raw"var role = roles[s.name], d = s.domain; " *
    raw"if (role && (s.type || 'linear') === 'linear' && d && typeof d === 'object' && !Array.isArray(d) && " *
    raw"!('signal' in d) && s.domainMin == null && s.domainMax == null) { " *
    raw"var natural = {name: s.name + '_aov_natural', type: 'linear', domain: JSON.parse(JSON.stringify(d)), range: [0, 1]}; " *
    raw"if ('zero' in s) natural.zero = s.zero; if (s.domainMid != null) natural.domainMid = s.domainMid; out.push(natural); " *
    raw"var D = 'domain(' + JSON.stringify(natural.name) + ')', v = D + '[0]'; " *
    raw"var one = 'isFinite(' + v + ') && ' + v + ' === peek(' + D + ') ? '; " *
    raw"var centred = role === 'position' || s.domainMid != null; " *
    raw"var lo = centred ? '(' + v + ' === 0 ? -1 : ' + v + ' - abs(' + v + '))' : 'min(' + v + ', 0)'; " *
    raw"var hi = centred ? '(' + v + ' === 0 ? 1 : ' + v + ' + abs(' + v + '))' : '(' + v + ' === 0 ? 1 : max(' + v + ', 0))'; " *
    raw"var otherwise = {lo: 'null', hi: 'null'}; " *
    raw"if (air && role === 'position' && ys[s.name] && s.nice === true && !s.bins && s.domainMid == null) { " *
    raw"var w = 'peek(' + D + ')', span = '(' + w + ' - ' + v + ')'; " *
    raw"var spread = 'isFinite(' + v + ') && isFinite(' + w + ') && ' + v + ' < ' + w + ' ? '; " *
    raw"otherwise.lo = spread + '(' + v + ' === 0 ? 0 : ' + v + ' - ' + A + '[0] * ' + span + ') : null'; " *
    raw"otherwise.hi = spread + '(' + w + ' === 0 ? 0 : ' + w + ' + ' + A + '[1] * ' + span + ') : null'; " *
    raw"s.nice = false; aired = true; } " *
    raw"s.domainMin = {signal: one + lo + ' : ' + otherwise.lo}; s.domainMax = {signal: one + hi + ' : ' + otherwise.hi}; } " *
    raw"out.push(s); return out; }, []); " *
    raw"(g.marks || []).forEach(function (m) { if (m.type === 'group') walk(m); }); })(vg); " *
    raw"if (aired && !(vg.signals || []).some(function (sig) { return sig.name === A; })) " *
    raw"(vg.signals = vg.signals || []).push({name: A, value: air.slice()}); return vg; }"

# The bare page's patch for the lowered spec `vl`: the twin with its air.
_singular_domain_js(vl) = "function (vg) { return ($_SINGULAR_DOMAIN_JS)(vg, $(JSON.json(_y_air(vl)))); }"
