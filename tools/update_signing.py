#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""WinUpdateLock update-manifest signing tool (Ed25519).

Private keys must stay outside the repository and release assets.  This tool is
build-time only; the application verifies signatures with its embedded public
keys using its own self-contained Ed25519 verifier.

Security notes:
- Known-key manual verification must use the published embedded public key hex.
  The client verifier is stricter than Python/OpenSSL about small-order points.
- Private keys are stored unencrypted (PKCS#8). keygen restricts the key
  directory ACL on Windows when possible and refuses non-empty or in-repo
  directories, but the operator must still keep offline backups.
"""
import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

try:
    from cryptography.hazmat.primitives import serialization
    from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PrivateKey
except Exception as exc:  # pragma: no cover
    raise SystemExit('Python cryptography is required for update signing: ' + str(exc))

REPO = 'xiyan1314/win-update-lock'
KEY_ID_RE = re.compile(r'[A-Za-z0-9._-]{1,64}\Z')
VERSION_RE = re.compile(r'(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\Z')
SHA256_RE = re.compile(r'[0-9A-F]{64}\Z')
SIGNATURE_HEX_RE = re.compile(r'[0-9A-Fa-f]{128}\Z')
MANIFEST_FIELDS = (
    'format', 'algorithm', 'repository', 'version', 'tag',
    'assetName', 'assetUrl', 'assetSize', 'assetSha256',
)
ENVELOPE_FIELDS = ('format', 'algorithm', 'keyId', 'signature')


def _write_bytes(path, data):
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def _is_int(value):
    return isinstance(value, int) and not isinstance(value, bool)


def _strict_object_pairs(pairs):
    obj = {}
    for key, value in pairs:
        if key in obj:
            raise ValueError('duplicate JSON key: ' + key)
        obj[key] = value
    return obj


def _parse_json_bytes(data, label):
    try:
        text = data.decode('utf-8')
    except UnicodeDecodeError:
        raise SystemExit(label + ': invalid UTF-8')
    try:
        return json.loads(text, object_pairs_hook=_strict_object_pairs)
    except Exception as exc:
        raise SystemExit(label + ': invalid JSON: ' + str(exc))


def _validate_manifest_obj(manifest):
    if not isinstance(manifest, dict):
        raise SystemExit('update manifest is not a JSON object')
    if set(manifest.keys()) != set(MANIFEST_FIELDS) or len(manifest) != len(MANIFEST_FIELDS):
        raise SystemExit('update manifest fields are not exactly the expected 9 fields')
    if not _is_int(manifest['format']) or manifest['format'] != 1:
        raise SystemExit('update manifest format must be integer 1')
    if manifest['algorithm'] != 'ed25519':
        raise SystemExit('update manifest algorithm must be ed25519')
    for field in ('repository', 'version', 'tag', 'assetName', 'assetUrl', 'assetSha256'):
        if not isinstance(manifest[field], str):
            raise SystemExit('update manifest field is not a string: ' + field)
    if manifest['repository'] != REPO:
        raise SystemExit('update manifest repository must be ' + REPO)
    version = manifest['version']
    if not VERSION_RE.fullmatch(version):
        raise SystemExit('invalid update manifest version: ' + version)
    tag = manifest['tag']
    if tag != 'v' + version:
        raise SystemExit('update manifest tag must be v<version>')
    expected_name = 'WinUpdateLock-v' + version + '-portable.zip'
    if manifest['assetName'] != expected_name:
        raise SystemExit('update manifest assetName must be ' + expected_name)
    expected_url = 'https://github.com/' + REPO + '/releases/download/' + tag + '/' + expected_name
    if manifest['assetUrl'] != expected_url:
        raise SystemExit('update manifest assetUrl is not the expected Release URL')
    if not _is_int(manifest['assetSize']) or not (0 < manifest['assetSize'] <= 209715200):
        raise SystemExit('update manifest assetSize is out of range')
    if not isinstance(manifest['assetSha256'], str) or not SHA256_RE.fullmatch(manifest['assetSha256']):
        raise SystemExit('update manifest assetSha256 must be 64 uppercase hex characters')
    return manifest


def _current_user_sid():
    output = subprocess.check_output(['whoami', '/user'], text=True, errors='replace')
    match = re.search(r'S-1-5-\d+(?:-\d+)+', output)
    if not match:
        raise RuntimeError('could not determine current user SID from whoami /user')
    return match.group(0)


def _harden_key_dir(path):
    if os.name != 'nt':
        os.chmod(path, 0o700)
        return
    sid = _current_user_sid()
    result = subprocess.run(
        ['icacls', str(path), '/inheritance:r', '/grant:r',
         '*' + sid + ':(OI)(CI)F', '*S-1-5-18:(OI)(CI)F', '*S-1-5-32-544:(OI)(CI)F'],
        capture_output=True, text=True, errors='replace',
    )
    if result.returncode != 0:
        raise RuntimeError((result.stderr or result.stdout or 'icacls failed').strip())
    print('keyDirAcl=current-user/SYSTEM/Administrators-only')


def cmd_keygen(args):
    if not KEY_ID_RE.fullmatch(args.key_id):
        raise SystemExit('invalid key id')
    out = Path(args.out_dir)
    repo_root = Path(__file__).resolve().parent.parent
    resolved_out = out.resolve()
    try:
        resolved_out.relative_to(repo_root)
    except ValueError:
        pass
    else:
        raise SystemExit('refusing to create signing keys inside the repository: ' + str(out))
    if out.exists():
        raise SystemExit('refusing to use an existing key directory (choose a new path): ' + str(out))
    out.mkdir(parents=True, exist_ok=False)
    try:
        _harden_key_dir(out)
    except Exception as exc:
        try:
            out.rmdir()
        except Exception:
            pass
        raise SystemExit('could not restrict key directory ACL; refusing to create keys: ' + str(exc))
    priv_path = out / (args.key_id + '_private.pem')
    pub_pem = out / (args.key_id + '_public.pem')
    pub_hex = out / (args.key_id + '_public.hex')
    for candidate in (priv_path, pub_pem, pub_hex):
        if candidate.exists():
            raise SystemExit('refusing to overwrite existing key file: ' + str(candidate))
    private_key = Ed25519PrivateKey.generate()
    private_bytes = private_key.private_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PrivateFormat.PKCS8,
        encryption_algorithm=serialization.NoEncryption(),
    )
    public_key = private_key.public_key()
    public_pem_bytes = public_key.public_bytes(
        encoding=serialization.Encoding.PEM,
        format=serialization.PublicFormat.SubjectPublicKeyInfo,
    )
    raw_public = public_key.public_bytes(
        encoding=serialization.Encoding.Raw,
        format=serialization.PublicFormat.Raw,
    )
    if len(raw_public) != 32:
        raise SystemExit('unexpected public key length')
    _write_bytes(priv_path, private_bytes)
    _write_bytes(pub_pem, public_pem_bytes)
    _write_bytes(pub_hex, (raw_public.hex() + '\n').encode('ascii'))
    try:
        os.chmod(priv_path, 0o600)
    except Exception:
        pass
    print('keyId=' + args.key_id)
    print('publicKeyHex=' + raw_public.hex())
    print('privateKey=' + str(priv_path))
    print('publicKeyFile=' + str(pub_hex))
    print('WARNING: private keys are unencrypted at rest; protect and back up offline.', file=sys.stderr)


def _load_private_key(path):
    data = Path(path).read_bytes()
    key = serialization.load_pem_private_key(data, password=None)
    if not isinstance(key, Ed25519PrivateKey):
        raise SystemExit('not an Ed25519 private key')
    return key


def cmd_build_manifest(args):
    zip_path = Path(args.zip)
    if not zip_path.is_file():
        raise SystemExit('zip not found: ' + str(zip_path))
    data = zip_path.read_bytes()
    sha = hashlib.sha256(data).hexdigest().upper()
    version = args.version
    tag = args.tag or ('v' + version)
    repository = args.repository or REPO
    asset_name = zip_path.name
    if not VERSION_RE.fullmatch(version):
        raise SystemExit('invalid version (expected X.Y.Z without leading zeros): ' + version)
    if tag != 'v' + version:
        raise SystemExit('tag must be v<version>: ' + tag)
    if repository != REPO:
        raise SystemExit('repository must be ' + REPO)
    expected_name = 'WinUpdateLock-v' + version + '-portable.zip'
    if asset_name != expected_name:
        raise SystemExit('zip file name must be ' + expected_name + ': ' + asset_name)
    manifest = {
        'format': 1,
        'algorithm': 'ed25519',
        'repository': repository,
        'version': version,
        'tag': tag,
        'assetName': asset_name,
        'assetUrl': 'https://github.com/' + repository + '/releases/download/' + tag + '/' + asset_name,
        'assetSize': len(data),
        'assetSha256': sha,
    }
    _validate_manifest_obj(manifest)
    payload = (json.dumps(manifest, ensure_ascii=False, indent=2) + '\n').encode('utf-8')
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(payload)
    print('manifest=' + str(out))
    print('assetSha256=' + sha)
    print('assetSize=' + str(len(data)))


def cmd_sign_manifest(args):
    if not KEY_ID_RE.fullmatch(args.key_id):
        raise SystemExit('invalid key id')
    manifest = Path(args.manifest).read_bytes()
    _validate_manifest_obj(_parse_json_bytes(manifest, 'update manifest'))
    key = _load_private_key(args.key)
    signature = key.sign(manifest)
    if len(signature) != 64:
        raise SystemExit('unexpected signature length')
    envelope = {
        'format': 1,
        'algorithm': 'ed25519',
        'keyId': args.key_id,
        'signature': signature.hex(),
    }
    payload = (json.dumps(envelope, ensure_ascii=False, indent=2) + '\n').encode('utf-8')
    out = Path(args.out)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_bytes(payload)
    print('signature=' + str(out))
    print('keyId=' + args.key_id)


def cmd_verify_manifest(args):
    if not KEY_ID_RE.fullmatch(args.key_id):
        raise SystemExit('invalid key id')
    manifest = Path(args.manifest).read_bytes()
    envelope = _parse_json_bytes(Path(args.signature).read_bytes(), 'signature envelope')
    if not isinstance(envelope, dict):
        raise SystemExit('signature envelope is not a JSON object')
    if set(envelope.keys()) != set(ENVELOPE_FIELDS) or len(envelope) != len(ENVELOPE_FIELDS):
        raise SystemExit('signature envelope fields are not exactly the expected 4 fields')
    if not _is_int(envelope['format']) or envelope['format'] != 1:
        raise SystemExit('unsupported signature envelope format')
    if envelope['algorithm'] != 'ed25519':
        raise SystemExit('unsupported signature algorithm')
    if not isinstance(envelope['keyId'], str) or not KEY_ID_RE.fullmatch(envelope['keyId']):
        raise SystemExit('invalid envelope keyId')
    if envelope['keyId'] != args.key_id:
        raise SystemExit('keyId mismatch')
    if not isinstance(envelope['signature'], str) or not SIGNATURE_HEX_RE.fullmatch(envelope['signature']):
        raise SystemExit('signature must be exactly 128 hex characters')
    public_hex = args.public_key_hex.strip().lower()
    if not re.fullmatch(r'[0-9a-f]{64}', public_hex):
        raise SystemExit('bad public key hex (expected 64 hex characters)')
    raw_public = bytes.fromhex(public_hex)
    signature = bytes.fromhex(envelope['signature'])
    public_key = serialization.load_der_public_key(
        bytes.fromhex('302a300506032b6570032100') + raw_public
    )
    public_key.verify(signature, manifest)
    _validate_manifest_obj(_parse_json_bytes(manifest, 'update manifest'))
    print('VERIFY_OK keyId=' + args.key_id)


def main():
    parser = argparse.ArgumentParser(description='WinUpdateLock Ed25519 update-manifest signing tool')
    sub = parser.add_subparsers(dest='cmd', required=True)
    p = sub.add_parser('keygen')
    p.add_argument('--out-dir', required=True)
    p.add_argument('--key-id', required=True)
    p.set_defaults(func=cmd_keygen)
    p = sub.add_parser('build-manifest')
    p.add_argument('--version', required=True)
    p.add_argument('--tag', default='')
    p.add_argument('--zip', required=True)
    p.add_argument('--out', required=True)
    p.add_argument('--repository', default='')
    p.set_defaults(func=cmd_build_manifest)
    p = sub.add_parser('sign-manifest')
    p.add_argument('--manifest', required=True)
    p.add_argument('--key', required=True)
    p.add_argument('--key-id', required=True)
    p.add_argument('--out', required=True)
    p.set_defaults(func=cmd_sign_manifest)
    p = sub.add_parser('verify-manifest')
    p.add_argument('--manifest', required=True)
    p.add_argument('--signature', required=True)
    p.add_argument('--key-id', required=True)
    p.add_argument('--public-key-hex', required=True)
    p.set_defaults(func=cmd_verify_manifest)
    args = parser.parse_args()
    args.func(args)


if __name__ == '__main__':
    main()
