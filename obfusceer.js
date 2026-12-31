'use strict';
/*
 * obfusceer.js: versluiert de eigen code van work.html voordat die in work-console.js wordt ingepakt.
 *
 * Gebruikt terser (minify + mangle). Het resultaat is leesbaar noch makkelijk uit elkaar te trekken, maar het is
 * geen versleuteling: het draait gewoon in de browser, dus zet er nooit wachtwoorden of tokens in. De versluiering
 * is reproduceerbaar: dezelfde terser-versie en dezelfde invoer geven exact dezelfde uitvoer. Zo kun je controleren
 * dat de code in een gedeelde work-console.js echt uit jouw work.html komt (zie unobfuscate.js, HOE CONTROLEER JE HET?).
 *
 * Zowel maak-console.js (bouwen) als unobfuscate.js (controleren) roepen deze functie aan, zodat ze gelijk blijven.
 */
const fs = require('fs'), path = require('path');
const TERSER_VERSIE = '5.51.4';

// Vaste opties: geen willekeur, dus reproduceerbaar.
const OPTIES = {
  compress: true,
  mangle: { toplevel: true },
  format: { comments: false, ascii_only: true },
  sourceMap: false,
};

async function obfusceer(code) {
  let terser, versie;
  try {
    terser = require('terser');
    versie = require('terser/package.json').version;
  } catch (e) {
    throw new Error(`terser is niet gevonden. Installeer de vaste versie met: npm install terser@${TERSER_VERSIE}`);
  }
  if (versie !== TERSER_VERSIE)
    throw new Error(`terser ${TERSER_VERSIE} is nodig voor een reproduceerbaar resultaat, maar ${versie} is geïnstalleerd. Installeer met: npm install terser@${TERSER_VERSIE}`);
  const r = await terser.minify(code, OPTIES);
  if (r.error) throw r.error;
  return r.code;
}

// De splash als stuk code: eerst de beelden, dan splash/splash.js, versluierd zoals de eigen code.
const SPLASH = ['gemiddeld', 'goed', 'hoog'];
async function splashCode(naam) {
  if (!SPLASH.includes(naam)) throw new Error(`Onbekende splash: ${naam}`);
  const lees = f => fs.readFileSync(path.join(__dirname, 'splash', f), 'utf8').replace(/\r\n/g, '\n');
  const beelden = JSON.stringify(JSON.parse(lees(naam + '.json')));
  return `window.WORK_SPLASH=${beelden};\n${await obfusceer(lees('splash.js'))}`;
}

module.exports = { obfusceer, splashCode, SPLASH, TERSER_VERSIE, OPTIES };
