"use client";

import {
  Check,
  Copy,
  Download,
  Globe,
  GraduationCap,
  Grip,
  Loader2,
  Play,
  Search,
  Terminal,
  X,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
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

export function JfpLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Discover, copy, and export curated prompts for agentic coding with JeffreysPrompts.
      </GoalBanner>

      {/* Section 1: What Is JFP */}
      <Section title="What Is JFP?" icon={<GraduationCap className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>JFP (JeffreysPrompts.com CLI)</Highlight> gives you access to a curated library
          of battle-tested prompts for Claude, GPT, and other AI coding agents. Browse, copy, render,
          and export prompts as markdown. Skills are managed separately by its sibling CLI, jsm.
        </Paragraph>
        <Paragraph>
          The CLI and website share the same prompt library, so use whichever interface fits your
          workflow. Prompts are organized into bundles and workflows for complex use cases.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Search className="h-5 w-5" />}
              title="Browse"
              description="Explore curated prompt collection"
              gradient="from-amber-500/20 to-yellow-500/20"
            />
            <FeatureCard
              icon={<Copy className="h-5 w-5" />}
              title="Copy"
              description="Copy prompts to clipboard instantly"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<Download className="h-5 w-5" />}
              title="Export"
              description="Export prompts as markdown files (jfp export)"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Globe className="h-5 w-5" />}
              title="Web + CLI"
              description="Use browser or terminal"
              gradient="from-violet-500/20 to-purple-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Interactive Prompt Crafting Laboratory */}
      <Section title="Prompt Crafting Laboratory">
        <Paragraph>
          Explore how prompts evolve from vague to precise, build your own templates, and see
          quality scores in real time.
        </Paragraph>
        <div className="mt-6">
          <InteractivePromptGallery />
        </div>
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "jfp list", description: "List all available prompts" },
            { command: "jfp search <query>", description: "Search for prompts" },
            { command: "jfp show <id>", description: "View prompt details" },
            { command: "jfp copy <id>", description: "Copy prompt to clipboard" },
            {
              command: "jsm install <id>",
              description:
                "Install a jeffreys-skills.md skill (separate jsm CLI; subscription required)",
            },
            { command: "jsm list", description: "List installed skills (jsm)" },
          ]}
        />

        <TipBox variant="info">
          Visit{" "}
          <a href="https://jeffreysprompts.com" className="text-primary underline">
            jeffreysprompts.com
          </a>{" "}
          to browse prompts in a web UI.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Quick Start */}
      <Section title="Quick Start" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <CodeBlock
          code={`# Browse all prompts
jfp list

# Search for code review prompts
jfp search "code review"

# Copy a prompt to paste into your agent
jfp copy idea-wizard

# Skills are separate: install jsm (not in the default ACFS install),
# sign in with a jeffreys-skills.md subscription, then install the skill
curl -fsSL https://jeffreys-skills.md/install.sh | bash
jsm login --remote
jsm install idea-wizard

# Use the skill in Claude Code
/idea-wizard "build a REST API"`}
        />
      </Section>
    </div>
  );
}

// =============================================================================
// DATA TYPES & CONSTANTS
// =============================================================================

type PromptCategory =
  | "Bug Fix"
  | "Feature Add"
  | "Refactor"
  | "Test Writing"
  | "Code Review"
  | "Architecture";
type LabTab = "evolution" | "compare" | "builder" | "terminal";

interface QualityScores {
  clarity: number;
  specificity: number;
  context: number;
  constraints: number;
  examples: number;
}

interface PromptVersion {
  version: number;
  label: string;
  text: string;
  scores: QualityScores;
  highlights: string[];
}

interface PromptEvolution {
  id: string;
  category: PromptCategory;
  title: string;
  description: string;
  versions: [PromptVersion, PromptVersion, PromptVersion];
}

interface TemplateSectionData {
  id: string;
  label: string;
  text: string;
}

const TAB_CONFIG: { id: LabTab; label: string }[] = [
  { id: "evolution", label: "Prompt Evolution" },
  { id: "compare", label: "Vague vs Precise" },
  { id: "builder", label: "Template Builder" },
  { id: "terminal", label: "Agent Terminal" },
];

