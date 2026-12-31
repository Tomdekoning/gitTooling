// De splash bij het starten: een kort filmpje en het eindbeeld met een knop, in een venster boven de pagina.
// maak-console.js zet dit bestand als laatste stuk code in de work-console-splash-varianten, met ervoor
// window.WORK_SPLASH = { naam, breed, fps, beelden, eind }: WebP-beelden in base64, uit gemiddeld.json, goed.json of hoog.json.
// Het is een los script: gaat hier iets mis, dan werkt de pagina gewoon.
(async () => {
  const { fps, beelden, eind } = window.WORK_SPLASH;
  delete window.WORK_SPLASH;
  const FADE_MS = 1500; // na het eindbeeld; de pagina is dan al te gebruiken

  // Rechtstreeks uit het geheugen en niet via <img>, zodat het niet afhangt van wat DevOps aan afbeeldingen toestaat.
  // Alles vooraf, zodat er tijdens het afspelen niets hapert.
  const laad = b64 => createImageBitmap(new Blob([Uint8Array.from(atob(b64), c => c.charCodeAt(0))], { type: 'image/webp' }));
  const film = await Promise.all([...beelden, eind].map(laad));

  const stijl = document.createElement('style');
  stijl.textContent = `
    #splash { width: min(1000px, 100vw - 32px, (100vh - 32px) * 16 / 9); max-width: none; max-height: none; padding: 0; border: 0; border-radius: 12px; overflow: hidden; background: #003737; box-shadow: 0 24px 64px #0008; cursor: pointer; outline: none; }
    #splash[open] { animation: splash-in .2s ease-out; }
    #splash::backdrop { background: #003737b3; }
    #splash.eind, #splash.eind::backdrop { transition: opacity ${FADE_MS}ms ease-in, display ${FADE_MS}ms allow-discrete, overlay ${FADE_MS}ms allow-discrete; }
    #splash.eind:not([open]), #splash.eind:not([open])::backdrop { opacity: 0; pointer-events: none; }
    #splash canvas { display: block; width: 100%; aspect-ratio: 16 / 9; }
    #splash .sluit { position: absolute; top: 8px; right: 8px; width: 36px; height: 36px; padding: 0; border: 0; border-radius: 50%; background: #0008; color: #fff; font-size: 22px; line-height: 1; cursor: pointer; }
    #splash .verder { position: absolute; right: 24px; bottom: 24px; padding: 12px 24px; border: 0; border-radius: 6px; background: #ffd200; color: #1a1a0f; font-size: 18px; font-weight: 600; cursor: pointer; animation: splash-in .3s ease-out; }
    #splash .verder:hover { background: #ffe04d; }
    #splash .verder:focus-visible { outline: 2px solid #fff; outline-offset: 3px; }
    @keyframes splash-in { from { opacity: 0; transform: scale(.96); } }`;
  const venster = document.createElement('dialog'), doek = document.createElement('canvas'), sluit = document.createElement('button'), verder = document.createElement('button');
  venster.id = 'splash';
  venster.setAttribute('aria-label', 'Splash');
  sluit.setAttribute('aria-label', 'Sluiten');
  sluit.className = 'sluit';
  sluit.textContent = '×';
  verder.className = 'verder';
  verder.textContent = '2027, let\'s go!'; // sluit het venster, net als Esc
  venster.append(doek, sluit);
  document.head.append(stijl);
  document.body.append(venster);

  const pen = doek.getContext('2d');
  function toon(beeld) {
    if (doek.width !== beeld.width) { doek.width = beeld.width; doek.height = beeld.height; }
    pen.drawImage(beeld, 0, 0);
  }
  let beurt = 0;
  venster.addEventListener('click', () => venster.close()); // ook ernaast, op het kruisje en op de knop; Esc doet de browser zelf
  venster.addEventListener('keydown', e => e.stopPropagation()); // de pagina erachter reageert nog niet op toetsen
  venster.addEventListener('close', () => {
    cancelAnimationFrame(beurt);
    film.forEach(b => b.close());
    setTimeout(() => { venster.remove(); stijl.remove(); }, venster.classList.contains('eind') ? FADE_MS : 0);
  });

  let begin = null, vorige = 0;
  function teken(nu) {
    begin ??= nu;
    const k = Math.min(Math.floor((nu - begin) * fps / 1000), beelden.length); // de laatste is het eindbeeld
    if (k !== vorige) toon(film[vorige = k]);
    if (k < beelden.length) return void (beurt = requestAnimationFrame(teken));
    // Het eindbeeld blijft staan tot je op de knop klikt of op Esc of Enter drukt.
    venster.classList.add('eind');
    venster.append(verder);
    verder.focus();
  }
  toon(film[0]);
  venster.showModal();
  beurt = requestAnimationFrame(teken);
})().catch(e => console.warn('De splash kon niet worden getoond.', e));
