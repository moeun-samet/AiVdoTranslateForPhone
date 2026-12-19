import { sendJson } from './_lib/license.js';

export default async function handler(req, res) {
  return sendJson(res, 200, {
    ok: true,
    service: 'ai-video-translator-license-api',
    serverNow: Math.floor(Date.now() / 1000),
  });
}