const PROMPT_EVOLUTIONS: PromptEvolution[] = [
  {
    id: "bugfix-auth",
    category: "Bug Fix",
    title: "Authentication Token Expiry Bug",
    description: "Watch a bug fix prompt evolve from vague to surgical precision",
    versions: [
      {
        version: 1,
        label: "Vague",
        text: "Fix the login bug. Users are getting logged out randomly.",
        scores: { clarity: 25, specificity: 15, context: 10, constraints: 5, examples: 0 },
        highlights: [],
      },
      {
        version: 2,
        label: "Better",
        text: "Fix the JWT token refresh bug in our Next.js app. Users get logged out after ~1 hour. The refresh token endpoint returns 401 sometimes. Check the token rotation logic in auth/middleware.ts.",
        scores: { clarity: 60, specificity: 55, context: 50, constraints: 30, examples: 20 },
        highlights: ["JWT token refresh", "Next.js", "~1 hour", "auth/middleware.ts"],
      },
      {
        version: 3,
        label: "Precise",
        text: 'Fix the JWT refresh token race condition in auth/middleware.ts.\n\nBug: When multiple API calls fire simultaneously after token expiry, each triggers a refresh. The second refresh fails because the first already rotated the token.\n\nContext:\n- Next.js 16 + NextAuth v5\n- Tokens expire after 1 hour\n- Refresh endpoint: /api/auth/refresh\n- See error logs: "TokenRotationError: refresh_token already used"\n\nConstraints:\n- Must not break existing sessions\n- Add mutex/queue for concurrent refresh attempts\n- Include retry logic with exponential backoff\n\nExpected: Single refresh per expiry cycle, queued requests wait for the fresh token.',
        scores: { clarity: 95, specificity: 90, context: 85, constraints: 90, examples: 80 },
        highlights: [
          "race condition",
          "auth/middleware.ts",
          "multiple API calls",
          "mutex/queue",
          "exponential backoff",
          "TokenRotationError",
        ],
      },
    ],
  },
  {
    id: "feature-search",
    category: "Feature Add",
    title: "Full-Text Search Implementation",
    description: "See a feature request prompt go from wishful to actionable",
    versions: [
      {
        version: 1,
        label: "Vague",
        text: "Add search to our app.",
        scores: { clarity: 20, specificity: 10, context: 5, constraints: 5, examples: 0 },
        highlights: [],
      },
      {
        version: 2,
        label: "Better",
        text: "Add full-text search for our blog posts. Should support fuzzy matching and highlighting. We use PostgreSQL and have about 10k posts. Show results in a dropdown as the user types.",
        scores: { clarity: 55, specificity: 50, context: 45, constraints: 35, examples: 25 },
        highlights: ["full-text search", "fuzzy matching", "PostgreSQL", "10k posts", "dropdown"],
      },
      {
        version: 3,
        label: "Precise",
        text: "Implement full-text search for blog posts using PostgreSQL tsvector.\n\nRequirements:\n- Search fields: title (weight A), body (weight B), tags (weight C)\n- Fuzzy matching via pg_trgm extension with similarity threshold 0.3\n- Debounced typeahead (300ms) with result dropdown (max 8 items)\n- Highlight matching terms with <mark> tags in results\n\nTech stack: Next.js 16 API routes, Prisma ORM, PostgreSQL 16\n\nPerformance:\n- Add GIN index on tsvector column\n- Response time < 100ms for 10k documents\n- Cache frequent queries with Redis (TTL: 5min)\n\nUI: Use existing SearchCombobox component from @/components/ui.\nReturn type: { id, title, excerpt (150 chars), highlights[], score }",
        scores: { clarity: 90, specificity: 95, context: 85, constraints: 85, examples: 90 },
        highlights: [
          "tsvector",
          "pg_trgm",
          "weight A/B/C",
          "GIN index",
          "< 100ms",
          "SearchCombobox",
          "Prisma ORM",
        ],
      },
    ],
  },
  {
    id: "refactor-state",
    category: "Refactor",
    title: "State Management Refactor",
    description: "Transform a refactoring request from hand-wavy to systematic",
    versions: [
      {
        version: 1,
        label: "Vague",
        text: "Clean up the state management, it is a mess.",
        scores: { clarity: 20, specificity: 10, context: 10, constraints: 5, examples: 0 },
        highlights: [],
      },
      {
        version: 2,
        label: "Better",
        text: "Refactor our React state management. We have too many useStates in the dashboard page. Move shared state to context or Zustand. The dashboard re-renders too often.",
        scores: { clarity: 50, specificity: 45, context: 40, constraints: 30, examples: 15 },
        highlights: ["React state", "useStates", "dashboard", "context or Zustand", "re-renders"],
      },
      {
        version: 3,
        label: "Precise",
        text: "Refactor dashboard state from 12 useState hooks to Zustand slices.\n\nCurrent problems:\n- app/dashboard/page.tsx has 12 useState hooks (lines 45-89)\n- Every filter change re-renders the entire chart grid (6 charts)\n- Network waterfall: 4 sequential fetches that could be parallel\n\nTarget architecture:\n- Create stores/dashboardStore.ts with slices: filters, charts, userPrefs\n- Use Zustand selectors for granular subscriptions\n- Wrap chart grid in React.memo with shallow equality\n- Parallelize data fetches with Promise.all in a single useEffect\n\nConstraints:\n- Preserve URL sync for filter state (?range=7d&metric=revenue)\n- Keep the existing DashboardFilter and ChartCard component APIs\n- No new dependencies beyond zustand (already installed)\n- Add unit tests for each store slice\n\nSuccess metric: Dashboard re-renders drop from 47 to < 10 per filter change (measure with React DevTools Profiler).",
        scores: { clarity: 95, specificity: 92, context: 90, constraints: 88, examples: 85 },
        highlights: [
          "12 useState hooks",
          "Zustand slices",
          "lines 45-89",
          "shallow equality",
          "Promise.all",
          "47 to < 10",
        ],
      },
    ],
  },
  {
    id: "test-api",
    category: "Test Writing",
    title: "API Integration Tests",
    description: "Level up test writing prompts from basic to comprehensive",
    versions: [
      {
        version: 1,
        label: "Vague",
        text: "Write tests for our API.",
        scores: { clarity: 15, specificity: 10, context: 5, constraints: 5, examples: 0 },
        highlights: [],
      },
      {
        version: 2,
        label: "Better",
        text: "Write integration tests for our REST API endpoints. Cover the user CRUD operations and authentication flow. Use Jest and Supertest. Test both success and error cases.",
        scores: { clarity: 55, specificity: 45, context: 40, constraints: 35, examples: 20 },
        highlights: ["integration tests", "REST API", "CRUD", "Jest and Supertest", "error cases"],
      },
      {
        version: 3,
        label: "Precise",
        text: "Write integration tests for the user management API endpoints.\n\nEndpoints to cover:\n- POST /api/users (create) - validate email, handle duplicates\n- GET /api/users/:id (read) - 200, 404, malformed ID\n- PATCH /api/users/:id (update) - partial updates, concurrent edits\n- DELETE /api/users/:id (delete) - cascade behavior, already deleted\n\nTest infrastructure:\n- Framework: Vitest + Supertest against test server\n- Database: Use testcontainers/postgresql for isolated DB per test suite\n- Auth: Generate test JWT tokens with helper in tests/fixtures/auth.ts\n- Seed data: Use factories from tests/factories/user.factory.ts\n\nEdge cases to cover:\n- SQL injection attempts in string fields\n- Unicode names and emoji\n- Payload > 1MB (should return 413)\n- Rate limiting: 100 req/min per IP\n- Concurrent PATCH to same resource (optimistic locking with version field)\n\nOutput format: Group by endpoint, use describe/it blocks.\nMinimum 40 test cases. Run in < 30 seconds with parallel execution.",
        scores: { clarity: 92, specificity: 95, context: 88, constraints: 90, examples: 92 },
        highlights: [
          "testcontainers/postgresql",
          "factories",
          "SQL injection",
          "optimistic locking",
          "40 test cases",
          "< 30 seconds",
        ],
      },
    ],
  },
  {
    id: "review-perf",
    category: "Code Review",
    title: "Performance-Focused Code Review",
    description: "Evolve a code review request from shallow to deep analysis",
    versions: [
      {
        version: 1,
        label: "Vague",
        text: "Review this code and tell me if there are any issues.",
        scores: { clarity: 20, specificity: 15, context: 5, constraints: 10, examples: 0 },
        highlights: [],
      },
      {
        version: 2,
        label: "Better",
        text: "Review the checkout flow code for performance issues. The page takes 3+ seconds to load. Focus on unnecessary re-renders, large bundle imports, and API call efficiency. Check components in app/checkout/.",
        scores: { clarity: 55, specificity: 50, context: 45, constraints: 40, examples: 20 },
        highlights: [
          "checkout flow",
          "3+ seconds",
          "re-renders",
          "bundle imports",
          "app/checkout/",
        ],
      },
      {
        version: 3,
        label: "Precise",
        text: 'Performance review of checkout flow (app/checkout/).\n\nSymptoms:\n- LCP: 3.2s (target: < 1.5s), FID: 180ms (target: < 100ms)\n- Bundle analysis shows checkout chunk is 420KB (should be < 150KB)\n- 7 sequential API calls in useEffect on mount\n\nReview checklist:\n1. Component splitting: identify code-split boundaries (lazy load payment form, address autocomplete)\n2. Re-render audit: find components missing React.memo or useMemo\n3. Import analysis: flag barrel imports (e.g., import from "lodash" vs "lodash/debounce")\n4. API optimization: which calls can be parallelized or deferred?\n5. Image optimization: any unoptimized images in checkout flow?\n6. Third-party scripts: Stripe.js loading strategy (defer vs async)\n\nOutput format:\n| File | Issue | Severity | Fix | Estimated Impact |\nProvide concrete code diffs for top 5 fixes.\nEstimate total LCP improvement for each fix.',
        scores: { clarity: 95, specificity: 93, context: 90, constraints: 85, examples: 88 },
        highlights: [
          "LCP: 3.2s",
          "420KB",
          "7 sequential API calls",
          "code-split boundaries",
          "barrel imports",
          "Stripe.js",
        ],
      },
    ],
  },
  {
    id: "arch-microservice",
    category: "Architecture",
    title: "Microservice Extraction",
    description: "See an architecture prompt mature from vague to production-ready",
    versions: [
      {
        version: 1,
        label: "Vague",
        text: "Help me break this monolith into microservices.",
        scores: { clarity: 20, specificity: 10, context: 10, constraints: 5, examples: 0 },
        highlights: [],
      },
      {
        version: 2,
        label: "Better",
        text: "Extract the notification system from our Node.js monolith into a standalone microservice. It handles email, SMS, and push notifications. Currently processes about 50k notifications per day. Use message queues for async delivery.",
        scores: { clarity: 55, specificity: 50, context: 50, constraints: 35, examples: 20 },
        highlights: [
          "notification system",
          "Node.js monolith",
          "email, SMS, push",
          "50k/day",
          "message queues",
        ],
      },
      {
        version: 3,
        label: "Precise",
        text: 'Extract notification service from monolith (src/services/notifications/).\n\nCurrent state:\n- 8 files, ~2400 lines in src/services/notifications/\n- Direct DB queries to users, preferences, templates tables\n- Called from 14 places across the codebase (see: grep -r "notificationService")\n- Processes 50k notifications/day (peak: 200/min during marketing campaigns)\n\nTarget architecture:\n- Standalone Node.js service with its own PostgreSQL schema\n- Event-driven: publish NotificationRequested events to RabbitMQ\n- Channels: email (SendGrid), SMS (Twilio), push (Firebase FCM)\n- Template engine: Handlebars with i18n support (12 locales)\n\nMigration plan:\n1. Strangler fig pattern: new service handles writes, monolith reads during transition\n2. Dual-write phase (2 weeks) with reconciliation job\n3. API contract: POST /api/v1/notifications/send with OpenAPI spec\n4. Circuit breaker for each channel (fallback: queue for retry)\n\nConstraints:\n- Zero downtime migration\n- Preserve delivery guarantees (at-least-once)\n- SLA: 99.9% delivery within 30 seconds\n- Budget: single t3.medium instance\n\nDeliverables: Architecture diagram, API spec, migration runbook, Terraform config.',
        scores: { clarity: 95, specificity: 95, context: 92, constraints: 90, examples: 85 },
        highlights: [
          "Strangler fig pattern",
          "dual-write",
          "circuit breaker",
          "at-least-once",
          "99.9%",
          "Terraform",
        ],
      },
    ],
  },
];

