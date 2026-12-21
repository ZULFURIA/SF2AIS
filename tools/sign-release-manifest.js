const fs = require('fs');
const path = require('path');
const crypto = require('crypto');
const root = path.resolve(__dirname, '..');
const releaseDir = path.resolve(process.argv[2] || path.join(root, 'probe-app', 'dist'));
const keyPath = process.env.SF2AIS_RELEASE_SIGNING_KEY;
if (!keyPath || !fs.existsSync(keyPath)) throw new Error('Set SF2AIS_RELEASE_SIGNING_KEY to the protected Ed25519 private-key PEM path.');
const relativeKeyPath = path.relative(root, path.resolve(keyPath));
if (!relativeKeyPath.startsWith('..' + path.sep) && relativeKeyPath !== '..' && !path.isAbsolute(relativeKeyPath)) throw new Error('The release signing private key must remain outside the repository.');
const version = JSON.parse(fs.readFileSync(path.join(root, 'probe-app', 'package.json'), 'utf8')).version;
if (!/^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$/.test(version)) throw new Error('Desktop package version is invalid.');
const v = version.replaceAll('.', '\\.');
const patterns = [
  { platform: 'windows', arch: 'x64', re: new RegExp('^SF2AiS-Desktop-Setup-' + v + '-x64\\.exe$') },
  { platform: 'windows', arch: 'arm64', re: new RegExp('^SF2AiS-Desktop-Setup-' + v + '-arm64\\.exe$') },
  { platform: 'macos', arch: 'x64', re: new RegExp('^SF2AiS-Desktop-' + v + '-x64\\.(dmg|zip)$') },
  { platform: 'macos', arch: 'arm64', re: new RegExp('^SF2AiS-Desktop-' + v + '-arm64\\.(dmg|zip)$') },
  { platform: 'linux', arch: 'x64', re: new RegExp('^SF2AiS-Desktop-' + v + '-x64\\.(AppImage|deb)$') },
  { platform: 'linux', arch: 'arm64', re: new RegExp('^SF2AiS-Desktop-' + v + '-arm64\\.(AppImage|deb)$') }
];
const releases = [];
for (const item of patterns) {
  const filename = fs.readdirSync(releaseDir)
    .filter(name => item.re.test(name))
    .sort((left, right) => {
      // Keep signer selection identical to main.py's download endpoint:
      // macOS prefers DMG over ZIP; Linux prefers AppImage over DEB.
      const preference = name => name.endsWith('.dmg') || name.endsWith('.AppImage') ? 0
        : name.endsWith('.zip') || name.endsWith('.deb') ? 1 : 0;
      return preference(left) - preference(right) || left.localeCompare(right);
    })[0];
  if (!filename) continue;
  const filePath = path.join(releaseDir, filename);
  const stat = fs.statSync(filePath);
  if (!stat.isFile() || stat.size < 1) continue;
  releases.push({ platform: item.platform, arch: item.arch, version, filename, size: stat.size, sha256: crypto.createHash('sha256').update(fs.readFileSync(filePath)).digest('hex') });
}
if (!releases.length) throw new Error('No version-matched desktop installer artifacts were found.');
const privateKey = crypto.createPrivateKey(fs.readFileSync(keyPath));
if (privateKey.asymmetricKeyType !== 'ed25519') throw new Error('Release signing key must be Ed25519.');
const publicKey = crypto.createPublicKey(privateKey);
const keyId = crypto.createHash('sha256').update(publicKey.export({ type: 'spki', format: 'der' })).digest('hex');
const now = new Date();
const manifest = { schema_version: 1, channel: 'stable', key_id: keyId, version, generated_at: now.toISOString(), expires_at: new Date(now.getTime() + 30 * 24 * 60 * 60 * 1000).toISOString(), releases };
const bytes = Buffer.from(JSON.stringify(manifest, null, 2) + '\n', 'utf8');
const signature = crypto.sign(null, bytes, privateKey).toString('base64') + '\n';
fs.mkdirSync(releaseDir, { recursive: true });
const manifestPath = path.join(releaseDir, 'sf2ais-release-manifest.json');
const signaturePath = path.join(releaseDir, 'sf2ais-release-manifest.sig');
const manifestTemp = manifestPath + '.tmp';
const signatureTemp = signaturePath + '.tmp';
fs.writeFileSync(manifestTemp, bytes, { flag: 'w' });
fs.writeFileSync(signatureTemp, signature, { flag: 'w' });
fs.renameSync(manifestTemp, manifestPath);
fs.renameSync(signatureTemp, signaturePath);
console.log('Signed manifest created for ' + releases.length + ' platform/architecture artifact(s), version ' + version + '.');
