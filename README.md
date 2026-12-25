# Pocket Budget

Arabic and English expense tracker, written in Flutter. One code base for Android, iPhone and the web. The data stays on the device.

Income and expenses with descriptions that complete from earlier records, quick entry ("خمسين جنيه أكل"), monthly repeating items, budgets, savings goals, search over all months, Excel export and import for transactions and goals, backup files and a lock with a PIN, fingerprint or face.

## Code

| File | What is in it |
|---|---|
| `lib/core.dart` | Dates, amounts, budget and goal maths, suggestions, quick entry |
| `lib/excel.dart`, `lib/excel_import.dart` | Writing and reading Excel workbooks |
| `lib/app.dart` | Saving, backup reminder, PIN, reading data from the earlier Android version |
| `lib/screens.dart`, `lib/sheets.dart`, `lib/lock.dart` | Screens, forms and the lock |
| `test/` | Compares every calculation with the earlier app, and uses the app like a person would |

## Builds

Every change on the default branch runs the tests, then builds all versions. The results are on the `builds` branch.

- **Android:** signed with a temporary test key. Sign it again with the real key before installing or publishing. Never add that key or its password to this repository.
- **iPhone (web):** published with GitHub Pages. Open it in Safari, then Share > Add to Home Screen.
- **iPhone (App Store):** compiles on every build, unsigned. Installing or publishing it needs an Apple Developer account.

Fonts: Cairo (SIL Open Font License, `assets/fonts/OFL.txt`) and a subset of Noto Color Emoji (SIL Open Font License).
