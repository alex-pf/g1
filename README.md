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

## Покрытие

CI (`quality-gates`) гоняет `flutter test --coverage`, считает line-покрытие из
`coverage/lcov.info` и пишет его в summary джобы. Падение ниже базовой линии
`COVERAGE_BASELINE` (env в `.github/workflows/ci.yml`) = красный check.
Поднимать базовую линию — осознанным PR вместе с ростом числа тестов.

Badge в шапке README обновляется автоматически с каждого пуша в main:
джоба `coverage-badge` публикует shields-endpoint JSON в ветку `badges`.
