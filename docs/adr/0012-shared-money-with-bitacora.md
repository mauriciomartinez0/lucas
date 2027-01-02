# ADR-0012: Personal list shared with Bitácora

Status: accepted (2027-01-01). Replaces ADR-0007 and ADR-0008, which were never built here.

## Context
Bitácora, the user's personal app, also keeps expenses. Writing each one in both apps, or adding them up twice, makes
no sense. Lucas had no server; Bitácora's has accounts and sync, and can limit a session to the money tables
(`docs/SYNC.md` and ADR-0006 of that repository).

## Decision
1. **Optional.** Without signing in, the app talks to no one. Ajustes → Bitácora connects it with the same account.
2. **One record, not a copy.** Expenses and income of the Personal list, categories and recurring rules are the same
   records in both apps. Balances are only shown there, computed here from every list and transfer.
3. **Changes are found by comparison.** Each shared record has a `Link`: the last version the server had and what this
   app exported then. Every sync compares it with what the app would export now. The screens do not report changes, so
   none can be forgotten, and fields that only Bitácora knows are never overwritten.
4. **The last change wins**, by the time it was made. Links live in the same store as the movements: they are saved,
   restored and erased together. If anything cannot be read, the sync stops, because what is missing counts as deleted.
5. **Nothing is shared before the user reviews it.** The first connection shows what goes, what comes, possible
   duplicates (same amount and day) and how categories join.
6. The logic is in the `BitacoraLink` target of `ios/Packages/PulsoCore`, tested on Linux. The widget does not link it.

## Consequences
- Moving a movement to another list removes it from Bitácora; deleting it in either app deletes it in both.
- A category deleted in Bitácora is hidden here, because other lists may use it.
- Payments that are still pending in Bitácora arrive when they are marked as paid.
- Budgets are not shared: each app has its own.
- "Borrar todos los datos" closes the connection and leaves Bitácora as it is.
- The store has two more tables. They start empty, so existing stores open with an automatic migration.
