
const crypto = require('crypto');
const PINNED_PUBLIC_KEY = '-----BEGIN PUBLIC KEY-----\nMCowBQYDK2VwAyEAarYFLv03OWTlCrXSLCntQIJrTeE9XmCDYCV9FQE3RGk=\n-----END PUBLIC KEY-----\n';

function validateManifest(manifest, now = Date.now()) {
  if (!manifest || typeof manifest !== 'object' || Array.isArray(manifest)) throw new Error('Release manifest is not an object.');
  if (manifest.schema_version !== 1 || manifest.channel !== 'stable') throw new Error('Unsupported release manifest schema or channel.');
  if (typeof manifest.version !== 'string' || !/^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$/.test(manifest.version)) throw new Error('Release manifest version is invalid.');
  const generated = Date.parse(manifest.generated_at);
  const expires = Date.parse(manifest.expires_at);
  if (!Number.isFinite(generated) || !Number.isFinite(expires) || generated > now + 5 * 60 * 1000 || expires <= now || expires <= generated || expires - generated > 90 * 24 * 60 * 60 * 1000) throw new Error('Release manifest timestamps are invalid or expired.');
  if (!Array.isArray(manifest.releases) || manifest.releases.length < 1 || manifest.releases.length > 32) throw new Error('Release manifest entries are invalid.');
  const seen = new Set();
  for (const entry of manifest.releases) {
    if (!entry || !['windows', 'macos', 'linux'].includes(entry.platform) || !['x64', 'arm64'].includes(entry.arch)) throw new Error('Release platform or architecture is invalid.');
    if (entry.version !== manifest.version || typeof entry.filename !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9._-]{0,180}$/.test(entry.filename)) throw new Error('Release filename or version is invalid.');
    if (!Number.isSafeInteger(entry.size) || entry.size < 1 || entry.size > 2 * 1024 * 1024 * 1024) throw new Error('Release size is invalid.');
    if (typeof entry.sha256 !== 'string' || !/^[a-f0-9]{64}$/.test(entry.sha256)) throw new Error('Release SHA-256 is invalid.');
    const key = entry.platform + ':' + entry.arch;
    if (seen.has(key)) throw new Error('Duplicate platform/architecture release entry.');
    seen.add(key);
  }
  return manifest;
}
function keyIdForPublicKey(publicKey = PINNED_PUBLIC_KEY) {
  const key = publicKey && publicKey.type === 'public' ? publicKey : crypto.createPublicKey(publicKey);
  return crypto.createHash('sha256').update(key.export({ type: 'spki', format: 'der' })).digest('hex');
}

function verifyManifest(manifestBytes, signatureText, now = Date.now(), publicKey = PINNED_PUBLIC_KEY) {
  const bytes = Buffer.isBuffer(manifestBytes) ? manifestBytes : Buffer.from(manifestBytes);
  const encoded = String(signatureText || '').trim();
  if (!/^[A-Za-z0-9+/]{80,100}={0,2}$/.test(encoded)) throw new Error('Release manifest signature is malformed.');
  const signature = Buffer.from(encoded, 'base64');
  if (signature.length !== 64 || signature.toString('base64') !== encoded) throw new Error('Release manifest signature encoding is invalid.');
  const verificationKey = publicKey && publicKey.type === 'public' ? publicKey : crypto.createPublicKey(publicKey);
  if (!crypto.verify(null, bytes, verificationKey, signature)) throw new Error('Release manifest signature verification failed.');
  let manifest;
  try { manifest = JSON.parse(bytes.toString('utf8')); } catch { throw new Error('Release manifest JSON is invalid.'); }
  if (manifest.key_id !== keyIdForPublicKey(publicKey)) throw new Error('Release manifest signing key identifier does not match the pinned key.');
  return validateManifest(manifest, now);
}

function compareVersions(left, right) {
  const parse = value => {
    const match = String(value).match(/^(\d+)\.(\d+)\.(\d+)(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$/);
    if (!match) throw new Error('Unsupported semantic version in release metadata.');
    return { core: match.slice(1, 4).map(Number), pre: match[4] ? match[4].split('.') : [] };
  };
  const a = parse(left), b = parse(right);
  for (let i = 0; i < 3; i++) if (a.core[i] !== b.core[i]) return a.core[i] > b.core[i] ? 1 : -1;
  if (!a.pre.length || !b.pre.length) return a.pre.length === b.pre.length ? 0 : a.pre.length ? -1 : 1;
  const length = Math.max(a.pre.length, b.pre.length);
  for (let i = 0; i < length; i++) {
    if (a.pre[i] === undefined) return -1;
    if (b.pre[i] === undefined) return 1;
    if (a.pre[i] === b.pre[i]) continue;
    const an = /^\d+$/.test(a.pre[i]), bn = /^\d+$/.test(b.pre[i]);
    if (an && bn) return BigInt(a.pre[i]) > BigInt(b.pre[i]) ? 1 : -1;
    if (an !== bn) return an ? -1 : 1;
    return a.pre[i] > b.pre[i] ? 1 : -1;
  }
  return 0;
}

function verifyArtifact(bytes, entry) {
  const data = Buffer.isBuffer(bytes) ? bytes : Buffer.from(bytes);
  if (data.length !== entry.size) throw new Error('Downloaded installer size does not match the signed release manifest.');
  if (crypto.createHash('sha256').update(data).digest('hex') !== entry.sha256) throw new Error('Downloaded installer SHA-256 does not match the signed release manifest.');
  return true;
}
module.exports = { PINNED_PUBLIC_KEY, validateManifest, verifyManifest, verifyArtifact, compareVersions, keyIdForPublicKey };
