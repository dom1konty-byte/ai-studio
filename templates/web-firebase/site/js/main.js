// Точка входа. Подключение Firebase по CDN-модулям.
// Замените заглушку на экран приложения. Навык `firebase`.
import { firebaseConfig } from "./firebase-config.js";

const app = document.getElementById("app");
if (firebaseConfig.apiKey === "ВСТАВЬ_СЮДА") {
  app.innerHTML = '<p class="hint">Firebase ещё не настроен: вставьте ключи в <code>js/firebase-config.js</code> (навык firebase).</p>';
} else {
  // import { initializeApp } from "https://www.gstatic.com/firebasejs/10.12.0/firebase-app.js";
  // import { getFirestore } from "https://www.gstatic.com/firebasejs/10.12.0/firebase-firestore.js";
  // const fb = initializeApp(firebaseConfig); ...
  app.innerHTML = '<p class="hint">Firebase подключён. Здесь будет экран приложения.</p>';
}
