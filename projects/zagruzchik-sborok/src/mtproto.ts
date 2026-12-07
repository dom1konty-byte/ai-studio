import type { Config } from "./config.js";
import { patchConfig } from "./config.js";
import { errText, redact, registerSecrets } from "./redact.js";

/** Отправка файла владельцу: path, подпись (HTML), id получателя. Подменяется в тестах. */
export type BigSender = (path: string, caption: string, ownerId: number) => Promise<void>;

/**
 * Отправка больших файлов (до 2 ГБ) через MTProto от имени того же бота (GramJS).
 * Клиент создаётся лениво, один раз. Логи GramJS — только ошибки и через redact.
 */
export function createMtprotoSender(config: Config, saveSession: (s: string) => void = (s) => patchConfig({ mtprotoSession: s })): BigSender | undefined {
  if (!config.apiId || !config.apiHash) return undefined;
  registerSecrets([config.apiHash, config.mtprotoSession ?? ""]);
  let clientP: Promise<any> | undefined;

  const connect = async () => {
    const [{ TelegramClient, Api }, { StringSession }, { Logger, LogLevel }] = await Promise.all([
      import("telegram"),
      import("telegram/sessions/index.js"),
      import("telegram/extensions/Logger.js"),
    ]);
    class SafeLogger extends Logger {
      override log(level: any, message: string) {
        console.error(new Date().toISOString(), "mtproto:", level, redact(message));
      }
    }
    const session = new StringSession(config.mtprotoSession ?? "");
    const client = new TelegramClient(session, config.apiId!, config.apiHash!, {
      connectionRetries: 3,
      baseLogger: new SafeLogger(LogLevel.ERROR),
    });
    await client.start({ botAuthToken: config.botToken });
    const saved = String(client.session.save());
    registerSecrets([saved]);
    if (saved && saved !== config.mtprotoSession) {
      try { saveSession(saved); } catch (e) { console.error(new Date().toISOString(), "session:", errText(e)); }
    }
    return { client, Api };
  };

  const ensure = () => (clientP ??= connect().catch((e) => { clientP = undefined; throw e; }));
  // Подключаемся сразу при старте: клиент получает входящие сообщения владельца
  // и запоминает его access_hash — тогда sendFile(ownerId) находит получателя.
  ensure().catch((e) => console.error(new Date().toISOString(), "mtproto start:", errText(e)));

  return async (path, caption, ownerId) => {
    ensure();
    const { client, Api } = await clientP;
    const opts = { file: path, caption, parseMode: "html", forceDocument: true };
    try {
      await client.sendFile(ownerId, opts);
    } catch (e) {
      // Бот в новой сессии не знает access_hash владельца — для бота допустим 0 (владелец уже писал боту).
      if (!/input entity/i.test(String((e as Error)?.message))) throw e;
      const bigInt = (await import("big-integer")).default;
      await client.sendFile(new Api.InputPeerUser({ userId: bigInt(ownerId), accessHash: bigInt(0) }), opts);
    }
  };
}
