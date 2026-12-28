# Визуальный эталон BUNKER

Образцы из SwiftUI в ревизии `21750d912a66632ff12de52ec7c8729ac4aa81d5` сняты с демонстрационными данными в окне 1140 × 764 pt при 2×. CI сверяет SHA-256 исходных PNG. Изменение эталона требует отдельного визуального согласования. При обновлении руководства сохраняйте исходники эталона, даже если для него понадобятся новые иллюстрации.

- [Недавние](../screens/recent.png) — проверить ширину списка, число видимых записей, заголовки, отступы сообщений и нижнюю строку.
- [Инспектор](../screens/inspector.png) — поиск «послесвечение», беседа «Прокрутка журнала», локальный поиск «инерция». Проверить фрагменты, выделение обоих запросов, позицию сообщения 007, видимость ответа 008 и кнопку копирования.

## Локальная проверка

Из корня проекта на Mac с Retina, настроенным CloudSearchMCP и зависимостями проекта. Используйте отдельные каталоги сборки текущей рабочей копии. Переменные SIGN_IDENTITY и DEVELOPMENT_TEAM задают локальную подпись.

```sh
set -eu
shasum -a 256 -c Docs/VisualBaseline/SHA256SUMS
folder=$(PYTHONDONTWRITEBYTECODE=1 python3 Docs/demo.py)
: "${dd:?DerivedData}" "${packages:?SourcePackages}" "${cache:?SwiftPM cache}"
mkdir -p "$dd"
out=$(mktemp -d "$dd/visual.XXXXXX")
export TEST_RUNNER_BUNKER_DEMO_DIALOGS="$folder/dialogs"
export TEST_RUNNER_BUNKER_DEMO_PNG="$out/pilot.png"
xcodebuild test -project BUNKER.xcodeproj -scheme BUNKER -configuration Debug \
  -destination 'platform=macOS,arch=arm64' -parallel-testing-enabled NO \
  -derivedDataPath "$dd" -clonedSourcePackagesDirPath "$packages" -packageCachePath "$cache" \
  -onlyUsePackageVersionsFromResolvedFile -disableAutomaticPackageResolution \
  CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY="$SIGN_IDENTITY" DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM"
swiftc -O Docs/VisualBaseline/compare.swift -o "$out/compare"
"$out/compare" "$TEST_RUNNER_BUNKER_DEMO_PNG"
```

## Сравнение Metal до и после правок в PR #15

При сравнении усредняем каждый канал sRGB по блокам 8 × 8 физических пикселей. В таблице приведено среднее абсолютное отклонение от SwiftUI по каналам и блокам в диапазоне 0–255. Меньше значит ближе.

| Экран | Верх | Результаты | Переписка | Низ | Инспектор |
|---|---|---|---|---|---|
| Недавние | 13,68 → 8,57 | 13,14 → 3,94 | 13,78 → 8,57 | 14,84 → 9,45 | — |
| Инспектор | 13,51 → 8,66 | 16,07 → 4,77 | 17,09 → 9,77 | 15,74 → 11,01 | 18,96 → 9,61 |

Сравнение выполняется локально. Проверяйте каждую область визуально при исходном масштабе. Средняя ошибка скрывает отдельные пропущенные символы и тонкие линии. Возможны различия сглаживания, переноса строк, свечения, подсветки и времени поиска. Кнопка настроек добавлена после создания эталона и сохранена. Остальные состояния, движение луча, прокрутка и частота кадров требуют отдельных проверок.