const TEMPLATE_SECTIONS: TemplateSectionData[] = [
  {
    id: "role",
    label: "Role",
    text: "You are a senior {{ROLE}} engineer with expertise in {{TECH_STACK}}.",
  },
  {
    id: "task",
    label: "Task",
    text: "{{ACTION}} the {{COMPONENT}} in {{FILE_PATH}}.",
  },
  {
    id: "context",
    label: "Context",
    text: "Current behavior: {{CURRENT}}.\nExpected behavior: {{EXPECTED}}.",
  },
  {
    id: "constraints",
    label: "Constraints",
    text: "- Must maintain backward compatibility\n- No new dependencies\n- Follow existing code style",
  },
  {
    id: "output",
    label: "Output Format",
    text: "Provide:\n1. Implementation with inline comments\n2. Unit tests\n3. Brief explanation of changes",
  },
  {
    id: "examples",
    label: "Examples",
    text: "Example input: {{EXAMPLE_INPUT}}\nExample output: {{EXAMPLE_OUTPUT}}",
  },
];

const VAGUE_VS_PRECISE: {
  vague: string;
  precise: string;
  category: PromptCategory;
  vagueResult: number;
  preciseResult: number;
}[] = [
  {
    category: "Bug Fix",
    vague: "Fix the crash",
    precise:
      "Fix the null pointer dereference in UserService.getProfile() when user.address is undefined (line 142)",
    vagueResult: 25,
    preciseResult: 92,
  },
  {
    category: "Feature Add",
    vague: "Add dark mode",
    precise:
      "Add dark mode toggle using next-themes with system preference detection, persisted to localStorage, applied via Tailwind dark: prefix",
    vagueResult: 35,
    preciseResult: 90,
  },
  {
    category: "Refactor",
    vague: "Make this cleaner",
    precise:
      "Extract the 3 repeated validation blocks (lines 45, 89, 134) into a shared validateInput() utility in lib/validation.ts",
    vagueResult: 20,
    preciseResult: 88,
  },
  {
    category: "Test Writing",
    vague: "Add some tests",
    precise:
      "Write Vitest unit tests for calculateDiscount() covering: percentage caps, negative values, expired coupons, and stacked discounts",
    vagueResult: 30,
    preciseResult: 95,
  },
  {
    category: "Code Review",
    vague: "Check for issues",
    precise:
      "Review for N+1 query patterns in the dashboard data loader, specifically the user.posts.comments chain in getDashboardData()",
    vagueResult: 22,
    preciseResult: 91,
  },
  {
    category: "Architecture",
    vague: "Design the backend",
    precise:
      "Design a CQRS event-sourced order service with separate read/write models, Kafka event bus, and PostgreSQL + Redis projections",
    vagueResult: 18,
    preciseResult: 93,
  },
];

