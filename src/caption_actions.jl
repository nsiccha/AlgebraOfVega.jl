# Caption-row share/download actions.
#
# - the copied link is resolved to an ABSOLUTE URL against `window.location`
#   (correct under the production `/p/<Slug>/` reverse-proxy prefix);
# - `force=` / `plot_height=` params are stripped before copying;
# - the summary `🔗` button stops propagation so it never toggles an
#   enclosing `<details>`.

"""
    clean_share_url(url) -> String

Strip `force=` and `plot_height=` query parameters from a shareable card URL,
dropping an empty query. Preserve the path, other parameters and URL fragment.
Accept absolute and relative URLs. Pure string function.
"""
function clean_share_url(url::AbstractString)
    address = split(url, '#'; limit=2)
    path_query = split(first(address), '?'; limit=2)
    length(path_query) == 1 && return String(url)
    parameters = split(path_query[2], '&'; keepempty=true)
    filter!(p -> !(startswith(p, "force=") || startswith(p, "plot_height=")), parameters)
    query = join(parameters, '&')
    fragment = length(address) == 2 ? "#" * address[2] : ""
    path_query[1] * (isempty(query) ? "" : "?" * query) * fragment
end

# --- The accessible names of a figure's controls ---
#
# A page of several figures shows the same row of controls on each ("⬇ Export",
# "Show intervals", …), so a screen reader that lists the page's buttons, or
# reads the one a keyboard reaches, could not tell which figure each acts on
# (snag `aov-figure-chrom-1490d03d`, WCAG 2.4.6 and 4.1.2). Each control AoV
# draws for a figure is named "<its words>: <the figure's name>", the words
# without the symbols that decorate them, so "⬇ Export ▾" reads "Export:
# Weekly cases" and not "down arrow Export". The figure's name is its caption's
# title (`with_plot_caption`). The runtime names the controls it adds the same
# way, from the figure's `data-aov-name`. LOCKSTEP: `_controlWords`,
# `_controlLabel` and `_nameControl` in vendor/aov-runtime.js.

# Decoration around a control's words: spaces, symbols (Unicode category S:
# arrows, triangles, emoji) and the joiners and variation selectors of emoji.
_control_decoration(c::Char) = isspace(c) || c in ('︎', '️', '‍') ||
    startswith(Base.Unicode.category_abbrev(c), 'S')

# A control's words without their decoration: "⬇ Export" → "Export". Words
# that are nothing but symbols ("🔗") stay as they are.
function _control_words(word::AbstractString)
    words = strip(_control_decoration, word)
    isempty(words) ? String(word) : String(words)
end

# The accessible name of a control showing `word` in a figure named `name`, or
# `nothing` when that is just its own text (no decoration, no figure name).
function _control_label(word::AbstractString, name::Union{Nothing,AbstractString})
    words = _control_words(word)
    if !isnothing(name) && !all(isspace, name)
        words * ": " * strip(name)
    else
        words == word ? nothing : words
    end
end

# The control's `aria-label` as keyword attributes, none when it would only
# repeat the control's text.
_control_aria(word::AbstractString, name) = let label = _control_label(word, name)
    isnothing(label) ? (;) : (; aria_label=label)
end

"""
    caption_action_inject(rv, action_js) -> Node

Post-hoc caption-action injector: wraps the already-rendered `rv` in an
`h.div` plus a self-removing `<script>` that finds (or creates) the
`.caption-actions` span inside the enclosing `figure.captioned` and runs
`action_js` with it bound as `acts`.

`action_js` is a plain JS string with values already interpolated; it runs
inside `(function(acts){ … })(acts)`, so an early `return` in it exits only
the action while the `sc.remove()` cleanup still runs.
"""
function caption_action_inject(rv, action_js::AbstractString)
    h.div(rv, _inline_script("""
        (function(){
            var sc = document.currentScript;
            var fig = sc.closest('figure.captioned') || sc.parentElement;
            var acts = fig && fig.querySelector('.caption-actions');
            if (!acts) {
                var header = fig && fig.querySelector('.caption-header');
                if (!header) return;
                acts = document.createElement('span');
                acts.className = 'caption-actions';
                header.appendChild(acts);
            }
            (function(acts){ $(action_js) })(acts);
            sc.remove();
        })();
    """))
end

# The Share-button action element, as `action_js` for `caption_action_inject`.
function _share_button_action_js(url::AbstractString, label::AbstractString, texts::PlotTexts)
    clean = _vl_json(clean_share_url(url))
    lab = _vl_json(label)
    copied = _vl_json(texts.copied)
    """
        var btn = document.createElement('button');
        btn.className = 'outline caption-action';
        btn.type = 'button';
        btn.textContent = $(lab);
        btn.dataset.url = $(clean);
        btn.addEventListener('click', function(){
            var full = new URL(this.dataset.url, window.location.href).href;
            navigator.clipboard.writeText(full).then(function(){
                btn.textContent=$(copied);
                setTimeout(function(){btn.textContent=$(lab)},1500);
            });
        });
        acts.appendChild(btn);
    """
