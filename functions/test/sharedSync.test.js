import assert from 'node:assert/strict';
import { existsSync } from 'node:fs';
import { join } from 'node:path';
import { test } from 'node:test';

import { checkSharedDrift, FUNCTIONS_ROOT, SHARED_SYNC_MAP } from '../sync-shared.mjs';

test('zero drift between functions/_shared and every function src/shared copy', async () => {
  const drifts = await checkSharedDrift();
  assert.deepEqual(drifts, [], `Expected zero shared drift, found:\n${drifts.join('\n')}`);
});

test('no stale top-level duplicated xuiClient.js or linkTemplate.js files exist', () => {
  for (const fnName of Object.keys(SHARED_SYNC_MAP)) {
    assert.equal(
      existsSync(join(FUNCTIONS_ROOT, fnName, 'src', 'xuiClient.js')),
      false,
      `${fnName}/src/xuiClient.js should not exist (use src/shared/xuiClient.js)`,
    );
    assert.equal(
      existsSync(join(FUNCTIONS_ROOT, fnName, 'src', 'linkTemplate.js')),
      false,
      `${fnName}/src/linkTemplate.js should not exist (use src/shared/linkTemplate.js)`,
    );
  }
});

test('retired functions/quota directory has been decommissioned', () => {
  assert.equal(existsSync(join(FUNCTIONS_ROOT, 'quota')), false);
});
