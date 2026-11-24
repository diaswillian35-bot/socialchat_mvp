'use strict';
const test = require('node:test');
const assert = require('node:assert');
const sharp = require('sharp');
const logic = require('./public_group_page_logic');
const og = require('./public_og_image');
const {createGroupHandler} = require('./public_groups');
const placeLogic = require('./public_place_logic');
const {createPlaceHandler} = require('./public_places');

const TEMPLATE = '<!DOCTYPE html><html lang="pt-BR"><head><meta charSet="utf-8"/><title>Convite de grupo | Remdy</title><meta name="description" content="generic"/><meta property="og:title" content="Remdy generic"/><meta property="og:image" content="https://remdy.app/remdy-social-share-v2.png"/><meta name="twitter:card" content="summary_large_image"/><meta name="twitter:image" content="https://remdy.app/remdy-social-share-v2.png"/><script src="/_next/x.js"></script></head><body><div id="app">BODY</div></body></html>';
const GROUP = {name: 'Amizade De BUTECO', isPrivate: false, isActive: true, deleted: false, displayLocation: 'Toronto, ON, Canadá', bio: '🍻 AMIZADE\u2028Bem-vindos <script>x</script> & "aspas"', avatarUrl: 'https://firebasestorage.googleapis.com/v0/b/b/o/groups%2Fg1%2Favatar.png?alt=media&token=t'};

function fakeDb(docs) {
  return {collection: c => ({doc: id => ({get: async () => ({exists: Object.prototype.hasOwnProperty.call(docs, `${c}/${id}`), data: () => docs[`${c}/${id}`]})})})};
}
function fakeBucket(state = {}) {
  state.saved = state.saved || [];
  state.metaReads = state.metaReads || [];
  return {name: 'socialchatmvp.firebasestorage.app', file: p => ({
    exists: async () => [Boolean(state.existing && state.existing.includes(p))],
    save: async (buf, opts) => { state.saved.push({p, bytes: buf.length, opts}); },
    makePublic: async () => { state.public = (state.public || 0) + 1; },
    getMetadata: async () => {
      state.metaReads.push(p);
      if (!state.meta || !Object.prototype.hasOwnProperty.call(state.meta, p)) throw new Error('notFound');
      return [state.meta[p]];
    },
  })};
}
let pngCache = null;
async function bigPng() {
  if (!pngCache) pngCache = await sharp({create: {width: 3000, height: 3000, channels: 4, background: {r: 200, g: 120, b: 40, alpha: 1}}}).composite([{input: Buffer.from('<svg width="3000" height="3000"><circle cx="1500" cy="1500" r="1200" fill="#313A5F"/></svg>')}]).png().toBuffer();
  return pngCache;
}
function fakeFetch(map) {
  return async url => {
    const v = map[url];
    if (v === undefined) return {ok: false, headers: {get: () => ''}};
    if (typeof v === 'string') return {ok: true, text: async () => v, headers: {get: () => 'text/html'}};
    return {ok: true, arrayBuffer: async () => v, headers: {get: () => 'image/png'}};
  };
}
function fakeRes() {
  const r = {headers: {}, statusCode: 0, body: ''};
  r.set = (k, v) => { r.headers[k.toLowerCase()] = v; return r; };
  r.status = c => { r.statusCode = c; return r; };
  r.send = b => { r.body = b; return r; };
  return r;
}
function req(path, lang = 'pt-BR', host = 'remdy.app') {
  const h = {'accept-language': lang, 'x-forwarded-host': host};
  return {method: 'GET', path, query: {}, get: k => h[k.toLowerCase()]};
}

test('code parsing', () => {
  assert.equal(logic.codeFromPath('/g/fre8b5'), 'FRE8B5');
  assert.equal(logic.codeFromPath('/g/FRE8B5/'), 'FRE8B5');
  assert.equal(logic.codeFromPath('/g/../x'), '');
  assert.equal(logic.codeFromPath('/g/<script>'), '');
  assert.equal(logic.codeFromPath('/g'), '');
});

