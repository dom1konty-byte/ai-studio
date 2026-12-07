import { Bot, type BotConfig, type Context, InlineKeyboard, InputFile } from "grammy";
import type { Config, Source } from "./config.js";
import { ArchiveTooBigError, AuthError, NetworkError, NotFoundError, RateLimitError, TooBigError } from "./errors.js";
import {
  actionsUrl, GitHubBuilds, SMALL_ZIP_LIMIT, type Build, type BuildService, type Platform,
} from "./github.js";
import { createMtprotoSender, type BigSender } from "./mtproto.js";
import { errText, maskToken, registerSecrets } from "./redact.js";
import { MAX_FILE, TG_LIMIT } from "./unzip.js";

export const COMMANDS = [
  { command: "list", description: "Проекты и свежие сборки" },
  { command: "get", description: "Прислать APK/IPA: /get проект [ios] [ветка]" },
  { command: "sources", description: "Источники сборок" },
  { command: "help", description: "Подсказка" },
];

export interface BotDeps {
  builds?: BuildService;
  botInfo?: BotConfig<Context>["botInfo"];
  /** Отправка файлов больше 50 МБ (MTProto). По умолчанию — из apiId/apiHash в config.json. */
  bigSender?: BigSender;
  /** Таймаут большой отправки, мс (по умолчанию 30 минут). */
  bigSendTimeoutMs?: number;
}

const BIG_HINT = "\nЧтобы получать файлы до 1 ГБ — запусти windows\\big-files.cmd";

// ---------- форматирование ----------

export const esc = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");

export function fmtSize(bytes: number): string {
  return (bytes / 1048576).toFixed(1).replace(".", ",") + " МБ";
}

export function fmtAge(iso: string, now = new Date()): string {
  if (!iso || Number.isNaN(new Date(iso).getTime())) return "—";
  const min = Math.max(0, Math.floor((now.getTime() - new Date(iso).getTime()) / 60000));
  if (min < 1) return "только что";
  if (min < 60) return `${min} мин назад`;
  if (min < 60 * 24) return `${Math.floor(min / 60)} ч назад`;
  return `${Math.floor(min / 1440)} дн назад`;
}

export function fmtDate(iso: string): string {
  const d = new Date(iso);
  if (!iso || Number.isNaN(d.getTime())) return "—";
  const p = (n: number) => String(n).padStart(2, "0");
  return `${p(d.getDate())}.${p(d.getMonth() + 1)}.${d.getFullYear()} ${p(d.getHours())}:${p(d.getMinutes())}`;
}

export function levenshtein(a: string, b: string): number {
  let prev = Array.from({ length: b.length + 1 }, (_, i) => i);
  for (let i = 1; i <= a.length; i++) {
    const cur = [i];
    for (let j = 1; j <= b.length; j++) {
      cur[j] = Math.min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (a[i - 1] === b[j - 1] ? 0 : 1));
    }
    prev = cur;
  }
  return prev[b.length];
}

export function similar(input: string, names: string[]): string[] {
  const q = input.toLowerCase();
  const seen = new Set<string>();
  return names
    .filter((n) => {
      const l = n.toLowerCase();
      if (seen.has(l)) return false;
      seen.add(l);
      return l.includes(q) || q.includes(l) || levenshtein(l, q) <= 2;
    })
    .slice(0, 3);
}

const HELP = `📦 <b>Загрузчик сборок</b>
Присылаю APK и IPA из сборок на GitHub.

/list — проекты и свежие сборки
/get <code>проект</code> — прислать APK
/get <code>проект</code> ios — прислать IPA
/get <code>проект</code> main — выпущенная версия (по умолчанию свежая ветка проекта)
/sources — источники`;

const UNKNOWN = "Не понял. Доступно: /list, /get, /sources, /help";

/** Простой пул: не больше n задач одновременно. */
export function pool(n: number) {
  let active = 0;
  const queue: (() => void)[] = [];
  const next = () => {
    if (active < n && queue.length) {
      active++;
      queue.shift()!();
    }
  };
  return <T>(task: () => Promise<T>): Promise<T> =>
    new Promise<T>((resolve, reject) => {
      queue.push(() => task().then(resolve, reject).finally(() => { active--; next(); }));
      next();
    });
}

// ---------- разбор /get ----------

interface Entry { src: Source; srcIdx: number; project: string }

export interface GetArgs { words: string[]; platform: Platform; branch?: string }

