using TestItemRunner

# Continuous colour bars render at full colormap opacity (`gradientOpacity=1`,
# matching Makie/AlgebraOfGraphics' `Colorbar`) and legend titles are never
# silently truncated (`titleLimit=0`, matching `labelLimit=0`). Before this
# change, Vega-Lite inherited the first layer's opacity (`0.65` on translucent
# `Lines` beneath `Scatter`, or `0.7` on a plain `Scatter`) onto the gradient
# bar and clipped legend titles at Vega's 180 px default `titleLimit` (snag
# `continuous-colou-6ebf7c55`, design `14h801u`).
@testsnippet AoVLegendGradientTitleFixtures begin
    using AlgebraOfVega, JSON
    import AlgebraOfGraphics

    pts = (;
        id=["s1", "s2", "s3", "s4", "s5"],
        lo=[120.0, 300.0, 600.0, 800.0, 450.0],
        lo50=[180.0, 420.0, 780.0, 1100.0, 700.0],
        med=[220.0, 500.0, 950.0, 1400.0, 880.0],
        hi50=[270.0, 600.0, 1120.0, 1700.0, 1050.0],
        hi=[340.0, 750.0, 1400.0, 2200.0, 1500.0],
        y=[-0.05, -0.25, -0.58, -0.68, -0.47],
        val=[15.0, 45.0, 75.0, 100.0, NaN],
        grp=["Group A", "Group B", "Group A", "Group B", "Group A"],
        panel=["P1", "P1", "P2", "P2", "P2"],
    )
    function segs(lo_col, hi_col)
        (;
            id=vcat(pts.id, pts.id),
            x=vcat(getproperty(pts, lo_col), getproperty(pts, hi_col)),
            y=vcat(pts.y, pts.y),
            val=vcat(pts.val, pts.val),
            grp=vcat(pts.grp, pts.grp),
            panel=vcat(pts.panel, pts.panel),
        )
    end
    ramp = scales(Color=(; colormap=["#84b9f3", "#338ced", "#1757ac"], colorrange=(0.0, 100.0), nan_color="#8c8c8c"))
    long_title = "Measured concentration fraction at baseline (%)"
    very_long_title = "Measured concentration fraction at initial screening visit (%)"
    layered_cont(title=long_title) =
        (data(segs(:lo, :hi)) * mapping(:x => "Exposure", :y => "Response"; group=:id, color=:val => title) * visual(Lines; linewidth=1.5, opacity=0.65) +
         data(segs(:lo50, :hi50)) * mapping(:x => "Exposure", :y => "Response"; group=:id, color=:val => title) * visual(Lines; linewidth=4.0, opacity=0.65) +
         data(pts) * mapping(:med => "Exposure", :y => "Response"; color=:val => title) * visual(Scatter; markersize=7)) *
        config(height=200, scales=ramp)
    layered_cat(title=long_title) =
        (data(segs(:lo, :hi)) * mapping(:x => "Exposure", :y => "Response"; group=:id, color=:grp => title) * visual(Lines; linewidth=1.5, opacity=0.65) +
         data(segs(:lo50, :hi50)) * mapping(:x => "Exposure", :y => "Response"; group=:id, color=:grp => title) * visual(Lines; linewidth=4.0, opacity=0.65) +
         data(pts) * mapping(:med => "Exposure", :y => "Response"; color=:grp => title) * visual(Scatter; markersize=7)) *
        config(height=200)
end

