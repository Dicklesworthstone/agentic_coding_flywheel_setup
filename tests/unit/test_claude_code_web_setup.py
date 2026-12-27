"""Real entrypoint tests with controlled downloads, not live-cloud evidence.

A failed case keeps its scratch directory for inspection.
"""
import fcntl
import hashlib
import importlib.util
import io
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import signal
import stat
import struct
import subprocess
import sys
import tarfile
import tempfile
import time
import unittest
from unittest import mock
import warnings
import zipfile
from contextlib import contextmanager
from email.message import Message
from email.policy import HTTP
from urllib.response import addinfourl

from test_update_deployment import RemovesPassedCases

ROOT = Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/claude-code-web-setup.sh"
MANIFEST_URL = "https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/cloud-mirror.json"
publisher_spec = importlib.util.spec_from_file_location("cloud_publisher", ROOT / "scripts/cloud-mirror-publish.py")
publisher = importlib.util.module_from_spec(publisher_spec)
publisher_spec.loader.exec_module(publisher)


def parse_json_report(text):
    try:
        return json.loads(text)
    except json.JSONDecodeError as error:
        raise AssertionError(f'Malformed setup/publisher report: {text!r}') from error


def validate_header_value(value):
    if '\r' in value or '\n' in value:
        raise ValueError('HTTP header values must not contain CR or LF')
    return value


class MirrorPublisher(RemovesPassedCases):
    def setUp(self):
        self.stage = self.case_folder("acfs-publisher-test-")
        self.redirect_responses = []

    def redirect_response(self, request, responses, calls):
        # Exercise urllib's real redirect/error processors, replacing only
        # network transports. No public request or TLS-success claim here.
        url = request.full_url
        calls.append(url)
        self.assertIn(url, responses, "Unexpected network request")
        self.assertEqual(request.get_header('User-agent'),
                         'acfs (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)')
        self.assertEqual(request.timeout, 120)
        code, location, body = responses[url]
        # HTTP policy rejects embedded line breaks rather than permitting
        # a fixture to construct an invalid/injected response header.
        headers = Message(policy=HTTP)
        if location is not None:
            headers['Location'] = validate_header_value(location)
        response = addinfourl(io.BytesIO(body), headers, url, code)
        response.msg = 'Controlled response'
        self.redirect_responses.append(response)
        return response

    def test_fetch_rejects_plaintext_hop_even_when_chain_ends_in_https(self):
        origin = 'https://release.invalid/start'
        secure = 'https://release.invalid/next'
        plain = 'http://mirror.invalid/plaintext'
        final = 'https://cdn.invalid/archive'
        for code in (301, 302, 303, 307, 308):
            with self.subTest(code=code):
                calls = []
                responses = {origin: (code, secure, b''), secure: (code, plain, b''),
                             plain: (code, final, b''), final: (200, None, b'release fixture bytes')}
                def transport(handler, request, responses=responses, calls=calls):
                    return self.redirect_response(request, responses, calls)

                with mock.patch.object(publisher.urllib.request, '_opener', None), \
                        mock.patch.object(publisher.urllib.request.HTTPSHandler, 'https_open', transport), \
                        mock.patch.object(publisher.urllib.request.HTTPHandler, 'http_open', transport):
                    with self.assertRaisesRegex(ValueError, 'HTTPS required'):
                        publisher.fetch(origin)
                self.assertEqual(calls, [origin, secure], 'Reject the downgrade before sending plaintext')
                self.assertTrue(all(response.closed for response in self.redirect_responses))

    def test_fetch_preserves_secure_absolute_relative_and_scheme_relative_redirects(self):
        origin = 'https://release.invalid/start'
        for code in (301, 302, 303, 307, 308):
            for location, final in (('https://cdn.invalid/archive', 'https://cdn.invalid/archive'),
                                    ('/archive', 'https://release.invalid/archive'),
                                    ('//cdn.invalid/archive', 'https://cdn.invalid/archive')):
                with self.subTest(code=code, location=location):
                    calls = []
                    payload = b'release fixture bytes'
                    responses = {origin: (code, location, b''), final: (200, None, payload)}
                    def transport(handler, request, responses=responses, calls=calls):
                        return self.redirect_response(request, responses, calls)

                    with mock.patch.object(publisher.urllib.request, '_opener', None), \
                            mock.patch.object(publisher.urllib.request.HTTPSHandler, 'https_open', transport), \
                            mock.patch.object(publisher.urllib.request.HTTPHandler, 'http_open', transport):
                        self.assertEqual(publisher.fetch(origin), payload)
                    self.assertEqual(calls, [origin, final])
                    self.assertTrue(all(response.closed for response in self.redirect_responses))

    def tar(self, names):
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w:gz") as archive:
            for name in names:
                info = tarfile.TarInfo(name)
                info.size = 3
                archive.addfile(info, io.BytesIO(b"bin"))
        return out.getvalue()

    def release(self, tool="bv", checksums=True, signature=False):
        _, pattern, bins, _ = publisher.TOOLS[tool]
        name = pattern.format(v="1.2.3")
        data = self.tar(bins)
        work = self.stage / tool / "v1.2.3"
        work.mkdir(parents=True)
        payloads = {name: data}
        if checksums:
            payloads[name + ".sha256"] = (publisher.digest(data) + "  " + name + "\n").encode()
        if signature:
            payloads[name + ".minisig"] = b"invalid signature"
        for filename, content in payloads.items():
            (work / filename).write_bytes(content)
        return {"tag_name": "v1.2.3", "assets": [
            {"name": filename, "digest": "sha256:" + publisher.digest(content),
             "browser_download_url": "https://upstream.invalid/" + filename}
            for filename, content in payloads.items()]}

    def prepare(self, release, tool="bv", signature_error=False):
        def run(*args):
            if args[0] == "gh":
                return json.dumps(release)
            if args[0] == "minisign" and signature_error:
                raise subprocess.CalledProcessError(1, args)
            self.fail("Unexpected external command: " + repr(args))
        with mock.patch.object(publisher, "run", side_effect=run), mock.patch.object(publisher, "fetch", side_effect=AssertionError("Unexpected network")):
            return publisher.prepare(tool, self.stage)

    def test_normalized_bundle_is_reproducible(self):
        files = {"bin/br": b"executable", "share/ubs/modules/data.json": b"{}"}
        first = publisher.bundle(files)
        self.assertEqual(first, publisher.bundle(dict(reversed(list(files.items())))))
        with tarfile.open(fileobj=io.BytesIO(first), mode="r:gz") as archive:
            self.assertEqual(archive.getmember("bin/br").mode, 0o755)
            self.assertEqual(archive.getmember("share/ubs/modules/data.json").mode, 0o644)

    def test_duplicate_tar_and_zip_members_rejected(self):
        with self.assertRaisesRegex(ValueError, "Duplicate upstream"):
            publisher.archive_files(self.tar(["bin/br", "bin/br"]), "br.tar.gz")
        out = io.BytesIO()
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", UserWarning)
            with zipfile.ZipFile(out, "w") as archive:
                archive.writestr("br", b"one")
                archive.writestr("br", b"two")
        with self.assertRaisesRegex(ValueError, "Duplicate upstream"):
            publisher.archive_files(out.getvalue(), "br.zip")

    def test_oversized_archive_rejected_before_reading_body(self):
        info = tarfile.TarInfo("large")
        info.size = 1024 * 1024 * 1024 + 1
        with self.assertRaisesRegex(ValueError, "beyond 1 GiB"):
            publisher.archive_files(info.tobuf(), "large.tar.gz")

    def zip_release(self, mode, create_system=3):
        name = publisher.TOOLS['ast-grep'][1]
        payload = b'regular executable bytes'
        out = io.BytesIO()
        with zipfile.ZipFile(out, 'w') as archive:
            info = zipfile.ZipInfo('ast-grep')
            info.create_system = create_system
            info.external_attr = (mode | 0o755) << 16 if create_system == 3 else 0x20
            archive.writestr(info, payload)
        data = out.getvalue()
        work = self.stage / 'ast-grep/v1.2.3'
        work.mkdir(parents=True, exist_ok=True)
        (work / name).write_bytes(data)
        release = {'tag_name': 'v1.2.3', 'assets': [
            {'name': name, 'digest': 'sha256:' + publisher.digest(data),
             'browser_download_url': 'https://upstream.invalid/' + name}]}
        return name, payload, data, release

    def test_zip_special_files_cannot_be_repackaged_as_executables(self):
        for mode in (stat.S_IFLNK, stat.S_IFIFO, stat.S_IFCHR, stat.S_IFBLK, stat.S_IFSOCK):
            name, _, data, release = self.zip_release(mode)
            with self.subTest(mode=mode, path='parser'):
                with self.assertRaisesRegex(ValueError, 'not a regular file'):
                    publisher.archive_files(data, name)
            with self.subTest(mode=mode, path='publisher'):
                with self.assertRaisesRegex(ValueError, 'not a regular file'):
                    self.prepare(release, tool='ast-grep')
                self.assertEqual([path.name for path in (self.stage / 'ast-grep/v1.2.3').iterdir()], [name])

    def test_zip_regular_and_unspecified_file_types_still_package(self):
        for mode, create_system in ((stat.S_IFREG, 3), (0, 3), (0, 0)):
            with self.subTest(mode=mode, create_system=create_system):
                name, payload, data, release = self.zip_release(mode, create_system)
                self.assertEqual(publisher.archive_files(data, name), {'ast-grep': payload})
                tool, entry = self.prepare(release, tool='ast-grep')
                self.assertEqual(tool, 'ast-grep')
                packed = (self.stage / entry['file']).read_bytes()
                self.assertEqual(publisher.digest(packed), entry['sha256'])
                self.assertEqual(publisher.archive_files(packed, entry['file']), {'bin/ast-grep': payload})

    def test_valid_release_packages_expected_binary(self):
        tool, entry = self.prepare(self.release())
        self.assertEqual(tool, "bv")
        packed = (self.stage / entry["file"]).read_bytes()
        self.assertEqual(publisher.digest(packed), entry["sha256"])
        self.assertEqual(publisher.archive_files(packed, entry["file"]), {"bin/bv": b"bin"})

    def check_interrupted_staging(self, upstream):
        name = publisher.TOOLS['bv'][1].format(v='1.2.3')
        raw = self.tar(['bv'])
        packed = publisher.bundle({'bin/bv': b'bin'})
        payloads = {name: raw, name + '.sha256': (publisher.digest(raw) + '  ' + name + '\n').encode()}
        release = {'tag_name': 'v1.2.3', 'assets': [
            {'name': filename, 'digest': 'sha256:' + publisher.digest(data),
             'browser_download_url': 'https://upstream.invalid/' + filename}
            for filename, data in payloads.items()]}
        target = self.stage / 'bv/v1.2.3' / (name if upstream else publisher.digest(packed) + '/bv-linux-x86_64.tar.gz')
        expected = raw if upstream else packed
        original_open, original_fdopen = Path.open, os.fdopen

        def selected(path):
            return path.parent == target.parent and (path.name == target.name or path.name.startswith('.' + target.name + '.'))

        class InterruptedWriter:
            def __init__(self, stream):
                self.stream = stream

            def __getattr__(self, name):
                return getattr(self.stream, name)

            def write(self, data):
                self.stream.write(data[:2])
                self.stream.flush()
                raise OSError('injected staging write failure')

        @contextmanager
        def interrupted_open(path, mode='r', *args, **kwargs):
            with original_open(path, mode, *args, **kwargs) as stream:
                yield InterruptedWriter(stream) if selected(path) and ('w' in mode or 'x' in mode) else stream

        @contextmanager
        def interrupted_fdopen(fd, mode='r', *args, **kwargs):
            with original_fdopen(fd, mode, *args, **kwargs) as stream:
                opened = os.fstat(stream.fileno())
                matching = any(selected(path) and (path.stat().st_dev, path.stat().st_ino) == (opened.st_dev, opened.st_ino)
                               for path in target.parent.iterdir()) if target.parent.exists() else False
                yield InterruptedWriter(stream) if matching and 'w' in mode else stream

        with mock.patch.object(publisher, 'run', return_value=json.dumps(release)), \
                mock.patch.object(publisher, 'fetch', side_effect=lambda url: payloads[url.rsplit('/', 1)[1]]):
            with mock.patch.object(Path, 'open', new=interrupted_open), \
                    mock.patch.object(os, 'fdopen', new=interrupted_fdopen), \
                    self.assertRaisesRegex(OSError, 'injected staging write failure'):
                publisher.prepare('bv', self.stage)
            self.assertFalse(target.exists(), 'Incomplete cache entry was published')
            candidates = list(target.parent.glob('.' + target.name + '.*.tmp'))
            self.assertEqual(len(candidates), 1, 'Failed private candidate was not retained')
            self.assertEqual(candidates[0].read_bytes(), expected[:2])
            self.assertEqual(candidates[0].stat().st_mode & 0o777, 0o600)
            tool, entry = publisher.prepare('bv', self.stage)
        self.assertEqual(tool, 'bv')
        self.assertEqual(target.read_bytes(), expected)
        self.assertEqual((self.stage / entry['file']).read_bytes(), packed)
        self.assertEqual(publisher.archive_files(packed, entry['file']), {'bin/bv': b'bin'})
        self.assertEqual(candidates[0].read_bytes(), expected[:2])

    def test_interrupted_verified_asset_staging_can_retry(self):
        self.check_interrupted_staging(upstream=True)

    def test_interrupted_normalized_bundle_staging_can_retry(self):
        self.check_interrupted_staging(upstream=False)

    def test_staging_preserves_existing_and_concurrent_files(self):
        payload = b'verified staged bytes'
        original_link = os.link
        for concurrent in (False, True):
            for matching in (False, True):
                with self.subTest(concurrent=concurrent, matching=matching):
                    target = self.stage / f'cache-{concurrent}-{matching}.tar.gz'
                    existing = payload if matching else b'unrelated existing bytes'
                    if not concurrent:
                        target.write_bytes(existing)

                    def publish_concurrent(src, dst):
                        with Path(dst).open('xb') as output:
                            output.write(existing)
                        return original_link(src, dst)

                    with mock.patch.object(os, 'link', side_effect=publish_concurrent) as link:
                        if matching:
                            publisher.stage_file(target, payload)
                        else:
                            with self.assertRaisesRegex(ValueError, 'Existing staged file differs'):
                                publisher.stage_file(target, payload)
                    self.assertEqual(target.read_bytes(), existing)
                    candidates = list(self.stage.glob('.' + target.name + '.*.tmp'))
                    if concurrent:
                        link.assert_called_once()
                        self.assertEqual(len(candidates), 1)
                        self.assertEqual(candidates[0].read_bytes(), payload)
                        self.assertEqual(candidates[0].stat().st_mode & 0o777, 0o600)
                    else:
                        link.assert_not_called()
                        self.assertEqual(candidates, [])

    def test_latest_release_metadata_rejects_non_objects_and_malformed_json(self):
        for response in ("", "<html>upstream failed</html>", "[]", "null", "42"):
            with self.subTest(response=response):
                with mock.patch.object(publisher, "run", return_value=response) as run, \
                        mock.patch.object(publisher, "fetch") as fetch, \
                        self.assertRaisesRegex(ValueError, "release metadata"):
                    publisher.prepare("bv", self.stage)
                self.assertEqual(run.call_count, 1)
                fetch.assert_not_called()
        self.assertEqual(list(self.stage.iterdir()), [])

    def test_jfp_packages_baseline_when_both_cpu_assets_exist(self):
        work = self.stage / "jfp/v1.0.3"
        work.mkdir(parents=True)
        payloads = {"jfp-linux-x64": b"modern CPU binary", "jfp-linux-x64-baseline": b"baseline CPU binary"}
        for name, data in list(payloads.items()):
            payloads[name + ".sha256"] = (publisher.digest(data) + "\n").encode()
        for name, data in payloads.items():
            (work / name).write_bytes(data)
        release = {"tag_name": "v1.0.3", "assets": [
            {"name": name, "digest": "sha256:" + publisher.digest(data),
             "browser_download_url": "https://upstream.invalid/" + name}
            for name, data in payloads.items()]}
        _, entry = self.prepare(release, tool="jfp")
        self.assertEqual(entry["source"]["asset"], "jfp-linux-x64-baseline")
        packed = (self.stage / entry["file"]).read_bytes()
        self.assertEqual(publisher.archive_files(packed, entry["file"]), {"bin/jfp": b"baseline CPU binary"})

    def test_jfp_never_falls_back_to_modern_only_release(self):
        release = {"tag_name": "v1.0.3", "assets": [
            {"name": "jfp-linux-x64", "digest": "sha256:" + "a" * 64,
             "browser_download_url": "https://upstream.invalid/jfp-linux-x64"}]}
        with self.assertRaisesRegex(ValueError, "missing required release asset.*baseline"):
            self.prepare(release, tool="jfp")

    def test_asset_digest_mismatch_blocks_packaging(self):
        release = self.release()
        release["assets"][0]["digest"] = "sha256:" + "0" * 64
        with self.assertRaisesRegex(ValueError, "digest mismatch"):
            self.prepare(release)

    def test_release_checksum_mismatch_blocks_packaging(self):
        release = self.release()
        checksum = release["assets"][1]
        wrong = ("0" * 64 + "  " + release["assets"][0]["name"] + "\n").encode()
        (self.stage / "bv/v1.2.3" / checksum["name"]).write_bytes(wrong)
        checksum["digest"] = "sha256:" + publisher.digest(wrong)
        with self.assertRaisesRegex(ValueError, "upstream checksum mismatch"):
            self.prepare(release)

    def test_missing_checksum_and_required_signature_fail_closed(self):
        with self.assertRaisesRegex(ValueError, "missing upstream checksum"):
            self.prepare(self.release(checksums=False))
        with self.assertRaisesRegex(ValueError, "expected release signature"):
            self.prepare(self.release(tool="br"), tool="br")

    def test_bad_signature_blocks_packaging(self):
        with self.assertRaises(subprocess.CalledProcessError):
            self.prepare(self.release(tool="br", signature=True), tool="br", signature_error=True)

    def test_unsafe_tag_fails_before_download(self):
        for tag in ("../../escape", ".", ".."):
            with self.subTest(tag=tag), self.assertRaisesRegex(ValueError, "Unsafe release tag"):
                self.prepare({"tag_name": tag, "assets": []})

    def test_unsafe_jsm_relay_tag_never_fetches_checksums(self):
        with mock.patch.object(publisher, "fetch", return_value=b"../../escape") as fetch:
            with self.assertRaisesRegex(ValueError, "Unsafe release tag"):
                publisher.prepare("jsm", self.stage)
        fetch.assert_called_once_with("https://jeffreys-skills.md/api/v1/downloads/jsm/latest.txt")

    def test_jsm_relay_checksum_requires_one_matching_row(self):
        for checksums in (b'\n', b'bad  jsm-x86_64-unknown-linux-musl.tar.gz\n',
                          (('a' * 64 + '  jsm-x86_64-unknown-linux-musl.tar.gz\n') * 2).encode()):
            with self.subTest(checksums=checksums), mock.patch.object(publisher, 'fetch', side_effect=[b'v1.2.3', checksums]):
                with self.assertRaisesRegex(ValueError, 'JSM relay checksum'):
                    publisher.prepare('jsm', self.stage)

    def jsm_fallback(self):
        data = self.tar(["jsm"])
        work = self.stage / "jsm/v1.2.3"
        work.mkdir(parents=True, exist_ok=True)
        name = publisher.TOOLS["jsm"][1]
        (work / name).write_bytes(data)
        sha = publisher.digest(data)
        asset = f"jsm-v1.2.3-linux-x86_64-{sha}.tar.gz"
        entry = {"version": "v1.2.3", "sha256": "a" * 64, "source": {
            "asset": name, "sha256": sha, "url": "https://vendor.invalid/jsm.tar.gz"}}
        release = {"id": 123, "tag_name": publisher.FALLBACK_TAG, "draft": False, "assets": [
            {"name": asset, "digest": "sha256:" + sha}]}
        return data, entry, release

    def test_jsm_public_fallback_reuses_verified_asset_and_retains_provenance(self):
        data, entry, release = self.jsm_fallback()
        with mock.patch.object(publisher, "run", return_value=json.dumps(release)) as run, \
                mock.patch.object(publisher, "fetch", return_value=data) as fetch:
            publisher.publish_jsm_fallback(entry, self.stage)
        run.assert_called_once_with("gh", "api", f"repos/{publisher.FALLBACK_REPO}/releases/tags/{publisher.FALLBACK_TAG}")
        self.assertEqual(entry["source"]["upstream_url"], "https://vendor.invalid/jsm.tar.gz")
        self.assertEqual(entry["sha256"], "a" * 64, "Mirror bundle pin changed")
        self.assertTrue(entry["source"]["url"].startswith(f"https://github.com/{publisher.FALLBACK_REPO}/releases/download/"))
        fetch.assert_called_once_with(entry["source"]["url"])

    def test_jsm_public_fallback_upload_never_clobbers(self):
        data, entry, release = self.jsm_fallback()
        empty = {**release, "assets": []}
        with mock.patch.object(publisher, "run", side_effect=[json.dumps(empty), "uploaded", json.dumps(release)]) as run, \
                mock.patch.object(publisher, "fetch", return_value=data):
            publisher.publish_jsm_fallback(entry, self.stage)
        args = run.call_args_list[1].args
        self.assertEqual(args[:2], ("gh", "api"))
        self.assertTrue(args[2].startswith(f"https://uploads.github.com/repos/{publisher.FALLBACK_REPO}/releases/123/assets?name=jsm-"))
        self.assertEqual(args[3:5], ("--method", "POST"))
        self.assertEqual(args[5:7], ("--header", "Content-Type: application/gzip"))
        self.assertEqual(Path(args[8]).read_bytes(), data)
        self.assertNotIn("--clobber", args)

    def test_jsm_public_fallback_creation_preserves_normal_latest_release(self):
        data, entry, release = self.jsm_fallback()
        missing = subprocess.CalledProcessError(1, ["gh", "api"], output='{"status":"404"}')
        with mock.patch.object(publisher, "run", side_effect=[missing, "created", json.dumps({**release, "assets": []}),
                                                             "uploaded", json.dumps(release)]) as run, \
                mock.patch.object(publisher, "fetch", return_value=data):
            publisher.publish_jsm_fallback(entry, self.stage)
        args = run.call_args_list[1].args
        self.assertEqual(args[:5], ("gh", "api", f"repos/{publisher.FALLBACK_REPO}/releases", "--method", "POST"))
        body = parse_json_report(Path(args[6]).read_text())
        self.assertEqual(body["tag_name"], publisher.FALLBACK_TAG)
        self.assertEqual(body["target_commitish"], "main")
        self.assertEqual(body["make_latest"], "false")
        self.assertIs(body["prerelease"], True)
        self.assertEqual(run.call_count, 5)
        upload = run.call_args_list[3].args
        self.assertTrue(upload[2].startswith(f"https://uploads.github.com/repos/{publisher.FALLBACK_REPO}/releases/123/assets?name=jsm-"))
        self.assertEqual(upload[3:5], ("--method", "POST"))
        self.assertEqual(Path(upload[8]).read_bytes(), data)

    def test_jsm_public_fallback_auth_error_never_creates_release(self):
        _, entry, _ = self.jsm_fallback()
        denied = subprocess.CalledProcessError(1, ["gh", "api"], output='{"status":"403"}')
        with mock.patch.object(publisher, "run", side_effect=denied) as run, \
                mock.patch.object(publisher, "fetch") as fetch, self.assertRaises(subprocess.CalledProcessError):
            publisher.publish_jsm_fallback(entry, self.stage)
        self.assertEqual(run.call_count, 1)
        fetch.assert_not_called()

    def test_ubs_public_fallback_reuses_complete_bundle_and_keeps_signed_provenance(self):
        data = self.tar(["bin/ubs", "share/ubs/modules/ubs-python.sh", "share/ubs/modules/helpers/a.py"])
        sha = publisher.digest(data)
        relative = f"ubs/v5.4.17/{sha}/ubs-linux-x86_64.tar.gz"
        path = self.stage / relative
        path.parent.mkdir(parents=True)
        path.write_bytes(data)
        source = {"verification": "minisign+sha256", "url": "https://upstream.invalid/ubs", "sha256": "b" * 64}
        entry = {"version": "v5.4.17", "file": relative, "sha256": sha, "source": dict(source)}
        release = {"id": 123, "tag_name": publisher.FALLBACK_TAG, "draft": False, "assets": [
            {"name": f"ubs-v5.4.17-linux-x86_64-{sha}.tar.gz", "digest": "sha256:" + sha}]}
        with mock.patch.object(publisher, "run", return_value=json.dumps(release)), \
                mock.patch.object(publisher, "fetch", return_value=data):
            publisher.publish_ubs_fallback(entry, self.stage)
        self.assertEqual(entry["source"], source)
        self.assertEqual(entry["sha256"], sha)
        self.assertEqual(entry["fallback"]["format"], "acfs-overlay")
        self.assertEqual(entry["fallback"]["sha256"], sha)
        self.assertEqual((self.stage / "public-assets" / release["assets"][0]["name"]).read_bytes(), data)
        with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
            self.assertIn("share/ubs/modules/helpers/a.py", archive.getnames())

    def test_ubs_public_fallback_rejects_unsigned_provenance_and_changed_staging(self):
        sha = publisher.digest(b"bundle")
        relative = f"ubs/v1/{sha}/ubs-linux-x86_64.tar.gz"
        path = self.stage / relative
        path.parent.mkdir(parents=True)
        path.write_bytes(b"tampered")
        entry = {"version": "v1", "file": relative, "sha256": sha, "source": {"verification": "sha256"}}
        with mock.patch.object(publisher, "run") as run:
            with self.assertRaisesRegex(ValueError, "provenance"):
                publisher.publish_ubs_fallback(entry, self.stage)
            entry["source"]["verification"] = "minisign+sha256"
            with self.assertRaisesRegex(ValueError, "staging checksum"):
                publisher.publish_ubs_fallback(entry, self.stage)
        run.assert_not_called()
        self.assertNotIn("fallback", entry)

    def test_public_asset_uses_required_agent_header(self):
        with mock.patch.object(publisher.subprocess, "check_output", return_value="{}") as command:
            publisher.run("gh", "api", "repos/example/tool/releases/latest")
        self.assertEqual(command.call_args.args[0][-2:],
                         ("--header", "User-Agent: acfs (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)"))

    def test_jsm_public_fallback_rejects_staging_and_remote_digest_mismatch(self):
        data, entry, release = self.jsm_fallback()
        work = self.stage / "jsm/v1.2.3" / entry["source"]["asset"]
        work.write_bytes(b"tampered")
        with mock.patch.object(publisher, "run") as run, self.assertRaisesRegex(ValueError, "staging checksum"):
            publisher.publish_jsm_fallback(entry, self.stage)
        run.assert_not_called()
        work.write_bytes(data)
        release["assets"][0]["digest"] = "sha256:" + "0" * 64
        with mock.patch.object(publisher, "run", return_value=json.dumps(release)) as run, \
                mock.patch.object(publisher, "fetch") as fetch, self.assertRaisesRegex(ValueError, "GitHub asset digest"):
            publisher.publish_jsm_fallback(entry, self.stage)
        self.assertEqual(run.call_count, 1)
        fetch.assert_not_called()

    def test_jsm_public_fallback_rejects_anonymous_readback_mismatch(self):
        _, entry, release = self.jsm_fallback()
        with mock.patch.object(publisher, "run", return_value=json.dumps(release)), \
                mock.patch.object(publisher, "fetch", return_value=b"tampered"), \
                self.assertRaisesRegex(ValueError, "anonymous readback"):
            publisher.publish_jsm_fallback(entry, self.stage)
        self.assertEqual(entry["source"]["url"], "https://vendor.invalid/jsm.tar.gz")
        self.assertNotIn("upstream_url", entry["source"])

    def test_public_fallback_sync_failure_leaves_no_asset_and_can_retry(self):
        data, entry, release = self.jsm_fallback()
        asset = self.stage / 'public-assets' / release['assets'][0]['name']
        with mock.patch.object(publisher, 'run', return_value=json.dumps(release)) as run, \
                mock.patch.object(publisher, 'fetch', return_value=data) as fetch:
            with mock.patch.object(os, 'fsync', side_effect=OSError('injected staging sync failure')), \
                    self.assertRaisesRegex(OSError, 'injected staging sync failure'):
                publisher.publish_jsm_fallback(entry, self.stage)
            run.assert_not_called()
            fetch.assert_not_called()
            self.assertFalse(asset.exists(), 'Unsynced public asset was published')
            candidates = list(asset.parent.glob('.' + asset.name + '.*.tmp'))
            self.assertEqual(len(candidates), 1)
            self.assertEqual(candidates[0].read_bytes(), data)
            self.assertEqual(candidates[0].stat().st_mode & 0o777, 0o600)
            publisher.publish_jsm_fallback(entry, self.stage)
        self.assertEqual(asset.read_bytes(), data)
        self.assertEqual(entry['source']['url'],
                         f"https://github.com/{publisher.FALLBACK_REPO}/releases/download/{publisher.FALLBACK_TAG}/" + asset.name)
        self.assertEqual(entry['source']['upstream_url'], 'https://vendor.invalid/jsm.tar.gz')
        self.assertEqual(candidates[0].read_bytes(), data)

    def test_public_fallback_malformed_error_retains_original_command(self):
        _, entry, _ = self.jsm_fallback()
        for response in ("not JSON", "[]", "null", '{"status":"403"}', ""):
            failure = subprocess.CalledProcessError(1, ["gh", "api"], output=response)
            with self.subTest(response=response):
                with mock.patch.object(publisher, "run", side_effect=failure) as run, \
                        mock.patch.object(publisher, "fetch") as fetch, \
                        self.assertRaises(subprocess.CalledProcessError) as caught:
                    publisher.publish_jsm_fallback(entry, self.stage)
                self.assertIs(caught.exception, failure)
                self.assertEqual(run.call_count, 1, "Malformed error must never create a release")
                fetch.assert_not_called()
                self.assertEqual(entry["source"]["url"], "https://vendor.invalid/jsm.tar.gz")
                self.assertNotIn("upstream_url", entry["source"])

    def test_public_fallback_rechecks_metadata_after_creation_and_upload(self):
        data, entry, release = self.jsm_fallback()
        missing = subprocess.CalledProcessError(1, ["gh", "api"], output='{"status":"404"}')
        for phase in ("create", "upload"):
            for index, response in enumerate(("not JSON", "[]")):
                stage = self.stage / f"{phase}-{index}"
                work = stage / "jsm/v1.2.3"
                work.mkdir(parents=True)
                (work / entry["source"]["asset"]).write_bytes(data)
                replies = ([missing, "created", response] if phase == "create" else
                           [json.dumps({**release, "assets": []}), "uploaded", response])
                with self.subTest(phase=phase, response=response):
                    with mock.patch.object(publisher, "run", side_effect=replies) as run, \
                            mock.patch.object(publisher, "fetch") as fetch, \
                            self.assertRaisesRegex(ValueError, "GitHub release metadata"):
                        publisher.publish_jsm_fallback(entry, stage)
                    self.assertEqual(run.call_count, 3)
                    fetch.assert_not_called()
                    self.assertEqual(entry["source"]["url"], "https://vendor.invalid/jsm.tar.gz")
                    self.assertNotIn("upstream_url", entry["source"])

    def test_jsm_public_fallback_rejects_collisions_and_nonpublic_releases(self):
        data, entry, release = self.jsm_fallback()
        public = self.stage / "public-assets"
        public.mkdir()
        asset = public / release["assets"][0]["name"]
        asset.write_bytes(b"collision")
        with mock.patch.object(publisher, "run") as run, \
                self.assertRaisesRegex(ValueError, "local asset collision"):
            publisher.publish_jsm_fallback(entry, self.stage)
        run.assert_not_called()
        asset.write_bytes(data)
        for invalid in ({**release, "draft": True}, {**release, "tag_name": "wrong"},
                        {**release, "assets": release["assets"] * 2}):
            with self.subTest(release=invalid), \
                    mock.patch.object(publisher, "run", return_value=json.dumps(invalid)), \
                    mock.patch.object(publisher, "fetch") as fetch, self.assertRaises(ValueError):
                publisher.publish_jsm_fallback(entry, self.stage)
            fetch.assert_not_called()
            self.assertNotIn("upstream_url", entry["source"])

    def test_jsm_public_fallback_repeated_publish_keeps_original_provenance(self):
        data, entry, release = self.jsm_fallback()
        with mock.patch.object(publisher, "run", return_value=json.dumps(release)) as run, \
                mock.patch.object(publisher, "fetch", return_value=data):
            publisher.publish_jsm_fallback(entry, self.stage)
            original = parse_json_report(json.dumps(entry))
            publisher.publish_jsm_fallback(entry, self.stage)
        self.assertEqual(entry, original)
        self.assertEqual(run.call_count, 2)

    def test_partial_refresh_keeps_all_unselected_tools(self):
        current = parse_json_report((ROOT / 'cloud-mirror.json').read_text())
        replacement = {'version': 'updated', 'sha256': 'a' * 64}
        output = self.stage / 'candidate.json'
        argv = ['publisher', '--stage', str(self.stage), '--output', str(output), '--tools', 'bv']
        with mock.patch('sys.argv', argv), mock.patch.object(publisher, 'prepare', return_value=('bv', replacement)):
            publisher.main()
        candidate = parse_json_report(output.read_text())
        self.assertEqual(set(candidate['tools']), set(current['tools']))
        self.assertEqual(candidate['tools']['bv'], replacement)
        self.assertEqual(candidate['tools']['br'], current['tools']['br'])

    def test_duplicate_selection_and_unsafe_base_fail_before_preparing(self):
        for extra in (['--tools', 'bv', 'bv'], ['--base-url', 'http://mirror.invalid'],
                      ['--base-url', 'https://mirror.invalid/../escape']):
            argv = ['publisher', '--stage', str(self.stage), '--output', str(self.stage / 'unused.json'), *extra]
            with self.subTest(extra=extra), mock.patch('sys.argv', argv), mock.patch.object(publisher, 'prepare') as prepare:
                with self.assertRaises(SystemExit):
                    publisher.main()
                prepare.assert_not_called()

    def test_publish_uses_configured_url_path_as_object_prefix(self):
        packed = b'verified archive'
        entry = {'file': 'bv/v1/bundle.tar.gz', 'sha256': publisher.digest(packed)}
        argv = ['publisher', '--stage', str(self.stage), '--output', str(self.stage / 'published.json'),
                '--base-url', 'https://mirror.invalid/custom/prefix', '--publish']
        missing = publisher.urllib.error.HTTPError('https://mirror.invalid', 404, 'missing', {}, io.BytesIO())
        with mock.patch('sys.argv', argv), mock.patch.object(publisher, 'prepare', side_effect=lambda tool, stage: (tool, entry)), \
                mock.patch.object(publisher, 'fetch', side_effect=[value for _ in publisher.TOOLS for value in (missing, packed)]), \
                mock.patch.object(publisher, 'run') as run, \
                mock.patch.object(publisher, 'publish_jsm_fallback') as fallback, \
                mock.patch.object(publisher, 'publish_ubs_fallback') as ubs_fallback:
            publisher.main()
        self.assertEqual(run.call_count, len(publisher.TOOLS))
        self.assertEqual(run.call_args_list[0].args[4], 'acfs-cloud-tools/custom/prefix/bv/v1/bundle.tar.gz')
        fallback.assert_called_once_with(entry, self.stage)
        ubs_fallback.assert_called_once_with(entry, self.stage)

    def test_ubs_requires_complete_nonempty_checksum_tables(self):
        valid = "declare -A MODULE_CHECKSUMS=(\n['js']='" + "a" * 64 + "'\n)\ndeclare -A HELPER_CHECKSUMS=(\n['helper.py']='" + "b" * 64 + "'\n)"
        self.assertEqual(publisher.ubs_helpers(valid), [("ubs-js.sh", "a" * 64), ("helper.py", "b" * 64)])
        for invalid in ("", "declare -A MODULE_CHECKSUMS=(\n)", valid.replace("b" * 64, "wrong"), valid.replace("helper.py", "../escape")):
            with self.subTest(source=invalid), self.assertRaises(ValueError):
                publisher.ubs_helpers(invalid)


