"""Exercise the strict boundary between rendered assets and deployment metadata."""
import functools
import http.server
import json
from pathlib import Path
import tempfile
import threading
import unittest

import check_site


class SiteChecks(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.site = self.root / "Pkg/dev"
        self.site.mkdir(parents=True)
        (self.site / "plot.js").write_text("console.log('plot');")
        (self.site / "siteinfo.js").write_text('var DOCUMENTER_CURRENT_VERSION = "dev";')
        self.page('<script src="plot.js"></script><script src="siteinfo.js"></script>')

    def page(self, body):
        (self.site / "index.html").write_text(f"<!doctype html><html>{body}</html>")

    def test_standalone_requires_every_asset(self):
        check_site.local_check(self.site, "/")
        for body in ('<script src="/versions.js"></script>', '<script src=""></script>',
                     '<script src="missing.js"></script>'):
            with self.subTest(body=body), self.assertRaises(SystemExit):
                self.page(body)
                check_site.local_check(self.site, "/")

    def test_only_exact_catalogue_script_can_be_pending(self):
        self.page('<script src="/Pkg/versions.js"></script><script src="plot.js"></script>')
        check_site.local_check(self.site, "/Pkg/dev/", "/Pkg/versions.js")
        for body in ('<a href="/Pkg/versions.js">catalogue</a>',
                     '<script src="/other/versions.js"></script>',
                     '<script src="/Pkg/versions.js?old=1"></script>',
                     '<script src="/Pkg/versions.js"></script><script src="missing.js"></script>',
                     '<script src="/Pkg/versions.js"></script><script src="siteinfo-missing.js"></script>'):
            with self.subTest(body=body), self.assertRaises(SystemExit):
                self.page(body)
                check_site.local_check(self.site, "/Pkg/dev/", "/Pkg/versions.js")
        for catalogue in ("/versions.js", "/Pkg/", "/other/versions.js"):
            with self.subTest(catalogue=catalogue), self.assertRaises(SystemExit):
                check_site.local_check(self.site, "/", catalogue)

    def test_deployment_checks_catalogue_and_destinations(self):
        class Quiet(http.server.SimpleHTTPRequestHandler):
            def log_message(self, *args):
                pass

        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), functools.partial(Quiet, directory=self.root))
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        url = f"http://127.0.0.1:{server.server_port}/Pkg/dev/"
        catalogue = self.root / "Pkg/versions.js"
        self.page('<script src="/Pkg/versions.js"></script><script src="plot.js"></script>')
        check_site.local_check(self.site, "/Pkg/dev/", "/Pkg/versions.js")
        check_site.write_manifest(self.site, "candidate", "/Pkg/versions.js", ["dev"])
        manifest = json.loads((self.site / "site-manifest.json").read_text())
        self.assertEqual(manifest["version_catalogue"]["expected"], ["dev"])
        try:
            catalogue.write_text('var DOC_VERSIONS = [\n  "dev",\n];\n')
            check_site.deployed_check(url, "candidate", 0)
            for source in ('<!doctype html><html>fallback</html>',
                           'var DOC_VERSIONS = ["stable"];',
                           'var DOC_VERSIONS = ["dev", "missing"];',
                           'var DOC_VERSIONS = ["dev", "../outside"];'):
                with self.subTest(source=source), self.assertRaises(SystemExit):
                    catalogue.write_text(source)
                    check_site.deployed_check(url, "candidate", 0)
            catalogue.unlink()
            with self.assertRaises(SystemExit):
                check_site.deployed_check(url, "candidate", 0)
            catalogue.write_text('var DOC_VERSIONS = ["dev"];')
            (self.site / "plot.js").write_text("changed")
            with self.assertRaisesRegex(SystemExit, "Content mismatch: plot.js"):
                check_site.deployed_check(url, "candidate", 0)
        finally:
            server.shutdown()
            server.server_close()
            thread.join()


if __name__ == "__main__":
    unittest.main()
