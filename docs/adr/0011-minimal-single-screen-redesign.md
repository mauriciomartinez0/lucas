# ADR-0011: Minimal single-screen redesign; bank automation paused

Status: accepted (2026-12-25). Pauses ADR-0004 and ADR-0010.

## Context
The user wants a minimal, iPhone-like app whose design follows MonAi, and to set aside automatic capture
(Gmail, bank notifications, Shortcuts). The Phase 1 interface (four tabs, system lists, teal accent) and the
automation shared screens, copy and onboarding, so keeping both would have meant two designs.

## Decision
1. **One screen plus sheets**, specified in [docs/design/SPEC.md](../design/SPEC.md). Only the look is followed:
   no name, icon, text or artwork of MonAi is used. The font is Nunito (SIL Open Font License), bundled.
2. **Entry by hand or by voice.** Dictation uses Apple's speech recognition on the device only; if the iPhone
   cannot do that, the app offers typing instead of sending audio to a server.
3. **New data:** lists, tags and recurring movements. Budgets belong to a list. New SwiftData columns are optional
   and new tables start empty, so existing stores open with an automatic migration.
4. **Automation is removed from the app**, not hidden: Gmail sync, Nequi email and notification parsers, the
   message intents, background refresh, the review queue and the Google client configuration. The code stays in
   branch `phase-2-capture` at commit `2a71789`; `parser-spec/` stays in this branch.

## Consequences
- Movements imported before stay as normal movements; those that were "Por revisar" count like any other.
- At launch the app deletes the stored Gmail token and sync state. It cannot revoke Google's permission:
  the user removes it at <https://myaccount.google.com/permissions>.
- Shortcuts automations that used the app's actions stop working and should be deleted.
- The two tables of the automation remain in the schema, empty, to avoid a custom migration.
- PDF statement import, the Share Extension and bank messages are no longer planned until automation resumes.
- Before publishing on the App Store, compare the result with MonAi again: guideline 4.1 rejects copies.