class CodexProjectGuidance(RemovesPassedCases):
    def setUp(self):
        self.root = self.case_folder('acfs-project-guide-')
        self.checkout = self.root / 'project with spaces'
        self.nested = self.checkout / 'src'
        self.nested.mkdir(parents=True)
        self.env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
        self.env.update(HOME=str(self.root), GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL=os.devnull)
        self.git('init', '-q')

    def git(self, *args):
        return subprocess.check_output(['git', *args], cwd=self.checkout, env=self.env, text=True)

    def install_guidance(self, success=True, cwd=None):
        result = subprocess.run(['bash', str(SCRIPT), '--install-codex-guidance'],
                                cwd=cwd or self.nested, env=self.env,
                                capture_output=True, text=True, timeout=10)
        self.assertEqual(result.returncode == 0, success, result.stdout + result.stderr)
        return result

    def test_project_guidance_is_portable_across_clones_and_nested_shells(self):
        self.install_guidance()
        instructions = (self.checkout / 'AGENTS.md').read_text()
        self.assertIn('.acfs-cloud/.codex/AGENTS.md', instructions)
        self.assertNotIn(str(self.checkout), instructions)
        self.assertFalse((self.root / '.acfs').exists())
        self.assertEqual(self.git('status', '--porcelain').splitlines(), ['?? AGENTS.md'])
        self.git('add', 'AGENTS.md')
        self.git('-c', 'user.email=test@example.invalid', '-c', 'user.name=Test', 'commit', '-qm', 'project guidance')
        self.assertIn('already includes', self.install_guidance().stdout)
        self.assertEqual(self.git('status', '--porcelain'), '')
        fresh = self.root / 'another checkout'
        self.git('clone', '-q', '--local', '.', str(fresh))
        nested = fresh / 'different' / 'cwd'
        nested.mkdir(parents=True)
        tools_dir = fresh / '.acfs-cloud/.local/bin'
        tools_dir.mkdir(parents=True)
        tool = tools_dir / 'br'
        tool.write_text('#!/bin/sh\necho prepared-br\n')
        tool.chmod(0o755)
        snippet = (fresh / 'AGENTS.md').read_text().split('```bash\n', 1)[1].split('\n```', 1)[0]
        # A local checkout with no prepared workspace keeps its normal shell.
        result = subprocess.check_output(['bash', '-c', 'before=$PATH\n' + snippet +
                                          '\n[[ $before == "$PATH" ]] && printf "%s" "$JSM_DISABLE_SELF_UPDATE"'],
                                         cwd=nested, env={**self.env, 'JSM_DISABLE_SELF_UPDATE': 'keep'}, text=True)
        self.assertEqual(result, 'keep')
        guide = fresh / '.acfs-cloud/.codex/AGENTS.md'
        guide.parent.mkdir()
        guide.write_text('Installed tools for this checkout.\n')
        result = subprocess.check_output(['bash', '-c', snippet + '\nbr --version\nprintf "%s" "$JSM_DISABLE_SELF_UPDATE"'],
                                         cwd=nested, env=self.env, text=True)
        self.assertEqual(result, 'prepared-br\n1')

    def test_project_guidance_preserves_override_bytes_mode_and_user_edits(self):
        base = self.checkout / 'AGENTS.md'
        base.write_bytes(b'Base instructions\n')
        override = self.checkout / 'AGENTS.override.md'
        original = b'First rule\r\nSecond rule without newline'
        override.write_bytes(original)
        override.chmod(0o640)
        self.install_guidance()
        updated = override.read_bytes()
        self.assertEqual(base.read_bytes(), b'Base instructions\n')
        self.assertTrue(updated.startswith(original + b'\r\n\r\n<!-- BEGIN'))
        self.assertNotIn(b'\n', updated.replace(b'\r\n', b''))
        self.assertEqual(stat.S_IMODE(override.stat().st_mode), 0o640)
        self.install_guidance()
        self.assertEqual(override.read_bytes(), updated)
        edited = updated.replace(b'JSM_DISABLE_SELF_UPDATE=1', b'CUSTOM_OPTION=1')
        override.write_bytes(edited)
        self.assertIn('differs', self.install_guidance(False).stderr)
        self.assertEqual(override.read_bytes(), edited)

    def test_project_guidance_refuses_shadowed_ignored_linked_and_oversize_files(self):
        base = self.checkout / 'AGENTS.md'
        base.write_bytes(b'Existing instructions')
        override = self.checkout / 'AGENTS.override.md'
        override.touch()
        self.assertIn('hide existing', self.install_guidance(False).stderr)
        self.assertEqual(override.read_bytes(), b'')
        override.rename(self.root / 'empty-override')
        (self.checkout / '.git/info/exclude').write_text('AGENTS.md\n')
        self.assertIn('ignore', self.install_guidance(False).stderr)
        self.assertEqual(base.read_bytes(), b'Existing instructions')
        (self.checkout / '.git/info/exclude').write_text('')
        target = self.root / 'outside'
        base.rename(target)
        base.symlink_to(target)
        self.assertIn('regular file', self.install_guidance(False).stderr)
        self.assertEqual(target.read_bytes(), b'Existing instructions')
        base.rename(self.root / 'saved-symlink')
        os.link(target, base)
        self.assertIn('regular file', self.install_guidance(False).stderr)
        self.assertEqual(target.read_bytes(), b'Existing instructions')
        base.rename(self.root / 'saved-hardlink')
        original = b'a' * 32700
        base.write_bytes(original)
        self.assertIn('32 KiB', self.install_guidance(False).stderr)
        self.assertEqual(base.read_bytes(), original)
        self.install_guidance(False, cwd=self.root)
        self.assertFalse((self.root / 'AGENTS.md').exists())


