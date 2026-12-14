// Hum-Dard website: language switch (shared with the app), mobile menu, scroll effects, APK size.
(() => {
  document.documentElement.classList.add('js');

  fetch('/build-info.json', { cache: 'no-store' }).then((r) => r.ok ? r.json() : null).then((info) => {
    if (!info) return;
    document.documentElement.dataset.humdardBuild = info.version || '';
    document.querySelectorAll('[data-build-version]').forEach((el) => {
      el.textContent = `${info.version || 'local'} · ${info.builtAt || ''}`;
    });
  }).catch(() => {});

  /** Contact details shown in the footer. Empty values are hidden. */
  const CONTACT = {
    phone: '+92 336 3635930',
    whatsapp: '',   // e.g. '923001234567' (digits only)
    email: '',      // e.g. 'help@humdard.pk'
  };

  // ── Language ────────────────────────────────────────────────────────────
  // The Flutter app stores its language in localStorage "flutter.lang" as a JSON string,
  // so a choice made here carries into the app at /app/ (and back).
  const KEY = 'flutter.lang';
  const TITLES = {
    en: 'Hum-Dard · ہم درد — Verified home physiotherapy in Pakistan',
    ur: 'ہم درد — گھر پر تصدیق شدہ فزیوتھراپی',
  };
  const stored = () => { try { return JSON.parse(localStorage.getItem(KEY) || 'null'); } catch { return null; } };
  let lang = stored() || ((navigator.language || '').toLowerCase().startsWith('ur') ? 'ur' : 'en');

  function applyLang(l) {
    lang = l === 'ur' ? 'ur' : 'en';
    const root = document.documentElement;
    root.lang = lang;
    root.dir = lang === 'ur' ? 'rtl' : 'ltr';
    document.title = TITLES[lang];
    document.querySelectorAll('[data-ur]').forEach((el) => {
      if (el.dataset.en === undefined) el.dataset.en = el.innerHTML;
      el.innerHTML = lang === 'ur' ? el.dataset.ur : el.dataset.en;
    });
    document.querySelectorAll('img[data-ur-src]').forEach((img) => {
      img.src = lang === 'ur' ? img.dataset.urSrc : img.dataset.enSrc;
    });
    // Keep the public website marketplace-wide even while legacy physio copy remains in content sections.
    const marketplaceCopy = {
      en: {
        eyebrow: 'Trusted healthcare across Pakistan · 136 cities',
        hero: 'Complete Healthcare, <em>Right at Your Doorstep.</em>',
        lead: 'Physiotherapy, MBBS consultations, mental-health support and dependable caregivers — choose the right professional for your needs, at home or online.',
        professional: 'For professionals',
      },
      ur: {
        eyebrow: 'پاکستان بھر میں قابلِ اعتماد صحت کی سہولت · 136 شہر',
        hero: 'آپ کی صحت، <em>آپ کی دہلیز پر۔</em>',
        lead: 'فزیوتھراپی، ایم بی بی ایس ڈاکٹر، ذہنی صحت اور نگہداشت — اپنی ضرورت کے مطابق ماہر کا انتخاب کریں، گھر پر یا آن لائن۔',
        professional: 'ماہرین کے لیے',
      },
    }[lang];
    document.title = lang === 'ur' ? 'ہم درد — مکمل صحت کی سہولت آپ کی دہلیز پر' : 'Hum-Dard — Complete Healthcare at Your Doorstep';
    const heroCopy = document.querySelector('.hero__copy');
    if (heroCopy) {
      const eyebrow = heroCopy.querySelector('.eyebrow span');
      const heading = heroCopy.querySelector('h1');
      const lead = heroCopy.querySelector('.lead');
      if (eyebrow) eyebrow.textContent = marketplaceCopy.eyebrow;
      if (heading) heading.innerHTML = marketplaceCopy.hero;
      if (lead) lead.textContent = marketplaceCopy.lead;
    }
    const professionalLink = document.querySelector('a[href="#physios"]');
    if (professionalLink) professionalLink.textContent = marketplaceCopy.professional;
    const feeNote = document.querySelector('.price__note');
    if (feeNote) feeNote.textContent = lang === 'ur'
      ? 'رجسٹریشن اور اسناد کی تصدیق مفت ہے۔ لیڈ فیس صرف نئے مریض کی کامیاب لیڈ قبول کرنے پر لاگو ہوتی ہے؛ بار بار سیشن مفت ہیں۔'
      : 'Registration and credential verification are free. A lead fee applies only when a professional accepts a chargeable successful new-patient lead; repeat sessions are free.';
    document.querySelectorAll('.specialty-cards .card').forEach((card, i) => {
      const slugs = ['physiotherapists', 'general-physicians', 'psychiatrists', 'caregivers'];
      card.setAttribute('href', `/app/#/patient/new?categorySlug=${slugs[i]}`);
    });
    const serviceCards = [
      { slug: 'general-physicians', image: '/assets/img/service-doctors.png', tag: ['Doctors', 'ڈاکٹرز'], title: ['Doctors & MBBS', 'ڈاکٹرز اور ایم بی بی ایس'], body: ['General medical advice at home or online from reviewed professionals.', 'گھر پر یا آن لائن تصدیق شدہ ڈاکٹر سے عمومی طبی مشورہ۔'], live: true },
      { slug: 'nurses', image: '/assets/img/service-nursing.png', tag: ['Nursing', 'نرسنگ'], title: ['Nurses & home care', 'نرسز اور ہوم کیئر'], body: ['Professional nursing support and approved home-care services.', 'پروفیشنل نرسنگ سپورٹ اور منظور شدہ ہوم کیئر سروسز۔'], live: false },
      { slug: 'physiotherapists', image: '/assets/img/hero-marketplace.png', tag: ['Movement', 'حرکت'], title: ['Physiotherapy', 'فزیوتھراپی'], body: ['Home rehabilitation, pain support and recovery with verified physiotherapists.', 'تصدیق شدہ فزیوتھراپسٹ کے ساتھ گھر پر بحالی اور درد کی مدد۔'], live: true },
      { slug: 'psychiatrists', image: '/assets/img/service-mental-health.png', tag: ['Mind & wellbeing', 'ذہنی صحت'], title: ['Psychiatry & psychology', 'نفسیات اور ذہنی صحت'], body: ['Confidential support from qualified mental-health professionals.', 'قابل ماہرین سے رازداری کے ساتھ ذہنی صحت کی مدد۔'], live: true },
      { slug: 'caregivers', image: 'https://images.pexels.com/photos/7551627/pexels-photo-7551627.jpeg?auto=compress&cs=tinysrgb&w=700', tag: ['Daily support', 'روزمرہ مدد'], title: ['Caregivers', 'کیئرگیورز'], body: ['Dependable non-clinical support for families and older adults.', 'خاندانوں اور بزرگوں کے لیے قابل اعتماد گھریلو مدد۔'], live: true },
      { slug: 'laboratory-services', image: 'https://images.pexels.com/photos/2280549/pexels-photo-2280549.jpeg?auto=compress&cs=tinysrgb&w=700', tag: ['Diagnostics', 'تشخیص'], title: ['Laboratory services', 'لیبارٹری سروسز'], body: ['Licensed partners and home sample collection as coverage expands.', 'لائسنس یافتہ پارٹنرز اور ہوم سیمپل کلیکشن۔'], live: false },
    ];
    document.querySelectorAll('#services .card').forEach((card, i) => {
      const item = serviceCards[i];
      if (!item) return;
      const img = card.querySelector('img'); const tag = card.querySelector('.tag'); const title = card.querySelector('h3'); const body = card.querySelector('p'); const more = card.querySelector('.more');
      if (img) { img.src = item.image; img.alt = item.title[0]; }
      if (tag) tag.textContent = item.tag[lang === 'ur' ? 1 : 0];
      if (title) title.textContent = item.title[lang === 'ur' ? 1 : 0];
      if (body) body.textContent = item.body[lang === 'ur' ? 1 : 0];
      if (more) more.textContent = item.live ? (lang === 'ur' ? 'ابھی بک کریں ←' : 'Book now →') : (lang === 'ur' ? 'جلد دستیاب ہوگا' : 'Coming soon');
      card.href = item.live ? `/app/#/patient/new?categorySlug=${item.slug}` : '#services';
    });
    document.querySelectorAll('.lang button').forEach((b) => {
      b.classList.toggle('on', b.dataset.lang === lang);
      b.setAttribute('aria-pressed', String(b.dataset.lang === lang));
    });
    renderContact();
  }
  document.querySelectorAll('.lang button').forEach((b) => b.addEventListener('click', () => {
    try { localStorage.setItem(KEY, JSON.stringify(b.dataset.lang)); } catch { /* private mode */ }
    applyLang(b.dataset.lang);
  }));

  // ── Contact (footer) ────────────────────────────────────────────────────
  function renderContact() {
    const box = document.getElementById('contact');
    if (!box) return;
    const ur = lang === 'ur';
    const rows = [];
    const icon = (id) => `<svg class="ic"><use href="#${id}"/></svg>`;
    if (CONTACT.phone) rows.push(`<a href="tel:${CONTACT.phone.replace(/[^+\d]/g, '')}">${icon('i-phone')}<span dir="ltr">${CONTACT.phone}</span></a>`);
    if (CONTACT.whatsapp) rows.push(`<a href="https://wa.me/${CONTACT.whatsapp}" target="_blank" rel="noopener">${icon('i-phone')}WhatsApp</a>`);
    if (CONTACT.email) rows.push(`<a href="mailto:${CONTACT.email}">${icon('i-help')}<span dir="ltr">${CONTACT.email}</span></a>`);
    if (!rows.length) rows.push(`<span>${icon('i-help')}${ur ? 'کوئی مسئلہ؟ ایپ پوچھے تو «ابھی نہیں» یا «مسئلہ رپورٹ کریں» دبائیں — ہماری ٹیم آپ کو کال کرے گی۔' : 'A problem with a visit? Tap “Not yet” or “Report issue” when the app asks — our team will call you.'}</span>`);
    rows.push(`<span>${icon('i-pin')}${ur ? 'پاکستان کے 136 شہر' : '136 cities across Pakistan'}</span>`);
    box.innerHTML = rows.join('');
  }

  // ── APK size ────────────────────────────────────────────────────────────
  fetch('/download/humdard.apk', { method: 'HEAD', cache: 'no-store' }).then((r) => {
    const n = Number(r.headers.get('content-length'));
    if (!r.ok || !n) return;
    const mb = `${Math.round(n / 1048576)} MB`;
    document.querySelectorAll('.apk-size').forEach((el) => {
      el.dataset.en = `Free APK · ${mb}`;
      el.dataset.ur = `مفت APK · <span dir="ltr">${mb}</span>`;
      el.innerHTML = lang === 'ur' ? el.dataset.ur : el.dataset.en;
    });
    document.querySelectorAll('.apk-size2').forEach((el) => { el.textContent = `Android 6+ · ${mb}`; });
  }).catch(() => {});

  // ── Header shadow, mobile menu, floating button ─────────────────────────
  const header = document.querySelector('.header');
  const fab = document.querySelector('.fab');
  const hero = document.querySelector('.hero');
  const onScroll = () => {
    header.classList.toggle('scrolled', scrollY > 8);
    if (fab && hero) fab.classList.toggle('show', scrollY > hero.offsetTop + hero.offsetHeight - 200);
  };
  addEventListener('scroll', onScroll, { passive: true });
  onScroll();

  const nav = document.getElementById('nav');
  const burger = document.getElementById('burger');
  const setMenu = (open) => {
    nav.classList.toggle('open', open);
    burger.innerHTML = `<svg class="ic"><use href="#${open ? 'i-x' : 'i-menu'}"/></svg>`;
    burger.setAttribute('aria-expanded', String(open));
    nav.inert = matchMedia('(max-width: 980px)').matches && !open;
  };
  burger.addEventListener('click', () => setMenu(!nav.classList.contains('open')));
  nav.querySelectorAll('a').forEach((a) => a.addEventListener('click', () => setMenu(false)));
  document.addEventListener('keydown', (event) => {
    if (event.key === 'Escape' && nav.classList.contains('open')) {
      setMenu(false);
      burger.focus();
    }
  });
  document.addEventListener('click', (event) => {
    const path = event.composedPath();
    if (!path.includes(nav) && !path.includes(burger)) setMenu(false);
  });
  matchMedia('(max-width: 980px)').addEventListener('change', () => setMenu(false));
  setMenu(false);

  // ── Reveal on scroll ────────────────────────────────────────────────────
  const items = document.querySelectorAll('.reveal');
  if ('IntersectionObserver' in window) {
    const io = new IntersectionObserver((entries) => entries.forEach((e) => {
      if (!e.isIntersecting) return;
      // small stagger for siblings that appear together
      const sibs = [...e.target.parentElement.children].filter((c) => c.classList.contains('reveal'));
      e.target.style.transitionDelay = `${Math.min(sibs.indexOf(e.target), 5) * 70}ms`;
      e.target.classList.add('in');
      io.unobserve(e.target);
    }), { threshold: 0.12, rootMargin: '0px 0px -40px 0px' });
    items.forEach((el) => io.observe(el));
  } else items.forEach((el) => el.classList.add('in'));

  document.getElementById('year').textContent = new Date().getFullYear();
  applyLang(lang);
})();
