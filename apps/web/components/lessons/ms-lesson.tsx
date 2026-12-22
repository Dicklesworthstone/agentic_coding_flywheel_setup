"use client";

import {
  Check,
  Download,
  GraduationCap,
  Loader2,
  Package,
  Play,
  Search,
  Settings,
  Terminal,
  X,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useState } from "react";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  DiagramScroller,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function MsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Master local-first skill management for Claude Code and other AI agents with Meta Skill.
      </GoalBanner>

      {/* Section 1: What Is Meta Skill */}
      <Section title="What Is Meta Skill?" icon={<GraduationCap className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>Meta Skill (ms)</Highlight> is a local-first skill management platform that
          turns operational knowledge into structured, searchable, reusable artifacts with
          Git-backed audit trails.
        </Paragraph>
        <Paragraph>
          It combines BM25 lexical matching with deterministic hash embeddings for hybrid semantic
          search. No external APIs required. Skills can come from hand-written files, CASS session
          mining, or bundle imports.
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Package className="h-5 w-5" />}
            title="Local-First"
            description="Skills stored on your machine, no cloud dependency"
          />
          <FeatureCard
            icon={<Download className="h-5 w-5" />}
            title="Easy Install"
            description="One command installs a bundle from a path, URL, or GitHub repo"
          />
          <FeatureCard
            icon={<Search className="h-5 w-5" />}
            title="Browse Skills"
            description="Discover and search available skills"
          />
          <FeatureCard
            icon={<Settings className="h-5 w-5" />}
            title="Manage"
            description="Update, disable, and organize your skills"
          />
        </FeatureGrid>

        <InteractiveSkillBrowser />
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "ms list", description: "List all indexed skills" },
            {
              command: "ms install <bundle>",
              description: "Install a skill bundle (path, URL, or repo shorthand)",
            },
            { command: "ms bundle remove <bundle>", description: "Remove an installed bundle" },
            { command: "ms bundle update --all", description: "Update installed bundles" },
            { command: "ms doctor", description: "Check skill system health" },
            { command: "ms search <query>", description: "Hybrid search across indexed skills" },
          ]}
        />

        <TipBox>
          Install a shared bundle: <code>ms install ./team-skills.msb</code>
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Working with Skills */}
      <Section title="Working with Skills" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          Once installed, skills are automatically available in Claude Code. Use them with the slash
          command syntax.
        </Paragraph>

        <CodeBlock
          code={`# List your indexed skills
ms list

# Install a skill bundle
ms install https://example.com/team-skills.msb

# Load a skill with progressive disclosure
ms load idea-wizard

# Use it in Claude Code
/idea-wizard "build a todo app"

# Update all installed bundles
ms bundle update --all`}
        />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE SKILL BROWSER - Skill Library Dashboard
// =============================================================================

interface Skill {
  id: string;
  name: string;
  description: string;
  file: string;
  installed: boolean;
  category: string;
  triggers: string[];
  commands: string[];
  dependencies: string[];
  usageCount: number;
  rating: number;
  version: string;
}

const CATEGORIES = [
  { id: "all", label: "All Skills" },
  { id: "cli", label: "CLI Tools" },
  { id: "agent", label: "Agent Workflows" },
  { id: "infra", label: "Infrastructure" },
  { id: "security", label: "Security" },
  { id: "dev", label: "Development" },
  { id: "coord", label: "Coordination" },
];

