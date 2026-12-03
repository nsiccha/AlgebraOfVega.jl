using TestItemRunner
using SelectiveTests

const _HTMXO_NAME_PREFIX = "--name="
const _HTMXO_TAG_PREFIX = "--tag="
const _HTMXO_FILE_PREFIX = "--file="
const _HTMXO_REQUESTED_NAMES = Set(
    arg[length(_HTMXO_NAME_PREFIX) + 1:end]
    for arg in ARGS if startswith(arg, _HTMXO_NAME_PREFIX)
)
const _HTMXO_REQUESTED_TAGS = Set(Symbol(
    arg[length(_HTMXO_TAG_PREFIX) + 1:end]
) for arg in ARGS if startswith(arg, _HTMXO_TAG_PREFIX))
const _HTMXO_REQUESTED_FILES = Set(replace(
    arg[length(_HTMXO_FILE_PREFIX) + 1:end], '\\' => '/'
) for arg in ARGS if startswith(arg, _HTMXO_FILE_PREFIX))
const _HTMXO_LIST_ONLY = "--list" in ARGS
const _HTMXO_PROJECT_ROOT = normpath(joinpath(@__DIR__, ".."))
const _HTMXO_AVAILABLE_NAMES = Set{String}()
const _HTMXO_AVAILABLE_TAGS = Set{Symbol}()
const _HTMXO_AVAILABLE_FILES = Set{String}()

function _htmxo_test_filter(item)
    file = replace(relpath(item.filename, _HTMXO_PROJECT_ROOT), '\\' => '/')
    push!(_HTMXO_AVAILABLE_NAMES, item.name)
    push!(_HTMXO_AVAILABLE_FILES, file)
    union!(_HTMXO_AVAILABLE_TAGS, item.tags)

    (isempty(_HTMXO_REQUESTED_NAMES) || item.name in _HTMXO_REQUESTED_NAMES) &&
        (isempty(_HTMXO_REQUESTED_TAGS) || !isdisjoint(_HTMXO_REQUESTED_TAGS, item.tags)) &&
        (isempty(_HTMXO_REQUESTED_FILES) || file in _HTMXO_REQUESTED_FILES)
end

const _HTMXO_SELECTION = ExactSelection(
    parse_item_keys(ARGS; flag="--htmxo-test");
    root=_HTMXO_PROJECT_ROOT, filter=_htmxo_test_filter,
)
# Record the catalog even when list mode suppresses execution.
@run_package_tests filter=item -> (_HTMXO_SELECTION(item) && !_HTMXO_LIST_ONLY) verbose=true

function _htmxo_require_known(label, requested, available)
    missing = setdiff(requested, available)
    isempty(missing) || error("Unknown $label selection(s): " * join(sort!(string.(collect(missing))), ", "))
end

validate_selection(_HTMXO_SELECTION; require_selected=false)
_htmxo_require_known("name", _HTMXO_REQUESTED_NAMES, _HTMXO_AVAILABLE_NAMES)
_htmxo_require_known("tag", _HTMXO_REQUESTED_TAGS, _HTMXO_AVAILABLE_TAGS)
_htmxo_require_known("file", _HTMXO_REQUESTED_FILES, _HTMXO_AVAILABLE_FILES)

const _HTMXO_EXPLICIT_SELECTION = !isempty(_HTMXO_SELECTION.requested) ||
    !isempty(_HTMXO_REQUESTED_NAMES) || !isempty(_HTMXO_REQUESTED_TAGS) ||
    !isempty(_HTMXO_REQUESTED_FILES)
# Keep the existing empty-intersection catalog behavior; execution must select
# at least one item when any selector was supplied.
validate_selection(_HTMXO_SELECTION;
    require_selected=!_HTMXO_LIST_ONLY && _HTMXO_EXPLICIT_SELECTION)

if _HTMXO_LIST_ONLY
    for key in sort!(collect(_HTMXO_SELECTION.selected))
        println(key)
    end
end
