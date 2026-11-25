const test = require("node:test");
const assert = require("node:assert");
const L = require("./signup_reminder_logic");

const H = 60 * 60 * 1000;
const D = 24 * H;
// 2026-11-24 15:00 UTC = 10:00 Toronto, 12:00 São Paulo, 15:00 Lisboa.
const NOW = Date.UTC(2026, 10, 24, 15, 0, 0);

const base = (over = {}) => ({
  ageVerificationStatus: "verified",
  hasPush: true,
  appLanguageCode: "pt-BR",
  ...over,
});
const auth = (ageMs, over = {}) => ({ exists: true, disabled: false, createdAtMs: NOW - ageMs, ...over });

test("1º lembrete só após 24h; conta até 30 dias", () => {
  assert.strictEqual(L.evaluate(base(), auth(23 * H), NOW).reason, "too_new");
  assert.strictEqual(L.evaluate(base(), auth(25 * H), NOW).ok, true);
  assert.strictEqual(L.evaluate(base(), auth(30 * D + H), NOW).reason, "too_old");
  assert.strictEqual(L.evaluate(base(), auth(29 * D), NOW).ok, true);
});

test("2º lembrete ≥ 72h depois do 1º; máximo 2", () => {
  const one = (lastAgo) => base({ signupReminderCount: 1, signupReminderLastAt: NOW - lastAgo });
  assert.strictEqual(L.evaluate(one(71 * H), auth(5 * D), NOW).reason, "gap");
  assert.strictEqual(L.evaluate(one(73 * H), auth(5 * D), NOW).ok, true);
  assert.strictEqual(L.evaluate(base({ signupReminderCount: 2 }), auth(10 * D), NOW).reason, "max_reached");
  // Timestamp do Firestore (toMillis) também vale.
  const ts = { toMillis: () => NOW - 10 * H };
  assert.strictEqual(L.evaluate(base({ signupReminderCount: 1, signupReminderLastAt: ts }), auth(5 * D), NOW).reason, "gap");
});

test("filtros: perfil completo, idade, token, opt-out, ban/exclusão, auth", () => {
  const a = auth(2 * D);
  assert.strictEqual(L.evaluate(base({ profileComplete: true }), a, NOW).reason, "profile_complete");
  assert.strictEqual(L.evaluate(base({ ageVerificationStatus: "" }), a, NOW).reason, "age_unverified");
  assert.strictEqual(L.evaluate(base({ hasPush: false }), a, NOW).reason, "no_token");
  assert.strictEqual(L.evaluate(base({ hasPush: undefined, fcmToken: "tok" }), a, NOW).ok, true);
  assert.strictEqual(L.evaluate(base({ notifEnabled: false }), a, NOW).reason, "notif_disabled");
  assert.strictEqual(L.evaluate(base({ isBanned: true }), a, NOW).reason, "banned_or_deleted");
  assert.strictEqual(L.evaluate(base({ accountDeleted: true }), a, NOW).reason, "banned_or_deleted");
  assert.strictEqual(L.evaluate(base({ moderation: { status: "banned" } }), a, NOW).reason, "banned_or_deleted");
  assert.strictEqual(L.evaluate(base(), auth(2 * D, { disabled: true }), NOW).reason, "auth_disabled");
  assert.strictEqual(L.evaluate(base(), { exists: false }, NOW).reason, "auth_missing");
  assert.strictEqual(L.evaluate(null, a, NOW).reason, "missing_user");
  // Sem Auth: usa ageVerifiedAt.
  assert.strictEqual(L.evaluate(base({ ageVerifiedAt: NOW - 2 * D }), {}, NOW).ok, true);
  assert.strictEqual(L.evaluate(base(), {}, NOW).reason, "no_created_at");
});