const INITIAL_SKILLS: Skill[] = [
  {
    id: "code-review",
    name: "code-review",
    description:
      "Automated code review with best-practice checks, security scanning, and style suggestions. Generates inline comments and a summary report.",
    file: "code-review/SKILL.md",
    installed: true,
    category: "dev",
    triggers: ["/review", "/cr", "review this PR"],
    commands: ["ms load code-review", "ms show code-review"],
    dependencies: ["refactor-guru"],
    usageCount: 2847,
    rating: 4.9,
    version: "2.3.1",
  },
  {
    id: "refactor-guru",
    name: "refactor-guru",
    description:
      "Intelligent refactoring suggestions with before/after diffs, impact analysis, and complexity scoring. Detects code smells automatically.",
    file: "refactor-guru/SKILL.md",
    installed: true,
    category: "dev",
    triggers: ["/refactor", "/clean", "refactor this function"],
    commands: ["ms load refactor-guru", "ms load refactor-guru --full"],
    dependencies: ["code-review"],
    usageCount: 1923,
    rating: 4.7,
    version: "1.8.0",
  },
  {
    id: "idea-wizard",
    name: "idea-wizard",
    description:
      "Turn vague ideas into structured project plans with architecture diagrams, tech stack recommendations, and milestone breakdowns.",
    file: "idea-wizard/SKILL.md",
    installed: false,
    category: "agent",
    triggers: ["/idea", "/brainstorm", "plan this project"],
    commands: ["ms load idea-wizard", "ms show idea-wizard"],
    dependencies: ["doc-gen"],
    usageCount: 3421,
    rating: 4.8,
    version: "3.1.0",
  },
  {
    id: "doc-gen",
    name: "doc-gen",
    description:
      "Generate comprehensive documentation from code with JSDoc, README templates, API docs, and usage examples. Supports multiple output formats.",
    file: "doc-gen/SKILL.md",
    installed: false,
    category: "dev",
    triggers: ["/docs", "/document", "generate docs"],
    commands: ["ms load doc-gen", "ms load doc-gen --full"],
    dependencies: [],
    usageCount: 2156,
    rating: 4.6,
    version: "2.0.4",
  },
  {
    id: "stacktrace-decoder",
    name: "stacktrace-decoder",
    description:
      "Parse and explain complex stack traces with source mapping, root cause analysis, and suggested fixes. Works with Node.js, Python, Rust, and Go.",
    file: "stacktrace-decoder/SKILL.md",
    installed: true,
    category: "cli",
    triggers: ["/decode", "/trace", "explain this error"],
    commands: ["ms load stacktrace-decoder", "ms show stacktrace-decoder"],
    dependencies: ["log-analyzer"],
    usageCount: 1567,
    rating: 4.5,
    version: "1.4.2",
  },
  {
    id: "log-analyzer",
    name: "log-analyzer",
    description:
      "Pattern-match log files to find anomalies, errors, and performance bottlenecks. Generates timeline visualizations and alert summaries.",
    file: "log-analyzer/SKILL.md",
    installed: false,
    category: "cli",
    triggers: ["/logs", "/analyze", "check the logs"],
    commands: ["ms load log-analyzer", "ms load log-analyzer --full"],
    dependencies: [],
    usageCount: 987,
    rating: 4.3,
    version: "1.2.0",
  },
  {
    id: "git-bisect-helper",
    name: "git-bisect-helper",
    description:
      "Automate git bisect to find the exact commit that introduced a bug. Supports custom test commands and parallel testing.",
    file: "git-bisect-helper/SKILL.md",
    installed: false,
    category: "cli",
    triggers: ["/bisect", "/findbug", "find which commit broke"],
    commands: ["ms load git-bisect-helper", "ms show git-bisect-helper"],
    dependencies: ["stacktrace-decoder"],
    usageCount: 654,
    rating: 4.4,
    version: "1.1.0",
  },
  {
    id: "test-gen",
    name: "test-gen",
    description:
      "Generate unit and integration tests with edge cases, mocking strategies, and coverage targets. Infers test frameworks from project config.",
    file: "test-gen/SKILL.md",
    installed: true,
    category: "dev",
    triggers: ["/test", "/generate-tests", "write tests for"],
    commands: ["ms load test-gen", "ms load test-gen --full"],
    dependencies: ["code-review"],
    usageCount: 2891,
    rating: 4.8,
    version: "2.5.0",
  },
  {
    id: "docker-compose",
    name: "docker-compose",
    description:
      "Generate optimized Dockerfiles and docker-compose configs with multi-stage builds, health checks, and security hardening.",
    file: "docker-compose/SKILL.md",
    installed: false,
    category: "infra",
    triggers: ["/docker", "/containerize", "dockerize this"],
    commands: ["ms load docker-compose", "ms show docker-compose"],
    dependencies: ["ci-pipeline", "deploy-helper"],
    usageCount: 1432,
    rating: 4.6,
    version: "2.1.0",
  },
  {
    id: "ci-pipeline",
    name: "ci-pipeline",
    description:
      "Create CI/CD pipelines for GitHub Actions, GitLab CI, or CircleCI from project config. Auto-detects build steps and test suites.",
    file: "ci-pipeline/SKILL.md",
    installed: true,
    category: "infra",
    triggers: ["/ci", "/pipeline", "set up CI"],
    commands: ["ms load ci-pipeline", "ms load ci-pipeline --full"],
    dependencies: ["test-gen"],
    usageCount: 1876,
    rating: 4.7,
    version: "2.2.1",
  },
  {
    id: "deploy-helper",
    name: "deploy-helper",
    description:
      "Deployment checklists, rollback plans, and environment configuration validation. Supports blue-green and canary deployment strategies.",
    file: "deploy-helper/SKILL.md",
    installed: false,
    category: "infra",
    triggers: ["/deploy", "/release", "deploy to production"],
    commands: ["ms load deploy-helper", "ms show deploy-helper"],
    dependencies: ["ci-pipeline"],
    usageCount: 1098,
    rating: 4.5,
    version: "1.7.0",
  },
  {
    id: "secret-scanner",
    name: "secret-scanner",
    description:
      "Scan codebases for leaked credentials, API keys, and sensitive data. Integrates with pre-commit hooks and CI pipelines.",
    file: "secret-scanner/SKILL.md",
    installed: true,
    category: "security",
    triggers: ["/scan-secrets", "/secrets", "check for leaked keys"],
    commands: ["ms load secret-scanner", "ms load secret-scanner --full"],
    dependencies: [],
    usageCount: 2234,
    rating: 4.9,
    version: "3.0.2",
  },
  {
    id: "threat-model",
    name: "threat-model",
    description:
      "Generate STRIDE threat models from architecture descriptions. Identifies attack surfaces, trust boundaries, and mitigation strategies.",
    file: "threat-model/SKILL.md",
    installed: false,
    category: "security",
    triggers: ["/threat", "/stride", "analyze security"],
    commands: ["ms load threat-model", "ms show threat-model"],
    dependencies: ["secret-scanner"],
    usageCount: 876,
    rating: 4.4,
    version: "1.3.0",
  },
  {
    id: "swarm-dispatch",
    name: "swarm-dispatch",
    description:
      "Coordinate multi-agent task execution with dependency resolution, parallel scheduling, and progress tracking across agent instances.",
    file: "swarm-dispatch/SKILL.md",
    installed: false,
    category: "coord",
    triggers: ["/swarm", "/dispatch", "run agents in parallel"],
    commands: ["ms load swarm-dispatch", "ms load swarm-dispatch --full"],
    dependencies: ["idea-wizard"],
    usageCount: 1567,
    rating: 4.7,
    version: "2.0.0",
  },
  {
    id: "session-replay",
    name: "session-replay",
    description:
      "Replay and analyze previous agent sessions to extract patterns, identify failures, and mine reusable knowledge for skill creation.",
    file: "session-replay/SKILL.md",
    installed: false,
    category: "coord",
    triggers: ["/replay", "/session", "review last session"],
    commands: ["ms load session-replay", "ms show session-replay"],
    dependencies: [],
    usageCount: 1234,
    rating: 4.6,
    version: "1.5.0",
  },
  {
    id: "prompt-optimizer",
    name: "prompt-optimizer",
    description:
      "Analyze and optimize system prompts for clarity, token efficiency, and instruction adherence. Scores prompts on multiple dimensions.",
    file: "prompt-optimizer/SKILL.md",
    installed: false,
    category: "agent",
    triggers: ["/optimize-prompt", "/prompt", "improve this prompt"],
    commands: ["ms load prompt-optimizer", "ms load prompt-optimizer --full"],
    dependencies: ["session-replay"],
    usageCount: 1789,
    rating: 4.8,
    version: "2.4.0",
  },
  {
    id: "context-packer",
    name: "context-packer",
    description:
      "Intelligently pack maximum relevant context into agent prompts. Uses semantic chunking and priority ranking to fit within token limits.",
    file: "context-packer/SKILL.md",
    installed: true,
    category: "agent",
    triggers: ["/pack", "/context", "pack context for"],
    commands: ["ms load context-packer", "ms load context-packer --pack 8000"],
    dependencies: ["prompt-optimizer"],
    usageCount: 2543,
    rating: 4.9,
    version: "3.2.0",
  },
];

