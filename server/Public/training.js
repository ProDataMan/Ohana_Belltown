// Staff Training page (/training.html): Yoshi drawings, the phone
// screenshot slideshows (each slide's data-tap="x,y" draws a pulsing tap
// at that spot, in % of the screenshot), sections that slide in as you
// scroll, and per-device progress (lessons ticked "Got it" and to-do items
// checked off, kept in localStorage).

(function () {
  const reduceMotion = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
  const store = {
    get(key, fallback) {
      try {
        return JSON.parse(localStorage.getItem(key)) ?? fallback;
      } catch {
        return fallback;
      }
    },
    set(key, value) {
      try {
        localStorage.setItem(key, JSON.stringify(value));
      } catch {}
    },
  };

  // Yoshi wherever the page asks for him.
  document.querySelectorAll('[data-yoshi]').forEach((el) => {
    if (!window.ohanaYoshi) return;
    el.outerHTML = window.ohanaYoshi.svg(el.dataset.yoshi, '');
  });

  // Phone slideshows: a phone frame, one screenshot at a time, a caption,
  // dots, and back/next. Auto-advances every 4.5s while on screen, pauses
  // when the person taps a control.
  document.querySelectorAll('.phone-show').forEach((show) => {
    const figures = Array.from(show.querySelectorAll('figure'));
    const frame = document.createElement('div');
    frame.className = 'phone-frame';
    const screen = document.createElement('div');
    screen.className = 'phone-screen';
    frame.appendChild(screen);
    figures.forEach((figure) => {
      const slide = document.createElement('div');
      slide.className = 'phone-slide';
      slide.appendChild(figure.querySelector('img'));
      if (figure.dataset.tap) {
        const [x, y] = figure.dataset.tap.split(',').map(Number);
        const tap = document.createElement('span');
        tap.className = 'phone-tap';
        tap.style.left = `${x}%`;
        tap.style.top = `${y}%`;
        tap.setAttribute('aria-hidden', 'true');
        slide.appendChild(tap);
      }
      slide.caption = figure.querySelector('figcaption').innerHTML;
      screen.appendChild(slide);
    });
    const caption = document.createElement('p');
    caption.className = 'phone-caption';
    caption.setAttribute('aria-live', 'polite');
    const controls = document.createElement('div');
    controls.className = 'phone-controls';
    const slides = Array.from(screen.children);
    controls.innerHTML = `
      <button type="button" class="phone-prev" aria-label="Previous screen">&lsaquo;</button>
      <span class="phone-dots">${slides.map((_, i) => `<button type="button" class="phone-dot" aria-label="Screen ${i + 1} of ${slides.length}"></button>`).join('')}</span>
      <button type="button" class="phone-next" aria-label="Next screen">&rsaquo;</button>
    `;
    if (slides.length < 2) controls.hidden = true;
    figures.forEach((figure) => figure.remove());
    show.append(frame, caption, controls);

    let current = 0;
    let paused = reduceMotion;
    let visible = false;
    const dots = Array.from(controls.querySelectorAll('.phone-dot'));
    const go = (index) => {
      current = (index + slides.length) % slides.length;
      slides.forEach((slide, i) => slide.classList.toggle('is-active', i === current));
      dots.forEach((dot, i) => dot.setAttribute('aria-current', i === current ? 'true' : 'false'));
      caption.innerHTML = slides[current].caption;
    };
    go(0);
    controls.querySelector('.phone-prev').addEventListener('click', () => { paused = true; go(current - 1); });
    controls.querySelector('.phone-next').addEventListener('click', () => { paused = true; go(current + 1); });
    dots.forEach((dot, i) => dot.addEventListener('click', () => { paused = true; go(i); }));
    new IntersectionObserver((entries) => {
      visible = entries[0].isIntersecting;
    }, { threshold: 0.4 }).observe(frame);
    setInterval(() => {
      if (!paused && visible && slides.length > 1 && document.visibilityState === 'visible') go(current + 1);
    }, 4500);
  });

  // Sections slide in as they scroll into view.
  const reveals = document.querySelectorAll('.reveal');
  if (reduceMotion || !('IntersectionObserver' in window)) {
    reveals.forEach((el) => el.classList.add('is-visible'));
  } else {
    const observer = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        if (!entry.isIntersecting) return;
        entry.target.classList.add('is-visible');
        observer.unobserve(entry.target);
      });
    }, { threshold: 0.08 });
    reveals.forEach((el) => observer.observe(el));
  }

  // Lessons done ("Got it") and the progress bar.
  const LESSONS_KEY = 'ohana_training_done';
  const lessons = Array.from(document.querySelectorAll('.lesson'));
  const done = new Set(store.get(LESSONS_KEY, []));
  const paintProgress = () => {
    const count = lessons.filter((l) => done.has(l.dataset.lesson)).length;
    document.getElementById('training-progress-fill').style.width = `${(count / lessons.length) * 100}%`;
    document.getElementById('training-progress-text').textContent = count === lessons.length
      ? `All ${lessons.length} lessons done. Shoots, brah! 🤙`
      : `${count} of ${lessons.length} lessons done`;
    lessons.forEach((lesson) => {
      const isDone = done.has(lesson.dataset.lesson);
      lesson.classList.toggle('is-done', isDone);
      const button = lesson.querySelector('.lesson-done');
      button.textContent = isDone ? '✓ Done (tap to undo)' : 'Got it';
      const link = document.querySelector(`.training-chapters a[href="#${lesson.id}"]`);
      if (link) link.classList.toggle('is-done', isDone);
    });
  };
  lessons.forEach((lesson) => {
    lesson.querySelector('.lesson-done').addEventListener('click', () => {
      const id = lesson.dataset.lesson;
      if (done.has(id)) {
        done.delete(id);
      } else {
        done.add(id);
        const next = lessons[lessons.indexOf(lesson) + 1] || document.getElementById('checklist');
        setTimeout(() => next.scrollIntoView({ behavior: reduceMotion ? 'auto' : 'smooth', block: 'start' }), 350);
      }
      store.set(LESSONS_KEY, [...done]);
      paintProgress();
    });
  });
  paintProgress();

  // Yosh's to-do checkboxes.
  const TODO_KEY = 'ohana_training_todo';
  const todos = new Set(store.get(TODO_KEY, []));
  document.querySelectorAll('[data-todo]').forEach((item) => {
    const box = item.querySelector('input[type="checkbox"]');
    box.checked = todos.has(item.dataset.todo);
    item.classList.toggle('is-done', box.checked);
    box.addEventListener('change', () => {
      if (box.checked) todos.add(item.dataset.todo);
      else todos.delete(item.dataset.todo);
      item.classList.toggle('is-done', box.checked);
      store.set(TODO_KEY, [...todos]);
    });
  });
})();
