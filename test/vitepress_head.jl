using TestItemRunner

# The generated module is what a site's `config.mts` imports. `vega_head` is
# the reference for what a page needs, so a script added there and not here
# fails this test.
@testitem "VitePress head loads what vega_head loads" tags=[:standalone] begin
    using AlgebraOfVega, JSON

    # The entries `vegaHead(base)` returns. Without the type annotations the
    # module is plain JavaScript, which every Node version runs.
    function head_entries(module_path, base)
        source = replace(read(module_path, String),
            r"^import type .*$"m => "", "(base: string): HeadConfig[]" => "(base)",
            "export default " => "")
        JSON.parse(readchomp(`$(Sys.which("node")) -e $(source * "\nconsole.log(JSON.stringify(vegaHead($(repr(base)))))")`))
    end
    marked(html) = [m[1] for m in eachmatch(r"data-aov-vendor=\"([^\"]+)\"", html)]
    linked = join(sprint(show, MIME"text/html"(), n) for n in vega_head(; source=:vendor, runtime=:linked))
    @test length(marked(linked)) == 5

    mktempdir() do dir
        path, public = joinpath(dir, "src", ".vitepress", "vega-head.mts"), joinpath(dir, "src", "public")
        for (source, copied) in (:cdn => ["aov.css", "aov-runtime.js"], :vendor => marked(linked))
            site = joinpath(public, string(source))
            written = write_vitepress_head(path, site; source)
            text = read(path, String)
            @test written.head == path
            # Every copy has the package's bytes, under a name carrying their hash.
            @test sort(readdir(joinpath(site, "aov"); join=true)) == sort(written.assets)
            @test length(written.assets) == length(copied)
            for (file, asset) in zip(copied, written.assets)
                stem, ext = splitext(file)
                @test basename(asset) == "$stem-$(AlgebraOfVega._vendor_asset(file).version)$ext"
                @test read(asset) == read(joinpath(vega_vendor_dir(), file))
                @test occursin(repr(basename(asset)), text)
            end
            @test write_vitepress_head(path, site; source) == written
            @test read(path, String) == text

            if isnothing(Sys.which("node"))
                @test_skip "node is not installed"
                continue
            end
            for base in ("/", "/Package.jl/dev/", "/Package.jl/dev")
                entries = head_entries(path, base)
                @test first.(entries) == ["script", "script", "script", "link", "script"]
                attributes = last.(entries)
                served = [a for a in attributes if haskey(a, "data-aov-vendor")]
                @test [a["data-aov-vendor"] for a in served] == copied
                @test [get(a, "src", get(a, "href", nothing)) for a in served] ==
                    [rstrip(base, '/') * "/aov/" * basename(asset) for asset in written.assets]
                @test attributes[4]["rel"] == "stylesheet"
                if source === :cdn
                    @test [a["src"] for a in attributes[1:3]] == vega_cdn_urls()
                    @test [a["integrity"] for a in attributes[1:3]] == vega_sri_hashes()
                    @test all(a -> a["crossorigin"] == "anonymous", attributes[1:3])
                end
            end
        end
        @test_throws "source must be :cdn or :vendor" write_vitepress_head(path, public; source=:inline)
        # A path without a folder is written to the current directory.
        cd(dir) do
            @test isfile(write_vitepress_head("vega-head.mts", "public").head)
        end
    end
end
