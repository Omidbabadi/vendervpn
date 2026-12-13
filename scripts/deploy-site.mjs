#!/usr/bin/env node
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';

const SITE_DIR = path.resolve(process.cwd(), 'site');
const ARCHIVE_PATH = '/tmp/vendervpn-site.tar.gz';

const ENDPOINT = process.env.APPWRITE_ENDPOINT || 'https://vender.flutterdevs.top/v1';
const PROJECT_ID = process.env.APPWRITE_PROJECT_ID || '6b07171100033f5027f4';
const SITE_ID = process.env.APPWRITE_SITE_ID || '6b09d7cd0007176c54c2';
const LIVE_URL = (process.env.SITE_LIVE_URL || 'https://site.sites-vender.flutterdevs.top').replace(/\/$/, '');

const VERIFY_ROUTES = [
  '/',
  '/fa/',
  '/features/',
  '/fa/features/',
  '/download/',
  '/fa/download/',
  '/privacy/',
  '/fa/privacy/',
  '/terms/',
  '/fa/terms/',
  '/faq/',
  '/fa/faq/',
  '/support/',
  '/fa/support/',
  '/404.html',
  '/assets/styles.css',
  '/assets/site.js',
  '/assets/favicon.svg',
  '/robots.txt',
  '/sitemap.xml',
];

function walkFiles(dir) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...walkFiles(full));
    else if (entry.isFile()) out.push(full);
  }
  return out;
}

function validateSite() {
  if (!fs.existsSync(SITE_DIR)) {
    throw new Error(`Site directory not found: ${SITE_DIR}`);
  }

  const jsPath = path.join(SITE_DIR, 'assets', 'site.js');
  execFileSync(process.execPath, ['--check', jsPath], { stdio: 'inherit' });

  const files = walkFiles(SITE_DIR);
  const htmlFiles = files.filter((f) => f.endsWith('.html'));
  const broken = [];
  const rtlErrors = [];

  for (const file of htmlFiles) {
    const rel = path.relative(SITE_DIR, file);
    const text = fs.readFileSync(file, 'utf8');

    if (rel.startsWith('fa' + path.sep) && !text.includes('<html lang="fa" dir="rtl">')) {
      rtlErrors.push(`${rel}: missing <html lang="fa" dir="rtl">`);
    }

    const linkRe = /(?:href|src)="(\/[^"]*)"/g;
    let match;
    while ((match = linkRe.exec(text)) !== null) {
      const raw = match[1];
      const clean = raw.split('#')[0].split('?')[0];
      let target;
      if (clean === '/') target = path.join(SITE_DIR, 'index.html');
      else if (clean.endsWith('/')) target = path.join(SITE_DIR, clean.slice(1), 'index.html');
      else target = path.join(SITE_DIR, clean.slice(1));

      if (!fs.existsSync(target)) {
        broken.push(`${rel} -> ${raw}`);
      }
    }
  }

  if (broken.length || rtlErrors.length) {
    if (broken.length) console.error('Broken internal links:\n  ' + broken.join('\n  '));
    if (rtlErrors.length) console.error('RTL markup errors:\n  ' + rtlErrors.join('\n  '));
    process.exit(1);
  }

  console.log(`Validated ${files.length} site files (${htmlFiles.length} HTML pages): 0 broken links, 0 RTL errors.`);
}

async function deploySite() {
  const apiKey = (process.env.APPWRITE_API_KEY || '').trim();
  if (!apiKey) {
    console.error('ERROR: APPWRITE_API_KEY secret is not set.');
    console.error('Add it in GitHub Repo Settings -> Secrets and variables -> Actions -> New repository secret (name: APPWRITE_API_KEY, scopes: sites.read, sites.write).');
    process.exit(1);
  }

  execFileSync('tar', ['-czf', ARCHIVE_PATH, '-C', SITE_DIR, '.'], { stdio: 'inherit' });

  const sdkPkg = process.env.APPWRITE_SDK_PKG || '/tmp/aw-deploy/package.json';
  const require = createRequire(sdkPkg);
  const { Client, Sites } = require('node-appwrite');
  const { InputFile } = require('node-appwrite/file');

  const client = new Client()
    .setEndpoint(ENDPOINT)
    .setProject(PROJECT_ID)
    .setKey(apiKey);
  const sites = new Sites(client);

  const dep = await sites.createDeployment({
    siteId: SITE_ID,
    code: InputFile.fromPath(ARCHIVE_PATH, 'code.tar.gz'),
    activate: true,
  });
  console.log(`Created Appwrite deployment: ${dep.$id} (initial status: ${dep.status})`);

  let status = dep.status;
  for (let i = 0; i < 45; i++) {
    if (status === 'ready' || status === 'failed') break;
    await new Promise((r) => setTimeout(r, 2000));
    const cur = await sites.getDeployment({ siteId: SITE_ID, deploymentId: dep.$id });
    status = cur.status;
    console.log(`Poll ${i + 1}: ${status}`);
    if (status === 'failed') {
      console.error('Appwrite buildLogs:', cur.buildLogs || '(none)');
      process.exit(1);
    }
  }

  if (status !== 'ready') {
    console.error(`Deployment ${dep.$id} did not reach ready (last status: ${status})`);
    process.exit(1);
  }

  fs.rmSync(ARCHIVE_PATH, { force: true });
  console.log(`Deployment ${dep.$id} is READY.`);

  let failures = 0;
  for (const route of VERIFY_ROUTES) {
    const url = LIVE_URL + route;
    const res = await fetch(url, { headers: { 'User-Agent': 'VenderVPN-Site-CI/1.0' } });
    const body = await res.text();
    const ok = res.status === 200 && body.length > 50;
    console.log(`[${ok ? 'PASS' : 'FAIL'}] ${res.status} ${route} (${body.length}B)`);
    if (!ok) failures++;
  }

  if (failures > 0) {
    console.error(`${failures} live route check(s) failed.`);
    process.exit(1);
  }

  if (process.env.GITHUB_STEP_SUMMARY) {
    const summary = [
      '### VenderVPN Website Deployed',
      `- **Appwrite Deployment ID:** \`${dep.$id}\``,
      `- **Live URL (EN):** ${LIVE_URL}/`,
      `- **Live URL (FA):** ${LIVE_URL}/fa/`,
      `- **Verified Routes:** ${VERIFY_ROUTES.length}/${VERIFY_ROUTES.length} returned HTTP 200`,
      '',
    ].join('\n');
    fs.appendFileSync(process.env.GITHUB_STEP_SUMMARY, summary);
  }
}

const validateOnly = process.argv.includes('--validate-only');
validateSite();
if (!validateOnly) {
  await deploySite();
}
