# --- A single-value continuous domain in files and bare pages ---
#
# The browser runtime widens a continuous scale whose rows all hold one value
# (`_singularDomainPatch`, vendor/aov-runtime.js, which explains the rule).
# A `vsave` file and a bare `to_html(spec)` page load no runtime, so they take
# the same patch here: `vsave` compiles the figure to Vega (`vl2vg`), patches
# the Vega spec with `_singular_domain_patch!` and draws that (`vg2svg`, …);
# the bare page passes `_SINGULAR_DOMAIN_JS` to vega-embed as its `patch`.
# Both write the same scales and signals as the runtime, so the widening still
# holds a value only while the rows hold one.
# LOCKSTEP: `_singularDomainPatch`, `_SINGULAR_POSITION` and `_SINGULAR_PAINT`
# (vendor/aov-runtime.js); test/singular_domain.jl checks all three
# write the same Vega.
const _SINGULAR_POSITION = ("x", "x2", "xc", "y", "y2", "yc")
const _SINGULAR_PAINT = ("fill", "stroke")

function _singular_domain_patch!(vg::AbstractDict)
    roles = Dict{String,String}()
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
                    e isa AbstractDict && (s = get(e, "scale", nothing)) isa AbstractString && !haskey(roles, s) &&
                        (roles[s] = role)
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
                    s["domainMin"] = Dict{String,Any}("signal" => one * lo * " : null")
                    s["domainMax"] = Dict{String,Any}("signal" => one * hi * " : null")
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
    vg
end

# The bare page's twin of the runtime patch (see above).
const _SINGULAR_DOMAIN_JS = raw"function (vg) { " *
    raw"var roles = {}, ROLES = [[['x', 'x2', 'xc', 'y', 'y2', 'yc'], 'position'], [['fill', 'stroke'], 'paint']]; " *
    raw"(function walk(g) { (g.marks || []).forEach(function (m) { " *
    raw"if (m.type === 'group') walk(m); var u = (m.encode && m.encode.update) || {}; " *
    raw"ROLES.forEach(function (r) { r[0].forEach(function (p) { [].concat(u[p] || []).forEach(function (e) { " *
    raw"if (e && typeof e.scale === 'string' && !roles[e.scale]) roles[e.scale] = r[1]; }); }); }); }); })(vg); " *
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
    raw"s.domainMin = {signal: one + lo + ' : null'}; s.domainMax = {signal: one + hi + ' : null'}; } " *
    raw"out.push(s); return out; }, []); " *
    raw"(g.marks || []).forEach(function (m) { if (m.type === 'group') walk(m); }); })(vg); return vg; }"
