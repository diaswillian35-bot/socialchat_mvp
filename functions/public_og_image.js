'use strict';
// Light 1200x630 JPEG previews for WhatsApp / iMessage (target < 300 KB).
const crypto = require('crypto');
const sharp = require('sharp');

const OG_WIDTH = 1200;
const OG_HEIGHT = 630;
const OG_MAX_BYTES = 300 * 1024;
const OG_TEMPLATE_VERSION = 'g2';
const BUCKET_DEFAULT = 'socialchatmvp.firebasestorage.app';

function mediaKey(url) {
  try { const u = new URL(String(url || '')); return `${u.hostname}${u.pathname}`; } catch (_) { return String(url || ''); }
}
function tokenFromUrl(url) {
  try { return new URL(String(url || '')).searchParams.get('token') || ''; } catch (_) { return ''; }
}
function safeStoragePath(p) {
  const s = String(p || '').trim().replace(/^\/+/, '');
  if (!s || s.includes('..') || s.includes('\\') || s.includes('\0')) return '';
  return s;
}
// Firebase download URL or https://storage.googleapis.com/<bucket>/<path>
function storagePathFromUrl(url) {
  try {
    const u = new URL(String(url || ''));
    const firebase = u.pathname.match(/^\/v0\/b\/[^/]+\/o\/(.+)$/);
    if (firebase) return safeStoragePath(decodeURIComponent(firebase[1]));
    if (u.hostname === 'storage.googleapis.com') {
      const parts = u.pathname.replace(/^\/+/, '').split('/');
      if (parts.length >= 2) return safeStoragePath(parts.slice(1).join('/'));
    }
  } catch (_) { /* ignore */ }
  return '';
}
function ogHash(kind, id, sourceUrl, version = '') {
  return crypto.createHash('sha256').update([OG_TEMPLATE_VERSION, kind, id, mediaKey(sourceUrl), String(version || '')].join('|'), 'utf8').digest('hex').slice(0, 20);
}
// Prefer Storage generation+md5 (changes when the same path is overwritten). Fallback: download token, then empty.
async function sourceVersion({bucket, sourceUrl, sourcePath}) {
  const path = safeStoragePath(sourcePath) || storagePathFromUrl(sourceUrl);
  if (bucket && path && typeof bucket.file === 'function') {
    try {
      const [meta] = await bucket.file(path).getMetadata();
      const generation = meta && meta.generation != null ? String(meta.generation) : '';
      const md5 = meta && meta.md5Hash ? String(meta.md5Hash) : '';
      if (generation || md5) return `gen:${generation}|md5:${md5}`;
    } catch (_) { /* fall through */ }
  }
  const token = tokenFromUrl(sourceUrl);
  return token ? `token:${token}` : '';
}

async function encodeUnder(pipeline, max = OG_MAX_BYTES) {
  let q = 82; let buf = await pipeline.clone().jpeg({quality: q, mozjpeg: true}).toBuffer();
  while (buf.length > max && q > 45) { q -= 8; buf = await pipeline.clone().jpeg({quality: q, mozjpeg: true}).toBuffer(); }
  if (buf.length > max) throw new Error(`og_image_too_large:${buf.length}`);
  return buf;
}

// Group: blurred photo background + the photo centered (square avatars aren't cropped). No text, so no language issues.
async function renderGroupOgJpeg(photoBytes) {
  const src = sharp(photoBytes, {limitInputPixels: 50e6}).rotate();
  const bg = await src.clone().resize(OG_WIDTH, OG_HEIGHT, {fit: 'cover'}).blur(28).modulate({brightness: 0.62}).png().toBuffer();
  const size = 520;
  const fg = await src.clone().resize(size, size, {fit: 'cover', position: 'attention'}).png().toBuffer();
  const mask = Buffer.from(`<svg width="${size}" height="${size}"><rect width="${size}" height="${size}" rx="44" ry="44"/></svg>`);
  const rounded = await sharp(fg).composite([{input: mask, blend: 'dest-in'}]).png().toBuffer();
  const pipeline = sharp(bg).composite([{input: rounded, top: Math.round((OG_HEIGHT - size) / 2), left: Math.round((OG_WIDTH - size) / 2)}]).flatten({background: '#313A5F'});
  const buffer = await encodeUnder(sharp(await pipeline.png().toBuffer()));
  return {buffer, width: OG_WIDTH, height: OG_HEIGHT, mime: 'image/jpeg', bytes: buffer.length};
}

