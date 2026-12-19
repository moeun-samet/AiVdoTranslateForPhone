import {
  ensureTable,
  getConfig,
  getSql,
  normalizeHwid,
  parseAndVerifyKey,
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
    const parsed = parseAndVerifyKey(body.key, cfg);
    if (!parsed.valid) {
      return sendJson(res, 400, { isValid: false, message: parsed.error });
    }

    const hwid = normalizeHwid(body.hwid);
    if (!hwid) {
      return sendJson(res, 400, { isValid: false, message: 'Invalid device ID (HWID)' });
    }

    const sql = getSql(cfg.databaseUrl);
    await ensureTable(sql, cfg.table);

    const now = Math.floor(Date.now() / 1000);
    const rows = await sql.query(
      `SELECT bound_hwid, activated_at, expires_at, is_revoked, dur_code, duration_seconds
       FROM ${cfg.table} WHERE key = $1`,
      [parsed.key],
    );

    let activatedAt = now;
    let expiresAt;
    let effectiveDurCode = parsed.durCode;
    let effectiveSec = parsed.sec;

    if (rows.length > 0) {
      const r = rows[0];
      const boundHwid = r.bound_hwid ? String(r.bound_hwid).toUpperCase() : null;
      const isRevoked = Boolean(r.is_revoked);
      const actAt = r.activated_at != null ? Number(r.activated_at) : null;
      const expAt = r.expires_at != null ? Number(r.expires_at) : null;
      if (r.dur_code) effectiveDurCode = String(r.dur_code).trim().toUpperCase();
      if (r.duration_seconds != null && Number(r.duration_seconds) >= 0) {
        effectiveSec = Number(r.duration_seconds);
      }

      if (isRevoked) {
        return sendJson(res, 403, {
          isValid: false,
          message: 'Key នេះត្រូវបាន Admin ផ្អាកដំណើរការ (Revoked)!',
        });
      }

      if (boundHwid && boundHwid !== hwid) {
        return sendJson(res, 409, {
          isValid: false,
          message:
            'Key នេះមានអ្នកប្រើប្រាស់រួចហើយ! Key មួយអាចប្រើបានតែលើទូរស័ព្ទមួយគ្រឿងប៉ុណ្ណោះ។',
        });
      }

      if (boundHwid === hwid) {
        if (effectiveDurCode !== 'LIFE' && effectiveSec > 0 && expAt != null && expAt < now) {
          return sendJson(res, 403, {
            isValid: false,
            message: 'Key នេះបានផុតកំណត់ប្រើប្រាស់ហើយ!',
          });
        }
        activatedAt = actAt ?? now;
        expiresAt = expAt ?? now + effectiveSec;
      } else {
        expiresAt =
          effectiveDurCode === 'LIFE' || effectiveSec === 0
            ? now + 100 * 365 * 86400
            : now + effectiveSec;
        const updated = await sql.query(
          `UPDATE ${cfg.table}
           SET bound_hwid = $1, activated_at = $2, expires_at = $3
           WHERE key = $4
             AND COALESCE(is_revoked, FALSE) = FALSE
             AND (bound_hwid IS NULL OR bound_hwid = $1)
           RETURNING bound_hwid, activated_at, expires_at`,
          [hwid, now, expiresAt, parsed.key],
        );
        if (updated.length === 0) {
          return sendJson(res, 409, {
            isValid: false,
            message: 'Key នេះត្រូវបានប្រើប្រាស់លើទូរស័ព្ទផ្សេងរួចហើយ ឬត្រូវបានផ្អាក!',
          });
        }
        activatedAt = Number(updated[0].activated_at ?? now);
        expiresAt = Number(updated[0].expires_at ?? expiresAt);
      }
    } else {
      if (!cfg.allowClientRegistration) {
        return sendJson(res, 404, {
          isValid: false,
          message: 'Key នេះមិនមានក្នុងប្រព័ន្ធទេ! សូមទិញ Key ផ្លូវការពី Admin (@sametmoeun)។',
        });
      }
      expiresAt =
        effectiveDurCode === 'LIFE' || effectiveSec === 0
          ? now + 100 * 365 * 86400
          : now + effectiveSec;
      await sql.query(
        `INSERT INTO ${cfg.table} (key, dur_code, duration_seconds, bound_hwid, activated_at, expires_at)
         VALUES ($1, $2, $3, $4, $5, $6)`,
        [parsed.key, effectiveDurCode, effectiveSec, hwid, now, expiresAt],
      );
    }

    return sendJson(res, 200, {
      isValid: true,
      message: 'សកម្មភាព Activate ជោគជ័យ! ចងភ្ជាប់ទូរស័ព្ទនេះរួចរាល់។',
      key: parsed.key,
      durCode: effectiveDurCode,
      durationSeconds: effectiveSec,
      activatedAt,
      expiresAt,
      boundHwid: hwid,
      serverNow: now,
      remainingSeconds: Math.max(0, expiresAt - now),
    });
  } catch (err) {
    console.error('[license/activate]', err);
    return sendJson(res, 500, {
      isValid: false,
      message: 'Server error while verifying license. Please try again.',
    });
  }
}
