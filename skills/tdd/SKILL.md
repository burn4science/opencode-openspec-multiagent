---
name: tdd
description: Test-driven development in any stack: red-green loop, one vertical slice at a time, tests at public seams, observed expected-failure evidence. Use when implementing new behavior or fixing a bug test-first, when working through the coding tasks of an approved openspec change, or when TDD / red-green-refactor is mentioned. Python mechanics live in the python-testing skill.
license: MIT
author: Matt Pocock - adapted by Stefan Grandl
version: 1.0.2
---

# Test-Driven Development

TDD is the red -> green loop. This skill is the reference that makes that loop produce tests worth keeping: what a good test is, where tests go, the anti-patterns, the rules of the loop. Consult it before and during every cycle, not after.

In the openspec workflow this is the implementation discipline: the loop runs inside an approved change, after the spec exists and has signoff. Each task in the change's tasks is a ready-made slice; a task larger than one behavior gets sliced into behaviors, one cycle each. When exploring, read `GLOSSARY.md` (if it exists) so test names and interface vocabulary match the project's domain language, and respect design decisions recorded in the change's design and in archived changes touching the same area. When the active schema has no tasks artifact, slice by ADDED or MODIFIED requirement, one scenario per cycle.

## What a good test is

Tests verify behavior through public interfaces, not implementation details. Code can change entirely; tests shouldn't. A good test reads like a specification: "user can checkout with valid cart" names a capability and survives refactors. An approved change already wrote that specification: take the RED test from the change's specs and scenarios, not from the implementation you imagine.

Mechanics and mocking rules live in the stack's testing skill (Python: `python-testing`).

## Seams: where tests go

A **seam** is the public boundary you test at, where you observe behavior without reaching inside. Tests live at seams, never against internals.

**Test only at agreed seams.** The seams come from the approved change: its acceptance criteria, specs, and tasks. You can't test everything, so agreed seams land testing effort on critical paths and complex logic instead of every edge case. A seam the change doesn't determine is a spec gap: surface it through the workflow instead of writing a test that guesses. When the shape of the interface itself is in question, that is a design decision: route it to the change's design, not the loop.

## Anti-patterns

- **Implementation-coupled**: mocks internal collaborators, tests private methods, or verifies through a side channel. The tell: the test breaks on refactor, but behavior hasn't changed.
- **Tautological**: the assertion recomputes the expected value the way the code does, so it passes by construction. Expected values come from an independent source: a literal, a worked example, the spec.
- **Mock drift**: a boundary mock behaves in ways the real dependency never would. Source mocks from a recorded response, the dependency's docs or types, or a contract test.
- **Horizontal slicing**: all tests first, then all code. Bulk tests verify _imagined_ behavior. Work in **vertical slices** instead: one test -> one implementation -> repeat, each a **tracer bullet** that answers what the last cycle taught you.

## Rules of the loop

- **Red before green.** Write the failing test first; for a bug fix, that failing test is the regression test, written from the observed bug. Run it with the affected stack's canonical targeted command and confirm it fails for the expected reason (missing behavior, not a typo). Passes immediately? It tests existing behavior: fix it or drop it. Then write only enough code to pass.
- **One slice at a time.** One seam, one test, one minimal implementation per cycle. Don't anticipate future tests or add speculative features.
- **Pure refactoring** changes no behavior: existing or characterization tests cover it and stay green; no new RED is needed.
- **Refactoring is not part of the loop.** It belongs to the review stage: keep each cycle minimal, and let cleanup happen in review while the tests stay green.
- **Evidence, no invention.** Report the observed RED failure and GREEN pass per cycle, and the final aggregate check per affected stack; never claim a run you did not perform. Exceptions (documentation-only, throwaway prototype, generated code, config/infra-only change, no test runner) are only those the task declared or the coordinator approved; hit one mid-task, pause and ask.