/** «проект [ios|ipa|apk] [ветка]» → слова проекта, платформа, ветка. */
export function parseGetArgs(text: string): GetArgs {
  const tokens = text.trim().split(/\s+/).filter(Boolean);
  let platform: Platform = "apk";
  const rest: string[] = [];
  for (const t of tokens) {
    const l = t.toLowerCase();
    if (rest.length && (l === "ios" || l === "ipa")) platform = "ipa";
    else if (rest.length && l === "apk") platform = "apk";
    else rest.push(t);
  }
  return { words: rest, platform };
}

// ---------- бот ----------

export function createBot(config: Config, deps: BotDeps = {}) {
  registerSecrets([config.botToken, config.apiHash ?? "", config.mtprotoSession ?? "", ...config.sources.map((s) => s.token)]);
  const sender = deps.bigSender ?? createMtprotoSender(config);
  const bigTimeout = deps.bigSendTimeoutMs ?? 30 * 60 * 1000;
  let bigBusy = false;
  const builds = deps.builds ?? new GitHubBuilds();
  const bot = new Bot(config.botToken, deps.botInfo ? { botInfo: deps.botInfo } : undefined);
  const html = { parse_mode: "HTML" as const, link_preview_options: { is_disabled: true } };

  // Чужим — тишина (и сообщения, и кнопки).
  // Только владелец и только личный чат (в группе — тоже тишина).
  bot.use((ctx, next) => {
    if (ctx.from?.id !== config.ownerId) return;
    const type = ctx.callbackQuery ? ctx.callbackQuery.message?.chat.type : ctx.chat?.type;
    return type === "private" ? next() : undefined;
  });

  // Не больше 3 запросов к GitHub одновременно (/list).
  const limit = pool(3);

  const listAll = async (): Promise<{ entries: Entry[]; error?: unknown }> => {
    const entries: Entry[] = [];
    let error: unknown;
    await Promise.all(
      config.sources.map(async (src, srcIdx) => {
        try {
          for (const project of await builds.listProjects(src)) entries.push({ src, srcIdx, project });
        } catch (e) {
          error ??= e;
        }
      }),
    );
    entries.sort((a, b) => a.srcIdx - b.srcIdx);
    return { entries, error };
  };

  const errorReply = (e: unknown, ctx: { src?: Source; project?: string; branch?: string; platform?: Platform }) => {
    const kb = new InlineKeyboard();
    if (e instanceof ArchiveTooBigError) {
      kb.url("🔗 Страница сборки", e.url || (ctx.src ? actionsUrl(ctx.src) : "https://github.com"));
      return { text: "📦 Архив слишком большой, распаковывать не буду. Скачай со страницы сборки.", kb };
    }
    if (e instanceof RateLimitError) {
      return { text: "⏳ GitHub временно ограничил запросы. Попробуй через несколько минут.", kb: undefined };
    }
    if (e instanceof TooBigError) {
      kb.url("🔗 Страница сборки", e.url || (ctx.src ? actionsUrl(ctx.src) : "https://github.com"));
      const limitText = sender || e.size > MAX_FILE ? "1 ГБ" : "Telegram (50 МБ)";
      return {
        text: `📦 Файл ${fmtSize(e.size)} — больше лимита ${limitText}. Скачай со страницы сборки.${sender || e.size > MAX_FILE ? "" : BIG_HINT}`,
        kb,
      };
    }
    if (e instanceof NotFoundError) {
      kb.url("🔎 Открыть Actions", e.actionsUrl);
      const what = ctx.platform === "ipa" ? "IPA" : "APK";
      return {
        text: `😕 Для <b>${esc(ctx.project ?? "")}</b> (${esc(ctx.branch ?? "")}) нет доступного ${what}: сборки нет или файл истёк (GitHub хранит их ограниченное время). Запусти сборку заново.`,
        kb,
      };
    }
    if (e instanceof AuthError) {
      const s = ctx.src;
      return {
        text: `🔑 Токен источника «${esc(s?.name ?? e.sourceName)}» не подходит или нет доступа к <code>${esc(s ? `${s.owner}/${s.repo}` : "")}</code>. Проверь права токена (Actions: read, Contents: read) в config.json.`,
        kb: undefined,
      };
    }
    if (e instanceof NetworkError) {
      return { text: "📡 Нет связи с GitHub. Попробуй ещё раз через минуту.", kb: undefined };
    }
    console.error(new Date().toISOString(), "Ошибка:", errText(e));
    return { text: "😕 Что-то пошло не так. Попробуй ещё раз.", kb: undefined };
  };

  const edit = async (ctx: Context, id: number, text: string, kb?: InlineKeyboard) => {
    try {
      await ctx.api.editMessageText(ctx.chat!.id, id, text, { ...html, ...(kb ? { reply_markup: kb } : {}) });
    } catch (e) {
      console.error(new Date().toISOString(), "edit:", errText(e));
    }
  };

  /** Общий ход /get и кнопок. */
  const sendBuild = async (ctx: Context, src: Source, project: string, platform: Platform, branch?: string) => {
    const status = await ctx.reply("⏳ Ищу сборку…");
    let file: Awaited<ReturnType<BuildService["download"]>> | undefined;
    let usedBranch = branch ?? "";
    let holdsBig = false;
    try {
      const r = await builds.find(src, project, [platform], branch);
      usedBranch = r.branch;
      const b = r.builds[platform];
      if (!b) throw new NotFoundError(actionsUrl(src));
      // Без MTProto zip больше ~60 МБ заведомо не отправить — не качаем зря.
      if (!sender && b.artifact.size > SMALL_ZIP_LIMIT) throw new TooBigError(b.artifact.size, b.runUrl);
      if (sender && b.artifact.size > TG_LIMIT) {
        if (bigBusy) {
          await edit(ctx, status.message_id, "⏳ Уже отправляю большой файл, подожди.");
          return;
        }
        bigBusy = true;
        holdsBig = true;
      }
      await edit(ctx, status.message_id, `⏳ Скачиваю ${fmtSize(b.artifact.size)}…`);
      file = await builds.download(b);
      const caption =
        `${platform === "apk" ? "📱" : "🍏"} <b>${esc(project)}</b> · ${esc(b.branch)}\n` +
        `Версия: <code>${esc(b.sha.slice(0, 7) || `#${b.runNumber}`)}</code>\n` +
        `Собрано: ${fmtDate(b.createdAt)}\n` +
        `Размер: ${fmtSize(file.size)}`;
      if (file.size <= TG_LIMIT) {
        await ctx.replyWithDocument(new InputFile(file.path, file.name), { caption, parse_mode: "HTML" });
      } else {
        if (file.size > MAX_FILE) throw new TooBigError(file.size, b.runUrl);
        if (!sender) throw new TooBigError(file.size, b.runUrl);
        if (!holdsBig) {
          if (bigBusy) {
            await edit(ctx, status.message_id, "⏳ Уже отправляю большой файл, подожди.");
            return;
          }
          bigBusy = true;
          holdsBig = true;
        }
        await edit(ctx, status.message_id, `⏳ Отправляю большой файл ${fmtSize(file.size)}…`);
        let timer: ReturnType<typeof setTimeout> | undefined;
        try {
          await Promise.race([
            sender(file.path, caption, config.ownerId),
            new Promise<never>((_, rej) => { timer = setTimeout(() => rej(new Error("Таймаут большой отправки")), bigTimeout); }),
          ]);
        } catch (e) {
          console.error(new Date().toISOString(), "Большой файл не ушёл:", errText(e));
          const kb = new InlineKeyboard().url("🔗 Страница сборки", b.runUrl || actionsUrl(src));
          await edit(ctx, status.message_id, "😕 Не удалось отправить большой файл. Скачай со страницы сборки.", kb);
          return;
        } finally {
          clearTimeout(timer);
        }
      }
      await ctx.api.deleteMessage(ctx.chat!.id, status.message_id).catch(() => {});
    } catch (e) {
      const r = errorReply(e, { src, project, branch: usedBranch, platform });
      await edit(ctx, status.message_id, r.text, r.kb);
    } finally {
      if (holdsBig) bigBusy = false;
      await file?.dispose().catch(() => {});
    }
  };

  bot.command(["start", "help"], (ctx) => ctx.reply(HELP, html));

  bot.command("sources", (ctx) => {
    if (!config.sources.length) return ctx.reply("Источников нет. Добавь их в config.json и перезапусти бота.");
    const lines = config.sources.map(
      (s, i) =>
        `${i + 1}. <b>${esc(s.name)}</b> — ${s.kind === "studio" ? "студия, много проектов" : "один проект"}\n` +
        `   <code>${esc(s.owner)}/${esc(s.repo)}</code>, ветка: ${s.kind === "studio" ? "ветка проекта" : s.branch ? esc(s.branch) : "по умолчанию"}\n` +
        `   токен: <code>${esc(maskToken(s.token))}</code>`,
    );
    return ctx.reply(`🔗 <b>Источники</b>\n${lines.join("\n")}`, html);
  });

  bot.command("list", async (ctx) => {
    const status = await ctx.reply("⏳ Смотрю сборки…");
    const kb = new InlineKeyboard();
    const blocks: string[] = [];
    let buttons = 0;
    let col = 0;
    const addBtn = (label: string, data: string) => {
      if (Buffer.byteLength(data) > 64) return;
      kb.text(label, data);
      buttons++;
      if (++col % 2 === 0) kb.row();
    };
    let any = false;
    const perSource = await Promise.all(
      config.sources.map(async (src, srcIdx) => {
        try {
          const projects = await builds.listProjects(src);
          const rows = await Promise.all(
            projects.map(async (project) => {
              try {
                const r = await limit(() => builds.find(src, project, ["apk", "ipa"]));
                return { project, apk: r.builds.apk, ipa: r.builds.ipa };
              } catch (e) {
                return { project, error: e };
              }
            }),
          );
          return { src, srcIdx, rows };
        } catch (e) {
          return { src, srcIdx, rows: [], error: e };
        }
      }),
    );
    for (const g of perSource) {
      let block = `📂 <b>${esc(g.src.name)}</b>`;
      if (g.error) block += `\n${errorReply(g.error, { src: g.src }).text}`;
      let hidden = 0;
      for (const row of g.rows) {
        any = true;
        if (!("error" in row) && !row.apk && !row.ipa) {
          hidden++;
          continue;
        }
        if ("error" in row) {
          block += `\n• <b>${esc(row.project)}</b> — ${row.error instanceof AuthError ? "нет доступа" : "ошибка"}`;
          continue;
        }
        const times = [row.apk, row.ipa].filter((b): b is Build => !!b).map((b) => b.createdAt).sort();
        const age = fmtAge(times[times.length - 1]);
        block += `\n• <b>${esc(row.project)}</b> — APK ${row.apk ? "✅" : "—"} · IPA ${row.ipa ? "✅" : "—"} · ${age}`;
        const slug = g.src.kind === "repo" ? "" : row.project;
        if (row.apk) addBtn(`📱 ${row.project}`, `g:${g.srcIdx}:${slug}:a`);
        if (row.ipa) addBtn(`🍏 ${row.project} iOS`, `g:${g.srcIdx}:${slug}:i`);
      }
      if (hidden) block += `\n<i>Ещё ${hidden} без сборок</i>`;
      else if (!g.rows.length && !g.error) block += "\n<i>Сборок нет</i>";
      blocks.push(block);
    }
    if (!any && !perSource.some((g) => g.error)) {
      await edit(ctx, status.message_id, "Проектов пока нет.");
      return;
    }
    let text = blocks.join("\n\n");
    if (text.length > 4000) text = text.slice(0, 3990).replace(/\n[^\n]*$/, "") + "\n…";
    await edit(ctx, status.message_id, text, buttons ? kb : undefined);
  });

  bot.command("get", async (ctx) => {
    const args = parseGetArgs(String(ctx.match ?? ""));
    if (!args.words.length) {
      return ctx.reply("Напиши, что прислать: <code>/get проект</code>. Список — /list", html);
    }
    const { entries, error } = await listAll();
    // Самое длинное начало слов, совпавшее с проектом: «мой проект ios main».
    let found: Entry | undefined;
    let branch: string | undefined;
    for (let n = args.words.length; n >= 1 && !found; n--) {
      const name = args.words.slice(0, n).join(" ").toLowerCase();
      found = entries.find((e) => `${e.src.name}/${e.project}`.toLowerCase() === name) ?? entries.find((e) => e.project.toLowerCase() === name);
      if (found) branch = args.words.slice(n).join(" ") || undefined;
    }
    if (!found) {
      if (error) {
        const r = errorReply(error, {});
        return ctx.reply(r.text, html);
      }
      const input = args.words[0];
      const sim = similar(input, entries.map((e) => e.project));
      const hint = sim.length ? ` Похожие: ${sim.map((s) => `<code>${esc(s)}</code>`).join(", ")}.` : "";
      return ctx.reply(`🤷 Проект «${esc(input)}» не найден.${hint} Весь список — /list`, html);
    }
    await sendBuild(ctx, found.src, found.project, args.platform, branch);
  });

  bot.callbackQuery(/^g:(\d+):([^:]*):([ai])$/, async (ctx) => {
    await ctx.answerCallbackQuery();
    const src = config.sources[Number(ctx.match[1])];
    if (!src) return;
    const project = src.kind === "repo" ? src.name : ctx.match[2];
    await sendBuild(ctx, src, project, ctx.match[3] === "a" ? "apk" : "ipa");
  });

  bot.on("callback_query", (ctx) => ctx.answerCallbackQuery());
  bot.on("message:text", (ctx) => ctx.reply(UNKNOWN));

  bot.catch((err) => console.error(new Date().toISOString(), "Ошибка бота:", errText(err.error)));
  return bot;
}