const VIEW_MODES = ["Grid", "Detail", "Deps", "Terminal"] as const;
type ViewMode = (typeof VIEW_MODES)[number];

function categoryLabel(categoryId: string) {
  return CATEGORIES.find((c) => c.id === categoryId)?.label;
}

const focusRing =
  "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring";

function InteractiveSkillBrowser() {
  const [searchQuery, setSearchQuery] = useState("");
  const [activeCategory, setActiveCategory] = useState("all");
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [viewMode, setViewMode] = useState<ViewMode>("Grid");
  const [installingSkill, setInstallingSkill] = useState<string | null>(null);
  const [installProgress, setInstallProgress] = useState(0);
  const [localSkills, setLocalSkills] = useState(INITIAL_SKILLS);

  const selectedSkill = localSkills.find((s) => s.id === selectedId) ?? null;
  const installed = localSkills.filter((s) => s.installed);

  // Filtered skills
  const filteredSkills = useMemo(() => {
    let result = localSkills;
    if (activeCategory !== "all") {
      result = result.filter((s) => s.category === activeCategory);
    }
    if (searchQuery.trim()) {
      const q = searchQuery.toLowerCase();
      result = result.filter(
        (s) =>
          s.name.toLowerCase().includes(q) ||
          s.description.toLowerCase().includes(q) ||
          s.triggers.some((t) => t.toLowerCase().includes(q)),
      );
    }
    return result;
  }, [localSkills, activeCategory, searchQuery]);
  const filteredInstalled = filteredSkills.filter((s) => s.installed);

  const handleInstall = useCallback(
    (skill: Skill) => {
      if (skill.installed || installingSkill) return;
      setInstallingSkill(skill.id);
      setInstallProgress(0);
    },
    [installingSkill],
  );

  // Animate install progress
  useEffect(() => {
    if (!installingSkill) return;

    const interval = setInterval(() => {
      setInstallProgress((prev) => {
        if (prev >= 100) {
          clearInterval(interval);
          // Use setTimeout to avoid synchronous setState in effect
          setTimeout(() => {
            setLocalSkills((skills) =>
              skills.map((s) => (s.id === installingSkill ? { ...s, installed: true } : s)),
            );
            setInstallingSkill(null);
          }, 0);
          return 100;
        }
        return Math.min(prev + 3, 100);
      });
    }, 50);

    return () => clearInterval(interval);
  }, [installingSkill]);

  const installControl = (skill: Skill) => (
    <InstallControl
      skill={skill}
      progress={installingSkill === skill.id ? installProgress : null}
      busy={installingSkill !== null}
      onInstall={handleInstall}
    />
  );

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 border-b border-border px-4 py-3">
        <h3 className="font-mono text-sm font-bold text-foreground">Skill Library Dashboard</h3>
        <p className="text-sm text-muted-foreground">
          {localSkills.length} skills across {CATEGORIES.length - 1} categories
        </p>
      </div>

      <dl className="grid grid-cols-4 gap-px border-b border-border bg-border">
        {[
          ["Total", localSkills.length],
          ["Installed", installed.length],
          [
            "Usage",
            `${(localSkills.reduce((sum, s) => sum + s.usageCount, 0) / 1000).toFixed(1)}k`,
          ],
          [
            "Avg Rating",
            (localSkills.reduce((sum, s) => sum + s.rating, 0) / localSkills.length).toFixed(1),
          ],
        ].map(([label, value]) => (
          <div key={label} className="bg-card px-3 py-2 sm:px-4">
            <dt className="text-xs text-muted-foreground">{label}</dt>
            <dd className="font-mono text-sm font-bold text-foreground">{value}</dd>
          </div>
        ))}
      </dl>

      {/* Search */}
      <div className="relative border-b border-border">
        <Search
          aria-hidden="true"
          className="absolute left-4 top-1/2 size-4 -translate-y-1/2 text-muted-foreground"
        />
        <input
          type="text"
          aria-label="Search skills"
          value={searchQuery}
          onChange={(e) => setSearchQuery(e.target.value)}
          placeholder="Search name, description, trigger"
          className={cn(
            "h-12 w-full bg-transparent pl-10 pr-12 text-base text-foreground placeholder:text-muted-foreground sm:text-sm",
            focusRing,
          )}
        />
        {searchQuery && (
          <button
            type="button"
            aria-label="Clear search"
            onClick={() => setSearchQuery("")}
            className={cn(
              "absolute right-0 top-0 flex size-12 items-center justify-center text-muted-foreground hover:text-foreground",
              focusRing,
            )}
          >
            <X className="size-4" />
          </button>
        )}
      </div>

      {/* Category filter */}
      <div className="flex flex-wrap gap-x-5 px-4 py-1 sm:gap-x-3.5">
        {CATEGORIES.map((cat) => (
          <button
            key={cat.id}
            type="button"
            aria-pressed={activeCategory === cat.id}
            onClick={() => setActiveCategory(cat.id)}
            className={cn(
              "min-h-11 text-sm transition-colors sm:min-h-9",
              focusRing,
              activeCategory === cat.id
                ? "font-semibold text-primary"
                : "text-muted-foreground hover:text-foreground",
            )}
          >
            {cat.label}{" "}
            {cat.id === "all"
              ? localSkills.length
              : localSkills.filter((s) => s.category === cat.id).length}
          </button>
        ))}
      </div>

      <div className="grid grid-cols-4 gap-px border-y border-border bg-border">
        {VIEW_MODES.map((mode) => (
          <button
            key={mode}
            type="button"
            aria-pressed={viewMode === mode}
            onClick={() => setViewMode(mode)}
            className={cn(
              "min-h-11 px-2 text-left text-sm font-semibold transition-colors sm:px-4",
              focusRing,
              viewMode === mode ? "bg-muted text-primary" : "bg-card text-foreground hover:bg-muted",
            )}
          >
            {mode}
          </button>
        ))}
      </div>

      {filteredSkills.length === 0 ? (
        <div className="px-4 py-3">
          <p className="text-sm text-muted-foreground">No skills match your search</p>
          <button
            type="button"
            onClick={() => {
              setSearchQuery("");
              setActiveCategory("all");
            }}
            className={cn("min-h-11 text-sm font-medium text-primary hover:underline", focusRing)}
          >
            Clear filters
          </button>
        </div>
      ) : (
        <>
          {viewMode === "Grid" && (
            <ul className="max-h-[34rem] divide-y divide-border overflow-y-auto">
              {filteredSkills.map((skill) => (
                <li
                  key={skill.id}
                  className={cn(
                    "gap-x-6 px-4 py-3 sm:flex sm:items-center",
                    selectedId === skill.id && "bg-muted",
                  )}
                >
                  <button
                    type="button"
                    aria-pressed={selectedId === skill.id}
                    onClick={() => setSelectedId(skill.id)}
                    className={cn("min-w-0 flex-1 text-left", focusRing)}
                  >
                    <span className="flex flex-wrap items-baseline gap-x-3">
                      <span
                        className={cn(
                          "font-mono text-sm font-bold",
                          selectedId === skill.id ? "text-primary" : "text-foreground",
                        )}
                      >
                        <HighlightMatch text={skill.name} query={searchQuery} />
                      </span>
                      <span className="text-xs text-muted-foreground">
                        {categoryLabel(skill.category)}, v{skill.version}
                      </span>
                    </span>
                    <span className="mt-1 line-clamp-2 text-sm text-muted-foreground">
                      <HighlightMatch text={skill.description} query={searchQuery} />
                    </span>
                    <span className="mt-1 block font-mono text-xs text-muted-foreground">
                      {skill.triggers.slice(0, 2).join(" ")}
                      {skill.triggers.length > 2 && ` +${skill.triggers.length - 2}`}
                    </span>
                  </button>
                  <div className="flex shrink-0 items-center justify-between gap-x-4 gap-y-1 sm:w-36 sm:flex-col sm:items-end">
                    <span className="text-xs text-muted-foreground">
                      {skill.usageCount.toLocaleString()} uses, rated {skill.rating}
                    </span>
                    {installControl(skill)}
                  </div>
                </li>
              ))}
            </ul>
          )}

          {viewMode === "Detail" && (
            <div className="grid gap-px bg-border sm:grid-cols-[14rem_minmax(0,1fr)]">
              <SkillNames
                skills={filteredSkills}
                selectedId={selectedId}
                query={searchQuery}
                onSelect={setSelectedId}
              />
              <div className="bg-card p-4">
                {selectedSkill ? (
                  <>
                    <SelectedHeader skill={selectedSkill} onClose={() => setSelectedId(null)} />
                    <p className="mt-1 text-sm text-muted-foreground">
                      {categoryLabel(selectedSkill.category)}, v{selectedSkill.version},{" "}
                      {selectedSkill.usageCount.toLocaleString()} uses, rated {selectedSkill.rating}
                    </p>
                    <p className="mt-3 text-sm leading-relaxed text-secondary-foreground">
                      {selectedSkill.description}
                    </p>
                    <dl className="mt-4 space-y-3 text-sm">
                      <Field label="Trigger Patterns">
                        <span className="font-mono text-[0.8125rem]">
                          {selectedSkill.triggers.join(", ")}
                        </span>
                      </Field>
                      <Field label="Example Commands">
                        <CommandLines commands={selectedSkill.commands} />
                      </Field>
                      <Field label="Dependencies">
                        <SkillLinks
                          names={selectedSkill.dependencies}
                          skills={localSkills}
                          empty="No dependencies"
                          onSelect={setSelectedId}
                        />
                      </Field>
                      <Field label="File Path">
                        <span className="font-mono text-[0.8125rem] [overflow-wrap:anywhere]">
                          .claude/skills/{selectedSkill.file}
                        </span>
                      </Field>
                    </dl>
                    <div className="mt-2">{installControl(selectedSkill)}</div>
                  </>
                ) : (
                  <p className="text-sm text-muted-foreground">
                    Select a skill from the list to view details
                  </p>
                )}
              </div>
            </div>
          )}

          {viewMode === "Deps" && (
            <>
              <DependencyGraph
                skills={filteredSkills}
                selectedSkill={selectedSkill}
                onSelect={setSelectedId}
              />
              <div className="grid gap-px border-t border-border bg-border sm:grid-cols-2">
                <div className="bg-card p-4">
                  {selectedSkill ? (
                    <>
                      <SelectedHeader skill={selectedSkill} onClose={() => setSelectedId(null)} />
                      <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
                        {selectedSkill.description}
                      </p>
                      <dl className="mt-3 space-y-2 text-sm">
                        <Field label="Depends On">
                          <SkillLinks
                            names={selectedSkill.dependencies}
                            skills={localSkills}
                            empty="None"
                            onSelect={setSelectedId}
                          />
                        </Field>
                        <Field label="Used By">
                          <SkillLinks
                            names={localSkills
                              .filter((s) => s.dependencies.includes(selectedSkill.name))
                              .map((s) => s.name)}
                            skills={localSkills}
                            empty="None"
                            onSelect={setSelectedId}
                          />
                        </Field>
                      </dl>
                    </>
                  ) : (
                    <p className="text-sm text-muted-foreground">
                      Select a node to explore its dependencies
                    </p>
                  )}
                </div>
                <div className="bg-card p-4">
                  <p className="text-sm font-semibold text-foreground">Installed Skill Files</p>
                  <ul className="mt-2 space-y-1 font-mono text-xs text-muted-foreground">
                    <li>.claude/</li>
                    <li className="pl-3">skills/</li>
                    {installed.map((s) => (
                      <li key={s.id} className="pl-6 text-secondary-foreground">
                        {s.file}
                      </li>
                    ))}
                  </ul>
                </div>
              </div>
            </>
          )}

          {viewMode === "Terminal" && (
            <div className="grid gap-px bg-border sm:grid-cols-[14rem_minmax(0,1fr)]">
              {filteredInstalled.length > 0 ? (
                <SkillNames
                  skills={filteredInstalled}
                  selectedId={selectedId}
                  query={searchQuery}
                  onSelect={setSelectedId}
                />
              ) : (
                <p className="bg-card p-4 text-sm text-muted-foreground">
                  No installed skills to load
                </p>
              )}
              <div className="flex flex-col bg-card">
                <div className="flex-1 space-y-1 bg-background p-4 font-mono text-xs leading-relaxed text-muted-foreground [overflow-wrap:anywhere]">
                  {selectedSkill ? (
                    <>
                      <p># Load {selectedSkill.name}</p>
                      <Prompt>ms load {selectedSkill.name}</Prompt>
                      <p>&gt; Loading skill from .claude/skills/{selectedSkill.file}</p>
                      <p>&gt; Resolving {selectedSkill.dependencies.length} dependencies...</p>
                      <p>&gt; Skill ready. Triggers: {selectedSkill.triggers.join(", ")}</p>
                      <p>Tip: Use &quot;{selectedSkill.triggers[0]}&quot; in Claude Code</p>
                    </>
                  ) : (
                    <>
                      <p># Select an installed skill to preview loading it</p>
                      <Prompt>ms list</Prompt>
                      <p>&gt; {installed.length} skills installed</p>
                    </>
                  )}
                </div>
                {selectedSkill && (
                  <dl className="border-t border-border p-4 text-sm">
                    <Field label="Quick Invoke Commands">
                      <CommandLines commands={selectedSkill.commands} />
                    </Field>
                  </dl>
                )}
              </div>
            </div>
          )}
        </>
      )}
    </div>
  );
}

