const test = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { verifyManifest, verifyArtifact, validateManifest, compareVersions, keyIdForPublicKey } = require('../release-verifier');

function signedFixture(overrides = {}) {
  const pair = crypto.generateKeyPairSync('ed25519');
  const bytes = Buffer.from(JSON.stringify({
    schema_version: 1, channel: 'stable', key_id: keyIdForPublicKey(pair.publicKey), version: '1.2.3',
    generated_at: '2026-12-14T10:00:00.000Z', expires_at: '2027-01-13T10:00:00.000Z',
    releases: [{ platform: 'windows', arch: 'x64', version: '1.2.3', filename: 'SF2AiS-Desktop-Setup-1.2.3-x64.exe', size: 3, sha256: crypto.createHash('sha256').update('abc').digest('hex') }],
    ...overrides
  }));
  return { bytes, signature: crypto.sign(null, bytes, pair.privateKey).toString('base64'), publicKey: pair.publicKey, privateKey: pair.privateKey };
}
test('accepts a correctly signed manifest and artifact digest', () => {
  const f = signedFixture();
  const m = verifyManifest(f.bytes, f.signature, Date.parse('2026-12-14T12:00:00Z'), f.publicKey);
  assert.equal(m.version, '1.2.3');
  assert.equal(verifyArtifact(Buffer.from('abc'), m.releases[0]), true);
});
test('rejects a modified manifest', () => {
  const f = signedFixture();
  assert.throws(() => verifyManifest(Buffer.from(f.bytes.toString().replace('1.2.3', '1.2.4')), f.signature, Date.parse('2026-12-14T12:00:00Z'), f.publicKey), /signature verification failed/);
});
test('rejects expired manifests', () => {
  const f = signedFixture();
  assert.throws(() => verifyManifest(f.bytes, f.signature, Date.parse('2027-02-01T00:00:00Z'), f.publicKey), /timestamps are invalid or expired/);
});
test('rejects duplicate platform and architecture entries', () => {
  const f = signedFixture({ releases: [
    { platform: 'windows', arch: 'x64', version: '1.2.3', filename: 'one.exe', size: 1, sha256: 'a'.repeat(64) },
    { platform: 'windows', arch: 'x64', version: '1.2.3', filename: 'two.exe', size: 1, sha256: 'b'.repeat(64) }
  ] });
  assert.throws(() => verifyManifest(f.bytes, f.signature, Date.parse('2026-12-14T12:00:00Z'), f.publicKey), /Duplicate platform/);
});
test('rejects artifact hash or size mismatch', () => {
  const f = signedFixture();
  const m = validateManifest(JSON.parse(f.bytes.toString()), Date.parse('2026-12-14T12:00:00Z'));
  assert.throws(() => verifyArtifact(Buffer.from('abd'), m.releases[0]), /SHA-256/);
  assert.throws(() => verifyArtifact(Buffer.from('ab'), m.releases[0]), /size/);
});
test('rejects malformed signature encoding', () => {
  const f = signedFixture();
  assert.throws(() => verifyManifest(f.bytes, 'not-a-signature', Date.parse('2026-12-14T12:00:00Z'), f.publicKey), /signature is malformed/);
});

test('compares semantic versions including prerelease identifiers', () => {
  assert.equal(compareVersions('1.2.3', '1.2.2'), 1);
  assert.equal(compareVersions('1.2.3', '1.2.3-rc.1'), 1);
  assert.equal(compareVersions('1.2.3-rc.2', '1.2.3-rc.1'), 1);
  assert.equal(compareVersions('1.2.3-rc.10', '1.2.3-rc.2'), 1);
  assert.equal(compareVersions('1.2.3-alpha', '1.2.3-beta'), -1);
  assert.equal(compareVersions('1.2.3+build.2', '1.2.3+build.1'), 0);
});
test('rejects malformed semantic versions', () => {
  assert.throws(() => compareVersions('latest', '1.2.3'), /Unsupported semantic version/);
});

test('rejects a manifest with an incorrect signing key identifier', () => {
  const f = signedFixture();
  const payload = JSON.parse(f.bytes.toString());
  payload.key_id = '0'.repeat(64);
  const bytes = Buffer.from(JSON.stringify(payload));
  const signature = crypto.sign(null, bytes, f.privateKey).toString('base64');
  assert.throws(() => verifyManifest(bytes, signature, Date.parse('2026-12-14T12:00:00Z'), f.publicKey), /key identifier does not match/);
});
