# AI Video Translator — License API (Vercel)

Tiny serverless API that protects your **Neon PostgreSQL credentials** and **Phone License Master Key** so they never need to be shipped inside the Android APK.

## Endpoints
- `GET  /api/health` — Health check + `serverNow`
- `POST /api/license/activate` — `{ "key": "PHN-...", "hwid": "..." }`
- `POST /api/license/verify` — `{ "key": "PHN-...", "hwid": "..." }`
- `POST /api/license/restore` — `{ "hwid": "..." }`

## Deploy on Vercel
1. Go to [vercel.com](https://vercel.com) → **Add New Project** → import `moeun-samet/AiVdoTranslateForPhone`.
2. **Root Directory**: set to `license_api`.
3. Add **Environment Variables** (see `.env.example`):
   - `NEON_DATABASE_URL` — your Neon PostgreSQL connection string (**rotate password** in Neon Console before launching!)
   - `PHONE_NEON_LICENSE_TABLE` — `phone_licenses`
   - `PHONE_LICENSE_PREFIX` — `PHN`
   - `PHONE_LICENSE_MASTER_KEY` — your Phone master secret (from `KeyGenerator`)
   - `PHONE_LICENSE_SALT_PREFIX` — `SECURE_PHONE_HMAC_SALT_2026_v1_`
   - `ALLOW_CLIENT_REGISTRATION` — `false` (recommended! Only Admin `KeyGenerator` inserts valid keys into Neon DB)
4. Click **Deploy**.
5. Test: open `https://<your-project>.vercel.app/api/health` → should return `{"ok":true,...}`.
