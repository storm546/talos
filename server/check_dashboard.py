"""Optional host-browser smoke check; needs Playwright and a local seeded server."""

import os
import re
from pathlib import Path

from playwright.sync_api import expect, sync_playwright


def check():
    url = os.environ['JUMPSCAN_DASH_URL']
    output = Path(os.getenv('JUMPSCAN_DASH_SCREENSHOTS', 'logs/dashboard'))
    output.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as playwright:
        browser = playwright.chromium.launch(executable_path=os.getenv('CHROME', '/usr/bin/google-chrome'), headless=True,
                                             args=['--no-sandbox', '--disable-dev-shm-usage'])
        page = browser.new_page(viewport={'width': 1440, 'height': 1000}, device_scale_factor=1)
        page.set_default_timeout(60000)
        errors, external = [], []
        page.on('pageerror', lambda error: errors.append(str(error)))
        page.on('request', lambda request: external.append(request.url) if not request.url.startswith(url) else None)

        def login(account):
            page.goto(url)
            page.locator('#email').fill(account + '@demo.test')
            page.locator('#password').fill('demo1234')
            page.locator('#login-form button').click()
            try:
                page.get_by_role('button', name='Изход', exact=True).wait_for()
            except Exception:
                page.screenshot(path=str(output / 'login-failure.png'), full_page=True)
                print('Login state:', page.locator('#message').inner_text(), 'page errors:', errors, flush=True)
                raise
            page.locator('main nav:visible').first.wait_for()

        def screenshot(name, full_page=False):
            page.screenshot(path=str(output / f'{name}.png'), full_page=full_page)
            assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth'), name

        def unique_axes():
            for chart in page.locator('figure svg').all():
                labels = chart.locator('.axis-tick').all_text_contents()
                assert len(labels) == len(set(labels)), labels

        page.emulate_media(color_scheme='light')
        page.goto(url)
        sofia = browser.new_page(timezone_id='Europe/Sofia')
        sofia.goto(url)
        assert sofia.evaluate("apiDayOf(new Date('2026-12-08T22:30:00Z'))") == '2026-12-09'
        labels = sofia.evaluate("""jumpDates({observation_source:'camera', observed_local_day:'2026-12-09',
            created_at:'2026-12-10T12:00:00Z'})""")
        assert len(labels) == 2 and '09.12.2026' in labels[0] and '10.12.2026' in labels[1]
        sofia.close()
        # Every dashboard string exists in both languages (records.js, week.js and the other modules add their own).
        assert page.evaluate("[Object.keys(dictionary.bg).filter(k => !(k in dictionary.en)), "
                             "Object.keys(dictionary.en).filter(k => !(k in dictionary.bg))]") == [[], []]
        assert page.locator('html').get_attribute('data-theme') is None
        assert page.evaluate('getComputedStyle(document.documentElement).colorScheme') == 'light'
        page.emulate_media(color_scheme='dark')
        assert page.evaluate('getComputedStyle(document.documentElement).colorScheme') == 'dark'
        accents = {'ember': ('#ffd400', '#7a5a00'), 'ocean': ('#5eb8ff', '#1f5fa8'), 'forest': ('#7fd88f', '#2e6b3a'),
                   'lavender': ('#b9a6f0', '#5b44a8'), 'ruby': ('#ff7a8a', '#a3263a')}
        for theme, index in (('dark', 0), ('light', 1)):
            page.emulate_media(color_scheme=theme)
            ok = page.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--ok')")
            for variant, colors in accents.items():
                page.locator('#accent').select_option(variant)
                assert page.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--accent').trim()") == colors[index]
                assert page.evaluate("getComputedStyle(document.documentElement).getPropertyValue('--ok')") == ok
        page.get_by_role('button', name='Тъмна тема', exact=True).click()
        page.reload()
        assert page.locator('html').get_attribute('data-theme') == 'dark'
        assert page.locator('html').get_attribute('data-accent') == 'ruby'
        assert page.locator('#accent').input_value() == 'ruby'
        page.locator('#language').select_option('en')
        assert page.get_by_label('Accent colour').locator('option:checked').inner_text() == 'Ruby'
        page.evaluate("localStorage.removeItem('jumpscan-appearance'); localStorage.removeItem('jumpscan-accent')")
        page.reload()

        for role, account in [('coach', 'coach'), ('athlete', 'athlete1'), ('admin', 'admin')]:
            login(account)
            # The athlete's own page starts with the phone's Today cards from /api/me/today (SPEC 10.2).
            cards = page.locator('.overview-card').count() - page.locator('#week .overview-card').count()
            assert cards >= 10 if role == 'athlete' else cards == 4  # finding-only cards add to the ten (SPEC 10.9)
            assert all(value.replace('\u00a0', '').replace('/', '').replace(' ', '').replace(',', '').replace('.', '').isdigit()
                       for value in page.locator('.overview-card .big-value').all_text_contents())
            if role == 'athlete':
                assert page.locator('.today-grid progress').count() == 4
                assert page.locator('.today-grid .finding').count() >= 5  # findings under the cards (SPEC 10.9)
                assert page.locator('.today-hero .card-subject').inner_text() in ('Добре', 'Нормално', 'Внимание', 'Още се учи', 'Няма данни')
                for title in ('Днешен план', 'Тегло', 'Нови рекорди (7 дни)', 'Следваща тренировка', 'Съобщения', 'Последен скок'):
                    expect(page.get_by_role('heading', name=title, exact=True)).to_be_visible()
                screenshot('athlete-today-full-bg', full_page=True)
            for theme in ['light', 'dark']:
                page.evaluate('delete document.documentElement.dataset.theme')
                page.emulate_media(color_scheme=theme, reduced_motion='reduce')
                for language in ['bg', 'en']:
                    page.locator('#language').select_option(language)
                    for width in [1280, 390]:
                        page.set_viewport_size({'width': width, 'height': 844 if width == 390 else 960})
                        page.evaluate('window.scrollTo(0, 0)')
                        screenshot(f'{role}-{language}-{width}-{theme}')
                        assert page.locator('.change-unit').evaluate_all(
                            '(items) => items.every(item => item.scrollWidth <= item.clientWidth + 1)')
            page.locator('#language').select_option('bg')
            page.emulate_media(color_scheme='light')
            page.get_by_role('button', name='Тъмна тема', exact=True).click()
            assert page.locator('html').get_attribute('data-theme') == 'dark'
            page.get_by_role('button', name='Светла тема', exact=True).click()
            page.get_by_role('button', name='Изход', exact=True).click()
            page.locator('#login-form').wait_for()

        page.set_viewport_size({'width': 1280, 'height': 960})

        def open_catalogue(account):
            login(account)
            page.get_by_role('button', name='Упражнения', exact=True).click()
            expect(page.get_by_role('heading', name='Упражнения', exact=True)).to_be_visible()

        open_catalogue('coach')
        filters = page.locator('.catalogue-filters')
        filters.locator('[name=muscle]').select_option('lats')
        filters.locator('[name=equipment]').select_option('cable')
        library = page.locator('.catalogue-table')
        expect(library.get_by_role('button', name='Хоризонтален скрипец', exact=True)).to_be_visible()
        assert set(library.locator('tbody td:nth-child(3)').all_text_contents()) == {'Скрипец'}
        for language, exercise in [('bg', 'Вертикален скрипец'), ('en', 'Lat pulldown')]:
            page.locator('#language').select_option(language)
            library.get_by_role('button', name=exercise, exact=True).click()
            expect(page.locator('.catalogue-detail ol li').first).to_be_visible()  # the written guide's steps
            assert page.locator('.catalogue-detail ol li').count() >= 3
            for theme in ['light', 'dark']:
                page.evaluate(f'document.documentElement.dataset.theme = "{theme}"; window.scrollTo(0, 0)')
                screenshot(f'catalogue-{language}-{theme}', full_page=True)
        page.set_viewport_size({'width': 390, 'height': 844})
        screenshot('catalogue-en-dark-phone', full_page=True)
        page.set_viewport_size({'width': 1280, 'height': 960})
        page.locator('#language').select_option('bg')
        filters.locator('[name=muscle]').select_option('')
        filters.locator('[name=equipment]').select_option('')
        search = filters.locator('[name=q]')
        search.fill('ХАК КЛЕК')
        expect(library.get_by_role('row', name=re.compile('Лично.*Александра'))).to_be_visible()
        shared_name = 'Качване на ниска платформа с дъмбели'
        search.fill(shared_name)
        library.get_by_role('button', name=shared_name, exact=True).click()
        page.locator('.catalogue-detail').get_by_role('button', name='Редактирайте', exact=True).click()
        page.locator('.catalogue-editor [name=muscles_secondary][value=calves]').check()
        page.get_by_role('button', name='Запазете упражнението').click()
        expect(page.locator('.catalogue-editor')).to_have_count(0)
        library.get_by_role('button', name=shared_name, exact=True).click()
        expect(page.locator('.catalogue-facts')).to_contain_text('Прасци')
        page.evaluate('delete document.documentElement.dataset.theme')
        page.get_by_role('button', name='Изход', exact=True).click()

        open_catalogue('athlete1')
        search.fill('ХАК КЛЕК')
        expect(library.get_by_role('cell', name='Мое упражнение')).to_be_visible()
        test_name = 'Пробно упражнение от браузъра'
        page.get_by_role('button', name='Ново упражнение', exact=True).click()
        page.get_by_label('Име на упражнението', exact=True).fill(test_name)
        page.locator('.catalogue-editor [name=muscles_primary][value=lats]').check()
        page.locator('.catalogue-editor [name=equipment]').select_option('cable')
        page.get_by_role('button', name='Запазете упражнението').click()
        expect(page.locator('.catalogue-editor')).to_have_count(0)
        search.fill(test_name)
        expect(library.get_by_role('cell', name='Мое упражнение')).to_be_visible()
        page.get_by_role('button', name='Изход', exact=True).click()

        open_catalogue('athlete2')
        search.fill(test_name)
        empty_library = page.get_by_text('Няма упражнения по тези филтри.')
        expect(empty_library).to_be_visible()
        page.get_by_role('button', name='Изход', exact=True).click()

        open_catalogue('coach')
        search.fill(test_name)
        exercise = library.get_by_role('button', name=test_name, exact=True)
        exercise.click()
        page.once('dialog', lambda dialog: dialog.accept())
        page.get_by_role('button', name='Споделете с клуба', exact=True).click()
        expect(library.get_by_role('cell', name='Клубно', exact=True)).to_be_visible()
        exercise.click()
        page.once('dialog', lambda dialog: dialog.accept())
        page.get_by_role('button', name='Изтрийте упражнението', exact=True).click()
        expect(empty_library).to_be_visible()
        page.get_by_role('button', name='Изход', exact=True).click()

        login('coach')
        assert page.locator('table tbody tr').count() == 6
        name = page.locator('.flight-board .flight-lane > span:last-child').filter(has_text='Александра Иванова')
        assert name.evaluate("el => getComputedStyle(el).whiteSpace === 'normal' && getComputedStyle(el).webkitLineClamp === '2'")
        readiness_icon = page.get_by_role('button', name='Готовност', exact=True).locator('.nav-glyph').get_attribute('class')
        wellbeing_icon = page.get_by_role('button', name='Самочувствие', exact=True).locator('.nav-glyph').get_attribute('class')
        assert readiness_icon != wellbeing_icon
        page.screenshot(path=str(output / 'team-desktop.png'), full_page=True)
        first_name = page.locator('.roster-link').first.inner_text()
        page.locator('thead button').first.click()
        assert page.evaluate('document.activeElement.id') == 'sort-name'
        assert page.locator('.roster-link').first.inner_text() != first_name
        page.locator('thead button').first.click()
        page.locator('.roster-link').first.click()
        page.locator('svg').nth(3).wait_for()
        assert page.evaluate('document.activeElement.tagName') == 'H1'
        assert page.locator('svg').count() == 6
        # 28 days of check-ins and 56 morning readiness jumps from the readiness seed (SPEC 9).
        assert page.locator('svg rect').count() == 27
        assert page.locator('table').last.locator('tbody tr').count() == 66
        page.screenshot(path=str(output / 'athlete-desktop.png'), full_page=True)
        page.locator('#language').select_option('en')
        page.get_by_role('button', name='Download CSV', exact=True).wait_for()
        with page.expect_download() as result:
            page.get_by_role('button', name='Download CSV', exact=True).click()
        assert result.value.suggested_filename.endswith('.csv')
        page.set_viewport_size({'width': 390, 'height': 844})
        page.screenshot(path=str(output / 'athlete-phone.png'), full_page=True)
        assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
        page.get_by_role('button', name='Back to team', exact=True).click()
        page.get_by_role('heading', name='Team', exact=True).wait_for()
        compact_nav = page.locator('.staff-compact-nav')
        expect(compact_nav.get_by_role('button', name='Team', exact=True)).to_be_visible()
        expect(compact_nav.get_by_role('button', name='Readiness', exact=True)).to_be_visible()
        expect(compact_nav.get_by_role('button', name='Sessions', exact=True)).to_be_visible()
        more = compact_nav.locator('summary')
        more.press('Enter')
        expect(compact_nav.get_by_role('button', name='Groups', exact=True)).to_be_visible()
        more.press('Escape')
        expect(compact_nav.get_by_role('button', name='Groups', exact=True)).to_be_hidden()
        expect(more).to_be_focused()
        roster = page.locator('.compact-team-roster details').first
        roster.locator('summary').click()
        expect(roster.get_by_role('button', name='Athlete history', exact=True)).to_be_visible()
        expect(page.locator('.roster-table')).to_be_hidden()
        expect(page.locator('.team-hero .flight-board')).to_be_hidden()
        missing = page.locator('#team-missing-checkins')
        missing.locator('summary').click()
        assert missing.locator('li').count() == page.evaluate('state.todayCheckins.filter(row => !row.checkin).length')
        unfinished = page.locator('#team-unfinished-tests')
        unfinished.locator('summary').click()
        assert unfinished.locator('li').count() == page.evaluate(
            '(state.lastReport?.athletes || []).filter(row => row.trials_done < row.trials).length'
        )
        page.screenshot(path=str(output / 'team-phone.png'), full_page=True)
        assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
        unfinished.get_by_role('button', name='Report', exact=True).click()
        expect(page.locator('#session-report-title')).to_be_focused()
        page.locator('.report-panel').get_by_role('button', name='Cancel', exact=True).click()
        compact_nav.get_by_role('button', name='Team', exact=True).click()
        page.get_by_role('heading', name='Team', exact=True).wait_for()
        page.set_viewport_size({'width': 1440, 'height': 1000})
        expect(page.locator('.team-hero .flight-board')).to_be_visible()
        expect(page.locator('.roster-table')).to_be_visible()
        page.locator('#language').select_option('bg')
        page.locator('tbody').get_by_role('button', name='Съгласие', exact=True).first.click()
        assert page.evaluate('document.activeElement.id') == 'consent-by'
        page.get_by_role('button', name='Отказ', exact=True).click()
        assert page.evaluate('document.activeElement.id.startsWith("consent-")')
        page.locator('tbody').get_by_role('button', name='Съгласие', exact=True).first.click()
        page.get_by_label('Кой дава съгласие (например име на родител)').fill('Demo Parent')
        page.get_by_role('button', name='Запишете съгласие', exact=True).click()
        page.get_by_text('Промените са запазени.', exact=True).wait_for()
        page.get_by_role('button', name='Потребители', exact=True).click()
        page.get_by_role('heading', name='Потребители', exact=True).wait_for()
        assert page.get_by_role('button', name='Деактивирайте', exact=True).count() == 6
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()

        # Club platform: groups, sessions, wellbeing, feedback (section 5.4).
        login('coach')
        page.get_by_role('button', name='Групи', exact=True).click()
        page.get_by_role('heading', name='Групи', exact=True).wait_for()
        page.locator('.group-row').first.wait_for()
        assert page.locator('.group-row').count() == 2
        page.locator('summary', has_text='Добавете група').click()
        page.locator('form input[name=name]').fill('Браузър група')
        page.get_by_role('button', name='Създайте група', exact=True).click()
        page.locator('.group-row', has_text='Браузър група').wait_for()
        group = page.locator('.group-row', has_text='Браузър група')
        choose_members = group.get_by_role('button', name='Изберете членове', exact=True)
        choose_members.click()
        assert page.locator('.member-panel input[type=checkbox]').count() == 6
        page.locator('.member-panel input[type=checkbox]').first.check()
        groups_url = url.rstrip('/') + '/api/groups'
        def drop_group_list(route):
            if route.request.method == 'GET':
                route.abort()
            else:
                route.continue_()
        page.route(groups_url, drop_group_list)
        try:
            page.get_by_role('button', name='Запишете членове', exact=True).click()
            page.locator('.member-panel').wait_for(state='hidden')
            page.get_by_text('Промените са запазени.', exact=True).wait_for()
            expect(group.locator('.group-count')).to_have_text('1 · Членове')
            expect(choose_members).to_be_focused()
        finally:
            page.unroute(groups_url, drop_group_list)
        page.get_by_role('button', name='Сесии', exact=True).click()
        page.get_by_role('heading', name='Сесии', exact=True).wait_for()
        page.get_by_role('button', name='Календар (.ics)', exact=True).wait_for()
        page.locator('tbody').get_by_role('button', name='Доклад', exact=True).first.click()
        page.locator('.report-panel table').wait_for()
        assert page.evaluate('document.activeElement.id') == 'session-report-title'
        page.set_viewport_size({'width': 390, 'height': 844})
        assert page.locator('.report-panel .table-scroll').evaluate('(table) => table.scrollWidth > table.clientWidth')
        assert page.locator('.report-panel th').first.bounding_box()['width'] >= 60
        assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
        page.set_viewport_size({'width': 1440, 'height': 1000})
        # A session event refreshes the list behind the coach's open editor.
        page.locator('[data-action="addSession"]').click()
        title = page.locator('#session-title')
        title.fill('Unsaved session draft')
        expect(page.locator('#live')).to_have_class('live on')
        created = page.evaluate("""() => api('/api/sessions', {method:'POST', body:JSON.stringify({
            title:'Concurrent session', starts_at:new Date().toISOString(), test:'cmj', trials:3
        })})""")
        page.wait_for_function('id => state.sessions.some(s => s.id === id)', arg=created['id'])
        expect(title).to_have_value('Unsaved session draft')
        expect(title).to_be_focused()
        page.locator('.inline-panel [data-action="cancel"]').click()
        expect(page.get_by_role('cell', name='Concurrent session', exact=True)).to_be_visible()
        page.get_by_role('button', name='Самочувствие', exact=True).click()
        page.get_by_role('heading', name='Самочувствие', exact=True).wait_for()
        page.locator('table tbody tr').first.wait_for()
        assert page.locator('table tbody tr').count() == 6  # one row per club athlete
        assert page.get_by_text('под обичайното', exact=True).count() <= 1  # at most one; depends on the day's window
        # athlete page: feedback thread visible for staff
        page.get_by_role('button', name='Отбор', exact=True).click()
        page.locator('.roster-link').first.click()
        page.locator('.comment-box').wait_for()
        # Training, nutrition and form sections for the selected athlete (SPEC section 6).
        page.locator('.subnav').get_by_role('button', name='Тренировки', exact=True).click()
        page.get_by_role('button', name='Към отбора', exact=True).wait_for()
        page.get_by_role('heading', name='Дневник на сериите', exact=True).wait_for()
        # Workouts (SPEC 9): the seeded finished workout with its date, duration, sets and volume.
        workouts = page.locator('section', has=page.get_by_role('heading', name='Тренировки (сесии)', exact=True))
        assert workouts.locator('th').all_text_contents()[:5] == ['Дата', 'Тренировка', 'Време', 'Серии', 'Обем (кг)']
        cells = workouts.locator('tbody tr').first.locator('td').all_text_contents()
        assert workouts.locator('tbody tr').count() >= 1 and 'Демо тренировка' in cells and '64 мин' in cells, cells
        assert int(cells[3]) > 0 and int(cells[4].replace('\u00a0', '').replace(' ', '')) > 0, cells
        workouts.scroll_into_view_if_needed()
        screenshot('athlete-workouts-bg')
        page.locator('.subnav').get_by_role('button', name='Хранене', exact=True).click()
        page.locator('.daypicker').wait_for()
        page.locator('figure svg').first.wait_for()
        unique_axes()
        # SPEC 7.3: adherence, the 30-day analytics chart and goal progress in the coach view.
        page.get_by_role('heading', name='Придържане към целта', exact=True).wait_for()
        page.get_by_role('heading', name='Напредък към целта', exact=True).wait_for()
        assert page.locator('figcaption', has_text='Прием за 30 дни').count() == 1
        assert page.locator('.adherence p').first.inner_text().split(' / ')[0].isdigit()
        page.screenshot(path=str(output / 'coach-nutrition.png'), full_page=True)
        # SPEC 7.4: the coach sets the goal from the same view.
        panel = page.locator('.goal-progress')
        panel.locator('summary', has_text='Задайте цел за тегло').click()
        panel.locator('select[name=phase]').select_option('maintain')
        assert panel.locator('input[name=end_date]').is_disabled()
        panel.locator('input[name=protein_g]').fill('130')
        panel.locator('input[name=fat_g]').fill('60')
        panel.get_by_role('button', name='Задайте цел за тегло', exact=True).click()
        page.locator('.goal-progress .badge', has_text='Поддържане').wait_for()
        page.locator('.subnav').get_by_role('button', name='Техника', exact=True).click()
        page.get_by_role('button', name='Към отбора', exact=True).wait_for()
        # Staff plan editor; exercise management now lives in the separate catalogue.
        page.get_by_role('button', name='Планове', exact=True).click()
        page.get_by_role('heading', name='Планове', exact=True).wait_for()
        expect(page.locator('.view').get_by_role('button', name='Упражнения', exact=True)).to_be_visible()
        page.get_by_role('button', name='Добавете план', exact=True).click()
        page.locator('#plan-title').wait_for()
        assert page.evaluate('document.activeElement.id') == 'plan-title'
        page.locator('.plan-item').first.wait_for()
        page.get_by_role('button', name='Отказ', exact=True).click()
        # assistant panel present on every page
        assert page.locator('.assistant-panel').count() == 1
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()

        login('athlete1')
        page.get_by_role('button', name='Моите сесии', exact=True).wait_for()
        page.get_by_role('button', name='Моите отбелязвания', exact=True).click()
        page.get_by_role('heading', name='Моите отбелязвания', exact=True).wait_for()
        page.locator('table').first.wait_for()
        page.locator('.main-nav').get_by_role('button', name='Преглед', exact=True).click()
        page.locator('.subnav').get_by_role('button', name='Моите скокове', exact=True).click()
        page.locator('.comment-box').wait_for()
        assert page.get_by_role('textbox', name='Коментар').count() == 1
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()

        login('admin')
        page.get_by_role('button', name='Клубове', exact=True).click()
        page.get_by_role('heading', name='Клубове', exact=True).wait_for()
        page.get_by_text('Създайте клуб', exact=True).first.click()
        page.get_by_label('Име', exact=True).fill('Browser Demo Club')
        page.get_by_role('button', name='Създайте клуб', exact=True).click()
        page.get_by_role('cell', name='Browser Demo Club', exact=True).wait_for()
        page.get_by_role('button', name='Потребители', exact=True).click()
        page.get_by_role('heading', name='Потребители', exact=True).wait_for()
        assert page.locator('table tbody tr').count() == 10
        page.get_by_role('button', name='Дневник', exact=True).click()
        page.get_by_role('heading', name='Дневник', exact=True).wait_for()
        assert page.locator('table tbody tr').count() > 0
        page.get_by_role('heading', name='Езикови модели днес', exact=True).wait_for()
        assert page.get_by_role('table', name='Езикови модели днес').count() == 1
        page.screenshot(path=str(output / 'admin-audit.png'), full_page=True)
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()

        # SPEC 8: club leaderboard and per-athlete records (the seed opts in athlete1 and athlete5).
        login('coach')
        page.get_by_role('button', name='Класация', exact=True).click()
        page.locator('.board-table').wait_for()
        assert sorted(page.locator('.board-table tbody td:nth-child(2)').all_text_contents()) == ['Александра И.', 'Даниел С.']
        assert page.locator('.board-hidden').inner_text().endswith(': 4')
        # The board now leads with training (active days); pick jump height before checking the flight lanes.
        page.locator('.board-controls').get_by_role('button', name='Височина на скока', exact=True).click()
        page.locator('.board-controls button[aria-pressed=true]', has_text='Височина на скока').wait_for()
        assert page.locator('.board-lanes .flight-lane').count() == 2
        page.locator('.board-controls').get_by_role('button', name='Време във въздуха', exact=True).click()
        page.locator('.board-controls button[aria-pressed=true]', has_text='Време във въздуха').wait_for()
        assert page.locator('.board-table tbody td.num').nth(1).inner_text().endswith('мс')
        page.locator('.board-controls').get_by_role('button', name='30 дни', exact=True).click()
        page.locator('.board-controls button[aria-pressed=true]', has_text='30 дни').wait_for()
        page.locator('#board-group').select_option(label='Състезатели')
        expect(page.locator('.board-table tbody tr')).to_have_count(1)
        page.locator('#board-group').select_option(label='Целият клуб')
        page.locator('.board-controls').get_by_role('button', name='Височина на скока', exact=True).click()
        page.locator('.board-controls button[aria-pressed=true]', has_text='Височина на скока').wait_for()
        for theme in ['dark', 'light']:
            page.evaluate(f'document.documentElement.dataset.theme = "{theme}"')
            for language in ['bg', 'en']:
                page.locator('#language').select_option(language)
                for width in [1280, 390]:
                    page.set_viewport_size({'width': width, 'height': 960})
                    screenshot(f'coach-leaderboard-{language}-{width}-{theme}', full_page=True)
        page.locator('#language').select_option('bg')
        page.set_viewport_size({'width': 1280, 'height': 960})
        page.get_by_role('button', name='Отбор', exact=True).click()
        page.get_by_role('button', name='Мартин Колев', exact=True).first.click()
        page.locator('.subnav').get_by_role('button', name='Рекорди', exact=True).click()
        page.locator('.record-status').wait_for()
        page.get_by_role('button', name='Потвърдете участието (под 18 г.)', exact=True).click()
        page.get_by_role('button', name='Оттеглете потвърждението', exact=True).wait_for()
        assert page.locator('.record-hero .flight-lane').count() >= 2
        assert page.locator('.record-hero .flight-glyph').count() >= 2
        assert page.locator('.club-table tbody tr').count() >= 1
        assert page.get_by_text('Скокове с предупреждение, които не се броят: 1', exact=True).is_visible()
        # SPEC 9.3: field-test bests on the records page and the per-athlete field tests view.
        assert page.get_by_role('heading', name='Полеви тестове', exact=True).is_visible()
        assert page.get_by_text('Най-дълъг баланс · Ляв', exact=True).is_visible()
        page.locator('.subnav').get_by_role('button', name='Полеви тестове', exact=True).click()
        page.locator('.ft-table').first.wait_for()
        assert page.locator('.ft-table').count() == 4
        assert page.locator('.ft-mirror').count() == 3
        assert page.get_by_role('cell', name='Сгъване в коляното', exact=False).first.is_visible()
        assert page.get_by_text('±10° · не е проверено спрямо еталон', exact=True).first.is_visible()
        for theme in ['dark', 'light']:
            page.evaluate(f'document.documentElement.dataset.theme = "{theme}"')
            for language in ['bg', 'en']:
                page.locator('#language').select_option(language)
                for width in [1280, 390]:
                    page.set_viewport_size({'width': width, 'height': 960})
                    screenshot(f'coach-fieldtests-{language}-{width}-{theme}', full_page=True)
        page.locator('#language').select_option('bg')
        page.set_viewport_size({'width': 1280, 'height': 960})
        page.locator('.subnav').get_by_role('button', name='Рекорди', exact=True).click()
        page.locator('.record-status').wait_for()
        for theme in ['dark', 'light']:
            page.evaluate(f'document.documentElement.dataset.theme = "{theme}"')
            for language in ['bg', 'en']:
                page.locator('#language').select_option(language)
                for width in [1280, 390]:
                    page.set_viewport_size({'width': width, 'height': 960})
                    screenshot(f'coach-records-{language}-{width}-{theme}', full_page=True)
        page.locator('#language').select_option('bg')
        page.set_viewport_size({'width': 1280, 'height': 960})
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()

        # SPEC 10.3: the athlete's week under Today, and "not feeling 100%" (set through the API, as the phone does).
        login('athlete1')
        page.locator('#week').wait_for()
        assert page.locator('#week').get_by_text('Среден прием на протеин (г)', exact=True).count() == 1
        week_polls = []

        def simulate_pending_week(route):
            response = route.fetch()
            week_polls.append(route.request.url)
            pending = len(week_polls) == 1
            route.fulfill(response=response, json={**response.json(), 'phrasing': pending,
                                                   'text': None if pending else 'Обобщение на седмицата.'})

        page.route('**/api/me/week?*', simulate_pending_week)
        page.evaluate("load('today')")
        expect(page.locator('#week [role=status]')).to_have_text('Обобщението се подготвя…')
        expect(page.locator('#week .week-text')).to_have_text('Обобщение на седмицата.')
        assert len(week_polls) == 2
        page.unroute('**/api/me/week?*')
        assert page.evaluate("""async () => (await fetch('/api/me/days/' + apiDay() + '/adjustment', {method: 'PUT',
            headers: {'Authorization': 'Bearer ' + state.token, 'Content-Type': 'application/json'},
            body: JSON.stringify({reason: 'tired', mode: 'lighter'})})).status""") == 200
        page.evaluate("load('today')")
        page.locator('.today-hero').get_by_text('Не сте на 100%', exact=True).wait_for()
        assert page.locator('.today-hero').get_by_text('умора · по-леко днес', exact=True).is_visible()
        expect(page.locator('#week').get_by_role('heading', name='Тази седмица', exact=True)).to_be_visible()
        for title in ('Тренировки', 'Постоянство', 'Самочувствие и храна', 'Рекорди'):
            expect(page.locator('#week').get_by_role('heading', name=title, exact=True)).to_be_visible()
        assert page.locator('#week .stat-line small').filter(has_text='от последните').count() >= 1
        assert page.locator('#week-next').is_disabled()
        dates = page.locator('#week .section-head .muted').inner_text()
        page.locator('#week-prev').click()
        expect(page.locator('#week .section-head .muted')).not_to_have_text(dates)
        assert not page.locator('#week-next').is_disabled()
        page.locator('#week-next').click()
        expect(page.locator('#week .section-head .muted')).to_have_text(dates)
        for theme in ['dark', 'light']:
            page.evaluate(f'document.documentElement.dataset.theme = "{theme}"')
            for language in ['bg', 'en']:
                page.locator('#language').select_option(language)
                # Today reloads to get the findings in this language.
                page.wait_for_function(f"() => state.todayData?.language === '{language}' && document.querySelector('#week')")
                page.wait_for_timeout(800)  # the reload's render replaces #week; capture after it settles
                for width in [1280, 390]:
                    page.set_viewport_size({'width': width, 'height': 960})
                    page.locator('#week').scroll_into_view_if_needed()
                    page.locator('#week').screenshot(path=str(output / f'athlete-week-{language}-{width}-{theme}.png'))
                    assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
                    page.evaluate('window.scrollTo(0, 0)')
                    screenshot(f'athlete-today-adjusted-{language}-{width}-{theme}')
        page.locator('#language').select_option('bg')
        page.set_viewport_size({'width': 1280, 'height': 960})
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()

        # SPEC 9: coach readiness board, morning digest and nudges (the seed has every state).
        login('coach')
        page.locator('.main-nav').get_by_role('button', name='Готовност', exact=True).click()
        page.locator('.rd-table').wait_for()
        assert page.locator('.rd-table tbody tr').count() == 6
        statuses = set(page.locator('.rd-table .rd-status').all_text_contents())
        assert {'Добре', 'Нормално', 'Внимание', 'Още се учи'} <= statuses, statuses
        assert page.locator('.rd-table .rd-not-100').all_text_contents() == ['Не е на 100%']  # neutral, no reason
        assert page.locator('.rd-digest').get_by_text('Няма отчет: Мартин Колев', exact=True).is_visible()
        assert page.locator('.rd-digest').get_by_text('Под обичайното: Борис Петров', exact=True).is_visible()
        digest_polls = []

        def simulate_pending_digest(route):
            response = route.fetch()
            digest_polls.append(route.request.url)
            route.fulfill(response=response, json={**response.json(), 'phrasing': len(digest_polls) == 1})

        page.route('**/api/team/digest?*phrased=true*', simulate_pending_digest)
        page.locator('#digest-phrase').click()
        expect(page.locator('.rd-digest [role=status]')).to_have_text('Обобщението се подготвя…')
        expect(page.locator('.rd-digest [role=status]')).to_have_text('Няма готово обобщение. Вижте фактите по-долу.')
        assert len(digest_polls) == 2
        page.unroute('**/api/team/digest?*phrased=true*')
        page.locator('#rd-group').select_option(label='Състезатели')
        expect(page.locator('.rd-table tbody tr')).to_have_count(3)
        page.locator('#rd-group').select_option(label='Целият клуб')
        expect(page.locator('.rd-table tbody tr')).to_have_count(6)
        page.locator('#rd-sort').select_option('name')
        assert page.evaluate('document.activeElement.id') == 'rd-sort'
        for theme in ['dark', 'light']:
            page.evaluate(f'document.documentElement.dataset.theme = "{theme}"')
            for language in ['bg', 'en']:
                page.locator('#language').select_option(language)
                expect(page.locator('.rd-digest h2')).to_have_text('Сутрешен преглед' if language == 'bg' else 'Morning digest')
                for width in [1280, 390]:
                    page.set_viewport_size({'width': width, 'height': 960})
                    screenshot(f'coach-board-{language}-{width}-{theme}', full_page=True)
        page.locator('#language').select_option('bg')
        page.set_viewport_size({'width': 1280, 'height': 960})
        page.locator('#nudge-all').click()
        page.get_by_text('Напомнянето е изпратено.', exact=True).wait_for()
        assert page.locator('#nudge-all').is_disabled()
        assert page.locator('.rd-table').get_by_text('Напомнено днес', exact=True).count() == 1
        page.locator('#nudge-all').wait_for()
        screenshot('coach-board-nudged-bg-1280-light', full_page=True)
        # This seeded athlete has more than 500 diary entries. An older day must still show every meal.
        page.get_by_role('button', name='Отбор', exact=True).click()
        page.locator('.roster-link', has_text='Елена Димитрова').click()
        page.locator('.subnav').get_by_role('button', name='Хранене', exact=True).click()
        page.locator('#nutrition-day').wait_for()
        # A meal logged from the athlete's client must leave the coach's open goal editor intact.
        page.locator('#nutrition-setGoal').click()
        protein = page.locator('.goal-progress input[name=protein_g]')
        protein.fill('177')
        athlete_login = page.request.post(url.rstrip('/') + '/api/auth/login',
                                          data={'email': 'athlete6@demo.test', 'password': 'demo1234'})
        assert athlete_login.ok
        meal = page.request.post(url.rstrip('/') + '/api/food-logs',
                                 headers={'Authorization': 'Bearer ' + athlete_login.json()['token']},
                                 data={'day': page.locator('#nutrition-day').input_value(), 'meal': 'snack',
                                       'label': 'Browser test snack', 'kcal': 23})
        assert meal.ok
        page.wait_for_function('id => state.foodLogs.some(row => row.id === id)', arg=meal.json()['id'])
        expect(protein).to_have_value('177')
        expect(protein).to_be_focused()
        day, count = page.evaluate("""async () => {
            const path = '/api/food-logs?athlete_id=' + state.selected.id;
            const [older] = await api(path + '&offset=500&limit=1');
            const rows = await allPages(path + '&from=' + older.day + '&to=' + older.day);
            return [older.day, rows.length];
        }""")
        page.locator('#nutrition-day').fill(day)
        page.wait_for_function('day => state.nutSummary.day === day', arg=day)
        expect(protein).to_have_count(0)
        page.locator('.daily-food summary').click()
        expect(page.locator('.daily-food tbody tr')).to_have_count(count)
        page.set_viewport_size({'width': 390, 'height': 844})
        assert page.locator('.daily-food .table-scroll').evaluate('el => el.scrollWidth > el.clientWidth')
        assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
        page.set_viewport_size({'width': 1280, 'height': 960})
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()

        login('athlete1')
        page.get_by_role('button', name='Класация', exact=True).click()
        page.locator('.board-table').wait_for()
        assert page.locator('.board-table tr.own-row').count() == 1
        assert page.locator('#leaderboard-opt-in').is_checked()
        assert page.locator('.board-hidden').count() == 0
        page.locator('#leaderboard-opt-in').uncheck()
        page.locator('.board-table tr.own-row').wait_for(state='detached')
        assert not page.locator('#leaderboard-opt-in').is_checked()
        page.locator('#leaderboard-opt-in').check()
        page.locator('.board-table tr.own-row').wait_for()
        page.evaluate('document.documentElement.dataset.theme = "dark"')
        screenshot('athlete-leaderboard-bg-1280-dark', full_page=True)
        page.locator('.main-nav').get_by_role('button', name='Преглед', exact=True).click()
        page.locator('.subnav').get_by_role('button', name='Рекорди', exact=True).click()
        page.locator('.record-hero .flight-lane').first.wait_for()
        assert page.locator('.record-status').count() == 0
        screenshot('athlete-records-bg-1280-dark', full_page=True)
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()

        login('athlete1')
        page.locator('.overview-hero').wait_for()
        assert page.get_by_role('button', name='Отбор', exact=True).count() == 0
        # Athlete training, nutrition and form sections plus the assistant panel (SPEC section 6).
        page.locator('.subnav').get_by_role('button', name='Тренировки', exact=True).click()
        page.get_by_role('heading', name='Дневник на сериите', exact=True).wait_for()
        page.locator('.subnav').get_by_role('button', name='Хранене', exact=True).click()
        page.locator('.daypicker').wait_for()
        page.locator('figure svg').first.wait_for()
        unique_axes()
        assert page.evaluate('document.documentElement.scrollWidth <= window.innerWidth')
        page.locator('.subnav').get_by_role('button', name='Техника', exact=True).click()
        # On a freshly seeded database the technique ledger may be empty; then the empty note is a match,
        # while seeded form sets carry a "Клек" heading. Assert whichever the seed produced.
        try:
            page.get_by_text('Още няма записи на техника.', exact=True).wait_for(timeout=3000)
        except Exception:
            page.get_by_role('heading', name='Клек', exact=True).first.wait_for()
            page.get_by_role('cell', name='#1', exact=True).first.wait_for()
        page.route('**/api/form/exercises', lambda route: route.fulfill(json=[{
            'id': 'demo_hold', 'name_bg': 'Тестово задържане', 'name_en': 'Demo hold', 'mode': 'hold',
            'sided': True, 'view': 'side', 'checks': [{'key': 'angle', 'label_bg': 'Ъгъл', 'label_en': 'Angle', 'unit': '°'}]}]))
        page.route('**/api/form?*', lambda route: route.fulfill(json=[{
            'exercise': 'demo_hold', 'mode': 'hold', 'source': 'live', 'side': 'L', 'view': 'side',
            'created_at': '2026-11-19T10:00:00Z', 'hold_ms': 8400, 'in_band_ms': 6200, 'warnings': [],
            'repetitions': [{'index': 1, 'status': 'complete', 'checks': {'angle': 64.0}}]}]))
        page.locator('.subnav').get_by_role('button', name='Техника', exact=True).click()
        page.get_by_role('heading', name='Тестово задържане').wait_for()
        assert page.get_by_text('6,2', exact=True).is_visible()
        assert page.get_by_role('columnheader', name='Ъгъл (°)').is_visible()
        unique_axes()
        screenshot('athlete-form-catalogue-bg', full_page=True)
        page.unroute('**/api/form/exercises')
        page.unroute('**/api/form?*')
        assert page.locator('.assistant-panel').count() == 1
        page.locator('.assistant-panel > summary').click()
        page.locator('#assistant-input').wait_for()
        page.locator('.subnav').get_by_role('button', name='Моите скокове', exact=True).click()
        page.locator('svg').nth(3).wait_for()
        with page.expect_download() as result:
            page.get_by_role('button', name='Изтеглете данните си', exact=True).click()
        assert result.value.suggested_filename.endswith('.json')
        page.get_by_role('button', name='Изтрийте моите записи', exact=True).click()
        assert page.evaluate('document.activeElement.dataset.action') == 'confirmDelete'
        page.get_by_text('Скоковете, тестовете за техника, отчетите, тренировките, хранителният дневник и разговорите с помощника ще бъдат изтрити окончателно. Профилът Ви остава.', exact=True).wait_for()
        page.get_by_role('button', name='Отказ', exact=True).click()
        assert page.evaluate('document.activeElement.dataset.action') == 'delete'
        assert page.locator('svg').count() == 6
        page.get_by_role('button', name='Изтрийте моите записи', exact=True).click()
        page.get_by_role('button', name='Потвърдете изтриването', exact=True).click()
        page.get_by_text('Записите Ви са изтрити.', exact=True).wait_for()
        assert page.locator('svg').count() == 0
        # A coach-only address opens the athlete's start page and a lost connection shows an offline message;
        # signing out still works offline.
        page.evaluate("location.hash = '#team'")
        expect(page).to_have_url(re.compile('#today$'))
        page.context.set_offline(True)
        page.locator('main nav').get_by_role('button', name='Моите сесии', exact=True).click()
        page.get_by_text('Няма връзка със сървъра. Проверете интернета и опитайте отново.', exact=True).wait_for()
        page.get_by_role('button', name='Изход', exact=True).click()
        page.locator('#login-form').wait_for()
        page.context.set_offline(False)
        assert not errors, errors
        assert not external, external
        browser.close()
        print('Browser: coach, admin, athlete workflows; BG/EN; desktop/phone; zero page errors or external requests; screenshots saved.')


if __name__ == '__main__':
    check()
