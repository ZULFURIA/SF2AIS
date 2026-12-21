(() => {
  "use strict";

  const request = async ({ method = "GET", path, body }) => {
    if (typeof path !== "string" || !path.startsWith("/") || path.startsWith("//")) {
      throw new Error("Invalid SF2AiS API path.");
    }
    const response = await fetch(path, {
      method,
      credentials: "same-origin",
      cache: "no-store",
      headers: {
        Accept: "application/json",
        ...(body === undefined ? {} : { "Content-Type": "application/json" })
      },
      body: body === undefined ? undefined : JSON.stringify(body)
    });
    const raw = await response.text();
    let payload = raw;
    try { payload = raw ? JSON.parse(raw) : null; } catch { /* keep text response */ }
    if (!response.ok) {
      const detail = payload && typeof payload === "object"
        ? (payload.detail || payload.message || payload.error)
        : payload;
      throw new Error(detail || `SF2AiS request failed (HTTP ${response.status}).`);
    }
    return payload;
  };

  const RELEASE_PUBLIC_KEY = 'MCowBQYDK2VwAyEAarYFLv03OWTlCrXSLCntQIJrTeE9XmCDYCV9FQE3RGk=';
  const RELEASE_KEY_ID = '6e6f0004a29c184a8221019bccdeb639dce202776f72a11e39182e386804ad66';
  const bytesToHex = bytes => [...new Uint8Array(bytes)].map(value => value.toString(16).padStart(2, '0')).join('');
  const fetchVerifiedManifest = async () => {
    if (!crypto?.subtle || !crypto.subtle.importKey) throw new Error('This browser cannot verify signed SF2AiS releases. Use the desktop app to download updates.');
    const [manifestResponse, signatureResponse] = await Promise.all([
      fetch('/api/desktop/release-manifest', { credentials: 'same-origin', cache: 'no-store' }),
      fetch('/api/desktop/release-manifest.sig', { credentials: 'same-origin', cache: 'no-store' })
    ]);
    if (!manifestResponse.ok || !signatureResponse.ok) throw new Error('A signed desktop release manifest is not available. Updates are blocked until the server publishes one.');
    if (new URL(manifestResponse.url).origin !== location.origin || new URL(signatureResponse.url).origin !== location.origin) throw new Error('Release manifest redirects are not permitted.');
    const manifestBytes = await manifestResponse.arrayBuffer();
    const signatureText = (await signatureResponse.text()).trim();
    if (!/^[A-Za-z0-9+/]{80,100}={0,2}$/.test(signatureText)) throw new Error('Release manifest signature is malformed.');
    const decode = value => Uint8Array.from(atob(value), char => char.charCodeAt(0));
    const key = await crypto.subtle.importKey('spki', decode(RELEASE_PUBLIC_KEY), { name: 'Ed25519' }, false, ['verify']);
    if (!await crypto.subtle.verify({ name: 'Ed25519' }, key, decode(signatureText), manifestBytes)) throw new Error('Release manifest signature verification failed.');
    let manifest;
    try { manifest = JSON.parse(new TextDecoder().decode(manifestBytes)); } catch { throw new Error('Release manifest JSON is invalid.'); }
    const now = Date.now(), generated = Date.parse(manifest.generated_at), expires = Date.parse(manifest.expires_at);
    if (manifest.schema_version !== 1 || manifest.channel !== 'stable' || manifest.key_id !== RELEASE_KEY_ID || !/^\d+\.\d+\.\d+(?:[-+][0-9A-Za-z.-]+)?$/.test(manifest.version) ||
        !Number.isFinite(generated) || !Number.isFinite(expires) || generated > now + 300000 || expires <= now || expires <= generated || expires - generated > 90 * 86400000 ||
        !Array.isArray(manifest.releases) || manifest.releases.length < 1 || manifest.releases.length > 32) throw new Error('Release manifest is expired or invalid.');
    const entries = new Set();
    for (const item of manifest.releases) {
      const key = item.platform + ':' + item.arch;
      if (!['windows','macos','linux'].includes(item.platform) || !['x64','arm64'].includes(item.arch) || item.version !== manifest.version ||
          typeof item.filename !== 'string' || !/^[A-Za-z0-9][A-Za-z0-9._-]{0,180}$/.test(item.filename) ||
          !Number.isSafeInteger(item.size) || item.size < 1 || item.size > 2 * 1024 * 1024 * 1024 || !/^[a-f0-9]{64}$/.test(item.sha256) || entries.has(key)) {
        throw new Error('Release manifest contains an invalid or duplicate artifact entry.');
      }
      entries.add(key);
    }
    return manifest;
  };
  const fetchVerifiedRelease = async (platform, arch) => {
    const manifest = await fetchVerifiedManifest();
    const release = manifest.releases.find(item => item.platform === platform && item.arch === arch);
    if (!release) throw new Error('No signed installer is available for this platform and architecture.');
    return release;
  };

  const api = {
    runtime: "web",
    getAppVersion: async () => {
      const result = await request({ method: "GET", path: "/api/desktop/version" });
      return result.version;
    },
    checkForUpdates: async () => {
      const manifest = await fetchVerifiedManifest();
      return { latestVersion: manifest.version, expiresAt: manifest.expires_at, releaseCount: manifest.releases.length };
    },
    getConfig: async () => ({
      gatewayUrl: location.origin,
      probeToken: "",
      duckdnsSubdomain: "",
      duckdnsToken: "",
      intervalMinutes: 5,
      startWithWindows: false
    }),
    saveConfig: async () => {
      throw new Error("Local probe settings are managed by the installed desktop agent.");
    },
    connectionStatus: async () => {
      try {
        const state = await request({ method: "GET", path: "/api/desktop/state" });
        return {
          connected: true,
          backendHealthy: true,
          authenticated: true,
          serverUrl: location.origin,
          username: "Authenticated web administrator",
          checkedAt: new Date().toISOString(),
          state
        };
      } catch (error) {
        return {
          connected: false,
          backendHealthy: false,
          authenticated: false,
          serverUrl: location.origin,
          checkedAt: new Date().toISOString(),
          error: error.message
        };
      }
    },
    connectServer: async () => {
      const status = await api.connectionStatus();
      if (!status.connected) throw new Error(status.error || "SF2AiS backend is unavailable.");
      return {
        serverUrl: location.origin,
        username: status.username,
        state: status.state
      };
    },
    disconnectServer: async () => {
      throw new Error("The web session is authenticated by the server. Sign out through the browser to disconnect.");
    },
    desktopApi: request,
    downloadInstaller: async (platform, arch) => {
      if (!['windows', 'macos', 'linux'].includes(platform) || !['x64', 'arm64'].includes(arch)) throw new Error('Unsupported installer platform or architecture.');
      const release = await fetchVerifiedRelease(platform, arch);
      const response = await fetch('/probe/desktop-app/' + platform + '?arch=' + arch, { credentials: 'same-origin', cache: 'no-store' });
      if (!response.ok) { const raw = await response.text(); let detail = raw; try { detail = JSON.parse(raw).detail || raw; } catch {} throw new Error(detail || ('Installer request failed (HTTP ' + response.status + ').')); }
      if (new URL(response.url).origin !== location.origin) throw new Error('Installer download redirects are not permitted.');
      const disposition = response.headers.get('content-disposition') || '';
      const match = disposition.match(/filename="?([^";]+)"?/i);
      const filename = (match ? match[1] : 'SF2AiS-' + platform + '-' + arch + '-installer').split(/[\\/]/).pop();
      if (filename !== release.filename) throw new Error('Installer filename does not match the signed release manifest.');
      const artifactBytes = await response.arrayBuffer();
      if (artifactBytes.byteLength !== release.size) throw new Error('Installer size does not match the signed release manifest.');
      const digest = bytesToHex(await crypto.subtle.digest('SHA-256', artifactBytes));
      if (digest !== release.sha256) throw new Error('Installer SHA-256 does not match the signed release manifest.');
      const blob = new Blob([artifactBytes], { type: response.headers.get('content-type') || 'application/octet-stream' });
      const objectUrl = URL.createObjectURL(blob);
      const anchor = document.createElement('a'); anchor.href = objectUrl; anchor.download = filename; anchor.style.display = 'none'; document.body.appendChild(anchor); anchor.click(); anchor.remove();
      setTimeout(() => URL.revokeObjectURL(objectUrl), 60000);
      return { ok: true, filename, bytes: blob.size };
    },
    startProbe: async () => ({ skipped: true, error: "The local IP probe is desktop-only." }),
    stopProbe: async () => ({ skipped: true, error: "The local IP probe is desktop-only." }),
    checkNow: async () => ({ skipped: true, error: "Use the authenticated server network controls." }),
    openDashboard: (section) => {
      const target = section || "overview";
      const nav = document.querySelector('[data-page="' + target + '"]');
      if (nav) nav.click();
      else document.querySelector('[data-page="overview"]')?.click();
    },
    openLocalPermissions: () => document.querySelector('[data-page="permissions"]')?.click(),
    openIdeGuide: () => window.open("/workspace/ide-guide", "_blank", "noopener,noreferrer"),
    openExternal: (url) => {
      try {
        const parsed = new URL(url);
        if (parsed.protocol !== "https:" && parsed.protocol !== "http:") {
          throw new Error("Only HTTP and HTTPS links can be opened.");
        }
        window.open(parsed.href, "_blank", "noopener,noreferrer");
      } catch (error) {
        throw new Error(error.message || "Invalid external URL.");
      }
    },
    getLogs: async () => {
      const result = await request({ method: "GET", path: "/api/desktop/activity" });
      return (result?.events || []).map((event) => JSON.stringify(event)).join("\n");
    },
    clearLogs: async () => {
      throw new Error("Local probe logs can only be cleared in the desktop application.");
    },
    toggleStartup: async () => false,
    createScheduledTask: async () => ({
      ok: false,
      error: "Windows scheduled tasks are configured by the desktop application."
    }),
    minimizeWindow: () => {},
    toggleMaximizeWindow: () => {},
    closeWindow: () => {},
    exitApp: () => {},
    onStatus: (callback) => {
      if (typeof callback === "function") {
        api.connectionStatus().then(status => callback({
          running: false,
          backendHealthy: status.backendHealthy,
          authenticated: status.authenticated,
          gatewayUrl: location.origin,
          currentIp: null,
          lastCheckAt: status.checkedAt,
          lastReportOk: null,
          error: status.error || null
        }));
      }
    },
    offStatus: () => {}
  };

  Object.defineProperty(window, "api", {
    configurable: false,
    enumerable: false,
    writable: false,
    value: Object.freeze(api)
  });
  document.documentElement.dataset.runtime = "web";
})();
