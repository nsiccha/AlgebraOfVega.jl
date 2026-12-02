"""Check built links, or verify every deployed file against a build manifest."""
import argparse
import hashlib
from html.parser import HTMLParser
import json
from pathlib import Path
import re
import time
from urllib.error import HTTPError, URLError
from urllib.parse import quote, unquote, urljoin, urlsplit
from urllib.request import urlopen


class Page(HTMLParser):
    def __init__(self, source):
        super().__init__()
        self.links, self.ids = [], set()
        self.feed(source)

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        if "id" in attrs:
            self.ids.add(attrs["id"])
        for key in ("href", "src"):
            if attrs.get(key) or (tag == "script" and key == "src" and key in attrs):
                self.links.append((tag, key, attrs[key]))


def local_check(root, base, version_catalogue=None):
    if version_catalogue:
        catalogue_root = version_catalogue.removesuffix("versions.js")
        if (not version_catalogue.startswith("/") or not version_catalogue.endswith("/versions.js")
                or not catalogue_root.endswith("/")
                or not base.startswith(catalogue_root) or base == catalogue_root):
            raise SystemExit("Version catalogue must name versions.js at the explicit deployment root")
    pages = {p.relative_to(root).as_posix(): Page(p.read_text()) for p in root.rglob("*.html")}
    failures = []
    pending = 0
    for name, page in pages.items():
        for tag, key, link in page.links:
            if tag == "script" and key == "src" and not link:
                failures.append(f"{name}: empty script src")
                continue
            if version_catalogue and (tag, key, link) == ("script", "src", version_catalogue):
                pending += 1
                continue
            original = urlsplit(link)
            if original.scheme or original.netloc:
                continue
            target = urlsplit(urljoin(base + name, link))
            path = unquote(target.path)
            if not path.startswith(base):
                failures.append(f"{name}: URL escapes site base: {link}")
                continue
            relative = path[len(base):]
            if not relative or relative.endswith("/"):
                relative += "index.html"
            destination = root / relative
            if not destination.is_file() and not destination.suffix:
                relative += ".html"
                destination = root / relative
            if not destination.is_file():
                failures.append(f"{name}: missing {link}")
            elif target.fragment and relative in pages and unquote(target.fragment) not in pages[relative].ids:
                failures.append(f"{name}: missing anchor {link}")
    if failures:
        raise SystemExit("\n".join(failures))
    if version_catalogue:
        if not pending:
            raise SystemExit("Versioned output has no reference to its version catalogue")
        print(f"Pending deployment dependency: {version_catalogue} ({pending} script references)")
    print(f"Local links: {len(pages)} HTML pages passed")


def write_manifest(root, revision, version_catalogue=None, expected_versions=()):
    files = {p.relative_to(root).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
             for p in sorted(root.rglob("*")) if p.is_file() and p.name != "site-manifest.json"}
    manifest = {"revision": revision, "files": files}
    if version_catalogue:
        manifest["version_catalogue"] = {"path": version_catalogue, "expected": list(expected_versions)}
    (root / "site-manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")
    print(f"Site manifest: {len(files)} files")


def fetch(url):
    with urlopen(url, timeout=30) as response:
        if response.status != 200:
            raise RuntimeError(f"HTTP {response.status}: {url}")
        return response.read()


RETRY_SECONDS = 10


def transient(error):
    """True for a server error or network failure that a later fetch may not repeat."""
    if isinstance(error, HTTPError):
        return error.code >= 500
    return isinstance(error, (URLError, TimeoutError, ConnectionError))


def fetch_until(url, deadline):
    """Fetch `url`, retrying a transient failure every RETRY_SECONDS until `deadline`.

    GitHub Pages can answer 5xx for a few seconds after a deploy while its CDN
    settles. Any other error, such as a 404, fails at once.
    """
    while True:
        try:
            return fetch(url)
        except (URLError, TimeoutError, ConnectionError) as error:
            remaining = deadline - time.monotonic()
            if not transient(error) or remaining <= 0:
                raise SystemExit(f"{url}: {error}")
            print(f"Retrying {url} after {error}", flush=True)
        time.sleep(min(RETRY_SECONDS, remaining))


def check_version_catalogue(url, expected, deadline):
    source = fetch_until(url, deadline).decode("utf-8")
    match = re.fullmatch(r"\s*var\s+DOC_VERSIONS\s*=\s*(\[.*\])\s*;\s*", source, re.S)
    if not match:
        raise SystemExit(f"Invalid version catalogue: {url}")
    try:
        # Documenter emits a JavaScript array with a trailing comma.
        versions = json.loads(re.sub(r",\s*\]$", "]", match[1]))
    except ValueError as error:
        raise SystemExit(f"Invalid version catalogue: {url}: {error}") from error
    if (not isinstance(versions, list) or not versions
            or any(not isinstance(v, str) or not re.fullmatch(r"[A-Za-z0-9._/-]+", v)
                   or v.startswith("/") or any(p in ("", ".", "..") for p in v.split("/"))
                   for v in versions)):
        raise SystemExit(f"Invalid version destinations: {url}")
    if not set(expected).issubset(versions):
        raise SystemExit(f"Stale version catalogue: expected {expected}, found {versions}")
    for version in versions:
        destination = urljoin(url, quote(version, safe="/") + "/")
        if b"<html" not in fetch_until(destination, deadline).lower():
            raise SystemExit(f"Version destination is not HTML: {destination}")
    print(f"Version catalogue: {len(versions)} destinations passed")


def deployed_check(url, revision, wait):
    url = url.rstrip("/") + "/"
    deadline = time.monotonic() + wait
    while True:
        try:
            manifest = json.loads(fetch(url + "site-manifest.json"))
            if manifest["revision"] == revision:
                break
            problem = f"deployed revision is {manifest['revision']}, expected {revision}"
        except (HTTPError, URLError, ValueError) as error:
            problem = str(error)
        if time.monotonic() >= deadline:
            raise SystemExit(problem)
        time.sleep(RETRY_SECONDS)
    for name, digest in manifest["files"].items():
        actual = hashlib.sha256(fetch_until(urljoin(url, name), deadline)).hexdigest()
        if actual != digest:
            raise SystemExit(f"Content mismatch: {name}")
    if catalogue := manifest.get("version_catalogue"):
        check_version_catalogue(urljoin(url, catalogue["path"]), catalogue["expected"], deadline)
    print(f"Deployment: {len(manifest['files'])} pages/assets match revision {revision}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("root", nargs="?", type=Path)
    parser.add_argument("--base", default="/AlgebraOfVega.jl/dev/")
    parser.add_argument("--revision", required=True)
    parser.add_argument("--url")
    parser.add_argument("--wait", type=int, default=0)
    parser.add_argument("--version-catalogue", help="Exact deployment-root versions.js script pending publication")
    parser.add_argument("--expected-version", action="append", default=[])
    args = parser.parse_args()
    if args.root:
        local_check(args.root, args.base, args.version_catalogue)
        write_manifest(args.root, args.revision, args.version_catalogue, args.expected_version)
    if args.url:
        deployed_check(args.url, args.revision, args.wait)
