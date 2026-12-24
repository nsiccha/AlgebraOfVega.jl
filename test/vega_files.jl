using TestItemRunner

# Apps served AoV's browser files with one and the same line and derived their
# address from HTMXObjects' `assets` prefix with one and the same expression.
@testitem "vegafiles serves what vega_head links beside HTMXObjects' files" tags=[:assets, :htmxo] begin
    using AlgebraOfVega, HTMXObjects
    vegafiles()
    vegafiles("aov"; headers=["Cache-Control" => "no-store"])
    get_file(url) = dispatch(:GET, url)
    linked(assets) = [m[1] for m in eachmatch(r"(?:src|href)=\"([^\"]+)\"",
        join(sprint(show, MIME"text/html"(), n) for n in vega_head(; source=:vendor, base=vega_base(assets), runtime=:linked)))]
    # Each file the head links beside `assets/vendor`, for a year: its address
    # carries the hash of its content.
    urls = linked("assets/vendor")
    @test length(urls) == 5 && all(startswith("assets/aov/"), urls)
    for url in urls
        answer = get_file("/" * url)
        file = first(split(basename(url), '?'))
        @test answer.status == 200 && answer.body == read(joinpath(vega_vendor_dir(), file))
        @test HTTP.header(answer, "Cache-Control") == "public, max-age=31536000, immutable"
    end
    # Another place, with the app's own headers.
    @test all(url -> HTTP.header(get_file(url), "Cache-Control") == "no-store", linked("/vendor"))

    @test vega_base("assets/vendor") == "assets/aov" && vega_base("../assets/vendor/") == "../assets/aov"
    @test vega_base("/vendor") == "/aov" && vega_base("vendor") == "aov"
    # A prefix without `vendor` named HTMXObjects' own files as AoV's.
    @test_throws "ends in `vendor`" vega_base("assets/lib")
    @test_throws "ends in `vendor`" vega_base("assets/myvendor")
end