// Highlight matching text in search
function HighlightMatch({ text, query }: { text: string; query: string }) {
  if (!query.trim()) return <>{text}</>;
  const regex = new RegExp(`(${query.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")})`, "gi");
  const parts = text.split(regex);
  // After split with a capturing group, odd indices are matches
  return (
    <>
      {parts.map((part, i) =>
        i % 2 === 1 ? (
          <mark key={i} className="bg-transparent text-primary underline underline-offset-2">
            {part}
          </mark>
        ) : (
          <span key={i}>{part}</span>
        ),
      )}
    </>
  );
}

function InstallControl({
  skill,
  progress,
  busy,
  onInstall,
}: {
  skill: Skill;
  progress: number | null;
  busy: boolean;
  onInstall: (skill: Skill) => void;
}) {
  if (skill.installed) {
    return <p className="flex min-h-11 items-center text-sm text-green">Installed</p>;
  }
  if (progress !== null) {
    return (
      <div className="flex min-h-11 w-24 flex-col justify-center">
        <p className="flex items-center gap-1.5 text-sm text-foreground">
          <Loader2 aria-hidden="true" className="size-3 animate-spin motion-reduce:animate-none" />
          {progress}%
        </p>
        <div aria-hidden="true" className="mt-1 h-1 rounded-full bg-border">
          <div className="h-full rounded-full bg-primary" style={{ width: `${progress}%` }} />
        </div>
      </div>
    );
  }
  return (
    <button
      type="button"
      aria-label={`Install ${skill.name}`}
      disabled={busy}
      onClick={() => onInstall(skill)}
      className="min-h-11 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors enabled:hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:text-muted-foreground"
    >
      Install
    </button>
  );
}

