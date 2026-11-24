'use strict';
// Pure helpers for the public group invite page (/g/{code}): Open Graph meta only.
// The page body is the static Remdy_page /g/index.html, untouched.
const {chooseLanguage, escapeHtml} = require('./public_place_logic');

const ORIGIN = 'https://remdy.app';
const GENERIC_IMAGE = `${ORIGIN}/remdy-social-share-v2.png`;
const LANGS = ['pt-BR', 'pt-PT', 'en', 'es', 'fr'];

const COPY = {
  'pt-BR': {suffix: 'Grupo no Remdy', join: name => `Participe do grupo ${name} no Remdy.`, alt: name => `Foto do grupo ${name}`},
  'pt-PT': {suffix: 'Grupo no Remdy', join: name => `Junte-se ao grupo ${name} no Remdy.`, alt: name => `Fotografia do grupo ${name}`},
  en: {suffix: 'Group on Remdy', join: name => `Join the ${name} group on Remdy.`, alt: name => `${name} group photo`},
  es: {suffix: 'Grupo en Remdy', join: name => `Únete al grupo ${name} en Remdy.`, alt: name => `Foto del grupo ${name}`},
  fr: {suffix: 'Groupe sur Remdy', join: name => `Rejoignez le groupe ${name} sur Remdy.`, alt: name => `Photo du groupe ${name}`},
};

function normalizeCode(raw) {
  const code = String(raw || '').trim().toUpperCase();
  return /^[A-Z0-9]{4,12}$/.test(code) ? code : '';
}

function codeFromPath(path) {
  const m = String(path || '').match(/^\/g\/([^/?#]+)\/?$/);
  if (!m) return '';
  try { return normalizeCode(decodeURIComponent(m[1])); } catch (_) { return ''; }
}

// Only public, active, non-deleted groups get a custom preview. Private ones keep the generic art.
function isShareableGroup(g) {
  if (!g || typeof g !== 'object') return false;
  if (g.isPrivate === true || g.deleted === true || g.isActive === false) return false;
  return typeof g.name === 'string' && g.name.trim().length > 0;
}

function safeHttps(u) {
  const s = String(u || '').trim();
  return /^https:\/\/[^\s"'<>]+$/i.test(s) ? s : '';
}

function cleanText(s) {
  return String(s || '').replace(/[\u2028\u2029\r\n\t]+/g, ' ').replace(/\s{2,}/g, ' ').trim();
}

function truncate(s, max) {
  const t = cleanText(s);
  if (t.length <= max) return t;
  const cut = t.slice(0, max - 1);
  const sp = cut.lastIndexOf(' ');
  return `${(sp > max * 0.6 ? cut.slice(0, sp) : cut).trim()}…`;
}

function cityOf(g) {
  return cleanText(g.displayLocation || [g.city, g.stateName].filter(Boolean).join(', '));
}

function buildGroupMeta({group, code, language, image}) {
  const lang = LANGS.includes(language) ? language : 'pt-BR';
  const t = COPY[lang];
  const name = truncate(group.name, 80);
  const city = cityOf(group);
  const title = `${name}${city ? ` · ${city}` : ''} | ${t.suffix}`;
  const description = truncate(group.bio || group.description || '', 160) || t.join(name);
  return {
    lang,
    title,
    description,
    url: `${ORIGIN}/g/${code}`,
    image: image && image.url ? image : {url: GENERIC_IMAGE, width: 1200, height: 630, type: 'image/png'},
    imageAlt: image && image.url ? t.alt(name) : name,
  };
}

function metaTags(m) {
  const e = escapeHtml;
  const im = m.image;
  return [
    `<title>${e(m.title)}</title>`,
    `<meta name="description" content="${e(m.description)}"/>`,
    `<meta property="og:title" content="${e(m.title)}"/>`,
    `<meta property="og:description" content="${e(m.description)}"/>`,
    `<meta property="og:url" content="${e(m.url)}"/>`,
    `<meta property="og:site_name" content="Remdy"/>`,
    `<meta property="og:locale" content="${e(m.lang.replace('-', '_'))}"/>`,
    `<meta property="og:image" content="${e(im.url)}"/>`,
    `<meta property="og:image:secure_url" content="${e(im.url)}"/>`,
    `<meta property="og:image:type" content="${e(im.type)}"/>`,
    `<meta property="og:image:width" content="${Number(im.width) || 1200}"/>`,
    `<meta property="og:image:height" content="${Number(im.height) || 630}"/>`,
    `<meta property="og:image:alt" content="${e(m.imageAlt)}"/>`,
    `<meta property="og:type" content="website"/>`,
    `<meta name="twitter:card" content="summary_large_image"/>`,
    `<meta name="twitter:title" content="${e(m.title)}"/>`,
    `<meta name="twitter:description" content="${e(m.description)}"/>`,
    `<meta name="twitter:image" content="${e(im.url)}"/>`,
    `<meta name="twitter:image:alt" content="${e(m.imageAlt)}"/>`,
  ].join('');
}

// Replace the template's social/head meta with group-specific ones. Body untouched.
const STRIP = [
  /<title>[\s\S]*?<\/title>/gi,
  /<meta\s+name="description"[^>]*>/gi,
  /<meta\s+property="og:[^"]*"[^>]*>/gi,
  /<meta\s+name="twitter:[^"]*"[^>]*>/gi,
];
function injectGroupMeta(templateHtml, meta) {
  const headEnd = templateHtml.indexOf('</head>');
  if (headEnd < 0) return templateHtml;
  let head = templateHtml.slice(0, headEnd);
  for (const re of STRIP) head = head.replace(re, '');
  return `${head}${metaTags(meta)}${templateHtml.slice(headEnd)}`;
}

module.exports = {ORIGIN, GENERIC_IMAGE, LANGS, COPY, chooseLanguage, normalizeCode, codeFromPath, isShareableGroup, safeHttps, truncate, buildGroupMeta, metaTags, injectGroupMeta};
