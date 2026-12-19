import crypto from 'node:crypto';
import { neon } from '@neondatabase/serverless';

export function getConfig() {
  const databaseUrl = process.env.NEON_DATABASE_URL;
  const masterKey = process.env.PHONE_LICENSE_MASTER_KEY;
  const saltPrefix = process.env.PHONE_LICENSE_SALT_PREFIX || 'SECURE_PHONE_HMAC_SALT_2026_v1_';
  const prefix = (process.env.PHONE_LICENSE_PREFIX || 'PHN').toUpperCase();
  const table = process.env.PHONE_NEON_LICENSE_TABLE || 'phone_licenses';
  const allowClientRegistration =
    String(process.env.ALLOW_CLIENT_REGISTRATION || 'false').toLowerCase() === 'true';

  if (!databaseUrl) {
    throw new Error('Missing NEON_DATABASE_URL environment variable');
  }
  if (!masterKey) {
    throw new Error('Missing PHONE_LICENSE_MASTER_KEY environment variable');
  }
  if (!/^[a-zA-Z_][a-zA-Z0-9_]*$/.test(table)) {
    throw new Error('Invalid PHONE_NEON_LICENSE_TABLE name');
  }

  return { databaseUrl, masterKey, saltPrefix, prefix, table, allowClientRegistration };
}

export function getSql(databaseUrl) {
  return neon(databaseUrl);
}

export function constantTimeEquals(a, b) {
  const ba = Buffer.from(String(a), 'utf8');
  const bb = Buffer.from(String(b), 'utf8');
  if (ba.length !== bb.length) return false;
  return crypto.timingSafeEqual(ba, bb);
}

export function computeKeySignature(durCode, sec, nonce, masterKey, saltPrefix) {
  const payload = `${saltPrefix}:PHONE:${durCode}:${sec}:${nonce}:${masterKey}`;
  return crypto
    .createHmac('sha256', masterKey)
    .update(payload, 'utf8')
    .digest('hex')
    .slice(0, 12)
    .toUpperCase();
}

export function parseAndVerifyKey(rawKey, cfg) {
  const keyStr = String(rawKey || '').trim().toUpperCase();
  const parts = keyStr.split('-');

  if (parts[0] === 'ACT') {
    return {
      valid: false,
      key: keyStr,
      error: 'Key នេះសម្រាប់តែកម្មវិធីកុំព្យូទ័រ (PC) ប៉ុណ្ណោះ! សូមប្រើ Key ទូរស័ព្ទ (PHN-...)។',
    };
  }

  if (parts.length !== 5 || parts[0] !== cfg.prefix) {
    return {
      valid: false,
      key: keyStr,
      error: 'ទម្រង់ Phone Key មិនត្រឹមត្រូវ! (Invalid PHN Format)',
    };
  }

  const [, durCode, nonce, secHex, sig] = parts;
  if (
    !/^[A-Z0-9]{2,8}$/.test(durCode) ||
    !nonce ||
    nonce.length > 16 ||
    !/^[A-F0-9]+$/.test(secHex) ||
    !/^[A-F0-9]{12}$/.test(sig)
  ) {
    return {
      valid: false,
      key: keyStr,
      error: 'ទម្រង់ Phone Key មិនត្រឹមត្រូវ! (Invalid PHN Format)',
    };
  }

  const sec = Number.parseInt(secHex, 16);
  if (!Number.isFinite(sec) || sec < 0) {
    return {
      valid: false,
      key: keyStr,
      error: 'ទម្រង់កូដរយៈពេលមិនត្រឹមត្រូវ! (Invalid Duration Format)',
    };
  }

  const expected = computeKeySignature(durCode, sec, nonce, cfg.masterKey, cfg.saltPrefix);
  if (!constantTimeEquals(sig, expected)) {
    return {
      valid: false,
      key: keyStr,
      error: 'កូដ Phone Key មិនត្រឹមត្រូវ ឬត្រូវគេកែបន្លំ! (Invalid PHN Key)',
    };
  }

  return { valid: true, key: keyStr, durCode, sec };
}

export function normalizeHwid(rawHwid) {
  const hwid = String(rawHwid || '').trim().toUpperCase();
  if (!/^[A-F0-9]{12,64}$/.test(hwid)) {
    return null;
  }
  return hwid;
}

export async function ensureTable(sql, table) {
  // Table name is validated against /^[a-zA-Z_][a-zA-Z0-9_]*$/ in getConfig().
  await sql.query(`
    CREATE TABLE IF NOT EXISTS ${table} (
      key VARCHAR(64) PRIMARY KEY,
      dur_code VARCHAR(16) NOT NULL,
      duration_seconds BIGINT NOT NULL,
      bound_hwid VARCHAR(64),
      activated_at BIGINT,
      expires_at BIGINT,
      created_at TIMESTAMP WITH TIME ZONE DEFAULT CURRENT_TIMESTAMP,
      is_revoked BOOLEAN DEFAULT FALSE,
      notes TEXT
    )
  `);
}

export async function readJsonBody(req) {
  if (req.body && typeof req.body === 'object') return req.body;
  if (typeof req.body === 'string') {
    try {
      return JSON.parse(req.body);
    } catch {
      return {};
    }
  }
  return new Promise((resolve) => {
    let data = '';
    req.on('data', (chunk) => {
      data += chunk;
      if (data.length > 64 * 1024) req.destroy();
    });
    req.on('end', () => {
      try {
        resolve(data ? JSON.parse(data) : {});
      } catch {
        resolve({});
      }
    });
    req.on('error', () => resolve({}));
  });
}

export function sendJson(res, status, payload) {
  res.statusCode = status;
  res.setHeader('Content-Type', 'application/json; charset=utf-8');
  res.end(JSON.stringify(payload));
}
