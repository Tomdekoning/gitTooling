#!/usr/bin/env node
'use strict';
/*
 * maak-console.js: bouwt work-console.js uit work.html, met de eigen code versluierd, en schrijft er een SHA-bestand bij.
 *
 * Draai dit telkens als work.html verandert; dit is de versie om te delen. Zo komt er nooit per ongeluk leesbare eigen
 * code in de gedeelde work-console.js. De knop in de instellingen van work.html maakt een LEESBARE versie, alleen voor
 * jezelf; die is niet versluierd.
 *
 *   node maak-console.js
 *
 * De splash bij het starten staat apart, in de map splash (splash.js en beelden.json), en wordt hier toegevoegd.
 * Er komen altijd twee bestanden, elk met een SHA-bestand: work-console.js met de splash en work-console-zonder-splash.js
 * zonder. Verder zijn ze gelijk.
 *
 * Nodig: Node 18+, playwright met Chromium (voor het vertalen van het Vue-sjabloon en het inpakken) en terser (voor de
 * versluiering). Installeer met: npm install   (en eenmalig: npx playwright install chromium).
 * Andere bestanden: node maak-console.js <work.html> <work-console.js>
 *
 * REPRODUCEERBAAR EN CONTROLEERBAAR
 *   - De versluiering is vast (zie obfusceer.js): dezelfde terser-versie geeft dezelfde uitvoer.
 *   - Het SHA-bestand (work-console.js.sha256) bewijst dat het gedeelde bestand onveranderd is. Dat het bij de bron
 *     hoort, blijkt uit opnieuw controleren: node unobfuscate.js --controleer vergelijkt de ingepakte eigen code met
 *     de versluierde eigen code uit work.html (terser nodig, geen browser), en de bibliotheken met npm.
 */
const fs = require('fs'), path = require('path'), zlib = require('zlib'), crypto = require('crypto');
const { obfusceer, splashCode } = require('./obfusceer');

const VORM = /^\s*void \((async function starter\(pakket\) \{[\s\S]*\})\)\('([A-Za-z0-9+/=]+)'\)\s*;?\s*$/;

// Haalt de leesbare, ingepakte code op die work.html zelf maakt (de snelkoppeling), door de pagina in Chromium te laden.
async function haalLeesbaar(htmlPad) {
  const { chromium } = require('playwright');
  const opstart = { args: ['--no-sandbox'] };
  // Een vooraf geïnstalleerde browser (zoals in CI) gebruiken als die er is; anders die van playwright.
  for (const p of ['/opt/pw-browsers/chromium']) if (fs.existsSync(p)) opstart.executablePath = p;
  const br = await chromium.launch(opstart);
  try {
    const p = await br.newContext().then(c => c.newPage());
    await p.goto('file://' + path.resolve(htmlPad));
    await p.waitForSelector('a.sleep', { timeout: 30000 });
    const href = await p.locator('a.sleep').getAttribute('href');
    return decodeURIComponent(href.slice('javascript:'.length));
  } finally {
    await br.close();
  }
}

async function main() {
  const [htmlPad = path.join(__dirname, 'work.html'), doel = path.join(__dirname, 'work-console.js')] = process.argv.slice(2);

  const leesbaar = await haalLeesbaar(htmlPad);
  const m = leesbaar.match(VORM);
  if (!m) throw new Error('De pagina gaf niet de verwachte vorm van work-console.js terug.');
  const starter = m[1];
  const inhoud = JSON.parse(zlib.gunzipSync(Buffer.from(m[2], 'base64')).toString('utf8'));
  if (inhoud.js.length !== 5) throw new Error(`Onverwacht aantal stukken code: ${inhoud.js.length}.`);

  // Alleen de eigen code (deel 5) versluieren; de bibliotheken en het sjabloon blijven zoals ze zijn.
  const leesbareEigen = inhoud.js[4];
  inhoud.js[4] = await obfusceer(leesbareEigen);
  if (inhoud.js[4] === leesbareEigen || /document\.getElementById\('work-app'\)/.test(inhoud.js[4]))
    throw new Error('De eigen code lijkt niet versluierd; controleer obfusceer.js.');

  schrijf(doel, starter, { ...inhoud, js: [...inhoud.js, await splashCode()] });
  schrijf(doel.replace(/(\.js)?$/, '-zonder-splash.js'), starter, inhoud);
}

function schrijf(doel, starter, inhoud) {
  const gzip = zlib.gzipSync(Buffer.from(JSON.stringify(inhoud), 'utf8'), { level: 9 });
  const code = `void (${starter})('${gzip.toString('base64')}')`;
  fs.writeFileSync(doel, code);

  const sha = crypto.createHash('sha256').update(fs.readFileSync(doel)).digest('hex');
  const shaPad = doel + '.sha256';
  fs.writeFileSync(shaPad, `${sha}  ${path.basename(doel)}\n`);

  console.log(`Geschreven: ${doel} (${code.length} tekens)`);
  console.log(`Geschreven: ${shaPad}`);
  console.log(`SHA-256: ${sha}`);
}

main().catch(e => { console.error(e.message || e); process.exitCode = 1; });
