# The Flywheel Loop

**Goal:** Understand how all the tools work together.

<!-- acfs:onboard:workflow:start -->

---

## The ACFS Flywheel

The loop is simple: **plan, coordinate, implement, verify, and remember**. Start
with one concrete improvement, review the result, and carry useful lessons into
the next task. The tools you selected can help at each stage.

**Run `onboard 7` on your VPS for a workflow tailored to your installation.**
The installed lesson reads your saved module selection and Safe/Vibe mode and
offers commands only for selected tools that are available. This reference
describes optional helpers; you can complete the loop with one selected agent
and project notes.

## Reuse Your Project First

Keep using the project from lessons 5 and 6. If you selected NTM and already
started `onboard-practice`, inspect and reattach to that session:

```bash
ntm list
ntm attach onboard-practice
```

Use your actual session name if different. Detach with your configured tmux
prefix followed by `d` to return to your shell and this lesson. Reusing a project
or session does not require creating the project again.

If you still need a **fresh** project, choose a new or empty directory:

```bash
acfs newproj my-first-project "$HOME/projects/my-first-project" --interactive
```

Review the wizard's project options. For a selected NTM installation, use the
final **[n] Start a multi-agent NTM workspace** option when offered. The launcher
checks the saved selection, actual NTM provider support, and Safe/Vibe policy
before starting agents. Use `onboard-practice` for the examples in these lessons,
or remember the different session name you choose. Ordinary workspace creation
does not automatically send a task.

If the example project directory already contains files, reuse it or choose a
different name and path for a new project. If NTM is omitted, open a selected
agent directly with the instructions in `onboard 4`, or choose **[a] Open in a
coding agent** on the wizard's final screen when that option is available.

Before running any repository tools below, enter your existing project in your
own shell. For the example path:

```bash
cd "$HOME/projects/my-first-project"
```

Replace that path with the project you actually chose. Starting a project wizard
or detaching from a session does not change your parent shell's directory.

## 1. Choose One Task

Read the project's `AGENTS.md` and relevant source. Describe the expected
behavior, the files involved, and a check that would demonstrate success.

When **Beads Viewer** is selected and available and this project has a task
store, review its suggested priorities:

```bash
bv --robot-triage
```

When **Beads Rust** is selected and available, inspect ready tasks in that store:

```bash
br ready --json
```

Without these task tools, write the task and success criteria in your project
notes. Avoid assigning the same task to several agents without agreeing on
their responsibilities.

## 2. Gather Context and Agree on Ownership

If **CASS Memory** is selected and available, retrieve relevant lessons:

```bash
cm context "Describe the task you plan to implement" --json
```

Review that context before adding it to the task. Explain the relevant files,
constraints, and expected result to your chosen agent. With multiple agents,
agree on file ownership before they edit overlapping code.

Complete provider setup before sending a task. Command availability does not
establish authentication, and requests can use provider credits. Keep normal
approval and sandbox prompts in Safe mode; the managed launchers follow your
saved policy.

## 3. Implement and Review

Ask for a proposed change, review the plan, and then authorize the work you
want. Use the reviewed prompts from lesson 6 in your selected agent or existing
NTM session. Keep the first change small enough to inspect completely.

Read the resulting diff and run the checks appropriate to the project. If
**Ultimate Bug Scanner** is selected and available, it can add another check:

```bash
ubs .
```

Review its findings together with the project's tests. A successful scan does
not establish that the change meets the task's requirements.

## 4. Finish and Remember

Record what changed, which checks actually ran, and any remaining gap. Commit
the reviewed work according to the project's instructions and mark the task
complete only when its acceptance criteria are met.

Save reusable lessons using the memory tools you selected or your project
notes. The next task can reuse the verified commands, design decisions, and
failure cases you learned here. Optional search, coordination, account-backup,
and safety tools have their own lessons; use the ones relevant to your setup.

## Continue Practicing

- Run `acfs doctor` to inspect your selected installation when a required tool
  is unavailable.
- Use `onboard 4` for selected provider setup and `onboard 5` for the managed
  workspace flow.
- Use `onboard 20` for more project-creation options.
- Return to `onboard` whenever you want to revisit the curriculum.

---

<!-- acfs:onboard:workflow:end -->

## Next

One final lesson: keeping everything updated.

```bash
onboard 8
```

Also recommended: learn how git works with multiple agents in `onboard 21`.

---

*The Agentic Coding Flywheel Setup - https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup*
