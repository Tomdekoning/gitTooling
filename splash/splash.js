// De splash bij het starten: een kort filmpje en het eindbeeld met een knop, in een venster boven de pagina.
// maak-console.js voegt dit bestand als laatste stuk code toe aan work-console-splash.js, met ervoor
// window.WORK_SPLASH = { fps, beelden, eind }: WebP-beelden in base64, uit beelden.json.
// Het is een los script: gaat hier iets mis, dan werkt de pagina gewoon.
(async () => {
  const { fps, beelden, eind } = window.WORK_SPLASH;
  delete window.WORK_SPLASH;
  const WACHT_MS = 1000; // zo lang staat het eerste beeld stil; de pagina haalt intussen alles op
  const KNOP_MS = 1000; // zo lang staat het eindbeeld er voordat de knop komt
  const FADE_MS = 300; // bij het sluiten; de pagina is dan al te gebruiken

  // Rechtstreeks uit het geheugen en niet via <img>, zodat het niet afhangt van wat DevOps aan afbeeldingen toestaat.
  const laad = b64 => createImageBitmap(new Blob([Uint8Array.from(atob(b64), c => c.charCodeAt(0))], { type: 'image/webp' }));
  // Eerst het eerste beeld, zodat het venster er meteen staat; de rest is klaar voor het afspelen begint, dan hapert er niets.
  const eerste = await laad(beelden[0]), rest = Promise.all([...beelden.slice(1), eind].map(laad));
  rest.catch(() => {}); // de fout komt hieronder terug bij await rest

  const stijl = document.createElement('style');
  stijl.textContent = `
    #splash { width: min(1000px, 100vw - 32px, (100vh - 32px) * 16 / 9); max-width: none; max-height: none; padding: 0; border: 0; border-radius: 12px; overflow: hidden; background: #003737; box-shadow: 0 24px 80px #000a; cursor: pointer; outline: none; }
    #splash[open] { animation: splash-in .2s ease-out; }
    #splash::backdrop { background: #00000080; }
    #splash, #splash::backdrop { transition: opacity ${FADE_MS}ms ease-in, display ${FADE_MS}ms allow-discrete, overlay ${FADE_MS}ms allow-discrete; }
    #splash:not([open]), #splash:not([open])::backdrop { opacity: 0; pointer-events: none; }
    #splash canvas { display: block; width: 100%; aspect-ratio: 16 / 9; }
    #splash .verder { position: absolute; right: 24px; bottom: 24px; padding: 12px 24px; border: 0; border-radius: 6px; background: #ffd200; color: #1a1a0f; font-size: 18px; font-weight: 600; cursor: pointer; animation: splash-in .2s ease-out; }
    #splash .verder:hover { background: #ffe04d; }
    #splash .verder:focus-visible { outline: 2px solid #fff; outline-offset: 3px; }
    @keyframes splash-in { from { opacity: 0; transform: scale(.96); } }`;
  const venster = document.createElement('dialog'), doek = document.createElement('canvas'), verder = document.createElement('button');
  venster.id = 'splash';
  venster.setAttribute('aria-label', 'Splash');
  verder.className = 'verder';
  verder.textContent = '2027, let\'s go!'; // sluit het venster, net als Esc
  venster.append(doek);
  document.head.append(stijl);
  document.body.append(venster);

  const pen = doek.getContext('2d');
  function toon(beeld) {
    if (doek.width !== beeld.width) { doek.width = beeld.width; doek.height = beeld.height; }
    pen.drawImage(beeld, 0, 0);
  }
  let beurt = 0;
  venster.addEventListener('click', () => venster.close()); // ook ernaast en op de knop; Esc doet de browser zelf
  venster.addEventListener('keydown', e => e.stopPropagation()); // de pagina erachter reageert nog niet op toetsen
  venster.addEventListener('close', () => {
    cancelAnimationFrame(beurt);
    rest.then(r => [eerste, ...r].forEach(b => b.close()), () => {});
    setTimeout(() => { venster.remove(); stijl.remove(); }, FADE_MS);
  });

  let film = [], begin = null, vorige = 0;
  function teken(nu) {
    begin ??= nu;
    const k = Math.min(Math.floor((nu - begin) * fps / 1000), beelden.length); // de laatste is het eindbeeld
    if (k !== vorige) toon(film[vorige = k]);
    if (k < beelden.length) return void (beurt = requestAnimationFrame(teken));
    // Het eindbeeld blijft staan tot je op de knop klikt of op Esc of Enter drukt.
    setTimeout(() => {
      if (!venster.open) return;
      venster.append(verder);
      verder.focus();
    }, KNOP_MS);
  }
  toon(eerste);
  venster.showModal();
  try {
    const [r] = await Promise.all([rest, new Promise(klaar => setTimeout(klaar, WACHT_MS))]);
    if (!venster.open) return;
    film = [eerste, ...r];
    beurt = requestAnimationFrame(teken);
  } catch (e) {
    venster.close();
    throw e;
  }
})().catch(e => console.warn('De splash kon niet worden getoond.', e));
