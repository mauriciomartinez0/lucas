# Design spec — minimal redesign

Replaces the Phase 1 spec (tabs, teal accent, SF Symbols). The layout follows the look of MonAi, measured
on its public App Store screenshots at the user's request. We copy no assets: the name, icon, texts and
illustrations are ours, emoji are the system's, and Nunito is under the SIL Open Font License
(`ios/Shared/Fonts/OFL.txt`).

All values are points on a 393 pt wide iPhone. Tokens live in `ios/Shared/Theme.swift`, shared controls in
`ios/Pulso/Components/`. Views never hardcode a color, font or shadow that has a token.

## 1. Principles

1. One screen. No tab bar and no navigation titles: everything else is a sheet.
2. Near-white background, near-black ink, gray fills. Color appears only in category tints, the coral
   microphone and the green/coral badges.
3. Controls float: white pills and circles with a very soft shadow, no borders.
4. Numbers are the heroes: heavy Nunito, the "$" small and light.
5. Two modes. **Simple** (default): what you spent, gray bars. **Avanzado**: income, balance, budgets, colors.
6. Accessible: Dynamic Type everywhere, 44 pt targets, VoiceOver labels on every control, Reduce Motion
   respected, color never the only cue.

Copy is es-CO, informal "tú", sentence case, no exclamation marks. The app's name is never written in a
text: use `Brand.name`.

## 2. Tokens

| Token | Light | Dark |
|---|---|---|
| `background` | `#FBFBFB` | `#0B0B0C` |
| `surface` | `#FFFFFF` | `#1C1C1E` |
| `fill` | `#F0F0F0` | `#2A2A2D` |
| `ink` / `inkSecondary` | `#161618` / `#6B6B70` | `#F5F5F7` / `#A1A1A8` |
| `inkTertiary` (large placeholders, handles) | `#8A8A90` | `#7A7A80` |
| `coral` / `green` | `#F05B55` / `#557F40` | `#F05B55` / `#6FA055` |

Category tints are pastel, the same in both appearances, with `inkOnTint` text. Each category has one emoji:
Mercado 🥑, Restaurantes 🍔, Transporte 🚗, Hogar 🏠, Servicios 💡, Salud 💊, Entretenimiento 🎮, Compras 🛍️,
Educación 📚, Transferencias 💸, Otros 📦.

Money: hero `3.646.350` + small light `$`; rows `$ 70.000`; bars `1,16M`, `829k`, `950`. Dates in pills: `5/07/26`, or
`miércoles 30/12/26` in the current week (Monday to Sunday).

## 3. Screens

Full-height sheets use `Theme.fullSheet`: the home screen stays dimmed behind them instead of shrinking on black.

### 3.1 Home

- Header (margin 16, 13 below the safe area): list pill, height 44, "Personal ⌄" 16 bold; on the right the
  calendar and settings circles (44), 8 apart. It stays in place while the content scrolls and fades under it.
- Total, centered: 49 extra bold; `$` 30 light, secondary color, on the baseline, 2 after the number. It shrinks
  to fit one line. Right above it, 12.5 secondary, what it counts: "Gastado en diciembre", "Balance de diciembre"
  (Avanzado) or, while searching, "Gastado en los resultados".
  - Simple: month's spend.
  - Avanzado: balance with a 20 badge (green plus / coral minus) before it, shown as a magnitude. Above its caption, 12.5:
    "**$ 218.650** sobre presupuesto" (amount in `negativeText`) or "**$ 40.000** por gastar". Below it, the
    segmented pill (height 45, surface, shadow, inner padding 4): expenses and income, each with a 12 badge and
    16 bold amount; the selected one sits on `fill`.
- Accounts, only if there are any: under the total, a row of white pills (height 32, scroll sideways when they don't
  fit) with emoji, name 12.5 and balance 12.5 bold. Tap opens the account. With two or more, a line above them adds
  them up, "Tienes **$ 1.500.000** en tus cuentas", and the caption of each movement also names its account:
  "Restaurantes · Nu".
- Bars (scroll sideways, content margin 20): width 80, gap 12, continuous corners 20, tallest 306, bottom aligned.
  From the bottom (16 inset): percentage 12.5 secondary (only with a budget), amount 14 bold, emoji 22.
  Shorter than 90: emoji and amount in one row, no percentage. Minimum height 47.
  - Simple: `fill`, no budget outline.
  - Avanzado: category tint. The budget is a dashed outline of the same width (2 pt, dash 7/5). Over budget: dark,
    drawn over the bar. Under: light gray, behind the bar, so only the part above it shows.
  - Tap: filters the list to that category (other bars fade to 35 %); tap again to clear.
- List grouped by day: date pill (left) and day total pill (right), height 22, surface with shadow, 12.5 secondary.
  Rows: `MovementRow`, about 90 apart. Tap edits; long press offers Editar and Eliminar; VoiceOver has the same
  actions.
- Bottom, over a fade to `background`: left pill (height 44) with "+" and search; right the coral microphone, 64.
- Search: the bottom pill grows into a field with the chosen tags as gray capsules inside, plus a separate "✕"
  circle, above the keyboard. Tag suggestions scroll above it. Bars are hidden; the total shows the sum of the
  results, over all months.
- Empty month: `EmptyState`, bars hidden.

### 3.2 Entry (new and edit)

Full-height sheet on `background`. Close circle at the top right. The block is vertically centered in the space
left by the keyboard, leading margin 24:

