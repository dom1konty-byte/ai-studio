import { Writable } from "node:stream";
import { createInterface } from "node:readline/promises";
import { Bot } from "grammy";
import { isBotToken, isTelegramId, saveConfig, type Config, type Source } from "./config.js";
import { AuthError, NetworkError } from "./errors.js";
import { GitHubBuilds } from "./github.js";
import { errText, registerSecrets } from "./redact.js";

/** Мастер первого запуска в консоли. Токены вводятся скрыто. */
export async function runWizard(path?: string): Promise<Config> {
  let muted = false;
  const out = new Writable({
    write(chunk, _enc, cb) {
      if (!muted) process.stdout.write(chunk);
      cb();
    },
  });
  const rl = createInterface({ input: process.stdin, output: out, terminal: Boolean(process.stdin.isTTY) });
  const say = (s = "") => process.stdout.write(s + "\n");
  const ask = async (prompt: string, hidden = false): Promise<string> => {
    process.stdout.write(prompt);
    muted = hidden;
    try {
      return (await rl.question("")).trim();
    } finally {
      muted = false;
      if (hidden) say();
    }
  };
  const askValid = async (prompt: string, ok: (s: string) => boolean, retry: string, hidden = false) => {
    let v = await ask(prompt, hidden);
    while (!ok(v)) v = await ask(retry + "\n> ", hidden);
    return v;
  };

  try {
    say("=== Загрузчик сборок: первая настройка ===");
    say("Нужно 3 шага (~3 минуты). Данные сохранятся в config.json рядом с ботом.\n");

    say("Шаг 1 из 3. Токен бота");
    say("  Открой в Telegram @BotFather -> /newbot -> придумай имя и логин (заканчивается на bot).");
    say("  Он пришлёт токен вида 123456:ABC-DEF... Вставь его сюда (символы не видны):");
    let botToken = "";
    for (;;) {
      botToken = await askValid("> ", isBotToken, "Похоже на неверный токен. Он выглядит как 123456:ABC-DEF. Ещё раз:", true);
      registerSecrets([botToken]);
      try {
        await new Bot(botToken).api.getMe();
        break;
      } catch (e) {
        say(`Ошибка: Telegram не принял токен (${errText(e)}). Ещё раз:`);
      }
    }

    say("\nШаг 2 из 3. Твой Telegram id");
    say('  Открой @userinfobot, нажми Start. Он пришлёт число "Id". Вставь его:');
    const ownerId = Number(await askValid("> ", isTelegramId, "Id — это только цифры. Ещё раз:"));
    say("  Бот будет отвечать только этому id.");

    say("\nШаг 3 из 3. Источник сборок");
    const gh = new GitHubBuilds();
    const sources: Source[] = [];
    do {
      const name = await askValid("  Имя источника (например: studio):\n> ", (s) => s.length > 0, "Имя не может быть пустым:");
      const kind = (await askValid(
        "  Вид: 1 - студия (много проектов в одном репозитории), 2 - один проект (игра):\n> ",
        (s) => s === "1" || s === "2",
        "Введи 1 или 2:",
      )) === "1" ? "studio" : "repo";
      const owner = await askValid("  Владелец репозитория (owner):\n> ", (s) => /^[\w.-]+$/.test(s), "Только буквы, цифры, - _ . Ещё раз:");
      const repo = await askValid("  Репозиторий (repo):\n> ", (s) => /^[\w.-]+$/.test(s), "Только буквы, цифры, - _ . Ещё раз:");
      const branch = await ask("  Ветка (Enter - по умолчанию):\n> ");
      say("  Токен GitHub (fine-grained PAT):");
      say("    github.com -> Settings -> Developer settings -> Personal access tokens -> Fine-grained tokens -> Generate.");
      say("    Repository access: только нужный репозиторий.");
      say("    Permissions: Actions - Read-only, Contents - Read-only.");
      let src: Source;
      for (;;) {
        const token = await askValid("> ", (s) => s.length > 0, "Токен не может быть пустым. Ещё раз:", true);
        registerSecrets([token]);
        src = { name, kind, owner, repo, token, ...(branch ? { branch } : {}) };
        say("  Проверяю доступ к GitHub...");
        try {
          await gh.checkAccess(src);
          break;
        } catch (e) {
          if (e instanceof AuthError) say(`Ошибка: GitHub ответил ${e.status}. Проверь права токена и название репозитория. Введи токен ещё раз:`);
          else if (e instanceof NetworkError) say("Ошибка: нет связи с GitHub. Введи токен ещё раз (или проверь интернет):");
          else throw e;
        }
      }
      sources.push(src);
      say(`OK: доступ есть (${owner}/${repo}).`);
    } while ((await ask("Добавить ещё один источник? (y/N)\n> ")).toLowerCase() === "y");

    const cfg: Config = { botToken, ownerId, sources };
    saveConfig(cfg, path);
    say("\nГотово. config.json сохранён. Токены не покажу никому.");
    return cfg;
  } finally {
    rl.close();
  }
}
