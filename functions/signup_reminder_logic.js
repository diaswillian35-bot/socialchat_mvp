"use strict";
// Lembrete de cadastro incompleto (push). Lógica pura, sem Firestore.
// Regras aprovadas pelo Willian (23/11/2026): máx. 2 lembretes; 1º após 24h,
// 2º ≥ 72h depois do 1º; só contas com ≤ 30 dias; só das 10h às 20h locais.

const { langFromUser, t } = require("./i18n/serverTexts");

const HOUR_MS = 60 * 60 * 1000;
const DAY_MS = 24 * HOUR_MS;

const MAX_REMINDERS = 2;
const FIRST_DELAY_MS = 24 * HOUR_MS;
const SECOND_GAP_MS = 72 * HOUR_MS;
const MAX_ACCOUNT_AGE_MS = 30 * DAY_MS;
const LOCAL_START_HOUR = 10; // inclusive
const LOCAL_END_HOUR = 20; // exclusive (até 19:59)
const BATCH_LIMIT = 200;
const SCAN_LIMIT = 1000;

const COUNTRY_TZ = Object.freeze({
  br: "America/Sao_Paulo",
  ca: "America/Toronto",
  pt: "Europe/Lisbon",
});

const LANG_TZ = Object.freeze({
  "pt-BR": "America/Sao_Paulo",
  "pt-PT": "Europe/Lisbon",
  // Lançamento é BR + CA: en/es/fr sem país caem no Canadá (Toronto).
  en: "America/Toronto",
  es: "America/Toronto",
  fr: "America/Toronto",
});

const DEFAULT_TZ = "America/Toronto";

function toMillis(v) {
  if (v == null) return null;
  if (typeof v === "number") return Number.isFinite(v) ? v : null;
  if (v instanceof Date) return v.getTime();
  if (typeof v.toMillis === "function") return v.toMillis();
  if (typeof v === "string") {
    const n = Date.parse(v);
    return Number.isFinite(n) ? n : null;
  }
  return null;
}

function isValidTimeZone(tz) {
  if (typeof tz !== "string" || !tz.trim()) return false;
  try {
    new Intl.DateTimeFormat("en-US", { timeZone: tz.trim() });
    return true;
  } catch (_) {
    return false;
  }
}

/** Fuso salvo (timeZone/timezone) > país > idioma > Toronto. */
function estimateTimeZone(userData) {
  const d = userData || {};
  for (const k of ["timeZone", "timezone"]) {
    if (isValidTimeZone(d[k])) return d[k].trim();
  }
  const country = String(d.homeCountryCode || d.countryCode || "").trim().toLowerCase();
  if (COUNTRY_TZ[country]) return COUNTRY_TZ[country];
  const lang = langFromUser(d);
  return LANG_TZ[lang] || DEFAULT_TZ;
}

function localHour(nowMs, timeZone) {
  const parts = new Intl.DateTimeFormat("en-US", {
    timeZone,
    hour: "2-digit",
    hourCycle: "h23",
  }).formatToParts(new Date(nowMs));
  const h = parts.find((p) => p.type === "hour");
  return h ? Number(h.value) % 24 : 0;
}

function isWithinLocalWindow(nowMs, timeZone) {
  const h = localHour(nowMs, timeZone);
  return h >= LOCAL_START_HOUR && h < LOCAL_END_HOUR;
}

function isBannedOrDeleted(d) {
  return d.isBanned === true ||
    d.accountDeleted === true ||
    (d.moderation && d.moderation.status === "banned");
}

function hasPushToken(d) {
  return d.hasPush === true || String(d.fcmToken || "").trim().length > 0;
}

/**
 * Decide se a conta recebe um lembrete agora.
 * @param {object} userData doc users/{uid}
 * @param {{createdAtMs?: number|null, disabled?: boolean, exists?: boolean}} auth
 * @param {number} nowMs
 * @returns {{ok: boolean, reason: string, timeZone?: string}}
 */
function evaluate(userData, auth, nowMs) {
  const d = userData || null;
  if (!d) return { ok: false, reason: "missing_user" };
  const a = auth || {};
  if (a.exists === false) return { ok: false, reason: "auth_missing" };
  if (a.disabled === true) return { ok: false, reason: "auth_disabled" };
  if (d.profileComplete === true) return { ok: false, reason: "profile_complete" };
  if (d.ageVerificationStatus !== "verified") return { ok: false, reason: "age_unverified" };
  if (isBannedOrDeleted(d)) return { ok: false, reason: "banned_or_deleted" };
  if (d.notifEnabled === false) return { ok: false, reason: "notif_disabled" };
  if (!hasPushToken(d)) return { ok: false, reason: "no_token" };

  const count = Number(d.signupReminderCount || 0);
  if (!Number.isFinite(count) || count >= MAX_REMINDERS) {
    return { ok: false, reason: "max_reached" };
  }

  const createdMs = toMillis(a.createdAtMs) ?? toMillis(d.ageVerifiedAt);
  if (createdMs == null) return { ok: false, reason: "no_created_at" };
  const ageMs = nowMs - createdMs;
  if (ageMs < FIRST_DELAY_MS) return { ok: false, reason: "too_new" };
  if (ageMs > MAX_ACCOUNT_AGE_MS) return { ok: false, reason: "too_old" };

  if (count >= 1) {
    const lastMs = toMillis(d.signupReminderLastAt);
    if (lastMs != null && nowMs - lastMs < SECOND_GAP_MS) {
      return { ok: false, reason: "gap" };
    }
  }

  const timeZone = estimateTimeZone(d);
  if (!isWithinLocalWindow(nowMs, timeZone)) {
    return { ok: false, reason: "outside_hours", timeZone };
  }
  return { ok: true, reason: "ok", timeZone };
}

/**
 * @param {Array<{uid: string, data: object, auth?: object}>} candidates
 * @returns {{selected: string[], skipped: Object<string, number>, capped: number}}
 */
function selectBatch(candidates, nowMs, limit = BATCH_LIMIT) {
  const selected = [];
  const skipped = {};
  let capped = 0;
  for (const c of candidates || []) {
    if (!c || !c.uid) continue;
    const r = evaluate(c.data, c.auth, nowMs);
    if (!r.ok) {
      skipped[r.reason] = (skipped[r.reason] || 0) + 1;
      continue;
    }
    if (selected.length >= limit) {
      capped += 1;
      continue;
    }
    selected.push(c.uid);
  }
  return { selected, skipped, capped };
}

function reminderText(userData) {
  const lang = langFromUser(userData);
  return {
    lang,
    title: t("push_signup_reminder_title", lang),
    body: t("push_signup_reminder_body", lang),
  };
}

/** Janela da consulta: idade verificada entre 30 dias e 24h atrás. */
function queryWindow(nowMs) {
  return {
    fromMs: nowMs - MAX_ACCOUNT_AGE_MS,
    toMs: nowMs - FIRST_DELAY_MS,
  };
}

module.exports = {
  MAX_REMINDERS,
  FIRST_DELAY_MS,
  SECOND_GAP_MS,
  MAX_ACCOUNT_AGE_MS,
  LOCAL_START_HOUR,
  LOCAL_END_HOUR,
  BATCH_LIMIT,
  SCAN_LIMIT,
  estimateTimeZone,
  localHour,
  isWithinLocalWindow,
  evaluate,
  selectBatch,
  reminderText,
  queryWindow,
  toMillis,
};
