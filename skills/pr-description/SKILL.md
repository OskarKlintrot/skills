---
name: pr-description
description: "Use when writing a PR body or description. Use when opening a pull request. Use when updating a pull request."
metadata:
  credits:
    skill: pr
    author: Matt Pocock
    url: "https://github.com/mattpocock/skills/tree/main/skills/engineering/pr"
---

Use this template for writing the PR body:

````markdown
## Summary

<diagram, diff-sketch, or tree>

## Evidence

- **Before:** <screenshot/output/failing test run>
  **After:** <screenshot/output/passing test run>

## Test Cases

<only when the PR adds or changes automated tests; otherwise leave out this section>

### <Unit | Integration | E2E | ...> — `<test project or file>`

#### `<exact test name>`

_File:_ `<test file>`

**Tests:** <one sentence: the behavior and the expected outcome>

```text
given <setup>
when <action>
then <expected outcome>
```

#### `<exact test name>` (parameterized)

_File: <test file>_

**Tests:** <one sentence: the rule all cases share>

```text
given <setup using input>
when <action>
then <result equals expected>
```

| input | expected |
| ----- | -------- |
| <a>   | <x>      |
| <b>   | <y>      |

## Merge Danger

**Door:** <one-way or two-way>

<optional: description>

**Blast Radius:** <one-word description>

<optional: potential ramifications of merge>
````

## Sections

Skip all preambles and keep prose brief. Use the user's domain language from `GLOSSARY.md`. Always keep the body focused on changes against the base branch and never against internal changes in the feature branch.

### Summary

Pick the smallest view that makes the key point clear.

- Show logic or an algorithm as pseudocode:

```text
on(save)
  if content is unchanged
    return cached result
  write new content
  return fresh result
```

- Show runtime control flow as a call tree. Put each step on its own line and use indentation for branches and nesting, including in diff sketches. Do not chain steps with arrows (`->`, `→`, etc.):

```text
submitForm
  createSession
    persistPrompt
    launchAgent
  navigateToSession
```

- Show UI structure as a component tree, including state and module boundaries that matter:

```text
<SessionPage> (apps/example/src/routes/session.tsx)
  useSessionEvents()
  <SessionToolbar>
    <RunSkillButton> (packages/ui)
```

- Show file responsibility or a broad refactor as a shallow file tree:

```text
src/
├── commands/       # parses user actions
├── sessions/       # owns session state
└── transport/      # sends API requests
```

- Show component interaction, control flow, or data flow with Mermaid:

```mermaid
sequenceDiagram
    participant User
    participant UI
    participant Daemon
    User->>UI: choose command
    UI->>Daemon: send expanded prompt
    Daemon-->>UI: stream result
```

- Use `diff` when the point is what changes and the surrounding shape already exists. Match the diff shape to the topic.

For a component change:

```diff
 <SessionPage>
   useSessionEvents()
   <SessionToolbar>
+    <RunSkillButton />
   <SessionTimeline>
+    <SkillResultCard />
```

For a file-layout change:

```diff
 src/
 ├── commands/
+│   └── show-me.ts       # expands the slash command
 ├── sessions/
-└── transport.ts
+└── transport/
+    ├── client.ts
+    └── stream.ts
```

For a call-tree or call-stack change:

```diff
 submitForm
   createSession
     persistPrompt
+    expandSkillMention
     launchAgent
-  navigateToSession
+  navigateToSession
+    subscribeToEvents
```

For a state or control-flow change:

```diff
 on(save)
-  write content
+  if content is unchanged
+    return cached result
+  write new content
+  invalidate cache
```

- Show the whole block when most of it is new, when omitted context would hide ownership or order, or when the user needs a copyable target shape:

```ts
function expandSkill(command: string): string {
  const skillName = command.slice(1);
  return `use the ${skillName} skill`;
}
```

#### Guidance

Place each visual next to the short text it supports. Keep only the calls, files, props, states, and boundaries needed to answer the user's current question or the options to resolve the current discussion point.

You may use one of these, you may use several, it is unlikely you will use all of them. Use your judgement and don't overwhelm the user.

### Evidence

Concrete evidence that the change works. Show a before and after.

Screenshots are S-tier - when the environment is set up for it and the change is visual.

Execution-based evidence is A-tier. Test results, console output. Show the exact test that now fails and passes, using pseudocode.

### Test Cases

List the automated tests this PR adds or changes, not manual testing. Leave out the section if the PR adds or changes no automated tests. Read the tests in the diff; don't describe tests that aren't there.

Group tests by level (unit, integration, E2E, or whatever levels the project uses). Name each group after the level and the test project or file the tests are in.

Each test case has three parts:

- **Name:** the exact name from the test suite.
- **Tests:** one sentence on the behavior covered and the expected outcome. Describe behavior, not implementation.
- **Pseudocode:** setup, action, and expected outcome as `given` / `when` / `then`. Use the project's style (e.g. Arrange/Act/Assert) if it has one. Keep it short; no real syntax needed.

For a parameterized test (e.g. xUnit `[Theory]`, NUnit `[TestCase]`, Jest `test.each`, pytest `parametrize`), mark the name with `(parameterized)`, write the pseudocode once in terms of the parameters, and list every case in a table below it with one column per parameter.

Mark a changed test with `(changed)` and say what it covers now. Mention removed tests in one line with the reason.

Examples:

````markdown
### Unit — `tests/Documents.Tests`

#### `Save_WhenContentUnchanged_ReturnsCachedResult`

_File: ./Tests/Project.UnitTests/ApplicationTests/Alarm/AmbaAlertCommandHandlerTests.cs_

**Tests:** Saving unchanged content returns the cached result without writing.

```text
given a document saved with content "a"
when save is called again with content "a"
then the cached result is returned
and nothing is written to storage
```

#### `Slugify_ReturnsExpectedSlug` (parameterized)

_File: ./Tests/Project.UnitTests/ApplicationTests/Alarm/AmbaAlertCommandHandlerTests.cs_

**Tests:** Titles become lowercase, hyphen-separated slugs without special characters.

```text
given title
when slugify(title) is called
then the result equals expected
```

| title           | expected        |
| --------------- | --------------- |
| `"Hello World"` | `"hello-world"` |
| `"  trim me  "` | `"trim-me"`     |
| `"Å, ä & ö!"`   | `"a-a-o"`       |
| `""`            | `""`            |
````

### Merge Danger

Describe whether it's a one-way or two-way door. You can walk back through two-way doors, but not one-way doors. A PR that is cheap to roll back is lower risk. Changes that involve destructive actions or hard-to-reverse decisions are one-way doors.

The blast radius is the potential impact or scope of the changes introduced by this PR. Consider all possibilities. Examples are layout shift, breakages for consumers, mobile responsiveness, etc.
