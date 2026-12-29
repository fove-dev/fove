---
name: fove-style
description: Write, refactor, and review Luau in Fove using the maintainer's coding style, reactive core and Roblox renderer contracts, and Lute and Studio test conventions.
---

# Fove coding style

Follow [AGENTS.md](../../../AGENTS.md) for project scope. Before editing, read the code and its tests to understand the contract and local conventions. Apply this style to the task's diff and keep broader formatting changes for a separate request.

## Formatting and naming

- Indent with tabs at a display width of four columns. Leave blank lines empty. Preserve intentional vertical spacing after function headers and between steps in a block. Simple blocks can stay on one line.
- Start Luau files with `--!strict`. Use `camelCase` for variables, functions, and function aliases such as `setValue` and `onCleanup`. Use `PascalCase` for types and keep names such as `Ownership`, `Scheduler`, and `Fove` for module namespaces. Reserve `UPPER_SNAKE_CASE` for constants.
- Write casts like `value:: T`, `nil:: User?`, and `instance:: any`. In new signatures, follow forms such as `callback: () -> ()` and `local function get(): T`. Let Luau infer straightforward locals and annotate contracts, structures, and state where a type clarifies intent.
- Preserve import groupings. Use backticks for `require` paths and interpolated strings. Follow the quoting style around the change, such as `'Frame'` in renderer examples and double quotes for messages. Use `property, value` for two named values and `_,child` when the first value is discarded.
- Preserve the renderer's curried syntax, such as `new 'Frame' { Name = "Static" }`. Keep import order and limit formatting to the code the task touches.
- Write new source comments, test names, error messages, and project documentation in English. Preserve existing public error messages when callers depend on them.

## Control flow and readability

- Prefer guard clauses and early returns when they make the main path easier to follow. Preserve control flow and error precedence. Check both the success and failure paths when inverting a condition.
- Keep short callbacks on one line when their intent is clear. Fove uses forms such as `effect(function() value(); runs += 1 end)` and `if owner.disposed then untrack(dispose); return end`. Use a multiline body when it contains distinct steps or logic that benefits from more space.
- Keep compact `and`/`or` expressions when the intermediate value is always truthy and the expression is easy to read. The scheduler intentionally uses `firstError = (not failed) and "Fove: reactive update loop detected" or firstError`. If an error value can be `nil` or `false`, use the failure flag to tell whether an error has already been recorded.
- Prefer direct calls such as `pcall(setValue, 1)` when a callback would only forward the call. Reuse the existing ownership, tracking, and scheduler mechanisms before introducing helpers or allocations on a hot path.
- Explain the reason for ordering or constraints that would surprise a reader, such as registering a cleanup first so it runs last.

## Contracts to preserve

- Keep `src/core/` independent of Roblox and put Roblox integration in `src/roblox/`. Keep the public API small and distinguish Fove's `camelCase` functions from Roblox properties such as `Parent`.
- Restore the active observer and owner after protected calls, including on failure. Owner cleanup runs without tracking, in reverse registration order, and continues through the owner's list after an individual cleanup fails. Cleanups must not yield. Disposing an owner runs them in one batch, so effects only react after the last one. Preserve the first applicable error. If the callback fails and the flush or rollback also fails, propagate the callback's original error.
- Preserve batching, update deduplication, and the distinction between zero return values, one `nil`, and multiple values when the contract depends on it. Keep `nil` positions intact in the return packs of generic helpers such as `untrack`.
- In `new`, apply other properties before setting `Parent`. Keep the dynamic cast close to the property access that needs it. In `mount`, validate returned instances before parenting them, preserve rollback, and keep roots independent. Handle owned and external instances according to their ownership during cleanup.

## Tests and verification

- Use `test.case("describes the behavior", function(asserts) ... end)` in Lute specs. Use blank lines to make setup, action, and assertions easy to follow. Pass the observed value first to `asserts.eq`. Use `asserts.strContains` when the message is part of the contract.
- When fixing behavior, cover the failing case and observable effects such as cleanup running once, the hierarchy being preserved, or the original error reaching the caller. Repeat an assertion when a new action or read is part of the scenario.
- To test error preservation, trigger a controlled failure with `error(expectedError, 0)` instead of matching text in a native Roblox error, and check that the exact message reaches the caller. Place the failure after the state you want rolled back, such as a throwing `Parent` getter after `Text` is bound. After `pcall(mount, ...)`, Luau still infers `Root` for the second result even after `assert(not success)`, so compare with `tostring(err) == expectedError`.
- Run `lute test` for the core and renderer paths that do not need native Roblox APIs. Use `tests/studio/` for `Instance` behavior, parenting, and other native APIs. With the Rojo project loaded in Studio, run `require(game.ReplicatedStorage.Modules.FoveTests)()`. Run a Rojo build when project mapping or integration changes and report which checks actually ran.
- Before handing off, verify that the diff stays within the request. Leave staging, commits, and pushes to the maintainer unless explicitly asked to perform them.

## Repository examples

- [batch.luau](../../../src/core/batch.luau) and [effect.luau](../../../src/core/effect.luau) show guard clauses and error preservation.
- [ownership.luau](../../../src/core/internal/ownership.luau) and [scheduler.luau](../../../src/core/internal/scheduler.luau) show cleanup ordering, module names, and compact expressions.
- [effect.spec.luau](../../../tests/effect.spec.luau) and [signal.spec.luau](../../../tests/signal.spec.luau) show short callbacks, assertions, and casts.
- [new.luau](../../../src/roblox/new.luau), [mount.spec.luau](../../../tests/mount.spec.luau), and [tests/studio/mount.luau](../../../tests/studio/mount.luau) show construction, validation, and rollback.