const TERMINAL_LINES = [
  { type: "command" as const, text: '$ jfp search "code review performance"' },
  { type: "output" as const, text: 'Found 3 prompts matching "code review performance":' },
  { type: "output" as const, text: "" },
  {
    type: "result" as const,
    text: "  1. deep-performance-audit  Deep Performance Audit",
  },
  {
    type: "result" as const,
    text: "  2. peer-code-reviewer      Peer Code Reviewer",
  },
  {
    type: "result" as const,
    text: "  3. bug-hunter              The Bug Hunter",
  },
  { type: "output" as const, text: "" },
  { type: "command" as const, text: "$ jfp copy deep-performance-audit" },
  { type: "progress" as const, text: "Fetching prompt..." },
  { type: "progress" as const, text: "Copying to clipboard..." },
  { type: "success" as const, text: "Copied! Paste it into your agent session." },
  { type: "output" as const, text: "" },
  { type: "command" as const, text: "> [pasted prompt] Target: app/checkout/" },
  { type: "output" as const, text: "Analyzing checkout flow for performance issues..." },
  { type: "output" as const, text: "" },
  { type: "agent" as const, text: "I'll review app/checkout/ for performance issues." },
  { type: "agent" as const, text: "" },
  { type: "agent" as const, text: "Found 5 critical issues:" },
  { type: "agent" as const, text: "  1. Barrel import of lodash adds 72KB (use lodash/debounce)" },
  {
    type: "agent" as const,
    text: "  2. CartSummary missing React.memo - 23 unnecessary re-renders",
  },
  { type: "agent" as const, text: "  3. Stripe.js loaded synchronously blocking LCP by 1.2s" },
  { type: "agent" as const, text: "  4. 4 sequential API calls can be parallelized (save ~800ms)" },
  { type: "agent" as const, text: "  5. Unoptimized product images (avg 340KB, should be < 50KB)" },
  { type: "agent" as const, text: "" },
  { type: "agent" as const, text: "Estimated LCP improvement: 3.2s -> 1.3s" },
];

// =============================================================================
// RADAR CHART COMPONENT (SVG pentagon)
// =============================================================================