/** A plain column of skill names; a check marks the installed ones. */
function SkillNames({
  skills,
  selectedId,
  query,
  onSelect,
}: {
  skills: Skill[];
  selectedId: string | null;
  query: string;
  onSelect: (id: string) => void;
}) {
  return (
    <ul className="max-h-56 overflow-y-auto bg-card py-1 sm:max-h-[28rem]">
      {skills.map((skill) => (
        <li key={skill.id}>
          <button
            type="button"
            aria-pressed={selectedId === skill.id}
            onClick={() => onSelect(skill.id)}
            className={cn(
              "flex min-h-11 w-full items-center justify-between gap-2 px-4 text-left font-mono text-[0.8125rem] transition-colors sm:min-h-9",
              focusRing,
              selectedId === skill.id ? "bg-muted text-primary" : "text-foreground hover:bg-muted",
            )}
          >
            <span className="truncate">
              <HighlightMatch text={skill.name} query={query} />
            </span>
            {skill.installed && (
              <Check aria-label="installed" className="size-3.5 shrink-0 text-green" />
            )}
          </button>
        </li>
      ))}
    </ul>
  );
}

function SelectedHeader({ skill, onClose }: { skill: Skill; onClose: () => void }) {
  return (
    <div className="flex items-center justify-between gap-3">
      <h4 className="font-mono text-sm font-bold text-foreground">{skill.name}</h4>
      <button
        type="button"
        aria-label={`Close ${skill.name}`}
        onClick={onClose}
        className={cn(
          "-my-3 -mr-3 flex size-11 items-center justify-center text-muted-foreground hover:text-foreground",
          focusRing,
        )}
      >
        <X className="size-4" />
      </button>
    </div>
  );
}

