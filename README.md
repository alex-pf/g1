# g1

![CI](https://github.com/alex-pf/g1/actions/workflows/ci.yml/badge.svg)
![coverage](https://img.shields.io/endpoint?url=https://raw.githubusercontent.com/alex-pf/g1/badges/coverage.json)

G1 — детская игра, первый продукт фабрики Fabric

## Hello world PWA

Точка входа продукта (issue #1): скелет Flutter-приложения с web-сборкой (PWA).
Долгосрочный путь: **PWA (hello world) → функционал → Android → iPhone**.

- Приложение: `lib/main.dart` — экран «Hello world», заголовок **G1**.
- PWA: `web/manifest.json` (имя G1, иконки), service worker генерируется Flutter при сборке.
- CI: `.github/workflows/ci.yml` — `flutter analyze` + `flutter test` + `flutter build web` на каждый PR в main.

## Разработка

Требуется Flutter SDK stable (в git не коммитится, ставится отдельно, например в `~/flutter`).

```sh
flutter pub get        # зависимости
flutter analyze        # статический анализ
flutter test           # тесты
flutter build web      # релизная web-сборка (build/web)
flutter run -d chrome  # локальный запуск
```

## Разработка через фабрику

Задачи G1 выполняет фабрика [Fabric](https://github.com/alex-pf/fabric):
агент реализует задачу в GitHub Actions, человек ставит задачи и принимает
результат.

### Файлы фабрики

- `AGENTS.md` (корень репозитория) — правила для агента: стек, команды,
  структура репозитория, ворота качества.
- `.fabric.yaml` (корень репозитория) — контракт продукта: доска, движок
  и модель агента, команды проверок, которыми фабрика проверяет G1.

### Как поставить задачу

1. Создать issue в `alex-pf/g1` с разделом «Критерии приёмки» — проверяемыми
   условиями готовности задачи.
2. Добавить карточку issue в колонку **Todo** доски G1 — это передаёт задачу
   фабрике: диспетчер запускает агента, агент реализует задачу и открывает PR.

### Колонки доски

- **Design Review** — дизайн готов. Одобрить: перенести в **Test Dev**.
- **Test Dev** — агенты пишут автотесты до кода, список появится в задаче.
- **Test Review** — тесты готовы. Одобрить: перенести в **Design Approved**,
  начнётся разработка. Доработать: комментарий и перенос в Test Dev.
- **In Progress** — агенты пишут код, пока не пройдут все тесты.
- **Need Review** — работа агента завершена: PR открыт, все тесты проходят,
  сборка на стенде. Доработать: комментарий и перенос в In Progress.
- **Approved** — человек одобрил результат: фабрика мержит PR и переводит
  карточку в Done.

Эксплуатация фабрики (устройство раннера, состояние карточек, действия при
сбоях) — в документе
[docs/actions-runner.md](https://github.com/alex-pf/fabric/blob/main/docs/actions-runner.md).

## Покрытие

CI (`quality-gates`) гоняет `flutter test --coverage`, считает line-покрытие из
`coverage/lcov.info` и пишет его в summary джобы. Падение ниже базовой линии
`COVERAGE_BASELINE` (env в `.github/workflows/ci.yml`) = красный check.
Поднимать базовую линию — осознанным PR вместе с ростом числа тестов.

Badge в шапке README обновляется автоматически с каждого пуша в main:
джоба `coverage-badge` публикует shields-endpoint JSON в ветку `badges`.

## Тестовое превью PR

[Установка отдельного статического хоста, запуск, проверка квитанции и очистка](docs/preview.md).
Для Fabric точка входа — `preview.yml` на `main` с входами `action`, `issue`, `pr`, `sha`.
