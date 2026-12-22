"use client";

import {
  Book,
  Check,
  ChevronLeft,
  ChevronRight,
  Copy,
  Database,
  FileSearch,
  Filter,
  History,
  Lightbulb,
  Play,
  Search,
  Terminal,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { AnimatePresence, motion } from "@/components/motion";
import { Button } from "@/components/ui/button";
import { cn, copyTextToClipboard } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function CassLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Search across all past agent sessions to reuse solved problems.</GoalBanner>

      {/* What Is CASS */}
      <Section title="What Is CASS?" icon={<Search className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>CASS (Coding Agent Session Search)</Highlight> indexes all your past agent
          conversations (Claude Code, Codex, Antigravity, Cursor, and more) so you can find solutions
          to problems you&apos;ve already solved.
        </Paragraph>
        <Paragraph>
          It&apos;s like having a searchable memory of everything your agents have ever done across
          all projects.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Database className="h-5 w-5" />}
              title="Multi-Agent Index"
              description="Claude, Codex, Antigravity/Gemini, Cursor, ChatGPT sessions"
              gradient="from-primary/20 to-violet-500/20"
            />
            <FeatureCard
              icon={<FileSearch className="h-5 w-5" />}
              title="Full-Text Search"
              description="Search across code, prompts, and responses"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<History className="h-5 w-5" />}
              title="Cross-Project"
              description="Find solutions from any project or machine"
              gradient="from-amber-500/20 to-orange-500/20"
            />
            <FeatureCard
              icon={<Zap className="h-5 w-5" />}
              title="Fast Retrieval"
              description="Instant results with context snippets"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Why Use CASS */}
      <Section title="Why Use CASS?" icon={<Lightbulb className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          You&apos;ve likely solved many problems before with agents. CASS helps you avoid
          re-solving the same ones:
        </Paragraph>

        <RuledPairs
          rows={[
            [
              "You hit an error you've seen before but can't remember the fix",
              "Search CASS for the error message and find the exact solution",
            ],
            [
              "A new project needs auth, and you've implemented it before",
              "Search 'authentication' and find your past implementation",
            ],
            [
              "A different agent solved a similar problem better",
              "Search across all agents and find the best approach",
            ],
          ]}
        />
      </Section>

      <Divider />

      {/* Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          <Highlight>Important:</Highlight> Never run bare <InlineCode>cass</InlineCode>. It
          launches a TUI that may block your session. Always use <InlineCode>--robot</InlineCode> or{" "}
          <InlineCode>--json</InlineCode>.
        </Paragraph>

        <div className="mt-6">
          <CommandList
            commands={[
              {
                command: "cass health",
                description: "Check indexing status",
              },
              {
                command: 'cass search "auth error" --robot --limit 5',
                description: "Search with machine-readable output",
              },
              {
                command: "cass view /path/to/session.jsonl -n 42 --json",
                description: "View a specific message",
              },
              {
                command: "cass expand /path/to/session.jsonl -n 42 -C 3 --json",
                description: "View with context (3 messages before/after)",
              },
              {
                command: "cass capabilities --json",
                description: "See what agents are indexed",
              },
              {
                command: "cass robot-docs guide",
                description: "Full documentation for AI agents",
              },
            ]}
          />
        </div>
      </Section>

      <Divider />

      {/* Search Patterns */}
      <Section title="Search Patterns" icon={<Filter className="h-5 w-5" />} delay={0.25}>
        <CommandList
          commands={[
            {
              command: 'cass search "database migration" --robot',
              description: "Basic search: find any mention of a term",
            },
            {
              command: 'cass search "error handling" --agent claude --robot',
              description: "Filter by agent: only search Claude Code sessions",
            },
            {
              command: 'cass search "docker" --days 7 --robot',
              description: "Recent only: search last 7 days",
            },
            {
              command: 'cass search "auth" --robot --fields minimal --limit 10',
              description: "Minimal output: just essential fields",
            },
            {
              command: 'cass search "Cannot read property of undefined" --robot',
              description: "Error messages: find solutions to specific errors",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* The Search Workflow */}
      <Section title="The Search Workflow" icon={<Zap className="h-5 w-5" />} delay={0.3}>
        <InteractiveSessionSearch />
      </Section>

      <Divider />

      {/* Output Format */}
      <Section title="Understanding Output" icon={<FileSearch className="h-5 w-5" />} delay={0.35}>
        <Paragraph>CASS returns structured results with session info and snippets:</Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`$ cass search "PostgreSQL connection" --robot --limit 2

{
  "query": "PostgreSQL connection",
  "count": 2,
  "hits": [
    {
      "source_path": "/home/ubuntu/.claude/projects/.../session.jsonl",
      "line_number": 87,
      "agent": "claude_code",
      "workspace": "/projects/myapp",
      "snippet": "...fixed the PostgreSQL connection by setting pool_size=20...",
      "score": 0.92
    },
    {
      "source_path": "/home/ubuntu/.codex/sessions/2025-01-12.jsonl",
      "line_number": 45,
      "agent": "codex",
      "workspace": "/projects/backend",
      "snippet": "...PostgreSQL connection string format: postgres://user:pass...",
      "score": 0.85
    }
  ],
  "budget": { "elapsed_ms": 42, "timed_out": false }
}`}
            language="json"
          />
        </div>

        <TipBox variant="tip">
          Use <InlineCode>cass expand</InlineCode> with the source path and line number to see the
          full conversation context.
        </TipBox>
      </Section>

      <Divider />

      {/* Best Practices */}
      <Section title="Best Practices" icon={<Book className="h-5 w-5" />} delay={0.4}>
        <RuledPairs
          rows={[
            [
              "Use specific search terms",
              "'PostgreSQL timeout error' is better than just 'error'",
            ],
            [
              "Filter by agent for focused results",
              "If you remember which agent solved it, use --agent",
            ],
            ["Check multiple solutions", "Different agents may have solved it differently"],
            ["Use --days for recent context", "Older solutions might use outdated patterns"],
          ]}
        />
      </Section>

      <Divider />

      {/* Try It Now */}
      <Section title="Try It Now" icon={<Terminal className="h-5 w-5" />} delay={0.45}>
        <CodeBlock
          code={`# Check your indexing status
$ cass health

# Search for a common pattern
$ cass search "import" --robot --limit 3

# View full documentation
$ cass robot-docs guide`}
          showLineNumbers
        />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE SESSION SEARCH
// =============================================================================

type AgentType = "claude" | "codex" | "gemini" | "cursor";

interface SearchHit {
  id: string;
  agent: AgentType;
  agentLabel: string;
  sessionPath: string;
  workspace: string;
  score: number;
  snippet: string;
  matchHighlights: string[];
  timestamp: string;
  lineNumber: number;
  expandedContext: string[];
  tags: string[];
}

interface TimelineEvent {
  agent: AgentType;
  agentLabel: string;
  date: string;
  summary: string;
  sessionRef: string;
}

interface KnowledgeNode {
  label: string;
  category: "pattern" | "solution" | "error" | "tool";
  connections: number[];
}

interface SearchScenario {
  id: string;
  label: string;
  query: string;
  command: string;
  description: string;
  hits: SearchHit[];
  timeline: TimelineEvent[];
  knowledgeNodes: KnowledgeNode[];
  stats: {
    sessionsSearched: number;
    totalHits: number;
    agents: number;
    tookMs: number;
  };
}

const AGENT_TONE: Record<AgentType, string> = {
  claude: "text-amber",
  codex: "text-green",
  gemini: "text-primary",
  cursor: "text-foreground",
};

const NODE_TONE: Record<KnowledgeNode["category"], string> = {
  pattern: "text-primary",
  solution: "text-green",
  error: "text-destructive",
  tool: "text-muted-foreground",
};

const SEARCH_SCENARIOS: SearchScenario[] = [
  {
    id: "error-search",
    label: "Error Search",
    query: "ECONNREFUSED PostgreSQL",
    command: 'cass search "ECONNREFUSED PostgreSQL" --robot --limit 5',
    description: "Find past solutions for specific error messages across all agent sessions",
    hits: [
      {
        id: "e1",
        agent: "claude",
        agentLabel: "Claude Code",
        sessionPath: "~/.claude/projects/backend/session-2026-03-08.jsonl",
        workspace: "/projects/backend-api",
        score: 0.96,
        snippet:
          "Error: connect ECONNREFUSED 127.0.0.1:5432 - Fixed by restarting PostgreSQL service and updating pg_hba.conf to allow local connections",
        matchHighlights: ["ECONNREFUSED", "PostgreSQL"],
        timestamp: "2026-03-08T14:23:00Z",
        lineNumber: 87,
        expandedContext: [
          "user: My API tests are failing with connection refused errors",
          "user: Error: connect ECONNREFUSED 127.0.0.1:5432",
          "assistant: Let me check the PostgreSQL service status...",
          "assistant: The service is stopped. Let me also check pg_hba.conf...",
          ">>> Fixed by: 1) sudo systemctl start postgresql 2) Updated pg_hba.conf to use 'md5' instead of 'peer' for local connections",
          "assistant: I also added a health check to your docker-compose.yml so the app waits for PG to be ready",
          "user: All tests passing now, thanks!",
        ],
        tags: ["database", "connection", "postgresql"],
      },
      {
        id: "e2",
        agent: "codex",
        agentLabel: "Codex",
        sessionPath: "~/.codex/sessions/2026-02-22.jsonl",
        workspace: "/projects/microservices",
        score: 0.89,
        snippet:
          "ECONNREFUSED on PostgreSQL - root cause was Docker network misconfiguration, container using wrong hostname",
        matchHighlights: ["ECONNREFUSED", "PostgreSQL"],
        timestamp: "2026-02-22T09:15:00Z",
        lineNumber: 134,
        expandedContext: [
          "user: Database connection fails in Docker container",
          "user: Error: connect ECONNREFUSED 127.0.0.1:5432",
          "assistant: In Docker, localhost refers to the container itself, not the host...",
          ">>> Fixed by changing DB_HOST from 'localhost' to the Docker service name 'postgres' in docker-compose.yml",
          "assistant: Also added depends_on with health check condition",
          "user: That was the issue, works now",
        ],
        tags: ["docker", "networking", "postgresql"],
      },
      {
        id: "e3",
        agent: "cursor",
        agentLabel: "Cursor",
        sessionPath: "~/.cursor/sessions/session-2026-03-01.jsonl",
        workspace: "/projects/saas-app",
        score: 0.82,
        snippet:
          "PostgreSQL ECONNREFUSED after system reboot - added systemd service enable and connection retry with exponential backoff",
        matchHighlights: ["PostgreSQL", "ECONNREFUSED"],
        timestamp: "2026-03-01T16:40:00Z",
        lineNumber: 203,
        expandedContext: [
          "user: App crashes on server reboot, can't connect to postgres",
          "assistant: PostgreSQL service isn't set to start on boot...",
          ">>> Fixed with: sudo systemctl enable postgresql && added retry logic with exponential backoff in db.ts",
          "assistant: The retry function attempts 5 reconnections with 1s, 2s, 4s, 8s, 16s delays",
          "user: Perfect, survives reboots now",
        ],
        tags: ["systemd", "retry-logic", "postgresql"],
      },
    ],
    timeline: [
      {
        agent: "cursor",
        agentLabel: "Cursor",
        date: "Mar 1",
        summary: "Systemd enable + retry logic",
        sessionRef: "e3",
      },
      {
        agent: "codex",
        agentLabel: "Codex",
        date: "Feb 22",
        summary: "Docker network hostname fix",
        sessionRef: "e2",
      },
      {
        agent: "claude",
        agentLabel: "Claude Code",
        date: "Mar 8",
        summary: "pg_hba.conf + service restart",
        sessionRef: "e1",
      },
    ],
    knowledgeNodes: [
      { label: "ECONNREFUSED", category: "error", connections: [1, 2, 3] },
      { label: "pg_hba.conf", category: "solution", connections: [0, 4] },
      { label: "Docker networking", category: "solution", connections: [0, 5] },
      { label: "systemctl enable", category: "solution", connections: [0, 4] },
      { label: "PostgreSQL config", category: "tool", connections: [1, 3] },
      { label: "docker-compose", category: "tool", connections: [2] },
    ],
    stats: { sessionsSearched: 847, totalHits: 3, agents: 3, tookMs: 38 },
  },
  {
    id: "prompt-patterns",
    label: "Prompt Mining",
    query: "implement authentication",
    command: 'cass search "implement authentication" --robot --fields full',
    description:
      "Mine effective prompts and patterns from past sessions to reuse winning strategies",
    hits: [
      {
        id: "p1",
        agent: "claude",
        agentLabel: "Claude Code",
        sessionPath: "~/.claude/projects/webapp/session-2026-03-01.jsonl",
        workspace: "/projects/nextjs-saas",
        score: 0.97,
        snippet:
          "Implemented OAuth2 PKCE flow with refresh token rotation, httpOnly cookies, and CSRF protection middleware",
        matchHighlights: ["implement", "authentication"],
        timestamp: "2026-03-01T10:30:00Z",
        lineNumber: 203,
        expandedContext: [
          "user: Implement authentication for this Next.js app using Google OAuth",
          "user: Requirements: secure token storage, refresh tokens, CSRF protection",
          "assistant: I'll implement OAuth2 with PKCE flow for maximum security...",
          ">>> Created: auth/providers/google.ts, middleware/csrf.ts, lib/tokens.ts with httpOnly cookie storage and automatic token rotation",
          "assistant: Key security measures: 1) PKCE prevents auth code interception 2) httpOnly cookies prevent XSS 3) Refresh rotation prevents token theft",
          "user: The login flow is working perfectly, very secure",
        ],
        tags: ["oauth2", "pkce", "next.js", "security"],
      },
      {
        id: "p2",
        agent: "gemini",
        agentLabel: "Gemini",
        sessionPath: "~/.gemini/sessions/2026-02-18.jsonl",
        workspace: "/projects/express-api",
        score: 0.91,
        snippet:
          "JWT authentication with role-based access control, rate limiting on login, and bcrypt password hashing",
        matchHighlights: ["authentication"],
        timestamp: "2026-02-18T14:15:00Z",
        lineNumber: 67,
        expandedContext: [
          "user: Add JWT authentication to this Express API with admin/user roles",
          "assistant: Setting up JWT auth with RBAC...",
          ">>> Created: middleware/auth.ts with authenticate(), requireRole(), and optionalAuth() functions. Passwords hashed with bcrypt (12 rounds)",
          "assistant: Rate limiting set to 5 login attempts per 15 min per IP using express-rate-limit",
          "user: Works great with the existing routes",
        ],
        tags: ["jwt", "rbac", "express", "rate-limiting"],
      },
      {
        id: "p3",
        agent: "codex",
        agentLabel: "Codex",
        sessionPath: "~/.codex/sessions/2026-01-30.jsonl",
        workspace: "/projects/python-api",
        score: 0.85,
        snippet:
          "Session-based auth with Redis store, implemented magic link email login instead of passwords",
        matchHighlights: ["authentication"],
        timestamp: "2026-01-30T11:00:00Z",
        lineNumber: 312,
        expandedContext: [
          "user: implement passwordless authentication using magic links",
          "assistant: Implementing magic link auth with Redis session store...",
          ">>> Created: auth/magic_link.py with email token generation (SHA256, 15min expiry), Redis session management, and secure cookie config",
          "assistant: The flow: user enters email -> receives link -> clicks link -> session created in Redis",
          "user: Clean and simple, love it",
        ],
        tags: ["magic-link", "redis", "python", "passwordless"],
      },
    ],
    timeline: [
      {
        agent: "codex",
        agentLabel: "Codex",
        date: "Jan 30",
        summary: "Magic link + Redis sessions",
        sessionRef: "p3",
      },
      {
        agent: "gemini",
        agentLabel: "Gemini",
        date: "Feb 18",
        summary: "JWT + RBAC + rate limiting",
        sessionRef: "p2",
      },
      {
        agent: "claude",
        agentLabel: "Claude Code",
        date: "Mar 1",
        summary: "OAuth2 PKCE + token rotation",
        sessionRef: "p1",
      },
    ],
    knowledgeNodes: [
      { label: "Authentication", category: "pattern", connections: [1, 2, 3, 4] },
      { label: "OAuth2 PKCE", category: "solution", connections: [0, 5] },
      { label: "JWT + RBAC", category: "solution", connections: [0, 5] },
      { label: "Magic Links", category: "solution", connections: [0, 4] },
      { label: "Redis Sessions", category: "tool", connections: [0, 3] },
      { label: "Token Security", category: "pattern", connections: [1, 2] },
    ],
    stats: { sessionsSearched: 847, totalHits: 3, agents: 3, tookMs: 42 },
  },
  {
    id: "solution-mining",
    label: "Solution Mining",
    query: "React performance optimization",
    command: 'cass search "React performance optimization" --robot --limit 5',
    description: "Extract proven solutions and optimization techniques from past agent work",
    hits: [
      {
        id: "s1",
        agent: "gemini",
        agentLabel: "Gemini",
        sessionPath: "~/.gemini/sessions/2026-03-05.jsonl",
        workspace: "/projects/dashboard",
        score: 0.94,
        snippet:
          "Optimized 10k-row table from 2.3s to 16ms render using react-window virtualization, useMemo for filter logic, and debounced input",
        matchHighlights: ["React", "performance", "optimization"],
        timestamp: "2026-03-05T09:45:00Z",
        lineNumber: 89,
        expandedContext: [
          "user: This data table with 10k rows is extremely slow",
          "user: Every keystroke in the filter causes full re-render",
          "assistant: I see several performance issues. Let me profile...",
          ">>> Key optimizations: 1) react-window FixedSizeList for virtualization 2) useMemo on filtered data 3) 150ms debounced filter input 4) React.memo on row component",
          "assistant: Render time: 2.3s -> 16ms. Bundle also smaller since we only render ~20 visible rows",
          "user: Incredible improvement!",
        ],
        tags: ["virtualization", "react-window", "useMemo", "debounce"],
      },
      {
        id: "s2",
        agent: "claude",
        agentLabel: "Claude Code",
        sessionPath: "~/.claude/projects/ecommerce/session-2026-02-25.jsonl",
        workspace: "/projects/ecommerce-frontend",
        score: 0.88,
        snippet:
          "Eliminated unnecessary re-renders with useCallback for event handlers, React.memo with custom comparator, and context splitting",
        matchHighlights: ["React", "performance"],
        timestamp: "2026-02-25T13:20:00Z",
        lineNumber: 445,
        expandedContext: [
          "user: Product listing page re-renders everything when cart updates",
          "assistant: The cart context is causing cascade re-renders...",
          ">>> Split CartContext into CartItemsContext and CartActionsContext. Wrapped product cards in React.memo with shallow compare. Used useCallback for all handlers.",
          "assistant: Re-renders went from 847 components to just 3 (cart icon + badge + count)",
          "user: Smooth as butter now",
        ],
        tags: ["context-splitting", "React.memo", "useCallback"],
      },
    ],
    timeline: [
      {
        agent: "claude",
        agentLabel: "Claude Code",
        date: "Feb 25",
        summary: "Context splitting + memo",
        sessionRef: "s2",
      },
      {
        agent: "gemini",
        agentLabel: "Gemini",
        date: "Mar 5",
        summary: "Virtualization + debounce",
        sessionRef: "s1",
      },
    ],
    knowledgeNodes: [
      { label: "React Performance", category: "pattern", connections: [1, 2, 3, 4] },
      { label: "Virtualization", category: "solution", connections: [0, 3] },
      { label: "Context Splitting", category: "solution", connections: [0, 4] },
      { label: "react-window", category: "tool", connections: [0, 1] },
      { label: "React.memo", category: "tool", connections: [0, 2] },
    ],
    stats: { sessionsSearched: 847, totalHits: 2, agents: 2, tookMs: 31 },
  },
  {
    id: "cross-agent",
    label: "Cross-Agent",
    query: "Docker multi-stage build",
    command: 'cass search "Docker multi-stage build" --robot --aggregate agent --limit 5',
    description:
      "Compare how different agents approached the same problem to find the best solution",
    hits: [
      {
        id: "c1",
        agent: "claude",
        agentLabel: "Claude Code",
        sessionPath: "~/.claude/projects/infra/session-2026-02-28.jsonl",
        workspace: "/projects/production-deploy",
        score: 0.93,
        snippet:
          "Multi-stage Docker build: builder stage for compilation, slim runtime stage. Image size reduced from 1.2GB to 89MB",
        matchHighlights: ["Docker", "multi-stage", "build"],
        timestamp: "2026-02-28T15:10:00Z",
        lineNumber: 156,
        expandedContext: [
          "user: Docker image is 1.2GB for a simple Node.js app",
          "assistant: Let me restructure the Dockerfile with multi-stage build...",
          ">>> Stage 1 (builder): node:20 for npm ci + build. Stage 2 (runtime): node:20-slim with only production deps. Image: 1.2GB -> 89MB",
          "assistant: Also added .dockerignore to exclude node_modules, .git, and test files",
          "user: Deploy time went from 4 min to 30 seconds!",
        ],
        tags: ["multi-stage", "image-size", "node.js"],
      },
      {
        id: "c2",
        agent: "codex",
        agentLabel: "Codex",
        sessionPath: "~/.codex/sessions/2026-03-10.jsonl",
        workspace: "/projects/backend-v2",
        score: 0.87,
        snippet:
          "Docker BuildKit multi-stage with cache mounts for node_modules - rebuilds in 8s instead of 3min by caching npm install layer",
        matchHighlights: ["Docker", "multi-stage", "build"],
        timestamp: "2026-03-10T11:30:00Z",
        lineNumber: 45,
        expandedContext: [
          "user: Docker rebuilds take forever even for tiny code changes",
          "assistant: Using BuildKit cache mounts with multi-stage...",
          ">>> RUN --mount=type=cache,target=/root/.npm npm ci -> caches npm downloads. COPY package*.json before source -> caches install layer. Result: 3min -> 8s rebuild",
          "assistant: The cache mount persists across builds, so npm ci only downloads new/changed packages",
          "user: Game changer for development iteration speed",
        ],
        tags: ["buildkit", "cache-mounts", "layer-caching"],
      },
      {
        id: "c3",
        agent: "gemini",
        agentLabel: "Gemini",
        sessionPath: "~/.gemini/sessions/2026-02-14.jsonl",
        workspace: "/projects/monorepo",
        score: 0.78,
        snippet:
          "Docker multi-stage for monorepo: used turbo prune to only include relevant packages, reducing context from 8GB to 200MB",
        matchHighlights: ["Docker", "multi-stage"],
        timestamp: "2026-02-14T08:00:00Z",
        lineNumber: 201,
        expandedContext: [
          "user: Docker build in our monorepo sends 8GB of context",
          "assistant: Using turbo prune to create a minimal Docker context...",
          ">>> Stage 1: turbo prune --scope=@app/web --docker. Stage 2: install pruned deps. Stage 3: build. Stage 4: slim runtime. Context: 8GB -> 200MB",
          "assistant: Each stage only copies what it needs from the previous stage",
          "user: CI pipeline is 5x faster now",
        ],
        tags: ["monorepo", "turborepo", "prune"],
      },
    ],
    timeline: [
      {
        agent: "gemini",
        agentLabel: "Gemini",
        date: "Feb 14",
        summary: "Monorepo turbo prune",
        sessionRef: "c3",
      },
      {
        agent: "claude",
        agentLabel: "Claude Code",
        date: "Feb 28",
        summary: "Slim runtime stage (89MB)",
        sessionRef: "c1",
      },
      {
        agent: "codex",
        agentLabel: "Codex",
        date: "Mar 10",
        summary: "BuildKit cache mounts",
        sessionRef: "c2",
      },
    ],
    knowledgeNodes: [
      { label: "Multi-stage Build", category: "pattern", connections: [1, 2, 3] },
      { label: "Image Slimming", category: "solution", connections: [0, 4] },
      { label: "BuildKit Caching", category: "solution", connections: [0, 4] },
      { label: "Monorepo Pruning", category: "solution", connections: [0, 5] },
      { label: "Dockerfile", category: "tool", connections: [1, 2] },
      { label: "Turborepo", category: "tool", connections: [3] },
    ],
    stats: { sessionsSearched: 847, totalHits: 3, agents: 3, tookMs: 45 },
  },
  {
    id: "timeline-recon",
    label: "Timeline",
    query: "database migration",
    command: 'cass search "database migration" --robot --aggregate date --limit 5',
    description: "Reconstruct a timeline of how a problem evolved across sessions and agents",
    hits: [
      {
        id: "t1",
        agent: "codex",
        agentLabel: "Codex",
        sessionPath: "~/.codex/sessions/2026-01-15.jsonl",
        workspace: "/projects/api-v1",
        score: 0.91,
        snippet:
          "Set up Prisma migrations with seed data. Created initial schema with User, Post, Comment models",
        matchHighlights: ["database", "migration"],
        timestamp: "2026-01-15T10:00:00Z",
        lineNumber: 23,
        expandedContext: [
          "user: Set up database schema for our blog API",
          "assistant: I'll use Prisma for schema management and migrations...",
          ">>> Created prisma/schema.prisma with User, Post, Comment models. Ran prisma migrate dev --name init. Added seed.ts with test data.",
          "assistant: Migration files are version-controlled so the team stays in sync",
          "user: Clean setup, seed data works",
        ],
        tags: ["prisma", "schema", "initial-setup"],
      },
      {
        id: "t2",
        agent: "claude",
        agentLabel: "Claude Code",
        sessionPath: "~/.claude/projects/api-v1/session-2026-02-10.jsonl",
        workspace: "/projects/api-v1",
        score: 0.87,
        snippet:
          "Added migration for tags system with many-to-many relation. Fixed Prisma migrate deploy failing in CI due to missing DATABASE_URL",
        matchHighlights: ["migration"],
        timestamp: "2026-02-10T14:30:00Z",
        lineNumber: 178,
        expandedContext: [
          "user: Add a tags feature to posts, many-to-many relationship",
          "user: Also our CI migrations keep failing",
          "assistant: Creating the Tag model and junction table...",
          ">>> Migration: added Tag model + _PostToTag junction. CI fix: added DATABASE_URL to GitHub Actions secrets and used prisma migrate deploy (not dev) in CI",
          "assistant: The distinction: 'migrate dev' generates new migrations, 'migrate deploy' only applies existing ones",
          "user: CI pipeline green again, tags working",
        ],
        tags: ["prisma", "many-to-many", "ci-cd"],
      },
      {
        id: "t3",
        agent: "claude",
        agentLabel: "Claude Code",
        sessionPath: "~/.claude/projects/api-v1/session-2026-03-06.jsonl",
        workspace: "/projects/api-v1",
        score: 0.83,
        snippet:
          "Zero-downtime migration strategy: expand-contract pattern for renaming columns without breaking production",
        matchHighlights: ["migration"],
        timestamp: "2026-03-06T16:45:00Z",
        lineNumber: 312,
        expandedContext: [
          "user: Need to rename 'username' to 'handle' without downtime",
          "assistant: Using the expand-contract migration pattern...",
          ">>> Step 1: Add 'handle' column (expand). Step 2: Backfill data + dual-write in app. Step 3: Switch reads to 'handle'. Step 4: Remove 'username' (contract). Each step is a separate migration.",
          "assistant: This ensures zero downtime because the old column exists throughout the transition",
          "user: Deployed all 4 migrations over 2 days, no issues",
        ],
        tags: ["zero-downtime", "expand-contract", "production"],
      },
    ],
    timeline: [
      {
        agent: "codex",
        agentLabel: "Codex",
        date: "Jan 15",
        summary: "Initial Prisma schema setup",
        sessionRef: "t1",
      },
      {
        agent: "claude",
        agentLabel: "Claude Code",
        date: "Feb 10",
        summary: "Tags migration + CI fix",
        sessionRef: "t2",
      },
      {
        agent: "claude",
        agentLabel: "Claude Code",
        date: "Mar 6",
        summary: "Zero-downtime column rename",
        sessionRef: "t3",
      },
    ],
    knowledgeNodes: [
      { label: "DB Migrations", category: "pattern", connections: [1, 2, 3] },
      { label: "Prisma", category: "tool", connections: [0, 2] },
      { label: "Expand-Contract", category: "pattern", connections: [0, 3] },
      { label: "Zero-Downtime", category: "solution", connections: [0, 2] },
    ],
    stats: { sessionsSearched: 847, totalHits: 3, agents: 2, tookMs: 36 },
  },
  {
    id: "knowledge-extract",
    label: "Knowledge",
    query: "testing strategies",
    command: 'cass search "testing strategies" --robot --fields summary --limit 10',
    description: "Extract reusable knowledge patterns and best practices from agent sessions",
    hits: [
      {
        id: "k1",
        agent: "claude",
        agentLabel: "Claude Code",
        sessionPath: "~/.claude/projects/webapp/session-2026-03-02.jsonl",
        workspace: "/projects/webapp",
        score: 0.95,
        snippet:
          "Testing pyramid: 70% unit (vitest), 20% integration (supertest), 10% e2e (playwright). Achieved 94% coverage with meaningful tests",
        matchHighlights: ["testing", "strategies"],
        timestamp: "2026-03-02T11:20:00Z",
        lineNumber: 156,
        expandedContext: [
          "user: Our test suite is slow and brittle, mostly e2e tests",
          "assistant: Let me restructure following the testing pyramid...",
          ">>> Converted 80% of e2e tests to unit/integration. Unit: vitest + testing-library. Integration: supertest for API routes. E2e: playwright for critical user flows only.",
          "assistant: Test suite now runs in 45s instead of 12 minutes. Coverage went from 67% to 94%",
          "user: Tests are so much faster and more reliable now",
        ],
        tags: ["testing-pyramid", "vitest", "playwright"],
      },
      {
        id: "k2",
        agent: "cursor",
        agentLabel: "Cursor",
        sessionPath: "~/.cursor/sessions/session-2026-02-20.jsonl",
        workspace: "/projects/api",
        score: 0.88,
        snippet:
          "Contract testing between microservices using Pact. Prevents integration failures by validating API contracts independently",
        matchHighlights: ["testing"],
        timestamp: "2026-02-20T09:30:00Z",
        lineNumber: 89,
        expandedContext: [
          "user: Our microservices keep breaking each other's APIs",
          "assistant: Implementing contract testing with Pact...",
          ">>> Consumer-driven contracts: each service defines what it expects. Pact broker verifies contracts on every PR. Catches breaking changes before merge.",
          "assistant: Added pact tests for 3 critical service boundaries",
          "user: No more surprise integration failures in staging",
        ],
        tags: ["contract-testing", "pact", "microservices"],
      },
      {
        id: "k3",
        agent: "gemini",
        agentLabel: "Gemini",
        sessionPath: "~/.gemini/sessions/2026-03-09.jsonl",
        workspace: "/projects/mobile-app",
        score: 0.82,
        snippet:
          "Snapshot testing with jest for UI regression. Auto-update snapshots in CI only when visual review is approved",
        matchHighlights: ["testing"],
        timestamp: "2026-03-09T15:00:00Z",
        lineNumber: 234,
        expandedContext: [
          "user: We need to catch visual regressions without manual QA",
          "assistant: Setting up snapshot testing workflow...",
          ">>> Jest snapshots for component structure + Chromatic for visual diffs. CI blocks merge on unapproved visual changes. Auto-accept on label 'visual-approved'.",
          "assistant: This gives you automated visual QA without slowing down the pipeline",
          "user: Caught 3 regressions in the first week",
        ],
        tags: ["snapshot-testing", "visual-regression", "chromatic"],
      },
    ],
    timeline: [
      {
        agent: "cursor",
        agentLabel: "Cursor",
        date: "Feb 20",
        summary: "Contract testing with Pact",
        sessionRef: "k2",
      },
      {
        agent: "claude",
        agentLabel: "Claude Code",
        date: "Mar 2",
        summary: "Testing pyramid restructure",
        sessionRef: "k1",
      },
      {
        agent: "gemini",
        agentLabel: "Gemini",
        date: "Mar 9",
        summary: "Snapshot + visual regression",
        sessionRef: "k3",
      },
    ],
    knowledgeNodes: [
      { label: "Testing Strategy", category: "pattern", connections: [1, 2, 3, 4] },
      { label: "Testing Pyramid", category: "pattern", connections: [0, 5] },
      { label: "Contract Testing", category: "solution", connections: [0, 4] },
      { label: "Visual Regression", category: "solution", connections: [0, 5] },
      { label: "Pact", category: "tool", connections: [2] },
      { label: "Vitest / Playwright", category: "tool", connections: [1, 3] },
    ],
    stats: { sessionsSearched: 847, totalHits: 3, agents: 3, tookMs: 41 },
  },
];

type ViewTab = "results" | "timeline" | "knowledge";

const VIEW_TABS: { key: ViewTab; label: string }[] = [
  { key: "results", label: "Results" },
  { key: "timeline", label: "Timeline" },
  { key: "knowledge", label: "Knowledge Graph" },
];

const SEARCH_DELAY_MS = 1500;

function InteractiveSessionSearch() {
  const [activeScenarioIdx, setActiveScenarioIdx] = useState(0);
  const [searching, setSearching] = useState(false);
  const [hasSearched, setHasSearched] = useState(false);
  const [expandedHit, setExpandedHit] = useState<string | null>(null);
  const [activeTab, setActiveTab] = useState<ViewTab>("results");
  const [terminalLines, setTerminalLines] = useState<string[]>([]);
  const [copiedId, setCopiedId] = useState<string | null>(null);
  const [searchProgress, setSearchProgress] = useState(0);
  const searchTimerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const pendingTimersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const scenario = SEARCH_SCENARIOS[activeScenarioIdx];

  const pushTimer = useCallback((t: ReturnType<typeof setTimeout>) => {
    pendingTimersRef.current.push(t);
  }, []);

  const clearAllTimers = useCallback(() => {
    if (searchTimerRef.current) {
      clearInterval(searchTimerRef.current);
      searchTimerRef.current = null;
    }
    for (const t of pendingTimersRef.current) clearTimeout(t);
    pendingTimersRef.current = [];
  }, []);

  // Cleanup on unmount
  useEffect(() => {
    return () => {
      clearAllTimers();
    };
  }, [clearAllTimers]);

  const runSearch = useCallback(
    (index: number) => {
      clearAllTimers();
      const sc = SEARCH_SCENARIOS[index];
      setActiveScenarioIdx(index);
      setSearching(true);
      setHasSearched(false);
      setExpandedHit(null);
      setActiveTab("results");
      setSearchProgress(0);

      // Animated terminal output
      setTerminalLines([`$ ${sc.command}`]);
      pushTimer(
        setTimeout(() => {
          setTerminalLines((prev) => [
            ...prev,
            `Searching ${sc.stats.sessionsSearched} indexed sessions...`,
          ]);
        }, 300),
      );
      pushTimer(
        setTimeout(() => {
          setTerminalLines((prev) => [
            ...prev,
            `Scanning ${sc.stats.agents} agents: claude, codex, antigravity, cursor`,
          ]);
        }, 600),
      );

      // Progress bar animation
      const progressInterval = setInterval(() => {
        setSearchProgress((prev) => {
          if (prev >= 100) {
            clearInterval(progressInterval);
            return 100;
          }
          return prev + 4;
        });
      }, 50);
      searchTimerRef.current = progressInterval;

      pushTimer(
        setTimeout(() => {
          clearInterval(progressInterval);
          searchTimerRef.current = null;
          setSearchProgress(100);
          setTerminalLines((prev) => [
            ...prev,
            `Found ${sc.stats.totalHits} hits across ${sc.stats.agents} agents (${sc.stats.tookMs}ms)`,
            "",
          ]);
          setSearching(false);
          setHasSearched(true);
        }, SEARCH_DELAY_MS),
      );
    },
    [clearAllTimers, pushTimer],
  );

  const handlePrev = useCallback(() => {
    const next = (activeScenarioIdx - 1 + SEARCH_SCENARIOS.length) % SEARCH_SCENARIOS.length;
    runSearch(next);
  }, [activeScenarioIdx, runSearch]);

  const handleNext = useCallback(() => {
    const next = (activeScenarioIdx + 1) % SEARCH_SCENARIOS.length;
    runSearch(next);
  }, [activeScenarioIdx, runSearch]);

  const handleCopy = useCallback(
    async (hitId: string, text: string) => {
      await copyTextToClipboard(text);
      setCopiedId(hitId);
      pushTimer(
        setTimeout(() => {
          setCopiedId(null);
        }, 2000),
      );
    },
    [pushTimer],
  );

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* What is being searched for */}
      <div className="px-4 py-4 sm:px-5">
        <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1">
          <h3 className="font-mono text-sm font-bold text-foreground">Cross-Agent Session Search</h3>
          <p className="text-xs text-muted-foreground">
            {scenario.stats.sessionsSearched} sessions indexed
          </p>
        </div>
        <p className="mt-1.5 text-sm leading-relaxed text-muted-foreground">
          {scenario.description}
        </p>
      </div>

      {/* Scenario selector */}
      <div className="flex items-stretch border-b border-border">
        <button
          type="button"
          onClick={handlePrev}
          aria-label="Previous search scenario"
          disabled={searching}
          className="flex size-11 shrink-0 items-center justify-center text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-40"
        >
          <ChevronLeft className="size-4" aria-hidden="true" />
        </button>
        <div className="flex min-w-0 flex-1 overflow-x-auto scrollbar-hide">
          {SEARCH_SCENARIOS.map((s, i) => (
            <button
              key={s.id}
              type="button"
              aria-pressed={i === activeScenarioIdx}
              onClick={() => runSearch(i)}
              disabled={searching}
              className={cn(
                "min-h-11 shrink-0 whitespace-nowrap border-b-2 px-3 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring disabled:cursor-not-allowed",
                i === activeScenarioIdx
                  ? "border-primary font-semibold text-foreground"
                  : "border-transparent text-muted-foreground hover:text-foreground",
              )}
            >
              {s.label}
            </button>
          ))}
        </div>
        <button
          type="button"
          onClick={handleNext}
          aria-label="Next search scenario"
          disabled={searching}
          className="flex size-11 shrink-0 items-center justify-center text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-40"
        >
          <ChevronRight className="size-4" aria-hidden="true" />
        </button>
      </div>

      {/* The command, its output, and the button that runs it */}
      <div className="border-b border-border bg-background px-4 py-4 sm:px-5">
        <div className="min-h-[5rem] space-y-1 font-mono text-xs leading-5">
          {(terminalLines.length > 0 ? terminalLines : [`$ ${scenario.command}`]).map(
            (line, idx) => (
              <p
                key={`${activeScenarioIdx}-line-${idx}`}
                className={cn(
                  "[overflow-wrap:anywhere]",
                  idx === 0
                    ? "text-foreground"
                    : line.startsWith("Found")
                      ? "text-green"
                      : "text-muted-foreground",
                )}
              >
                {line}
              </p>
            ),
          )}
        </div>

        {searching && (
          <div className="mt-3">
            <div className="h-1 overflow-hidden rounded-full bg-border">
              <div
                className="h-full rounded-full bg-primary"
                style={{ width: `${searchProgress}%` }}
              />
            </div>
            <p className="mt-2 flex flex-wrap justify-between gap-x-4 text-xs text-muted-foreground">
              <span>Searching across {scenario.stats.agents} agent indexes...</span>
              <span>
                {scenario.stats.sessionsSearched} sessions | {searchProgress}% complete
              </span>
            </p>
          </div>
        )}

        {!searching && !hasSearched && (
          <Button
            disableMotion
            className="mt-3 max-sm:w-full"
            onClick={() => runSearch(activeScenarioIdx)}
          >
            <Play aria-hidden="true" />
            Run Search
          </Button>
        )}
      </div>

      {hasSearched && !searching && (
        <div>
          {/* Stats */}
          <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-1 px-4 pt-4 font-mono text-xs text-muted-foreground sm:px-5">
            <p className="flex gap-4">
              <span className="text-foreground">
                {scenario.stats.totalHits} hit
                {scenario.stats.totalHits !== 1 ? "s" : ""}
              </span>
              <span>{scenario.stats.agents} agents</span>
              <span>{scenario.stats.tookMs}ms</span>
            </p>
            <p className="flex gap-3">
              {(["claude", "codex", "gemini", "cursor"] as AgentType[])
                .filter((a) => scenario.hits.some((h) => h.agent === a))
                .map((agent) => (
                  <span key={agent} className={AGENT_TONE[agent]}>
                    {agent}
                  </span>
                ))}
            </p>
          </div>

          {/* View tabs: Results | Timeline | Knowledge */}
          <div className="mt-2 flex overflow-x-auto border-b border-border px-1 sm:px-2">
            {VIEW_TABS.map((tab) => (
              <button
                key={tab.key}
                type="button"
                aria-pressed={activeTab === tab.key}
                onClick={() => setActiveTab(tab.key)}
                className={cn(
                  "min-h-11 shrink-0 border-b-2 px-3 text-sm transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                  activeTab === tab.key
                    ? "border-primary font-semibold text-foreground"
                    : "border-transparent text-muted-foreground hover:text-foreground",
                )}
              >
                {tab.label}
              </button>
            ))}
          </div>

          {/* RESULTS TAB */}
          {activeTab === "results" && (
            <ul className="divide-y divide-border">
              {scenario.hits.map((hit) => {
                const isExpanded = expandedHit === hit.id;
                const isCopied = copiedId === hit.id;

                return (
                  <li key={hit.id} className="px-4 pb-4 pt-2 sm:px-5">
                    <div className="flex items-center gap-3">
                      <p className="min-w-0 flex-1 text-sm">
                        <span className={cn("font-semibold", AGENT_TONE[hit.agent])}>
                          {hit.agentLabel}
                        </span>{" "}
                        <span className="font-mono text-xs text-muted-foreground">
                          {hit.workspace}
                        </span>
                      </p>
                      <button
                        type="button"
                        onClick={(e) => {
                          e.stopPropagation();
                          handleCopy(hit.id, hit.snippet);
                        }}
                        className="flex size-11 shrink-0 items-center justify-center rounded-md text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                        title="Copy snippet"
                      >
                        {isCopied ? (
                          <Check className="size-4 text-green" aria-hidden="true" />
                        ) : (
                          <Copy className="size-4" aria-hidden="true" />
                        )}
                      </button>
                      <button
                        type="button"
                        aria-expanded={isExpanded}
                        onClick={() => setExpandedHit(isExpanded ? null : hit.id)}
                        className="min-h-11 shrink-0 rounded-md px-2 text-sm text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                      >
                        {isExpanded ? "close" : "expand"}
                      </button>
                    </div>

                    <p className="font-mono text-xs leading-relaxed text-secondary-foreground">
                      <HighlightedSnippet text={hit.snippet} highlights={hit.matchHighlights} />
                    </p>

                    <p className="mt-2.5 flex flex-wrap gap-x-4 gap-y-1 font-mono text-xs text-muted-foreground">
                      <span>score {hit.score.toFixed(2)}</span>
                      <span>{hit.timestamp.slice(0, 10)}</span>
                      <span className="min-w-0 [overflow-wrap:anywhere]">
                        {hit.sessionPath}:{hit.lineNumber}
                      </span>
                      <span>{hit.tags.map((tag) => `#${tag}`).join(" ")}</span>
                    </p>

                    {/* Expanded context */}
                    <AnimatePresence initial={false}>
                      {isExpanded && (
                        <motion.div
                          initial={{ height: 0, opacity: 0 }}
                          animate={{ height: "auto", opacity: 1 }}
                          exit={{ height: 0, opacity: 0 }}
                          transition={{ type: "spring", stiffness: 200, damping: 25 }}
                          className="overflow-hidden"
                        >
                          <div className="mt-3 space-y-1.5 rounded-md bg-background p-3 font-mono text-xs leading-relaxed">
                            <p className="text-foreground [overflow-wrap:anywhere]">
                              <span className="text-green">$ </span>
                              cass expand {hit.sessionPath.split("/").pop()} -n {hit.lineNumber} -C 3
                              --json
                            </p>
                            {hit.expandedContext.map((line, li) => {
                              const isMatch = line.startsWith(">>>");
                              const isUser = line.startsWith("user:");
                              return (
                                <p
                                  key={li}
                                  className={
                                    isMatch
                                      ? "border-l-2 border-primary pl-2 text-foreground"
                                      : isUser
                                        ? "text-muted-foreground"
                                        : "text-secondary-foreground"
                                  }
                                >
                                  {isMatch ? (
                                    <span className="mr-2 text-primary">match</span>
                                  ) : (
                                    <span className="mr-1 text-muted-foreground">
                                      {isUser ? ">" : "<"}
                                    </span>
                                  )}
                                  {isMatch
                                    ? line.slice(4)
                                    : isUser
                                      ? line.slice(6)
                                      : line.startsWith("assistant:")
                                        ? line.slice(11)
                                        : line}
                                </p>
                              );
                            })}
                          </div>
                        </motion.div>
                      )}
                    </AnimatePresence>
                  </li>
                );
              })}
            </ul>
          )}

          {/* TIMELINE TAB */}
          {activeTab === "timeline" && (
            <div className="px-4 py-4 sm:px-5">
              <p className="text-sm text-muted-foreground">
                Session timeline for &quot;{scenario.query}&quot;
              </p>
              <ol className="mt-3">
                {scenario.timeline.map((event, i) => (
                  <li
                    key={event.sessionRef}
                    className="grid grid-cols-[4rem_minmax(0,1fr)] text-sm leading-relaxed"
                  >
                    <span className="font-mono text-xs leading-6 text-muted-foreground">
                      {event.date}
                    </span>
                    <div className="border-l border-border pb-4 pl-4">
                      <p className={cn("font-semibold", AGENT_TONE[event.agent])}>
                        {event.agentLabel}
                      </p>
                      <p className="text-secondary-foreground">{event.summary}</p>
                      {i < scenario.timeline.length - 1 && (
                        <p className="mt-1 text-xs text-muted-foreground">↓ evolved approach</p>
                      )}
                    </div>
                  </li>
                ))}
              </ol>
              <p className="mt-1 text-sm leading-relaxed text-muted-foreground">
                <span className="font-semibold text-foreground">Insight:</span> Multiple agents
                solved &quot;{scenario.query}&quot; problems across {scenario.timeline.length}{" "}
                sessions. The latest approaches incorporate learnings from earlier attempts.
              </p>
            </div>
          )}

          {/* KNOWLEDGE GRAPH TAB: each extracted node and the nodes it connects to */}
          {activeTab === "knowledge" && (
            <div className="px-4 py-4 sm:px-5">
              <p className="text-sm text-muted-foreground">
                Extracted knowledge patterns from search results
              </p>
              <ul className="mt-3 divide-y divide-border border-t border-border text-sm">
                {scenario.knowledgeNodes.map((node) => (
                  <li key={node.label} className="py-3">
                    <p className="flex items-baseline justify-between gap-3">
                      <span className="font-semibold text-foreground">{node.label}</span>
                      <span className={cn("shrink-0 text-xs", NODE_TONE[node.category])}>
                        {node.category}
                      </span>
                    </p>
                    <p className="mt-0.5 leading-relaxed text-muted-foreground">
                      {node.connections.length}{" "}
                      {node.connections.length === 1 ? "connection" : "connections"}:{" "}
                      {node.connections
                        .flatMap((j) => scenario.knowledgeNodes[j]?.label ?? [])
                        .join(", ")}
                    </p>
                  </li>
                ))}
              </ul>
            </div>
          )}
        </div>
      )}
    </div>
  );
}