- Chips (12.5 semibold on `fill`, corner 8): date "25 dic 2026 ⌄", "Una vez ⌄", list "Personal ⌄"
  (only with more than one list). In avanzado, or with accounts, also "Gasto ⌄ / Ingreso ⌄".
- Title, 28 bold, up to 3 lines, placeholder "¿En qué gastaste?".
- Amount, 28 bold, `$` before it, grouped while typing, decimal pad.
- Category capsule (outline 1.5 ink, height 42): emoji, name 16 bold, "›". It is suggested from the title until the
  user picks one. Opens the category grid.
- Account capsule, same style with "⌄", next to it (below if they don't fit); only with accounts. It starts with the
  account that title used last, or the last one used in the list. "Sin cuenta" is always possible.

Bottom bar: suggested tags (white capsules, scroll sideways); below, the tag field (height 48, corner 12, outline
1.5 ink, chosen tags as capsules inside, placeholder "Etiqueta"), the outlined trash button (edit only) and the dark
check button (48, corner 12).

### 3.3 Voice

Full screen over a slow mesh of cream, lavender, coral and deep violet. Centered text 28 semibold, white: first
"Cuéntame todo sobre tu movimiento" at 60 %, then the live transcript. Bottom: translucent close circle (left, 52)
and coral check (right, 64). Recognition runs **on the device only**. If it is not available or not allowed, the
screen says why and offers to type instead.

Then `VoiceReviewSheet`: a short sheet with the title (28 bold), the amount with a light `$`, and three chips
(height 40): "Etiquetas · 1" on lavender, the category on its tint at 25 %, "··· Más" (opens 3.2 with everything
filled in). Below, a full-width dark "Guardar" button. Without an amount, 3.2 opens directly.

### 3.4 Sheets

White (`surface`), corner 36, `SheetHeader`. Rows: 55 circle, title 16 bold, subtitle 13 secondary.

- **Tus listas**: "+" and pencil in the header; each list with emoji, name and number of movements; check on
  the current one.
- **Periodo**: year with arrows and a 3-column grid of months (corner 18, `fill`; current selection dark; the
  month's spend under its name; future months disabled).
- **Ajustes**: mode switch with a short explanation, Categorías, Presupuestos (avanzado), Movimientos recurrentes,
  Borrar todos los datos, version.
- **Cuentas** (Ajustes, or a pill on Home): total on a `fill` card, one row per account with its balance, and "Pasar
  plata entre cuentas" from two accounts on. Each account's page has its balance, what entered and left this month and
  its movements and transfers by day.
- **Importar y exportar** (Ajustes): two `fill` cards. "Importar" picks a copy made by the app (`.json`) or a backup of
  Money Manager for iPhone (`.mmbak`) → summary of what comes and how the accounts end up → "Importar todo".
  "Exportar" saves a copy of everything in Archivos.
- **Bitácora** (Ajustes, optional): sign in → summary of the first connection (what goes, what comes, possible duplicates
  with a switch each, categories to join) → "Conectar". Then the state of the sync in one line, "Sincronizar ahora" and
  "Cerrar sesión".
- **Categorías**, **Presupuestos**, **Recurrentes**: same row language; editing opens a second sheet.

#### How balances work

- The user types what the bank shows today. From then on the balance is that amount plus income, minus expenses, plus
  or minus transfers of that account. There is no connection to any bank.
- Whatever happened before the typed balance is already in it: movements of earlier days never change it, nor do those
  of the same day that were entered before it. Typing a new balance starts again from that moment.
- Accounts are common to all lists. A transfer between accounts is not a movement: it never reaches the totals, bars or
  budgets.
- Deleting an account keeps its movements, without an account.
- By voice, "con Nequi", "desde la cuenta Nu", "en efectivo" (and "a la cuenta Nu" for income) choose the account.
  A name without a preposition stays in the title: "Pago tarjeta Nu" says what was paid, not with what.

#### How importing works

The app recognizes the file by its contents, not by its name. Everything is stored in one save, and bringing the same
file again, or a newer one, adds only what is missing.

A copy made by the app:

- It has movements, accounts, transfers, categories, lists, budgets and recurring rules, but no preferences. It is a JSON
  file without encryption. Copies from earlier versions must always open.
- In a new app the result is the same data. In one with data, what is already there stays as it is; movements deleted
  after the copy come back.
- Accounts, categories and lists with the same name are the same one. The default categories and Personal take the
  copy's changes unless the user already changed them here.

A backup of Money Manager:

- A movement the app already had is completed, not repeated: same day and amount; for those that came from bank emails,
  also when the backup has the amount rounded to thousands. The bank's name for it stays in the note.
- Categories with the same name are the same one, for expenses and income. Subcategories count as their parent.
- Balance corrections made in Money Manager go into the account's first balance: they are not expenses or income.
- Accounts deleted there are not created, but their transfers stay in the other account.
- An account that already exists with the same name keeps the balance typed in the app.

### 3.5 Onboarding

Three pages: large emoji circle, 34 extra bold title, one sentence. Dark capsule button.

### 3.6 Banner

After saving, a black banner grows out of the top of the screen (12 from its sides, 10 from the top, over the status bar, corners 48)
with the movement as a row; its last 38 fade over a blur. Short messages with "Deshacer" use
the same banner. It leaves after 4 s (8 s with an action), on tap or on swipe up; with VoiceOver or Switch Control, a banner
with an action stays until it is dismissed.

### 3.7 Widget

Medium: dark, "¿Cuánto queda?" 20 bold with "Presupuesto" above; the total left at the top right; below, up to six
categories as emoji and the amount left (`negativeText` when negative). Without budgets, or small: month's spend.
