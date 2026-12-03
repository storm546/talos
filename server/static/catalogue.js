Object.assign(dictionary.bg, {
  catTitle:'Упражнения', catSearch:'Търсене по име', catMuscle:'Мускул', catEquipment:'Оборудване',
  catMeasure:'Измерване', catAllMuscles:'Всички мускули', catAllEquipment:'Всички уреди', catAllClubs:'Всички клубове',
  catPrimary:'Основни мускули', catSecondary:'Второстепенни мускули', catCues:'Насоки за техника',
  catNoCues:'Няма добавени насоки.', catName:'Име на упражнението', catNameEn:'Име на английски',
  catCuesBg:'Насоки на български (по една на ред)', catCuesEn:'Насоки на английски (по една на ред)',
  catCueLimit:'Въведете до 4 насоки по 120 знака.', catNew:'Ново упражнение', catEdit:'Редактирайте',
  catSave:'Запазете упражнението', catDelete:'Изтрийте упражнението', catShare:'Споделете с клуба',
  catConfirmDelete:'Да се изтрие ли упражнението?', catConfirmShare:'Упражнението ще стане видимо за целия клуб. Да се сподели ли?',
  catMine:'Мое упражнение', catPrivate:'Лично', catClub:'Клубно', catSource:'Достъп', catEmpty:'Няма упражнения по тези филтри.',
  catCount:'Намерени упражнения', catSetup:'Подготовка', catSteps:'Стъпка по стъпка', catMistakes:'Чести грешки', catEasier:'По-лесно', catHarder:'По-трудно', catClose:'Затворете подробностите', catUnset:'Не е посочено',
});
Object.assign(dictionary.en, {
  catTitle:'Exercises', catSearch:'Search by name', catMuscle:'Muscle', catEquipment:'Equipment',
  catMeasure:'Measurement', catAllMuscles:'All muscles', catAllEquipment:'All equipment', catAllClubs:'All clubs',
  catPrimary:'Primary muscles', catSecondary:'Secondary muscles', catCues:'Technique cues',
  catNoCues:'No technique cues yet.', catName:'Exercise name', catNameEn:'English name',
  catCuesBg:'Bulgarian cues (one per line)', catCuesEn:'English cues (one per line)',
  catCueLimit:'Enter up to 4 cues of up to 120 characters each.', catNew:'New exercise', catEdit:'Edit',
  catSave:'Save exercise', catDelete:'Delete exercise', catShare:'Share with club',
  catConfirmDelete:'Delete this exercise?', catConfirmShare:'Everyone in the club will be able to see this exercise. Share it?',
  catMine:'My exercise', catPrivate:'Private', catClub:'Club', catSource:'Visibility', catEmpty:'No exercises match these filters.',
  catCount:'Exercises found', catSetup:'Before you start', catSteps:'Step by step', catMistakes:'Common mistakes', catEasier:'Easier', catHarder:'Harder', catClose:'Close details', catUnset:'Not specified',
});