end

"""
    caption_share_button(url; texts=plot_texts(), label=texts.share) -> Node

A first-class caption-row Share button: copies the absolute card URL (see
[`clean_share_url`](@ref)) to the clipboard and flashes `texts.copied`
("Copied!"). For use directly in a caption `actions` row (e.g.
`with_plot_caption(...; share_url=...)`, which wires this for you). `texts` is
a [`PlotTexts`](@ref) (`plot_texts(:de)` for German).
"""
caption_share_button(url::AbstractString; texts::PlotTexts=_EN_PLOT_TEXTS,
                     label::AbstractString=texts.share) =
    _caption_share_button(url, texts, label, nothing)

# The Share button of the figure named `name` (`with_plot_caption`), which
# names it after that figure.
function _caption_share_button(url::AbstractString, texts::PlotTexts, label::AbstractString,
                               name::Union{Nothing,AbstractString})
    clean = clean_share_url(url)
    lab = _vl_json(label)
    copied = _vl_json(texts.copied)
    # An inline `onclick` looks names up on the element, its form and the
    # document before the window, so a bare `URL` is the string `document.URL`
    # and `new URL(...)` threw "URL is not a constructor" (snag
    # `caption-share-ur-6256f7c2`). Hence `window.URL`.
    h.button(label;
        type="button", class="outline caption-action", _control_aria(label, name)...,
        data_url=clean,
        onclick="var b=this;var full=new window.URL(b.dataset.url,window.location.href).href;" *
                "navigator.clipboard.writeText(full).then(function(){b.textContent=$(copied);" *
                "setTimeout(function(){b.textContent=$(lab)},1500);});")
end

"""
    with_caption_share(rv, url; texts=plot_texts(), label=texts.share) -> Node

Wrap the already-rendered `rv` so a Share button is injected into its
caption-actions row (via [`caption_action_inject`](@ref)). Same clipboard
semantics as [`caption_share_button`](@ref); use this form when the figure
was rendered elsewhere and only needs the button added afterwards.
"""
with_caption_share(rv, url::AbstractString; texts::PlotTexts=_EN_PLOT_TEXTS,
                   label::AbstractString=texts.share) =
    caption_action_inject(rv, _share_button_action_js(url, label, texts))

"""
    with_caption_download(rv, url, label, filename) -> Node

Wrap the already-rendered `rv` so an `<a download>` link is injected into
its caption-actions row (via [`caption_action_inject`](@ref)). Unlike the
share helpers the `url` is used verbatim (no param stripping).
"""
function with_caption_download(rv, url::AbstractString, label::AbstractString, filename::AbstractString)
    u, lab, fn = _vl_json(url), _vl_json(label), _vl_json(filename)
    caption_action_inject(rv, """
        var a = document.createElement('a');
        a.className = 'outline caption-action';
        a.setAttribute('role', 'button');
        a.textContent = $(lab);
        a.href = $(u);
        a.setAttribute('download', $(fn));
        acts.appendChild(a);
    """)
end

"""
    summary_share_button(url; texts=plot_texts()) -> Node

A `🔗` share button for a `<summary>` line (e.g. a lazy `<details>` summary):
copies the absolute URL (see [`clean_share_url`](@ref)) and flashes `✓`.
`stopPropagation` keeps the click from toggling the enclosing `<details>`.
Unlike [`with_caption_share`](@ref) this needs no `figure.captioned` — it is
the summary-shaped sibling for bare summaries. Its tooltip and accessible
name are `texts.copy_link_hint` and `texts.copy_link`.
"""
function summary_share_button(url::AbstractString; texts::PlotTexts=_EN_PLOT_TEXTS)
    h.span(; class="lazy-share")(
        " ",
        h.button("🔗"; type="button", class="btn-tiny secondary outline",
            title=texts.copy_link_hint, aria_label=texts.copy_link,
            data_url=clean_share_url(url)),
        _inline_script("""
            (function(){
                var sc=document.currentScript, btn=sc.previousElementSibling;
                btn.addEventListener('click', function(e){
                    e.preventDefault(); e.stopPropagation();
                    var full=new URL(btn.dataset.url, window.location.href).href;
                    navigator.clipboard.writeText(full).then(function(){
                        btn.textContent='✓';
                        setTimeout(function(){btn.textContent='🔗'}, 1500);
                    });
                });
                sc.remove();
            })();
        """),
    )
end
