import argparse
import hashlib
import os
import re
import time
from pathlib import Path
from urllib.parse import urlsplit
from urllib.request import HTTPRedirectHandler, Request, build_opener

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / 'assets/sources/hongguo.js'
TOKENS = {
    'id': '__THL_HONGGUO_SIGNING_ID_BASE64__',
    'material': '__THL_HONGGUO_SIGNING_MATERIAL_BASE64__',
}

PIN = Path(__file__).with_name('official-source.sha256')
MAX_SIZE = 2 * 1024 * 1024


class NoRedirects(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def check_template(data, checksum):
    if not re.fullmatch('[0-9a-f]{64}', checksum) or hashlib.sha256(data).hexdigest() != checksum:
        raise ValueError('Source integrity check failed')
    template = data.decode('utf-8')
    declaration = 'const builtInConfiguration={id:"' + TOKENS['id'] + '",material:"' + TOKENS['material'] + '"};'
    if (not re.search(r'id:\s*"hongguo"', template[:2000])
            or declaration not in template or template.count("const builtInConfiguration") != 1
            or any(template.count(value) != 1 for value in TOKENS.values())):
        raise ValueError('Expected the unsigned official template')


def verify_pinned(data):
    check_template(data, PIN.read_text(encoding='ascii').strip())


def harmony_module(data):
    if b'export default spider;' in data:
        return data
    return data.rstrip() + b'\n\nexport { spider };\nexport default spider;\n'


def download(url, checksum):
    parts = urlsplit(url)
    if (parts.scheme != 'https' or not parts.hostname or parts.username is not None
            or parts.password is not None or parts.fragment):
        raise ValueError('Source URL must use HTTPS')
    request = Request(url, headers={'User-Agent': 'THLRedGuo-Build/1.0', 'Cache-Control': 'no-cache', 'Accept-Encoding': 'identity'})
    opener = build_opener(NoRedirects)
    for attempt in range(3):
        try:
            with opener.open(request, timeout=30) as response:
                if response.status != 200:
                    raise ValueError('Unexpected source response')
                data = response.read(MAX_SIZE + 1)
            break
        except OSError:
            if attempt == 2:
                raise
            time.sleep(2 ** attempt)
    if len(data) > MAX_SIZE:
        raise ValueError('Unexpected source size')
    check_template(data, checksum)
    return data


def install(data, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    if destination.is_symlink() or destination.exists():
        raise FileExistsError('Refusing to overwrite a local source')
    with destination.open('xb') as output:
        output.write(data)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('action', choices=['fetch', 'verify', 'clean'])
    options = parser.parse_args()
    if options.action == 'clean':
        if os.environ.get('GITHUB_ACTIONS') != 'true':
            raise SystemExit('Cleanup is restricted to the Actions workspace')
        SOURCE.unlink(missing_ok=True)
        return
    try:
        checksum = PIN.read_text(encoding='ascii').strip()
        if options.action == 'fetch':
            install(download(os.environ['HONGGUO_SOURCE_URL'], checksum), SOURCE)
        check_template(SOURCE.read_bytes(), checksum)
        print('Verified unsigned source SHA-256:', checksum)
    except (KeyError, OSError, ValueError) as error:
        raise SystemExit('Source verification failed: ' + type(error).__name__) from None


if __name__ == '__main__':
    main()