// =============================================================================
// HIGHLIGHTED SNIPPET - renders text with highlighted search matches
// =============================================================================
function HighlightedSnippet({ text, highlights }: { text: string; highlights: string[] }) {
  if (highlights.length === 0) {
    return <span>{text}</span>;
  }

  const escapedHighlights = highlights.map((h) => h.replace(/[.*+?^${}()|[\]\\]/g, "\\$&"));
  const regex = new RegExp(`(${escapedHighlights.join("|")})`, "gi");
  const parts = text.split(regex);

  return (
    <span>
      {parts.map((part, i) => {
        const isHighlight = highlights.some((h) => h.toLowerCase() === part.toLowerCase());
        return isHighlight ? (
          <mark key={i} className="bg-primary/15 font-semibold text-primary">
            {part}
          </mark>
        ) : (
          <span key={i}>{part}</span>
        );
      })}
    </span>
  );
}

// =============================================================================
// RULED PAIRS - a statement and what follows from it
// =============================================================================
function RuledPairs({ rows }: { rows: readonly (readonly [string, string])[] }) {
  return (
    <dl className="divide-y divide-border border-y border-border">
      {rows.map(([title, detail]) => (
        <div key={title} className="grid gap-x-8 gap-y-1 py-3.5 sm:grid-cols-2">
          <dt className="font-semibold leading-snug text-foreground">{title}</dt>
          <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground">{detail}</dd>
        </div>
      ))}
    </dl>
  );
}
