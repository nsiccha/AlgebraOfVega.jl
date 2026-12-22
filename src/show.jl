# --- MIME show methods for notebook/Quarto support ---
#
# Every figure shows the same representations: a `VegaSpec`, a raw layer or
# layers (a `VegaSpec` without configuration), and a `vconcat` stack, from the
# stack's own lowering (`to_vegalite(::VConcat)`, src/vconcat.jl), so a consumer
# that reads a figure's Vega-Lite through the MIME (a Markdown or PDF report
# handing it to vl-convert) reads a stack's as it reads one figure's (snag
# `vconcat-stack-ha-3bd1c655`).
const _Figure = Union{VegaSpec,Layer,Layers,VConcat}
_figure(x::Union{Layer,Layers}) = VegaSpec(x, nothing)
_figure(x) = x

Base.show(io::IO, ::MIME"text/html", x::_Figure) = print(io, to_html(_figure(x)))
Base.show(io::IO, ::MIME"application/vnd.vegalite.v6+json", x::_Figure) = print(io, to_json(_figure(x)))
# Keep the existing report-reader entry point; both JSON MIME methods emit the
# current schema, as does to_json. New notebook integrations use the v6 MIME.
Base.show(io::IO, ::MIME"application/vnd.vegalite.v5+json", x::_Figure) = print(io, to_json(_figure(x)))
# text/markdown — the `?plain` view. A spec returned directly from a route would
# otherwise fall to HTMX's `print(io, string(val))` catch-all and serialize the
# whole struct; emit the same bounded structural summary a plot node carries.
Base.show(io::IO, ::MIME"text/markdown", x::_Figure) = print(io, plot_summary_md(_figure(x)))
