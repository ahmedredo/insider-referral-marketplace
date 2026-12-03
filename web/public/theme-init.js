// Applies the saved theme before the app starts, so the page never flashes the wrong colors.
(function () {
  try {
    // dark unless light was picked
    document.documentElement.setAttribute('data-theme', localStorage.getItem('ir.theme') === 'light' ? 'light' : 'dark');
  } catch (e) { document.documentElement.setAttribute('data-theme', 'dark'); }
})();
