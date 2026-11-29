# VuhDo for Sirus

[![Release](https://img.shields.io/github/v/release/danilEl2/Vuhdo_Sirus.su?include_prereleases&label=release)](https://github.com/danilEl2/Vuhdo_Sirus.su/releases)
[![WoW Sirus](https://img.shields.io/badge/WoW-3.3.5-blue)](https://sirus.su)
[![branch](https://img.shields.io/badge/branch-dev-informational)](#)

Модификация VuhDo для Sirus.su: отображение поглощений на рейд-фреймах.

## Содержание

- [Возможности](#возможности)
- [Требования](#требования)
- [Установка](#установка)
- [Настройка](#настройка)
- [Скриншоты](#скриншоты)
- [История изменений](#история-изменений)
- [Лицензия и благодарности](#лицензия-и-благодарности)

## Возможности

- Отображение поглощения на рейд-фреймах поверх полосы здоровья и входящего исцеления
- Чтение значения через `UnitGetTotalAbsorbs(unit)` и `VUHDO_getAbsorbOnUnit()`
- Отдельные цвета abs-бара при полном и неполном HP, а также при переполнении щита
- Раздельное отображение входящего исцеления: свои и чужие полосы
- Опциональная подсветка переполнения abs-бара (over-absorb glow)
- Цветовая лестница щита по кратности max HP (1–2× / 2–3× / 3×+) и excess-фрейм (круг сверх 1× до 5×)
- Выбор текстуры заливки abs-бара для полного и неполного HP
- Настройка интервала опроса поглощений (500–5000 мс)
- Автовключение отображения поглощений на Sirus при наличии `UnitGetTotalAbsorbs`
- Полезно ДЦ-жрецам для мониторинга эффектов `Слово Силы: Щит`, дополнительного поглощения от таланта `Божественное покровительство`, а также других эффектов поглощения

## Требования

- Клиент [Sirus.su](https://sirus.su) (Wrath 3.3.5)
- Основа: **VuhDo 2.23**
- Не устанавливайте параллельно стандартный VuhDo с Curse/Wago — используйте только эту версию

## Установка

1. Скачайте архив из [Releases](https://github.com/danilEl2/Vuhdo_Sirus.su/releases) (тег **`v2.23.10`** или новее).
2. Распакуйте папки `VuhDo` и `VuhDoOptions` в `World of Warcraft\Interface\AddOns\`.
3. Если установлен другой VuhDo — удалите или переименуйте его папки.
4. Перезагрузите интерфейс: `/reload`.

## Настройка

1. Откройте настройки VuhDo: `/vd`.
2. Включите отображение: **Общее → Входящее → «Поглощение»** (по умолчанию выключено).
3. Задайте текстуры abs-бара: **Общее → Входящее → «Настройки поглощений»** — «Поглощения (неполное HP)» и «Поглощения (полное HP)».
4. Опционально: **«Цвет. лестница»** и **«Excess-фрейм»** в том же разделе; цвета 2–3× / 3×+ — **Цвета → Режимы**.
5. При необходимости настройте интервал опроса поглощений (рекомендуется 3000–5000 мс).
6. Настройте цвета: **Цвета → Режимы → «Абсорбы»** — отдельно для неполного и полного HP.

## Скриншоты

### Подсказки Sirus

<img width="245" height="86" alt="Tooltip: базовое поглощение от Слова Силы: Щит" src="https://github.com/user-attachments/assets/41c514d2-e78a-49c3-b7c6-dbdf8c0128bd" />
<img width="284" height="76" alt="Tooltip: поглощение с талантом Божественное покровительство" src="https://github.com/user-attachments/assets/d192be49-c940-4456-bc85-4a83810674dc" />
<img width="417" height="78" alt="Tooltip: суммарное поглощение от щита и таланта" src="https://github.com/user-attachments/assets/acca4fa5-1c40-4492-986e-4fea1af14cb2" />

### Меню настроек

<img width="941" height="657" alt="Настройки: включение отображения поглощения во вкладке Входящее" src="https://github.com/user-attachments/assets/bce7ec52-b8e8-481d-b107-ed4f04158d59" />
<img width="942" height="655" alt="Настройки: цвета abs-бара во вкладке Режимы" src="https://github.com/user-attachments/assets/c21f8c66-8f93-4084-a99d-422dc16222e0" />

### Рейд-фреймы

<img width="510" height="245" alt="Abs-бар на групповых фреймах VuhDo" src="https://github.com/user-attachments/assets/c0332918-0306-4804-b781-e91e305918dc" />
<img width="218" height="213" alt="Abs-бар на фрейме одного игрока" src="https://github.com/user-attachments/assets/938cc0ce-c552-4243-9505-96cd6d6215dd" />
<img width="165" height="125" alt="Abs-бар при неполном HP" src="https://github.com/user-attachments/assets/e972f3aa-083a-41c8-bd3a-9ff9c9762d45" />

## История изменений

### v2.23.10 (stable)

- Добавлено: безопасный hide Blizzard frames (hidden parent + defer combat) (#30)
- Добавлено: debounce смены талантов через `C_Talent` / `PLAYER_TALENT_UPDATE_EX` (#31)
- Добавлено: single-pass aura scan в BuffWatch (#32)
- Добавлено: опциональный heal-absorb бар (`ABSORB_SHOW_HEAL_ABSORB`, feature-detect) (#19)
- Добавлено: nil-safe class colors для неизвестных классов Sirus (#33)
- Добавлено: Smart Cast buff только на full HP (`SMARTCAST_BUFF_FULL_HP`, default off) (#34)
- Добавлено: `IsItemInRange` fallback в range-check (#20)
- Добавлено: debuff warn только in-range (`DEBUFF_WARN_RANGE_ONLY`, default off) (#21)
- Добавлено: Sirus healer presets UI (Tools → Profiles) — догон незакоммиченного #28

### v2.23.9 (stable)

- Добавлено: цветовая лестница щита (`ABSORB_COLOR_LADDER`) — цвета 1–2× / 2–3× / 3×+ (`ABSORBS_OVER` / `ABSORBS_X2` / `ABSORBS_X3`)
- Добавлено: excess-фрейм (`ABSORB_EXCESS_FRAME`) — щит сверх 1× как reverse-fill круг 0→100% до 5× с плавным lerp
- Улучшено: tile overlay Shield-Overlay по ширине фрейма (не smear), SetHorizTile/SetVertTile на Sirus
- Улучшено: near-full hysteresis 98.5/96 — мелкий max-HP tick не схлопывает широкий щит (#17)
- Исправлено: `UNIT_AURA` soft-refresh absorbs остаётся включённым даже после `UNIT_ABSORB_AMOUNT_CHANGED` (non-DC щиты на Sirus, #25)
- Исправлено: auth-событие всегда перекрашивает mode-9; при неизменном кэше — one-shot soft re-read ~80 мс без обхода soft-zero (#24, #26)
- Уже на `dev` до этого релиза: каталог Sirus-спеллов для HoT/букетов (#28), клики по numeric spell ID (#29)

### v2.23.8 (stable, включает beta.2–beta.5)

- Добавлено: Peacemaker (Sirus 150605) — group heal в `UnitInRange` не серый при OOR heal-spell (#18)
- Исправлено: скачок abs-бара при мелком изменении max HP — overflow tip пинит ширину справа; near-full fill (#17)
- Исправлено: старый профиль без `SHOW_ABSORBS` больше не держит флаг прошлой сессии (#15)
- Исправлено: Options demo не подмешивает live shields на fake `raidN` через poll/API (#13)
- Исправлено: полный цикл absorbs beta.2–4 (кэш/soft-zero/poll TTL/overshield/life text/max-HP fill/roster)

### v2.23.8-beta.4 (по сравнению с v2.23.8-beta.3)

- Исправлено: кэш absorbs не наследует чужой щит после перестановки `raidN` / Options demo
- Исправлено: `getAbsorbOnUnit` больше не пишет 0 в кэш (не обходит soft-zero confirm)
- Исправлено: one-shot миграция `ABSORB_REFRESH_MS` 1500→3000 (не каждый `/reload`)
- Исправлено: nil-guard `VUHDO_CONFIG` на `UNIT_ABSORB_AMOUNT_CHANGED` и соседних путях
- Исправлено: glow UV зеркалится при `tipAtStart`; life text Missing/Left со щитом
- Исправлено: poll на границе TTL не стирает щит из‑за API-flicker
- Исправлено: `UNIT_HEALTH` soft-refresh до paint; auth absorb — сразу mode-9 (без ≤50 мс lag)
- Исправлено: по истечении max-HP fill pending (~0.2 с) HP перечитывается без ожидания события
- Исправлено: dead/offline poll сбрасывает оверлей через dirty-queue

### v2.23.8-beta.3 (по сравнению с v2.23.8-beta.2)

- Исправлено: мигание/пропадание щита при бафах на max HP (sticky-кэш + soft-zero confirm)
- Исправлено: гонка UNIT_MAXHEALTH — стабилизация текущего HP ~0.2 с, без ложного damage flash
- Улучшено: опрос absorbs в бою (до EVENT_COUNT), dirty-queue для coalesced redraw
- Улучшено: fallback-библиотеки через `<Script>` (без `loadfile`), без подмены `_G.UnitGetTotalAbsorbs`
- Улучшено: over-absorb glow учитывает ориентацию бара (в т.ч. вертикальные)
- Улучшено: дефолт опроса absorbs 3000 мс; адаптеры переинициализируются при загрузке профиля

### v2.23.8-beta.2 (по сравнению с v2.23.8-beta)

- Добавлено: скорость плавной анимации HP — слайдер **Панели → Полосы → «Скорость»** (Медленно / Средне / Быстро)
- Улучшено: ширина abs-бара плавно lerp'ится отдельно от HP
- Улучшено: позиция щита каждый кадр считается от displayed HP (входящее без lerp)
- Исправлено: при уходе с полного HP overshield не схлопывается в 100–100, а пинится справа той же шириной

### v2.23.8-beta (по сравнению с v2.23.7-beta)

- Добавлено: плавная анимация полосы здоровья (опция **Панели → Полосы → «Плавно» / Smooth**, по умолчанию выкл.)
- Улучшено: при плавной анимации abs/incoming остаются у видимого края HP
- Улучшено: шкала HP/абсорба учитывает переполнение щита, но не сжимается из‑за большого входящего исцеления

### v2.23.7-beta (по сравнению с v2.23.6-beta)

- Исправлено: abs-бар на полном HP — щит рисуется поверх полосы по доле absorb/maxHP (без сжатия шкалы)
- Исправлено: over-absorb glow якорится к краю HP, если текстура абсорба скрыта/нулевой ширины

### v2.23.6-beta (по сравнению с v2.23.5-beta)

- Улучшено: смена специализации — активация раскладки при инициализации, защита от рекурсии, сохранение привязок при загрузке профиля
- Исправлено: границы панелей хранятся как имена SharedMedia (миграция со старых путей), корректный выбор текстуры рамки
- Исправлено: color picker больше не затирает соседние поля (file/edgeSize/insets у BORDER) при смене цвета
- Исправлено: «Применить ко всем панелям» копирует таблицы глубоко, без общего ссылочного состояния

### v2.23.5-beta (по сравнению с v2.23.4-beta)

- Добавлено: поддержка третьей специализации (SPEC_3) — автопрофили, раскладки заклинаний, корректная смена с сохранением привязок
- Улучшено: abs-бар при полном HP — overlay и over-absorb glow только при полном HP
- Улучшено: цвета поглощений и over-absorb glow включены по умолчанию

### v2.23.4-beta (по сравнению с v2.23.3-beta)

- Исправлено: abs-бар рисуется после входящего исцеления (как у Blizzard), устранены артефакты на стыках полос
- Добавлено: раздельные полосы входящего исцеления (свои/чужие) и настройки переполнения поглощения
- Добавлено: цвет входящего исцеления от других игроков в **Цвета → Режимы**

### v2.23.3-beta (по сравнению с v2.23.2-beta)

- Исправлено: abs-бар больше не «прыгает» к центру фрейма при большом входящем исцелении
- Добавлено: настраиваемый интервал опроса поглощений (**Общее → Входящее → Настройки поглощений**)
- Улучшено: на Sirus поглощения включаются автоматически при первом запуске

Полный список релизов: [Releases](https://github.com/danilEl2/Vuhdo_Sirus.su/releases).

## Лицензия и благодарности

Основано на [VuhDo](https://www.wowace.com/projects/vuhdo) (Iza@Gilneas).

Модификация для Sirus.su — [danilEl2](https://github.com/danilEl2).
