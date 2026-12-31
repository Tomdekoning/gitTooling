// De splash bij het starten: een kort filmpje, het eindbeeld en een fade-out, in een venster boven de pagina.
// maak-console.js zet dit bestand als laatste stuk code in de work-console-splash-varianten, met ervoor
// window.WORK_SPLASH = { naam, breed, fps, beelden, eind }: WebP-beelden in base64, uit gemiddeld.json, goed.json of hoog.json.
// Het is een los script: gaat hier iets mis, dan werkt de pagina gewoon.
(async () => {
  const { fps, beelden, eind } = window.WORK_SPLASH;
  delete window.WORK_SPLASH;
  const EIND_MS = 1000, FADE_MS = 1500;

  // Rechtstreeks uit het geheugen en niet via <img>, zodat het niet afhangt van wat DevOps aan afbeeldingen toestaat.
  // Alles vooraf, zodat er tijdens het afspelen niets hapert.
  const laad = b64 => createImageBitmap(new Blob([Uint8Array.from(atob(b64), c => c.charCodeAt(0))], { type: 'image/webp' }));
  const film = await Promise.all([...beelden, eind].map(laad));

  const stijl = document.createElement('style');
  stijl.textContent = `
    #splash { width: 500px; max-width: calc(100vw - 32px); padding: 0; border: 0; border-radius: 12px; overflow: hidden; background: #003737; box-shadow: 0 24px 64px #0008; cursor: pointer; outline: none; }
    #splash[open] { animation: splash-in .2s ease-out; }
    #splash::backdrop { background: #003737b3; }
    #splash.weg, #splash.weg::backdrop { opacity: 0; transition: opacity ${FADE_MS}ms ease-in; }
    #splash canvas { display: block; width: 100%; aspect-ratio: 16 / 9; }
    #splash button { position: absolute; top: 8px; right: 8px; width: 36px; height: 36px; padding: 0; border: 0; border-radius: 50%; background: #0008; color: #fff; font-size: 22px; line-height: 1; cursor: pointer; }
    @keyframes splash-in { from { opacity: 0; transform: scale(.96); } }`;
  const venster = document.createElement('dialog'), doek = document.createElement('canvas'), sluit = document.createElement('button');
  venster.id = 'splash';
  venster.setAttribute('aria-label', 'Splash');
  sluit.setAttribute('aria-label', 'Sluiten');
  sluit.textContent = '×';
  venster.append(doek, sluit);
  document.head.append(stijl);
  document.body.append(venster);

  const pen = doek.getContext('2d');
  function toon(beeld) {
    if (doek.width !== beeld.width) { doek.width = beeld.width; doek.height = beeld.height; }
    pen.drawImage(beeld, 0, 0);
  }
  let beurt = 0;
  venster.addEventListener('click', () => venster.close()); // ook ernaast en op het kruisje; Esc doet de browser zelf
  venster.addEventListener('keydown', e => e.stopPropagation()); // de pagina erachter reageert nog niet op toetsen
  venster.addEventListener('close', () => {
    cancelAnimationFrame(beurt);
    film.forEach(b => b.close());
    venster.remove();
    stijl.remove();
  });

  const fadeVanaf = beelden.length * 1000 / fps + EIND_MS;
  let begin = null, vorige = 0;
  function teken(nu) {
    begin ??= nu;
    const t = nu - begin, k = Math.min(Math.floor(t * fps / 1000), beelden.length); // de laatste is het eindbeeld
    if (k !== vorige) toon(film[vorige = k]);
    if (t >= fadeVanaf) venster.classList.add('weg');
    if (t >= fadeVanaf + FADE_MS) return venster.close();
    beurt = requestAnimationFrame(teken);
  }
  toon(film[0]);
  venster.showModal();
  beurt = requestAnimationFrame(teken);
})().catch(e => console.warn('De splash kon niet worden getoond.', e));