test('only public active groups are shareable', () => {
  assert.ok(logic.isShareableGroup(GROUP));
  assert.ok(!logic.isShareableGroup({...GROUP, isPrivate: true}));
  assert.ok(!logic.isShareableGroup({...GROUP, deleted: true}));
  assert.ok(!logic.isShareableGroup({...GROUP, isActive: false}));
  assert.ok(!logic.isShareableGroup({...GROUP, name: ' '}));
  assert.ok(!logic.isShareableGroup(null));
});

test('meta in 5 languages, escaped, body untouched', () => {
  const expectSuffix = {'pt-BR': 'Grupo no Remdy', 'pt-PT': 'Grupo no Remdy', en: 'Group on Remdy', es: 'Grupo en Remdy', fr: 'Groupe sur Remdy'};
  for (const lang of logic.LANGS) {
    const m = logic.buildGroupMeta({group: GROUP, code: 'FRE8B5', language: lang, image: {url: 'https://storage.googleapis.com/b/x.jpg', width: 1200, height: 630, type: 'image/jpeg'}});
    assert.ok(m.title.includes(expectSuffix[lang]), lang);
    assert.ok(m.imageAlt.length > 0);
    const html = logic.injectGroupMeta(TEMPLATE, m);
    assert.ok(html.includes('<div id="app">BODY</div>'));
    assert.ok(html.includes('<script src="/_next/x.js"></script>'));
    assert.ok(!html.includes('remdy-social-share-v2.png'));
    assert.ok(!html.includes('<script>x</script>'));
    assert.ok(html.includes('&lt;script&gt;'));
    assert.equal((html.match(/property="og:image"/g) || []).length, 1);
    assert.equal((html.match(/<title>/g) || []).length, 1);
    assert.ok(html.includes('content="https://remdy.app/g/FRE8B5"'));
  }
  for (const lang of logic.LANGS) assert.ok(logic.COPY[lang].join('X').includes('X'));
});

test('description fallback and truncation', () => {
  const m = logic.buildGroupMeta({group: {...GROUP, bio: ''}, code: 'ABCD12', language: 'fr', image: null});
  assert.equal(m.description, 'Rejoignez le groupe Amizade De BUTECO sur Remdy.');
  assert.equal(m.image.url, logic.GENERIC_IMAGE);
  const long = logic.buildGroupMeta({group: {...GROUP, bio: 'palavra '.repeat(80)}, code: 'ABCD12', language: 'en', image: null});
  assert.ok(long.description.length <= 160);
});

test('group og jpeg is 1200x630 and under 300 KB', async () => {
  const out = await og.renderGroupOgJpeg(await bigPng());
  const meta = await sharp(out.buffer).metadata();
  assert.equal(meta.format, 'jpeg'); assert.equal(meta.width, 1200); assert.equal(meta.height, 630);
  assert.ok(out.bytes < 300 * 1024, String(out.bytes));
});

test('place og jpeg: wide photo cover-cropped, 1200x630, under 300 KB', async () => {
  const wide = await sharp({create: {width: 4000, height: 2000, channels: 3, background: {r: 10, g: 90, b: 160}}}).jpeg().toBuffer();
  const o = await og.renderPlaceOgJpeg(wide); const m = await sharp(o.buffer).metadata();
  assert.equal(m.width, 1200); assert.equal(m.height, 630); assert.ok(o.bytes < 300 * 1024);
});

test('place og jpeg: square logo kept whole, 1200x630, under 300 KB', async () => {
  const out = await og.renderPlaceOgJpeg(await bigPng());
  const meta = await sharp(out.buffer).metadata();
  assert.equal(meta.width, 1200); assert.equal(meta.height, 630); assert.ok(out.bytes < 300 * 1024);
});

