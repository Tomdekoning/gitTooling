#!/usr/bin/env node
/*
 * unobfuscate.js: maakt work-console.js leesbaar en controleerbaar.
 *
 * WAT IS DIE LANGE STRING IN work-console.js?
 *   Dat is work.html, ingepakt met gzip en daarna omgezet naar tekst met base64. Het is geen versleuteling: iedereen
 *   kan het zonder sleutel uitpakken. Het is ingepakt zodat je maar één regel van ongeveer 850 kB, het meeste voor de splash, in de console plakt.
 *   Na het uitpakken staat er JSON met drie delen:
 *     css    de opmaak: het blok <style> uit work.html
 *     html   alleen <div id="app"></div>
 *     js     zes stukken code, in deze volgorde:
 *            1. Vue        (package, zie hieronder)
 *            2. DOMPurify  (package, zie hieronder)
 *            3. marked     (package, zie hieronder)
 *            4. het sjabloon uit work.html, door Vue vertaald naar JavaScript. Dat gebeurt vooraf, omdat DevOps
 *               eval verbiedt en Vue dat nodig heeft om het in de browser te doen.
 *            5. de eigen code uit work.html (het blok <script id="work-app">), versluierd met terser (zie obfusceer.js)
 *
 *            6. de splash bij het starten: eerst de beelden (WebP in base64, uit splash/beelden.json), dan
 *               splash/splash.js, versluierd met terser. Deel 6 ontbreekt in
 *               work-console-zonder-splash.js en in de code die de knop in de instellingen geeft.
 *
 * WELKE PACKAGES ZITTEN ERIN?
 *   Precies drie, alle drie van npm. Meer wordt er niet gebruikt en er wordt niets van een CDN geladen.
 *
 *     package    versie   bestand in het package     licentie              waarvoor
 *     vue        3.5.48   dist/vue.global.prod.js    MIT                   de schermen
 *     dompurify  3.5.2    dist/purify.min.js         Apache-2.0 / MPL-2.0  maakt HTML uit DevOps veilig
 *     marked     18.4.5   lib/marked.umd.js          MIT                   zet Markdown om naar HTML
 *
 *     https://www.npmjs.com/package/vue/v/3.5.48
 *     https://www.npmjs.com/package/dompurify/v/3.5.2
 *     https://www.npmjs.com/package/marked/v/18.4.5
 *
 * WAAROM IS DE EIGEN CODE ONLEESBAAR?
 *   De eigen code (deel 5) is met terser versluierd (minify + mangle), net zo onleesbaar als de bibliotheken. Dat is
 *   geen versleuteling; het draait gewoon, dus er horen geen wachtwoorden of tokens in. De versluiering is vast: zie
 *   obfusceer.js. work-console.js wordt gemaakt met: node maak-console.js (zie dat bestand).
 *
 *   Eén verschil met npm: bij dompurify en marked is de laatste regel weg, "//# sourceMappingURL=...". Die verwijst
 *   naar een hulpbestand voor ontwikkelaars dat hier niet bij zit. Verder is de code gelijk.
 *   De drie packages zijn verkleind (minified) door hun makers. Een leesbare versie zit in hetzelfde package:
 *   dist/vue.global.js, dist/purify.js en, voor marked, de broncode op https://github.com/markedjs/marked.
 *
 * HOE MAAK JE work-console-unzipped.js?
 *   Je hebt Node.js 18 of nieuwer nodig, verder niets (geen npm install).
 *
 *     node unobfuscate.js
 *
 *   Dat leest work-console.js naast dit script en schrijft work-console-unzipped.js ernaast. Er wordt niets van de
 *   ingepakte code uitgevoerd. In het resultaat staat elk deel onder een eigen kop. Het werkt ook: je kunt het in
 *   plaats van work-console.js in de console plakken.
 *   Andere bestanden: node unobfuscate.js <invoer> <uitvoer>
 *   De versie zonder splash: node unobfuscate.js work-console-zonder-splash.js, en zo ook met --controleer erachter.
 *
 * HOE CONTROLEER JE HET?
 *   1. Automatisch:
 *
 *        node unobfuscate.js --controleer
 *
 *      Dit downloadt de drie packages van registry.npmjs.org, controleert ze met de sha512 die npm publiceert (ook
 *      hieronder in PACKAGES) en vergelijkt ze teken voor teken met de code in work-console.js. Daarna vergelijkt het
 *      de opmaak met work.html, en de versluierde eigen code met work.html door die code met terser@5.51.4 opnieuw te
 *      versluieren (terser nodig; zonder terser worden alleen de bibliotheken en de opmaak gecontroleerd). Achter een
 *      eigen npm-server: voeg --registry=https://... toe.
 *
 *   2. Met de hand, zonder dit script te vertrouwen (Git Bash):
 *
 *        grep -o "'H4sI[^']*'" work-console.js | tr -d "'" | base64 -d | gunzip > inhoud.json
 *        npm view vue@3.5.48 dist.integrity        de sha512 volgens npm; ook voor de andere twee
 *        npm pack vue@3.5.48                       downloadt het package; npm controleert zelf de sha512
 *        tar xzf vue-3.5.48.tgz                    het bestand staat in package/dist/vue.global.prod.js
 *
 *      Zoek de code uit dat bestand op in inhoud.json, of vergelijk het met deel 1 in work-console-unzipped.js.
 *
 *   3. Deel 4, het vertaalde sjabloon, vergelijkt --controleer niet, want dat kan alleen in een browser. Zelf doen:
 *      open work.html, klik op het tandwiel, kies "Code voor de console kopiëren", bewaar dat als kopie.js en voer uit:
 *
 *        node unobfuscate.js kopie.js kopie-unzipped.js
 *        node unobfuscate.js
 *        diff work-console-unzipped.js kopie-unzipped.js
 *
 *      Deel 4 hoort gelijk te zijn. Wel anders zijn deel 5 (in de kopie leesbaar) en deel 6 (de splash, alleen in
 *      work-console.js); die twee controleert --controleer. Vergelijk de uitgepakte bestanden,
 *      want de ingepakte string kan per browser anders zijn terwijl de inhoud gelijk is.
 */
