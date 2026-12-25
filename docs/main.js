/* Transcriptor para Mac · página de presentación (sin dependencias) */
(() => {
  'use strict';

  const PAGE_URL = 'https://gerardohmx.github.io/transcriptor-mac/';
  const SHARE_TEXT = 'Transcriptor para Mac: tus llamadas por escrito, con permiso de todos y sin que el audio salga de tu equipo. Gratis.';
  const REPO_API = 'https://api.github.com/repos/GerardoHMX/transcriptor-mac/releases/latest';
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const $ = (s, r = document) => r.querySelector(s);
  const $$ = (s, r = document) => [...r.querySelectorAll(s)];
  const clamp = (v, a, b) => Math.min(b, Math.max(a, v));

  // ---------------------------------------------------------------------------
  // Utilidades de canvas
  // ---------------------------------------------------------------------------
  function setupCanvas(cv) {
    const ctx = cv.getContext('2d');
    const fit = () => {
      const dpr = Math.min(window.devicePixelRatio || 1, 2);
      const r = cv.getBoundingClientRect();
      cv.width = Math.max(1, Math.round(r.width * dpr));
      cv.height = Math.max(1, Math.round(r.height * dpr));
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      cv._w = r.width; cv._h = r.height;
    };
    fit();
    new ResizeObserver(fit).observe(cv);
    return ctx;
  }
  /** Ejecuta `draw` sólo mientras el elemento está en pantalla. */
  function animateWhileVisible(el, draw) {
    let visible = false, raf = 0;
    const loop = t => { draw(t); if (visible) raf = requestAnimationFrame(loop); };
    new IntersectionObserver(([e]) => {
      visible = e.isIntersecting;
      cancelAnimationFrame(raf);
      if (visible) raf = requestAnimationFrame(loop);
    }, { rootMargin: '100px' }).observe(el);
    if (reduceMotion) requestAnimationFrame(t => draw(t));
  }

  // ---------------------------------------------------------------------------
  // Hero: las dos pistas de una llamada, por turnos
  // ---------------------------------------------------------------------------
  (() => {
    const cv = $('#heroWave'); if (!cv) return;
    const ctx = setupCanvas(cv);
    // Quién habla cambia cada pocos segundos; los tramos se mezclan con suavidad.
    const voz = (s, fase) => clamp(Math.sin(s * 0.9 + fase) * 1.6 + 0.35, 0.05, 1);
    const pista = (t, y, alto, color, fase, nombre) => {
      const w = cv._w, paso = 9;
      ctx.fillStyle = color;
      for (let x = 0; x < w; x += paso) {
        const s = t / 1000 + x / 260;
        const forma = Math.abs(Math.sin(s * 7.3 + fase) * Math.sin(s * 3.1) + Math.sin(s * 12.7) * 0.4) / 1.4;
        const h = Math.max(3, alto * forma * voz(s, fase));
        ctx.globalAlpha = 0.25 + 0.75 * (x / w);
        ctx.beginPath(); ctx.roundRect(x, y - h / 2, 5, h, 2.5); ctx.fill();
      }
      ctx.globalAlpha = 1;
      ctx.font = '600 13px -apple-system, system-ui, sans-serif';
      ctx.fillText(nombre, 0, y - alto / 2 - 6);
    };
    animateWhileVisible(cv, t => {
      const h = cv._h;
      ctx.clearRect(0, 0, cv._w, h);
      pista(t, h * 0.3, h * 0.36, '#6FB1FF', 0, 'Yo');
      pista(t, h * 0.78, h * 0.36, '#6FD99A', Math.PI, 'Los demás');
    });
  })();

  // ---------------------------------------------------------------------------
  // Permisos: las mismas reglas que aplica la app
  // ---------------------------------------------------------------------------
  (() => {
    const caja = $('#people'), veredicto = $('#verdict'); if (!caja) return;
    const valor = (persona, tema) => $(`[data-ask="${tema}"] [aria-pressed="true"]`, persona)?.dataset.v;
    const lista = n => new Intl.ListFormat('es', { type: 'conjunction' }).format(n);
    const actualizar = () => {
      const personas = $$('.person', caja);
      const sin = tema => personas.filter(p => valor(p, tema) !== 'si').map(p => p.dataset.name);
      const faltan = sin('texto'), audio = sin('audio');
      veredicto.dataset.ok = faltan.length ? 'no' : 'si';
      $('b', veredicto).textContent = faltan.length ? 'No se puede grabar' : 'Ya puedes empezar a grabar';
      $('span', veredicto).textContent = faltan.length
        ? `Falta el permiso de ${lista(faltan)} para transcribir.`
        : audio.length ? `El audio se borrará. Falta el permiso de ${lista(audio)} para conservarlo.` : 'Todos aceptaron: el audio se conservará junto a la transcripción.';
    };
    caja.addEventListener('click', e => {
      const boton = e.target.closest('button[data-v]'); if (!boton) return;
      $$('button', boton.parentElement).forEach(b => b.setAttribute('aria-pressed', String(b === boton)));
      actualizar();
    });
    actualizar();
  })();

  // ---------------------------------------------------------------------------
  // Transcripción de ejemplo (ficticia)
  // ---------------------------------------------------------------------------
  (() => {
    const caja = $('#script'), opciones = $('#scriptChips'); if (!caja) return;
    const YO = 'var(--blue)', LADO = 'var(--green)';
    const EJEMPLOS = {
      'Por turnos': [
        ['00:42', 'Ana', '¿Ya quedó el cartel de la feria?'],
        ['00:46', 'Carla', 'Sí, lo imprimen mañana.', YO],
        [null, 'Pausa (00:18)'],
        ['01:20', 'Ana', 'Perfecto. Entonces lo colgamos el viernes.'],
        ['01:25', 'Carla', 'Yo llevo la escalera.', YO],
      ],
      'Español e inglés': [
        ['02:10', 'Ana', 'I’ll review it tonight y te aviso mañana.'],
        ['02:15', 'Carla', 'Va. Solo falta el feedback de los textos.', YO],
        ['02:19', 'Ana', 'Sounds good. ¿Lo publicamos el lunes?'],
      ],
      'Alguien a mi lado': [
        ['03:02', 'Carla', 'Luis está aquí conmigo.', YO],
        ['03:05', 'Luis', 'Hola, Ana. Yo me encargo de las fotos.', LADO],
        ['03:09', 'Ana', 'Qué bueno. ¿Las tienes para el jueves?'],
        ['03:13', 'Luis', 'Sí, sin problema.', LADO],
      ],
    };
    let turno = 0;
    const mostrar = async nombre => {
      const mio = ++turno;
      $$('button', opciones).forEach(b => b.setAttribute('aria-pressed', String(b.textContent === nombre)));
      caja.replaceChildren();
      for (const [hora, quien, texto, color] of EJEMPLOS[nombre]) {
        const li = document.createElement('li');
        if (hora === null) { li.className = 'pause'; li.textContent = quien; } else {
          const t = document.createElement('time'), b = document.createElement('b'), p = document.createElement('p');
          t.textContent = hora; b.textContent = quien; p.textContent = texto;
          if (color) b.style.setProperty('--c', color);
          li.append(t, b, p);
        }
        caja.append(li);
        if (!reduceMotion) await new Promise(r => setTimeout(r, 650));
        if (mio !== turno) return;
      }
    };
    for (const nombre of Object.keys(EJEMPLOS)) {
      const b = document.createElement('button');
      b.className = 'chip'; b.type = 'button'; b.textContent = nombre;
      b.addEventListener('click', () => mostrar(nombre));
      opciones.append(b);
    }
    const io = new IntersectionObserver(([e]) => { if (e.isIntersecting) { io.disconnect(); mostrar('Por turnos'); } }, { threshold: 0.3 });
    io.observe(caja);
  })();

  // ---------------------------------------------------------------------------
  // Scroll: navegación, parallax, inclinación de la captura y pasos
  // ---------------------------------------------------------------------------
  const nav = $('#nav');
  const layers = $$('[data-speed]').map(el => ({ el, speed: +el.dataset.speed, host: el.closest('section') || document.body }));
  const tilt = $('#tilt'), showcase = $('#app');
  const stepsBox = $('#steps'), steps = $$('.step');

  let ticking = false;
  function onScroll() {
    ticking = false;
    const y = window.scrollY, vh = window.innerHeight;
    nav.classList.toggle('scrolled', y > 10);
    if (reduceMotion) return;

    for (const l of layers) {
      const top = l.host.offsetTop;
      if (y + vh < top - 200 || y > top + l.host.offsetHeight + 200) continue;
      l.el.style.transform = `translate3d(0, ${((y - top) * l.speed).toFixed(1)}px, 0)`;
    }
    if (tilt && showcase) {
      const r = showcase.getBoundingClientRect();
      const p = clamp((vh * 0.95 - r.top) / (vh * 0.75), 0, 1);
      const e = 1 - Math.pow(1 - p, 2);
      tilt.style.setProperty('--rx', `${(24 * (1 - e)).toFixed(2)}deg`);
      tilt.style.setProperty('--sc', (0.9 + 0.1 * e).toFixed(3));
      tilt.style.setProperty('--shine', (0.6 * (1 - e)).toFixed(2));
    }
    if (stepsBox) {
      const r = stepsBox.getBoundingClientRect();
      stepsBox.style.setProperty('--progress', clamp((vh * 0.55 - r.top) / r.height, 0, 1).toFixed(3));
      steps.forEach(s => s.classList.toggle('active', s.getBoundingClientRect().top < vh * 0.6));
    }
  }
  window.addEventListener('scroll', () => { if (!ticking) { ticking = true; requestAnimationFrame(onScroll); } }, { passive: true });
  window.addEventListener('resize', onScroll);
  onScroll();
  if (reduceMotion) steps.forEach(s => s.classList.add('active'));

  // Aparición de elementos
  const revealIO = new IntersectionObserver(entries => {
    entries.forEach(e => { if (e.isIntersecting) { e.target.classList.add('in'); revealIO.unobserve(e.target); } });
  }, { threshold: 0.12, rootMargin: '0px 0px -40px 0px' });
  $$('.reveal').forEach(el => revealIO.observe(el));

  // Parallax con el puntero sobre la captura
  if (!reduceMotion && tilt && window.matchMedia('(pointer: fine)').matches) {
    tilt.addEventListener('pointermove', e => {
      const r = tilt.getBoundingClientRect();
      const px = (e.clientX - r.left) / r.width - 0.5, py = (e.clientY - r.top) / r.height - 0.5;
      tilt.style.translate = `${(px * 8).toFixed(1)}px ${(py * 8).toFixed(1)}px`;
    });
    tilt.addEventListener('pointerleave', () => { tilt.style.translate = ''; });
  }

  // ---------------------------------------------------------------------------
  // Compartir
  // ---------------------------------------------------------------------------
  const toast = $('#toast');
  let toastTimer = 0;
  const showToast = msg => {
    toast.textContent = msg; toast.classList.add('show');
    clearTimeout(toastTimer); toastTimer = setTimeout(() => toast.classList.remove('show'), 2200);
  };
  const url = encodeURIComponent(PAGE_URL), text = encodeURIComponent(SHARE_TEXT);
  const NETS = {
    whatsapp: `https://wa.me/?text=${text}%20${url}`,
    x: `https://twitter.com/intent/tweet?text=${text}&url=${url}`,
    facebook: `https://www.facebook.com/sharer/sharer.php?u=${url}`,
    linkedin: `https://www.linkedin.com/sharing/share-offsite/?url=${url}`,
    telegram: `https://t.me/share/url?url=${url}&text=${text}`,
    email: `mailto:?subject=${encodeURIComponent('Transcriptor para Mac')}&body=${text}%0A%0A${url}`,
  };
  $$('[data-net]').forEach(a => { a.href = NETS[a.dataset.net]; });

  async function copyLink() {
    try {
      await navigator.clipboard.writeText(PAGE_URL);
    } catch {
      const input = $('#shareUrl'); input.value = PAGE_URL; input.select(); document.execCommand('copy');
    }
    showToast('Enlace copiado');
  }
  $$('[data-copy]').forEach(b => b.addEventListener('click', copyLink));

  const sheet = $('#shareSheet');
  let lastFocus = null;
  const openSheet = () => {
    lastFocus = document.activeElement;
    $('#shareUrl').value = PAGE_URL;
    sheet.hidden = false;
    $('[data-close]', sheet).focus();
  };
  const closeSheet = () => { sheet.hidden = true; if (lastFocus) lastFocus.focus(); };
  $$('[data-share]').forEach(b => b.addEventListener('click', async () => {
    if (navigator.share) {
      try { await navigator.share({ title: 'Transcriptor para Mac', text: SHARE_TEXT, url: PAGE_URL }); return; }
      catch (err) { if (err && err.name === 'AbortError') return; }
    }
    openSheet();
  }));
  $('[data-close]', sheet).addEventListener('click', closeSheet);
  sheet.addEventListener('click', e => { if (e.target === sheet) closeSheet(); });
  document.addEventListener('keydown', e => { if (e.key === 'Escape' && !sheet.hidden) closeSheet(); });

  // ---------------------------------------------------------------------------
  // Versión publicada (se lee del último release; si falla, queda el texto fijo)
  // ---------------------------------------------------------------------------
  fetch(REPO_API, { headers: { Accept: 'application/vnd.github+json' } })
    .then(r => (r.ok ? r.json() : Promise.reject()))
    .then(rel => {
      const dmg = (rel.assets || []).find(a => a.name.endsWith('.dmg'));
      const version = (rel.tag_name || '').replace(/^v/, '');
      const date = rel.published_at ? new Date(rel.published_at).toLocaleDateString('es-MX', { day: 'numeric', month: 'long', year: 'numeric' }) : '';
      const size = dmg ? `${(dmg.size / 1048576).toFixed(1)} MB` : '';
      const meta = $('[data-release-meta]');
      if (meta && version) meta.textContent = `Versión ${version}` + (size ? ` · .dmg de ${size}` : '') + (date ? ` · ${date}` : '');
      if (dmg) $$('[data-download]').forEach(a => { a.href = dmg.browser_download_url; });
    })
    .catch(() => {});
})();
