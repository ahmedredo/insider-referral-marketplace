// Applies the saved theme before the app starts, so the page never flashes the wrong colors.
(function () {
  try {
    var t = localStorage.getItem('ir.theme');
    if (t === 'light' || t === 'dark') document.documentElement.setAttribute('data-theme', t);
  } catch (e) { /* storage blocked: follow the system setting */ }
})();
