'use strict';

// Every language must have every text, with the same {0} and {1}, and the code must only use
// texts that exist. Run: node tools/check-texts.js
const fs = require('fs');
const path = require('path');

const app = path.join(__dirname, '..', 'App');
const folder = path.join(app, 'Languages');
const problems = [];

function read(language) {
  const file = path.join(folder, `${language}.lproj`, 'Localizable.strings');
  const texts = {};
  for (const line of fs.readFileSync(file, 'utf8').split('\n')) {
    if (!line || line.startsWith('/*')) continue;
    const match = /^"([^"]+)" = "((?:[^"\\]|\\.)*)";$/.exec(line);
    if (!match) problems.push(`${language}: cannot read ${line}`);
    else if (match[1] in texts) problems.push(`${language}: ${match[1]} twice`);
    else texts[match[1]] = match[2];
  }
  return texts;
}

const values = (text) => (text.match(/\{\d\}/g) || []).sort().join();
const languages = fs.readdirSync(folder).map((name) => name.replace('.lproj', ''));
const english = read('en');

for (const language of languages) {
  const texts = read(language);
  if (texts.language !== language) problems.push(`${language}: wrong language code`);
  for (const key of Object.keys(english)) {
    if (!texts[key]) problems.push(`${language}: ${key} is missing`);
    else if (values(texts[key]) !== values(english[key])) problems.push(`${language}: ${key} has other values`);
  }
  for (const key of Object.keys(texts)) if (!(key in english)) problems.push(`${language}: ${key} is not used`);
  const info = fs.readFileSync(path.join(folder, `${language}.lproj`, 'InfoPlist.strings'), 'utf8');
  if (!/^"NSBluetoothAlwaysUsageDescription" = ".+";$/m.test(info)) problems.push(`${language}: InfoPlist.strings`);
}

const used = new Set();
for (const name of fs.readdirSync(app, { recursive: true })) {
  if (!/\.swift$|faults\.json$/.test(name)) continue;
  const source = fs.readFileSync(path.join(app, name), 'utf8');
  const groups = new Set(Object.keys(english).map((key) => key.split('.')[0]));
  for (const [, key] of source.matchAll(/"([a-z]+\.[A-Za-z0-9]+)"/g)) {
    if (!groups.has(key.split('.')[0])) continue;
    used.add(key);
    if (!(key in english)) problems.push(`${name}: ${key} does not exist`);
  }
}
for (const key of Object.keys(english)) {
  if (key !== 'language' && !key.startsWith('code.') && !used.has(key)) problems.push(`${key} is not used by the app`);
}

console.log(problems.length ? problems.join('\n') : `${languages.length} languages, ${Object.keys(english).length} texts: OK`);
process.exitCode = problems.length ? 1 : 0;