const CAT_MUSCLES = {
  chest:['Гърди','Chest'], lats:['Широк гръбен','Sides of the back (lats)'], upper_back:['Горна част на гърба','Upper back'], traps:['Трапец (между врата и раменете)','Top of the shoulders (traps)'],
  front_delts:['Предно рамо','Front of the shoulders'], side_delts:['Средно рамо','Side of the shoulders'], rear_delts:['Задно рамо','Back of the shoulders'],
  biceps:['Бицепс','Biceps'], triceps:['Трицепс','Triceps'], forearms:['Предмишници','Forearms'], abs:['Корем','Belly'],
  obliques:['Странични коремни','Sides of the belly'], lower_back:['Долна част на гърба','Lower back'], glutes:['Седалище','Buttocks'],
  quads:['Предно бедро','Front of the thighs'], hamstrings:['Задно бедро','Back of the thighs'], adductors:['Вътрешно бедро','Inner thighs'],
  abductors:['Външна страна на таза','Outer hips'], calves:['Прасци','Calves'], neck:['Врат','Neck'],
};
const CAT_EQUIPMENT = {
  barbell:['Щанга','Barbell'], dumbbell:['Дъмбел','Dumbbell'], kettlebell:['Пудовка','Kettlebell'], machine:['Машина','Machine'],
  cable:['Скрипец','Cable'], smith:['Смит машина','Smith machine'], bodyweight:['Собствено тегло','Bodyweight'],
  pullup_bar:['Лост за набиране','Pull-up bar'], bench:['Пейка','Bench'], band:['Ластик','Band'], trap_bar:['Трап лост','Trap bar'],
  ez_bar:['Крив лост','EZ bar'], cardio_machine:['Кардио уред','Cardio machine'], other:['Друго','Other'],
};
const CAT_MEASURE = {
  weight_reps:['Тежест и повторения','Weight and reps'], bodyweight_reps:['Повторения със собствено тегло','Bodyweight reps'],
  weighted_bodyweight:['Собствено тегло и допълнителна тежест','Bodyweight plus load'],
  assisted_bodyweight:['Собствено тегло с асистенция','Assisted bodyweight'], duration:['Времетраене','Duration'],
  distance_duration:['Разстояние и време','Distance and duration'],
};

const catalogueLabel = (labels, key) => labels[key]?.[state.language === 'en' ? 1 : 0] || t('catUnset');
const catalogueChoices = labels => Object.keys(labels).map(key => [key, catalogueLabel(labels, key)]);
const catalogueName = exercise => (state.language === 'en' && exercise.name_en) || exercise.name;
const catalogueMuscles = keys => keys.map(key => catalogueLabel(CAT_MUSCLES, key)).join(', ') || '—';

async function catalogueData() {
  const [catalogueRows, catalogueClubs, catalogueGuides] = await Promise.all([
    api('/api/exercises'), state.user.role === 'admin' ? api('/api/clubs') : [], api('/api/exercise-guides').catch(() => ({})),
  ]);
  return {catalogueRows, catalogueClubs, catalogueGuides, catalogueFilters:state.view === 'catalogue' && state.catalogueRows
    ? state.catalogueFilters : {q:'', muscle:'', equipment:'', club:''}};
}

