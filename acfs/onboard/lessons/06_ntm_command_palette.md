# NTM Command Palette

**Goal:** Discover the pre-built prompts that supercharge your agents.

<!-- acfs:onboard:palette:start -->

---

## What Is The Command Palette?

NTM's command palette provides starting points for common development tasks.
Adapt a prompt to your project and read it completely before sending it.

**Run `onboard 6` on your VPS for the instructions that match your installation.**
The installed lesson uses your selected, available tools and saved Safe/Vibe
mode. If NTM is omitted or unavailable, it shows how to use the same prompts
directly with a selected agent. Keep the normal approval and sandbox prompts in
Safe mode; a prompt should not ask the agent to disable them.

## Start From an Existing Project

Reuse the project and session from lesson 5. If you have not created a project
yet, follow `onboard 5` first. Its guided `acfs newproj --interactive` flow checks
the selected agents, NTM capabilities, and saved policy before offering a
workspace. An existing project does not need to be created again.

For the existing example project, first enter its directory in your own shell:

```bash
cd "$HOME/projects/my-first-project"
```

Use the actual path if you chose another one.

## Browse and Review a Prompt

If NTM is selected and available, open its palette from your project:

```bash
ntm palette
```

Choose a prompt for the task you actually want to do. Useful starting points
include:

| Task | Details to add before sending |
|------|------------------------------|
| Architecture review | Relevant components, constraints, and the design question |
| Code review | Changed files, expected behavior, and important edge cases |
| Testing | The behavior to verify and the existing test command |
| Documentation | Intended readers and the source of truth for the behavior |
| Debugging | The failure, reproduction steps, and expected result |

Replace generic paths and examples with your project details. Ask for findings
before edits when you want to review the plan first.

## Send to Your Chosen Agents

If you already started a selected NTM workspace named `onboard-practice`, inspect
its panes before sending the prompt. Use your actual session name if different:

```bash
ntm send onboard-practice "Read AGENTS.md and review the current changes for correctness and missing tests. Report findings before editing."
```

The prompt goes to the agents in that session and can use provider credits.
Complete provider setup first; an installed command does not establish an
authenticated account. Give collaborators separate responsibilities when they
will edit the same project. If you installed Agent Mail, also ask each one to
make a file reservation before editing, so two agents don't change the same
file.

Without NTM, open an available selected agent using the instructions in
`onboard 4`, then paste the reviewed prompt into that agent. This keeps the same
planning and review workflow available for a single-agent installation.

## Example Prompts to Adapt

### Code Review

```text
Read the project instructions and the relevant source.
Review the proposed change for correctness, security, and missing tests.
For each finding, identify the affected code, explain a concrete failure case,
and propose a fix and a way to verify it.
Report your findings before editing files.
```

### Architecture Review

```text
Read the project instructions and map the components involved in this task.
Explain how data moves between them and identify the most important constraint.
Propose one focused improvement, describe its tradeoffs, and explain how to
verify it. Wait for my review before making changes.
```

### A Focused Implementation

```text
Implement the reviewed change within the agreed files and scope.
Preserve other collaborators' work. Run the relevant checks and inspect the diff.
Report what changed, which checks actually ran, and any remaining gap.
```

Save prompts that worked in your project notes so the next task can build on
them. Keep credentials and tokens out of shared prompts. Evaluate the resulting
diff and checks before committing or asking for another change.

---

<!-- acfs:onboard:palette:end -->

## Next

Now let's put it all together - the complete flywheel workflow:

```bash
onboard 7
```
