const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const root = path.resolve(__dirname, '..');
const main = fs.readFileSync(path.join(root, 'main.js'), 'utf8');
const preload = fs.readFileSync(path.join(root, 'preload.js'), 'utf8');
const renderer = fs.readFileSync(path.join(root, 'renderer', 'app.js'), 'utf8');
const html = fs.readFileSync(path.join(root, 'renderer', 'index.html'), 'utf8');
const guide = fs.readFileSync(path.join(root, 'OPERATING_GUIDE.md'), 'utf8');

test('Administrator PowerShell is a single Windows-only desktop IPC action', () => {
  assert.equal(main.split("ipcMain.handle('open-admin-powershell'").length - 1, 1);
  const start = main.indexOf("ipcMain.handle('open-admin-powershell'");
  const end = main.indexOf("ipcMain.handle('open-external'", start);
  assert.ok(start >= 0 && end > start);
  const handler = main.slice(start, end);
  assert.ok(handler.includes("process.platform !== 'win32'"));
  assert.ok(handler.indexOf('dialog.showMessageBox') < handler.indexOf("execFile('powershell.exe'"));
  assert.ok(handler.includes('confirmation.response !== 1'));
  assert.ok(handler.includes('-Verb RunAs'));
  assert.ok(handler.includes('return { opened: false, cancelled: true }'));
  assert.ok(!handler.includes('request.command') && !handler.includes('request.args'));
});

test('the preload exposes no command payload for elevated PowerShell', () => {
  assert.ok(preload.includes("openAdminPowerShell: () => ipcRenderer.invoke('open-admin-powershell')"));
  assert.ok(!preload.includes('openAdminPowerShell: (command'));
});

test('the UI keeps elevated PowerShell local and separate from the AI sandbox', () => {
  assert.ok(html.includes('id="admin-powershell-card"'));
  assert.ok(html.includes('id="btn-open-admin-powershell"'));
  assert.ok(html.includes('not available to AI clients'));
  assert.ok(renderer.includes("window.api.runtime==='web'&&adminPowerShellCard)adminPowerShellCard.style.display='none'"));
  assert.ok(renderer.includes('window.api.openAdminPowerShell()'));
  assert.ok(guide.includes('Administrator PowerShell (Windows desktop only)'));
});
