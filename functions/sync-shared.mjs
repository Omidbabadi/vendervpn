#!/usr/bin/env node
/**
 * Copies canonical shared modules from `functions/_shared/` into each
 * Appwrite function's `src/shared/` directory so every function deploys
 * standalone with zero code drift.
 *
 * Usage:
 *   node functions/sync-shared.mjs          # sync files
 *   node functions/sync-shared.mjs --check  # exit 1 if any copy drifted
 */
import { mkdir, readFile, readdir, unlink, writeFile } from 'node:fs/promises';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const __dirname = dirname(fileURLToPath(import.meta.url));
export const FUNCTIONS_ROOT = __dirname;
export const SHARED_DIR = join(FUNCTIONS_ROOT, '_shared');

export const SHARED_SYNC_MAP = Object.freeze({
  'provision-or-fetch-node': ['http.js', 'linkTemplate.js', 'xuiClient.js'],
  'quota-manager': ['admobSsv.js', 'http.js', 'linkTemplate.js', 'quotaDay.js', 'xuiClient.js'],
  'sync-traffic-cron': ['http.js', 'linkTemplate.js', 'xuiClient.js'],
});

export async function checkSharedDrift() {
  const drifts = [];
  for (const [fnName, files] of Object.entries(SHARED_SYNC_MAP)) {
    const destDir = join(FUNCTIONS_ROOT, fnName, 'src', 'shared');
    const expectedSet = new Set(files);

    let existingFiles = [];
    try {
      existingFiles = await readdir(destDir);
    } catch {
      drifts.push(`${fnName}/src/shared directory is missing`);
      continue;
    }

    for (const extra of existingFiles) {
      if (!expectedSet.has(extra)) {
        drifts.push(`unexpected extra file ${fnName}/src/shared/${extra}`);
      }
    }

    for (const file of files) {
      const srcPath = join(SHARED_DIR, file);
      const dstPath = join(destDir, file);
      const srcBuf = await readFile(srcPath);
      let dstBuf;
      try {
        dstBuf = await readFile(dstPath);
      } catch {
        drifts.push(`missing ${fnName}/src/shared/${file}`);
        continue;
      }
      if (!srcBuf.equals(dstBuf)) {
        drifts.push(`content drift in ${fnName}/src/shared/${file}`);
      }
    }
  }
  return drifts;
}

export async function syncShared() {
  let copied = 0;
  for (const [fnName, files] of Object.entries(SHARED_SYNC_MAP)) {
    const destDir = join(FUNCTIONS_ROOT, fnName, 'src', 'shared');
    await mkdir(destDir, { recursive: true });
    const expectedSet = new Set(files);

    const existing = await readdir(destDir);
    for (const extra of existing) {
      if (!expectedSet.has(extra)) {
        await unlink(join(destDir, extra));
      }
    }

    for (const file of files) {
      const srcBuf = await readFile(join(SHARED_DIR, file));
      await writeFile(join(destDir, file), srcBuf);
      copied += 1;
    }
  }
  return copied;
}

const isMain = resolve(process.argv[1] ?? '') === fileURLToPath(import.meta.url);
if (isMain) {
  const checkOnly = process.argv.includes('--check');
  if (checkOnly) {
    const drifts = await checkSharedDrift();
    if (drifts.length > 0) {
      console.error('Shared module drift detected:\n- ' + drifts.join('\n- '));
      process.exit(1);
    }
    console.log('All shared modules are in sync.');
  } else {
    const copied = await syncShared();
    console.log(`Synced ${copied} shared module copies.`);
  }
}
