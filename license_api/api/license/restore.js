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
    const hwid = normalizeHwid(body.hwid);
    if (!hwid) {
      return sendJson(res, 400, { isValid: false, message: 'Invalid device ID (HWID)' });
    }

    const sql = getSql(cfg.databaseUrl);
    await ensureTable(sql, cfg.table);

    const now = Math.floor(Date.now() / 1000);
    const rows = await sql.query(
      `SELECT key, dur_code, duration_seconds, activated_at, expires_at, is_revoked
       FROM ${cfg.table}
       WHERE bound_hwid = $1 AND COALESCE(is_revoked, FALSE) = FALSE
       ORDER BY activated_at DESC LIMIT 1`,
      [hwid],
    );

    if (rows.length === 0) {
      return sendJson(res, 404, { isValid: false, message: 'No active license found for this device' });
    }

    const r = rows[0];
    const keyStr = String(r.key || '').toUpperCase();
    const durCode = String(r.dur_code || '').toUpperCase();
    const sec = Number(r.duration_seconds || 0);
    const actAt = Number(r.activated_at || now);
    const expAt = Number(r.expires_at || 0);

    if (!keyStr.startsWith(`${cfg.prefix}-`)) {
      return sendJson(res, 404, { isValid: false, message: 'No phone license found for this device' });
    }
    if (durCode !== 'LIFE' && sec > 0 && expAt < now) {
      return sendJson(res, 403, { isValid: false, message: 'License expired' });
    }

    return sendJson(res, 200, {
      isValid: true,
      message: 'Restored license from device backup',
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
    console.error('[license/restore]', err);
    return sendJson(res, 500, { isValid: false, message: 'Server error' });
  }
}