'use strict';
const fs = require('fs'), path = require('path'), zlib = require('zlib'), crypto = require('crypto');

// integrity: de sha512 die npm bij deze versie publiceert (npm view <package>@<versie> dist.integrity).
const PACKAGES = [
  { naam: 'vue', versie: '3.5.48', bestand: 'dist/vue.global.prod.js', licentie: 'MIT',
    integrity: 'sha512-gKZNTRN5XnjUZsCxzP8FmJPh2CjeyQhigwnmCFugna0DrXhPFm6MQJvq2VBaE5sFcargITTOkpExdhUXzn6SOQ==' },
  { naam: 'dompurify', versie: '3.5.2', bestand: 'dist/purify.min.js', licentie: 'Apache-2.0 / MPL-2.0',
    integrity: 'sha512-RvrJuC66vrhoj+qX7KJCM8b4831WYkav0NakRZhnAT283CIBYTfl87wAkqO6r9OPKJDoaNcMexNQRIDW94azOg==' },
  { naam: 'marked', versie: '18.4.5', bestand: 'lib/marked.umd.js', licentie: 'MIT',
    integrity: 'sha512-iabnNqolmUQPpe52I8bWvcPRrqf7Ytl5pxF1Yq3X0A1/+qiCQG0Oj4Pj63WwLuryY0E/Uc6hr852m0VfmKfjlA==' },
];

function pakUit(bestand) {
  const bron = fs.readFileSync(bestand, 'utf8');
  const m = bron.match(/^\s*void \((async function starter\(pakket\) \{[\s\S]*\})\)\('([A-Za-z0-9+/=]+)'\)\s*;?\s*$/);
  if (!m) throw new Error(`${bestand} heeft niet de vorm van work-console.js.`);
  const inhoud = JSON.parse(zlib.gunzipSync(Buffer.from(m[2], 'base64')).toString('utf8'));
  const delen = Object.keys(inhoud).sort().join();
  if (delen !== 'css,html,js' || ![2, 3].includes(inhoud.js.length - PACKAGES.length)) throw new Error(`Onverwachte inhoud: ${delen}, ${inhoud.js?.length} stukken code.`);
  return { starter: m[1], ...inhoud };
}

