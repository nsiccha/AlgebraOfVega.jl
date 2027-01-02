# --- A single-value continuous domain in files and bare pages ---
#
# The browser runtime widens a continuous scale whose rows all hold one value,
# up to rounding (`_singularDomainPatch`, vendor/aov-runtime.js, which explains
# the rule).
# Bare pages embed that function with the figure's y air. `vsave` patches
# the Vega spec vl-convert compiles in Julia before drawing it. Keep this
# port in sync with the runtime (test/singular_domain.jl and test/y_range.jl).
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
                    v, w = D * "[0]", "peek($D)"
                    one = "isFinite($v) && isFinite($w) && abs($w - $v) <= 2.2e-13 * max(abs($v), abs($w)) ? "
                    centred = role == "position" || !isnothing(get(s, "domainMid", nothing))
                    lo = centred ? "($v === 0 ? -1 : $v - abs($v))" : "min($v, 0)"
                    hi = centred ? "($w === 0 ? 1 : $w + abs($w))" : "($w === 0 ? 1 : max($w, 0))"
                    otherwise_lo = otherwise_hi = "null"
                    if !isnothing(air) && role == "position" && s["name"] in ys && get(s, "nice", nothing) === true &&
                            !_tick_rule_truthy(get(s, "bins", nothing)) && isnothing(get(s, "domainMid", nothing))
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
