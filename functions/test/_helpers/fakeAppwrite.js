import { AppwriteException } from 'node-appwrite';

/**
 * Minimal in-memory TablesDB + Messaging + res/req test double that supports
 * Appwrite Query JSON strings (`equal`, `greaterThanEqual`, `orderAsc`,
 * `limit`, `cursorAfter`), unique index enforcement, and optional hooks for
 * fault injection & concurrency testing.
 */
export class FakeTablesDB {
  constructor({ uniqueIndexes = {}, hooks = {} } = {}) {
    this.tables = new Map();
    this.uniqueIndexes = uniqueIndexes; // { tableId: ['userId', 'deviceHash'] }
    this.hooks = hooks;
    this.calls = [];
  }

  seed(tableId, row) {
    const map = this.#table(tableId);
    map.set(row.$id, structuredClone(row));
  }

  getAll(tableId) {
    return Array.from(this.#table(tableId).values()).map((r) => structuredClone(r));
  }

  #table(tableId) {
    let map = this.tables.get(tableId);
    if (!map) {
      map = new Map();
      this.tables.set(tableId, map);
    }
    return map;
  }

  async getRow({ databaseId, tableId, rowId }) {
    this.calls.push({ op: 'getRow', databaseId, tableId, rowId });
    if (this.hooks.getRow) await this.hooks.getRow({ databaseId, tableId, rowId });
    const row = this.#table(tableId).get(rowId);
    if (!row) {
      throw new AppwriteException('Row not found', 404, 'row_not_found');
    }
    return structuredClone(row);
  }

  async createRow({ databaseId, tableId, rowId, data, permissions }) {
    this.calls.push({ op: 'createRow', databaseId, tableId, rowId, data, permissions });
    if (this.hooks.createRow) await this.hooks.createRow({ databaseId, tableId, rowId, data, permissions });

    const table = this.#table(tableId);
    if (table.has(rowId)) {
      throw new AppwriteException('Document with the requested ID already exists', 409, 'document_already_exists');
    }
    const uniques = this.uniqueIndexes[tableId] ?? [];
    for (const field of uniques) {
      if (data[field] === undefined) continue;
      for (const existing of table.values()) {
        if (existing[field] === data[field]) {
          throw new AppwriteException(`Duplicate unique field ${field}`, 409, 'document_already_exists');
        }
      }
    }

    const row = {
      $id: rowId,
      $permissions: permissions ?? [],
      ...structuredClone(data),
    };
    table.set(rowId, row);
    return structuredClone(row);
  }

  async updateRow({ databaseId, tableId, rowId, data, permissions }) {
    this.calls.push({ op: 'updateRow', databaseId, tableId, rowId, data, permissions });
    if (this.hooks.updateRow) await this.hooks.updateRow({ databaseId, tableId, rowId, data, permissions });

    const table = this.#table(tableId);
    const existing = table.get(rowId);
    if (!existing) {
      throw new AppwriteException('Row not found', 404, 'row_not_found');
    }
    const updated = {
      ...existing,
      ...structuredClone(data),
      ...(permissions !== undefined ? { $permissions: permissions } : {}),
    };
    table.set(rowId, updated);
    return structuredClone(updated);
  }

  async deleteRow({ databaseId, tableId, rowId }) {
    this.calls.push({ op: 'deleteRow', databaseId, tableId, rowId });
    if (this.hooks.deleteRow) await this.hooks.deleteRow({ databaseId, tableId, rowId });

    const table = this.#table(tableId);
    if (!table.has(rowId)) {
      throw new AppwriteException('Row not found', 404, 'row_not_found');
    }
    table.delete(rowId);
    return { ok: true };
  }

  async listRows({ databaseId, tableId, queries = [] }) {
    this.calls.push({ op: 'listRows', databaseId, tableId, queries });
    if (this.hooks.listRows) await this.hooks.listRows({ databaseId, tableId, queries });

    let rows = Array.from(this.#table(tableId).values());
    const parsed = queries.map((q) => (typeof q === 'string' ? JSON.parse(q) : q));

    // Apply filters first so `total` matches Appwrite's filtered total count.
    for (const q of parsed) {
      if (q.method === 'equal') {
        const vals = q.values ?? [];
        rows = rows.filter((r) => vals.includes(r[q.attribute]));
      } else if (q.method === 'greaterThanEqual') {
        const val = q.values?.[0];
        rows = rows.filter((r) => r[q.attribute] >= val);
      } else if (q.method === 'lessThan') {
        const val = q.values?.[0];
        rows = rows.filter((r) => r[q.attribute] < val);
      }
    }

    // Apply multi-key ordering cleanly.
    const orderSpecs = parsed.filter((q) => q.method === 'orderAsc' || q.method === 'orderDesc');
    if (orderSpecs.length > 0) {
      rows.sort((a, b) => {
        for (const spec of orderSpecs) {
          const av = a[spec.attribute];
          const bv = b[spec.attribute];
          if (av === bv) continue;
          const cmp = av < bv ? -1 : 1;
          return spec.method === 'orderDesc' ? -cmp : cmp;
        }
        return 0;
      });
    }

    const total = rows.length;

    const cursorAfter = parsed.find((q) => q.method === 'cursorAfter');
    if (cursorAfter) {
      const targetId = cursorAfter.values?.[0];
      const idx = rows.findIndex((r) => r.$id === targetId);
      rows = idx >= 0 ? rows.slice(idx + 1) : [];
    }

    const limitSpec = parsed.find((q) => q.method === 'limit');
    if (limitSpec) {
      rows = rows.slice(0, Number(limitSpec.values?.[0] ?? rows.length));
    }

    return {
      total,
      rows: rows.map((r) => structuredClone(r)),
    };
  }
}

export function createMockRes() {
  return {
    statusCode: null,
    body: null,
    json(body, status = 200) {
      this.statusCode = status;
      this.body = body;
      return { status, body };
    },
  };
}
