import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash, X509Certificate } from 'node:crypto';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { createServer as createHttpsServer } from 'node:https';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

import { intOf, readXuiTlsConfig, requiredDatabaseId } from '../_shared/http.js';
import {
  _resetInsecureTlsWarningForTests,
  resolveTlsMode,
  XuiClient,
  XuiError,
} from '../_shared/xuiClient.js';

function generateSelfSignedCert() {
  const dir = mkdtempSync(join(tmpdir(), 'xui-tls-test-'));
  const keyPath = join(dir, 'key.pem');
  const certPath = join(dir, 'cert.pem');
  try {
    execFileSync(
      'openssl',
      [
        'req',
        '-x509',
        '-newkey',
        'ec',
        '-pkeyopt',
        'ec_paramgen_curve:prime256v1',
        '-keyout',
        keyPath,
        '-out',
        certPath,
        '-days',
        '1',
        '-nodes',
        '-subj',
        '/CN=127.0.0.1',
        '-addext',
        'subjectAltName=IP:127.0.0.1,DNS:localhost',
      ],
      { stdio: 'pipe' },
    );
    const key = readFileSync(keyPath, 'utf8');
    const cert = readFileSync(certPath, 'utf8');
    const x509 = new X509Certificate(cert);
    const sha256 = createHash('sha256').update(x509.raw).digest('hex');
    return { key, cert, sha256 };
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

test('resolveTlsMode defaults to strict and handles CA, pin, CA+pin, and insecure_skip', () => {
  assert.equal(resolveTlsMode({}), 'strict');
  assert.equal(resolveTlsMode({ panelCaCertPem: '-----BEGIN CERTIFICATE-----\n...' }), 'ca');
  assert.equal(resolveTlsMode({ panelCertSha256: 'a'.repeat(64) }), 'pin');
  assert.equal(
    resolveTlsMode({ panelCaCertPem: '-----BEGIN CERTIFICATE-----\n...', panelCertSha256: 'a'.repeat(64) }),
    'ca_and_pin',
  );
  assert.equal(resolveTlsMode({ insecureSkipTlsVerify: true }), 'insecure_skip');
});

test('XUI_INSECURE_SKIP_TLS_VERIFY logs warning exactly once', async () => {
  _resetInsecureTlsWarningForTests();
  const warnings = [];
  const c1 = new XuiClient(
    { panelUrl: 'https://panel.local', panelApiToken: 'tok', insecureSkipTlsVerify: true },
    { warn: (m) => warnings.push(m) },
  );
  const c2 = new XuiClient(
    { panelUrl: 'https://panel.local', panelApiToken: 'tok', insecureSkipTlsVerify: true },
    { warn: (m) => warnings.push(m) },
  );
  await c1.close();
  await c2.close();
  assert.equal(warnings.length, 1);
  assert.match(warnings[0], /XUI_INSECURE_SKIP_TLS_VERIFY/);
});

test('real HTTPS TLS pinning: CA cert and SHA-256 pin succeed; wrong pin aborts before sending token', async () => {
  const { key, cert, sha256 } = generateSelfSignedCert();
  let receivedAuthHeader = null;

  const server = createHttpsServer({ key, cert }, (req, res) => {
    receivedAuthHeader = req.headers.authorization ?? null;
    res.writeHead(200, { 'content-type': 'application/json' });
    res.end(JSON.stringify({ success: true, obj: [{ id: 1, enable: true }] }));
  });

  await new Promise((resolve) => server.listen(0, '127.0.0.1', resolve));
  const { port } = server.address();
  const panelUrl = `https://127.0.0.1:${port}`;

  try {
    // 1. Default strict mode rejects self-signed cert.
    const strictClient = new XuiClient({ panelUrl, panelApiToken: 'secret-token' });
    await assert.rejects(() => strictClient.listInbounds(), (err) => err instanceof XuiError && err.status === 0);
    await strictClient.close();
    assert.equal(receivedAuthHeader, null);

    // 2. Wrong SHA-256 pin rejects BEFORE transmitting Authorization header.
    const badPinClient = new XuiClient({
      panelUrl,
      panelApiToken: 'secret-token',
      panelCertSha256: '0'.repeat(64),
    });
    await assert.rejects(
      () => badPinClient.listInbounds(),
      (err) => err instanceof XuiError && /pin mismatch/i.test(err.message),
    );
    await badPinClient.close();
    assert.equal(receivedAuthHeader, null);

    // 3. Matching SHA-256 pin succeeds.
    const goodPinClient = new XuiClient({
      panelUrl,
      panelApiToken: 'secret-token',
      panelCertSha256: sha256.toUpperCase().match(/.{2}/g).join(':'),
    });
    const inboundsByPin = await goodPinClient.listInbounds();
    await goodPinClient.close();
    assert.equal(inboundsByPin.length, 1);
    assert.equal(receivedAuthHeader, 'Bearer secret-token');

    // 4. Matching CA PEM succeeds.
    const caClient = new XuiClient({
      panelUrl,
      panelApiToken: 'secret-token',
      panelCaCertPem: cert,
    });
    const inboundsByCa = await caClient.listInbounds();
    await caClient.close();
    assert.equal(inboundsByCa.length, 1);
  } finally {
    await new Promise((resolve) => server.close(resolve));
  }
});

test('aborts hung requests after timeoutMs with XuiError(504)', async () => {
  const client = new XuiClient(
    { panelUrl: 'https://panel.local', panelApiToken: 'tok', timeoutMs: 40 },
    {
      fetchImpl: (_url, init) =>
        new Promise((_resolve, reject) => {
          const keepAlive = setTimeout(() => {}, 5000);
          init.signal.addEventListener('abort', () => {
            clearTimeout(keepAlive);
            reject(init.signal.reason);
          });
        }),
    },
  );

  await assert.rejects(
    () => client.listInbounds(),
    (err) => err instanceof XuiError && err.status === 504 && /timed out/i.test(err.message),
  );
  await client.close();
});

test('XuiError.isNotFound classifies 404/not-found vs auth/5xx/network errors accurately', () => {
  assert.equal(XuiError.isNotFound(new XuiError(404, 'Not Found')), true);
  assert.equal(XuiError.isNotFound(new XuiError(200, 'client not found')), true);
  assert.equal(XuiError.isNotFound(new XuiError(400, 'client does not exist')), true);
  assert.equal(XuiError.isNotFound(new XuiError(401, 'not found unauthorized')), false);
  assert.equal(XuiError.isNotFound(new XuiError(403, 'forbidden')), false);
  assert.equal(XuiError.isNotFound(new XuiError(500, 'client not found db error')), false);
  assert.equal(XuiError.isNotFound(new XuiError(504, 'panel request timed out')), false);
  assert.equal(XuiError.isNotFound(new XuiError(0, 'ECONNREFUSED')), false);
});

test('updateClient sends full-replace JSON payload and bearer token', async () => {
  const sent = [];
  const client = new XuiClient(
    { panelUrl: 'https://panel.local/secret', panelApiToken: 'tok-xyz' },
    {
      fetchImpl: async (url, init) => {
        sent.push({ url, init });
        return new Response(JSON.stringify({ success: true, obj: {} }), { status: 200 });
      },
    },
  );

  const payload = {
    id: 'uuid-123',
    email: 'hash-abc',
    totalGB: 1048576000,
    expiryTime: 0,
    enable: true,
  };
  await client.updateClient('hash-abc', payload);
  await client.close();

  assert.equal(sent.length, 1);
  assert.equal(sent[0].url, 'https://panel.local/secret/panel/api/clients/update/hash-abc');
  assert.equal(sent[0].init.headers.Authorization, 'Bearer tok-xyz');
  assert.deepEqual(JSON.parse(sent[0].init.body), payload);
});

test('config helpers enforce positive integers and required database ID', () => {
  assert.equal(intOf({}, 'BASE_QUOTA_BYTES', 500), 500);
  assert.equal(intOf({ BASE_QUOTA_BYTES: '1024' }, 'BASE_QUOTA_BYTES', 500), 1024);
  for (const bad of ['0', '-10', 'NaN', 'abc', '1.5']) {
    assert.throws(() => intOf({ BASE_QUOTA_BYTES: bad }, 'BASE_QUOTA_BYTES', 500));
  }
  assert.throws(() => requiredDatabaseId({}));
  assert.equal(requiredDatabaseId({ CONFIGS_DATABASE_ID: 'db1' }), 'db1');
  assert.equal(requiredDatabaseId({ APPWRITE_DATABASE_ID: 'db2' }), 'db2');
  assert.throws(() =>
    readXuiTlsConfig({
      XUI_PANEL_URL: 'https://panel.local',
      XUI_API_TOKEN: 'tok',
      XUI_CERT_SHA256: 'not-hex',
    }),
  );
});
