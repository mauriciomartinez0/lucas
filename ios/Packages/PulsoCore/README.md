# PulsoCore

Pure Swift domain core of the app. Depends only on the Swift standard library and Foundation (no UI frameworks, no
SwiftData), so it builds and tests on Linux:

```sh
swift test --package-path ios/Packages/PulsoCore
```

Swift 6 language mode; every public type is a `Sendable` value type. Nothing here logs.

## API

| Type | Purpose |
|---|---|
| `Currency` | ISO 4217 code (only `.cop`), minor-unit digits. |
| `Money` | `Int64` minor units + currency. Throwing `adding`/`subtracting`/`multiplied(by:)`/`negated()` (`MoneyError`), `Comparable`, `Sequence<Money>.sum()`. |
| `MoneyFormatter` | Deterministic es-CO `string(_:)`, `compactString(_:)` and `parseKeypadInput(_:)` (`MoneyParseError`). See ADR-0009. |
| `Month` | Year + month; `range(in:)` is `[start, end)` in a time zone (default `TimeZone.bogota`), `previous`, `next`, `daysInMonth`. |
| `CalendarDay` | Local day, used for list grouping. |
| `CategoryID` | String-backed ID; stable for defaults (`"default.mercado"`), lowercase UUID for custom ones. |
| `Analytics` | Pure aggregates: `totals`, `spendByCategory`, `topCategories`, `delta`/`spendDelta`, `effectiveBudgets`, `budgetStatuses`, `dayGroups`. |
| `Dedupe`, `DedupeFingerprint` | Merchant normalization and `isLikelyDuplicate(_:of:)` with a ±10 min window (ADR-0006, ADR-0009). |
| `ManualEntryDraft`, `ManualEntryError` | Manual entry validation; errors carry a String Catalog key and an es-CO default message. |
| `AppGroup` | App Group identifier derivation (ADR-0005). |
| `AmountInput` | Keypad state (§2.4 of the design spec): whole pesos, "," for cents, digit and `maxAmount` caps, live `displayString`. |
| `MoneyFormatter.spokenString` / `widgetString` | VoiceOver form ("45.900 pesos con 50 centavos", never "$") and the widget's standard-or-compact choice. |
| `BudgetProgress`, `BudgetLevel` | Integer percent, bar fraction, remaining/over-by and the normal/warning (≥ 80 %)/over level. |
| `BudgetPlanning` | `change(...)` (insert a budget starting this month, or update this month's) and the "Igual al mes pasado" suggestion. |
| `Analytics.budgetTotal`, `monthsWithData` | Total over several budgets, months with movements. |
| `Transaction`, `SpendingCategory`, `Budget`, `SpendingList`, `RecurringRule` | Canonical record shapes that the SwiftData layer mirrors. |
| `ListID`, `Tags` | List IDs (`.personal` is the default) and tag rules: stored lowercase, without "#" or spaces. |
| `DefaultCategories` | The 11 es-CO defaults, each with an emoji; `Palette` holds the pastel tints in one place. |
| `HomeSummary`, `CategoryBar` | Totals, balance, budget and bars of the home screen for one list and month. |
| `EntryParser`, `ParsedEntry` | "Almuerzo 15 mil ayer #trabajo" → title, amount, date, tags, frequency, direction and category. |
| `Recurrence` | Dates of a repeating movement and the movements that are due. |
| `MoneyFormatter.spacedString` / `numberString` / `barString` | "$ 70.000" (rows), "3.646.350" (hero), "1,16M" (bars). |
| `SpanishDates` | Deterministic es-CO labels: "Hoy", "Lunes 24 de noviembre", "2:15 p. m.", "5/07/26", "25 dic 2026". |
| `CategoryStyleOptions`, `CategoryOrdering`, `CategoryNameValidation` | Editor tints and emoji, category order, name rules. |
| `LegacyCategoryStyle` | Emoji and tints that replace the SF Symbols and colors stored by the first version. |
| `TransactionFilter`, `TransactionSearch`, `MerchantSuggestions` | List/month/category/tag filters, accent-insensitive search, title suggestions. |

## Conventions

- `Transaction.amount` is always positive; `kind` (`expense`/`income`) gives the direction.
- Analytics count every transaction passed in (`confirmed` and `needsReview`); filter first to change that.
  Sums saturate instead of trapping; validated amounts (≤ $10.000.000.000) can't get near the limit.
- A budget applies from its `startMonth` until a newer budget for the same category starts.
- `Analytics`, `HomeSummary` and `BudgetPlanning` don't look at lists: pass one list's movements and budgets.
- `EntryParser` leaves what it doesn't understand in the title. A weekday is its latest occurrence before today
  ("este" and "cada" include today). Bare numbers under 50 are quantities, not amounts.
