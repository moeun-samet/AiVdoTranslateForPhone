import {
  ensureTable,
  getConfig,
  getSql,
  normalizeHwid,
  readJsonBody,
  sendJson,
} from '../_lib/license.js';

export default async function handler(req, res) {
  if (req.method !== 'POST') {
    return sendJson(res, 405, { isValid: false, message: 'Method not allowed' });
  }

  try {
    const cfg = getConfig();
    const body = await readJsonBody(req);
    const keyStr = String(body.key || '').trim().toUpperCase();
    const hwid = normalizeHwid(body.hwid);

    if (!keyStr.startsWith(`${cfg.prefix}-`) || !hwid) {
      return sendJson(res, 400, { isValid: false, message: 'Invalid key or device ID' });
    }

    const sql = getSql(cfg.databaseUrl);
    await ensureTable(sql, cfg.table);

    const now = Math.floor(Date.now() / 1000);
    const rows = await sql.query(
      `SELECT key, dur_code, duration_seconds, bound_hwid, activated_at, expires_at, is_revoked
       FROM ${cfg.table} WHERE key = $1`,
      [keyStr],
    );

    if (rows.length === 0) {
      return sendJson(res, 404, { isValid: false, message: 'License not found' });
    }

    const r = rows[0];
    if (Boolean(r.is_revoked)) {
      return sendJson(res, 403, {
        isValid: false,
        message: 'Key នេះត្រូវបាន Admin ផ្អាកដំណើរការ (Revoked)!',
        serverNow: now,
      });
    }

    const boundHwid = r.bound_hwid ? String(r.bound_hwid).toUpperCase() : '';
    if (boundHwid !== hwid) {
      return sendJson(res, 409, {
        isValid: false,
        message: 'Device ID mismatch',
        serverNow: now,
      });
    }

    const durCode = String(r.dur_code || '').toUpperCase();
    const sec = Number(r.duration_seconds || 0);
    const actAt = Number(r.activated_at || now);
    const expAt = Number(r.expires_at || 0);

    if (durCode !== 'LIFE' && sec > 0 && expAt < now) {
      return sendJson(res, 403, {
        isValid: false,
        message: 'License expired',
        serverNow: now,
      });
    }

    return sendJson(res, 200, {
      isValid: true,
      message: 'Active',
      key: keyStr,
      durCode,
      durationSeconds: sec,
      activatedAt: actAt,
      expiresAt: expAt,
      boundHwid: hwid,
      serverNow: now,
      remainingSeconds: Math.max(0, expAt - now),
    });
  } catch (err) {
    console.error('[license/verify]', err);
    return sendJson(res, 500, { isValid: false, message: 'Server error' });
  }
}