class CloudSetup(RemovesPassedCases):
    def setUp(self):
        self.root = self.case_folder("acfs-cloud-test-").resolve()
        self.home = self.root / "home"
        self.bin = self.root / "bin"
        for path in (self.home, self.bin, self.root / "tmp"):
            path.mkdir()
        self.urls = {}
        self.manifest = {"schema": 1, "platform": "linux-x86_64", "base_url": "https://mirror.invalid/v1", "tools": {}}
        self.command("uname", '#!/bin/sh\ncase "$1" in -s) echo Linux;; -m) echo x86_64;; esac\n')
        self.command("curl", f'''#!{shutil.which('python3')}
import json, pathlib, sys, time
root=pathlib.Path({str(self.root)!r})
args=sys.argv[1:]; url=args[-1]
with (root/'requests').open('a') as log: log.write(url+'\\n')
with (root/'request-args').open('a') as log: log.write(json.dumps(args)+'\\n')
mapping=json.loads((root/'urls.json').read_text())
if url not in mapping:
    if (root/'deny-connect').exists(): print('403', end='')
    sys.exit(22)
if url.endswith('/hang'): time.sleep(60)
pathlib.Path(args[args.index('-o')+1]).write_bytes(pathlib.Path(mapping[url]).read_bytes())
''')
        timeout = None
        for name in ('timeout', 'gtimeout'):
            candidate = shutil.which(name)
            if candidate:
                version = subprocess.run([candidate, '--version'], capture_output=True,
                                         text=True, timeout=5)
                # Ubuntu 26.04 ships uutils, which implements these same
                # timeout/kill-after flags. The real deadline tests below
                # qualify behavior; the vendor name is not the contract.
                if version.returncode == 0 and any(implementation in version.stdout
                                                   for implementation in ('GNU coreutils', 'uutils coreutils')):
                    timeout = candidate
                    break
        if not timeout:
            self.fail("GNU-compatible timeout is required to test the actual process deadline")
        (self.bin / "timeout").symlink_to(timeout)
        for name in ("cargo", "go", "git", "npm", "bun"):
            self.command(name, f'#!/bin/sh\necho {name} >> "{self.root}/forbidden"\nexit 99\n')
        self.env = {"HOME": str(self.home), "TMPDIR": str(self.root / "tmp"),
                    "PATH": str(self.bin) + ":/usr/bin:/bin", "ACFS_CLOUD_TIMEOUT": "10"}
        (self.bin / "python3").symlink_to(shutil.which("python3"))

    def command(self, name, code):
        dest = self.bin / name
        dest.write_text(code)
        dest.chmod(0o755)

    def python_fault(self, code):
        directory = Path(tempfile.mkdtemp(prefix='python-fault-', dir=self.root))
        (directory / 'sitecustomize.py').write_text(code)
        self.env['PYTHONPATH'] = str(directory)

    def serve(self, url, data):
        path = self.root / ("response-" + hashlib.sha256(url.encode()).hexdigest())
        path.write_bytes(data)
        self.urls[url] = str(path)

    def bundle(self, tool="br", content=None, extra=None):
        bins = ["am", "mcp-agent-mail"] if tool == "am" else [tool]
        out = io.BytesIO()
        with tarfile.open(fileobj=out, mode="w:gz") as tar:
            for binary in bins:
                code = content if content is not None else f"#!/bin/sh\necho '{binary} 1.2.3'\n".encode()
                info = tarfile.TarInfo("bin/" + binary)
                info.size, info.mode = len(code), 0o755
                tar.addfile(info, io.BytesIO(code))
            if extra:
                info, data = extra
                tar.addfile(info, io.BytesIO(data))
        data = out.getvalue()
        file = tool + "/v1/bundle.tar.gz"
        self.manifest["tools"][tool] = {"version": "v1", "file": file, "sha256": hashlib.sha256(data).hexdigest(), "bins": bins}
        self.serve("https://mirror.invalid/v1/" + file, data)

    def run_setup(self, tools="br", cwd=None, expected_status=0, **options):
        self.serve(MANIFEST_URL, json.dumps(self.manifest).encode())
        (self.root / "urls.json").write_text(json.dumps(self.urls))
        result = subprocess.run(["bash", str(SCRIPT)], cwd=cwd, env={**self.env, "ACFS_CLOUD_TOOLS": tools, **options},
                                capture_output=True, text=True, timeout=30, check=False)
        self.assertEqual(result.returncode, expected_status, result.stderr)
        self.assertFalse((self.root / "forbidden").exists(), "Attempted source build or clone")
        return result.stderr

    def test_codex_setup_edits_project_instructions_only_on_explicit_request(self):
        self.bundle("br")
        checkout = self.root / "checkout"
        checkout.mkdir()
        subprocess.run([shutil.which("git"), "init", "-q", str(checkout)], check=True)
        base = checkout / "AGENTS.md"
        base.write_bytes(b"Existing team instructions")
        self.run_setup(cwd=checkout, ACFS_CLOUD_AGENT="codex", ACFS_CLOUD_REQUIRED="1",
                       ACFS_CLOUD_ROOT=str(checkout / ".acfs-cloud"))
        self.assertEqual(base.read_bytes(), b"Existing team instructions")
        self.assertFalse((checkout / "AGENTS.override.md").exists())

    def test_required_setup_fails_for_partial_selection_then_recovers_offline_tools(self):
        self.bundle("br")
        options = {"ACFS_CLOUD_AGENT": "generic", "ACFS_CLOUD_REQUIRED": "1"}
        output = self.run_setup("br bv", expected_status=1, **options)
        self.assertIn("br 1.2.3 (verified prebuilt)", output)
        guide = self.home / ".acfs/cloud/AGENTS.md"
        self.assertIn("Not installed at setup time", guide.read_text())
        self.assertIn("ACFS_CLOUD_REQUIRED=1", guide.read_text())
        self.bundle("bv")
        output = self.run_setup("br bv", **options)
        self.assertIn("br 1.2.3 (already installed)", output)
        self.assertIn("bv 1.2.3 (verified prebuilt)", output)

    def test_required_setup_checks_dependencies_preflight_and_guide_publication(self):
        options = {"ACFS_CLOUD_AGENT": "generic", "ACFS_CLOUD_REQUIRED": "1"}
        self.bundle("ubs")
        self.assertIn("Including ast-grep", self.run_setup("ubs", expected_status=1, **options))
        self.assertIn("Unknown tool", self.run_setup("unknown", expected_status=1, **options))
        self.assertIn("No cloud tools selected", self.run_setup("  ", expected_status=1, **options))
        self.assertIn("absolute directory", self.run_setup(ACFS_CLOUD_ROOT="relative", expected_status=1, **options))
        self.bundle("br")
        guide = self.home / ".acfs/cloud/AGENTS.md"
        original = "<!-- END ACFS CLOUD TOOLS -->\nKeep these instructions.\n"
        guide.write_text(original)
        output = self.run_setup(expected_status=1, **options)
        self.assertIn("Guide publication failed", output)
        self.assertEqual(guide.read_text(), original)
        self.assertTrue((self.home / ".local/bin/br").is_file())

    def test_installs_verified_bundle_and_never_calls_github(self):
        self.bundle()
        output = self.run_setup()
        self.assertIn("br 1.2.3", output)
        self.assertTrue((self.home / ".local/bin/br").is_file())
        self.assertNotIn("github.com/", (self.root / "requests").read_text())

    def test_fixed_tool_metadata_needs_no_external_text_processor(self):
        invoked = self.root / 'awk-invoked'
        self.command('awk', f'#!/bin/sh\necho awk >> "{invoked}"\nexit 99\n')
        self.bundle()
        output = self.run_setup()
        self.assertFalse(invoked.exists(), 'Fixed tool metadata invoked an external text processor')
        self.assertIn('br 1.2.3 (verified prebuilt)', output)
        self.assertIn('`br` (beads_rust)', (self.home / '.claude/CLAUDE.md').read_text())

    def test_tool_selection_never_expands_checkout_filenames(self):
        self.bundle('br')
        self.bundle('ubs')
        self.bundle('ast-grep')
        checkout = self.root / 'checkout'
        checkout.mkdir()
        for name in ('br', 'ubs', 'ast-grep'):
            (checkout / name).write_text('Existing project file.\n')
        for selection in ('b?', '[bu]*', '*'):
            with self.subTest(selection=selection):
                output = self.run_setup(selection, cwd=checkout, ACFS_CLOUD_AGENT='generic')
                self.assertIn("Unknown tool '" + selection + "'", output)
                self.assertFalse((self.root / 'requests').exists(), 'Unknown-only selections need no downloads')
                self.assertEqual(list((self.home / '.local/bin').iterdir()), [])
                self.assertNotIn('Including ast-grep', output)
        output = self.run_setup('br\t*\n br', cwd=checkout, ACFS_CLOUD_AGENT='generic')
        self.assertIn("Unknown tool '*'", output)
        self.assertIn('br 1.2.3 (verified prebuilt)', output)
        requests = (self.root / 'requests').read_text().splitlines()
        self.assertEqual(requests.count('https://mirror.invalid/v1/br/v1/bundle.tar.gz'), 1)
        self.assertFalse((self.home / '.local/bin/ubs').exists())
        self.assertFalse((self.home / '.local/bin/ast-grep').exists())
        for name in ('br', 'ubs', 'ast-grep'):
            self.assertEqual((checkout / name).read_text(), 'Existing project file.\n')

    def test_multiline_tool_selection_keeps_later_tools_and_dependencies(self):
        for tool in ('br', 'ubs', 'ast-grep'):
            self.bundle(tool)
        self.run_setup('br\nubs\tbr', ACFS_CLOUD_AGENT='generic')
        requests = (self.root / 'requests').read_text().splitlines()
        for tool in ('br', 'ubs', 'ast-grep'):
            self.assertTrue((self.home / '.local/bin' / tool).is_file())
            self.assertEqual(requests.count('https://mirror.invalid/v1/' + tool + '/v1/bundle.tar.gz'), 1)
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        result, _ = self.run_generated_rerun(guide)
        self.assertEqual(result.returncode, 0, result.stderr)
        for tool in ('br', 'ubs', 'ast-grep'):
            self.assertIn(tool + ' 1.2.3 (already installed)', result.stderr)
        self.assertEqual((self.home / '.acfs/cloud/AGENTS.md').read_text(), guide)

    def test_ubs_subset_installs_ast_grep_once_and_exposes_it_to_later_tasks(self):
        self.bundle('ubs')
        self.bundle('ast-grep')
        for tools in ('ubs', 'ubs ast-grep', 'ast-grep\tubs'):
            with self.subTest(tools=tools):
                before = (self.root / 'requests').read_text().splitlines() if (self.root / 'requests').exists() else []
                self.run_setup(tools, ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
                requests = (self.root / 'requests').read_text().splitlines()[len(before):]
                self.assertEqual(requests.count('https://mirror.invalid/v1/ast-grep/v1/bundle.tar.gz'), 1)
                guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
                self.assertIn('`ast-grep`: structural code search used by UBS', guide)
                if tools == 'ubs':
                    self.assertIn('ACFS_CLOUD_TOOLS=ubs\\ ast-grep', guide)
                probe = self.probe_from_guide('ast-grep')
                self.assertEqual(probe.returncode, 0, probe.stderr)
                self.assertEqual(probe.stdout.strip(), 'ast-grep 1.2.3')

    def test_ubs_subset_reports_blocked_ast_grep_dependency(self):
        self.bundle('ubs')
        output = self.run_setup('ubs')
        self.assertIn('ubs 1.2.3 (verified prebuilt)', output)
        guide = (self.home / '.claude/CLAUDE.md').read_text()
        self.assertIn('Not installed at setup time:', guide)
        self.assertIn('- `ast-grep`:', guide)
        self.assertFalse((self.home / '.local/bin/ast-grep').exists())

    def test_download_requests_disable_curl_config_and_request_identity_bytes(self):
        self.bundle()
        self.run_setup()
        requests = [parse_json_report(line) for line in (self.root / 'request-args').read_text().splitlines()]
        self.assertEqual(len(requests), 2)
        for args in requests:
            self.assertEqual(args[0], '-q')
            self.assertEqual(args[args.index('-A') + 1], 'acfs (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)')
            self.assertEqual(args[args.index('-H') + 1], 'Accept-Encoding: identity')
            self.assertEqual(args[args.index('--proto') + 1], '=https')
            self.assertEqual(args[args.index('--proto-redir') + 1], '=https')

    def run_generated_rerun(self, content, bootstrap_exit=0, bootstrap_body=None):
        match = re.search(r'Re-run:\s*(?:```bash\n([^\n]+)\n```|`([^`]+)`)', content)
        self.assertIsNotNone(match, 'Generated guide lacks its runnable command')
        rerun = match.group(1) or match.group(2)
        internal = self.root / 'curl-download'
        internal.write_bytes((self.bin / 'curl').read_bytes())
        internal.chmod(0o755)
        self.command('curl', f'''#!{shutil.which('python3')}
import json, os, pathlib, sys
args=sys.argv[1:]
if '-o' not in args:
    pathlib.Path({str(self.root / 'bootstrap-args')!r}).write_text(json.dumps(args))
    body = {bootstrap_body!r}
    sys.stdout.buffer.write(pathlib.Path({str(SCRIPT)!r}).read_bytes() if body is None else body)
    sys.exit({bootstrap_exit})
else:
    os.execv({str(internal)!r}, ['curl', *args])
''')
        # A later task does not inherit the setup field's temporary overrides.
        task_env = {name: value for name, value in self.env.items() if name != 'ACFS_CLOUD_TIMEOUT'}
        result = subprocess.run(['bash', '-c', rerun], cwd=self.root, env=task_env,
                                capture_output=True, text=True, timeout=30, check=False)
        try:
            args = json.loads((self.root / 'bootstrap-args').read_text())
        except (OSError, json.JSONDecodeError) as error:
            self.fail('Bootstrap argument capture failed: ' + str(error))
        return result, args

    def test_generated_rerun_preserves_mode_root_and_hardened_fetch(self):
        self.bundle('ubs')
        self.bundle('ast-grep')
        writable = self.root / 'writable root with spaces'
        options = dict(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_ROOT=str(writable), ACFS_CLOUD_TIMEOUT='7')
        self.run_setup('ubs', **options)
        guide = writable / '.acfs/cloud/AGENTS.md'
        content = guide.read_text()
        self.assertIn('Default exit 0 can include warnings; read the report', content)
        self.assertIn('--ci --fail-on-warning', content)
        self.assertNotIn('exit 0 means clean', content)
        result, args = self.run_generated_rerun(content)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('ACFS cloud setup: ubs ast-grep\n', result.stderr.replace('\033[0m', ''))
        self.assertIn('whole tool job timeout: 7s', result.stderr)
        self.assertIn('ubs 1.2.3 (already installed)', result.stderr)
        self.assertEqual(args[0], '-q')
        self.assertEqual(args[args.index('--proto') + 1], '=https')
        self.assertEqual(args[args.index('--proto-redir') + 1], '=https')
        self.assertEqual(args[args.index('--connect-timeout') + 1], '5')
        self.assertEqual(args[args.index('--max-time') + 1], '20')
        self.assertEqual(args[args.index('-A') + 1], 'acfs (+https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup)')
        self.assertEqual(args[args.index('-H') + 1], 'Accept-Encoding: identity')
        self.assertEqual(guide.read_text(), content)
        self.assertFalse((self.home / '.claude/CLAUDE.md').exists())

    def test_generated_rerun_reports_failed_bootstrap_download(self):
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        result, _ = self.run_generated_rerun(guide, bootstrap_exit=22, bootstrap_body=b'')
        self.assertNotEqual(result.returncode, 0, 'Failed bootstrap download was reported as success')

    def check_generated_rerun_profile(self, agent, variable, relative=False):
        self.bundle()
        setup = self.root / 'setup phase'
        setup.mkdir()
        directory = setup / (agent + ' profile ` config')
        directory.mkdir()
        guide = directory / ('CLAUDE.md' if agent == 'claude' else 'AGENTS.md')
        guide.write_text('Keep these profile instructions.\n')
        configured = directory.name if relative else str(directory)
        self.run_setup(cwd=setup, ACFS_CLOUD_AGENT=agent, **{variable: configured})
        original = guide.read_bytes()
        result, _ = self.run_generated_rerun(original.decode())
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Guide for ' + agent + ': ' + str(guide), result.stderr)
        self.assertEqual(guide.read_bytes(), original)
        self.assertFalse((self.home / '.claude/CLAUDE.md').exists())
        self.assertFalse((self.home / '.codex/AGENTS.md').exists())
        self.assertFalse((self.root / 'config').exists())

    def test_generated_rerun_preserves_configured_claude_instruction_directory(self):
        self.check_generated_rerun_profile('claude', 'CLAUDE_CONFIG_DIR')

    def test_generated_rerun_preserves_configured_codex_home(self):
        self.check_generated_rerun_profile('codex', 'CODEX_HOME')

    def test_generated_rerun_preserves_relative_claude_profile_from_another_directory(self):
        self.check_generated_rerun_profile('claude', 'CLAUDE_CONFIG_DIR', relative=True)

    def test_generated_rerun_preserves_relative_codex_profile_from_another_directory(self):
        self.check_generated_rerun_profile('codex', 'CODEX_HOME', relative=True)

    def test_generated_rerun_never_executes_partial_bootstrap(self):
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        body = b'printf partial > partial-bootstrap-ran\n'
        result, _ = self.run_generated_rerun(guide, bootstrap_exit=22, bootstrap_body=body)
        self.assertFalse((self.root / 'partial-bootstrap-ran').exists(), 'Failed download bytes executed')
        self.assertNotEqual(result.returncode, 0)

    def check_generated_rerun_ref(self, ref):
        manifest_url = MANIFEST_URL.replace('/main/', '/' + ref + '/')
        self.bundle()
        self.serve(manifest_url, json.dumps(self.manifest).encode())
        self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_REF=ref)
        guide = self.home / '.acfs/cloud/AGENTS.md'
        original = guide.read_text()
        result, args = self.run_generated_rerun(original)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('br 1.2.3 (already installed)', result.stderr)
        self.assertEqual(args[-1], manifest_url.replace('/cloud-mirror.json', '/scripts/claude-code-web-setup.sh'))
        self.assertIn('ACFS ref: ' + ref, result.stderr)
        self.assertEqual(guide.read_text(), original)

    def test_generated_rerun_quotes_valid_ref_metacharacters(self):
        self.check_generated_rerun_ref('review&cloud')

    def test_generated_rerun_remains_complete_markdown_with_backtick_ref(self):
        self.check_generated_rerun_ref('review`cloud')

    def test_codex_preserves_instructions_and_never_registers_claude_mcp(self):
        self.bundle('am')
        codex_home = self.home / 'custom-codex'
        codex_home.mkdir()
        guide = codex_home / 'AGENTS.md'
        guide.write_text('Keep my existing instructions.\n')
        override = codex_home / 'AGENTS.override.md'
        override.write_text('Existing override.\n')
        self.command('claude', f'#!/bin/sh\ntouch "{self.root}/claude-called"\n')
        for _ in range(2):
            output = self.run_setup('am', ACFS_CLOUD_AGENT='codex', CODEX_HOME=str(codex_home))
        self.assertIn('AGENTS.override.md takes precedence', output)
        self.assertEqual(override.read_text(), 'Existing override.\n')
        self.assertTrue(guide.read_text().startswith('Keep my existing instructions.\n'))
        self.assertEqual(guide.read_text().count('<!-- BEGIN ACFS CLOUD TOOLS'), 1)
        self.assertIn('ACFS_CLOUD_AGENT=codex bash', guide.read_text())
        self.assertIn('Hosted Codex MCP registration is not configured', guide.read_text())
        self.assertFalse((self.root / 'claude-called').exists())
        self.assertFalse((self.home / '.claude').exists())

    def test_codex_default_guide_and_invalid_agent(self):
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='codex')
        self.assertTrue((self.home / '.codex/AGENTS.md').is_file())
        output = self.run_setup(ACFS_CLOUD_AGENT='unknown')
        self.assertIn('ACFS_CLOUD_AGENT must be claude or codex', output)

    def test_generic_guide_is_provider_neutral_and_preserves_existing_instructions(self):
        self.bundle('am')
        self.command('claude', f'#!/bin/sh\ntouch "{self.root}/claude-called"\n')
        guide = self.home / '.acfs/cloud/AGENTS.md'
        guide.parent.mkdir(parents=True)
        guide.write_text('Keep my generic instructions.\n')
        for _ in range(2):
            self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        text = guide.read_text()
        self.assertTrue(text.startswith('Keep my generic instructions.\n'))
        self.assertEqual(text.count('<!-- BEGIN ACFS CLOUD TOOLS'), 1)
        self.assertIn('ACFS_CLOUD_AGENT=generic bash', text)
        self.assertIn('Load this guide explicitly', text)
        self.assertFalse((self.root / 'claude-called').exists())
        self.assertFalse((self.home / '.claude').exists())
        self.assertFalse((self.home / '.codex').exists())

    def test_generic_writable_root_keeps_provider_homes_intact(self):
        self.bundle()
        writable = self.root / 'generic tools'
        self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_ROOT=str(writable))
        self.assertTrue((writable / '.local/bin/br').is_file())
        guide = (writable / '.acfs/cloud/AGENTS.md').read_text()
        self.assertIn(str(writable / '.acfs/cloud/setup.log'), guide)
        self.assertIn('generic\\ tools/.local/bin', guide)
        self.assertFalse((self.home / '.claude').exists())
        self.assertFalse((self.home / '.codex').exists())

    def test_bundled_ubs_guide_quotes_its_cache_without_changing_provider_homes(self):
        member = tarfile.TarInfo('share/ubs/modules/data.json')
        member.size = 2
        self.bundle('ubs', extra=(member, b'{}'))
        writable = self.root / "tools ' quoted ` ticks $ dollars$(touch ubs-injected)"
        self.run_setup('ubs', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_ROOT=str(writable))
        guide = (writable / '.acfs/cloud/AGENTS.md').read_text()
        commands = re.findall(r'  ```bash\n  (ubs --module-dir=[^\n]+)\n  ```', guide)
        self.assertEqual(len(commands), 1, guide)
        # This receiver tests the authored command's argv and quoting only;
        # the real public scanner is exercised separately in Linux validation.
        self.command('ubs', '#!/bin/sh\nprintf "%s\\0" "$@"\n')
        script = self.root / 'ubs-cache-guide.sh'
        script.write_text(commands[0], encoding='utf-8')
        result = subprocess.run(['bash', str(script)], cwd=self.root, env=self.env,
                                capture_output=True, timeout=5)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.split(b'\0'), [
            ('--module-dir=' + str(writable / '.local/share/ubs/modules')).encode(),
            b'path/to/changed-file', b''])
        self.assertFalse((self.root / 'ubs-injected').exists())
        self.assertFalse((self.home / '.claude').exists())
        self.assertFalse((self.home / '.codex').exists())

    def test_checksum_mismatch_never_extracts_or_executes(self):
        self.bundle(content=f'#!/bin/sh\ntouch "{self.root}/executed"\n'.encode())
        self.manifest["tools"]["br"]["sha256"] = "0" * 64
        self.run_setup()
        self.assertFalse((self.root / "executed").exists())
        self.assertFalse((self.home / ".local/bin/br").exists())
        self.assertIn("checksum mismatch", (self.home / ".acfs/cloud/logs/br.log").read_text())

    def test_pinned_public_fallback_installs_without_source_build(self):
        self.bundle()
        entry = self.manifest['tools']['br']
        mirrored = self.urls.pop('https://mirror.invalid/v1/' + entry['file'])
        source_url = 'https://github.com/public/releases/download/v1/br.tar.gz'
        self.urls[source_url] = mirrored
        entry['source'] = {'url': source_url, 'asset': 'br.tar.gz', 'sha256': entry['sha256']}
        output = self.run_setup()
        self.assertIn('br 1.2.3', output)
        self.assertTrue((self.home / '.local/bin/br').is_file())
        self.assertIn('Trying pinned public release', (self.home / '.acfs/cloud/logs/br.log').read_text())

    def test_wrong_fallback_hash_never_installs(self):
        self.bundle()
        entry = self.manifest['tools']['br']
        upstream = self.urls.pop('https://mirror.invalid/v1/' + entry['file'])
        self.urls['https://upstream.invalid/br'] = upstream
        entry['source'] = {'url': 'https://upstream.invalid/br', 'asset': 'br.tar.gz', 'sha256': '0' * 64}
        self.run_setup()
        self.assertFalse((self.home / '.local/bin/br').exists())

    @unittest.skipUnless(sys.platform.startswith('linux'), 'Linux address-space budget')
    def test_multi_binary_fallback_fits_small_cloud_worker_memory(self):
        # The worker must verify and install both binaries under this budget.
        # Their combined expanded size exceeds the budget on its own.
        source_url = 'https://upstream.invalid/agent-mail.zip'
        release = self.root / 'agent-mail.zip'
        payload = b'x' * (1024 * 1024)
        with zipfile.ZipFile(release, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
            for binary in ('am', 'mcp-agent-mail'):
                with archive.open('release/' + binary, 'w') as member:
                    member.write(f'#!/bin/sh\necho "{binary} streamed"\nexit 0\n#'.encode())
                    for _ in range(25):
                        member.write(payload)
        self.urls[source_url] = str(release)
        self.manifest['tools']['am'] = {
            'file': 'am/missing.tar.gz', 'sha256': '0' * 64, 'bins': ['am', 'mcp-agent-mail'],
            'source': {'url': source_url, 'asset': 'am.zip',
                       'sha256': hashlib.sha256(release.read_bytes()).hexdigest()},
        }
        self.python_fault("""
import resource, sys
if sys.argv[1:2] == ['am']:
    resource.setrlimit(resource.RLIMIT_AS, (48 * 1024 * 1024, 48 * 1024 * 1024))
""")
        output = self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        self.assertIn('am streamed (verified prebuilt)', output)
        for binary in ('am', 'mcp-agent-mail'):
            path = self.home / '.local/bin' / binary
            self.assertGreater(path.stat().st_size, 25 * 1024 * 1024)
            self.assertEqual(subprocess.check_output([path, '--version'], text=True).strip(), binary + ' streamed')

    def test_complete_public_ubs_fallback_installs_helpers_without_lazy_downloads(self):
        helper = tarfile.TarInfo('share/ubs/modules/helpers/offline.py')
        helper.size = len(b'print("offline helper")\n')
        self.bundle('ubs', extra=(helper, b'print("offline helper")\n'))
        entry = self.manifest['tools']['ubs']
        mirrored = self.urls.pop('https://mirror.invalid/v1/' + entry['file'])
        url = 'https://github.com/public/releases/download/cloud/ubs-complete.tar.gz'
        self.urls[url] = mirrored
        entry['source'] = {'url': 'https://upstream.invalid/ubs', 'asset': 'ubs', 'sha256': 'f' * 64}
        entry['fallback'] = {'url': url, 'format': 'acfs-overlay', 'sha256': entry['sha256']}
        output = self.run_setup('ubs')
        self.assertIn('ubs 1.2.3 (verified prebuilt)', output)
        self.assertEqual((self.home / '.local/share/ubs/modules/helpers/offline.py').read_bytes(), b'print("offline helper")\n')
        self.assertEqual((self.root / 'requests').read_text().splitlines(),
                         [MANIFEST_URL, 'https://mirror.invalid/v1/' + entry['file'], url])
        self.assertIn('bundled modules/helpers are ready for offline scans', (self.home / '.acfs/cloud/logs/ubs.log').read_text())
        self.assertNotIn('modules download on first scan', (self.home / '.acfs/cloud/logs/ubs.log').read_text())

    def test_public_overlay_rejects_wrong_hash_unknown_format_and_unsafe_members(self):
        for variant in ('wrong-hash', 'unknown-format', 'symlink', 'traversal'):
            with self.subTest(variant=variant):
                member = tarfile.TarInfo('share/ubs/modules/linked')
                if variant == 'symlink':
                    member.type, member.linkname = tarfile.SYMTYPE, '/tmp'
                elif variant == 'traversal':
                    member.name = 'share/ubs/modules/../../escape'
                code = f'#!/bin/sh\ntouch "{self.root}/executed"\necho ubs-version\n'.encode()
                self.bundle('ubs', content=code, extra=(member, b''))
                entry = self.manifest['tools']['ubs']
                mirrored = self.urls.pop('https://mirror.invalid/v1/' + entry['file'])
                url = 'https://upstream.invalid/ubs-' + variant
                self.urls[url] = mirrored
                entry['fallback'] = {'url': url, 'format': 'unexpected' if variant == 'unknown-format' else 'acfs-overlay',
                                     'sha256': '0' * 64 if variant == 'wrong-hash' else entry['sha256']}
                output = self.run_setup('ubs')
                self.assertFalse((self.root / 'executed').exists())
                self.assertFalse((self.home / '.local/bin/ubs').exists())
                self.assertIn('unsupported public fallback format' if variant == 'unknown-format' else
                              'public overlay checksum' if variant == 'wrong-hash' else 'unsafe archive member', output)

    def test_fallback_zip_rejects_oversized_or_link_binary_before_execution(self):
        for variant in ('oversized', 'symlink'):
            with self.subTest(variant=variant):
                out = io.BytesIO()
                info = zipfile.ZipInfo('br')
                info.create_system = 3
                info.external_attr = (stat.S_IFLNK | 0o777) << 16 if variant == 'symlink' else (stat.S_IFREG | 0o755) << 16
                with zipfile.ZipFile(out, 'w') as archive:
                    archive.writestr(info, f'#!/bin/sh\ntouch "{self.root}/executed"\necho br-version\n')
                data = bytearray(out.getvalue())
                if variant == 'oversized':
                    # A tiny archive advertises an oversized selected payload.
                    # Reject its metadata before attempting to read its body.
                    central = data.index(b'PK\x01\x02')
                    struct.pack_into('<I', data, central + 24, 512 * 1024 * 1024 + 1)
                source_url = 'https://upstream.invalid/br-' + variant + '.zip'
                self.serve(source_url, bytes(data))
                self.manifest['tools']['br'] = {
                    'file': 'br/v1/missing.tar.gz', 'sha256': '0' * 64, 'bins': ['br'],
                    'source': {'url': source_url, 'asset': 'br.zip', 'sha256': hashlib.sha256(data).hexdigest()},
                }
                output = self.run_setup(ACFS_CLOUD_REINSTALL='1')
                self.assertFalse((self.root / 'executed').exists())
                self.assertFalse((self.home / '.local/bin/br').exists())
                self.assertIn('upstream binary', output)

    def test_fallback_zip_installs_expected_regular_binary(self):
        self.bundle('ast-grep')
        entry = self.manifest['tools']['ast-grep']
        self.urls.pop('https://mirror.invalid/v1/' + entry['file'])
        out = io.BytesIO()
        with zipfile.ZipFile(out, 'w') as archive:
            archive.writestr('release/ast-grep', '#!/bin/sh\necho ast-grep-zip-version\n')
            archive.writestr('README', 'Not part of the installed overlay.')
        data = out.getvalue()
        source_url = 'https://upstream.invalid/ast-grep.zip'
        self.serve(source_url, data)
        entry['source'] = {'url': source_url, 'asset': 'ast-grep.zip', 'sha256': hashlib.sha256(data).hexdigest()}
        output = self.run_setup('ast-grep')
        self.assertIn('ast-grep-zip-version (verified prebuilt)', output)
        self.assertTrue((self.home / '.local/bin/ast-grep').is_file())
        self.assertFalse((self.home / '.local/README').exists())

    def test_invalid_manifest_platform_never_downloads_payload(self):
        self.bundle()
        self.manifest['platform'] = 'darwin-arm64'
        self.run_setup()
        self.assertEqual((self.root / 'requests').read_text().splitlines(), [MANIFEST_URL])

    def test_traversal_member_rejected_before_any_execution(self):
        info = tarfile.TarInfo("../../escape")
        info.size = 1
        self.bundle(extra=(info, b"x"))
        self.run_setup()
        self.assertIn("unsafe archive member", (self.home / ".acfs/cloud/logs/br.log").read_text())
        self.assertFalse((self.home / ".local/bin/br").exists())

    def test_symlink_member_rejected(self):
        info = tarfile.TarInfo("share/ubs/modules/linked")
        info.type, info.linkname = tarfile.SYMTYPE, "/tmp"
        self.bundle("ubs", extra=(info, b""))
        self.run_setup("ubs")
        self.assertFalse((self.home / ".local/bin/ubs").exists())

    def test_existing_destination_symlink_is_preserved(self):
        self.bundle()
        target = self.root / "untouched"
        target.write_text("keep")
        (self.home / ".local/bin").mkdir(parents=True)
        (self.home / ".local/bin/br").symlink_to(target)
        self.run_setup(ACFS_CLOUD_REINSTALL="1")
        self.assertEqual(target.read_text(), "keep")
        self.assertTrue((self.home / ".local/bin/br").is_symlink())

    def test_nonworking_binary_is_not_reported_installed(self):
        self.bundle(content=b"#!/bin/sh\necho broken\nexit 1\n")
        self.run_setup()
        self.assertFalse((self.home / ".local/bin/br").exists())
        self.assertIn("Not installed", (self.home / ".claude/CLAUDE.md").read_text())

    def test_staged_version_probe_reaps_detached_output_holder(self):
        pidfile = self.root / 'staged-child'
        child_code = (f'import pathlib, time; pathlib.Path({str(pidfile)!r}).write_text('
                      "pathlib.Path('/proc/self').resolve().name); print('ready', flush=True); time.sleep(20)")
        self.bundle(content=f"""#!{shutil.which('python3')}
import subprocess, sys
if '-stage/bin/' in __file__:
    child = subprocess.Popen([sys.executable, '-c', {child_code!r}], stdout=subprocess.PIPE,
                             text=True, start_new_session=True)
    assert child.stdout.readline().strip() == 'ready'
print('br with background helper')
""".encode())
        output = self.run_setup(ACFS_CLOUD_REQUIRED='1')
        self.assertIn('br with background helper (verified prebuilt)', output)
        self.assertFalse(Path('/proc', pidfile.read_text()).exists())

    def test_excessive_version_output_is_rejected_before_activation_or_reuse(self):
        script = f"#!{shutil.which('python3')}\nprint('br ' + 'x' * 70000)\n"
        self.command('br', script)
        self.bundle(content=script.encode())
        output = self.run_setup(ACFS_CLOUD_REQUIRED='1', expected_status=1)
        self.assertNotIn('(already installed)', output)
        self.assertNotIn('(verified prebuilt)', output)
        self.assertFalse((self.home / '.local/bin/br').exists())
        self.assertLess(len(output), 4096)
        self.assertIn('Not installed', (self.home / '.claude/CLAUDE.md').read_text())

    def test_binary_that_fails_at_installed_path_is_not_reported_working(self):
        self.bundle(content=b'#!/bin/sh\ncase "$0" in *-stage/bin/br) echo br-staged;; *) exit 1;; esac\n')
        output = self.run_setup()
        self.assertNotIn('(verified prebuilt)', output)
        self.assertIn('installed binary verification failed', output)
        self.assertIn('Not installed', (self.home / '.claude/CLAUDE.md').read_text())

    def test_unexecutable_staged_binary_cannot_pass_using_a_path_fallback(self):
        self.command('br', '#!/bin/sh\necho external-br\n')
        self.bundle()
        self.python_fault("""
import pathlib
chmod = pathlib.Path.chmod
def leave_staged_file_unexecutable(path, mode, *args, **kwargs):
    if path.parts[-3:] == ('br-stage', 'bin', 'br'):
        mode = 0o644
    return chmod(path, mode, *args, **kwargs)
pathlib.Path.chmod = leave_staged_file_unexecutable
""")
        self.run_setup(ACFS_CLOUD_REINSTALL='1', ACFS_CLOUD_REQUIRED='1', expected_status=1)
        self.assertFalse((self.home / '.local/bin/br').exists())
        self.assertIn('Not installed', (self.home / '.claude/CLAUDE.md').read_text())

    def test_failed_required_refresh_reports_usable_rollback_in_guide(self):
        installed = self.home / '.local/bin/br'
        installed.parent.mkdir(parents=True)
        installed.write_text('#!/bin/sh\necho br-retained\n')
        installed.chmod(0o755)
        self.bundle(content=b'#!/bin/sh\ncase "$0" in *-stage/bin/br) echo new;; *) exit 1;; esac\n')
        output = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1',
                                ACFS_CLOUD_REQUIRED='1', expected_status=1)
        self.assertIn('installed binary verification failed: br', output)
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        self.assertIn('Refresh failed, but the installed commands still pass', guide)
        self.assertNotIn('Not installed at setup time', guide)
        self.assertEqual(self.probe_from_guide('br').stdout.strip(), 'br-retained')

    def test_failed_refresh_cannot_report_incomplete_agent_mail_as_available(self):
        binary = self.home / '.local/bin/am'
        binary.parent.mkdir(parents=True)
        binary.write_text('#!/bin/sh\necho retained-am\n')
        binary.chmod(0o755)
        self.command('mcp-agent-mail', '#!/bin/sh\necho outside-the-install-prefix\n')
        self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1',
                       ACFS_CLOUD_REQUIRED='1', expected_status=1)
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        self.assertIn('Not installed at setup time:', guide)
        self.assertIn('- `am`:', guide)
        self.assertNotIn('Refresh failed, but the installed commands still pass', guide)

    def test_existing_binary_probe_obeys_whole_job_deadline(self):
        self.command('br', '#!/bin/sh\ntrap "" TERM\nsleep 9\necho br-late\n')
        start = time.monotonic()
        output = self.run_setup(ACFS_CLOUD_TIMEOUT='1')
        self.assertLess(time.monotonic() - start, 5)
        self.assertIn('timed out', output)

    def test_timed_out_probe_leaves_no_orphan_process_group(self):
        pidfile = self.root / 'probe.pid'
        self.command('br', f'''#!{shutil.which('python3')}
import pathlib, signal, time
signal.signal(signal.SIGTERM, signal.SIG_IGN)
# Record the procfs PID, which can differ from getpid() in hosted sandboxes.
pathlib.Path({str(pidfile)!r}).write_text(pathlib.Path('/proc/self').resolve().name)
time.sleep(9)
print('br-late')
''')
        start = time.monotonic()
        output = self.run_setup(ACFS_CLOUD_TIMEOUT='1')
        self.assertLess(time.monotonic() - start, 5)
        self.assertIn('timed out', output)
        pid = int(pidfile.read_text())
        self.assertFalse(Path('/proc', str(pid)).exists(), 'Timed-out version probe was orphaned')

    def test_successful_probe_reaps_children_that_started_a_new_session(self):
        pidfile = self.root / 'detached-probes'
        child_code = (
            f"import pathlib, time; path = pathlib.Path({str(pidfile)!r}); "
            "output = path.open('a'); output.write(pathlib.Path('/proc/self').resolve().name + '\\n'); "
            "output.close(); print('ready', flush=True); time.sleep(9)"
        )
        self.command('br', f'''#!{shutil.which('python3')}
import subprocess, sys
child = subprocess.Popen([sys.executable, '-c', {child_code!r}], stdout=subprocess.PIPE,
                         text=True, start_new_session=True)
assert child.stdout.readline().strip() == 'ready'
print('br-session-child')
''')
        output = self.run_setup()
        self.assertIn('br-session-child (already installed)', output)
        pids = [int(line) for line in pidfile.read_text().splitlines()]
        self.assertTrue(pids, 'Version probe must actually start the child')
        for pid in pids:
            self.assertFalse(Path('/proc', str(pid)).exists(), 'Successful probe left a detached child running')

    def test_bounded_dispatch_rejects_unselected_executables(self):
        source = SCRIPT.read_text().split('cloud_run_bounded() {', 1)[1]
        supervisor = source.split("<<'PY'\n", 1)[1].split('\nPY\n', 1)[0]
        outside = self.root / 'outside-path'
        outside.mkdir()
        invoked = self.root / 'unselected-invoked'
        binary = outside / 'br'
        binary.write_text(f'#!/bin/sh\necho invoked > "{invoked}"\n')
        binary.chmod(0o755)
        claude = outside / 'claude'
        claude.write_bytes(binary.read_bytes())
        claude.chmod(0o755)
        self.command('claude', binary.read_text())
        self.command('am', '#!/bin/sh\necho am-version\n')
        for mode, value in [('version', str(binary)), ('job', 'unselected'),
                            ('mcp-get', str(claude)), ('mcp-add', str(claude))]:
            with self.subTest(mode=mode):
                result = subprocess.run([shutil.which('python3'), '-c', supervisor, '1', '1', mode, value],
                                        env={**os.environ, 'PATH': str(self.bin) + ':/usr/bin:/bin',
                                             'ACFS_CLOUD_TOOL_TABLE': 'unselected|unselected|br'},
                                        capture_output=True, text=True, timeout=5, check=False)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('Unsupported bounded operation', result.stderr)
                self.assertFalse(invoked.exists(), 'Unselected executable must never run')
        for mode, arguments in [('mcp-get', ['/unexpected']),
                                ('mcp-add', ['/storage', '/unexpected']),
                                ('mcp-add', ['relative-storage'])]:
            with self.subTest(mode=mode, arguments=arguments):
                result = subprocess.run([shutil.which('python3'), '-c', supervisor, '1', '1',
                                         mode, str(self.bin / 'claude'), *arguments],
                                        env={**os.environ, 'PATH': str(self.bin) + ':/usr/bin:/bin'},
                                        capture_output=True, text=True, timeout=5, check=False)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(invoked.exists(), 'Unexpected MCP arguments must never launch Claude')

    def test_supervisor_census_handles_outer_procfs_and_missing_children_interface(self):
        self.command('br', '#!/bin/sh\necho br-existing\n')
        source = SCRIPT.read_text().split('cloud_run_bounded() {', 1)[1]
        supervisor = source.split("<<'PY'\n", 1)[1].split('\nPY\n', 1)[0]
        # Exercise the real discovery code without signalling fixture PIDs.
        census = supervisor.split('libc = ctypes.CDLL', 1)[0]
        for outer_namespace in (False, True):
            for children_interface in (False, True):
                with self.subTest(outer_namespace=outer_namespace, children_interface=children_interface):
                    parent, first, second = (1007, 1008, 1009) if outer_namespace else (7, 8, 11)
                    statuses = {
                        '/proc/self/status': f'Pid:\t{parent}\nPPid:\t1\n' +
                            ('NSpid:\t1007\t7\n' if outer_namespace else ''),
                        f'/proc/{first}/status': f'Pid:\t{first}\nPPid:\t{parent}\n' +
                            ('NSpid:\t1008\t8\n' if outer_namespace else ''),
                        f'/proc/{second}/status': f'Pid:\t{second}\nPPid:\t{parent}\n' +
                            ('NSpid:\t1009\t11\t1\n' if outer_namespace else ''),
                        '/proc/90/status': 'Pid:\t90\nPPid:\t2\nNSpid:\tnot-our-child\n',
                        f'/proc/self/task/{parent}/children': f'{first} {second}',
                    }

                    def read_status(path, *args, **kwargs):
                        if str(path) == '/proc/91/status':
                            raise PermissionError('Unrelated process is inaccessible')
                        return statuses[str(path)]

                    paths = [Path(f'/proc/{pid}') for pid in (first, second, 90, 91)]
                    with mock.patch.object(sys, 'argv', ['supervisor', '1', '1', 'version', str(self.bin / 'br')]), \
                            mock.patch.dict(os.environ, {'PATH': str(self.bin) + ':/usr/bin:/bin'}), \
                            mock.patch.object(os, 'getpid', return_value=7), \
                            mock.patch.object(os, 'waitid', return_value=None), \
                            mock.patch.object(Path, 'read_text', read_status), \
                            mock.patch.object(Path, 'exists', return_value=children_interface), \
                            mock.patch.object(Path, 'iterdir', return_value=iter(paths)):
                        namespace = {}
                        exec(compile(census, str(SCRIPT), 'exec'), namespace)
                        with mock.patch.object(Path, 'iterdir', return_value=iter(paths)):
                            self.assertEqual(namespace['children'](), [8, 11])

    def test_blocked_network_keeps_existing_tools_and_reports_missing(self):
        self.command("br", "#!/bin/sh\necho br-existing\n")
        output = self.run_setup("br bv")
        self.assertIn("br-existing (already installed)", output)
        self.assertIn("no source build attempted", output)
        self.assertFalse((self.home / ".local/bin/bv").exists())

    def test_all_existing_tools_need_no_manifest_or_bundle_requests(self):
        binaries = ['br', 'bv', 'am', 'mcp-agent-mail', 'ubs', 'cass', 'cm',
                    'ms', 'ast-grep', 'jsm', 'jfp']
        for binary in binaries:
            self.command(binary, '#!/bin/sh\necho ' + binary + '-existing\n')
        output = self.run_setup(' '.join(b for b in binaries if b != 'mcp-agent-mail'),
                                ACFS_CLOUD_AGENT='generic')
        self.assertFalse((self.root / 'requests').exists(), 'Reusing working tools must not fetch metadata')
        self.assertEqual(output.count('(already installed)'), 10)
        for binary in binaries:
            with self.subTest(binary=binary):
                self.assertEqual(self.probe_from_guide(binary).returncode, 0)

    def test_parallel_installs_share_one_manifest_and_warm_rerun_is_offline(self):
        for tool in ('br', 'bv', 'am'):
            self.bundle(tool)
        first = self.run_setup('br bv am', ACFS_CLOUD_AGENT='generic')
        requests = (self.root / 'requests').read_text().splitlines()
        self.assertEqual(requests.count(MANIFEST_URL), 1)
        self.assertCountEqual(requests, [MANIFEST_URL, *self.urls.keys() - {MANIFEST_URL}])
        self.assertEqual(first.count('(verified prebuilt)'), 3)
        second = self.run_setup('br bv am', ACFS_CLOUD_AGENT='generic')
        self.assertEqual((self.root / 'requests').read_text().splitlines(), requests)
        self.assertEqual(second.count('(already installed)'), 3)
        for binary in ('br', 'bv', 'am', 'mcp-agent-mail'):
            with self.subTest(binary=binary):
                self.assertEqual(self.probe_from_guide(binary).returncode, 0)

    def test_nonworking_existing_tool_still_fetches_manifest_and_repairs(self):
        self.command('br', '#!/bin/sh\nexit 1\n')
        self.bundle()
        output = self.run_setup()
        self.assertIn('br 1.2.3 (verified prebuilt)', output)
        self.assertEqual((self.root / 'requests').read_text().splitlines().count(MANIFEST_URL), 1)
        self.assertEqual((self.home / '.local/bin/br').read_bytes(), b"#!/bin/sh\necho 'br 1.2.3'\n")

    def test_partial_manifest_failure_is_shared_and_never_used_for_installation(self):
        for tool in ('br', 'bv', 'am'):
            self.bundle(tool)
        # A failed transfer may still leave a complete-looking JSON document.
        # Exercise the actual curl exit path, not a parser-only substitute.
        self.command('curl', f'''#!{shutil.which('python3')}
import pathlib, sys
args=sys.argv[1:]
with pathlib.Path({str(self.root / 'requests')!r}).open('a') as output:
    output.write(args[-1] + '\\n')
pathlib.Path(args[args.index('-o')+1]).write_text({json.dumps(self.manifest)!r})
sys.exit(22)
''')
        output = self.run_setup('br bv am', ACFS_CLOUD_AGENT='generic')
        self.assertEqual((self.root / 'requests').read_text().splitlines(), [MANIFEST_URL])
        self.assertEqual(output.count('Could not fetch cloud-mirror.json'), 3)
        for binary in ('br', 'bv', 'am', 'mcp-agent-mail'):
            self.assertFalse((self.home / '.local/bin' / binary).exists())
        self.assertNotIn('(verified prebuilt)', output)

    def test_killed_manifest_fetch_is_not_repeated_by_a_waiter(self):
        self.bundle('br')
        self.bundle('bv')
        # Kill only this controlled curl's parent installer Python process.
        # The kernel releases its flock without giving it a chance to write
        # a failure status. Another selected tool then acquires that lock.
        self.command('curl', f'''#!{shutil.which('python3')}
import json, os, pathlib, signal, sys
root = pathlib.Path({str(self.root)!r})
args = sys.argv[1:]
with (root / 'requests').open('a') as output:
    output.write(args[-1] + '\\n')
mapping = json.loads((root / 'urls.json').read_text())
pathlib.Path(args[args.index('-o') + 1]).write_bytes(pathlib.Path(mapping[args[-1]]).read_bytes())
os.kill(os.getppid(), signal.SIGKILL)
''')
        output = self.run_setup('br bv', ACFS_CLOUD_AGENT='generic')
        self.assertEqual((self.root / 'requests').read_text().splitlines(), [MANIFEST_URL])
        self.assertIn('download was interrupted; rerun setup to retry', output)
        for binary in ('br', 'bv'):
            self.assertFalse((self.home / '.local/bin' / binary).exists())

    def test_manifest_download_and_lock_waits_obey_whole_job_deadline(self):
        self.command('curl', f'''#!{shutil.which('python3')}
import pathlib, sys, time
with pathlib.Path({str(self.root / 'requests')!r}).open('a') as output:
    output.write(sys.argv[-1] + '\\n')
time.sleep(60)
''')
        started = time.monotonic()
        # The fake curl needs time to start and record its request.
        output = self.run_setup('br bv am', ACFS_CLOUD_TIMEOUT='5', ACFS_CLOUD_AGENT='generic')
        self.assertLess(time.monotonic() - started, 30)
        # A job that started a moment later can still get the lock of the stopped
        # one; it reports the interrupted download and does not repeat it.
        timed_out, interrupted = output.count('timed out'), output.count('download was interrupted')
        self.assertGreaterEqual(timed_out, 1, output)
        self.assertEqual(timed_out + interrupted, 3, output)
        self.assertEqual((self.root / 'requests').read_text().splitlines(), [MANIFEST_URL])
        self.assertNotIn('(verified prebuilt)', output)

    def probe_from_guide(self, binary, task_env=None):
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        match = re.search(r'In each task shell, run:?\s*(?:```bash\n([^\n]+)\n```|`([^`]+)`)', guide)
        self.assertIsNotNone(match, 'Guide lacks its PATH instruction')
        command = match.group(1) or match.group(2)
        descriptor, script = tempfile.mkstemp(dir=self.root, prefix='guide-path-probe-', suffix='.sh')
        with os.fdopen(descriptor, 'w') as output:
            output.write(command + '\n"$1" --version\n')
        return subprocess.run(['bash', script, binary],
                              cwd=self.root, env=task_env or self.env,
                              capture_output=True, text=True, timeout=5, check=False)

    def test_reused_private_tools_work_in_a_fresh_task_shell(self):
        tools = [('br', '.cargo/bin'), ('ms', '.bun/bin'), ('bv', 'go/bin')]
        for binary, directory in tools:
            path = self.home / directory / binary
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text('#!/bin/sh\necho ' + binary + '-existing\n')
            path.chmod(0o755)
        self.run_setup('br ms bv', ACFS_CLOUD_AGENT='generic')
        for binary, _ in tools:
            with self.subTest(binary=binary):
                probe = self.probe_from_guide(binary)
                self.assertEqual(probe.returncode, 0, probe.stderr)
                self.assertEqual(probe.stdout.strip(), binary + '-existing')
        self.assertFalse((self.root / 'requests').exists(), 'Working reused tools need no manifest download')

    def test_existing_caller_path_takes_priority_over_private_fallback(self):
        self.command('br', '#!/bin/sh\necho br-caller\n')
        fallback = self.home / '.cargo/bin/br'
        fallback.parent.mkdir(parents=True)
        fallback.write_text('#!/bin/sh\necho br-private\n')
        fallback.chmod(0o755)
        output = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('br-caller (already installed)', output)
        self.assertEqual((self.home / '.local/bin/br').resolve(), self.bin / 'br')
        probe = self.probe_from_guide('br')
        self.assertEqual(probe.returncode, 0, probe.stderr)
        self.assertEqual(probe.stdout.strip(), 'br-caller')

    def test_unselected_existing_go_tool_is_callable_from_guide(self):
        binary = self.home / 'go/bin/bv'
        binary.parent.mkdir(parents=True)
        binary.write_text('#!/bin/sh\necho bv-existing\n')
        binary.chmod(0o755)
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('`bv` (beads_viewer)', (self.home / '.acfs/cloud/AGENTS.md').read_text())
        probe = self.probe_from_guide('bv')
        self.assertEqual(probe.returncode, 0, probe.stderr)
        self.assertEqual(probe.stdout.strip(), 'bv-existing')

    def test_unselected_agent_mail_links_both_commands(self):
        for binary in ('am', 'mcp-agent-mail'):
            source = self.home / '.cargo/bin' / binary
            source.parent.mkdir(parents=True, exist_ok=True)
            source.write_text('#!/bin/sh\necho ' + binary + '-existing\n')
            source.chmod(0o755)
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        for binary in ('am', 'mcp-agent-mail'):
            with self.subTest(binary=binary):
                probe = self.probe_from_guide(binary)
                self.assertEqual(probe.returncode, 0, probe.stderr)
                self.assertEqual(probe.stdout.strip(), binary + '-existing')

    def test_reused_binary_directory_collision_is_preserved(self):
        self.command('br', '#!/bin/sh\necho br-existing\n')
        destination = self.home / '.local/bin/br'
        destination.mkdir(parents=True)
        (destination / 'keep').write_text('existing contents')
        output = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('existing binary could not be linked onto PATH', output)
        self.assertEqual(sorted(path.name for path in destination.iterdir()), ['keep'])
        self.assertEqual((destination / 'keep').read_text(), 'existing contents')

    def test_reused_binary_does_not_write_through_symlinked_bin_directory(self):
        self.command('br', '#!/bin/sh\necho br-existing\n')
        external = self.root / 'external-bin'
        external.mkdir()
        (self.home / '.local').mkdir()
        (self.home / '.local/bin').symlink_to(external, target_is_directory=True)
        output = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('existing binary could not be linked onto PATH', output)
        self.assertEqual(list(external.iterdir()), [])
        self.assertTrue((self.home / '.local/bin').is_symlink())

    def test_existing_relative_path_tool_is_linked_absolutely(self):
        source = self.root / 'relative-bin/br'
        source.parent.mkdir()
        source.write_text('#!/bin/sh\necho br-relative\n')
        source.chmod(0o755)
        task_env = dict(self.env)
        self.env['PATH'] = 'relative-bin:' + self.env['PATH']
        self.run_setup(cwd=self.root, ACFS_CLOUD_AGENT='generic')
        link = self.home / '.local/bin/br'
        self.assertEqual(link.readlink(), source)
        probe = self.probe_from_guide('br', task_env)
        self.assertEqual(probe.returncode, 0, probe.stderr)
        self.assertEqual(probe.stdout.strip(), 'br-relative')

    def test_generated_path_command_handles_backticks_in_home(self):
        self.home = self.root / 'home with `literal` ticks'
        self.home.mkdir()
        self.env['HOME'] = str(self.home)
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        probe = self.probe_from_guide('br')
        self.assertEqual(probe.returncode, 0, probe.stderr)
        self.assertEqual(probe.stdout.strip(), 'br 1.2.3')

    def test_reused_binary_must_work_through_its_new_alias(self):
        source = self.home / '.cargo/bin/br'
        source.parent.mkdir(parents=True)
        source.write_text('#!/bin/sh\ncase "$0" in */.cargo/bin/br) echo br-private;; *) exit 9;; esac\n')
        source.chmod(0o755)
        output = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('existing binary could not be linked onto PATH', output)
        self.assertNotIn('br-private (already installed)', output)
        self.assertNotIn('`br` (beads_rust)', (self.home / '.acfs/cloud/AGENTS.md').read_text())

    def test_unselected_tool_with_nonworking_alias_is_not_claimed_ready(self):
        source = self.home / 'go/bin/bv'
        source.parent.mkdir(parents=True)
        source.write_text('#!/bin/sh\ncase "$0" in */go/bin/bv) echo bv-private;; *) exit 9;; esac\n')
        source.chmod(0o755)
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        self.assertIn('existing binary could not be linked onto PATH', guide)
        self.assertNotIn('`bv` (beads_viewer)', guide)

    def test_proxy_connect_denial_names_network_setting(self):
        self.bundle()
        self.urls.pop('https://mirror.invalid/v1/' + self.manifest['tools']['br']['file'])
        output = self.run_setup()
        self.assertNotIn('is blocked by this environment', output)
        (self.root / 'deny-connect').write_text('403')
        output = self.run_setup()
        log = (self.home / '.acfs/cloud/logs/br.log').read_text()
        self.assertIn('mirror.invalid is blocked by this environment', log)
        self.assertIn('set Full or allow it in Custom', log)
        self.assertIn('mirror.invalid is blocked by this environment', output)
        guide = (self.home / '.claude/CLAUDE.md').read_text()
        self.assertIn('mirror.invalid is blocked by this environment', guide)
        self.assertIn('set Full or allow it in Custom', guide)

    def test_partial_rerun_preserves_guide_and_previous_tools(self):
        self.bundle()
        (self.home / ".claude").mkdir()
        guide = self.home / ".claude/CLAUDE.md"
        guide.write_text("Keep this preference.\n")
        self.run_setup()
        self.bundle("bv")
        self.run_setup("bv")
        self.run_setup("bv")
        text = guide.read_text()
        self.assertTrue(text.startswith("Keep this preference.\n\n<!-- BEGIN"))
        self.assertEqual(text.count("<!-- BEGIN"), 1)
        self.assertIn("`br`", text)
        self.assertIn("`bv`", text)

    def test_malformed_managed_markers_preserve_all_user_instructions(self):
        self.bundle()
        (self.home / '.claude').mkdir()
        guide = self.home / '.claude/CLAUDE.md'
        begin = '<!-- BEGIN ACFS CLOUD TOOLS (managed by claude-code-web-setup.sh) -->'
        end = '<!-- END ACFS CLOUD TOOLS -->'
        for markers in (begin, end, begin + '\n' + begin + '\n' + end):
            original = 'My instructions.\n' + markers + '\nKeep these too.\n'
            guide.write_text(original)
            with self.subTest(markers=markers):
                output = self.run_setup()
                self.assertEqual(guide.read_text(), original)
                self.assertIn('Unbalanced ACFS guide markers', output)

    def test_symlinked_guide_preserves_target_and_retains_new_guide(self):
        self.bundle()
        (self.home / '.claude').mkdir()
        target = self.root / 'private-instructions'
        target.write_text('Keep these private instructions.\n')
        guide = self.home / '.claude/CLAUDE.md'
        guide.symlink_to(target)
        output = self.run_setup()
        self.assertEqual(target.read_text(), 'Keep these private instructions.\n')
        self.assertTrue(guide.is_symlink())
        self.assertIn('Could not publish the tool guide', output)
        candidates = list((self.root / 'tmp').glob('acfs-cloud.*/tool-guide.md'))
        self.assertEqual(len(candidates), 1)
        self.assertIn('`br`', candidates[0].read_text())

    def test_guide_update_is_atomic_and_preserves_permissions(self):
        self.bundle()
        (self.home / '.claude').mkdir()
        guide = self.home / '.claude/CLAUDE.md'
        guide.write_text('Keep my instructions.\n')
        guide.chmod(0o640)
        # An existing reader must continue seeing the complete old file while
        # a new reader gets the complete replacement, never a truncated file.
        with guide.open('rb') as old_reader:
            self.run_setup()
            self.assertEqual(old_reader.read(), b'Keep my instructions.\n')
        self.assertTrue(guide.read_text().startswith('Keep my instructions.\n\n<!-- BEGIN'))
        self.assertEqual(guide.stat().st_mode & 0o777, 0o640)

    def test_failed_atomic_guide_publication_preserves_original(self):
        self.bundle()
        (self.home / '.claude').mkdir()
        guide = self.home / '.claude/CLAUDE.md'
        guide.write_text('Do not truncate this guide.\n')
        # Inject a filesystem rename failure into the actual Python process,
        # after its candidate was written; the real Bash entrypoint still runs.
        python = shutil.which('python3')
        fault_bin = self.root / 'fault-bin'
        fault_bin.mkdir()
        wrapper = fault_bin / 'python3'
        wrapper.write_text(f'''#!{python}
import os, sys
source = sys.stdin.read()
sys.argv = sys.argv[1:]
if 'ACFS atomic tool guide' in source:
    def refused(*args, **kwargs):
        raise OSError('injected publication failure')
    os.replace = refused
exec(compile(source, '<setup-python>', 'exec'))
''')
        wrapper.chmod(0o755)
        self.env['PATH'] = str(fault_bin) + ':' + self.env['PATH']
        output = self.run_setup()
        self.assertEqual(guide.read_text(), 'Do not truncate this guide.\n')
        self.assertIn('injected publication failure', output)
        candidates = list(guide.parent.glob('.*.acfs-*.tmp'))
        self.assertEqual(len(candidates), 1)
        self.assertIn('`br`', candidates[0].read_text())

    def test_concurrent_instruction_edit_is_preserved(self):
        self.bundle()
        (self.home / '.claude').mkdir()
        guide = self.home / '.claude/CLAUDE.md'
        guide.write_text('Original instructions.\n')
        fault_bin = self.root / 'concurrent-bin'
        fault_bin.mkdir()
        wrapper = fault_bin / 'python3'
        wrapper.write_text(f'''#!{shutil.which('python3')}
import os, sys
source = sys.stdin.read()
sys.argv = sys.argv[1:]
if 'ACFS atomic tool guide' in source:
    original_fsync = os.fsync
    def concurrent_write(fd):
        original_fsync(fd)
        with open({str(guide)!r}, 'a') as guide:
            guide.write('Concurrent instructions.\\n')
    os.fsync = concurrent_write
exec(compile(source, '<setup-python>', 'exec'))
''')
        wrapper.chmod(0o755)
        self.env['PATH'] = str(fault_bin) + ':' + self.env['PATH']
        output = self.run_setup()
        self.assertEqual(guide.read_text(), 'Original instructions.\nConcurrent instructions.\n')
        self.assertIn('Instructions changed while preparing the guide', output)

    def test_codex_failed_guide_publication_does_not_create_skill(self):
        self.bundle()
        guide = self.home / '.codex/AGENTS.md'
        guide.parent.mkdir()
        original = 'Existing instructions.\n<!-- BEGIN ACFS CLOUD TOOLS (managed by claude-code-web-setup.sh) -->\n'
        guide.write_text(original)
        skill = self.home / '.agents/skills/acfs-cloud-tools'
        self.run_setup(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_SKILL_DIR=str(skill))
        self.assertEqual(guide.read_text(), original)
        self.assertFalse((skill / 'SKILL.md').exists())

    def test_symlinked_log_destinations_are_preserved_before_setup(self):
        self.bundle()
        for name in ('setup.log', 'logs/br.log'):
            with self.subTest(name=name):
                root = self.root / name.replace('/', '-')
                state = root / '.acfs/cloud'
                log = state / name
                log.parent.mkdir(parents=True)
                target = root / 'user-data'
                target.write_text('Keep these unrelated data.\n')
                log.symlink_to(target)
                output = self.run_setup(ACFS_CLOUD_ROOT=str(root), ACFS_CLOUD_AGENT='generic')
                self.assertEqual(target.read_text(), 'Keep these unrelated data.\n')
                self.assertTrue(log.is_symlink())
                self.assertIn('Unsafe cloud log destination', output)
                self.assertFalse((root / '.local/bin/br').exists())

    def test_hardlinked_log_destinations_preserve_target_bytes_and_mode(self):
        self.bundle('br')
        self.bundle('am')
        self.command('claude', '#!/bin/sh\necho diagnostic\n')
        for name in ('setup.log', 'logs/br.log', 'logs/mcp.log'):
            with self.subTest(name=name):
                root = self.root / ('hardlinked-' + name.replace('/', '-'))
                log = root / '.acfs/cloud' / name
                log.parent.mkdir(parents=True)
                target = root / 'user-data'
                original = b'Keep these unrelated data.\n'
                target.write_bytes(original)
                target.chmod(0o640)
                os.link(target, log)
                output = self.run_setup('br am', ACFS_CLOUD_ROOT=str(root))
                self.assertEqual(target.read_bytes(), original)
                self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o640)
                self.assertEqual(log.stat().st_ino, target.stat().st_ino)
                self.assertEqual(log.stat().st_nlink, 2)
                self.assertIn('Unsafe cloud log destination', output)
                self.assertFalse((root / '.local/bin/br').exists())
        self.assertFalse((self.root / 'requests').exists(), 'Unsafe logs must fail before downloads')

    def test_legacy_mcp_config_in_linked_parent_is_preserved(self):
        self.bundle('am')
        self.command('claude', '#!/bin/sh\necho called >> "$TMPDIR/mcp-invoked"\n[ "$2" = get ]\n')
        external = self.root / 'existing user config'
        external.mkdir()
        config = external / '.claude.json'
        original = json.dumps({'mcpServers': {'mcp-agent-mail': {
            'command': str(self.home / '.local/bin/mcp-agent-mail'), 'args': []}}}).encode()
        config.write_bytes(original)
        config.chmod(0o600)
        directory = self.home / 'linked-claude'
        directory.symlink_to(external, target_is_directory=True)
        output = self.run_setup('am', CLAUDE_CONFIG_DIR=str(directory))
        self.assertEqual(config.read_bytes(), original)
        self.assertEqual(stat.S_IMODE(config.stat().st_mode), 0o600)
        self.assertTrue(directory.is_symlink())
        self.assertFalse((self.root / 'tmp/mcp-invoked').exists())
        self.assertIn('Could not migrate legacy Agent Mail registration', output)

    def test_legacy_mcp_migration_preserves_concurrent_mode_change(self):
        self.bundle('am')
        self.command('claude', '#!/bin/sh\necho called >> "$TMPDIR/mcp-invoked"\n[ "$2" = get ]\n')
        config = self.home / '.claude.json'
        original = json.dumps({'mcpServers': {'mcp-agent-mail': {
            'command': str(self.home / '.local/bin/mcp-agent-mail'), 'args': []}}}).encode()
        config.write_bytes(original)
        config.chmod(0o600)
        fault_bin = self.root / 'mode-change-bin'
        fault_bin.mkdir()
        wrapper = fault_bin / 'python3'
        wrapper.write_text(f'''#!{shutil.which('python3')}
import os, pathlib, sys
if len(sys.argv) < 2 or sys.argv[1] != '-':
    os.execv({shutil.which('python3')!r}, [{shutil.which('python3')!r}, *sys.argv[1:]])
source = sys.stdin.read()
sys.argv = sys.argv[1:]
if 'Migrated legacy ACFS registration' in source:
    original_chmod = pathlib.Path.chmod
    def concurrent_mode(path, mode, *args, **kwargs):
        if path.name.startswith('.claude.json.acfs-') and path.name.endswith('.tmp'):
            os.chmod({str(config)!r}, 0o640)
        return original_chmod(path, mode, *args, **kwargs)
    pathlib.Path.chmod = concurrent_mode
exec(compile(source, '<setup-python>', 'exec'))
''')
        wrapper.chmod(0o755)
        self.env['PATH'] = str(fault_bin) + ':' + self.env['PATH']
        output = self.run_setup('am')
        self.assertEqual(config.read_bytes(), original)
        self.assertEqual(stat.S_IMODE(config.stat().st_mode), 0o640)
        self.assertFalse((self.root / 'tmp/mcp-invoked').exists())
        self.assertIn('Could not migrate legacy Agent Mail registration', output)

    def test_mcp_diagnostics_are_private_even_when_log_already_exists(self):
        self.bundle('am')
        log = self.home / '.acfs/cloud/logs/mcp.log'
        log.parent.mkdir(parents=True)
        log.write_text('Previous diagnostic.\n')
        log.chmod(0o644)
        self.command('claude', '#!/bin/sh\necho custom-environment-diagnostic\n')
        self.run_setup('am')
        self.assertIn('custom-environment-diagnostic', log.read_text())
        self.assertEqual(log.stat().st_mode & 0o777, 0o600)

    def test_partial_rerun_does_not_claim_incomplete_agent_mail(self):
        self.command('am', '#!/bin/sh\necho am-existing\n')
        self.bundle()
        self.run_setup()
        self.assertNotIn('`am` / `mcp-agent-mail`', (self.home / '.claude/CLAUDE.md').read_text())

    def test_download_job_deadline_is_real(self):
        self.bundle()
        entry = self.manifest["tools"]["br"]
        self.urls["https://mirror.invalid/v1/hang"] = self.urls["https://mirror.invalid/v1/" + entry["file"]]
        entry["file"] = "hang"
        start = time.monotonic()
        output = self.run_setup(ACFS_CLOUD_TIMEOUT="1")
        self.assertLess(time.monotonic() - start, 8)
        self.assertIn("timed out", output)

    def test_agent_mail_registration_failure_is_truthful(self):
        self.bundle("am")
        self.command("claude", "#!/bin/sh\nexit 1\n")
        output = self.run_setup("am")
        self.assertIn("Could not register Agent Mail", output)
        self.assertNotIn("Registered as the stdio", (self.home / ".claude/CLAUDE.md").read_text())
        self.assertTrue((self.home / ".local/bin/mcp-agent-mail").is_file())

    def check_mcp_registration_children(self, existing=False, hanging=None):
        self.bundle('am')
        scenario = self.root / ('mcp-' + (hanging or ('existing' if existing else 'new')))
        scenario.mkdir()
        events = scenario / 'processes.jsonl'
        stop = scenario / 'stop'
        child_code = f'''
import json, pathlib, signal, sys, time
signal.signal(signal.SIGTERM, signal.SIG_IGN)
with pathlib.Path({str(events)!r}).open('a') as output:
    output.write(json.dumps({{'role': 'child', 'operation': sys.argv[1],
                             'pid': pathlib.Path('/proc/self').resolve().name}}) + '\\n')
print('ready', flush=True)
deadline = time.monotonic() + 60
while not pathlib.Path({str(stop)!r}).exists() and time.monotonic() < deadline:
    time.sleep(0.01)
'''
        self.command('claude', f'''#!{shutil.which('python3')}
import json, pathlib, signal, subprocess, sys, time
operation = sys.argv[2]
signal.signal(signal.SIGTERM, signal.SIG_IGN)
with pathlib.Path({str(events)!r}).open('a') as output:
    output.write(json.dumps({{'role': 'parent', 'operation': operation,
                             'pid': pathlib.Path('/proc/self').resolve().name,
                             'started': time.monotonic()}}) + '\\n')
child = subprocess.Popen([sys.executable, '-c', {child_code!r}, operation],
                         stdout=subprocess.PIPE, text=True, start_new_session=True)
assert child.stdout.readline().strip() == 'ready'
if operation == {hanging!r}:
    deadline = time.monotonic() + 60
    while not pathlib.Path({str(stop)!r}).exists() and time.monotonic() < deadline:
        time.sleep(0.01)
sys.exit(0 if operation == 'add' or {existing!r} else 1)
''')
        try:
            if hanging:
                # Measure the real supervisor's return, excluding guide writes
                # and the rest of setup. The successful get/add cases above
                # still exercise the whole entrypoint and its command routing.
                self.command('am', '#!/bin/sh\necho am-fixture\n')
                source = SCRIPT.read_text().split('cloud_run_bounded() {', 1)[1]
                supervisor = source.split("<<'PY'\n", 1)[1].split('\nPY\n', 1)[0]
                budget = 5 if hanging == 'get' else 10
                result = subprocess.run([shutil.which('python3'), '-c', supervisor,
                                         str(budget), '1', 'mcp-' + hanging, str(self.bin / 'claude')],
                                        env=self.env, stdin=subprocess.DEVNULL, capture_output=True,
                                        text=True, timeout=budget + 3, check=False)
                self.assertEqual(result.returncode, 124, result.stderr)
            else:
                output = self.run_setup('am')
            finished = time.monotonic()
            records = [parse_json_report(line) for line in events.read_text().splitlines()]
            parents = [record for record in records if record['role'] == 'parent']
            expected = [hanging] if hanging else ['get'] if existing else ['get', 'add']
            self.assertEqual([record['operation'] for record in parents], expected)
            self.assertEqual(len(records), len(expected) * 2,
                             'Every MCP command must actually start its detached child')
            for record in records:
                self.assertFalse(Path('/proc', record['pid']).exists(),
                                 f"MCP {record['operation']} left its {record['role']} running")
            if hanging:
                started = parents[0]['started']
                self.assertGreaterEqual(finished - started, budget)
                self.assertLess(finished - started, budget + 2,
                                'Keep the original command deadline and one-second kill grace')
            else:
                expected_message = ('Existing Agent Mail MCP registration retained' if existing else
                                    'Registered Agent Mail')
                self.assertIn(expected_message, output)
        finally:
            # A failing pre-fix run must release only this fixture's processes.
            # Keep all diagnostic files, including this cooperative stop signal.
            stop.touch()

    def test_successful_mcp_get_reaps_detached_children(self):
        self.check_mcp_registration_children(existing=True)

    def test_failed_mcp_get_and_successful_add_reap_detached_children(self):
        self.check_mcp_registration_children()

    def test_term_resistant_mcp_commands_keep_original_deadlines(self):
        for operation in ('get', 'add'):
            with self.subTest(operation=operation):
                self.check_mcp_registration_children(hanging=operation)

    def test_registers_agent_mail_without_removing_user_configuration(self):
        self.bundle('am')
        self.command('claude', f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{self.root}/mcp-calls"\n[ "$2" = add ]\n')
        output = self.run_setup('am')
        calls = (self.root / 'mcp-calls').read_text()
        self.assertIn('mcp add --scope user mcp-agent-mail -- ', calls)
        self.assertIn('/am serve-stdio', calls)
        self.assertNotIn('remove', calls)
        self.assertIn('Registered Agent Mail', output)

    def test_new_custom_root_mcp_registration_retains_writable_storage(self):
        self.bundle('am')
        calls = self.root / 'mcp-arguments.jsonl'
        self.command('claude', f'''#!{shutil.which('python3')}
import json, pathlib, sys
with pathlib.Path({str(calls)!r}).open('a') as output:
    output.write(json.dumps(sys.argv[1:]) + '\\n')
sys.exit(0 if sys.argv[2] == 'add' else 1)
''')
        custom = self.root / 'workspace tools `literal` $root'
        configured = str(self.root / 'configured mail `literal` $archive')
        xdg = str(self.root / 'configured XDG data')
        secret = 'postgresql://private-credential.invalid/never-copy'
        cases = (
            ('custom', {'ACFS_CLOUD_ROOT': str(custom)},
             str(custom / '.local/share/mcp-agent-mail/git_mailbox_repo')),
            ('configured', {'ACFS_CLOUD_ROOT': str(custom), 'STORAGE_ROOT': configured,
                            'XDG_DATA_HOME': xdg}, configured),
            ('xdg', {'ACFS_CLOUD_ROOT': str(custom), 'XDG_DATA_HOME': xdg},
             str(Path(xdg) / 'mcp-agent-mail/git_mailbox_repo')),
            ('relative', {'ACFS_CLOUD_ROOT': str(custom), 'STORAGE_ROOT': 'mailbox relative'},
             str(self.root / 'mailbox relative')),
            ('default', {}, None),
        )
        for label, options, expected in cases:
            with self.subTest(case=label):
                self.run_setup('am', cwd=self.root, DATABASE_URL=secret, **options)
                args = [parse_json_report(line) for line in calls.read_text().splitlines()][-1]
                self.assertEqual(args[:4], ['mcp', 'add', '--scope', 'user'])
                self.assertEqual(args[-1], 'serve-stdio')
                if expected is None:
                    self.assertNotIn('--env', args)
                else:
                    self.assertIn('--env', args)
                    self.assertEqual(args[args.index('--env') + 1], 'STORAGE_ROOT=' + expected)
                    self.assertTrue(Path(expected).is_dir())
                self.assertNotIn(secret, json.dumps(args))
                root = Path(options.get('ACFS_CLOUD_ROOT', str(self.home)))
                self.assertNotIn(secret, (root / '.acfs/cloud/logs/mcp.log').read_text())

    def test_custom_root_mcp_keeps_existing_registration_and_environment(self):
        self.bundle('am')
        calls = self.root / 'mcp-calls'
        self.command('claude', f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{calls}"\n[ "$2" = get ]\n')
        config = self.home / '.claude.json'
        original = json.dumps({'mcpServers': {'mcp-agent-mail': {
            'type': 'stdio', 'command': '/custom/agent-mail', 'args': ['--custom'],
            'env': {'STORAGE_ROOT': '/custom/archive', 'DATABASE_URL': 'private-existing-value'}}}}).encode()
        config.write_bytes(original)
        self.run_setup('am', ACFS_CLOUD_ROOT=str(self.root / 'private-tools'),
                       STORAGE_ROOT=str(self.root / 'other-archive'))
        self.assertEqual(config.read_bytes(), original)
        self.assertNotIn('add', calls.read_text())

    def check_default_root_mailbox_handoff(self, options, expected):
        binary = b'#!/bin/sh\nif [ "$1" = --version ]; then echo "am 1.2.3"; else printf "%s" "$STORAGE_ROOT"; fi\n'
        self.bundle('am', content=binary)
        calls = self.root / 'mcp-arguments.jsonl'
        self.command('claude', f'''#!{shutil.which('python3')}
import json, pathlib, sys
with pathlib.Path({str(calls)!r}).open('a') as output:
    output.write(json.dumps(sys.argv[1:]) + '\\n')
sys.exit(0 if sys.argv[2] == 'add' else 1)
''')
        secret = 'postgresql://setup-only-secret/never-persist'
        self.run_setup('am', cwd=self.root, DATABASE_URL=secret, **options)
        args = parse_json_report(calls.read_text().splitlines()[-1])
        self.assertIn('--env', args)
        self.assertEqual(args[args.index('--env') + 1], 'STORAGE_ROOT=' + str(expected))
        self.assertTrue(expected.is_dir())
        guide = self.home / '.claude/CLAUDE.md'
        original = guide.read_text()
        self.assertNotIn(secret, original)
        self.assertNotIn(secret, (self.home / '.acfs/cloud/logs/mcp.log').read_text())
        blocks = re.findall(r'```bash\n(.*?)\n```', original, re.S)
        path = next(block for block in blocks if block.startswith('export PATH='))
        example = next(block for block in blocks if block.startswith('STORAGE_ROOT='))
        session = next(block for block in blocks if 'am_session=' in block)
        self.assertIn(example.split(' am --help')[0] + ' am macros start-session', session)
        script = self.root / 'default-root-mailbox-help.sh'
        script.write_text(path + '\n' + example +
                          '\nprintf "\\n%s\\n%s" "${STORAGE_ROOT-}" "${DATABASE_URL-}"\n')
        later = self.root / 'later task'
        later.mkdir()
        for override in ('', str(self.root / 'task-selected mailbox')):
            with self.subTest(task_override=override):
                task_env = {**self.env, 'DATABASE_URL': 'task-database'}
                if override:
                    task_env['STORAGE_ROOT'] = override
                probe = subprocess.run(['bash', str(script)], cwd=later, env=task_env,
                                       text=True, capture_output=True, timeout=5)
                self.assertEqual(probe.returncode, 0, probe.stderr)
                self.assertEqual(probe.stdout, (override or str(expected)) + '\n' + override + '\ntask-database')
        # Execute the generated rerun without the setup-field overrides. It
        # must update the same guide and registration, with no reinstall.
        result, _ = self.run_generated_rerun(original)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('am 1.2.3 (already installed)', result.stderr)
        self.assertEqual(guide.read_text(), original)
        args = parse_json_report(calls.read_text().splitlines()[-1])
        self.assertEqual(args[args.index('--env') + 1], 'STORAGE_ROOT=' + str(expected))

    def test_default_root_mailbox_override_survives_task_and_rerun(self):
        expected = self.root / "selected mailbox ' `literal` $root"
        self.check_default_root_mailbox_handoff({'STORAGE_ROOT': str(expected)}, expected)

    def test_default_root_relative_mailbox_survives_task_and_rerun(self):
        self.check_default_root_mailbox_handoff({'STORAGE_ROOT': 'relative archive'},
                                               self.root / 'relative archive')

    def test_default_root_xdg_mailbox_survives_task_and_rerun(self):
        self.check_default_root_mailbox_handoff({'XDG_DATA_HOME': 'relative setup XDG'},
                                               self.root / 'relative setup XDG/mcp-agent-mail/git_mailbox_repo')

    def test_guide_keeps_setup_mailbox_when_later_task_has_no_overrides(self):
        binary = b'#!/bin/sh\nif [ "$1" = --version ]; then echo "am 1.2.3"; else printf "%s" "$STORAGE_ROOT"; fi\n'
        self.bundle('am', content=binary)
        self.command('claude', '#!/bin/sh\n[ "$2" = add ]\n')
        task = self.root / 'later task'
        task.mkdir()
        cases = (
            ('explicit', {'STORAGE_ROOT': str(self.root / "archive ' `literal` $root")},
             self.root / "archive ' `literal` $root"),
            ('relative', {'STORAGE_ROOT': 'relative archive'}, self.root / 'relative archive'),
            ('xdg', {'XDG_DATA_HOME': str(self.root / 'setup XDG')},
             self.root / 'setup XDG/mcp-agent-mail/git_mailbox_repo'),
            ('relative-xdg', {'XDG_DATA_HOME': 'relative XDG'},
             self.root / 'relative XDG/mcp-agent-mail/git_mailbox_repo'),
        )
        for label, options, expected in cases:
            with self.subTest(case=label):
                custom = self.root / ('tools-' + label)
                self.run_setup('am', cwd=self.root, ACFS_CLOUD_ROOT=str(custom), **options)
                guide = (self.home / '.claude/CLAUDE.md').read_text()
                blocks = re.findall(r'```bash\n(.*?)\n```', guide, re.S)
                path = next(block for block in blocks if block.startswith('export PATH='))
                example = next(block for block in blocks if block.startswith('STORAGE_ROOT='))
                script = self.root / ('mailbox-help-' + label + '.sh')
                with script.open('x') as output:
                    output.write(path + '\n' + example + '\n')
                result = subprocess.run(['bash', str(script)], cwd=task,
                                        env=self.env, text=True, capture_output=True, timeout=5)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, str(expected))
                # The session recipe must use the same default as the help
                # example, even when its setup environment is no longer set.
                session = next(block for block in blocks if 'am_session=' in block)
                self.assertIn(example.split(' am --help')[0] + ' am macros start-session', session)

    def test_rerun_keeps_setup_mailbox_and_current_task_override(self):
        self.bundle('am')
        custom = self.root / 'custom root'
        expected = self.root / "selected mailbox ' `literal` $root"
        self.run_setup('am', cwd=self.root, ACFS_CLOUD_ROOT=str(custom),
                       STORAGE_ROOT=str(expected), ACFS_CLOUD_AGENT='generic')
        guide = (custom / '.acfs/cloud/AGENTS.md').read_text()
        body = b'#!/bin/sh\nprintf "%s\\0%s\\0%s" "$STORAGE_ROOT" "${DATABASE_URL-}" "${XDG_DATA_HOME-}"\n'
        result, _ = self.run_generated_rerun(guide, bootstrap_body=body)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, str(expected) + '\0\0')
        current = str(self.root / 'task-selected archive')
        self.env['STORAGE_ROOT'] = current
        self.env['DATABASE_URL'] = 'private-current-database'
        self.env['XDG_DATA_HOME'] = str(self.root / 'task XDG')
        result, _ = self.run_generated_rerun(guide, bootstrap_body=body)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, '\0'.join((current, 'private-current-database', self.env['XDG_DATA_HOME'])))

    def test_actual_rerun_reuses_mailbox_without_setup_xdg_or_database(self):
        binary = b'#!/bin/sh\nif [ "$1" = --version ]; then echo "am 1.2.3"; else printf "%s" "$STORAGE_ROOT"; fi\n'
        self.bundle('am', content=binary)
        custom = self.root / 'rerun tools'
        secret = 'postgresql://setup-only-secret/never-persist'
        self.run_setup('am', cwd=self.root, ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_ROOT=str(custom),
                       XDG_DATA_HOME='relative setup data', DATABASE_URL=secret)
        guide = custom / '.acfs/cloud/AGENTS.md'
        original = guide.read_text()
        self.assertNotIn(secret, original)
        result, _ = self.run_generated_rerun(original)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('am 1.2.3 (already installed)', result.stderr)
        content = guide.read_text()
        self.assertEqual(content, original)
        self.assertNotIn(secret, content)
        blocks = re.findall(r'```bash\n(.*?)\n```', content, re.S)
        path = next(block for block in blocks if block.startswith('export PATH='))
        example = next(block for block in blocks if block.startswith('STORAGE_ROOT='))
        later = self.root / 'different task directory'
        later.mkdir()
        script = self.root / 'rerun-mailbox-help.sh'
        with script.open('x') as output:
            output.write(path + '\n' + example + '\n')
        probe = subprocess.run(['bash', str(script)], cwd=later,
                               env=self.env, text=True, capture_output=True, timeout=5)
        self.assertEqual(probe.returncode, 0, probe.stderr)
        self.assertEqual(probe.stdout, str(self.root / 'relative setup data/mcp-agent-mail/git_mailbox_repo'))

    def test_new_mcp_registration_preserves_symlinked_or_colliding_storage(self):
        self.bundle('am')
        calls = self.root / 'mcp-calls'
        self.command('claude', f'#!/bin/sh\nprintf "%s\\n" "$*" >> "{calls}"\n[ "$2" = add ]\n')
        original = self.root / 'original-storage'
        original.mkdir()
        sentinel = original / 'keep.txt'
        sentinel.write_bytes(b'Existing archive content.\n')
        linked = self.root / 'linked-storage'
        linked.symlink_to(original, target_is_directory=True)
        collision = self.root / 'colliding-storage'
        collision.write_bytes(b'Existing storage-path file.\n')
        for storage in (linked, linked / 'new-child', collision):
            with self.subTest(storage=storage):
                output = self.run_setup('am', ACFS_CLOUD_ROOT=str(self.root / 'private-tools'),
                                        STORAGE_ROOT=str(storage))
                self.assertIn('Could not register Agent Mail', output)
                self.assertNotIn('add', calls.read_text())
                self.assertEqual(list(original.iterdir()), [sentinel])
                self.assertEqual(sentinel.read_bytes(), b'Existing archive content.\n')
                self.assertEqual(collision.read_bytes(), b'Existing storage-path file.\n')

    def test_migrates_only_old_acfs_registration_and_retains_backup(self):
        self.bundle('am')
        self.command('claude', '#!/bin/sh\n[ "$2" = get ]\n')
        config = self.home / '.claude.json'
        original = {'preferences': {'theme': 'dark'}, 'mcpServers': {
            'mcp-agent-mail': {'type': 'stdio', 'command': str(self.home / '.local/bin/mcp-agent-mail'), 'args': [], 'env': {'KEEP': 'value'}},
            'another-server': {'command': 'keep', 'args': ['original']}}}
        config.write_text(json.dumps(original))
        config.chmod(0o600)
        # Root setup must preserve a different session user's ownership too.
        # The same case runs without privilege in the ordinary Linux suite.
        if os.geteuid() == 0:
            os.chown(config, 1000, 1000)
        metadata = config.stat()
        before = config.read_bytes()
        self.run_setup('am')
        migrated = parse_json_report(config.read_text())
        self.assertEqual(migrated['preferences'], original['preferences'])
        self.assertEqual(migrated['mcpServers']['another-server'], original['mcpServers']['another-server'])
        self.assertEqual(migrated['mcpServers']['mcp-agent-mail']['env'], {'KEEP': 'value'})
        self.assertEqual(migrated['mcpServers']['mcp-agent-mail']['args'], ['serve-stdio'])
        self.assertEqual(config.stat().st_mode & 0o777, 0o600)
        self.assertEqual((config.stat().st_uid, config.stat().st_gid), (metadata.st_uid, metadata.st_gid))
        backups = list((self.root / 'tmp').glob('acfs-cloud.*/claude.json.before-stdio-fix'))
        self.assertEqual(len(backups), 1)
        self.assertEqual(backups[0].read_bytes(), before)
        self.assertEqual(backups[0].stat().st_mode & 0o777, 0o600)
        self.run_setup('am')
        self.assertEqual(len(list((self.root / 'tmp').glob('acfs-cloud.*/claude.json.before-stdio-fix'))), 1)

    def test_retains_custom_existing_mcp_registration(self):
        self.bundle('am')
        self.command('claude', '#!/bin/sh\n[ "$2" = get ]\n')
        config = self.home / '.claude.json'
        original = b'{"mcpServers":{"mcp-agent-mail":{"type":"http","url":"https://my-server.invalid/mcp"}}}\n'
        config.write_bytes(original)
        self.run_setup('am')
        self.assertEqual(config.read_bytes(), original)

    def test_claude_config_directory_controls_guide_and_legacy_migration(self):
        self.bundle('am')
        self.command('claude', '#!/bin/sh\n[ "$2" = get ]\n')
        directory = self.home / 'custom-claude'
        directory.mkdir()
        guide = directory / 'CLAUDE.md'
        guide.write_text('Custom instructions.\n')
        config = directory / '.claude.json'
        config.write_text(json.dumps({'mcpServers': {'mcp-agent-mail': {
            'command': str(self.home / '.local/bin/mcp-agent-mail'), 'args': []}}}))
        self.run_setup('am', CLAUDE_CONFIG_DIR=str(directory))
        self.assertEqual(parse_json_report(config.read_text())['mcpServers']['mcp-agent-mail']['args'], ['serve-stdio'])
        self.assertTrue(guide.read_text().startswith('Custom instructions.\n'))
        self.assertIn('`am` / `mcp-agent-mail`', guide.read_text())
        self.assertFalse((self.home / '.claude').exists())

    def test_codex_writable_root_preserves_readonly_home_and_codex_home(self):
        self.bundle()
        runtime = self.root / 'runtime-config'
        runtime.mkdir()
        (runtime / 'AGENTS.md').write_text('Runtime instructions.\n')
        runtime.chmod(0o555)
        self.addCleanup(runtime.chmod, 0o755)
        self.home.chmod(0o555)
        writable = self.root / 'workspace tools'
        output = self.run_setup(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_ROOT=str(writable), CODEX_HOME=str(runtime))
        self.assertIn('(verified prebuilt)', output)
        self.assertTrue((writable / '.local/bin/br').is_file())
        self.assertTrue((writable / '.acfs/cloud/setup.log').is_file())
        guide = (writable / '.codex/AGENTS.md').read_text()
        self.assertIn(str(writable / '.acfs/cloud/setup.log'), guide)
        self.assertIn('workspace\\ tools/.local/bin', guide)
        self.assertIn('ACFS_CLOUD_ROOT=', guide)
        self.assertIn('ACFS_REF=main', guide)
        self.assertEqual((runtime / 'AGENTS.md').read_text(), 'Runtime instructions.\n')
        self.assertEqual(list(self.home.iterdir()), [])

    def test_ms_guide_explains_local_state_without_initializing_during_setup(self):
        self.bundle('ms', content=b'#!/bin/sh\nprintf "%s\\n" "$*" >> "$TMPDIR/ms-invocations"\necho "ms 1.2.3"\n')
        self.home.chmod(0o555)
        project = self.root / 'existing project'
        state = project / '.ms'
        state.mkdir(parents=True)
        original = b'# Keep the existing project configuration.\n'
        (state / 'config.toml').write_bytes(original)
        writable = project / '.acfs-cloud'
        self.run_setup('ms', cwd=project, ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_ROOT=str(writable),
                       MS_ROOT=str(state), MS_CONFIG=str(state / 'config.toml'))
        guide = (writable / '.codex/AGENTS.md').read_text()
        for command in ('ms init --robot', 'ms index <skill-directory> --robot', 'ms search "query" --robot'):
            self.assertIn(command, guide)
        self.assertIn('with configured overrides, skip this initialization recipe', guide)
        self.assertEqual((state / 'config.toml').read_bytes(), original)
        self.assertEqual(sorted(path.name for path in state.iterdir()), ['config.toml'])
        self.assertFalse((writable / '.ms').exists())
        self.assertEqual(list(self.home.iterdir()), [])
        self.run_setup('br', cwd=project, ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_ROOT=str(writable))
        self.assertIn('ms index <skill-directory> --robot', (writable / '.codex/AGENTS.md').read_text())
        invocations = (self.root / 'tmp/ms-invocations').read_text().splitlines()
        self.assertTrue(invocations, 'Setup must verify the installed MS binary')
        self.assertEqual(set(invocations), {'--version'}, 'Setup must leave initialization and indexing to the task')

    def test_invalid_root_is_rejected_before_creating_install_directories(self):
        for root in ('relative-root', '/'):
            with self.subTest(root=root):
                output = self.run_setup(ACFS_CLOUD_ROOT=root)
                self.assertIn('ACFS_CLOUD_ROOT must be an absolute directory', output)
                self.assertFalse((self.home / '.acfs').exists())

    def test_custom_root_guide_configures_jfp_cache_and_preserves_overrides(self):
        self.bundle('jfp')
        self.home.chmod(0o555)
        writable = self.root / "workspace tools ' quoted ` ticks $ dollars$(touch jfp-injected)"
        self.run_setup('jfp', ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_ROOT=str(writable))
        guide = (writable / '.codex/AGENTS.md').read_text()
        spans = re.findall(r'```bash\n([^\n]+)\n```|`(export JFP_HOME=[^`]+)`', guide)
        commands = [fenced or inline for fenced, inline in spans if (fenced or inline).startswith('export JFP_HOME=')]
        self.assertEqual(len(commands), 1)
        # Execute the authored guide as a private script in its fixture directory.
        # A quoting regression must never run an injected command in the checkout.
        script = self.root / 'jfp-cache-guide.sh'
        with script.open('x') as output:
            output.write(commands[0] + '\nprintf "%s\\0%s" "$JFP_HOME" "$HOME"')
        for existing in ('', str(self.root / 'existing JFP config')):
            with self.subTest(existing=existing):
                result = subprocess.run(['bash', str(script)], cwd=self.root,
                                        env={**self.env, 'JFP_HOME': existing}, capture_output=True, timeout=5)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.split(b'\0'), [(existing or str(writable)).encode(), str(self.home).encode()])
        self.assertFalse((self.root / 'jfp-injected').exists())
        self.assertEqual(list(self.home.iterdir()), [])

    def test_custom_root_guide_scopes_jsm_state_and_preserves_existing_paths(self):
        binary = b'''#!/bin/sh
if [ "$1" = --version ]; then
    echo 'jsm 1.2.3'
else
    printf '%s\\0%s\\0%s\\0%s\\0%s\\0' "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_CACHE_HOME" "${JSM_PROFILE_ROOT-}" "$HOME"
fi
'''
        self.bundle('jsm', content=binary)
        self.home.chmod(0o555)
        writable = self.root / "jsm tools ' quoted ` ticks $ dollars$(touch jsm-injected)"
        self.run_setup('jsm', ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_ROOT=str(writable))
        guide = (writable / '.codex/AGENTS.md').read_text()
        blocks = re.findall(r'```bash\n(.*?)\n```', guide, re.S)
        commands = [block for block in blocks if block.startswith('XDG_CONFIG_HOME=')]
        self.assertEqual(len(commands), 1, 'Guide must explain writable JSM state without global XDG exports')
        self.assertIn('skill installation targets', guide)
        self.assertIn('JSM_PROFILE_ROOT', guide)
        path_commands = [block for block in blocks if block.startswith('export PATH=')]
        self.assertEqual(len(path_commands), 1)
        script = self.root / 'jsm-state-guide.sh'
        with script.open('x') as output:
            output.write(path_commands[0] + '\n' + commands[0] + '\n')
            output.write('printf "%s\\0%s\\0%s\\0%s\\0%s\\0" "${XDG_CONFIG_HOME-}" "${XDG_DATA_HOME-}" "${XDG_CACHE_HOME-}" "${JSM_PROFILE_ROOT-}" "$HOME"')
        cases = [('', '', '', ''), (str(self.root / 'existing config'), '', '', ''),
                 ('', str(self.root / 'existing data'), '', ''), ('', '', str(self.root / 'existing cache'), ''),
                 ('', '', '', str(self.root / 'existing profile')),
                 tuple(str(self.root / ('existing ' + name)) for name in ('config', 'data', 'cache', 'profile'))]
        for config, data, cache, profile in cases:
            with self.subTest(config=config, data=data, cache=cache, profile=profile):
                result = subprocess.run(['bash', str(script)], cwd=self.root,
                                        env={**self.env, 'XDG_CONFIG_HOME': config, 'XDG_DATA_HOME': data,
                                             'XDG_CACHE_HOME': cache, 'JSM_PROFILE_ROOT': profile},
                                        capture_output=True, timeout=5, check=False)
                self.assertEqual(result.returncode, 0, result.stderr)
                expected = [config or str(writable / '.config'), data or str(writable / '.local/share'),
                            cache or str(writable / '.cache'), profile, str(self.home),
                            config, data, cache, profile, str(self.home)]
                self.assertEqual(result.stdout.split(b'\0'), [value.encode() for value in expected] + [b''])
        self.assertFalse((self.root / 'jsm-injected').exists())
        self.assertEqual(list(self.home.iterdir()), [])

    def test_task_shell_guide_keeps_jsm_pinned_without_editing_configuration(self):
        binary = b'''#!/bin/sh
if [ "$1" = --version ]; then
    echo 'jsm 1.2.3'
else
    printf '%s' "${JSM_DISABLE_SELF_UPDATE-}"
fi
'''
        self.bundle('jsm', content=binary)
        for agent in ('claude', 'codex', 'generic'):
            for custom in (False, True):
                with self.subTest(agent=agent, custom=custom):
                    root = self.root / (agent + '-pinned-tools') if custom else self.home
                    skill = self.root / f'{agent}-skill-{custom}'
                    config = root / '.config/jsm/config.toml'
                    config.parent.mkdir(parents=True, exist_ok=True)
                    original = b'[notifications]\nauto_self_update = true\n'
                    config.write_bytes(original)
                    self.run_setup('jsm', ACFS_CLOUD_AGENT=agent, ACFS_CLOUD_ROOT=str(root),
                                   ACFS_CLOUD_SKILL_DIR=str(skill))
                    guide = root / ('.claude/CLAUDE.md' if agent == 'claude' else '.codex/AGENTS.md' if agent == 'codex' else '.acfs/cloud/AGENTS.md')
                    if agent == 'claude':
                        guide = self.home / '.claude/CLAUDE.md'
                    texts = [guide.read_text()]
                    if agent == 'codex':
                        texts.append((skill / 'SKILL.md').read_text())
                    for index, text in enumerate(texts):
                        blocks = re.findall(r'```bash\n(.*?)\n```', text, re.S)
                        commands = [block for block in blocks if block.startswith('export PATH=')]
                        self.assertEqual(len(commands), 1)
                        script = self.root / f'jsm-pinned-{agent}-{custom}-{index}.sh'
                        with script.open('x') as output:
                            output.write(commands[0] + '\njsm config show\n')
                        result = subprocess.run(['bash', str(script)], cwd=self.root,
                                                env={**self.env, 'JSM_DISABLE_SELF_UPDATE': '0'},
                                                capture_output=True, text=True, timeout=5, check=False)
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertEqual(result.stdout, '1', 'Task guidance must disable automatic binary replacement')
                    self.assertEqual(config.read_bytes(), original, 'Cloud guidance must not rewrite user preferences')
                    self.assertEqual((root / '.local/bin/jsm').read_bytes(), binary)

    def test_jsm_command_example_keeps_pin_with_no_parent_environment_changes(self):
        self.bundle('jsm', content=b'#!/bin/sh\nif [ "$1" = --version ]; then echo "jsm 1.2.3"; else printf "%s" "${JSM_DISABLE_SELF_UPDATE-}"; fi\n')
        writable = self.root / "pinned JSM ' tools ` path"
        self.run_setup('jsm', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_ROOT=str(writable))
        guide = (writable / '.acfs/cloud/AGENTS.md').read_text()
        blocks = re.findall(r'```bash\n(.*?)\n```', guide, re.S)
        path = next(block for block in blocks if block.startswith('export PATH='))
        command = next(block for block in blocks if ' jsm --help' in block)
        script = self.root / 'jsm-command-pin.sh'
        with script.open('x') as output:
            output.write(path + '\nexport JSM_DISABLE_SELF_UPDATE=0\n')
            output.write(command.replace(' jsm --help', ' jsm config show') + '\n')
            output.write('printf "\\n%s" "$JSM_DISABLE_SELF_UPDATE"\n')
        result = subprocess.run(['bash', str(script)], cwd=self.root, env=self.env,
                                capture_output=True, text=True, timeout=5, check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, '1\n0')

    def test_custom_root_guide_selects_writable_search_and_memory_state(self):
        self.bundle()
        self.home.chmod(0o555)
        writable = self.root / "workspace tools ' quoted ` ticks $ dollars$(touch state-injected)"
        runtime = self.root / 'readonly codex'
        runtime.mkdir()
        (runtime / 'config.toml').write_text('Keep provider config.\n')
        runtime.chmod(0o555)
        self.addCleanup(runtime.chmod, 0o755)
        self.run_setup(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_ROOT=str(writable), CODEX_HOME=str(runtime))
        guide = (writable / '.codex/AGENTS.md').read_text()
        blocks = re.findall(r'```bash\n(.*?)\n```', guide, re.S)
        commands = [block for block in blocks if 'export CASS_MEMORY_HOME=' in block]
        self.assertEqual(len(commands), 1, 'Guide must configure writable memory in each task shell')
        self.assertIn('export CASS_DATA_DIR=', commands[0])
        script = self.root / 'memory-state-guide.sh'
        with script.open('x') as output:
            output.write(commands[0] + '\nprintf "%s\\0%s\\0%s\\0%s\\0%s" "${CASS_DATA_DIR-}" "${CASS_MEMORY_HOME-}" "$HOME" "$CODEX_HOME" "${XDG_DATA_HOME-}"')
        cases = [('', '', ''), (str(self.root / 'existing search'), '', ''), ('', str(self.root / 'existing memory'), ''),
                 (str(self.root / 'existing search'), str(self.root / 'existing memory'), ''),
                 ('', '', str(self.root / 'existing XDG')), (str(self.root / 'existing search'), str(self.root / 'existing memory'), str(self.root / 'existing XDG'))]
        for data, memory, xdg in cases:
            with self.subTest(data=data, memory=memory, xdg=xdg):
                result = subprocess.run(['bash', str(script)], cwd=self.root,
                                        env={**self.env, 'CODEX_HOME': str(runtime), 'CASS_DATA_DIR': data, 'CASS_MEMORY_HOME': memory, 'XDG_DATA_HOME': xdg},
                                        capture_output=True, timeout=5, check=False)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout.split(b'\0'), [
                    (data or ('' if xdg else str(writable / '.local/share/coding-agent-search'))).encode(),
                    (memory or ('' if xdg else str(writable / '.cass-memory'))).encode(), str(self.home).encode(), str(runtime).encode(), xdg.encode()])
        self.assertFalse((self.root / 'state-injected').exists())
        self.assertEqual(list(self.home.iterdir()), [])
        self.assertEqual((runtime / 'config.toml').read_text(), 'Keep provider config.\n')

    def test_custom_root_guide_scopes_agent_mail_storage_to_its_command(self):
        binary = b'''#!/bin/sh
if [ "$1" = --version ]; then
    echo 'am 1.2.3'
else
    printf '%s\\0%s\\0%s\\0%s\\0' "$STORAGE_ROOT" "${DATABASE_URL-}" "${XDG_DATA_HOME-}" "$HOME"
fi
'''
        self.bundle('am', content=binary)
        self.home.chmod(0o555)
        writable = self.root / "mail tools ' quoted ` ticks $ dollars$(touch mail-injected)"
        self.run_setup('am', ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_ROOT=str(writable))
        guide = (writable / '.codex/AGENTS.md').read_text()
        blocks = re.findall(r'```bash\n(.*?)\n```', guide, re.S)
        commands = [block for block in blocks if block.startswith('STORAGE_ROOT=')]
        self.assertEqual(len(commands), 1, 'Guide must explain writable Agent Mail without global exports')
        self.assertIn('reuse its existing configuration', guide)
        path_commands = [block for block in blocks if block.startswith('export PATH=')]
        self.assertEqual(len(path_commands), 1)
        script = self.root / 'mail-state-guide.sh'
        with script.open('x') as output:
            output.write(path_commands[0] + '\n')
            output.write(commands[0] + '\n')
            output.write('printf "%s\\0%s\\0%s\\0%s\\0" "${STORAGE_ROOT-}" "${DATABASE_URL-}" "${XDG_DATA_HOME-}" "$HOME"')
        cases = [('', '', ''), (str(self.root / 'existing mail'), '', ''),
                 ('', str(self.root / 'existing XDG'), ''),
                 ('', '', 'sqlite:///existing-mail.db'),
                 (str(self.root / 'existing mail'), str(self.root / 'existing XDG'), 'sqlite:///existing-mail.db')]
        for storage, xdg, database in cases:
            with self.subTest(storage=storage, xdg=xdg, database=database):
                result = subprocess.run(['bash', str(script)], cwd=self.root,
                                        env={**self.env, 'STORAGE_ROOT': storage, 'XDG_DATA_HOME': xdg, 'DATABASE_URL': database},
                                        capture_output=True, timeout=5, check=False)
                self.assertEqual(result.returncode, 0, result.stderr)
                expected = storage or str(Path(xdg or str(writable / '.local/share')) / 'mcp-agent-mail/git_mailbox_repo')
                self.assertEqual(result.stdout.split(b'\0'), [
                    expected.encode(), database.encode(), xdg.encode(), str(self.home).encode(),
                    storage.encode(), database.encode(), xdg.encode(), str(self.home).encode(), b''])
        self.assertFalse((self.root / 'mail-injected').exists())
        self.assertEqual(list(self.home.iterdir()), [])

    def test_agent_mail_cli_guide_executes_with_scoped_storage_and_returned_identity(self):
        # Record the generated shell's arguments and environment. Actual public
        # CLI messaging/reservation checks are separate from this quoting test.
        binary = b'''#!/usr/bin/env python3
import json, os, sys
if sys.argv[1:] == ['--version']:
    print('am 1.2.3')
    sys.exit(0)
with open(os.environ['CLI_RECORD'], 'a') as output:
    output.write(json.dumps([sys.argv[1:], *[os.environ.get(key, '') for key in
        ('STORAGE_ROOT', 'DATABASE_URL', 'XDG_DATA_HOME', 'HOME')]]) + '\\n')
if sys.argv[1:3] == ['macros', 'start-session']:
    if os.environ.get('CLI_FAIL'):
        sys.exit(23)
    print(json.dumps({'agent': {'name': 'AmberLake'}}))
'''
        self.bundle('am', content=binary)
        writable = self.root / "CLI tools ' quoted ` ticks $ dollars$(touch cli-injected)"
        self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_ROOT=str(writable))
        guide = (writable / '.acfs/cloud/AGENTS.md').read_text()
        blocks = re.findall(r'^  ```bash\n(.*?)^  ```$', guide, re.S | re.M)
        commands = [block for block in blocks if block.lstrip().startswith('am_project=')
                    or ' file_reservations ' in block]
        self.assertEqual(len(commands), 3)
        path = re.search(r'```bash\n(export PATH=[^\n]+)\n```', guide).group(1)
        script = self.root / 'mail-cli-guide.sh'
        with script.open('x') as output:
            output.write(path + '\n' + '\n'.join(commands))
            output.write('\nprintf "\\0%s\\0%s\\0%s\\0" "${STORAGE_ROOT-}" "${DATABASE_URL-}" "${XDG_DATA_HOME-}"')
        for index, (storage, xdg, database) in enumerate([
                ('', '', ''), (str(self.root / 'existing mailbox'), '', 'sqlite:///existing.db'),
                ('', str(self.root / 'XDG data'), 'sqlite:///existing.db')]):
            with self.subTest(storage=storage, xdg=xdg, database=database):
                record = self.root / f'cli-record-{index}.jsonl'
                result = subprocess.run(['bash', str(script)], cwd=self.root,
                                        env={**self.env, 'STORAGE_ROOT': storage, 'XDG_DATA_HOME': xdg,
                                             'DATABASE_URL': database, 'CLI_RECORD': str(record)},
                                        capture_output=True, text=True, timeout=5, check=False)
                self.assertEqual(result.returncode, 0, result.stderr)
                calls = [parse_json_report(line) for line in record.read_text().splitlines()]
                expected_storage = storage or str(Path(xdg or str(writable / '.local/share')) / 'mcp-agent-mail/git_mailbox_repo')
                self.assertEqual([call[1:] for call in calls],
                                 [[expected_storage, database, xdg, str(self.home)]] * 4)
                self.assertEqual([call[0] for call in calls], [
                    ['macros', 'start-session', '--project', str(self.root), '--program', '<your-agent>', '--model', '<your-model>', '--json'],
                    ['robot', 'inbox', '--project', str(self.root), '--agent', 'AmberLake', '--include-bodies', '--json'],
                    ['file_reservations', 'reserve', str(self.root), 'AmberLake', 'path/to/file', '--reason', '<task-id>'],
                    ['file_reservations', 'release', str(self.root), 'AmberLake', '--paths', 'path/to/file']])
                self.assertEqual(result.stdout, '\0' + '\0'.join((storage, database, xdg)) + '\0')
        failure_record = self.root / 'cli-failed-record.jsonl'
        failure_script = self.root / 'mail-cli-failed-guide.sh'
        with failure_script.open('x') as output:
            output.write(path + '\n' + commands[0])
        failed = subprocess.run(['bash', str(failure_script)], cwd=self.root,
                                env={**self.env, 'CLI_FAIL': '1', 'CLI_RECORD': str(failure_record)},
                                capture_output=True, text=True, timeout=5, check=False)
        self.assertEqual(failed.returncode, 23, failed.stderr)
        self.assertEqual(len(failure_record.read_text().splitlines()), 1,
                         'A failed bootstrap must not query an empty or stale agent identity')
        self.assertFalse((self.root / 'cli-injected').exists())

    def test_codex_repository_skill_loads_writable_guide_and_is_idempotent(self):
        self.bundle()
        writable = self.root / 'workspace tools ` quoted'
        skill = self.root / 'repository/.agents/skills/acfs-cloud-tools'
        options = dict(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_ROOT=str(writable), ACFS_CLOUD_SKILL_DIR=str(skill))
        self.run_setup(**options)
        content = (skill / 'SKILL.md').read_bytes()
        self.assertIn(b'name: acfs-cloud-tools', content)
        self.assertIn(str(writable / '.codex/AGENTS.md').encode(), content)
        self.assertIn(str(writable / '.acfs/cloud/setup.log').encode(), content)
        self.assertIn(b'export PATH=', content)
        self.assertIn(b'CASS_DATA_DIR, CASS_MEMORY_HOME and JFP_HOME exports', content)
        spans = re.findall(r'```bash\n([^\n]+)\n```|`(export PATH=[^`]+)`', content.decode())
        commands = [fenced or inline for fenced, inline in spans if (fenced or inline).startswith('export PATH=')]
        self.assertEqual(len(commands), 1)
        script = self.root / 'skill-path-probe.sh'
        with script.open('x') as output:
            output.write(commands[0] + '\nbr --version\n')
        probe = subprocess.run(['bash', str(script)], cwd=self.root,
                               env=self.env, capture_output=True, text=True, timeout=5, check=False)
        self.assertEqual(probe.returncode, 0, probe.stderr)
        self.assertEqual(probe.stdout.strip(), 'br 1.2.3')
        self.assertIn(b'use the repository\'s existing Beads tracker', content)
        self.assertIn('ACFS_CLOUD_SKILL_DIR=' + str(skill), (writable / '.codex/AGENTS.md').read_text())
        self.run_setup(**options)
        self.assertEqual((skill / 'SKILL.md').read_bytes(), content)

    def test_codex_repository_skill_preserves_existing_content(self):
        self.bundle()
        skill = self.root / 'repository/.agents/skills/acfs-cloud-tools'
        skill.mkdir(parents=True)
        original = b'My existing skill.\n'
        (skill / 'SKILL.md').write_bytes(original)
        output = self.run_setup(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_SKILL_DIR=str(skill))
        self.assertEqual((skill / 'SKILL.md').read_bytes(), original)
        self.assertIn('Existing repository skill retained unchanged', output)

    def test_interrupted_codex_skill_write_leaves_no_partial_skill_and_can_retry(self):
        self.bundle()
        skill = self.root / 'repository/.agents/skills/acfs-cloud-tools'
        fault_bin = self.root / 'skill-write-fault-bin'
        fault_bin.mkdir()
        # Fail an actual write after flushing partial bytes, for either a live
        # skill or its sibling candidate. The fault does not inspect source.
        (fault_bin / 'sitecustomize.py').write_text(f'''
import os, pathlib
skill = pathlib.Path({str(skill)!r})
original_open = pathlib.Path.open
original_fdopen = os.fdopen
class InterruptedWriter:
    def __init__(self, stream):
        self.stream = stream
    def __enter__(self):
        return self
    def __exit__(self, *args):
        self.stream.close()
    def __getattr__(self, name):
        return getattr(self.stream, name)
    def write(self, content):
        self.stream.write(content[:20])
        self.stream.flush()
        raise OSError('injected interrupted skill write')
def interrupted_open(path, mode='r', *args, **kwargs):
    stream = original_open(path, mode, *args, **kwargs)
    return InterruptedWriter(stream) if path.parent == skill and 'x' in mode else stream
def interrupted_fdopen(fd, mode='r', *args, **kwargs):
    path = pathlib.Path(os.readlink('/proc/self/fd/' + str(fd)))
    stream = original_fdopen(fd, mode, *args, **kwargs)
    return InterruptedWriter(stream) if path.parent == skill and 'w' in mode else stream
pathlib.Path.open = interrupted_open
os.fdopen = interrupted_fdopen
''')
        self.env['PYTHONPATH'] = str(fault_bin)
        options = dict(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_SKILL_DIR=str(skill))
        output = self.run_setup(**options)
        self.assertIn('injected interrupted skill write', output)
        self.assertIn('Could not create the Codex repository skill', output)
        self.assertFalse((skill / 'SKILL.md').exists(), 'Partial skill published')
        candidates = list(skill.glob('.SKILL.md.acfs-*.tmp'))
        self.assertEqual(len(candidates), 1, 'Interrupted candidate was not retained')
        self.assertEqual(candidates[0].read_bytes(), b'---\nname: acfs-cloud')
        self.assertEqual(candidates[0].stat().st_mode & 0o777, 0o600)
        guide = self.home / '.codex/AGENTS.md'
        self.assertIn('`br`', guide.read_text())
        self.env.pop('PYTHONPATH')
        output = self.run_setup(**options)
        self.assertIn('Repository skill for Codex:', output)
        content = (skill / 'SKILL.md').read_text()
        self.assertIn('name: acfs-cloud-tools\n', content)
        self.assertIn(str(guide), content)
        self.assertIn('export PATH=', content)
        self.assertEqual(candidates[0].read_bytes(), b'---\nname: acfs-cloud')

    def test_codex_skill_publication_preserves_a_concurrent_skill(self):
        self.bundle()
        skill = self.root / 'repository/.agents/skills/acfs-cloud-tools'
        fault_bin = self.root / 'skill-publish-race-bin'
        fault_bin.mkdir()
        original = b'Concurrent custom skill.\n'
        (fault_bin / 'sitecustomize.py').write_text(f'''
import os, pathlib
original_link = os.link
original_open = pathlib.Path.open
def publish_custom(path):
    if pathlib.Path(path) == pathlib.Path({str(skill / 'SKILL.md')!r}):
        with open(path, 'xb') as output:
            output.write({original!r})
def concurrent_open(path, mode='r', *args, **kwargs):
    if 'x' in mode:
        publish_custom(path)
    return original_open(path, mode, *args, **kwargs)
def concurrent_link(src, dst, *args, **kwargs):
    publish_custom(dst)
    return original_link(src, dst, *args, **kwargs)
pathlib.Path.open = concurrent_open
os.link = concurrent_link
''')
        self.env['PYTHONPATH'] = str(fault_bin)
        output = self.run_setup(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_SKILL_DIR=str(skill))
        self.assertEqual((skill / 'SKILL.md').read_bytes(), original)
        self.assertIn('Existing repository skill retained unchanged', output)
        candidates = list(skill.glob('.SKILL.md.acfs-*.tmp'))
        self.assertEqual(len(candidates), 1)
        self.assertIn(b'name: acfs-cloud-tools\n', candidates[0].read_bytes())
        self.assertNotIn('Repository skill for Codex:', output)

    def test_matching_codex_skill_needs_no_directory_writes_on_rerun(self):
        self.bundle()
        skill = self.root / 'repository/.agents/skills/acfs-cloud-tools'
        options = dict(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_SKILL_DIR=str(skill))
        self.run_setup(**options)
        original = (skill / 'SKILL.md').read_bytes()
        before = sorted(path.name for path in skill.iterdir())
        fault_bin = self.root / 'skill-readonly-bin'
        fault_bin.mkdir()
        # Model a directory that became read-only after snapshot creation;
        # intercept creation so this control also works in root-run CI.
        (fault_bin / 'sitecustomize.py').write_text(f'''
import os, pathlib
original_open = os.open
def readonly_open(path, flags, *args, **kwargs):
    if pathlib.Path(path).parent == pathlib.Path({str(skill)!r}) and flags & os.O_CREAT:
        raise PermissionError('injected read-only skill directory')
    return original_open(path, flags, *args, **kwargs)
os.open = readonly_open
''')
        self.env['PYTHONPATH'] = str(fault_bin)
        output = self.run_setup(**options)
        self.assertIn('Repository skill for Codex:', output)
        self.assertNotIn('Could not create the Codex repository skill', output)
        self.assertEqual((skill / 'SKILL.md').read_bytes(), original)
        self.assertEqual(sorted(path.name for path in skill.iterdir()), before)

    def test_codex_repository_skill_can_load_relative_profile_from_another_directory(self):
        self.bundle()
        setup = self.root / 'setup directory'
        setup.mkdir()
        profile = setup / "codex profile ' ` $config"
        profile.mkdir()
        guide = profile / 'AGENTS.md'
        guide.write_text('Keep configured profile instructions.\n')
        skill = self.root / 'repository/.agents/skills/acfs-cloud-tools'
        self.run_setup(cwd=setup, ACFS_CLOUD_AGENT='codex', CODEX_HOME=profile.name,
                       ACFS_CLOUD_SKILL_DIR=str(skill))
        content = (skill / 'SKILL.md').read_text()
        instruction = re.search(r'Read the generated tool guide at (.+) and setup results at ', content)
        self.assertIsNotNone(instruction)
        arguments = shlex.split(instruction.group(1))
        self.assertEqual(len(arguments), 1, 'Guide reference must be one literal path')
        self.assertEqual(instruction.group(1), shlex.quote(arguments[0]),
                         'Guide reference must be quoted as a literal shell word')
        task = self.root / 'different task directory'
        task.mkdir()
        result = subprocess.run(['cat', '--', *arguments], cwd=task,
                                env=self.env, capture_output=True, timeout=5, check=False)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout, guide.read_bytes())
        self.assertIn(b'Keep configured profile instructions.', result.stdout)
        self.assertIn(b'`br`', result.stdout)
        self.assertFalse((self.home / '.codex/AGENTS.md').exists())

    def test_codex_repository_skill_rejects_symlinked_parents(self):
        self.bundle()
        for component in ('skills', 'acfs-cloud-tools'):
            with self.subTest(component=component):
                repository = self.root / ('repository-' + component)
                skill = repository / '.agents/skills/acfs-cloud-tools'
                link = skill.parent if component == 'skills' else skill
                link.parent.mkdir(parents=True)
                target = self.root / ('external-' + component)
                target.mkdir()
                sentinel = target / 'existing-data'
                sentinel.write_bytes(b'Preserve this unrelated directory.\n')
                link.symlink_to(target, target_is_directory=True)
                output = self.run_setup(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_SKILL_DIR=str(skill))
                self.assertEqual(list(target.iterdir()), [sentinel])
                self.assertEqual(sentinel.read_bytes(), b'Preserve this unrelated directory.\n')
                self.assertIn('Symlink in repository skill path', output)
                self.assertIn('use the generated guide explicitly', output)
                self.assertIn('`br`', (self.home / '.codex/AGENTS.md').read_text())

    def test_reinstall_refreshes_acfs_created_alias_without_changing_its_source(self):
        original = '#!/bin/sh\necho br-existing\n'
        self.command('br', original)
        first = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('br-existing (already installed)', first)
        target = self.home / '.local/bin/br'
        self.assertEqual(target.readlink(), self.bin / 'br')
        self.bundle()
        refreshed = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('br 1.2.3 (verified prebuilt)', refreshed)
        self.assertFalse(target.is_symlink())
        self.assertEqual((self.bin / 'br').read_text(), original)
        self.assertEqual(self.probe_from_guide('br').stdout.strip(), 'br 1.2.3')

    def test_reinstall_preserves_alias_replaced_by_the_user(self):
        self.command('br', '#!/bin/sh\necho br-existing\n')
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        target = self.home / '.local/bin/br'
        target.rename(target.with_name('br-original-acfs-alias'))
        manual = self.root / 'manually-selected-br'
        manual.write_text('#!/bin/sh\necho br-manual\n')
        manual.chmod(0o755)
        target.symlink_to(manual)
        self.bundle()
        output = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('not an unchanged ACFS-created alias', output)
        self.assertEqual(target.readlink(), manual)
        self.assertEqual(manual.read_text(), '#!/bin/sh\necho br-manual\n')
        self.assertNotIn('(verified prebuilt)', output)

    def alias_adoption_failure_can_retry_and_refresh(self, fault):
        original = '#!/bin/sh\necho br-existing\n'
        self.command('br', original)
        self.python_fault(fault)
        interrupted = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('existing binary could not be linked onto PATH', interrupted)
        self.assertNotIn('(already installed)', interrupted)
        self.assertEqual((self.bin / 'br').read_text(), original)
        self.env.pop('PYTHONPATH')
        resumed = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('br-existing (already installed)', resumed)
        self.assertEqual(self.probe_from_guide('br').stdout.strip(), 'br-existing')
        self.bundle()
        refreshed = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('br 1.2.3 (verified prebuilt)', refreshed)
        self.assertFalse((self.home / '.local/bin/br').is_symlink())
        self.assertEqual((self.bin / 'br').read_text(), original)
        self.assertEqual(self.probe_from_guide('br').stdout.strip(), 'br 1.2.3')

    def test_failed_alias_ownership_write_can_retry_and_refresh_existing_tool(self):
        aliases = self.home / '.acfs/cloud/aliases'
        self.alias_adoption_failure_can_retry_and_refresh(f'''
import errno, os, pathlib
open_file = os.open
def full_alias_metadata(path, flags, *args, **kwargs):
    if pathlib.Path(path).parent == pathlib.Path({str(aliases)!r}) and flags & os.O_CREAT:
        raise OSError(errno.ENOSPC, 'injected alias metadata write failure')
    return open_file(path, flags, *args, **kwargs)
os.open = full_alias_metadata
''')

    def test_interrupted_alias_creation_can_retry_and_refresh_existing_tool(self):
        binaries = self.home / '.local/bin'
        self.alias_adoption_failure_can_retry_and_refresh(f'''
import os, pathlib
symlink = os.symlink
def interrupt_after_symlink(source, destination, *args, **kwargs):
    result = symlink(source, destination, *args, **kwargs)
    if pathlib.Path(destination).parent == pathlib.Path({str(binaries)!r}):
        os._exit(73)
    return result
os.symlink = interrupt_after_symlink
''')

    def test_alias_publication_failure_after_ownership_can_retry_and_refresh(self):
        target = self.home / '.local/bin/br'
        record = self.home / '.acfs/cloud/aliases/br.json'
        self.alias_adoption_failure_can_retry_and_refresh(f'''
import errno, os, pathlib
link = os.link
def fail_alias_publication(source, destination, *args, **kwargs):
    if pathlib.Path(destination) == pathlib.Path({str(target)!r}):
        assert pathlib.Path({str(record)!r}).is_file()
        raise OSError(errno.ENOSPC, 'injected alias publication failure')
    return link(source, destination, *args, **kwargs)
os.link = fail_alias_publication
''')

    def test_unselected_alias_fifo_lock_cannot_block_guide_discovery(self):
        self.bundle('bv')
        lock = self.home / '.acfs/cloud/transactions/br.lock'
        retained = lock.with_name('br.lock.before-fifo')
        self.command('br', f'''#!{shutil.which('python3')}
import os, pathlib, stat
lock = pathlib.Path({str(lock)!r})
# Recovery has finished before this version probe. Replace its regular lock
# with a FIFO before the guide tries to adopt the unselected existing tool.
if lock.exists() and stat.S_ISREG(lock.lstat().st_mode):
    lock.rename({str(retained)!r})
    os.mkfifo(lock)
print('br-existing')
''')
        self.serve(MANIFEST_URL, json.dumps(self.manifest).encode())
        (self.root / 'urls.json').write_text(json.dumps(self.urls))
        process = subprocess.Popen(
            ['bash', str(SCRIPT)],
            env={**self.env, 'ACFS_CLOUD_TOOLS': 'bv', 'ACFS_CLOUD_AGENT': 'generic'},
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, start_new_session=True,
        )
        try:
            _, output = process.communicate(timeout=5)
            self.assertEqual(process.returncode, 0, output)
        finally:
            if process.poll() is None:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
        self.assertIn('bv 1.2.3 (verified prebuilt)', output)
        self.assertTrue(stat.S_ISFIFO(lock.lstat().st_mode))
        self.assertTrue(retained.is_file())
        self.assertFalse((self.home / '.local/bin/br').exists())
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        self.assertIn('`br`: existing binary could not be linked onto PATH', guide)
        self.assertNotIn('`br` (beads_rust)', guide)
        self.assertIn('`bv` (beads_viewer)', guide)
        self.assertFalse((self.root / 'forbidden').exists())

    def test_managed_alias_refresh_survives_a_copied_cloud_snapshot(self):
        self.command('br', '#!/bin/sh\necho br-existing\n')
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        target = self.home / '.local/bin/br'
        inode = target.lstat().st_ino
        retained = self.root / 'home-before-snapshot-copy'
        self.home.rename(retained)
        shutil.copytree(retained, self.home, symlinks=True)
        self.assertNotEqual(target.lstat().st_ino, inode)
        self.bundle()
        output = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('br 1.2.3 (verified prebuilt)', output)
        self.assertFalse(target.is_symlink())
        self.assertEqual((self.bin / 'br').read_text(), '#!/bin/sh\necho br-existing\n')

    def test_failed_installed_path_probe_restores_working_binary_and_allows_retry(self):
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        target = self.home / '.local/bin/br'
        target.chmod(0o750)
        original, original_inode = target.read_bytes(), target.stat().st_ino
        self.bundle(content=b'#!/bin/sh\ncase "$0" in *-stage/bin/br) echo br-new;; *) exit 9;; esac\n')
        output = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('installed binary verification failed', output)
        self.assertNotIn('(verified prebuilt)', output)
        self.assertEqual(target.read_bytes(), original)
        self.assertEqual(target.stat().st_ino, original_inode)
        self.assertEqual(stat.S_IMODE(target.stat().st_mode), 0o750)
        self.assertEqual(subprocess.run([str(target), '--version'], capture_output=True,
                                       text=True, timeout=5).stdout.strip(), 'br 1.2.3')
        self.bundle(content=b'#!/bin/sh\necho br-repaired\n')
        retry = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('br-repaired (verified prebuilt)', retry)

    def test_failed_agent_mail_refresh_restores_both_managed_aliases_and_ownership(self):
        for binary in ('am', 'mcp-agent-mail'):
            self.command(binary, '#!/bin/sh\necho ' + binary + '-existing\n')
        self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        ownership = {path: path.read_bytes() for path in (self.home / '.acfs/cloud/aliases').glob('*.json')}
        self.bundle('am', b'#!/bin/sh\ncase "$0" in *-stage/bin/*|*/.local/bin/am) echo am-new;; *) exit 9;; esac\n')
        failed = self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('installed binary verification failed: mcp-agent-mail', failed)
        for binary in ('am', 'mcp-agent-mail'):
            target = self.home / '.local/bin' / binary
            self.assertEqual(target.readlink(), self.bin / binary)
            self.assertEqual((self.bin / binary).read_text(), '#!/bin/sh\necho ' + binary + '-existing\n')
        for path, content in ownership.items():
            self.assertEqual(path.read_bytes(), content)
        self.bundle('am', b'#!/bin/sh\necho am-repaired\n')
        retry = self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('am-repaired (verified prebuilt)', retry)
        for binary in ('am', 'mcp-agent-mail'):
            self.assertFalse((self.home / '.local/bin' / binary).is_symlink())

    def test_failed_ubs_refresh_restores_bundled_modules_with_the_executable(self):
        helper = tarfile.TarInfo('share/ubs/modules/ubs-python.sh')
        old_helper = b'#!/bin/sh\necho old-module\n'
        helper.size = len(old_helper)
        self.bundle('ubs', extra=(helper, old_helper))
        self.bundle('ast-grep')
        self.run_setup('ubs', ACFS_CLOUD_AGENT='generic')
        executable = self.home / '.local/bin/ubs'
        module = self.home / '.local/share/ubs/modules/ubs-python.sh'
        old_executable = executable.read_bytes()
        new_helper = b'#!/bin/sh\necho new-module\n'
        helper.size = len(new_helper)
        self.bundle('ubs', b'#!/bin/sh\ncase "$0" in *-stage/bin/ubs) echo ubs-new;; *) exit 9;; esac\n',
                    extra=(helper, new_helper))
        failed = self.run_setup('ubs', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('installed binary verification failed: ubs', failed)
        self.assertEqual(executable.read_bytes(), old_executable)
        self.assertEqual(module.read_bytes(), old_helper)

    def test_multi_binary_promotion_failure_restores_every_previous_executable(self):
        self.bundle('am')
        self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        original = {name: (self.home / '.local/bin' / name).read_bytes() for name in ('am', 'mcp-agent-mail')}
        new_code = b'#!/bin/sh\necho am-new\n'
        self.bundle('am', new_code)
        legacy = self.home / '.local/bin/mcp-agent-mail'
        self.python_fault(f'''
import os, pathlib
replace = os.replace
def fail_second_binary(src, dst, *args, **kwargs):
    if pathlib.Path(dst) == pathlib.Path({str(legacy)!r}) and pathlib.Path(src).read_bytes() == {new_code!r}:
        raise OSError('injected second executable activation failure')
    return replace(src, dst, *args, **kwargs)
os.replace = fail_second_binary
''')
        failed = self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('injected second executable activation failure', failed)
        for name, content in original.items():
            self.assertEqual((self.home / '.local/bin' / name).read_bytes(), content)
        self.env.pop('PYTHONPATH')
        requests = (self.root / 'requests').read_text()
        warm = self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        self.assertIn('am 1.2.3 (already installed)', warm)
        self.assertEqual((self.root / 'requests').read_text(), requests)

    def interrupted_agent_mail_refresh(self):
        self.bundle('am')
        self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        original = {name: (self.home / '.local/bin' / name).read_bytes() for name in ('am', 'mcp-agent-mail')}
        new_code = b'#!/bin/sh\necho am-new\n'
        self.bundle('am', new_code)
        legacy = self.home / '.local/bin/mcp-agent-mail'
        self.python_fault(f'''
import os, pathlib
replace = os.replace
def interrupt_second_binary(src, dst, *args, **kwargs):
    if pathlib.Path(dst) == pathlib.Path({str(legacy)!r}) and pathlib.Path(src).read_bytes() == {new_code!r}:
        os._exit(73)
    # Retain an incomplete transaction for the later recovery tests by
    # failing the real restore operation too. A child-only exit now triggers
    # immediate recovery before setup returns, covered separately below.
    if pathlib.Path(dst) == pathlib.Path({str(self.home / '.local/bin/am')!r}) and pathlib.Path(src).read_bytes() == {original['am']!r}:
        raise OSError('injected rollback write failure')
    return replace(src, dst, *args, **kwargs)
os.replace = interrupt_second_binary
''')
        interrupted = self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('bundle activation failed', interrupted)
        self.assertNotIn('(verified prebuilt)', interrupted)
        log = (self.home / '.acfs/cloud/logs/am.log').read_text()
        self.assertIn('injected rollback write failure', log)
        self.assertIn('Immediate recovery did not complete', log)
        self.assertEqual((self.home / '.local/bin/am').read_bytes(), new_code)
        self.assertEqual(legacy.read_bytes(), original['mcp-agent-mail'])
        self.env.pop('PYTHONPATH')
        return original

    def test_killed_multi_binary_refresh_recovers_before_offline_warm_reuse(self):
        original = self.interrupted_agent_mail_refresh()
        requests = (self.root / 'requests').read_text()
        warm = self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        self.assertIn('am 1.2.3 (already installed)', warm)
        self.assertEqual((self.root / 'requests').read_text(), requests)
        for name, content in original.items():
            self.assertEqual((self.home / '.local/bin' / name).read_bytes(), content)

    def test_interrupted_bundle_recovery_survives_a_copied_cloud_snapshot(self):
        original = self.interrupted_agent_mail_refresh()
        target = self.home / '.local/bin/am'
        inode = target.stat().st_ino
        retained = self.root / 'home-before-snapshot-copy'
        self.home.rename(retained)
        shutil.copytree(retained, self.home, symlinks=True)
        self.assertNotEqual(target.stat().st_ino, inode)
        requests = (self.root / 'requests').read_text()
        output = self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        self.assertIn('am 1.2.3 (already installed)', output)
        self.assertEqual((self.root / 'requests').read_text(), requests)
        for name, content in original.items():
            self.assertEqual((self.home / '.local/bin' / name).read_bytes(), content)

    def test_partial_selection_recovers_interrupted_tool_before_guide_advertises_it(self):
        original = self.interrupted_agent_mail_refresh()
        bundle_url = 'https://mirror.invalid/v1/' + self.manifest['tools']['am']['file']
        requests = (self.root / 'requests').read_text().splitlines().count(bundle_url)
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        for name, content in original.items():
            self.assertEqual((self.home / '.local/bin' / name).read_bytes(), content)
        self.assertEqual((self.root / 'requests').read_text().splitlines().count(bundle_url), requests)
        self.assertIn('`am` / `mcp-agent-mail`', (self.home / '.acfs/cloud/AGENTS.md').read_text())

    def test_recovery_rejects_tampered_paths_without_touching_unrelated_files(self):
        self.interrupted_agent_mail_refresh()
        victim = self.home / 'unrelated-user-file'
        victim.write_bytes(b'keep this user file\n')
        journal = self.home / '.acfs/cloud/transactions/am.json'
        record = json.loads(journal.read_text())
        record['files'][0]['name'] = '../unrelated-user-file'
        journal.write_text(json.dumps(record))
        original_record = journal.read_bytes()
        requests = (self.root / 'requests').read_text()
        output = self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        self.assertIn('Unsafe bundle recovery path', output)
        self.assertEqual(victim.read_bytes(), b'keep this user file\n')
        self.assertEqual(journal.read_bytes(), original_record)
        self.assertEqual((self.root / 'requests').read_text(), requests)

    def test_recovery_preserves_concurrent_edits_and_keeps_original_backup(self):
        original = self.interrupted_agent_mail_refresh()
        target = self.home / '.local/bin/am'
        before = target.stat()
        edited = b'#!/bin/sh\necho am-own\n'
        self.assertEqual(len(edited), before.st_size)
        target.write_bytes(edited)
        os.utime(target, ns=(before.st_atime_ns, before.st_mtime_ns))
        output = self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        self.assertIn('Bundle files changed concurrently', output)
        self.assertNotIn('(already installed)', output)
        self.assertEqual(target.read_bytes(), edited)
        self.assertEqual((self.home / '.local/bin/mcp-agent-mail').read_bytes(), original['mcp-agent-mail'])
        backups = list(target.parent.glob('.am.acfs-cloud.*.before'))
        self.assertTrue(any(path.read_bytes() == original['am'] for path in backups))

    def test_promotion_lock_wait_obeys_existing_whole_job_deadline(self):
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        target = self.home / '.local/bin/br'
        original = target.read_bytes()
        with (self.home / '.acfs/cloud/transactions/br.lock').open('a') as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            start = time.monotonic()
            output = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_TIMEOUT='1')
            self.assertLess(time.monotonic() - start, 5)
            self.assertIn('timed out', output)
            self.assertEqual(target.read_bytes(), original)
        retry = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('br 1.2.3 (already installed)', retry)

    def test_timed_out_installed_probe_recovers_old_tool_without_redownloading(self):
        self.bundle()
        self.run_setup(ACFS_CLOUD_AGENT='generic')
        target = self.home / '.local/bin/br'
        original = target.read_bytes()
        reached = self.root / 'new-installed-probe-ran'
        self.bundle(content=(f'#!/bin/sh\ncase "$0" in *-stage/bin/br) echo br-new;; '
                             f'*) echo reached > {shlex.quote(str(reached))}; trap "" TERM; sleep 10;; esac\n').encode())
        started = time.monotonic()
        output = self.run_setup(ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1', ACFS_CLOUD_TIMEOUT='2')
        self.assertLess(time.monotonic() - started, 6)
        self.assertIn('timed out', output)
        self.assertEqual(reached.read_text(), 'reached\n')
        self.assertEqual(target.read_bytes(), original,
                         'A timed-out refresh must restore the working tool before the cloud session starts')
        journal = self.home / '.acfs/cloud/transactions/br.json'
        self.assertEqual(json.loads(journal.read_text())['state'], 'rolled-back')
        requests = (self.root / 'requests').read_text()
        recovered = self.run_setup(ACFS_CLOUD_AGENT='generic')
        self.assertIn('br 1.2.3 (already installed)', recovered)
        self.assertEqual(target.read_bytes(), original)
        self.assertEqual((self.root / 'requests').read_text(), requests)

    def test_killed_tool_job_restores_the_whole_bundle_before_session_starts(self):
        binaries = self.home / '.local/bin'
        binaries.mkdir(parents=True)
        original = {name: f'#!/bin/sh\necho {name}-working\n'.encode() for name in ('am', 'mcp-agent-mail')}
        for name, content in original.items():
            (binaries / name).write_bytes(content)
            (binaries / name).chmod(0o755)
        new_code = b'#!/bin/sh\necho am-interrupted-refresh\n'
        self.bundle('am', new_code)
        target = self.home / '.local/bin/am'
        reached = self.root / 'first-executable-promoted'
        self.python_fault(f'''
import os, pathlib, signal
replace = os.replace
def kill_job_after_first_binary(src, dst, *args, **kwargs):
    interrupt = pathlib.Path(dst) == pathlib.Path({str(target)!r}) and pathlib.Path(src).read_bytes() == {new_code!r}
    result = replace(src, dst, *args, **kwargs)
    if interrupt:
        pathlib.Path({str(reached)!r}).write_text('promoted')
        # The production supervisor starts the tool job in its own session.
        # Kill that job only, after the first of two real file replacements.
        os.kill(os.getpgid(0), signal.SIGKILL)
        os._exit(73)
    return result
os.replace = kill_job_after_first_binary
''')
        output = self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertEqual(reached.read_text(), 'promoted')
        self.assertNotIn('(verified prebuilt)', output)
        for name, content in original.items():
            self.assertEqual((self.home / '.local/bin' / name).read_bytes(), content,
                             'The next cloud task must not receive a half-updated Agent Mail bundle')
        journal = self.home / '.acfs/cloud/transactions/am.json'
        self.assertEqual(json.loads(journal.read_text())['state'], 'rolled-back')

    def test_killed_promotion_child_restores_bundle_before_session_starts(self):
        self.bundle('am')
        self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        binaries = self.home / '.local/bin'
        original = {name: (binaries / name).read_bytes() for name in ('am', 'mcp-agent-mail')}
        new_code = b'#!/bin/sh\necho am-interrupted-refresh\n'
        self.bundle('am', new_code)
        target = binaries / 'am'
        reached = self.root / 'promotion-child-interrupted'
        self.python_fault(f'''
import os, pathlib
replace = os.replace
def kill_promotion_after_first_binary(src, dst, *args, **kwargs):
    interrupt = pathlib.Path(dst) == pathlib.Path({str(target)!r}) and pathlib.Path(src).read_bytes() == {new_code!r}
    result = replace(src, dst, *args, **kwargs)
    if interrupt:
        pathlib.Path({str(reached)!r}).write_text('promoted')
        # Only the promotion process exits. Its enclosing Bash job records
        # the activation failure and exits zero through the normal path.
        os._exit(73)
    return result
os.replace = kill_promotion_after_first_binary
''')
        output = self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertEqual(reached.read_text(), 'promoted')
        self.assertIn('bundle activation failed', output)
        self.assertNotIn('tool job failed', output)
        self.assertNotIn('(verified prebuilt)', output)
        guide = (self.home / '.acfs/cloud/AGENTS.md').read_text()
        self.assertIn('`am` / `mcp-agent-mail`', guide)
        self.assertIn('Refresh failed, but the installed commands still pass', guide)
        self.assertIn('- `am`: bundle activation failed', guide)
        for name, content in original.items():
            self.assertEqual((binaries / name).read_bytes(), content,
                             'A failed activation must restore the entire bundle before the next task')
            self.assertEqual(self.probe_from_guide(name).stdout.strip(), name + ' 1.2.3')
        journal = self.home / '.acfs/cloud/transactions/am.json'
        self.assertEqual(json.loads(journal.read_text())['state'], 'rolled-back')

    def test_failed_activation_report_preserves_committed_bundle(self):
        self.bundle('am')
        self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        new_code = b'#!/bin/sh\necho am-verified-refresh\n'
        self.bundle('am', new_code)
        journal = self.home / '.acfs/cloud/transactions/am.json'
        self.python_fault(f'''
import json, os, pathlib
replace = os.replace
def interrupt_after_commit(src, dst, *args, **kwargs):
    committed = (pathlib.Path(dst) == pathlib.Path({str(journal)!r})
                 and json.loads(pathlib.Path(src).read_text())['state'] == 'committed')
    result = replace(src, dst, *args, **kwargs)
    if committed:
        os._exit(73)
    return result
os.replace = interrupt_after_commit
''')
        output = self.run_setup('am', ACFS_CLOUD_AGENT='generic', ACFS_CLOUD_REINSTALL='1')
        self.assertIn('bundle activation failed', output)
        self.assertNotIn('(verified prebuilt)', output)
        for name in ('am', 'mcp-agent-mail'):
            self.assertEqual((self.home / '.local/bin' / name).read_bytes(), new_code)
        self.assertEqual(json.loads(journal.read_text())['state'], 'committed')

    def test_failed_recovery_does_not_roll_back_another_invocations_transaction(self):
        self.interrupted_agent_mail_refresh()
        target = self.home / '.local/bin/am'
        journal = self.home / '.acfs/cloud/transactions/am.json'
        original_target, original_record = target.read_bytes(), journal.read_bytes()
        reached = self.root / 'initial-recovery-failed'
        self.python_fault(f'''
import pathlib, os
replace = os.replace
def fail_recovery_once(src, dst, *args, **kwargs):
    if (pathlib.Path(dst) == pathlib.Path({str(target)!r})
            and pathlib.Path(src).name.endswith('.before')
            and not pathlib.Path({str(reached)!r}).exists()):
        pathlib.Path({str(reached)!r}).write_text('failed once')
        raise OSError('injected prior-transaction recovery failure')
    return replace(src, dst, *args, **kwargs)
os.replace = fail_recovery_once
''')
        output = self.run_setup('am', ACFS_CLOUD_AGENT='generic')
        self.assertEqual(reached.read_text(), 'failed once')
        self.assertIn('bundle recovery failed', output)
        self.assertNotIn('(already installed)', output)
        self.assertEqual(target.read_bytes(), original_target)
        self.assertEqual(journal.read_bytes(), original_record)

    def test_reinstall_replaces_binary_atomically_for_existing_readers(self):
        original = b'#!/bin/sh\necho br-old\n'
        self.command('br', original.decode())
        self.bundle(content=b'#!/bin/sh\necho br-new\n')
        old = self.bin / 'br'
        # Install to the actual managed destination, rather than the fixture PATH.
        managed = self.home / '.local/bin/br'
        managed.parent.mkdir(parents=True)
        managed.write_bytes(old.read_bytes())
        managed.chmod(0o755)
        with managed.open('rb') as reader:
            output = self.run_setup(ACFS_CLOUD_REINSTALL='1')
            self.assertEqual(reader.read(), original)
        self.assertEqual(managed.read_bytes(), b'#!/bin/sh\necho br-new\n')
        self.assertIn('br-new (verified prebuilt)', output)

    def test_failed_reinstall_copy_preserves_working_binary(self):
        original = b'#!/bin/sh\necho br-old\n'
        managed = self.home / '.local/bin/br'
        managed.parent.mkdir(parents=True)
        managed.write_bytes(original)
        managed.chmod(0o755)
        self.bundle(content=b'#!/bin/sh\necho br-new\n')
        fault_bin = self.root / 'copy-fault-bin'
        fault_bin.mkdir()
        # Python's startup hook injects the filesystem fault in the actual
        # subprocess, without depending on or re-evaluating its source text.
        (fault_bin / 'sitecustomize.py').write_text(f'''
import pathlib, shutil
original_copy = shutil.copy2
def interrupted_copy(src, dst, *args, **kwargs):
    target = pathlib.Path(dst)
    if target.parent == pathlib.Path({str(managed.parent)!r}):
        target.write_bytes(b'interrupted binary copy')
        raise OSError('injected interrupted binary copy')
    return original_copy(src, dst, *args, **kwargs)
shutil.copy2 = interrupted_copy
''')
        self.env['PYTHONPATH'] = str(fault_bin)
        output = self.run_setup(ACFS_CLOUD_REINSTALL='1')
        self.assertEqual(managed.read_bytes(), original)
        result = subprocess.run([str(managed), '--version'], capture_output=True, text=True, timeout=5, check=True)
        self.assertEqual(result.stdout.strip(), 'br-old')
        self.assertIn('injected interrupted binary copy', output)
        self.assertNotIn('br-new (verified prebuilt)', output)

    def test_invalid_codex_skill_directory_is_rejected_before_writing(self):
        for directory in ('relative-skill', '/'):
            with self.subTest(directory=directory):
                output = self.run_setup(ACFS_CLOUD_AGENT='codex', ACFS_CLOUD_SKILL_DIR=directory)
                self.assertIn('ACFS_CLOUD_SKILL_DIR must be an absolute directory', output)
                self.assertFalse((self.home / '.acfs').exists())

    def test_missing_second_agent_mail_binary_rejected(self):
        self.bundle("am")
        self.manifest["tools"]["am"]["bins"] = ["am"]
        self.run_setup("am")
        self.assertFalse((self.home / ".local/bin/am").exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