@testitem "to_vegalite defaults gradientOpacity=1 and titleLimit=0 and respects overrides" setup=[AoVLegendGradientTitleFixtures] tags=[:translation, :regression] begin
    single = data(pts) * mapping(:med, :y; color=:val => long_title) * visual(Scatter) * config(scales=ramp)
    faceted = data(pts) * mapping(:med, :y; color=:val => long_title, col=:panel) * visual(Scatter) * config(scales=ramp)
    stacked = vconcat(single, data(pts) * mapping(:med, :y) * visual(Lines))

    for spec in (single, layered_cont(), layered_cat(), faceted, stacked)
        vl = to_vegalite(spec)
        leg = vl["config"]["legend"]
        @test leg["gradientOpacity"] == 1
        @test leg["titleLimit"] == 0
        @test leg["labelLimit"] == 0
    end
    # Channel-picker lowering keeps the defaults too.
    remapped = to_vegalite(single; auto_remap=(; dims=["grp" => "Group"], pinned=:detail))
    @test remapped["config"]["legend"]["gradientOpacity"] == 1
    @test remapped["config"]["legend"]["titleLimit"] == 0

    # Authored config(config=(; legend=…)) overrides win key by key without losing siblings.
    over_cfg = to_vegalite(layered_cont() * config(config=(; legend=(; gradientOpacity=0.4, titleLimit=120))))
    @test over_cfg["config"]["legend"]["gradientOpacity"] == 0.4
    @test over_cfg["config"]["legend"]["titleLimit"] == 120
    @test over_cfg["config"]["legend"]["labelLimit"] == 0
    @test over_cfg["config"]["legend"]["titleFontSize"] == 12

    # Per-encoding legend overrides stay intact.
    over_enc = to_vegalite(layered_cont() * config(encoding=(; color=(; legend=(; gradientOpacity=0.4, titleLimit=100)))))
    @test all(l -> l["encoding"]["color"]["legend"]["gradientOpacity"] == 0.4 &&
                   l["encoding"]["color"]["legend"]["titleLimit"] == 100, over_enc["layer"])

    # Raw Vega-Lite Dicts are not modified.
    raw = Dict{String,Any}("mark" => "point", "encoding" => Dict{String,Any}(
        "color" => Dict{String,Any}("field" => "val", "type" => "quantitative")))
    @test !haskey(to_vegalite(raw), "config")

    # Categorical symbol legends stay on `_apply_legend_swatches!` (0uvo5tt):
    # layered Lines(0.65) + Scatter already raises symbolOpacity to 1.0
    # (interactive) / 0.7 (non-interactive); single translucent layers keep theirs.
    vl_cat_int = to_vegalite(layered_cat(); interactive=true)
    @test all(l -> l["encoding"]["color"]["legend"]["symbolOpacity"] == 1.0, vl_cat_int["layer"])
    vl_cat_static = to_vegalite(layered_cat(); interactive=false)
    @test all(l -> l["encoding"]["color"]["legend"]["symbolOpacity"] == 0.7, vl_cat_static["layer"])
    single_cat = to_vegalite(data(pts) * mapping(:med, :y; color=:grp) * visual(Scatter; alpha=0.3))
    @test !haskey(single_cat["encoding"]["color"], "legend")
    @test !haskey(single_cat["config"]["legend"], "symbolOpacity")

    # Bare to_html carries both defaults into its embedded spec.
    frag = to_html(layered_cont(); source=:inline)
    @test occursin("\"gradientOpacity\":1", frag)
    @test occursin("\"titleLimit\":0", frag)
end

@testitem "vsave draws full-opacity gradient and untruncated legend title" setup=[AoVLegendGradientTitleFixtures] tags=[:static, :vsave, :regression] begin
    tool = get(ENV, "AOV_VL_CONVERT", something(Sys.which("vl-convert"), ""))
    if isempty(tool)
        @test_skip "the vl-convert CLI is not installed"
    else
        mktempdir(prefix="kb-legend-gradient-title-") do dir
            fixed = vsave(layered_cont() * config(width=240), joinpath(dir, "fixed.svg"))
            control = vsave(layered_cont() * config(width=240, config=(; legend=(; gradientOpacity=0.65, titleLimit=180))),
                joinpath(dir, "control.svg"))
            fixed_svg = read(fixed, String)
            ctrl_svg = read(control, String)

            # Full title shown without ellipsis; positive control truncates it.
            @test occursin(">" * long_title * "<", fixed_svg)
            @test !occursin("…", fixed_svg)
            @test !occursin(">" * long_title * "<", ctrl_svg)
            @test occursin("…", ctrl_svg)

            # Gradient rect is opaque by default; positive control carries opacity="0.65".
            grad_rect(svg) = match(r"<g[^>]*class=\"mark-rect role-legend-gradient\"[^>]*>.*?</g>", svg)
            gm_fixed = grad_rect(fixed_svg)
            gm_ctrl = grad_rect(ctrl_svg)
            @test !isnothing(gm_fixed) && !isnothing(gm_ctrl)
            @test !occursin("opacity=\"0.65\"", gm_fixed.match) && !occursin("opacity=\"0.7\"", gm_fixed.match)
            @test occursin("opacity=\"0.65\"", gm_ctrl.match)
        end
    end
end

