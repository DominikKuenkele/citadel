// Importing BibTeX into the library: pasted anywhere outside a text field, or from a file.
// With a group open, the entries go into it. The page reloads to show them, and the summary
// is shown once it has.
(function () {
  function notice(text, done) {
    var old = document.getElementById('import-notice');
    if (old) old.remove();
    var note = document.createElement('div');
    note.id = 'import-notice';
    note.className = 'mb-4 rounded-md border px-3 py-2 text-sm whitespace-pre-line ' +
      (done ? 'border-emerald-300 bg-emerald-50 text-emerald-800 dark:border-emerald-700 dark:bg-emerald-950 dark:text-emerald-200'
            : 'border-blue-300 bg-blue-50 text-blue-800 dark:border-blue-700 dark:bg-blue-950 dark:text-blue-200');
    note.textContent = text;
    var main = document.querySelector('main section');
    if (main) main.prepend(note);
  }

  var shown = null;
  try { shown = sessionStorage.getItem('import-summary'); sessionStorage.removeItem('import-summary'); } catch (e) {}
  if (shown) notice(shown, true);

  function importText(text) {
    var group = new URLSearchParams(location.search).get('group') || '';
    var body = new URLSearchParams({ bibtex: text, group: group });
    var entries = (text.match(/@(?!comment|string|preamble)\w+\s*[{(]/gi) || []).length;
    notice('Importing ' + entries + (entries === 1 ? ' entry' : ' entries') + '… a whole library can take a little while.', false);
    document.body.style.cursor = 'progress';
    fetch('/library/import', { method: 'POST', body: body })
      .then(function (r) { return r.text().then(function (t) { return { ok: r.ok, text: t }; }); })
      .then(function (answer) {
        document.body.style.cursor = '';
        if (!answer.ok) { notice(answer.text, false); return; }
        try { sessionStorage.setItem('import-summary', answer.text); } catch (e) {}
        location.reload();
      }, function () { document.body.style.cursor = ''; alert('Citadel could not be reached; try again.'); });
  }

  document.addEventListener('paste', function (e) {
    var target = e.target;
    if (target.closest && target.closest('input, textarea, [contenteditable]')) return;
    var text = (e.clipboardData || window.clipboardData).getData('text');
    if (!/@\w+\s*[{(]/.test(text)) return;
    e.preventDefault();
    importText(text);
  });

  document.addEventListener('change', function (e) {
    if (!e.target.matches || !e.target.matches('input[data-import-bibtex]') || !e.target.files[0]) return;
    e.target.files[0].text().then(importText);
    e.target.value = '';
  });
})();