test("fuso: salvo > país > idioma > Toronto; janela 10h–20h", () => {
  assert.strictEqual(L.estimateTimeZone({ timeZone: "Europe/Paris", homeCountryCode: "br" }), "Europe/Paris");
  assert.strictEqual(L.estimateTimeZone({ timeZone: "Nope/Zone", homeCountryCode: "br" }), "America/Sao_Paulo");
  assert.strictEqual(L.estimateTimeZone({ homeCountryCode: "CA", appLanguageCode: "pt-BR" }), "America/Toronto");
  assert.strictEqual(L.estimateTimeZone({ appLanguageCode: "pt-PT" }), "Europe/Lisbon");
  assert.strictEqual(L.estimateTimeZone({ appLanguageCode: "pt-BR" }), "America/Sao_Paulo");
  assert.strictEqual(L.estimateTimeZone({ appLanguageCode: "fr" }), "America/Toronto");
  assert.strictEqual(L.estimateTimeZone({}), "America/Sao_Paulo"); // sem idioma = pt-BR
  assert.strictEqual(L.localHour(NOW, "America/Toronto"), 10);
  assert.strictEqual(L.isWithinLocalWindow(NOW, "America/Toronto"), true);
  const night = Date.UTC(2026, 10, 24, 3, 0, 0); // 22:00 Toronto, 00:00 SP
  assert.strictEqual(L.isWithinLocalWindow(night, "America/Toronto"), false);
  assert.strictEqual(L.evaluate(base({ homeCountryCode: "ca" }), auth(2 * D, { createdAtMs: night - 2 * D }), night).reason, "outside_hours");
  const at20 = Date.UTC(2026, 10, 25, 1, 0, 0); // 20:00 Toronto -> fora
  assert.strictEqual(L.isWithinLocalWindow(at20, "America/Toronto"), false);
  const at1959 = at20 - 60 * 1000;
  assert.strictEqual(L.isWithinLocalWindow(at1959, "America/Toronto"), true);
});

test("texto nos 5 idiomas (pt-PT próprio) e fallback", () => {
  assert.deepStrictEqual(
    [L.reminderText({ appLanguageCode: "pt-BR" }).title, L.reminderText({ appLanguageCode: "pt-BR" }).body],
    ["Falta pouco!", "Complete seu perfil (foto, bio e interesses) para conversar no privado e aparecer para outras pessoas."]);
  assert.deepStrictEqual(
    [L.reminderText({ appLanguageCode: "pt_PT" }).title, L.reminderText({ appLanguageCode: "pt_PT" }).body],
    ["Está quase!", "Conclua o seu perfil (foto, bio e interesses) para conversar no privado e aparecer às outras pessoas."]);
  assert.strictEqual(L.reminderText({ appLanguageCode: "en" }).title, "Almost there!");
  assert.strictEqual(L.reminderText({ appLanguageCode: "es" }).body, "Completa tu perfil (foto, bio e intereses) para chatear en privado y aparecer ante otras personas.");
  assert.strictEqual(L.reminderText({ appLanguageCode: "fr" }).title, "Vous y êtes presque !");
  assert.strictEqual(L.reminderText({}).title, "Falta pouco!");
  assert.strictEqual(L.reminderText({ appLanguageCode: "de" }).title, "Almost there!");
});

test("lote: limite por execução, contagem de motivos e janela de consulta", () => {
  const cands = [];
  for (let i = 0; i < 5; i++) cands.push({ uid: "ok" + i, data: base({ homeCountryCode: "ca" }), auth: auth(2 * D) });
  cands.push({ uid: "done", data: base({ profileComplete: true }), auth: auth(2 * D) });
  cands.push({ uid: "notok", data: base({ hasPush: false }), auth: auth(2 * D) });
  const r = L.selectBatch(cands, NOW, 3);
  assert.deepStrictEqual(r.selected, ["ok0", "ok1", "ok2"]);
  assert.strictEqual(r.capped, 2);
  assert.deepStrictEqual(r.skipped, { profile_complete: 1, no_token: 1 });
  assert.strictEqual(L.BATCH_LIMIT, 200);
  const w = L.queryWindow(NOW);
  assert.strictEqual(w.toMs, NOW - D);
  assert.strictEqual(w.fromMs, NOW - 30 * D);
});
