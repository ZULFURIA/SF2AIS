const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const installerPath = path.join(__dirname, '..', 'installer.nsh');
const transactionPath = path.join(__dirname, '..', 'scripts', 'Installer-Transaction.ps1');
const installer = fs.readFileSync(installerPath, 'utf8');
const transaction = fs.readFileSync(transactionPath, 'utf8');

test('NSIS installer embeds and begins the protected desktop snapshot before replacing files', () => {
  assert.match(installer, /!macro customInit[\s\S]*?File \/oname=\$PLUGINSDIR\\Installer-Transaction\.ps1/);
  assert.match(installer, /!macro customInit[\s\S]*?Call SF2AiSBeginTransaction/);
  assert.match(transaction, /desktop-transaction\.json/);
  assert.match(transaction, /icacls\.exe[\s\S]*?robocopy/);
  assert.match(transaction, /Get-ScheduledTask[\s\S]*?Export-ScheduledTask/);
});

test('NSIS installer rolls back backend failures and commits after startup reconciliation', () => {
  const backend = installer.indexOf('Install-Backend.ps1');
  const rollback = installer.indexOf('Push "Rollback"', backend);
  const startup = installer.indexOf('Startup-win.ps1', backend);
  const commit = installer.indexOf('Push "Commit"', startup);
  assert.ok(backend >= 0, 'backend install hook exists');
  assert.ok(rollback > backend, 'backend failure branch requests rollback');
  assert.ok(startup > rollback, 'startup preference is applied after backend setup');
  assert.ok(commit > startup, 'transaction commit follows startup reconciliation');
  assert.match(installer, /Function \.onInstFailed[\s\S]*?Push "Rollback"/);
});

test('transaction helper recovers interrupted journals and retains snapshots on restore failure', () => {
  assert.match(transaction, /Recovering an interrupted SF2AiS desktop installer transaction/);
  assert.match(transaction, /-Action Rollback/);
  assert.match(transaction, /Rollback snapshot is missing; preserving current install and journal/);
  assert.match(transaction, /Desktop restore failed[\s\S]*?snapshot retained/);
  assert.match(transaction, /Restore-RunEntries \$j[\s\S]*?Restore-Task \$j[\s\S]*?Remove-Item -LiteralPath \$journalPath/);
});
