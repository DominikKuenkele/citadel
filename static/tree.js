// The library's group tree: drag groups to order and nest them, drop papers onto groups,
// and add, rename and delete groups in place. Changes that reshape the tree reload the page,
// so it shows what is stored; refusals come back with their reason.
(function () {
  var tree = document.getElementById('group-tree');
  if (!tree || !window.Sortable) return;
  var paperType = 'application/x-citadel-paper';
  var hover = ['bg-blue-100', 'ring-2', 'ring-blue-400'];

  function post(url, data) {
    return fetch(url, { method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' }, body: new URLSearchParams(data) });
  }
  function reloadOrExplain(response) {
    if (response.ok) location.reload();
    else response.text().then(function (reason) { alert(reason); location.reload(); });
  }

  tree.querySelectorAll('ul.group-list').forEach(function (list) {
    new Sortable(list, {
      group: 'groups', animation: 150, fallbackOnBody: true, swapThreshold: 0.65, emptyInsertThreshold: 8,
      filter: 'input, button', preventOnFilter: false,
      onEnd: function (e) {
        if (e.from === e.to && e.oldIndex === e.newIndex) return;
        post('/library/groups/' + e.item.dataset.groupId + '/move', { parent: e.to.dataset.parent, position: e.newIndex })
          .then(function (r) { if (!r.ok) reloadOrExplain(r); });
      }
    });
  });

  // An input in place of a row: Enter saves, Escape or leaving it cancels.
  function askName(where, before, value, save) {
    var input = document.createElement('input');
    input.className = tree.dataset.inputClass;
    input.value = value;
    where.insertBefore(input, before);
    input.focus();
    input.select();
    var done = false;
    function close() { if (!done) { done = true; input.remove(); if (before) before.hidden = false; } }
    input.addEventListener('keydown', function (e) {
      if (e.key === 'Enter') { e.preventDefault(); if (input.value.trim()) { done = true; save(input.value); } }
      else if (e.key === 'Escape') close();
    });
    input.addEventListener('blur', close);
  }

  tree.addEventListener('click', function (e) {
    var add = e.target.closest('[data-add-group]');
    if (add) {
      var parent = add.dataset.addGroup;
      var list = tree.querySelector('ul[data-parent="' + parent + '"]');
      var item = document.createElement('li');
      list.appendChild(item);
      askName(item, null, '', function (name) { post('/library/groups', { name: name, parent: parent }).then(reloadOrExplain); });
      item.querySelector('input').addEventListener('blur', function () { item.remove(); });
      return;
    }
    var rename = e.target.closest('[data-rename-group]');
    if (rename) {
      var row = tree.querySelector('[data-drop-group="' + rename.dataset.renameGroup + '"]');
      row.hidden = true;
      askName(row.parentNode, row, row.dataset.name, function (name) {
        post('/library/groups/' + rename.dataset.renameGroup, { name: name }).then(reloadOrExplain);
      });
      return;
    }
    var remove = e.target.closest('[data-delete-group]');
    if (remove && confirm('Delete ' + remove.dataset.name + ' and the groups below it? Its papers stay in your library if anything else keeps them there.')) {
      fetch('/library/groups/' + remove.dataset.deleteGroup, { method: 'DELETE' }).then(reloadOrExplain);
    }
  });

  // Dropping a paper adds it to the group and keeps its other groups; its card's group pills
  // come back from the server.
  document.addEventListener('dragstart', function (e) {
    var card = e.target.closest && e.target.closest('[data-paper-id]');
    if (!card) return;
    e.dataTransfer.setData(paperType, card.dataset.paperId);
    e.dataTransfer.effectAllowed = 'copy';
  });
  tree.querySelectorAll('[data-drop-group]').forEach(function (row) {
    row.addEventListener('dragover', function (e) {
      if (Array.prototype.indexOf.call(e.dataTransfer.types, paperType) < 0) return;
      e.preventDefault();
      row.classList.add.apply(row.classList, hover);
    });
    row.addEventListener('dragleave', function () { row.classList.remove.apply(row.classList, hover); });
    row.addEventListener('drop', function (e) {
      var paper = e.dataTransfer.getData(paperType);
      if (!paper) return;
      e.preventDefault();
      row.classList.remove.apply(row.classList, hover);
      post('/papers/' + paper + '/groups', { group: row.dataset.dropGroup, member: 'true' }).then(function (r) {
        var flash = r.ok ? 'bg-emerald-100' : 'bg-red-100';
        row.classList.add(flash);
        setTimeout(function () { row.classList.remove(flash); }, 900);
        if (!r.ok) return;
        r.text().then(function (pills) {
          var old = document.querySelector('[data-groups-of="' + paper + '"]');
          if (!old) return;
          old.outerHTML = pills;
          htmx.process(document.querySelector('[data-groups-of="' + paper + '"]'));
        });
      });
    });
  });
})();