@testitem "continuous gradient opacity, untruncated titles, and narrow-frame legend title wrap in Chrome" setup=[AoVLegendGradientTitleFixtures] tags=[:regression, :browser] begin
    chrome = something(Sys.which("google-chrome"), Sys.which("chromium"), "")
    if isempty(chrome)
        @test_skip "headless Chrome is not installed"
    else
        html(x) = sprint(show, MIME"text/html"(), x)
        med_title = "Positive fraction at baseline (%)"
        single_scatter = data(pts) * mapping(:med => "Exposure", :y => "Response"; color=:val => long_title) *
            visual(Scatter) * config(width=220, height=180, scales=ramp)
        single_line = data(segs(:lo, :hi)) * mapping(:x => "Exposure", :y => "Response"; group=:id, color=:val => long_title) *
            visual(Lines; opacity=0.4) * config(width=220, height=180, scales=ramp)
        fixed_layered = layered_cont(long_title) * config(width=220)
        ctrl_opacity = fixed_layered * config(config=(; legend=(; gradientOpacity=0.65, titleLimit=180)))
        enc_override = fixed_layered * config(encoding=(; color=(; legend=(; gradientOpacity=0.4, titleLimit=100))))
        cat_long = layered_cat(long_title) * config(width=220)

        # Narrow-frame responsive specs (fit_width=true via _embed_spec).
        side_long = layered_cont(very_long_title) * config(height=150)
        authored_right = layered_cont(med_title) * config(height=150, config=(; legend=(; orient="right")))
        authored_left = layered_cont(med_title) * config(height=150, config=(; legend=(; orient="left")))
        authored_bottom = layered_cont(very_long_title) * config(height=150, config=(; legend=(; orient="bottom")))
        unbreakable = layered_cont("Supercalifragilisticexpialidocious_concentration_metric") * config(height=150)
        authored_lines = layered_cont(long_title) * config(height=150,
            config=(; legend=(; orient="right")),
            encoding=(; color=(; legend=(; title=["Measured concentration fraction", "at initial screening visit"]))))

        specs = Dict(
            "layered" => AlgebraOfVega._embed_spec(fixed_layered; fit_width=false),
            "ctrl_opacity" => AlgebraOfVega._embed_spec(ctrl_opacity; fit_width=false),
            "enc_override" => AlgebraOfVega._embed_spec(enc_override; fit_width=false),
            "single_scatter" => AlgebraOfVega._embed_spec(single_scatter; fit_width=false),
            "single_line" => AlgebraOfVega._embed_spec(single_line; fit_width=false),
            "cat_long" => AlgebraOfVega._embed_spec(cat_long; fit_width=false),
            "side_long" => AlgebraOfVega._embed_spec(side_long),
            "authored_right" => AlgebraOfVega._embed_spec(authored_right),
            "authored_left" => AlgebraOfVega._embed_spec(authored_left),
            "authored_bottom" => AlgebraOfVega._embed_spec(authored_bottom),
            "unbreakable" => AlgebraOfVega._embed_spec(unbreakable),
            "authored_lines" => AlgebraOfVega._embed_spec(authored_lines),
        )
        fixture = replace(JSON.json(specs), "</" => "<\\/")
        texts = replace(JSON.json((; long_title, very_long_title, med_title)), "</" => "<\\/")
        head = join(html(n) for n in vega_head(; source=:inline))
        driver = read(joinpath(@__DIR__, "legend_gradient_title.js"), String)
        body = "<style>body{margin:0;font:16px sans-serif;background:#fff;color:#111}</style>" *
            "<div id='fixed-host'></div>" *
            "<div id='narrow-col' style='width:281px'><figure style='margin:0'>" *
            html(vdraw(side_long; id="narrow")) * "</figure></div>" *
            "<script>window.AOV_LGT_SPECS=" * fixture * ";window.AOV_LGT_TEXTS=" * texts * ";</script>"
        mktempdir(prefix="kb-legend-gradient-title-") do dir
            write(joinpath(dir, "page.html"), "<!doctype html><meta charset='utf-8'>" * head *
                "<body>" * body * "<script>" * driver * "</script></body>")
            output = read(pipeline(`$chrome --headless=new --no-sandbox --disable-gpu
                --user-data-dir=$(joinpath(dir, "profile")) --window-size=1200,1600
                --virtual-time-budget=30000 --dump-dom $("file://" * joinpath(dir, "page.html"))`,
                stderr=joinpath(dir, "chrome.log")), String)
            result = match(r"<pre id=\"aov-lgt-results\">([^<]*)</pre>", output)
            @test !isnothing(result)
            if !isnothing(result)
                report = JSON.parse(replace(result[1], "&quot;" => "\"", "&lt;" => "<",
                    "&gt;" => ">", "&amp;" => "&"))
                @test report["checks"] >= 50
                @test isempty(report["failures"])
                @info "legend gradient + title browser checks" checks=report["checks"]
                isempty(report["failures"]) || println(JSON.json(report["failures"]))
            end
        end
    end
end
