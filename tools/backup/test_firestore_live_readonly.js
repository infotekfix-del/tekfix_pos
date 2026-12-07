/**
 * Live Firestore export: covers business + recharge collections and is
 * strictly read-only. Uses an in-memory fake Firestore that throws on any
 * write call, so no real project is touched.
 *   node tools/backup/test_firestore_live_readonly.js
 */
const assert = require('assert');
const {
  FirestoreBackupRunner,
  TARGET_COLLECTIONS,
  BUSINESS_COLLECTIONS,
} = require('./firestore_backup_runner');

const writes = [];
function fakeCol(path) {
  const deny = (op) => () => { writes.push(`${op} ${path}`); throw new Error('write attempted'); };
  return {
    async get() {
      const name = path.split('/').pop();
      const docs = name === 'sales'
        ? [1, 2].map((i) => ({ id: `S${i}`, data: () => ({ total: i * 100 }), ref: fakeDoc(`${path}/S${i}`) }))
        : name === 'recharge_daily_reconciliation'
          ? [{ id: 'D1', data: () => ({ status: 'BALANCED' }), ref: fakeDoc(`${path}/D1`) }]
          : name === 'corrections'
            ? [{ id: 'C1', data: () => ({ amountPaise: 500 }), ref: fakeDoc(`${path}/C1`) }]
            : [];
      return { docs };
    },
    doc: (id) => fakeDoc(`${path}/${id}`),
    add: deny('add'),
  };
}
function fakeDoc(path) {
  const deny = (op) => () => { writes.push(`${op} ${path}`); throw new Error('write attempted'); };
  return {
    collection: (n) => fakeCol(`${path}/${n}`),
    set: deny('set'), update: deny('update'), delete: deny('delete'),
  };
}

(async () => {
  const runner = new FirestoreBackupRunner({
    testMode: false,
    shopId: 'shop_x',
    encryptionKey: 'a'.repeat(64),
    firestore: { collection: (n) => fakeCol(n) },
    backupDir: require('os').tmpdir(),
  });
  const payload = await runner.exportFirestoreCollections();
  for (const c of [...TARGET_COLLECTIONS, ...BUSINESS_COLLECTIONS]) {
    assert.ok(Array.isArray(payload.collections[c]), `missing ${c}`);
  }
  for (const c of ['sales', 'items', 'purchase_bills', 'parties', 'expenses', 'daily_registers']) {
    assert.ok(BUSINESS_COLLECTIONS.includes(c), `${c} not exported`);
  }
  assert.strictEqual(payload.collections.sales.length, 2);
  assert.strictEqual(payload.collections.recharge_daily_reconciliation[0].subcollections.corrections.length, 1);
  assert.strictEqual(payload.financialIntegrity.totalReconciliationCorrectionsPaise, 500);
  assert.deepStrictEqual(writes, [], 'export must never write');
  console.log('Firestore live read-only export: PASS');
})().catch((e) => { console.error(e); process.exit(1); });
