# Run in the Julia environment where AlgebraOfVega should be installed.
# The package currently depends on unregistered packages; resolve the complete
# public dependency set together, as in the documentation CI workflow.
using Pkg
Pkg.add([
    PackageSpec(url="https://github.com/nsiccha/$name.jl", rev=revision)
    for (name, revision) in [
        ("DynamicObjects", "pre-inference"),
        ("HTMX", "dev"),
        ("HTMXObjects", "devibe"),
        ("Treebars", "main"),
        # Current compiler workload capture with the reviewed Julia 1.10 adapter.
        ("PrecompileTools", "e1198b45970f68eb507df5088696ce49684c7eff"),
        ("AlgebraOfVega", "dev"),
    ]
])
