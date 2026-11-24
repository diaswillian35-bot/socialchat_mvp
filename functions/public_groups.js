'use strict';
const fs = require('fs');
const path = require('path');
const {onRequest} = require('firebase-functions/v2/https');
const admin = require('firebase-admin');
const logic = require('./public_group_page_logic');
const og = require('./public_og_image');

const BUNDLED_TEMPLATE = fs.readFileSync(path.join(__dirname, 'public_group_page_template.html'), 'utf8');
const TEMPLATE_TTL_MS = 5 * 60 * 1000;
const ALLOWED_HOST = /^(remdy\.app|socialchatmvp(--[a-z0-9-]+)?\.web\.app|socialchatmvp\.firebaseapp\.com)$/i;
const templateCache = new Map();

// Same static /g/index.html the site serves today (from the requesting host, so preview channels match).
async function loadTemplate(host, fetchImpl = fetch) {
  const h = ALLOWED_HOST.test(String(host || '')) ? String(host).toLowerCase() : 'remdy.app';
  const hit = templateCache.get(h);
  if (hit && Date.now() - hit.at < TEMPLATE_TTL_MS) return hit.html;
  try {
    const res = await fetchImpl(`https://${h}/g/index.html`, {headers: {'User-Agent': 'RemdyGroupPage/1.0'}, signal: AbortSignal.timeout(5000)});
    const html = res.ok ? await res.text() : '';
    if (html.includes('</head>')) { templateCache.set(h, {html, at: Date.now()}); return html; }
  } catch (_) { /* fall back to bundled copy */ }
  return BUNDLED_TEMPLATE;
}

function createGroupHandler({db, bucket, fetchImpl}) {
  return async (req, res) => {
    if (!['GET', 'HEAD'].includes(req.method)) return res.set('Allow', 'GET, HEAD').status(405).send('Method not allowed');
    res.set('Content-Type', 'text/html; charset=utf-8').set('X-Content-Type-Options', 'nosniff').set('Vary', 'Accept-Language');
    const host = String(req.get('x-forwarded-host') || req.get('host') || '').split(',')[0].trim();
    const template = await loadTemplate(host, fetchImpl);
    const code = logic.codeFromPath(req.path);
    if (!code) return res.set('Cache-Control', 'public, max-age=300, s-maxage=600').status(200).send(template);
    try {
      const codeSnap = await db.collection('groupInviteCodes').doc(code).get();
      const groupId = codeSnap.exists ? String((codeSnap.data() || {}).groupId || '') : '';
      const groupSnap = groupId ? await db.collection('groups').doc(groupId).get() : null;
      const group = groupSnap && groupSnap.exists ? groupSnap.data() : null;
      if (!logic.isShareableGroup(group)) {
        return res.set('Cache-Control', 'public, max-age=300, s-maxage=600').status(200).send(template);
      }
      const lang = logic.chooseLanguage(req.get('Accept-Language'), req.query && req.query.lang);
      const avatar = logic.safeHttps(group.avatarUrl);
      const image = avatar ? await og.ensureOgImage({bucket, kind: 'groups', id: groupId, sourceUrl: avatar, sourcePath: group.avatarPath, render: og.renderGroupOgJpeg, fetchImpl}) : null;
      const meta = logic.buildGroupMeta({group, code, language: lang, image});
      return res.set('Cache-Control', 'public, max-age=300, s-maxage=600').status(200).send(logic.injectGroupMeta(template, meta));
    } catch (error) {
      console.error('renderPublicGroupPage', error.code || error.message || 'unknown');
      return res.set('Cache-Control', 'no-store').status(200).send(template);
    }
  };
}

exports.createGroupHandler = createGroupHandler;
exports.loadTemplate = loadTemplate;
exports.renderPublicGroupPage = onRequest({region: 'us-central1', invoker: 'public', cors: false, memory: '512MiB', timeoutSeconds: 60, concurrency: 80, maxInstances: 20},
  (req, res) => createGroupHandler({db: admin.firestore(), bucket: admin.storage().bucket('socialchatmvp.firebasestorage.app')})(req, res));
