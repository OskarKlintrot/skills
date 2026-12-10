# Changelog

## [Unreleased]

### Added

- `pr-description` skill for PR bodies, based on mattpocock/skills, with a section for the
  tests the PR adds or changes, and a hook that
  requires it to be loaded before the agent creates or updates a pull request.

### Changed

- Plan-change uses one step per line with indentation in high-level pseudocode
  instead of arrow chains, including in diff sketches.
- Battle plan compares investigation findings when choosing a base plan and
  combines selected additions from the other plans.

### Fixed

- The PR hook recognizes the renamed `pr-description` skill and its file path.
- The PR hook recognizes leading CLI options and only records reads of the
  installed PR skill.
- PR skill load markers use the full session ID, and the hook recognizes a
  leading `--hostname` option.

## [0.14.0] - 2026-11-27

### Changed

- Plan-change describes each planned test by name, behavior, and pseudocode,
  grouped by test level with examples for parameterized cases.

## [0.13.2] - 2026-11-25

### Fixed

- Battle plan no longer advertises a model argument for the removed Question step.

## [0.10.3] - 2026-11-06

### Fixed

- Lifecycle packaging checks use registered skill-tool names instead of
  namespaced command names. Each required skill now has its own check so
  failures identify the missing or incorrectly prefixed name.

## [0.10.2] - 2026-11-05

### Fixed

- Lifecycle clarification can select an existing tracked specification after a
  blocked Define response. Path ownership now checks the selected source until
  the revision step actually runs at the pinned copy, instead of permanently
  blocking recovery because that copy was never created.

## [0.10.1] - 2026-11-05

### Fixed

- Lifecycle revision requests retain previously supplied feedback for omitted
  fields. Plan-only recovery no longer restarts Define, and later phases receive
  the retained specification and planning decisions.

## [0.10.0] - 2026-11-05

### Added

- Exhaustive tasks can distinguish unique findings from every occurrence.
  Occurrence searches continue when new locations of known findings are found.

### Changed

- Exhaustive-task preparation selects coverage from the goal and prefers search
  mode for semantic discovery, such as identifying UI components in a design.
- Batch sizes use defaults without a separate question. Read-only discovery does
  not ask about file batches or limit the number of findings.

### Fixed

- Duplicate locations no longer inflate recorded occurrence counts.

Existing ledgers and direct workflow calls retain unique-findings behavior by
default. Use a new ledger with `coverage: "occurrences"` to track every instance.
