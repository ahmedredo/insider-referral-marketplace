// Copies the English dictionaries from the Angular app into Flutter assets, so web and mobile share one text source.
// Usage (from /mobile): node tool/sync_i18n.js
const fs = require('fs');
const path = require('path');
const src = path.join(__dirname, '..', '..', 'web', 'src', 'app', 'core', 'i18n');
const out = path.join(__dirname, '..', 'assets', 'i18n');

function read(file) {
  const text = fs.readFileSync(path.join(src, file), 'utf8');
  const dict = {};
  // entries look like:  'key': 'value',   or   'key': "value",
  const re = /^\s*'([^']+)':\s*(?:'((?:[^'\\]|\\.)*)'|"((?:[^"\\]|\\.)*)"),?\s*$/gm;
  let m;
  while ((m = re.exec(text))) {
    const raw = m[2] !== undefined ? m[2] : m[3];
    dict[m[1]] = raw
      .replace(/\\u([0-9a-fA-F]{4})/g, (_, hex) => String.fromCharCode(parseInt(hex, 16))) // e.g. … -> …
      .replace(/\\'/g, "'").replace(/\\"/g, '"').replace(/\\n/g, '\n');
  }
  // every `'key':` line must have been parsed, otherwise the web file uses a format this script misses
  const keyLines = (text.match(/^\s*'[^']+':/gm) || []).length;
  if (keyLines !== Object.keys(dict).length) {
    throw new Error(`${file}: ${keyLines} key lines but ${Object.keys(dict).length} parsed`);
  }
  return dict;
}

for (const [lang, files] of Object.entries({ en: ['en.ts', 'en-phase5-7.ts', 'en-cities.ts'] })) {
  const merged = Object.assign({}, ...files.map(read));
  const extraFile = path.join(out, `${lang}.mobile.json`);
  if (fs.existsSync(extraFile)) Object.assign(merged, JSON.parse(fs.readFileSync(extraFile, 'utf8')));
  fs.writeFileSync(path.join(out, `${lang}.json`), JSON.stringify(merged, null, 1));
  console.log(lang, Object.keys(merged).length, 'keys');
}
