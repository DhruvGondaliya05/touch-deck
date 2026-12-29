# Decision 001: Six Curated Themes (Extending `SPEC.md` §7)

- **Date:** 2026-12-29
- **Status:** Owner-approved in Milestone 3 Round 1

## Context
`SPEC.md` §7 originally specified a single dark-first physical-instrument palette with a matching light theme and one signal color. During Milestone 3 Round 1, the owner loved the sculptural minimal direction and requested giving users a curated choice of themes, with **Field Studio** as the default.

## Decision
Provide **6 curated themes** (each with matching **Dark** and **Light** modes, and exactly **one** signal color per theme):
1. **Field Studio** *(default — Cobalt)*
2. **Monolith** *(Vermilion)*
3. **Atelier Stone** *(Jade)*
4. **Amber Console** *(Amber)*
5. **Copper Workshop** *(Copper)*
6. **Ultraviolet Lab** *(Iris)*

All 6 themes live in `design/tokens.json` and generate both `desktop/src/tokens.css` (Windows PC app) and `mobile/lib/design/tokens.dart` (Android phone app).

## Guardrails
- **Muscle-memory invariant:** Layout, spacing, and `≥ 48 dp` touch target coordinates never change when switching themes.
- **Zero latency impact:** Theme selection is strictly local UI styling with no shaders, background photos, or network overhead.
- **WCAG AA verified:** All 12 palettes (6 themes × Dark/Light) pass `≥ 4.5:1` text contrast and `≥ 3.0:1` interactive border/focus contrast automatically inside `design/generate_tokens.mjs`.
- **Both platforms:** Settings on both Windows PC and Android let the owner pick any of the 6 themes and Dark/Light mode.

*(Owner note: `SPEC.md` itself was left unmodified per `AGENTS.md` — this decision record documents the approved refinement.)*