function Field({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div>
      <dt className="font-semibold text-foreground">{label}</dt>
      <dd className="mt-0.5 text-muted-foreground">{children}</dd>
    </div>
  );
}

function Prompt({ children }: { children: React.ReactNode }) {
  return (
    <p className="text-foreground">
      <span className="text-green">$</span> {children}
    </p>
  );
}

function CommandLines({ commands }: { commands: string[] }) {
  return (
    <div className="space-y-0.5 font-mono text-[0.8125rem]">
      {commands.map((cmd) => (
        <Prompt key={cmd}>{cmd}</Prompt>
      ))}
    </div>
  );
}

function SkillLinks({
  names,
  skills,
  empty,
  onSelect,
}: {
  names: string[];
  skills: Skill[];
  empty: string;
  onSelect: (id: string) => void;
}) {
  if (names.length === 0) return <>{empty}</>;
  return (
    <span className="flex flex-wrap gap-x-4">
      {names.map((name) => {
        const skill = skills.find((s) => s.name === name);
        return (
          <button
            key={name}
            type="button"
            onClick={() => skill && onSelect(skill.id)}
            className={cn(
              "flex min-h-11 items-center gap-1.5 font-mono text-[0.8125rem] text-primary hover:underline sm:min-h-7",
              focusRing,
            )}
          >
            {name}
            {skill?.installed && (
              <Check aria-label="installed" className="size-3.5 shrink-0 text-green" />
            )}
          </button>
        );
      })}
    </span>
  );
}

