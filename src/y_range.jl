# --- The y range and the x axis line of the hand-made pictures, in files and bare pages ---
#
# The browser runtime gives a y axis the rows' extent plus 5% of its span at
# each end that is not at zero, without rounding it out (`_singularDomainPatch`
# with its `air`), and draws the x axis line at y = 0 where the y range holds
# zero above its bottom edge (`_zeroLinePatch`); vendor/aov-runtime.js explains
# both (snag `caesium-y-range-0d1df633`, decision `06b36cb`). A bare page
# embeds those functions. `vsave` runs their Julia equivalents on compiled
# Vega. Both mark an authored y `nice` before compiling (`_with_kept_nice`).
# LOCKSTEP: `_yAir`, `_keptNice`, `_singularDomainPatch`, `_zeroLineOn` and
# `_zeroLinePatch` (vendor/aov-runtime.js). See test/y_range.jl.

# The signal that holds a figure's y air, and the air of a figure that sets
# none: Makie's `yautolimitmargin` default.
const _Y_AIR = "aov_y_air"
const _Y_AIR_DEFAULT = (0.05, 0.05)

# Whether `vl` is a raw Vega spec (its `$schema` is Vega's), as the runtime's
# `_isVegaSpec` tells: its scales and axes are its author's.
_is_vega_schema(vl) = vl isa AbstractDict && (s = get(vl, "\$schema", nothing)) isa AbstractString &&
    occursin(r"/schema/vega/v", s)

# The y air of the lowered spec `vl`: its `config(axis=(; yautolimitmargin))`
# (`_aov.yAir`) or the default; `nothing` for a raw Vega spec and a framed
# plot, which keep Vega's range (`_yAir`).
function _y_air(vl)
    vl isa AbstractDict && !_is_vega_schema(vl) || return nothing
    aov = get(vl, "_aov", nothing)
    aov isa AbstractDict && !isnothing(get(aov, "frame", nothing)) && return nothing
    a = aov isa AbstractDict ? get(aov, "yAir", nothing) : nothing
    a isa AbstractVector && length(a) == 2 ? Any[a[1], a[2]] : Any[_Y_AIR_DEFAULT...]
end

# Whether the figure draws its x axis line at y = 0: unless it keeps it at the
# bottom (`config(axis=(; xaxisposition=:bottom))`, `_aov.zeroLine`).
function _zero_line_on(vl)
    aov = vl isa AbstractDict ? get(vl, "_aov", nothing) : nothing
    !(aov isa AbstractDict && get(aov, "zeroLine", nothing) === false)
end

# A copy of `vl` with each authored `nice: true` on a y scale written as 10
# (the count Vega's `true` uses), so the compiled scale tells it from
# Vega-Lite's default and the y range keeps it (`_keptNice`). Copies only the
# nodes it changes: the spec may be the caller's.
_with_kept_nice(vl) = vl
function _with_kept_nice(node::AbstractDict)
    # A hand-written scale like Dict("nice" => true) only accepts Bool.
    # Its parents can also be typed to accept only the original child type.
    editable(d) = Dict{keytype(d),Any}(d)
    out = node
    own!() = (out === node && (out = editable(node)); out)
    enc = get(node, "encoding", nothing)
    y = enc isa AbstractDict ? get(enc, "y", nothing) : nothing
    sc = y isa AbstractDict ? get(y, "scale", nothing) : nothing
    if sc isa AbstractDict && get(sc, "nice", nothing) === true
        e = own!()["encoding"] = editable(enc)
        y = e["y"] = editable(y)
        sc = y["scale"] = editable(sc)
        sc["nice"] = 10
    end
    for key in ("layer", "hconcat", "vconcat", "concat")
        subs = get(node, key, nothing)
        subs isa AbstractVector || continue
        kept = Any[_with_kept_nice(s) for s in subs]
        any(i -> kept[i] !== subs[i], eachindex(subs)) && (own!()[key] = kept)
    end
    sub = get(node, "spec", nothing)
    if sub isa AbstractDict
        kept = _with_kept_nice(sub)
        kept === sub || (own!()["spec"] = kept)
    end
    out
end

const _ZERO_LINE_Y = ("linear", "pow", "sqrt", "symlog")

