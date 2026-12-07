import { mkdtempSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { tmpdir } from "node:os";
import { describe, expect, it } from "vitest";
import type { Update } from "grammy/types";
import { type BotDeps, createBot, fmtAge, fmtDate, fmtSize, levenshtein, parseGetArgs, pool, similar } from "../src/bot.js";
import { ArchiveTooBigError, AuthError, NetworkError, NotFoundError, RateLimitError, TooBigError } from "../src/errors.js";
import type { Build, BuildService, FindResult, Platform } from "../src/github.js";
import type { Source } from "../src/config.js";
import { config, repoSrc, studioSrc } from "./helpers.js";

const botInfo = {
  id: 1, is_bot: true, first_name: "Test", username: "test_bot",
  can_join_groups: true, can_read_all_group_messages: false, supports_inline_queries: false,
  can_connect_to_business: false, has_main_web_app: false,
} as const;

const mkBuild = (src: Source, project: string, platform: Platform, branch: string): Build => ({
  source: src, project, platform, branch, sha: "abcdef0123456789", runNumber: 7,
  runUrl: "https://github.com/me/studio/actions/runs/7",
  createdAt: new Date(Date.now() - 2 * 3600_000).toISOString(),
  artifact: { id: 1, name: `${project}-${platform}`, size: 24_536_000, expired: false, url: "u", createdAt: "" },
});

/** Подмена GitHub: без интернета. */
function fakeBuilds(over: Partial<BuildService> = {}) {
  const log = { find: [] as any[], disposed: 0, downloaded: 0 };
  const svc: BuildService = {
    async listProjects(src) {
      return src.kind === "repo" ? [src.name] : ["pk-panel", "chistka-pk"];
    },
    async find(src, project, platforms, branch): Promise<FindResult> {
      log.find.push({ src: src.name, project, platforms, branch });
      const br = branch ?? src.branch ?? (src.kind === "studio" ? project : "main");
      const builds: FindResult["builds"] = {};
      for (const p of platforms) if (!(project === "chistka-pk" && p === "ipa")) builds[p] = mkBuild(src, project, p, br);
      return { branch: br, builds };
    },
    async download(b) {
      log.downloaded++;
      const dir = mkdtempSync(join(tmpdir(), "zs-test-"));
      const path = join(dir, `${b.project}.${b.platform}`);
      writeFileSync(path, "x");
      return { path, name: `${b.project}.${b.platform}`, size: 24_536_000, dispose: async () => { log.disposed++; } };
    },
    ...over,
  };
  return { svc, log };
}

function setup(over: Partial<BuildService> = {}, cfg = config, extra: Partial<BotDeps> = {}) {
  const { svc, log } = fakeBuilds(over);
  const bot = createBot(cfg, { builds: svc, botInfo: botInfo as never, ...extra });
  const calls: { method: string; payload: any }[] = [];
  bot.api.config.use(async (_prev, method, payload) => {
    calls.push({ method, payload });
    return { ok: true, result: method === "sendMessage" ? { message_id: 100 } : true } as never;
  });
  const texts = () => calls.filter((c) => c.method === "sendMessage" || c.method === "editMessageText").map((c) => c.payload.text as string);
  const last = () => calls.filter((c) => c.method === "editMessageText" || c.method === "sendMessage").at(-1)!.payload;
  return { bot, calls, log, texts, last };
}

const chat = { id: 42, type: "private" as const, first_name: "Дамир" };
const owner = { id: 42, is_bot: false, first_name: "Дамир" };
let uid = 1;
const message = (text: string, from = owner): Update => ({
  update_id: uid++,
  message: {
    message_id: 1, date: 0, chat, from, text,
    ...(text.startsWith("/") ? { entities: [{ type: "bot_command", offset: 0, length: text.split(" ")[0].length }] } : {}),
  },
});
const press = (data: string, from = owner): Update => ({
  update_id: uid++,
  callback_query: { id: "c1", from, chat_instance: "x", data, message: { message_id: 5, date: 0, chat, text: "x" } },
});

describe("доступ", () => {
  it("чужой id: тишина на сообщения и кнопки, API не вызывается", async () => {
    const { bot, calls, log } = setup();
    const stranger = { id: 99, is_bot: false, first_name: "Чужой" };
    for (const t of ["/start", "/list", "/get pk-panel", "/sources", "привет"]) await bot.handleUpdate(message(t, stranger));
    await bot.handleUpdate(press("g:0:pk-panel:a", stranger));
    expect(calls).toEqual([]);
    expect(log.find).toEqual([]);
  });
});

describe("личный чат, даты, пул, ошибки", () => {
  it("владелец в группе: тишина (сообщение и кнопка)", async () => {
    const { bot, calls, log } = setup();
    const group = { id: -100, type: "group" as const, title: "Г" };
    await bot.handleUpdate({ update_id: uid++, message: { message_id: 1, date: 0, chat: group, from: owner, text: "/list", entities: [{ type: "bot_command", offset: 0, length: 5 }] } });
    await bot.handleUpdate({ update_id: uid++, callback_query: { id: "c", from: owner, chat_instance: "x", data: "g:0:pk-panel:a", message: { message_id: 5, date: 0, chat: group, text: "x" } } });
    await bot.handleUpdate({ update_id: uid++, callback_query: { id: "c", from: owner, chat_instance: "x", data: "g:0:pk-panel:a" } });
    expect(calls).toEqual([]);
    expect(log.find).toEqual([]);
  });

  it("пустая и невалидная дата → «—»", () => {
    expect(fmtAge("")).toBe("—");
    expect(fmtAge("не дата")).toBe("—");
    expect(fmtDate("")).toBe("—");
    expect(fmtDate("abc")).toBe("—");
  });

  it("пул: не больше 3 одновременно", async () => {
    const run = pool(3);
    let active = 0, max = 0;
    await Promise.all(Array.from({ length: 10 }, () => run(async () => {
      max = Math.max(max, ++active);
      await new Promise((r) => setTimeout(r, 5));
      active--;
    })));
    expect(max).toBe(3);
  });

  it("/list: find идёт не более чем по 3 параллельно", async () => {
    let active = 0, max = 0;
    const { bot } = setup({
      async listProjects() { return Array.from({ length: 8 }, (_, i) => `p${i}`); },
      async find(src, project, platforms): Promise<FindResult> {
        max = Math.max(max, ++active);
        await new Promise((r) => setTimeout(r, 5));
        active--;
        return { branch: "b", builds: { apk: mkBuild(src, project, platforms[0], "b") } };
      },
    });
    await bot.handleUpdate(message("/list"));
    expect(max).toBeLessThanOrEqual(3);
    expect(max).toBeGreaterThan(0);
  });

  it("RateLimit и слишком большой архив — свои тексты", async () => {
    const a = setup({ async find() { throw new RateLimitError(); } });
    await a.bot.handleUpdate(message("/get pk-panel"));
    expect(a.last().text).toBe("⏳ GitHub временно ограничил запросы. Попробуй через несколько минут.");
    const b = setup({ async download() { throw new ArchiveTooBigError(600e6, "https://github.com/x/runs/1"); } });
    await b.bot.handleUpdate(message("/get pk-panel"));
    expect(b.last().text).toContain("Архив слишком большой");
    expect(b.last().text).not.toContain("Файл");
  });
});

describe("команды", () => {
  it("/start и /help — подсказка", async () => {
    for (const cmd of ["/start", "/help"]) {
      const { bot, calls } = setup();
      await bot.handleUpdate(message(cmd));
      expect(calls[0].payload.text).toContain("Загрузчик сборок");
      expect(calls[0].payload.text).toContain("/get <code>проект</code> ios");
      expect(calls[0].payload.parse_mode).toBe("HTML");
    }
  });

  it("/sources: токен только последние 4, пусто — подсказка", async () => {
    const { bot, calls } = setup();
    await bot.handleUpdate(message("/sources"));
    const t = calls[0].payload.text as string;
    expect(t).toContain("<b>studio</b> — студия, много проектов");
    expect(t).toContain("<code>me/game</code>, ветка: main");
    expect(t).toContain("<code>…1234</code>");
    expect(t).not.toContain("SECRETSECRET");
    expect(t).not.toContain("ABCDEFGHIJKLMNOP");
    const e = setup({}, { ...config, sources: [] });
    await e.bot.handleUpdate(message("/sources"));
    expect(e.calls[0].payload.text).toContain("Источников нет");
  });

  it("/list: статус, группы, ✅/—, кнопки по 2 в ряд", async () => {
    const { bot, calls, last } = setup();
    await bot.handleUpdate(message("/list"));
    expect(calls[0].payload.text).toBe("⏳ Смотрю сборки…");
    const p = last();
    expect(p.text).toContain("📂 <b>studio</b>");
    expect(p.text).toContain("• <b>pk-panel</b> — APK ✅ · IPA ✅ · 2 ч назад");
    expect(p.text).toContain("• <b>chistka-pk</b> — APK ✅ · IPA — ·");
    expect(p.text).toContain("📂 <b>game</b>");
    const kb = p.reply_markup.inline_keyboard;
    expect(kb[0].map((b: any) => b.callback_data)).toEqual(["g:0:pk-panel:a", "g:0:pk-panel:i"]);
    expect(kb[0][0].text).toBe("📱 pk-panel");
    expect(kb[0][1].text).toBe("🍏 pk-panel iOS");
    const all = kb.flat().map((b: any) => b.callback_data as string);
    expect(all).toContain("g:1::a");
    expect(all.every((d: string) => Buffer.byteLength(d) <= 64)).toBe(true);
  });

  it("/list: нет проектов; нет сборок; ошибка источника", async () => {
    const empty = setup({ listProjects: async () => [] });
    await empty.bot.handleUpdate(message("/list"));
    expect(empty.last().text).toBe("Проектов пока нет.");

    const none = setup({ find: async (_s, _p, _pl, _b) => ({ branch: "x", builds: {} }) });
    await none.bot.handleUpdate(message("/list"));
    expect(none.last().text).toBe("📂 <b>studio</b>\n<i>Ещё 2 без сборок</i>\n\n📂 <b>game</b>\n<i>Ещё 1 без сборок</i>");
    expect(none.last().reply_markup).toBeUndefined();

    const bad = setup({ listProjects: async (s) => { if (s.kind === "studio") throw new AuthError(401, s.name); return [s.name]; } });
    await bad.bot.handleUpdate(message("/list"));
    expect(bad.last().text).toContain("🔑 Токен источника «studio»");
    expect(bad.last().text).toContain("📂 <b>game</b>");
  });

  it("неизвестный текст и команда", async () => {
    const { bot, calls } = setup();
    await bot.handleUpdate(message("привет"));
    await bot.handleUpdate(message("/abracadabra"));
    expect(calls[0].payload.text).toBe("Не понял. Доступно: /list, /get, /sources, /help");
    expect(calls[1].payload.text).toBe("Не понял. Доступно: /list, /get, /sources, /help");
  });
});

describe("/get", () => {
  it("без аргумента — подсказка", async () => {
    const { bot, calls } = setup();
    await bot.handleUpdate(message("/get"));
    expect(calls[0].payload.text).toContain("<code>/get проект</code>");
  });

  it("присылает APK с подписью, чистит статус и временный файл", async () => {
    const { bot, calls, log, texts } = setup();
    await bot.handleUpdate(message("/get PK-Panel"));
    expect(texts()[0]).toBe("⏳ Ищу сборку…");
    expect(texts()).toContain("⏳ Скачиваю 23,4 МБ…");
    const caption = calls.find((c) => c.method === "sendDocument")!.payload.caption as string;
    expect(caption).toContain("📱 <b>pk-panel</b> · pk-panel");
    expect(caption).toContain("Версия: <code>abcdef0</code>");
    expect(caption).toMatch(/Собрано: \d{2}\.\d{2}\.\d{4} \d{2}:\d{2}/);
    expect(caption).toContain("Размер: 23,4 МБ");
    expect(calls.some((c) => c.method === "deleteMessage")).toBe(true);
    expect(log.disposed).toBe(1);
    expect(log.find[0]).toMatchObject({ platforms: ["apk"], branch: undefined });
  });

  it("ios и ветка: IPA из ветки main", async () => {
    const { bot, calls, log } = setup();
    await bot.handleUpdate(message("/get pk-panel ios main"));
    expect(log.find[0]).toMatchObject({ project: "pk-panel", platforms: ["ipa"], branch: "main" });
    const caption = calls.find((c) => c.method === "sendDocument")!.payload.caption as string;
    expect(caption).toContain("🍏 <b>pk-panel</b> · main");
  });

  it("repo-источник по имени и «источник/проект»", async () => {
    const a = setup();
    await a.bot.handleUpdate(message("/get game"));
    expect(a.log.find[0]).toMatchObject({ src: "game", project: "game" });
    const b = setup();
    await b.bot.handleUpdate(message("/get studio/chistka-pk"));
    expect(b.log.find[0]).toMatchObject({ src: "studio", project: "chistka-pk" });
  });

  it("проект с одинаковым именем в двух источниках — первый", async () => {
    const cfg = { ...config, sources: [studioSrc, { ...repoSrc, name: "pk-panel" }] };
    const { bot, log } = setup({}, cfg);
    await bot.handleUpdate(message("/get pk-panel"));
    expect(log.find[0].src).toBe("studio");
  });

  it("проект не найден: похожие", async () => {
    const { bot, last, log } = setup();
    await bot.handleUpdate(message("/get pk-pane"));
    expect(last().text).toBe("🤷 Проект «pk-pane» не найден. Похожие: <code>pk-panel</code>. Весь список — /list");
    expect(log.find).toEqual([]);
    const x = setup();
    await x.bot.handleUpdate(message("/get <zzzzzzzz>"));
    expect(x.last().text).toBe("🤷 Проект «&lt;zzzzzzzz&gt;» не найден. Весь список — /list");
  });

  it("нет/истёк: текст и кнопка Actions", async () => {
    const url = "https://github.com/me/studio/actions";
    const { bot, last, log } = setup({ download: async () => { throw new NotFoundError(url); } });
    await bot.handleUpdate(message("/get chistka-pk"));
    expect(last().text).toContain("😕 Для <b>chistka-pk</b> (chistka-pk) нет доступного APK");
    expect(last().reply_markup.inline_keyboard[0][0]).toMatchObject({ text: "🔎 Открыть Actions", url });
    expect(log.disposed).toBe(0);
  });

  it("нет IPA — find вернул пусто", async () => {
    const { bot, last } = setup();
    await bot.handleUpdate(message("/get chistka-pk ios"));
    expect(last().text).toContain("нет доступного IPA");
    expect(last().reply_markup.inline_keyboard[0][0].url).toBe("https://github.com/me/studio/actions");
  });

  it(">50 МБ: ссылка на страницу сборки", async () => {
    const { bot, last } = setup({ download: async () => { throw new TooBigError(60 * 1048576, "https://github.com/me/studio/actions/runs/7"); } });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(last().text).toBe("📦 Файл 60,0 МБ — больше лимита Telegram (50 МБ). Скачай со страницы сборки.\nЧтобы получать файлы до 1 ГБ — запусти windows\\big-files.cmd");
    expect(last().reply_markup.inline_keyboard[0][0]).toMatchObject({ text: "🔗 Страница сборки", url: "https://github.com/me/studio/actions/runs/7" });
  });

  it("401/403/404: текст без токена", async () => {
    const { bot, last } = setup({ find: async (s) => { throw new AuthError(401, s.name); } });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(last().text).toContain("🔑 Токен источника «studio» не подходит или нет доступа к <code>me/studio</code>");
    expect(last().text).not.toContain(studioSrc.token);
  });

  it("сеть", async () => {
    const { bot, last } = setup({ find: async () => { throw new NetworkError(); } });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(last().text).toBe("📡 Нет связи с GitHub. Попробуй ещё раз через минуту.");
  });

  it("непредвиденная ошибка: токен не попадает в чат", async () => {
    const { bot, last } = setup({ find: async () => { throw new Error(`boom ${studioSrc.token}`); } });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(last().text).not.toContain("SECRETSECRET");
  });
});

describe("кнопки", () => {
  it("📱 из /list присылает APK", async () => {
    const { bot, calls, log } = setup();
    await bot.handleUpdate(press("g:0:pk-panel:a"));
    expect(calls[0].method).toBe("answerCallbackQuery");
    expect(calls[0].payload.text).toBeUndefined();
    expect(log.find[0]).toMatchObject({ src: "studio", project: "pk-panel", platforms: ["apk"] });
    expect(calls.some((c) => c.method === "sendDocument")).toBe(true);
  });

  it("🍏 iOS и repo-источник", async () => {
    const a = setup();
    await a.bot.handleUpdate(press("g:0:pk-panel:i"));
    expect(a.log.find[0].platforms).toEqual(["ipa"]);
    const b = setup();
    await b.bot.handleUpdate(press("g:1::a"));
    expect(b.log.find[0]).toMatchObject({ src: "game", project: "game" });
  });

  it("неизвестная кнопка не падает", async () => {
    const { bot, calls } = setup();
    await bot.handleUpdate(press("g:9:x:a"));
    await bot.handleUpdate(press("мусор"));
    expect(calls.every((c) => c.method === "answerCallbackQuery")).toBe(true);
  });
});

describe("вспомогательное", () => {
  it("parseGetArgs", () => {
    expect(parseGetArgs("proj")).toEqual({ words: ["proj"], platform: "apk" });
    expect(parseGetArgs("proj IOS main")).toEqual({ words: ["proj", "main"], platform: "ipa" });
  });
  it("похожие имена", () => {
    expect(similar("pk", ["pk-panel", "game", "chistka-pk"])).toEqual(["pk-panel", "chistka-pk"]);
    expect(similar("gaem", ["game", "xxxxxxxx"])).toEqual(["game"]);
    expect(levenshtein("kitten", "sitting")).toBe(3);
  });
  it("размер и возраст", () => {
    expect(fmtSize(24_536_000)).toBe("23,4 МБ");
    const now = new Date("2026-05-16T12:00:00Z");
    expect(fmtAge("2026-05-16T11:59:50Z", now)).toBe("только что");
    expect(fmtAge("2026-05-16T11:55:00Z", now)).toBe("5 мин назад");
    expect(fmtAge("2026-05-16T10:00:00Z", now)).toBe("2 ч назад");
    expect(fmtAge("2026-05-13T12:00:00Z", now)).toBe("3 дн назад");
  });
});

describe("/list: проекты без сборок скрыты", () => {
  const onlyChistka = (): Partial<BuildService> => ({
    async find(src, project, platforms): Promise<FindResult> {
      const builds: FindResult["builds"] = {};
      if (project === "chistka-pk" && platforms.includes("apk")) builds.apk = mkBuild(src, project, "apk", project);
      return { branch: project, builds };
    },
  });
  it("без сборок не показываем, в конце «Ещё N без сборок»", async () => {
    const { bot, last } = setup(onlyChistka());
    await bot.handleUpdate(message("/list"));
    const t = last().text as string;
    expect(t).toContain("chistka-pk");
    expect(t).not.toContain("pk-panel");
    expect(t).toContain("📂 <b>studio</b>\n• <b>chistka-pk</b>");
    expect(t).toContain("<i>Ещё 1 без сборок</i>");
    expect(last().reply_markup.inline_keyboard.flat()).toHaveLength(1);
  });
  it("N=0 — строки нет; источник совсем пустой — «Сборок нет»", async () => {
    const full = setup();
    await full.bot.handleUpdate(message("/list"));
    expect(full.last().text).not.toContain("Ещё");
    const emptySrc = setup({ listProjects: async (s) => (s.kind === "repo" ? [] : ["pk-panel"]) });
    await emptySrc.bot.handleUpdate(message("/list"));
    expect(emptySrc.last().text).toContain("📂 <b>game</b>\n<i>Сборок нет</i>");
  });
});

describe("большие файлы", () => {
  const MB = 1048576;
  const withBig = (size: number, over: Partial<BuildService> = {}) => ({
    async download(b: Build) {
      const dir = mkdtempSync(join(tmpdir(), "zs-test-"));
      const path = join(dir, "big.apk");
      writeFileSync(path, "x");
      return { path, name: "big.apk", size, dispose: async () => {} };
    },
    ...over,
  });
  const bigCfg = { ...config, apiId: 12345, apiHash: "0123456789abcdef0123456789abcdef" };
  const hint = "Чтобы получать файлы до 1 ГБ — запусти windows\\big-files.cmd";

  it("≤50 МБ → grammY, MTProto не трогаем", async () => {
    const sent: unknown[] = [];
    const { bot, calls } = setup(withBig(49 * MB), bigCfg, { bigSender: async (...a) => { sent.push(a); } });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(calls.some((c) => c.method === "sendDocument")).toBe(true);
    expect(sent).toHaveLength(0);
  });

  it(">50 МБ с apiId → через MTProto, подпись HTML, получатель — владелец", async () => {
    const sent: any[] = [];
    const { bot, calls, texts } = setup(withBig(52.9 * MB), bigCfg, { bigSender: async (...a) => { sent.push(a); } });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(calls.some((c) => c.method === "sendDocument")).toBe(false);
    expect(sent).toHaveLength(1);
    expect(sent[0][1]).toContain("📱 <b>pk-panel</b>");
    expect(sent[0][1]).toContain("Размер: 52,9 МБ");
    expect(sent[0][2]).toBe(42);
    expect(texts()).toContain("⏳ Отправляю большой файл 52,9 МБ…");
    expect(calls.some((c) => c.method === "deleteMessage")).toBe(true);
  });

  it("ошибка MTProto → ссылка на страницу сборки, бот жив, секрета нет", async () => {
    const { bot, last } = setup(withBig(60 * MB), bigCfg, { bigSender: async () => { throw new Error("boom 0123456789abcdef0123456789abcdef"); } });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(last().text).toBe("😕 Не удалось отправить большой файл. Скачай со страницы сборки.");
    expect(last().reply_markup.inline_keyboard[0][0]).toMatchObject({ text: "🔗 Страница сборки", url: "https://github.com/me/studio/actions/runs/7" });
  });

  it("большая отправка занята → «Уже отправляю», второй вызов не стартует", async () => {
    let release!: () => void;
    let n = 0;
    const gate = new Promise<void>((r) => { release = r; });
    const { bot, texts } = setup(withBig(60 * MB), bigCfg, { bigSender: async () => { n++; await gate; } });
    const first = bot.handleUpdate(message("/get pk-panel"));
    await new Promise((r) => setTimeout(r, 20));
    await bot.handleUpdate(message("/get pk-panel"));
    expect(texts()).toContain("⏳ Уже отправляю большой файл, подожди.");
    expect(n).toBe(1);
    release();
    await first;
  });

  it("большая отправка зависла → таймаут, ссылка на страницу сборки", async () => {
    const { bot, last } = setup(withBig(60 * MB), bigCfg, { bigSender: () => new Promise<void>(() => {}), bigSendTimeoutMs: 30 });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(last().text).toBe("😕 Не удалось отправить большой файл. Скачай со страницы сборки.");
  });

  it(">50 МБ без apiId → ссылка и подсказка", async () => {
    const { bot, last } = setup(withBig(55 * MB));
    await bot.handleUpdate(message("/get pk-panel"));
    expect(last().text).toBe(`📦 Файл 55,0 МБ — больше лимита Telegram (50 МБ). Скачай со страницы сборки.\n${hint}`);
    expect(last().reply_markup.inline_keyboard[0][0].url).toBe("https://github.com/me/studio/actions/runs/7");
  });

  it("без apiId zip-артефакт >60 МБ — отказ до скачивания", async () => {
    const find = async (src: Source, project: string): Promise<FindResult> => {
      const b = mkBuild(src, project, "apk", project);
      b.artifact.size = 100 * MB;
      return { branch: project, builds: { apk: b } };
    };
    const { bot, last, log } = setup({ find });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(log.downloaded).toBe(0);
    expect(last().text).toContain(hint);
  });

  it(">1 ГБ → ссылка, лимит 1 ГБ, MTProto не зовём", async () => {
    const sent: unknown[] = [];
    const { bot, last } = setup(withBig(1100 * MB), bigCfg, { bigSender: async (...a) => { sent.push(a); } });
    await bot.handleUpdate(message("/get pk-panel"));
    expect(sent).toHaveLength(0);
    expect(last().text).toBe("📦 Файл 1100,0 МБ — больше лимита 1 ГБ. Скачай со страницы сборки.");
  });
});
