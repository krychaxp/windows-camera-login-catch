import { execFileSync } from 'node:child_process';
import { lstatSync, readFileSync } from 'node:fs';
import assert from 'node:assert/strict';
import { test } from 'node:test';

// Pilnuje, żeby w tekstach widocznych dla użytkownika nie było em dashy.
// Repo to same dokumenty, więc sprawdzane są też pliki Markdown.
// Celowe użycie (np. w regexie parsera) oznacz w tej samej linii lub wyżej: allow-em-dash
const CHECKED = /\.(?:[cm]?[jt]sx?|json|html|css|txt|xml|svg|webmanifest|sql|py|sh|ps1|mdx?)$/;
const SKIPPED =
  /(?:^|\/)(?:docs|tests?|__tests__|__mocks__|__screenshots__|e2e|migrations|skills|\.[^/]+)\/|\.(?:test|spec)\.|\.min\.|-lock\./;
const EM_DASH = /\u2014|&mdash;|&#8212;|&#x2014;|\\u2014/i;

// Grupa 1 to string (zostaje bez zmian), grupa 2 to znak przed komentarzem.
function commentPattern(file) {
  if (/\.(?:html|svg|xml|mdx?)$/.test(file)) return /()()<!--[\s\S]*?-->/g;
  if (file.endsWith('.sql'))
    return /('[^']*'|"[^"]*")|()(?:--.*$|\/\*[\s\S]*?\*\/)/gm;
  if (/\.(?:py|sh|ps1)$/.test(file))
    return /("""[\s\S]*?"""|'''[\s\S]*?'''|"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|(^|\s)#.*$/gm;
  if (/\.(?:json|txt|webmanifest)$/.test(file)) return null;
  // Cudzysłów po literze to apostrof w tekście, nie początek stringa.
  return /((?<!\w)(?:"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|`(?:\\.|[^`\\])*`|(?:[=(,:!&|?[{};]|\breturn)\s*\/(?![*/])(?:\\.|\[(?:\\.|[^\]\\\n])*\]|[^/\\\n[])+\/)|(^|[\s{}()[\],;])(?:\/\*[\s\S]*?\*\/|\/\/.*$)/gm;
}

// Komentarze zamieniamy na spacje, żeby nie przesunąć numerów linii.
function maskComments(file, source) {
  const pattern = commentPattern(file);
  if (!pattern) return source;
  return source.replace(pattern, (match, text, prefix) => {
    if (text) return match;
    const kept = prefix ?? '';
    return kept + match.slice(kept.length).replace(/[^\n]/g, ' ');
  });
}

function git(args) {
  return execFileSync('git', args, {
    encoding: 'utf8',
    maxBuffer: 64 * 1024 * 1024,
  });
}

function findEmDashes() {
  const root = git(['rev-parse', '--show-toplevel']).trim();
  const files = git([
    '-C',
    root,
    'ls-files',
    '-z',
    '--cached',
    '--others',
    '--exclude-standard',
  ]).split('\0');

  return files.flatMap((file) => {
    if (!CHECKED.test(file) || SKIPPED.test(file)) return [];
    const path = `${root}/${file}`;
    if (!lstatSync(path, { throwIfNoEntry: false })?.isFile()) return [];
    const source = readFileSync(path, 'utf8');
    if (!EM_DASH.test(source)) return [];

    const visible = maskComments(file, source);
    const lines = source.split('\n');

    return visible
      .split('\n')
      .flatMap((line, index) =>
        EM_DASH.test(line) && ![lines[index - 1], lines[index]].some((l) => l?.includes('allow-em-dash'))
          ? [`${file}:${index + 1}: ${line.trim()}`]
          : [],
      );
  });
}

test('brak em dashy w tekstach widocznych dla użytkownika', () => {
  assert.deepEqual(findEmDashes(), []);
});

for (const [file, code, comment] of [
  ['b.ts', 'f(/`/);', ' // \u2014 `x`'],
  ['a.ts', 'const a = "x // \u2014";', ' // \u2014'],
  ['a.sql', "select 'x -- \u2014';", ' -- \u2014'],
  ['a.sh', 'echo "x # \u2014"', ' # \u2014'],
]) {
  test(`maskuje komentarz, ale nie string w ${file}`, () => {
    assert.equal(maskComments(file, code + comment), code + ' '.repeat(comment.length));
  });
}
