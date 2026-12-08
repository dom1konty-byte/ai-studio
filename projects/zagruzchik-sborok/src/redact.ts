/** Маскирование токенов: в логи и ошибки попадает только «…abcd». */

const known = new Set<string>();

export function maskToken(t: string): string {
  return t.length <= 4 ? "…" : "…" + t.slice(-4);
}

/** Запомнить токены, которые нужно вырезать из любых строк. */
export function registerSecrets(tokens: string[]): void {
  for (const t of tokens) if (t && t.length >= 6) known.add(t);
}

const patterns = [
  /github_pat_[A-Za-z0-9_]+/g,
  /gh[pousr]_[A-Za-z0-9]{20,}/g,
  /\b\d{6,}:[A-Za-z0-9_-]{20,}/g, // токен Telegram-бота
  /\b[0-9a-f]{32}\b/g, // api_hash с my.telegram.org
  /\b1[A-Za-z0-9+/=]{200,}/g, // StringSession GramJS
];

export function redact(text: string, extra: string[] = []): string {
  let out = String(text);
  for (const t of [...known, ...extra]) {
    if (t && out.includes(t)) out = out.split(t).join(maskToken(t));
  }
  for (const p of patterns) out = out.replace(p, (m) => maskToken(m));
  return out;
}

export function errText(e: unknown): string {
  return redact(e instanceof Error ? `${e.name}: ${e.message}` : String(e));
}