/** Skills on an ellipse with their names outside it, so no two labels meet. */
function DependencyGraph({
  skills,
  selectedSkill,
  onSelect,
}: {
  skills: Skill[];
  selectedSkill: Skill | null;
  onSelect: (id: string) => void;
}) {
  const nodes = skills.map((skill, i) => {
    const angle = (i / skills.length) * 2 * Math.PI - Math.PI / 2;
    return { skill, x: 236 + 90 * Math.cos(angle), y: 170 + 140 * Math.sin(angle) };
  });
  const edges = nodes.flatMap((from) =>
    from.skill.dependencies.flatMap((name) => {
      const to = nodes.find((n) => n.skill.name === name);
      return to ? [{ from, to }] : [];
    }),
  );
  const isLinked = (skill: Skill) =>
    selectedSkill !== null &&
    (selectedSkill.dependencies.includes(skill.name) ||
      skill.dependencies.includes(selectedSkill.name));

  return (
    <div className="px-4 py-3">
      <p className="text-sm font-semibold text-foreground">Dependency Graph</p>
      <DiagramScroller label="Skill dependency graph" minWidth={472}>
        <svg viewBox="0 0 472 340" className="mx-auto h-auto w-full max-w-[36rem]">
          {/* Edges, with a dot at the skill that is depended on */}
          {edges.map(({ from, to }) => {
            const lit = selectedSkill?.id === from.skill.id || selectedSkill?.id === to.skill.id;
            const len = Math.hypot(to.x - from.x, to.y - from.y) || 1;
            const color = lit ? "var(--primary)" : "var(--muted-foreground)";
            return (
              <g key={`${from.skill.id}-${to.skill.id}`} opacity={lit ? 1 : 0.5}>
                <line
                  x1={from.x}
                  y1={from.y}
                  x2={to.x}
                  y2={to.y}
                  stroke={color}
                  strokeWidth={lit ? 1.5 : 1}
                />
                <circle
                  cx={to.x - ((to.x - from.x) / len) * 12}
                  cy={to.y - ((to.y - from.y) / len) * 12}
                  r={2.5}
                  fill={color}
                />
              </g>
            );
          })}
          {nodes.map(({ skill, x, y }) => {
            const isSelected = selectedSkill?.id === skill.id;
            const side = Math.abs(x - 236) < 1 ? 0 : Math.sign(x - 236);
            const hitWidth = 28 + skill.name.length * 7.2;
            return (
              <g
                key={skill.id}
                role="button"
                tabIndex={0}
                aria-label={skill.name}
                aria-pressed={isSelected}
                onClick={() => onSelect(skill.id)}
                onKeyDown={(e) => {
                  if (e.key !== "Enter" && e.key !== " ") return;
                  e.preventDefault();
                  onSelect(skill.id);
                }}
                className="group cursor-pointer focus-visible:outline-hidden"
              >
                {/* Hit area, so the gap between ring and name is clickable too */}
                <rect
                  x={side === 0 ? x - hitWidth / 2 : side > 0 ? x - 12 : x + 12 - hitWidth}
                  y={side === 0 && y < 170 ? y - 26 : y - 12}
                  width={hitWidth}
                  height={side === 0 ? 38 : 24}
                  fill="transparent"
                />
                <circle
                  cx={x}
                  cy={y}
                  r={7}
                  fill={isSelected ? "var(--primary)" : "var(--card)"}
                  stroke={
                    isSelected || isLinked(skill)
                      ? "var(--primary)"
                      : skill.installed
                        ? "var(--green)"
                        : "var(--muted-foreground)"
                  }
                  strokeWidth={1.5}
                />
                <text
                  x={x + side * 14}
                  y={side === 0 ? (y < 170 ? y - 14 : y + 22) : y + 4}
                  textAnchor={side === 0 ? "middle" : side > 0 ? "start" : "end"}
                  fontSize={12}
                  fill={
                    isSelected || isLinked(skill) ? "var(--foreground)" : "var(--muted-foreground)"
                  }
                  className="font-mono group-focus-visible:underline"
                >
                  {skill.name}
                </text>
              </g>
            );
          })}
        </svg>
      </DiagramScroller>
      <p className="mt-2 text-sm text-muted-foreground">
        Select a node to trace its links. Green rings are installed.
      </p>
    </div>
  );
}