const RADAR_AXES: { key: keyof QualityScores; label: string }[] = [
  { key: "clarity", label: "Clarity" },
  { key: "specificity", label: "Specificity" },
  { key: "context", label: "Context" },
  { key: "constraints", label: "Constraints" },
  { key: "examples", label: "Examples" },
];

function RadarChart({ scores }: { scores: QualityScores }) {
  const cx = 100;
  const cy = 100;
  const maxR = 62;
  const levels = 4;

  function polarToXY(angleDeg: number, radius: number) {
    const rad = ((angleDeg - 90) * Math.PI) / 180;
    return { x: cx + radius * Math.cos(rad), y: cy + radius * Math.sin(rad) };
  }

  const angleStep = 360 / 5;

  const gridPolygons = Array.from({ length: levels }, (_, i) => {
    const r = (maxR / levels) * (i + 1);
    const pts = Array.from({ length: 5 }, (__, j) => {
      const p = polarToXY(j * angleStep, r);
      return `${p.x},${p.y}`;
    }).join(" ");
    return pts;
  });

  const dataPoints = RADAR_AXES.map((axis, i) => {
    const val = scores[axis.key] / 100;
    const r = val * maxR;
    return polarToXY(i * angleStep, r);
  });
  const dataPath = dataPoints.map((p) => `${p.x},${p.y}`).join(" ");

  const labelPositions = RADAR_AXES.map((axis, i) => {
    // The two side labels start beyond their corner, so they never cover it.
    const side = i === 1 || i === 4;
    const p = polarToXY(i * angleStep, maxR + (side ? 8 : 16));
    const anchor: "start" | "middle" | "end" = i === 1 ? "start" : i === 4 ? "end" : "middle";
    return { ...p, label: axis.label, anchor };
  });

  return (
    <DiagramScroller label="Prompt quality radar" minWidth={256}>
    <div className="flex items-center justify-center">
      <svg viewBox="-26 12 256 164" className="h-auto w-full max-w-[16.5rem]">
        {/* Grid */}
        {gridPolygons.map((pts, i) => (
          <polygon
            key={i}
            points={pts}
            fill="none"
            stroke="var(--border)"
            strokeWidth="1"
          />
        ))}
        {/* Axis lines */}
        {Array.from({ length: 5 }, (_, i) => {
          const p = polarToXY(i * angleStep, maxR);
          return (
            <line
              key={i}
              x1={cx}
              y1={cy}
              x2={p.x}
              y2={p.y}
              stroke="var(--border)"
              strokeWidth="1"
            />
          );
        })}
        {/* Data polygon */}
        <polygon
          points={dataPath}
          fill="var(--primary)"
          fillOpacity="0.15"
          stroke="var(--primary)"
          strokeWidth="1.5"
        />
        {/* Data points */}
        {dataPoints.map((p, i) => (
          <circle key={i} cx={p.x} cy={p.y} r="3" fill="var(--primary)" />
        ))}
        {/* Labels */}
        {labelPositions.map((lp, i) => (
          <text
            key={i}
            x={lp.x}
            y={lp.y}
            textAnchor={lp.anchor}
            dominantBaseline="middle"
            className="fill-muted-foreground text-xs font-medium"
          >
            {lp.label}
          </text>
        ))}
      </svg>
    </div>
    </DiagramScroller>
  );
}

// =============================================================================
// QUALITY SCORE BAR
// =============================================================================

function QualityBar({
  label,
  value,
  display = `${value}%`,
}: {
  label: string;
  value: number;
  display?: string;
}) {
  return (
    <div>
      <p className="flex justify-between gap-2 text-xs text-muted-foreground">
        {label}
        <span
          className={cn(
            "font-mono",
            value >= 80 ? "text-green" : value >= 50 ? "text-amber" : "text-destructive",
          )}
        >
          {display}
        </span>
      </p>
      <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-muted">
        <div
          className={cn(
            "h-full transition-[width] duration-300",
            value >= 80 ? "bg-green" : value >= 50 ? "bg-amber" : "bg-destructive",
          )}
          style={{ width: `${value}%` }}
        />
      </div>
    </div>
  );
}

function CategoryPicker({
  categories,
  selected,
  onSelect,
}: {
  categories: PromptCategory[];
  selected: number;
  onSelect: (index: number) => void;
}) {
  return (
    <div className="grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
      {categories.map((category, i) => (
        <button
          key={category}
          type="button"
          aria-pressed={selected === i}
          onClick={() => onSelect(i)}
          className={cn(
            "min-h-11 rounded-md border px-3 text-sm font-medium transition-colors",
            selected === i
              ? "border-primary text-primary"
              : "border-border text-muted-foreground hover:text-foreground",
          )}
        >
          {category}
        </button>
      ))}
    </div>
  );
}

// =============================================================================
// PROMPT EVOLUTION TAB
// =============================================================================