function catalogue(content) {
  const filters = state.catalogueFilters;
  const controls = node('div', null, 'catalogue-filters');
  const search = field(controls, 'catSearch', 'q', 'search', filters.q);
  search.required = false;
  const muscle = selectField(controls, 'catMuscle', 'muscle', [['',t('catAllMuscles')], ...catalogueChoices(CAT_MUSCLES)]);
  const equipment = selectField(controls, 'catEquipment', 'equipment', [['',t('catAllEquipment')], ...catalogueChoices(CAT_EQUIPMENT)]);
  muscle.value = filters.muscle; equipment.value = filters.equipment;
  const admin = state.user.role === 'admin';
  if (admin) {
    const club = selectField(controls, 'club', 'club', [['', t('catAllClubs')], ...state.catalogueClubs.map(row => [row.id, row.name])]);
    club.value = filters.club;
    club.onchange = () => { filters.club = club.value; update(); };
  }
  const count = node('p', null, 'muted');
  count.setAttribute('aria-live', 'polite');
  const panel = node('section', null, 'inline-panel catalogue-detail');
  panel.hidden = true;
  const grid = table(['exercise', 'catPrimary', 'catEquipment', 'catMeasure', 'catSource'], t('catTitle'));
  grid.wrap.classList.add('catalogue-table');
  const empty = node('p', t('catEmpty'), 'empty');
  const close = opener => { panel.hidden = true; panel.replaceChildren(); opener?.focus(); };
  const create = button('catNew', () => showEditor(null, create), 'primary');
  const header = heading(t('catTitle'));
  header.append(create);
  content.append(header, controls, panel, count, grid.wrap, empty);

  function showEditor(exercise, opener) {
    showPanel(exercise ? t('catEdit') + ' · ' + catalogueName(exercise) : t('catNew'),
      catalogueEditor(exercise, close.bind(null, opener)), opener);
  }
  function showPanel(title, body, opener) {
    const head = node('h2', title);
    head.tabIndex = -1;
    panel.replaceChildren(head, body, button('catClose', () => close(opener)));
    panel.hidden = false;
    head.focus();
  }
  function openExercise(exercise, opener) {
    const details = node('div');
    const facts = node('dl', null, 'catalogue-facts');
    for (const [label, value] of [
      ['catPrimary', catalogueMuscles(exercise.muscles_primary)], ['catSecondary', catalogueMuscles(exercise.muscles_secondary)],
      ['catEquipment', catalogueLabel(CAT_EQUIPMENT, exercise.equipment)], ['catMeasure', catalogueLabel(CAT_MEASURE, exercise.measure)],
    ]) facts.append(node('dt', t(label), 'muted'), node('dd', value));
    details.append(facts);
    // Stock exercises carry the same written guide the app shows.
    const written = exercise.owner_id == null && (state.catalogueGuides || {})[exercise.name];
    const guide = written && (written[state.language] || written.bg);
    if (guide) {
      const steps = node('ol');
      for (const step of guide.steps) steps.append(node('li', step));
      details.append(node('h3', t('catSetup')), node('p', guide.setup), node('h3', t('catSteps')), steps);
    }
    details.append(node('h3', t('catCues')));
    const local = exercise['cues_' + state.language];
    const cues = local.length ? local : exercise[state.language === 'en' ? 'cues_bg' : 'cues_en'];
    const list = node('ul');
    for (const cue of cues) list.append(node('li', cue));
    details.append(cues.length ? list : node('p', t('catNoCues'), 'muted'));
    if (guide) {
      const mistakes = node('ul');
      for (const mistake of guide.mistakes) mistakes.append(node('li', mistake));
      const more = node('dl', null, 'catalogue-facts');
      more.append(node('dt', t('catEasier'), 'muted'), node('dd', guide.easier), node('dt', t('catHarder'), 'muted'), node('dd', guide.harder));
      details.append(node('h3', t('catMistakes')), mistakes, more);
    }
    const actions = node('div', null, 'actions');
    const staff = state.user.role !== 'athlete';
    const editable = staff ? exercise.owner_id == null : exercise.owner_id === state.user.id;
    if (editable) actions.append(button('catEdit', () => showEditor(exercise, opener)),
      button('catDelete', async () => {
        if (!window.confirm(t('catConfirmDelete'))) return;
        await api('/api/exercises/' + exercise.id, {method:'DELETE'});
        await load('catalogue'); message('saved');
      }, 'danger'));
    if (staff && exercise.owner_id != null) actions.append(button('catShare', async () => {
      if (!window.confirm(t('catConfirmShare'))) return;
      await api('/api/exercises/' + exercise.id + '/share', {method:'POST'});
      await load('catalogue'); message('saved');
    }));
    if (actions.children.length) details.append(actions);
    showPanel(catalogueName(exercise), details, opener);
  }
  function update() {
    const query = filters.q.trim().toLocaleLowerCase(locale());
    const rows = state.catalogueRows.filter(exercise =>
      (!filters.club || String(exercise.club_id) === filters.club) &&
      (!filters.equipment || exercise.equipment === filters.equipment) &&
      (!filters.muscle || [...exercise.muscles_primary, ...exercise.muscles_secondary].includes(filters.muscle)) &&
      [exercise.name, exercise.name_en || ''].some(name => name.toLocaleLowerCase(locale()).includes(query)))
      .sort((first, second) => catalogueName(first).localeCompare(catalogueName(second), locale()));
    grid.body.replaceChildren();
    for (const exercise of rows) {
      const row = node('tr');
      const name = node('td');
      const control = button(null, () => openExercise(exercise, control), 'name-button');
      control.textContent = catalogueName(exercise);
      name.append(control);
      const owner = exercise.owner_id == null ? t('catClub') : exercise.owner_id === state.user.id ? t('catMine')
        : t('catPrivate') + ' · ' + exercise.owner_name;
      row.append(name, node('td', catalogueMuscles(exercise.muscles_primary)),
        node('td', catalogueLabel(CAT_EQUIPMENT, exercise.equipment)),
        node('td', catalogueLabel(CAT_MEASURE, exercise.measure)), node('td', owner));
      grid.body.append(row);
    }
    count.textContent = t('catCount') + ': ' + format(rows.length);
    grid.wrap.hidden = !rows.length;
    empty.hidden = !!rows.length;
  }
  for (const control of [search, muscle, equipment]) control.addEventListener('input', () => {
    filters[control.name] = control.value;
    update();
  });
  update();
}

