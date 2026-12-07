---
name: domain-modeling
description: "Build and sharpen a project's domain model in GLOSSARY.md. Use when discussing codebase terminology or writing or editing GLOSSARY.md. This project uses OpenSpec instead of ADRs: decisions live in openspec/changes/<name>/."
---

# Domain Modeling

Actively build and sharpen the project's domain model as you design. This is the *active* discipline: challenging terms, inventing edge-case scenarios, and writing the glossary down the moment terms crystallise. (Merely *reading* `GLOSSARY.md` for vocabulary is not this skill: that's a one-line habit any skill can do. This skill is for when you're changing the model, not just consuming it.) Decisions are not written down here; they go into the current OpenSpec change.

## File structure

Most repos have a single [bounded context](https://martinfowler.com/bliki/BoundedContext.html), in the DDD sense:

```
/
├── GLOSSARY.md
├── openspec/
│   ├── specs/                     ← current agreed behavior, one spec per capability
│   │   └── <capability>/spec.md
│   └── changes/                   ← in-flight change proposals
│       └── <change-name>/
│           ├── proposal.md        ← why and what
│           ├── specs/             ← delta specs: what behavior changes
│           ├── design.md          ← how and why: the decisions
│           └── tasks.md
└── src/
```

If a `GLOSSARY-MAP.md` exists at the root, the repo has multiple contexts. The map points to where each one lives:

```
/
├── GLOSSARY-MAP.md
├── openspec/                      ← one shared OpenSpec root: specs/ and changes/
├── src/
│   ├── ordering/
│   │   └── GLOSSARY.md
│   └── billing/
│       └── GLOSSARY.md
```

Create files lazily: only when you have something to write. If no `GLOSSARY.md` exists, create one when the first term is resolved. There is no `docs/adr/` in this repo and none is ever created; OpenSpec owns decisions inside `openspec/changes/<name>/`.

## During the session

### Challenge against the glossary

When the user uses a term that conflicts with the existing language in `GLOSSARY.md`, call it out immediately. "Your glossary defines 'cancellation' as X, but you seem to mean Y. Which is it?"

### Sharpen fuzzy language

When the user uses vague or overloaded terms, propose a precise canonical term. "You're saying 'account': do you mean the Customer or the User? Those are different things."

### Discuss concrete scenarios

When domain relationships are being discussed, stress-test them with specific scenarios. Invent scenarios that probe edge cases and force the user to be precise about the boundaries between concepts.

### Cross-reference with code and specs

When the user states how something works, check whether the code agrees. If you find a contradiction, surface it: "Your code cancels entire Orders, but you just said partial cancellation is possible. Which is right?" Also cross-reference the OpenSpec artifacts: `openspec/specs/<capability>/spec.md` for current behavior, and `openspec/changes/<name>/specs/` for the delta specs of the in-flight change. If a spec disagrees with what the user said, surface that too.

### Update GLOSSARY.md inline

When a term is resolved, update `GLOSSARY.md` right there. Don't batch these up: capture them as they happen. Use the format in [GLOSSARY-FORMAT.md](./GLOSSARY-FORMAT.md).

`GLOSSARY.md` should be totally devoid of implementation details and decisions. Do not treat `GLOSSARY.md` as a spec, a scratch pad, or a repository for decisions. Behavior belongs in `openspec/specs/` and in the delta specs of the current change; decisions belong in the current change's `proposal.md` and `design.md` under `openspec/changes/<name>/`; finished changes move to `openspec/changes/archive/`. It is a glossary and nothing else.

### Record decisions in the current OpenSpec change

Only insist on recording a decision in the active change's `design.md` (under `openspec/changes/<name>/`) when all three are true:

1. **Hard to reverse**: the cost of changing your mind later is meaningful
2. **Surprising without context**: a future reader will wonder "why did they do it this way?"
3. **The result of a real trade-off**: there were genuine alternatives and you picked one for specific reasons

If any of the three is missing, skip it: an easily reversed decision will just be reversed, an unsurprising one is nobody's question, and one with no real alternative records the obvious thing.
