// صفحات السياسات: زرا نسخ الرابط والطباعة (ADMIN-POLICIES-20261216). الصفحة تعمل دونه،
// والزران مخفيان حتى يتأكد هذا الملف من أن المتصفح يدعمهما. لا سكربت مضمَّن (سياسة المحتوى).
(function () {
  'use strict';
  var box = document.querySelector('[data-doc-actions]');
  if (!box) return;
  var status = box.querySelector('.doc-status');
  var timer = 0;

  function say(text) {
    if (!status) return;
    status.textContent = text;
    clearTimeout(timer);
    timer = setTimeout(function () {
      status.textContent = '';
    }, 3500);
  }

  var copy = box.querySelector('[data-copy-link]');
  if (copy) {
    if (navigator.clipboard && window.isSecureContext) {
      copy.addEventListener('click', function () {
        var canonical = document.querySelector('link[rel="canonical"]');
        var url = canonical ? canonical.href : location.origin + location.pathname;
        navigator.clipboard.writeText(url).then(
          function () {
            say('نُسخ الرابط.');
          },
          function () {
            say('تعذر النسخ. انسخ الرابط من شريط العنوان.');
          },
        );
      });
    } else {
      copy.remove();
    }
  }

  var print = box.querySelector('[data-print]');
  if (print) {
    if (typeof window.print === 'function') {
      print.addEventListener('click', function () {
        window.print();
      });
    } else {
      print.remove();
    }
  }

  box.hidden = false;
})();