function catalogueEditor(exercise, cancel) {
  const form = node('form', null, 'catalogue-editor');
  field(form, 'catName', 'name', 'text', exercise?.name || '');
  field(form, 'catNameEn', 'name_en', 'text', exercise?.name_en || '').required = false;
  selectField(form, 'kind', 'kind', ['strength','plyometric','mobility','conditioning'].map(key => [key,t(key)])).value =
    exercise?.kind || 'strength';
  selectField(form, 'catEquipment', 'equipment', [['', t('catUnset')], ...catalogueChoices(CAT_EQUIPMENT)]).value =
    exercise?.equipment || '';
  selectField(form, 'catMeasure', 'measure', catalogueChoices(CAT_MEASURE)).value = exercise?.measure || 'weight_reps';
  if (!exercise && state.user.role === 'admin') {
    selectField(form, 'club', 'club_id', state.catalogueClubs.map(club => [club.id, club.name])).value =
      state.catalogueFilters.club || String(state.user.club_id || state.catalogueClubs[0]?.id || '');
  }
  function checkbox(title, name, value, checked) {
    const label = node('label', null, 'checkbox');
    const input = node('input'); input.type = 'checkbox'; input.name = name; input.value = value; input.checked = checked;
    label.append(input, document.createTextNode(title)); return label;
  }
  form.append(checkbox(t('lowerBody'), 'lower_body', 'yes', !!exercise?.lower_body));
  for (const [key,label] of [['muscles_primary','catPrimary'], ['muscles_secondary','catSecondary']]) {
    const group = node('fieldset');
    group.append(node('legend', t(label)));
    const choices = node('div', null, 'catalogue-checkboxes');
    for (const [value,name] of catalogueChoices(CAT_MUSCLES))
      choices.append(checkbox(name, key, value, exercise?.[key].includes(value) || false));
    group.append(choices); form.append(group);
  }
  for (const [key,label] of [['cues_bg','catCuesBg'], ['cues_en','catCuesEn']]) {
    const wrapper = node('label', t(label));
    const input = node('textarea'); input.name = key; input.rows = 3; input.maxLength = 483;
    input.value = exercise?.[key].join('\n') || '';
    input.oninput = () => input.setCustomValidity('');
    wrapper.append(input); form.append(wrapper);
  }
  submit(form, 'catSave', async data => {
    const values = Object.fromEntries(data);
    const body = {...values, name:values.name.trim(), name_en:values.name_en.trim() || null,
      equipment:values.equipment || null, lower_body:data.has('lower_body')};
    if (values.club_id) body.club_id = Number(values.club_id);
    for (const key of ['muscles_primary','muscles_secondary']) body[key] = data.getAll(key);
    for (const key of ['cues_bg','cues_en']) {
      body[key] = values[key].split('\n').map(line => line.trim()).filter(Boolean);
      if (body[key].length > 4 || body[key].some(line => [...line].length > 120)) {
        form.elements[key].setCustomValidity(t('catCueLimit'));
        form.elements[key].reportValidity(); return;
      }
    }
    await api('/api/exercises' + (exercise ? '/' + exercise.id : ''),
      {method:exercise ? 'PATCH' : 'POST', body:JSON.stringify(body)});
    await load('catalogue'); message('saved');
  });
  form.append(button('cancel', cancel));
  return form;
}
