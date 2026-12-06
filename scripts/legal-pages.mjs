// Writes the site's legal pages from the drafts in the app's repository (Fornelo, "5. legal/"): the drafts are
// where the text is written and reviewed, with notes for the lawyer in them; the pages here are what a visitor
// reads. Run it after a draft changes and commit the result, like the built CSS and JavaScript:
//
//   node scripts/legal-pages.mjs "../Fornelo/5. legal"
//
// What it leaves out: the draft's note at the top, everything from "# Open punten" on, and the markers
// (**[JURIST …]**, **[CONTROLEREN …]**, **[INVULLEN …]**, **[BESLISSEN …]**, **[zie open punt …]**). A table cell
// that held nothing but a marker says so instead of standing empty.

import { readFileSync, writeFileSync } from 'node:fs';
import { dirname, join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const PAGES = [
  {
    source: 'privacyverklaring.md',
    page: 'privacy.md',
    permalink: '/privacy',
    title: 'Privacyverklaring',
    description: 'Welke gegevens Fornelo van je verwerkt, waarom, hoe lang, met wie we ze delen en wat je er zelf over te zeggen hebt.',
  },
  {
    source: 'algemene-voorwaarden.md',
    page: 'voorwaarden.md',
    permalink: '/voorwaarden',
    title: 'Algemene voorwaarden',
    description: 'De afspraken tussen jou en Fornelo: je account, abonnementen, betalen, opzeggen, je bedenktijd en wat er met je recepten gebeurt.',
  },
  {
    source: 'herroepingsformulier.md',
    page: 'herroepingsformulier.md',
    permalink: '/herroepingsformulier',
    title: 'Modelformulier voor herroeping',
    description: 'Hoe je een aankoop bij Fornelo binnen 14 dagen ongedaan maakt, met het modelformulier voor herroeping.',
  },
];

const MARKER = /[ \t]*\*\*\[(?:JURIST|CONTROLEREN|INVULLEN|BESLISSEN|zie open punt)[^\]]*\]\*\*/g;
const OPEN_POINTS = /\n---\n+# Open punten[\s\S]*$/;
const UNDECIDED = ' nog niet vastgesteld ';
// The site's addresses have no slash at the end (since December 2026)
const OWN_PAGE_WITH_SLASH = new RegExp(`(fornelo\\.nl(?:${PAGES.map((p) => p.permalink).join('|')}))/`, 'g');

function fail(source, message) {
  throw new Error(`${source}: ${message}`);
}

function withoutMarkersInTables(text) {
  return text
    .split('\n')
    .map((line) => {
      if (!line.trimStart().startsWith('|')) return line;
      return line
        .split('|')
        .map((cell) => {
          const cleaned = cell.replace(MARKER, '');
          return cell.trim() !== '' && cleaned.trim() === '' ? UNDECIDED : cleaned;
        })
        .join('|');
    })
    .join('\n');
}

function body(source, draft) {
  let text = draft.replace(/\r\n/g, '\n');
  if (!OPEN_POINTS.test(text)) fail(source, 'no "# Open punten" section after a rule; nothing would be left out');
  text = text.replace(OPEN_POINTS, '\n');
  // The title is the page's own heading; the note under it is for whoever works on the draft
  text = text.replace(/^# [^\n]*\n+(?:>[^\n]*\n)+/, '');
  if (text.startsWith('#') || text.startsWith('>')) fail(source, 'expected a title and a note at the top');
  // A date that is still to be filled in: the page says it is a draft instead
  text = text.replace(/^(?:Laatst gewijzigd|Versie van):?\s*\*\*\[INVULLEN[^\]]*\]\*\*[ \t]*\n/gm, '');
  text = withoutMarkersInTables(text).replace(MARKER, '');
  text = text.replace(/[ \t]+$/gm, '').replace(/\n{3,}/g, '\n\n').trim();
  // A link to one of these pages as the drafts may still write it, /privacy/, goes to the page's own address
  text = text.replace(OWN_PAGE_WITH_SLASH, '$1');
  if (text.includes('**[')) fail(source, `a marker this script does not know: ${text.slice(text.indexOf('**['), text.indexOf('**[') + 60)}`);
  if (text.includes('{{') || text.includes('{%')) fail(source, 'the text holds Liquid tags, which Jekyll would run');
  return text;
}

const drafts = process.argv[2];
if (!drafts) {
  console.error('usage: node scripts/legal-pages.mjs <the directory with the drafts>');
  process.exit(1);
}
const docs = join(dirname(fileURLToPath(import.meta.url)), '..', 'docs');

for (const { source, page, permalink, title, description } of PAGES) {
  const text = body(source, readFileSync(resolve(drafts, source), 'utf8'));
  const frontMatter = [
    '---',
    'layout: legal',
    'lang: nl',
    `title: ${JSON.stringify(title)}`,
    `description: ${JSON.stringify(description)}`,
    `permalink: ${permalink}`,
    '---',
    `{% comment %}Written by scripts/legal-pages.mjs from ${source}: change the draft and run the script again{% endcomment %}`,
    '',
  ].join('\n');
  writeFileSync(join(docs, page), `${frontMatter}${text}\n`);
  console.log(`${page}: ${text.split('\n').length} lines`);
}