// Place: wide photos are cover-cropped; square/portrait ones (logos) are shown whole over a blurred copy, never cut.
async function renderPlaceOgJpeg(photoBytes) {
  const src = sharp(photoBytes, {limitInputPixels: 50e6}).rotate();
  const meta = await src.clone().metadata();
  const w = meta.autoOrient ? meta.autoOrient.width : meta.width; const h = meta.autoOrient ? meta.autoOrient.height : meta.height;
  let base;
  if (w && h && w / h >= 1.5) {
    base = await src.clone().resize(OG_WIDTH, OG_HEIGHT, {fit: 'cover', position: 'attention'}).flatten({background: '#FFFFFF'}).png().toBuffer();
  } else {
    const bg = await src.clone().flatten({background: '#FFFFFF'}).resize(OG_WIDTH, OG_HEIGHT, {fit: 'cover'}).blur(28).modulate({brightness: 0.7}).png().toBuffer();
    const fg = await src.clone().flatten({background: '#FFFFFF'}).resize(OG_WIDTH, OG_HEIGHT, {fit: 'inside'}).png().toBuffer();
    const fm = await sharp(fg).metadata();
    base = await sharp(bg).composite([{input: fg, top: Math.round((OG_HEIGHT - fm.height) / 2), left: Math.round((OG_WIDTH - fm.width) / 2)}]).png().toBuffer();
  }
  const buffer = await encodeUnder(sharp(base));
  return {buffer, width: OG_WIDTH, height: OG_HEIGHT, mime: 'image/jpeg', bytes: buffer.length};
}

async function fetchImageBytes(url, fetchImpl = fetch) {
  if (!/^https:\/\//i.test(String(url || ''))) return null;
  try {
    const res = await fetchImpl(url, {headers: {'User-Agent': 'RemdyOgImage/1.0'}, signal: AbortSignal.timeout(8000)});
    if (!res.ok) return null;
    const ct = String(res.headers.get('content-type') || '').toLowerCase();
    if (ct && !ct.startsWith('image/')) return null;
    const buf = Buffer.from(await res.arrayBuffer());
    return buf.length > 0 && buf.length <= 20 * 1024 * 1024 ? buf : null;
  } catch (_) { return null; }
}

/**
 * Returns {url,width,height,type} for a public preview stored at public_social/{kind}/{id}/og_{hash}.jpg,
 * generating it once if missing. Returns null on any failure (caller falls back to generic art).
 */
async function ensureOgImage({bucket, kind, id, sourceUrl, sourcePath, render, fetchImpl}) {
  const safeId = String(id || '').replace(/[^A-Za-z0-9_-]/g, '_');
  if (!safeId || !sourceUrl) return null;
  const version = await sourceVersion({bucket, sourceUrl, sourcePath});
  const hash = ogHash(kind, safeId, sourceUrl, version);
  const path = `public_social/${kind}/${safeId}/og_${hash}.jpg`;
  const url = `https://storage.googleapis.com/${bucket.name || BUCKET_DEFAULT}/${path}`;
  const out = {url, width: OG_WIDTH, height: OG_HEIGHT, type: 'image/jpeg'};
  try {
    const file = bucket.file(path);
    const [exists] = await file.exists();
    if (exists) return out;
    const bytes = await fetchImageBytes(sourceUrl, fetchImpl);
    if (!bytes) return null;
    const rendered = await render(bytes);
    await file.save(rendered.buffer, {contentType: 'image/jpeg', resumable: false, metadata: {cacheControl: 'public, max-age=86400', metadata: {kind, id: safeId, hash}}});
    await file.makePublic();
    return out;
  } catch (error) {
    console.warn(JSON.stringify({action: 'og_image_failed', kind, id: safeId, message: error && error.message ? error.message : String(error)}));
    return null;
  }
}

module.exports = {OG_WIDTH, OG_HEIGHT, OG_MAX_BYTES, OG_TEMPLATE_VERSION, mediaKey, tokenFromUrl, safeStoragePath, storagePathFromUrl, ogHash, sourceVersion, renderGroupOgJpeg, renderPlaceOgJpeg, fetchImageBytes, ensureOgImage};