# The runtime's `_zeroLinePatch` (vendor/aov-runtime.js, which explains it).
function _zero_line_patch!(vg::AbstractDict)
    dict(x) = x isa AbstractDict ? x : nothing
    list(x) = x isa AbstractVector ? x : ()
    top = Dict{String,Any}()
    for s in list(get(vg, "scales", nothing))
        s isa AbstractDict && (n = get(s, "name", nothing)) isa AbstractString && (top[n] = s)
    end
    # A group that takes its parent's size (a line mark's series, Vega-Lite's
    # `pathgroup`) is part of its parent's plot.
    function inner(m)
        u = dict(get(something(dict(get(m, "encode", nothing)), Dict()), "update", nothing))
        isnothing(u) && return false
        all(("width", "height")) do k
            e = dict(get(u, k, nothing))
            f = isnothing(e) ? nothing : dict(get(e, "field", nothing))
            !isnothing(f) && get(f, "group", nothing) == k
        end
    end
    groups = NamedTuple[]
    function walk(g, scales)
        own = copy(scales)
        for s in list(get(g, "scales", nothing))
            s isa AbstractDict && (n = get(s, "name", nothing)) isa AbstractString && (own[n] = s)
        end
        xs, ys = String[], String[]
        function read(h)
            for m in list(get(h, "marks", nothing))
                m isa AbstractDict || continue
                if get(m, "type", nothing) == "group"
                    inner(m) && read(m)
                    continue
                end
                u = dict(get(something(dict(get(m, "encode", nothing)), Dict()), "update", nothing))
                isnothing(u) && continue
                for (props, names) in ((("x", "x2", "xc"), xs), (("y", "y2", "yc"), ys)), p in props
                    rules = get(u, p, nothing)
                    for e in (rules isa AbstractVector ? rules : (rules,))
                        e isa AbstractDict && (s = get(e, "scale", nothing)) isa AbstractString &&
                            !(s in names) && push!(names, s)
                    end
                end
            end
        end
        read(g)
        push!(groups, (; group=g, scales=own, x=xs, y=ys))
        for m in list(get(g, "marks", nothing))
            m isa AbstractDict && get(m, "type", nothing) == "group" && !inner(m) && walk(m, own)
        end
    end
    walk(vg, Dict{String,Any}())
    bottom(a) = a isa AbstractDict && get(a, "orient", nothing) == "bottom" && get(a, "grid", nothing) !== true
    footers = [a for p in groups for a in list(get(p.group, "axes", nothing)) if bottom(a)]
    hidden = Any[]
    for p in groups
        length(p.x) == 1 && length(p.y) == 1 || continue
        X, Y = only(p.x), only(p.y)
        ys = get(p.scales, Y, nothing)
        ys isa AbstractDict && something(get(ys, "type", nothing), "linear") in _ZERO_LINE_Y || continue
        # Its own bottom axis, or else (a facet cell) the footer's, which sees
        # the y scale only where the cells share it.
        axes = [a for a in list(get(p.group, "axes", nothing)) if bottom(a) && get(a, "scale", nothing) == X]
        isempty(axes) && get(top, Y, nothing) === ys && (axes = [a for a in footers if get(a, "scale", nothing) == X])
        length(axes) == 1 && get(only(axes), "domain", nothing) !== false || continue
        a = only(axes)
        N = JSON.json(Y)
        R, y0 = "range($N)", "scale($N, 0)"
        hi, lo = "max($R[0], peek($R))", "min($R[0], peek($R))"
        at = "isFinite($y0) && $y0 >= $lo && $y0 < $hi"
        line = Dict{String,Any}("scale" => X, "orient" => "bottom", "grid" => false, "labels" => false,
            "ticks" => false, "aria" => false, "maxExtent" => 0, "minExtent" => 0, "offset" => 0,
            "encode" => Dict{String,Any}("domain" => Dict{String,Any}("update" => Dict{String,Any}(
                "y" => Dict{String,Any}("signal" => "$at ? $y0 - $hi : 0"),
                "opacity" => Dict{String,Any}("signal" => "$at ? 1 : 0")))))
        for (k, v) in a
            (startswith(k, "domain") || k in ("translate", "style", "zindex")) && (line[k] = v)
        end
        g = p.group
        haskey(g, "axes") || (g["axes"] = Any[])
        push!(g["axes"], line)
        if !any(h -> h === a, hidden)
            push!(hidden, a)
            enc = a["encode"] = merge!(Dict{String,Any}(), something(dict(get(a, "encode", nothing)), Dict()))
            dom = enc["domain"] = merge!(Dict{String,Any}(), something(dict(get(enc, "domain", nothing)), Dict()))
            dom["update"] = merge!(Dict{String,Any}(), something(dict(get(dom, "update", nothing)), Dict()),
                Dict{String,Any}("opacity" => Dict{String,Any}("signal" => "$at ? 0 : 1")))
        end
    end
    vg
end

# Whether the bare embed carries `_zeroLinePatch`: a figure with a number y
# position that keeps its line at y = 0.
_may_draw_zero_line(vl) = _zero_line_on(vl) && _encodes_type(vl, ("y", "y2"), ("quantitative",))
