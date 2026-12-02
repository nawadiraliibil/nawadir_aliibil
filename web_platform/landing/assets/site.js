// نوادر الإبل — الصفحة التعريفية. الصفحة تعمل كاملة دون هذا السكربت؛ هو للحركة فقط.
// مشي الجمل منقول من شاشة التحميل في اللوحة والتطبيق (web_platform/src/admin/splash/walk.ts) بالأرقام نفسها.
(function () {
  'use strict';

  var motion = window.matchMedia ? window.matchMedia('(prefers-reduced-motion: reduce)') : null;
  function reduced() { return !!(motion && motion.matches); }
  function onMotionChange(fn) {
    if (!motion) return;
    if (motion.addEventListener) motion.addEventListener('change', fn);
    else if (motion.addListener) motion.addListener(fn);
  }

  // ------------------------------------------------------------ مشي الجمل في الشعار
  var svg = document.getElementById('hero-emblem');
  var markEl = document.getElementById('mark');
  var upper = document.getElementById('upper');
  var animal = document.getElementById('animal');
  if (svg && markEl && upper && animal) {
    var MARK = markEl.getAttribute('d') || '';
    var legs = svg.querySelectorAll('.leg');
    var gustNodes = svg.querySelectorAll('.gust');
    var PERIOD = 2100;
    var TAU = 2 * Math.PI;

    // نقاط الرأس والرقبة: الكتف ثابت، ونقاط الوجه تدور معًا.
    var fixed = [];
    var joints = [];
    var end = 0;
    var re = /(-?[\d.]+),(-?[\d.]+)/g;
    var m;
    while ((m = re.exec(MARK)) !== null) {
      var x = Number(m[1]);
      var y = Number(m[2]);
      if (x <= 302 || y >= 295) continue;
      var u = Math.min(1, (x - 302) / 72) * Math.min(1, (295 - y) / 38);
      fixed.push(MARK.slice(end, m.index));
      joints.push({ x: x, y: y, w: u * u * (3 - 2 * u) });
      end = m.index + m[0].length;
    }
    var suffix = MARK.slice(end);

    var nodPath = function (phase) {
      var angle = 0.097 * Math.sin(TAU * 2 * phase - 0.48) + 0.021 * Math.sin(TAU * phase - 0.2) - 0.013;
      var forward = 3 * Math.sin(TAU * 2 * phase - 0.84);
      var c = Math.cos(angle) - 1;
      var s = Math.sin(angle);
      var out = '';
      for (var i = 0; i < joints.length; i++) {
        var j = joints[i];
        var dx = j.x - 314;
        var dy = j.y - 277;
        out += fixed[i] + (j.x + j.w * (dx * c - dy * s + forward)).toFixed(2) + ',' + (j.y + j.w * (dx * s + dy * c)).toFixed(2);
      }
      return out + suffix;
    };

    var GUSTS = [
      { x: 137, y: 380, travel: 85, rise: 8, delay: 0.17, opacity: 0.66 },
      { x: 424, y: 316, travel: 66, rise: 6, delay: 0.64, opacity: 0.58 },
      { x: 239, y: 421, travel: 54, rise: 10, delay: 0.91, opacity: 0.67 }
    ];
    var LEGS = [
      { back: true, root: [157, 295, 189, 298], foot: 170, offset: 0.46 },
      { back: false, root: [276, 313, 312, 299], foot: 312, offset: 0.58 },
      { back: true, root: [149, 294, 193, 297], foot: 162, offset: 0.96 },
      { back: false, root: [273, 315, 316, 299], foot: 296, offset: 0.08 }
    ];
    var RIDGE = [[100, 462], [125, 461], [150, 458], [175, 453], [200, 448.6], [225, 443], [250, 437.4], [275, 432.6], [300, 428.4], [325, 425], [350, 422.5], [375, 422]];

    var ground = function (x) {
      var i = -1;
      for (var k = 0; k < RIDGE.length; k++) if (RIDGE[k][0] >= x) { i = k; break; }
      if (i <= 0) return (i === 0 ? RIDGE[0] : RIDGE[RIDGE.length - 1])[1];
      var a = RIDGE[i - 1];
      var b = RIDGE[i];
      return a[1] + ((b[1] - a[1]) * (x - a[0])) / (b[0] - a[0]);
    };

    var legShape = function (leg, phase, bob) {
      var p = (phase + leg.offset) % 1;
      var stance = 0.6;
      var swing = Math.max(0, (p - stance) / (1 - stance));
      var lift = Math.pow(Math.sin(Math.PI * swing), 2);
      var reach = leg.back ? 30 : 33;
      var stride = p < stance ? Math.cos((Math.PI * p) / stance) : -Math.cos(Math.PI * swing);
      var x = leg.foot + reach * stride;
      var y = ground(x) - 3 - bob - 20 * lift;
      var a = leg.root[0], ay = leg.root[1], b = leg.root[2], by = leg.root[3];
      var mid = (a + b) / 2;
      var knee = mid + (x - mid) * 0.48 + (leg.back ? -13 : 1) + (leg.back ? 7 : 15) * lift;
      var ky = ay + (y - ay) * 0.44 - 7 * lift;
      var ankle = x - (leg.back ? 9 : 6) - 8 * lift;
      var hy = y - 21 - 5 * lift;
      var rear = leg.back ? 7 : 5;
      return [
        'M', a, ay, 'C', a - 2, ay + 16, knee - 8, ky - 12, knee - rear, ky,
        'S', ankle - 5, hy - 6, ankle - 3, hy, 'Q', ankle - 2, hy + 5, x - 6, y - 8,
        'Q', x - 9, y - 1, x - 3, y, 'Q', x + 9, y + 1, x + 15, y - 2,
        'Q', x + 17, y - 6, x + 8, y - 10, 'Q', ankle + 3, hy + 4, ankle + 5, hy,
        'L', knee + 7, ky + 5, 'Q', knee + 10, ky, knee + 9, ky - 7,
        'C', knee + 9, ky - 16, b - 4, by + 16, b, by
      ].join(' ');
    };

    var paint = function (t) {
      var phase = (t % PERIOD) / PERIOD;
      upper.setAttribute('d', nodPath(phase));
      for (var g = 0; g < GUSTS.length && g < gustNodes.length; g++) {
        var G = GUSTS[g];
        var p = (phase + G.delay) % 1;
        gustNodes[g].setAttribute('transform', 'translate(' + (G.x - G.travel * p).toFixed(2) + ' ' + (G.y - G.rise * Math.sin(Math.PI * p)).toFixed(2) + ')');
        gustNodes[g].setAttribute('opacity', (G.opacity * Math.pow(Math.sin(Math.PI * p), 2)).toFixed(3));
      }
      var bob = 1.9 * Math.sin(TAU * 2 * phase) - 1;
      animal.setAttribute('transform', 'translate(0 ' + bob + ')');
      for (var l = 0; l < LEGS.length && l < legs.length; l++) legs[l].setAttribute('d', legShape(LEGS[l], phase, bob));
    };

    var raf = 0;
    var inView = true;
    var frame = function (t) { paint(t); raf = requestAnimationFrame(frame); };
    var sync = function () {
      cancelAnimationFrame(raf);
      var on = !reduced() && joints.length > 0;
      if (on) paint(performance.now());
      svg.classList.toggle('is-walking', on);
      if (on && inView && !document.hidden) raf = requestAnimationFrame(frame);
    };
    onMotionChange(sync);
    document.addEventListener('visibilitychange', sync);
    if ('IntersectionObserver' in window) {
      new IntersectionObserver(function (entries) {
        inView = entries[entries.length - 1].isIntersecting;
        sync();
      }).observe(svg);
    }
    sync();
  }

  // ------------------------------------------------------------ ظهور الأقسام عند الوصول إليها
  var items = document.querySelectorAll('[data-reveal]');
  if (items.length && 'IntersectionObserver' in window && !reduced()) {
    var io = new IntersectionObserver(function (entries) {
      entries.forEach(function (e) {
        if (e.isIntersecting) {
          e.target.classList.add('is-in');
          io.unobserve(e.target);
        }
      });
    }, { rootMargin: '0px 0px -6% 0px', threshold: 0.08 });
    var fold = window.innerHeight;
    items.forEach(function (el) {
      // ما يظهر الآن على الشاشة يبقى ظاهرًا كما هو؛ الإخفاء المؤقت لما تحتها فقط.
      if (el.getBoundingClientRect().top > fold) {
        el.classList.add('pre-reveal');
        io.observe(el);
      }
    });
  }

  // ------------------------------------------------------------ عمق خفيف للكثبان مع التمرير
  var far = document.querySelector('.dune-far');
  var mid = document.querySelector('.dune-mid');
  if (far && mid) {
    var ticking = false;
    var apply = function () {
      ticking = false;
      if (reduced()) {
        far.style.transform = '';
        mid.style.transform = '';
        return;
      }
      var yv = Math.min(window.scrollY, window.innerHeight);
      // الطبقة الأبعد تتأخر أكثر، فيبدو العمق.
      far.style.transform = 'translateY(' + (yv * 0.06).toFixed(1) + 'px)';
      mid.style.transform = 'translateY(' + (yv * 0.03).toFixed(1) + 'px)';
    };
    window.addEventListener('scroll', function () {
      if (!ticking) {
        ticking = true;
        requestAnimationFrame(apply);
      }
    }, { passive: true });
    onMotionChange(apply);
  }
})();
