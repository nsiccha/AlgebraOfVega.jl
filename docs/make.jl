using Documenter, DocumenterVitepress, AlgebraOfVega
include("plots.jl")

include("lint.jl") # checks the sources, and defines PAGES

makedocs(
    sitename="AlgebraOfVega.jl",
    modules=[AlgebraOfVega],
    format=DocumenterVitepress.MarkdownVitepress(
        repo="github.com/nsiccha/AlgebraOfVega.jl",
        devurl="dev", devbranch="dev",
        install_npm=false,
    ),
    pages=PAGES,
    checkdocs=:exports,
    warnonly=false,
)

# Keep old inbound links useful, without duplicate content in the site nav.
revision = readchomp(`git -C $(@__DIR__) rev-parse HEAD`)
for (i, base) in enumerate(readlines(joinpath(@__DIR__, "build", "bases.txt")))
    output = joinpath(@__DIR__, "build", string(i))
    for (old, target) in ["getting-started"=>"examples/measurements", "translation"=>"guides/composition",
                          "gallery"=>"examples/measurements", "gallery-examples"=>"examples/intervals",
                          "faq"=>"guides/output", "api"=>"reference/construction"]
        write(joinpath(output, old * ".html"), "<!doctype html><html><head><meta http-equiv=\"refresh\" content=\"0;url=$target.html\"></head><body><a href=\"$target.html\">Updated documentation</a></body></html>")
    end
    sitebase = isempty(base) ? "/" : "/AlgebraOfVega.jl/$base/"
    metadata = isempty(base) ? String[] : ["--version-catalogue", "/AlgebraOfVega.jl/versions.js"]
    # Preview pages use the published catalogue but are not released versions.
    if !isempty(base) && !startswith(base, "previews/")
        append!(metadata, ["--expected-version", base])
    end
    run(`python3 $(joinpath(@__DIR__, "check_site.py")) $output --base $sitebase --revision $revision $metadata`)
end
DocumenterVitepress.deploydocs(repo="github.com/nsiccha/AlgebraOfVega.jl", devbranch="dev", push_preview=true)
