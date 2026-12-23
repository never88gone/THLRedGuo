from pathlib import Path
import tempfile
import unittest
from unittest.mock import MagicMock, patch

import fetch_official_source as fetch
from prepare_official_source import TOKENS
from source_manifest import digest


class FetchTests(unittest.TestCase):
    def setUp(self):
        self.template = ('const meta={id:"hongguo"};\nconst builtInConfiguration={id:"'
                         + TOKENS['id'] + '",material:"' + TOKENS['material'] + '"};').encode()

    def test_pinned_template_and_configured_copy(self):
        fetch.check_template(self.template, digest(self.template))
        for data in [self.template.replace(TOKENS['id'].encode(), b'example'),
                     self.template.replace(b'hongguo', b'other'), b'']:
            with self.subTest(length=len(data)), self.assertRaises(ValueError):
                fetch.check_template(data, digest(data))

    def test_wrong_hash_and_non_https(self):
        with self.assertRaises(ValueError):
            fetch.check_template(self.template, digest(b'other'))
        for url in ('file:///tmp/source', 'http://example.org', 'https://user@host'):
            with self.assertRaises(ValueError):
                fetch.download(url, digest(self.template))

    def test_download_and_install(self):
        response = MagicMock()
        response.status = 200
        response.read.return_value = self.template
        with patch.object(fetch, 'build_opener') as opener:
            opener.return_value.open.return_value.__enter__.return_value = response
            data = fetch.download('https://example.org/template', digest(self.template))
            response.status = 206
            with self.assertRaises(ValueError):
                fetch.download('https://example.org/template', digest(self.template))
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / 'assets/sources/hongguo.js'
            fetch.install(data, path)
            with self.assertRaises(FileExistsError):
                fetch.install(b'other', path)
            self.assertEqual(path.read_bytes(), self.template)

    def test_release_guard_rejects_prepared_or_duplicate_templates(self):
        from check_release_source import verify_package
        from zipfile import ZipFile
        with tempfile.TemporaryDirectory() as directory:
            package = Path(directory) / 'app.ipa'
            with ZipFile(package, 'w') as archive:
                archive.writestr('Payload/App.app/hongguo.js', self.template)
            verify_package(package, digest(self.template))
            with ZipFile(package, 'a') as archive:
                archive.writestr('Payload/App.app/other/hongguo.js', self.template)
            with self.assertRaises(ValueError):
                verify_package(package, digest(self.template))
            data = self.template.replace(TOKENS['material'].encode(), b'synthetic')
            with ZipFile(package, 'w') as archive:
                archive.writestr('Payload/App.app/hongguo.js', data)
            with self.assertRaises(ValueError):
                verify_package(package, digest(data))
