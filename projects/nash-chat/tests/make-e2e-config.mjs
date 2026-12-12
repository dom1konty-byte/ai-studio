// firebase.e2e.json = firebase.json, но CSP пускает эмуляторы на 127.0.0.1 (в проде остаётся строгая CSP).
import { readFileSync, writeFileSync } from 'node:fs';

const cfg = JSON.parse(readFileSync('firebase.json', 'utf8'));
for (const rule of cfg.hosting.headers) {
  for (const hdr of rule.headers) {
    if (hdr.key !== 'Content-Security-Policy') continue;
    hdr.value = hdr.value
      .replace('connect-src ', 'connect-src http://127.0.0.1:* ws://127.0.0.1:* ')
      .replace('img-src ', 'img-src http://127.0.0.1:* ');
  }
}
writeFileSync('firebase.e2e.json', JSON.stringify(cfg, null, 2));
