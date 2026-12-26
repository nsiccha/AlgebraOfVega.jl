html(x) = sprint(show, MIME"text/html"(), x)

# Runs `driver` (a `test/*.js` file) after `body` on an inline-head page in
# headless Chrome, opened with the URL `query`, and checks the
# `{checks, failures}` report it writes to `<pre id=result_id>`.
function browser_checks(body, driver, result_id; min_checks, query="",
                        before_head="", window_size="1200,1600", budget=15000)
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
        return
    end
    mktempdir(prefix="kb-browser-") do dir
        head = join(html(n) for n in vega_head(; source=:inline))
        write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * before_head * head *
            "<body>" * body * "<script>" * read(driver, String) * "</script></body>")
        output = chrome_output(`$chrome --headless=new --no-sandbox --disable-gpu
            --user-data-dir=$(joinpath(dir, "profile")) --window-size=$window_size
            --virtual-time-budget=$budget --dump-dom $("file://" * joinpath(dir, "page.html") * query)`,
            joinpath(dir, "chrome.log"))
        result = match(Regex("<pre id=\"$result_id\">([^<]*)</pre>"), output)
        @test !isnothing(result)
        if !isnothing(result)
            report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                "&gt;" => ">", "&amp;" => "&"))
            @test report["checks"] >= min_checks
            @test isempty(report["failures"])
            @info "$(basename(driver)) browser checks" checks=report["checks"] samples=JSON.json(get(report, "samples", nothing))
            isempty(report["failures"]) || println(JSON.json(report["failures"]))
        end
    end
end

# Load the shared scenegraph and pointer helpers before their driver.
plot_driver(file) = join((read(joinpath(@__DIR__, name), String) for name in ("plot_browser.js", file)), "\n")

# Add the panel interaction helpers to the page. The scale tests also listen
# for console warnings during the initial embed, before the driver starts.
function panel_checks(body, driver, panels; min_checks, log_panels=nothing, height=1400)
    capture = ""
    setup = "window.AOV_PANELS = " * JSON.json(panels) * ";"
    if !isnothing(log_panels)
        setup *= "window.AOV_LOG = " * JSON.json(log_panels) * ";"
        capture = "<script>window.AOV_ERRORS = []; ['error', 'warn'].forEach(k => { const o = console[k]; " *
            "console[k] = function () { window.AOV_ERRORS.push(k + ': ' + [...arguments].map(String).join(' ')); " *
            "return o.apply(console, arguments); }; });</script>"
    end
    helpers = plot_driver("panel_browser.js")
    browser_checks(body * "<script>" * setup * helpers * "</script>", joinpath(@__DIR__, driver),
        "aov-panel-results"; min_checks, before_head=capture, window_size="1400,$height", budget=30000)
end
