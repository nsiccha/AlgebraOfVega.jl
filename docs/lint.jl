# The lint that all our documentation sites share, and a check of our own: the
# reference names every export. It loads the package: `julia --project=docs docs/lint.jl`.
import AlgebraOfVega
include("pages.jl")
include("docsfits.jl")
include(joinpath(DOCSFITS, "src", "Lint.jl"))

Lint.lint_docs(@__DIR__, PAGES; figure="DocsPlots.figure(", static_fences=["guides/output.md" => "ts"])

let folder = joinpath(@__DIR__, "src", "reference"),
    reference = join((read(file, String) for file in readdir(folder; join=true)), "\n")
    missing_names = filter(names(AlgebraOfVega)) do name
        name != :AlgebraOfVega && !occursin(Regex("(?<![A-Za-z0-9_])$name(?![A-Za-z0-9_])"), reference)
    end
    isempty(missing_names) || error("Exports missing from the reference: ", join(missing_names, ", "))
end
