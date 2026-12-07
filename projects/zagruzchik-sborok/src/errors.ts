/** Типизированные ошибки: бот по ним выбирает текст для пользователя. */

/** Сборки/артефакта нет или он истёк. */
export class NotFoundError extends Error {
  constructor(public actionsUrl: string, message = "Артефакт не найден или истёк") {
    super(message);
    this.name = "NotFoundError";
  }
}

/** GitHub ответил 401/403/404 — токен не подходит или нет доступа. */
export class AuthError extends Error {
  constructor(public status: number, public sourceName = "") {
    super(`GitHub ответил ${status}`);
    this.name = "AuthError";
  }
}

/** Нет связи с GitHub (после одного повтора) или неожиданный ответ. */
export class NetworkError extends Error {
  constructor(message = "Нет связи с GitHub") {
    super(message);
    this.name = "NetworkError";
  }
}

/** Файл больше лимита Telegram (50 МБ). */
export class TooBigError extends Error {
  constructor(public size: number, public url = "") {
    super(`Файл ${size} байт больше лимита`);
    this.name = "TooBigError";
  }
}
