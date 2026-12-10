import assert from 'node:assert/strict';
import { generateKeyPairSync, sign as cryptoSign } from 'node:crypto';
import { test } from 'node:test';

import { AdMobSsvVerifier, SsvVerificationError } from '../_shared/admobSsv.js';

function makeKeyPair() {
  const { publicKey, privateKey } = generateKeyPairSync('ec', {
    namedCurve: 'prime256v1',
  });
  return {
    publicPem: publicKey.export({ type: 'spki', format: 'pem' }),
    privateKey,
  };
}

function signSsvQuery(baseParamsQuery, privateKey, keyId, { pad = false } = {}) {
  const sigDer = cryptoSign('sha256', Buffer.from(baseParamsQuery, 'utf8'), privateKey);
  let sigB64Url = sigDer
    .toString('base64')
    .replace(/\+/g, '-')
    .replace(/\//g, '_');
  if (!pad) {
    sigB64Url = sigB64Url.replace(/=+$/g, '');
  }
  return `${baseParamsQuery}&signature=${sigB64Url}&key_id=${keyId}`;
}

test('verifies a valid Google AdMob ECDSA SSV query string (unpadded base64url)', async () => {
  const { publicPem, privateKey } = makeKeyPair();
  const keyId = '3335741209';
  const baseQuery =
    'ad_network=5450213213286189855&ad_unit=1234567890&reward_amount=1&reward_item=quota&timestamp=1730000000000&transaction_id=tx_admob_001&user_id=user_12345';
  const signedQuery = signSsvQuery(baseQuery, privateKey, keyId, { pad: false });

  let fetches = 0;
  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => {
      fetches += 1;
      return { keys: [{ keyId: Number(keyId), pem: publicPem }] };
    },
  });

  const result = await verifier.verify({ queryString: signedQuery });
  assert.equal(result.verified, true);
  assert.equal(result.userId, 'user_12345');
  assert.equal(result.transactionId, 'tx_admob_001');
  assert.equal(result.rewardAmount, 1);
  assert.equal(result.keyId, keyId);
  assert.equal(fetches, 1);

  // Second verification reuses cached keys within TTL.
  const second = await verifier.verify({ url: `https://fn.example/ssv-webhook?${signedQuery}` });
  assert.equal(second.verified, true);
  assert.equal(fetches, 1);
});

test('verifies signature with standard base64url padding', async () => {
  const { publicPem, privateKey } = makeKeyPair();
  const keyId = '999888777';
  const baseQuery = 'reward_amount=5&transaction_id=tx_pad_01&user_id=user_pad';
  const signedQuery = signSsvQuery(baseQuery, privateKey, keyId, { pad: true });

  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => ({ keys: [{ key_id: keyId, pem: publicPem }] }),
  });

  const result = await verifier.verify(signedQuery);
  assert.equal(result.verified, true);
  assert.equal(result.rewardAmount, 5);
});

test('rejects tampered reward_amount or user_id', async () => {
  const { publicPem, privateKey } = makeKeyPair();
  const keyId = '3335741209';
  const baseQuery = 'reward_amount=1&transaction_id=tx_002&user_id=user_abc';
  const signedQuery = signSsvQuery(baseQuery, privateKey, keyId);
  const tampered = signedQuery.replace('reward_amount=1', 'reward_amount=999');

  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => ({ keys: [{ keyId: Number(keyId), pem: publicPem }] }),
  });

  await assert.rejects(
    () => verifier.verify({ queryString: tampered }),
    (err) => err instanceof SsvVerificationError && err.status === 401 && err.code === 'invalid_ssv_signature',
  );
});

test('rejects unknown key_id and supports key rotation refresh once', async () => {
  const oldKp = makeKeyPair();
  const newKp = makeKeyPair();
  let version = 1;
  let fetchCount = 0;

  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => {
      fetchCount += 1;
      if (version === 1) {
        return { keys: [{ keyId: 111, pem: oldKp.publicPem }] };
      }
      return {
        keys: [
          { keyId: 111, pem: oldKp.publicPem },
          { keyId: 222, pem: newKp.publicPem },
        ],
      };
    },
  });

  // Prime cache with key 111.
  const q1 = signSsvQuery('transaction_id=tx_1&user_id=u1', oldKp.privateKey, '111');
  await verifier.verify(q1);
  assert.equal(fetchCount, 1);

  // Unknown key 999 triggers refresh once, then rejects.
  const qUnknown = signSsvQuery('transaction_id=tx_2&user_id=u1', newKp.privateKey, '999');
  await assert.rejects(
    () => verifier.verify(qUnknown),
    (err) => err instanceof SsvVerificationError && err.status === 401 && err.code === 'unknown_ssv_key_id',
  );
  assert.equal(fetchCount, 2);

  // Simulate Google rotating in key 222.
  version = 2;
  const qNew = signSsvQuery('transaction_id=tx_3&user_id=u1', newKp.privateKey, '222');
  const verified = await verifier.verify(qNew);
  assert.equal(verified.verified, true);
  assert.equal(fetchCount, 3);
});

test('rejects missing signature and missing key_id', async () => {
  const verifier = new AdMobSsvVerifier({
    fetchKeys: async () => ({ keys: [] }),
  });

  await assert.rejects(
    () => verifier.verify('user_id=u1&transaction_id=tx1&key_id=123'),
    (err) => err instanceof SsvVerificationError && err.code === 'missing_ssv_signature',
  );

  await assert.rejects(
    () => verifier.verify('user_id=u1&transaction_id=tx1&signature=AAAA'),
    (err) => err instanceof SsvVerificationError && err.code === 'invalid_ssv_key_id',
  );
});