test('handler: public group gets its own image, generated once', async () => {
  const docs = {'groupInviteCodes/FRE8B5': {groupId: 'g1'}, 'groups/g1': GROUP};
  const state = {};
  const fetchImpl = fakeFetch({'https://remdy.app/g/index.html': TEMPLATE, [GROUP.avatarUrl]: await bigPng()});
  const res = fakeRes();
  await createGroupHandler({db: fakeDb(docs), bucket: fakeBucket(state), fetchImpl})(req('/g/fre8b5', 'en-US,en;q=0.9'), res);
  assert.equal(res.statusCode, 200);
  assert.ok(res.body.includes('Amizade De BUTECO · Toronto, ON, Canadá | Group on Remdy'));
  assert.match(res.body, /og:image" content="https:\/\/storage\.googleapis\.com\/socialchatmvp\.firebasestorage\.app\/public_social\/groups\/g1\/og_[0-9a-f]{20}\.jpg"/);
  assert.ok(res.body.includes('og:image:type" content="image/jpeg"'));
  assert.equal(state.saved.length, 1); assert.ok(state.saved[0].bytes < 300 * 1024); assert.equal(state.public, 1);
  state.existing = [state.saved[0].p];
  const res2 = fakeRes();
  await createGroupHandler({db: fakeDb(docs), bucket: fakeBucket(state), fetchImpl})(req('/g/FRE8B5'), res2);
  assert.equal(state.saved.length, 1);
  assert.ok(res2.body.includes('Grupo no Remdy'));
});

for (const [label, docs] of [
  ['private group', {'groupInviteCodes/PRIV01': {groupId: 'g2'}, 'groups/g2': {...GROUP, isPrivate: true}}],
  ['invalid code', {}],
  ['deleted group', {'groupInviteCodes/PRIV01': {groupId: 'g2'}, 'groups/g2': {...GROUP, deleted: true}}],
]) {
  test(`handler: ${label} keeps generic art and leaks nothing`, async () => {
    const state = {};
    const res = fakeRes();
    await createGroupHandler({db: fakeDb(docs), bucket: fakeBucket(state), fetchImpl: fakeFetch({'https://remdy.app/g/index.html': TEMPLATE})})(req('/g/PRIV01'), res);
    assert.equal(res.statusCode, 200); assert.equal(res.body, TEMPLATE); assert.equal(state.saved.length, 0);
    assert.ok(!res.body.includes('BUTECO'));
  });
}

test('handler: group without photo or photo fetch failure falls back to generic image but keeps name', async () => {
  const docs = {'groupInviteCodes/NOPIC1': {groupId: 'g3'}, 'groups/g3': {...GROUP, avatarUrl: ''}};
  const res = fakeRes();
  await createGroupHandler({db: fakeDb(docs), bucket: fakeBucket(), fetchImpl: fakeFetch({'https://remdy.app/g/index.html': TEMPLATE})})(req('/g/NOPIC1', 'es'), res);
  assert.ok(res.body.includes('Grupo en Remdy')); assert.ok(res.body.includes('remdy-social-share-v2.png'));
  const docs2 = {'groupInviteCodes/NOPIC2': {groupId: 'g4'}, 'groups/g4': GROUP};
  const res2 = fakeRes();
  await createGroupHandler({db: fakeDb(docs2), bucket: fakeBucket(), fetchImpl: fakeFetch({'https://remdy.app/g/index.html': TEMPLATE})})(req('/g/NOPIC2'), res2);
  assert.ok(res2.body.includes('remdy-social-share-v2.png')); assert.ok(res2.body.includes('BUTECO'));
});

test('handler: Firestore error serves the generic page; non-GET rejected', async () => {
  const db = {collection: () => ({doc: () => ({get: async () => { throw Object.assign(new Error('x'), {code: 'unavailable'}); }})})};
  const res = fakeRes();
  await createGroupHandler({db, bucket: fakeBucket(), fetchImpl: fakeFetch({'https://remdy.app/g/index.html': TEMPLATE})})(req('/g/ABCD12'), res);
  assert.equal(res.statusCode, 200); assert.equal(res.body, TEMPLATE);
  const r2 = fakeRes();
  await createGroupHandler({db, bucket: fakeBucket(), fetchImpl: fakeFetch({})})({...req('/g/ABCD12'), method: 'POST'}, r2);
  assert.equal(r2.statusCode, 405);
});

test('place page: og image uses light JPEG with width/height/type', () => {
  const data = {schemaVersion: 1, active: true, deleted: false, moderationStatus: 'published', name: 'John Burger', cityName: 'Toronto', coverUrl: 'https://example.com/big.png'};
  const page = placeLogic.renderPlacePage({id: 'p1', data, language: 'en', ogImage: {url: 'https://storage.googleapis.com/b/public_social/places/p1/og_a.jpg', width: 1200, height: 630, type: 'image/jpeg'}});
  assert.ok(page.html.includes('og:image" content="https://storage.googleapis.com/b/public_social/places/p1/og_a.jpg"'));
  assert.ok(page.html.includes('og:image:width" content="1200"'));
  assert.ok(page.html.includes('og:image:type" content="image/jpeg"'));
  const legacy = placeLogic.renderPlacePage({id: 'p1', data, language: 'en'});
  assert.ok(legacy.html.includes('og:image" content="https://example.com/big.png"'));
});

test('place handler: generates light og image once and keeps visual body', async () => {
  const data = {schemaVersion: 1, active: true, deleted: false, moderationStatus: 'published', name: 'John Burger', cityName: 'Toronto', coverUrl: 'https://example.com/big.png'};
  const db = {collection: c => ({doc: id => ({get: async () => ({exists: c === 'places' && id === 'p1', data: () => data})}), where() { return this; }, orderBy() { return this; }, limit() { return this; }, get: async () => ({docs: [], exists: false})})};
  const state = {};
  const origFetch = global.fetch;
  global.fetch = fakeFetch({'https://example.com/big.png': await bigPng()});
  try {
    const res = fakeRes();
    await createPlaceHandler(db, fakeBucket(state))(req('/l/p1', 'fr'), res);
    assert.equal(res.statusCode, 200);
    assert.match(res.body, /og:image" content="https:\/\/storage\.googleapis\.com\/socialchatmvp\.firebasestorage\.app\/public_social\/places\/p1\/og_[0-9a-f]{20}\.jpg"/);
    assert.ok(res.body.includes('og:image:height" content="630"'));
    assert.equal(state.saved.length, 1); assert.ok(state.saved[0].bytes < 300 * 1024);
    const plain = fakeRes();
    await createPlaceHandler(db)(req('/l/p1', 'fr'), plain);
    const strip = h => h.replace(/<head>[\s\S]*<\/head>/, '');
    assert.equal(strip(res.body), strip(plain.body));
  } finally { global.fetch = origFetch; }
});

test('storage path and hash include object version', () => {
  const url = 'https://firebasestorage.googleapis.com/v0/b/socialchatmvp.firebasestorage.app/o/groups%2Fg1%2Favatar%2Fgroup_avatar_x.png?alt=media&token=abc';
  assert.equal(og.storagePathFromUrl(url), 'groups/g1/avatar/group_avatar_x.png');
  assert.equal(og.tokenFromUrl(url), 'abc');
  assert.equal(og.safeStoragePath('../secret'), '');
  const a = og.ogHash('groups', 'g1', url, 'gen:1|md5:aaa');
  const b = og.ogHash('groups', 'g1', url, 'gen:1|md5:aaa');
  const c = og.ogHash('groups', 'g1', url, 'gen:2|md5:bbb');
  const d = og.ogHash('groups', 'g1', url, '');
  assert.equal(a, b);
  assert.notEqual(a, c);
  assert.notEqual(a, d);
  assert.match(a, /^[0-9a-f]{20}$/);
});

test('sourceVersion prefers generation+md5 over the download token', async () => {
  const url = 'https://firebasestorage.googleapis.com/v0/b/b/o/groups%2Fg1%2Favatar.png?alt=media&token=oldtoken';
  const state = {meta: {'groups/g1/avatar.png': {generation: '111', md5Hash: 'AAA='}}};
  const v = await og.sourceVersion({bucket: fakeBucket(state), sourceUrl: url, sourcePath: 'groups/g1/avatar.png'});
  assert.equal(v, 'gen:111|md5:AAA=');
  const fallback = await og.sourceVersion({bucket: fakeBucket({}), sourceUrl: url});
  assert.equal(fallback, 'token:oldtoken');
  const empty = await og.sourceVersion({bucket: fakeBucket({}), sourceUrl: 'https://example.com/pic.png'});
  assert.equal(empty, '');
});

test('same cover at the same Storage path reuses the og URL and does not regenerate', async () => {
  const sourcePath = 'groups/g1/avatar.png';
  const group = {...GROUP, avatarPath: sourcePath};
  const docs = {'groupInviteCodes/FRE8B5': {groupId: 'g1'}, 'groups/g1': group};
  const state = {meta: {[sourcePath]: {generation: '1794009188224814', md5Hash: 'oulOxQumf8iJSMiOIbyNbw=='}}};
  const fetchImpl = fakeFetch({'https://remdy.app/g/index.html': TEMPLATE, [GROUP.avatarUrl]: await bigPng()});
  const res = fakeRes();
  await createGroupHandler({db: fakeDb(docs), bucket: fakeBucket(state), fetchImpl})(req('/g/FRE8B5'), res);
  assert.equal(res.statusCode, 200);
  const url1 = (res.body.match(/property="og:image" content="([^"]+)"/) || [])[1];
  assert.ok(url1 && url1.includes('/public_social/groups/g1/og_'));
  assert.equal(state.saved.length, 1);
  assert.ok(state.metaReads.includes(sourcePath));
  state.existing = [state.saved[0].p];
  const res2 = fakeRes();
  await createGroupHandler({db: fakeDb(docs), bucket: fakeBucket(state), fetchImpl})(req('/g/FRE8B5'), res2);
  const url2 = (res2.body.match(/property="og:image" content="([^"]+)"/) || [])[1];
  assert.equal(url2, url1);
  assert.equal(state.saved.length, 1);
  assert.equal(state.public, 1);
});

test('overwriting the cover at the same Storage path yields a new og URL and regenerates', async () => {
  const sourcePath = 'groups/g1/avatar.png';
  const group = {...GROUP, avatarPath: sourcePath};
  const docs = {'groupInviteCodes/FRE8B5': {groupId: 'g1'}, 'groups/g1': group};
  const state = {meta: {[sourcePath]: {generation: '111', md5Hash: 'oldMd5'}}};
  const fetchImpl = fakeFetch({'https://remdy.app/g/index.html': TEMPLATE, [GROUP.avatarUrl]: await bigPng()});
  const res = fakeRes();
  await createGroupHandler({db: fakeDb(docs), bucket: fakeBucket(state), fetchImpl})(req('/g/FRE8B5'), res);
  const url1 = (res.body.match(/property="og:image" content="([^"]+)"/) || [])[1];
  assert.equal(state.saved.length, 1);
  state.existing = [state.saved[0].p];
  state.meta[sourcePath] = {generation: '222', md5Hash: 'newMd5'};
  const res2 = fakeRes();
  await createGroupHandler({db: fakeDb(docs), bucket: fakeBucket(state), fetchImpl})(req('/g/FRE8B5'), res2);
  const url2 = (res2.body.match(/property="og:image" content="([^"]+)"/) || [])[1];
  assert.ok(url1 && url2);
  assert.notEqual(url2, url1);
  assert.equal(state.saved.length, 2);
  assert.notEqual(state.saved[1].p, state.saved[0].p);
  assert.equal(res.headers['cache-control'], 'public, max-age=300, s-maxage=600');
  assert.equal(res2.headers['cache-control'], 'public, max-age=300, s-maxage=600');
});
