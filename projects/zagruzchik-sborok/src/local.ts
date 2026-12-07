/**
 * Запуск на компьютере (Windows): long polling — бот сам спрашивает Telegram о новых сообщениях.
 * Настройки и токены — config.json рядом с ботом (не в git). Нет файла — запускается мастер.
 * Запуск: npm start. Только настройка: npm run setup. Автозагрузка: windows\setup.cmd
 */
import { existsSync, writeFileSync } from "node:fs";
import { COMMANDS, createBot } from "./bot.js";
import { ConfigError, configPath, loadConfig, type Config } from "./config.js";
import { errText, registerSecrets } from "./redact.js";
import { cleanTmp, trimLog } from "./housekeeping.js";
import { runBigFiles, runWizard } from "./wizard.js";

// Журнал и ошибки: любой неперехваченный отказ — в лог, с вычисткой секретов.
process.on("unhandledRejection", (e) => console.error(new Date().toISOString(), "unhandledRejection:", errText(e)));
trimLog("bot.log");

if (process.argv.includes("--big-files")) {
  try {
    process.exit((await runBigFiles()) ? 0 : 2);
  } catch (e) {
    console.error(e instanceof ConfigError ? e.message : errText(e));
    process.exit(1);
  }
}

const setupOnly = process.argv.includes("--setup");
const path = configPath();
let config: Config;
try {
  if (existsSync(path)) {
    if (setupOnly) {
      console.log("config.json уже есть. Чтобы настроить заново, удали его и запусти снова.");
      process.exit(0);
    }
    config = loadConfig(path);
  } else {
    if (!process.stdin.isTTY) {
      console.error("Нет config.json. Запусти windows\\setup.cmd — там пошаговая настройка.");
      process.exit(1);
    }
    config = await runWizard(path);
    if (setupOnly) process.exit(0);
    console.log("Запускаю бота... Напиши ему /start в Telegram.");
  }
} catch (e) {
  console.error(e instanceof ConfigError ? e.message : errText(e));
  process.exit(1);
}

cleanTmp();
registerSecrets([config.botToken, config.apiHash ?? "", config.mtprotoSession ?? "", ...config.sources.map((s) => s.token)]);
writeFileSync("bot.pid", String(process.pid));
const bot = createBot(config);
try {
  await bot.api.deleteWebhook();
  await bot.api.setMyCommands(COMMANDS);
  console.log(new Date().toISOString(), "Бот запущен (компьютер).");
  await bot.start({ onStart: (me) => console.log("Бот:", "@" + me.username) });
} catch (e) {
  console.error(new Date().toISOString(), "Бот остановился:", errText(e));
  process.exit(1);
}