// ---------- work-console-unzipped.js ----------
function leesbaar({ starter, css, html, js }) {
  // In work-console.js pakt de starter eerst uit. Hier is dat niet nodig: die twee regels vervallen.
  const uitpakken = /  const bytes = Uint8Array[^\n]*\n  const \{ css, html, js \} = await [^\n]*\n/;
  if (!uitpakken.test(starter)) throw new Error('De starter ziet er anders uit dan verwacht.');
  const start = starter.replace(uitpakken, '  const { css, html, js } = pakket;\n');
  if (/`|\$\{|\\/.test(css)) throw new Error('De opmaak bevat tekens die niet in een sjabloonstring kunnen.');

  const koppen = [
    ...PACKAGES.map(p => `${p.naam} ${p.versie} (${p.licentie}), van npm: ${p.bestand}`),
    'het sjabloon uit work.html, vertaald door Vue',
    'de eigen code uit work.html (<script id="work-app">), versluierd met terser',
    'de splash uit de map splash: de beelden, en splash.js, versluierd met terser',
  ];
  const lijn = '='.repeat(100);
  const kop = tekst => `\n// ${lijn}\n// ${tekst}\n// ${lijn}\n`;
  return `// Gemaakt uit work-console.js met: node unobfuscate.js. Niet aanpassen; uitleg en controle staan in unobfuscate.js.
// Elk stuk code staat in een functie die zelf nooit wordt aangeroepen: tekst() haalt de code eruit, en de starter
// onderaan zet die als script in het nieuwe tabblad.
void (() => {
const tekst = f => { const t = String(f); return t.slice(t.indexOf('{') + 1, t.lastIndexOf('}')); };
${kop('opmaak: het blok <style> uit work.html')}
const css = \`${css}\`;

const html = ${JSON.stringify(html)};
${js.map((code, i) => `${kop(`${i + 1}. ${koppen[i]}`)}\nfunction deel${i + 1}() {${code}\n}\n`).join('')}
${kop('starter: opent het nieuwe tabblad en zet alles erin')}
${start}

starter({ css, html, js: [${js.map((_, i) => `deel${i + 1}`).join(', ')}].map(tekst) });
})();
`;
}

// ---------- controle ----------
// Haalt één bestand uit een .tgz: na gunzip is dat een rij blokken van 512 bytes, met voor elk bestand een kop.
function uitTar(tgz, naam) {
  const tar = zlib.gunzipSync(tgz), veld = (i, van, tot) => tar.toString('utf8', i + van, i + tot).replace(/\0[\s\S]*$/, '');
  for (let i = 0; i + 512 <= tar.length && tar[i];) {
    const lengte = parseInt(veld(i, 124, 136), 8) || 0, map = veld(i, 345, 500);
    if ((map ? map + '/' : '') + veld(i, 0, 100) === naam) return tar.toString('utf8', i + 512, i + 512 + lengte);
    i += 512 + Math.ceil(lengte / 512) * 512;
  }
  throw new Error(`${naam} zit niet in het package.`);
}

const zonderSourceMap = code => code.replace(/\n\/\/# sourceMappingURL=\S+\s*$/, '').trim();
const regels = tekst => tekst.replace(/\r\n/g, '\n'); // Git op Windows kan regeleinden veranderen

async function controleer({ css, js }, registry) {
  let goed = true;
  const meld = (ok, tekst) => { goed &&= ok; console.log(`${ok ? 'OK  ' : 'FOUT'}  ${tekst}`); };
  for (const [i, p] of PACKAGES.entries()) {
    const url = `${registry}/${p.naam}/-/${p.naam}-${p.versie}.tgz`;
    try {
      const antwoord = await fetch(url);
      if (!antwoord.ok) throw new Error(`HTTP ${antwoord.status}`);
      const tgz = Buffer.from(await antwoord.arrayBuffer());
      const sha = 'sha512-' + crypto.createHash('sha512').update(tgz).digest('base64');
      meld(sha === p.integrity, `${p.naam} ${p.versie}: de download heeft de sha512 van npm`);
      meld(zonderSourceMap(uitTar(tgz, 'package/' + p.bestand)) === js[i].trim(), `${p.naam} ${p.versie}: de code is gelijk aan ${p.bestand}`);
    } catch (e) {
      meld(false, `${p.naam} ${p.versie}: niet te controleren via ${url} (${e.cause?.code || e.message})`);
    }
  }
  const pagina = regels(fs.readFileSync(path.join(__dirname, 'work.html'), 'utf8'));
  const blok = (begin, eind) => { const i = pagina.indexOf(begin) + begin.length; return pagina.slice(i, pagina.indexOf(eind, i)); };
  meld(blok('<style>', '</style>') === css, 'de opmaak is gelijk aan work.html');
  try {
    const { obfusceer } = require('./obfusceer');
    const eigen = await obfusceer(blok('<script id="work-app">', '</script>'));
    meld(eigen === js[4], 'de versluierde eigen code komt overeen met work.html');
  } catch (e) {
    console.log('      de eigen code is niet gecontroleerd: ' + e.message);
  }
  if (!js[5]) console.log('      dit is de versie zonder splash');
  else {
    try {
      meld(await require('./obfusceer').splashCode() === js[5], 'de splash komt overeen met de map splash');
    } catch (e) {
      meld(false, 'de splash is niet te controleren: ' + e.message);
    }
  }
  console.log('      het vertaalde sjabloon (deel 4) is niet vergeleken; zie punt 3 bij HOE CONTROLEER JE HET?');
  return goed;
}

async function main() {
  const opties = process.argv.slice(2).filter(a => a.startsWith('--')), [invoer, uitvoer] = process.argv.slice(2).filter(a => !a.startsWith('--'));
  const onbekend = opties.find(o => o !== '--controleer' && !o.startsWith('--registry='));
  if (onbekend) throw new Error(`Onbekende optie ${onbekend}. Kies --controleer, eventueel met --registry=https://...`);
  const inhoud = pakUit(invoer || path.join(__dirname, 'work-console.js'));
  if (opties.includes('--controleer')) {
    const registry = (opties.find(o => o.startsWith('--registry=')) || '--registry=https://registry.npmjs.org').slice(11).replace(/\/+$/, '');
    if (!await controleer(inhoud, registry)) process.exitCode = 1;
    return;
  }
  const doel = uitvoer || (invoer ? invoer.replace(/(\.js)?$/, '-unzipped.js') : path.join(__dirname, 'work-console-unzipped.js'));
  fs.writeFileSync(doel, leesbaar(inhoud));
  console.log(`Geschreven: ${doel}`);
}

main().catch(e => { console.error(e.message); process.exitCode = 1; });