function PromptEvolutionTab() {
  const [selectedIdx, setSelectedIdx] = useState(0);
  const [activeVersion, setActiveVersion] = useState(0);
  const evo = PROMPT_EVOLUTIONS[selectedIdx];
  const version = evo.versions[activeVersion];

  function highlightText(text: string, highlights: string[]) {
    const parts: React.ReactNode[] = [];
    let remaining = text;

    for (const hl of highlights) {
      const idx = remaining.toLowerCase().indexOf(hl.toLowerCase());
      if (idx === -1) continue;
      parts.push(
        remaining.slice(0, idx),
        <span key={hl} className="text-primary">
          {remaining.slice(idx, idx + hl.length)}
        </span>,
      );
      remaining = remaining.slice(idx + hl.length);
    }
    return (
      <>
        {parts}
        {remaining}
      </>
    );
  }

  const overallScore = Math.round(
    (version.scores.clarity +
      version.scores.specificity +
      version.scores.context +
      version.scores.constraints +
      version.scores.examples) /
      5,
  );

  return (
    <>
      <div className="p-4 sm:p-5">
        <CategoryPicker
          categories={PROMPT_EVOLUTIONS.map((pe) => pe.category)}
          selected={selectedIdx}
          onSelect={(i) => {
            setSelectedIdx(i);
            setActiveVersion(0);
          }}
        />
        <h4 className="mt-5 font-semibold text-foreground">{evo.title}</h4>
        <p className="mt-0.5 text-sm text-muted-foreground">{evo.description}</p>
      </div>

      <div className="flex gap-6 border-y border-border px-4 sm:px-5">
        {evo.versions.map((v, vi) => (
          <button
            key={v.version}
            type="button"
            aria-pressed={activeVersion === vi}
            onClick={() => setActiveVersion(vi)}
            className={cn(
              "-mb-px min-h-11 border-b-2 text-sm font-medium transition-colors focus-visible:-outline-offset-2",
              activeVersion === vi
                ? "border-primary text-primary"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            <span className="font-mono">v{v.version}</span> {v.label}
          </button>
        ))}
      </div>

      <div className="grid max-md:divide-y max-md:divide-border md:grid-cols-[minmax(0,1fr)_19rem] md:divide-x md:divide-border">
        <div className="min-w-0 bg-background p-4 sm:p-5">
          <p className="mb-3 flex justify-between gap-3 text-xs text-muted-foreground">
            Version {version.version} - {version.label}
            <span
              className={cn(
                "font-mono",
                overallScore >= 80
                  ? "text-green"
                  : overallScore >= 45
                    ? "text-amber"
                    : "text-destructive",
              )}
            >
              {overallScore}/100
            </span>
          </p>
          <p className="whitespace-pre-wrap break-words font-mono text-xs leading-relaxed text-foreground">
            {highlightText(version.text, version.highlights)}
          </p>
        </div>

        <div className="min-w-0 p-4 sm:p-5">
          <p className="mb-3 text-sm font-semibold text-foreground">Quality Radar</p>
          <RadarChart scores={version.scores} />
          <div className="mt-4 space-y-3">
            {RADAR_AXES.map((axis) => (
              <QualityBar key={axis.key} label={axis.label} value={version.scores[axis.key]} />
            ))}
          </div>
        </div>
      </div>
    </>
  );
}

// =============================================================================
// VAGUE VS PRECISE COMPARISON TAB
// =============================================================================

function VagueVsPreciseTab() {
  const [selectedIdx, setSelectedIdx] = useState(0);
  const item = VAGUE_VS_PRECISE[selectedIdx];

  const sides = [
    {
      title: "Vague Prompt",
      text: item.vague,
      result: item.vagueResult,
      notes: ["Ambiguous scope", "No context", "Missing constraints"],
      Icon: X,
      iconClass: "text-destructive",
    },
    {
      title: "Precise Prompt",
      text: item.precise,
      result: item.preciseResult,
      notes: ["Specific location", "Clear context", "Defined output"],
      Icon: Check,
      iconClass: "text-green",
    },
  ];

  return (
    <>
      <div className="p-4 sm:p-5">
        <CategoryPicker
          categories={VAGUE_VS_PRECISE.map((vp) => vp.category)}
          selected={selectedIdx}
          onSelect={setSelectedIdx}
        />
      </div>

      <div className="grid border-t border-border max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
        {sides.map((side) => (
          <div key={side.title} className="flex min-w-0 flex-col p-4 sm:p-5">
            <h4 className="mb-2 font-semibold text-foreground">{side.title}</h4>
            <p className="mb-5 font-mono text-xs leading-relaxed text-foreground md:min-h-20">
              {side.text}
            </p>
            <QualityBar label="Agent Result Quality" value={side.result} />
            <ul className="mt-4 space-y-1.5 text-sm text-muted-foreground">
              {side.notes.map((note) => (
                <li key={note} className="flex items-center gap-2">
                  <side.Icon className={cn("h-4 w-4 shrink-0", side.iconClass)} />
                  {note}
                </li>
              ))}
            </ul>
          </div>
        ))}
      </div>

      <p className="flex justify-between gap-3 border-t border-border p-4 text-sm text-muted-foreground sm:px-5">
        Quality Improvement:
        <span className="font-mono font-semibold text-green">
          +{item.preciseResult - item.vagueResult}%
        </span>
      </p>
    </>
  );
}

// =============================================================================
// TEMPLATE BUILDER TAB
// =============================================================================

function TemplateBuilderTab() {
  const [enabledSections, setEnabledSections] = useState<Set<string>>(
    () => new Set(["role", "task", "context"]),
  );
  const [sectionOrder, setSectionOrder] = useState<string[]>(() =>
    TEMPLATE_SECTIONS.map((s) => s.id),
  );
  const [draggedId, setDraggedId] = useState<string | null>(null);
  const dragOverRef = useRef<string | null>(null);

  const toggleSection = useCallback((id: string) => {
    setEnabledSections((prev) => {
      const next = new Set(prev);
      if (next.has(id)) {
        next.delete(id);
      } else {
        next.add(id);
      }
      return next;
    });
  }, []);

  const handleDragStart = useCallback((id: string) => {
    setDraggedId(id);
  }, []);

  const handleDragOver = useCallback((e: React.DragEvent, overId: string) => {
    e.preventDefault();
    dragOverRef.current = overId;
  }, []);

  const handleDrop = useCallback(() => {
    if (draggedId && dragOverRef.current && draggedId !== dragOverRef.current) {
      setSectionOrder((prev) => {
        const arr = [...prev];
        const fromIdx = arr.indexOf(draggedId);
        const toIdx = arr.indexOf(dragOverRef.current!);
        if (fromIdx === -1 || toIdx === -1) return prev;
        arr.splice(fromIdx, 1);
        arr.splice(toIdx, 0, draggedId);
        return arr;
      });
    }
    setDraggedId(null);
    dragOverRef.current = null;
  }, [draggedId]);

  const handleDragEnd = useCallback(() => {
    setDraggedId(null);
    dragOverRef.current = null;
  }, []);

  const builtPrompt = useMemo(() => {
    return sectionOrder
      .filter((id) => enabledSections.has(id))
      .map((id) => {
        const section = TEMPLATE_SECTIONS.find((s) => s.id === id);
        if (!section) return "";
        return `[${section.label.toUpperCase()}]\n${section.text}`;
      })
      .join("\n\n");
  }, [enabledSections, sectionOrder]);

  const qualityScore = useMemo(() => {
    let score = 0;
    if (enabledSections.has("role")) score += 15;
    if (enabledSections.has("task")) score += 25;
    if (enabledSections.has("context")) score += 25;
    if (enabledSections.has("constraints")) score += 15;
    if (enabledSections.has("output")) score += 10;
    if (enabledSections.has("examples")) score += 10;
    return score;
  }, [enabledSections]);

  return (
    <>
      <p className="p-4 text-sm text-muted-foreground sm:p-5">
        Drag to reorder sections. Toggle to include or exclude. Watch the assembled prompt and
        quality score update in real time.
      </p>

      <div className="grid border-t border-border max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
        {/* Section toggles - drag and drop */}
        <div className="min-w-0 p-4 sm:p-5">
          <h4 className="mb-2 font-semibold text-foreground">Template Sections</h4>
          <ul className="divide-y divide-border border-y border-border">
            {sectionOrder.map((sectionId) => {
              const section = TEMPLATE_SECTIONS.find((s) => s.id === sectionId);
              if (!section) return null;
              const isEnabled = enabledSections.has(section.id);

              return (
                <li
                  key={section.id}
                  draggable
                  onDragStart={() => handleDragStart(section.id)}
                  onDragOver={(e) => handleDragOver(e, section.id)}
                  onDrop={handleDrop}
                  onDragEnd={handleDragEnd}
                  className={cn(
                    "flex cursor-grab items-center gap-3 active:cursor-grabbing",
                    draggedId === section.id && "bg-muted",
                  )}
                >
                  <button
                    type="button"
                    aria-pressed={isEnabled}
                    onClick={() => toggleSection(section.id)}
                    className="flex min-h-14 min-w-0 flex-1 items-center gap-3 text-left"
                  >
                    <span
                      className={cn(
                        "flex h-4 w-4 shrink-0 items-center justify-center rounded border",
                        isEnabled
                          ? "border-primary bg-primary text-primary-foreground"
                          : "border-muted-foreground",
                      )}
                    >
                      {isEnabled && <Check className="h-3 w-3" />}
                    </span>
                    <span className="min-w-0">
                      <span
                        className={cn(
                          "block text-sm font-medium",
                          isEnabled ? "text-foreground" : "text-muted-foreground",
                        )}
                      >
                        {section.label}
                      </span>
                      <span className="block truncate font-mono text-xs text-muted-foreground">
                        {section.text.split("\n")[0]}
                      </span>
                    </span>
                  </button>
                  <Grip className="h-4 w-4 shrink-0 text-muted-foreground" aria-hidden="true" />
                </li>
              );
            })}
          </ul>
          <div className="mt-2 flex flex-wrap items-center gap-x-4 text-sm">
            <span className="mr-auto text-muted-foreground">
              {enabledSections.size} of {TEMPLATE_SECTIONS.length} sections active
            </span>
            {enabledSections.size < TEMPLATE_SECTIONS.length && (
              <button
                type="button"
                onClick={() => setEnabledSections(new Set(TEMPLATE_SECTIONS.map((s) => s.id)))}
                className="min-h-11 font-medium text-primary underline-offset-4 hover:underline"
              >
                Enable all
              </button>
            )}
            {enabledSections.size > 0 && (
              <button
                type="button"
                onClick={() => setEnabledSections(new Set())}
                className="min-h-11 font-medium text-muted-foreground transition-colors hover:text-foreground"
              >
                Clear all
              </button>
            )}
          </div>
        </div>

        {/* Assembled prompt preview */}
        <div className="flex min-w-0 flex-col p-4 sm:p-5">
          <h4 className="mb-3 font-semibold text-foreground">Assembled Prompt</h4>
          <QualityBar label="Quality:" value={qualityScore} display={`${qualityScore}/100`} />
          <pre
            tabIndex={0}
            role="region"
            aria-label="Assembled prompt"
            className="mt-4 h-80 overflow-y-auto whitespace-pre-wrap break-words rounded-md border border-border bg-background p-3 font-mono text-xs leading-relaxed text-foreground md:h-0 md:min-h-80 md:flex-1"
          >
            {builtPrompt || "Enable sections to build your prompt template..."}
          </pre>
        </div>
      </div>
    </>
  );
}

// =============================================================================
// AGENT TERMINAL TAB
// =============================================================================

function AgentTerminalTab() {
  const [visibleLines, setVisibleLines] = useState(0);
  const [isRunning, setIsRunning] = useState(false);
  const terminalRef = useRef<HTMLDivElement>(null);
  const timerRef = useRef<ReturnType<typeof setTimeout> | null>(null);

  const startSimulation = useCallback(() => {
    setVisibleLines(0);
    setIsRunning(true);
  }, []);

  useEffect(() => {
    if (!isRunning) return;

    if (visibleLines >= TERMINAL_LINES.length) return;

    const line = TERMINAL_LINES[visibleLines];
    const delay =
      line?.type === "command"
        ? 600
        : line?.type === "progress"
          ? 800
          : line?.type === "agent"
            ? 300
            : 150;

    timerRef.current = setTimeout(() => {
      setVisibleLines((prev) => prev + 1);
    }, delay);

    return () => {
      if (timerRef.current) clearTimeout(timerRef.current);
    };
  }, [isRunning, visibleLines]);

  // Stop running when all lines shown
  useEffect(() => {
    if (isRunning && visibleLines >= TERMINAL_LINES.length) {
      setTimeout(() => setIsRunning(false), 0);
    }
  }, [isRunning, visibleLines]);

  useEffect(() => {
    if (terminalRef.current) {
      terminalRef.current.scrollTop = terminalRef.current.scrollHeight;
    }
  }, [visibleLines]);

  function getLineStyle(type: string) {
    switch (type) {
      case "command":
      case "agent":
        return "text-foreground";
      case "result":
        return "text-primary";
      case "success":
        return "text-green";
      default:
        return "text-muted-foreground";
    }
  }

  return (
    <>
      <div className="flex flex-wrap items-center justify-between gap-3 p-4 sm:p-5">
        <p className="text-sm text-muted-foreground">
          Watch a prompt being searched, copied, and run in an agent terminal.
        </p>
        <button
          type="button"
          onClick={startSimulation}
          disabled={isRunning}
          className="flex min-h-11 items-center gap-2 rounded-md bg-primary px-4 text-sm font-semibold text-primary-foreground transition-colors hover:bg-primary/90 disabled:cursor-not-allowed disabled:opacity-50"
        >
          {isRunning ? (
            <>
              <Loader2 className="h-4 w-4 motion-safe:animate-spin" />
              Running...
            </>
          ) : (
            <>
              <Play className="h-4 w-4" />
              {visibleLines > 0 ? "Replay" : "Run Demo"}
            </>
          )}
        </button>
      </div>

      <div
        ref={terminalRef}
        tabIndex={0}
        role="region"
        aria-label="agent-terminal -- jfp"
        className="h-[27rem] overflow-y-auto border-y border-border bg-background px-4 py-3 font-mono text-xs leading-relaxed focus-visible:-outline-offset-2 sm:px-5"
      >
        {visibleLines === 0 && !isRunning && (
          <p className="text-muted-foreground">
            Click &quot;Run Demo&quot; to start the simulation
          </p>
        )}
        {TERMINAL_LINES.slice(0, visibleLines).map((line, i) => (
          <p key={i} className={cn("whitespace-pre-wrap", getLineStyle(line.type))}>
            {line.text || "\u00A0"}
          </p>
        ))}
        {isRunning && <span className="inline-block h-3.5 w-2 bg-primary" />}
      </div>

      <p className="flex justify-between gap-3 px-4 py-3 font-mono text-xs text-muted-foreground sm:px-5">
        <span>
          Lines: {visibleLines}/{TERMINAL_LINES.length}
        </span>
        <span className={cn(isRunning && "text-primary")}>
          {isRunning ? "Executing" : visibleLines > 0 ? "Complete" : "Ready"}
        </span>
      </p>
    </>
  );
}

// =============================================================================
// MAIN INTERACTIVE PROMPT GALLERY (LABORATORY)
// =============================================================================

function InteractivePromptGallery() {
  const [activeTab, setActiveTab] = useState<LabTab>("evolution");

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="p-4 sm:p-5">
        <h3 className="font-semibold text-foreground">Prompt Crafting Lab</h3>
        <p className="mt-1 text-sm text-muted-foreground">
          Explore, compare, build, and test prompts
        </p>
      </div>

      <div className="grid grid-cols-2 border-y border-border px-4 sm:flex sm:gap-6 sm:px-5">
        {TAB_CONFIG.map((tab) => (
          <button
            key={tab.id}
            type="button"
            aria-pressed={activeTab === tab.id}
            onClick={() => setActiveTab(tab.id)}
            className={cn(
              "min-h-11 text-left text-sm font-medium transition-colors focus-visible:-outline-offset-2 sm:-mb-px sm:border-b-2",
              activeTab === tab.id
                ? "text-primary sm:border-primary"
                : "text-muted-foreground hover:text-foreground sm:border-transparent",
            )}
          >
            {tab.label}
          </button>
        ))}
      </div>

      {activeTab === "evolution" && <PromptEvolutionTab />}
      {activeTab === "compare" && <VagueVsPreciseTab />}
      {activeTab === "builder" && <TemplateBuilderTab />}
      {activeTab === "terminal" && <AgentTerminalTab />}
    </div>
  );
}
