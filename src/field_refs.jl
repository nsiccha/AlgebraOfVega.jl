# Tables column names are literal keys; Vega-Lite fields are access paths.
# Keep the two forms separate. Only AoV-generated field references pass through
# this boundary, before caller-authored Vega-Lite overrides are merged.
_vl_field(name) = replace(string(name), '\\' => "\\\\", '.' => "\\.", '[' => "\\[", ']' => "\\]", '\'' => "\\'", '"' => "\\\"")
_vl_field_name(field::AbstractString) = replace(field, r"\\([\\.\[\]'\"])" => s"\1")
_vl_field_name(field) = field
_vl_field_value(row::AbstractDict, field, default=nothing) = get(row, _vl_field_name(field), default)
_vl_field_value(row, field, default=nothing) = default
_vl_field_expr(field) = "datum[" * _vl_json(_vl_field_name(field)) * "]"
_vl_identifier(name) = occursin(r"^[A-Za-z_$][A-Za-z0-9_$]*$", name)
_vl_key_expr(name) = _vl_identifier(name) ? "datum.$name" : "datum[" * _vl_json(name) * "]"

# Walk only field-bearing grammar, never data rows, expressions, output names,
# display labels or AoV metadata. The input is fresh lowering output. A field
# definition can be shared by channels, so visit each owned object once.
function _literal_field_defs!(d::AbstractDict, seen)
    d in seen && return d
    push!(seen, d)
    for (key, value) in d
        if key == "field" && value isa AbstractString
            d[key] = _vl_field(value)
        elseif key in ("argmin", "argmax") && value isa AbstractString
            d[key] = _vl_field(value)
        elseif key in ("condition", "sort", "and", "or", "not", "aggregate")
            _literal_field_defs!(value, seen)
        end
    end
    d
end
function _literal_field_defs!(xs::AbstractVector, seen)
    foreach(x -> _literal_field_defs!(x, seen), xs)
    xs
end
_literal_field_defs!(x, seen) = x

function _literal_transform!(t::AbstractDict, seen)
    t in seen && return t
    push!(seen, t)
    for key in ("field", "density", "quantile", "regression", "loess", "on", "lookup", "impute", "key", "pivot", "value", "stack")
        value = get(t, key, nothing)
        value isa AbstractString && (t[key] = _vl_field(value))
    end
    for key in ("groupby", "fold", "flatten")
        value = get(t, key, nothing)
        value isa AbstractVector && (t[key] = [_vl_field(f) for f in value])
    end
    for key in ("aggregate", "joinaggregate", "window", "sort", "filter")
        _literal_field_defs!(get(t, key, nothing), seen)
    end
    # Lookup keys may intentionally address nested GeoJSON properties; the
    # map lowering owns their spelling. Returned fields are literal columns.
    from = get(t, "from", nothing)
    if from isa AbstractDict && get(from, "fields", nothing) isa AbstractVector
        from["fields"] = [_vl_field(f) for f in from["fields"]]
    end
    t
end
_literal_transform!(t, seen) = t

function _literal_fields!(spec::AbstractDict, seen=Base.IdSet{Any}())
    enc = get(spec, "encoding", nothing)
    enc isa AbstractDict && foreach(e -> _literal_field_defs!(e, seen), values(enc))
    facet = get(spec, "facet", nothing)
    if facet isa AbstractDict
        haskey(facet, "field") ? _literal_field_defs!(facet, seen) :
            foreach(e -> _literal_field_defs!(e, seen), values(facet))
    end
    transforms = get(spec, "transform", nothing)
    transforms isa AbstractVector && foreach(t -> _literal_transform!(t, seen), transforms)
    for key in ("layer", "concat", "hconcat", "vconcat")
        children = get(spec, key, nothing)
        children isa AbstractVector && foreach(s -> _literal_fields!(s, seen), children)
    end
    child = get(spec, "spec", nothing)
    child isa AbstractDict && _literal_fields!(child, seen)
    aov = get(spec, "_aov", nothing)
    ribbon = aov isa AbstractDict ? get(aov, "lineribbon", nothing) : nothing
    templates = ribbon isa AbstractDict ? get(ribbon, "templateLayers", nothing) : nothing
    templates isa AbstractVector && foreach(s -> _literal_fields!(s, seen), templates)
    spec
end
