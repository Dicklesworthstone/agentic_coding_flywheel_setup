"use client";

import {
  AlertTriangle,
  Brain,
  Check,
  FileText,
  MessageSquare,
  Pause,
  Play,
  RefreshCw,
  Terminal,
  X,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { useInView, useReducedMotion } from "@/components/motion";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function AprLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Master AI-powered plan revision with Automated Plan Reviser Pro.</GoalBanner>

      {/* Section 1: What Is APR */}
      <Section title="What Is APR?" icon={<RefreshCw className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>APR (Automated Plan Reviser Pro)</Highlight> automates iterative specification
          refinement using extended AI reasoning. Instead of manually running 15-20 review rounds,
          APR orchestrates the process automatically.
        </Paragraph>
        <Paragraph>
          Early rounds fix architectural issues, middle rounds refine structure, later rounds polish
          abstractions. The process resembles numerical optimization settling into a minimum.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Brain className="h-5 w-5" />}
              title="AI-Powered"
              description="Uses advanced LLMs to refine plans"
              gradient="from-teal-500/20 to-cyan-500/20"
            />
            <FeatureCard
              icon={<FileText className="h-5 w-5" />}
              title="Markdown Support"
              description="Works with your existing plan files"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<RefreshCw className="h-5 w-5" />}
              title="Iterative"
              description="Refine plans through multiple passes"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Zap className="h-5 w-5" />}
              title="Background Runs"
              description="10-60 minute deep-reasoning rounds run in the background"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Interactive Refinement Loop Visualization */}
      <Section title="The Refinement Cycle" icon={<RefreshCw className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          Watch how APR iteratively improves a specification through multiple passes. Each cycle
          tightens the quality until the plan converges on a polished result.
        </Paragraph>
        <div className="mt-8">
          <InteractiveRefinementLoop />
        </div>
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            {
              command: "apr setup",
              description: "Configure a workflow (README, spec, and implementation docs) once",
            },
            {
              command: "apr run 1",
              description: "Run revision round 1 against the configured workflow",
            },
            {
              command: "apr run 2 --include-impl",
              description: "Next round, bundling the implementation doc",
            },
            { command: "apr diff 2 1", description: "Compare two round outputs" },
            {
              command: "apr integrate 2 -o prompt.md",
              description: "Write the Claude Code integration prompt to a file",
            },
            { command: "apr stats", description: "Round analytics and convergence signals" },
            { command: "apr --help", description: "Show all options" },
          ]}
        />

        <TipBox>
          Use APR after Claude Code generates an initial plan to get a more thorough version.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Typical Workflow */}
      <Section title="Typical Workflow" icon={<Play className="h-5 w-5" />} delay={0.3}>
        <CodeBlock
          code={`# 1. Generate initial plan with Claude Code
# (Claude creates plan.md)

# 2. Point APR at it once (interactive wizard: README, spec, implementation docs)
apr setup

# 3. Run revision rounds until the diff between rounds gets small
apr run 1
apr run 2 --include-impl
apr diff 2 1
apr stats

# 4. Review the latest round's output
apr show 2

# 5. Feed back to Claude Code for implementation
apr integrate 2 --copy`}
        />
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE REFINEMENT LOOP - Autonomous refinement engine visualization
// =============================================================================

// --- Types ---

interface ReviewCheck {
  category: string;
  label: string;
  status: "pass" | "fail" | "warn";
  detail: string;
}

interface ReviewerComment {
  line: number;
  author: string;
  text: string;
  type: "suggestion" | "issue" | "praise";
}

interface PlanLine {
  text: string;
  status: "unchanged" | "added" | "removed" | "modified";
}

interface IterationData {
  id: number;
  title: string;
  subtitle: string;
  quality: number;
  planLines: PlanLine[];
  checks: ReviewCheck[];
  comments: ReviewerComment[];
  terminalLines: string[];
  changeSummary: string;
}

// --- Data ---

const ITERATION_DATA: IterationData[] = [
  {
    id: 1,
    title: "Initial Draft",
    subtitle: "Raw specification from LLM",
    quality: 28,
    planLines: [
      { text: "# Auth Service Plan", status: "unchanged" },
      { text: "", status: "unchanged" },
      { text: "## Overview", status: "unchanged" },
      { text: "Build a login and signup system.", status: "unchanged" },
      { text: "", status: "unchanged" },
      { text: "## Features", status: "unchanged" },
      { text: "- Add login", status: "unchanged" },
      { text: "- Add signup", status: "unchanged" },
      { text: "- Handle tokens", status: "unchanged" },
      { text: "- Basic error handling", status: "unchanged" },
      { text: "", status: "unchanged" },
      { text: "## Database", status: "unchanged" },
      { text: "- Store users somewhere", status: "unchanged" },
    ],
    checks: [
      {
        category: "architecture",
        label: "API endpoints defined",
        status: "fail",
        detail: "No endpoints specified",
      },
      {
        category: "architecture",
        label: "Data models present",
        status: "fail",
        detail: "No schema definitions",
      },
      {
        category: "security",
        label: "Auth strategy defined",
        status: "fail",
        detail: "No token strategy",
      },
      { category: "security", label: "Input validation", status: "fail", detail: "Not addressed" },
      { category: "performance", label: "Rate limiting", status: "fail", detail: "Not mentioned" },
      {
        category: "edge-cases",
        label: "Error handling",
        status: "warn",
        detail: 'Only "basic" mentioned',
      },
    ],
    comments: [
      {
        line: 3,
        author: "Architecture Review",
        text: "Too vague -- needs concrete endpoints, methods, request/response shapes.",
        type: "issue",
      },
      {
        line: 8,
        author: "Security Audit",
        text: '"Handle tokens" is underspecified. Define token type, expiry, rotation strategy.',
        type: "issue",
      },
      {
        line: 12,
        author: "Architecture Review",
        text: '"Store users somewhere" needs a schema with fields and constraints.',
        type: "issue",
      },
    ],
    terminalLines: [
      "$ apr run 1",
      "Loading plan.md (13 lines)...",
      "Running architecture review...",
      "[FAIL] 5 critical issues found",
      "[WARN] 1 concern flagged",
      "Generating revision...",
    ],
    changeSummary: "Initial draft loaded. Major gaps in all categories.",
  },
  {
    id: 2,
    title: "Architecture Review",
    subtitle: "Endpoints, data models, structure",
    quality: 45,
    planLines: [
      { text: "# Auth Service Plan", status: "unchanged" },
      { text: "", status: "unchanged" },
      { text: "## Overview", status: "unchanged" },
      { text: "JWT-based authentication service with REST API.", status: "modified" },
      { text: "", status: "unchanged" },
      { text: "## API Endpoints", status: "modified" },
      { text: "- POST /auth/login {email, password}", status: "added" },
      { text: "- POST /auth/signup {email, password, name}", status: "added" },
      { text: "- POST /auth/refresh {refreshToken}", status: "added" },
      { text: "- Handle tokens", status: "removed" },
      { text: "", status: "unchanged" },
      { text: "## Token Strategy", status: "added" },
      { text: "- Access token: JWT, 15min expiry", status: "added" },
      { text: "- Refresh token: opaque, 7d expiry", status: "added" },
      { text: "", status: "unchanged" },
      { text: "## Database", status: "unchanged" },
      { text: "- Users table with email, hashed password, name", status: "modified" },
      { text: "- Basic error handling", status: "removed" },
    ],
    checks: [
      {
        category: "architecture",
        label: "API endpoints defined",
        status: "pass",
        detail: "3 endpoints specified",
      },
      {
        category: "architecture",
        label: "Data models present",
        status: "warn",
        detail: "Partial schema only",
      },
      {
        category: "security",
        label: "Auth strategy defined",
        status: "pass",
        detail: "JWT + refresh token",
      },
      {
        category: "security",
        label: "Input validation",
        status: "fail",
        detail: "No validation rules",
      },
      { category: "performance", label: "Rate limiting", status: "fail", detail: "Not addressed" },
      {
        category: "edge-cases",
        label: "Error handling",
        status: "fail",
        detail: "Removed, not replaced",
      },
    ],
    comments: [
      {
        line: 6,
        author: "Architecture Review",
        text: "Good. Now add response shapes for each endpoint.",
        type: "suggestion",
      },
      {
        line: 13,
        author: "Security Audit",
        text: "Specify signing algorithm (RS256 vs HS256) and key rotation.",
        type: "suggestion",
      },
      {
        line: 16,
        author: "Architecture Review",
        text: "Add full column definitions, types, and constraints.",
        type: "issue",
      },
    ],
    terminalLines: [
      "$ apr run 2",
      "Applying architecture review fixes...",
      "[PASS] Endpoints now defined",
      "[PASS] Token strategy added",
      "[FAIL] 2 issues remain",
      "Quality: 28% -> 45% (+17)",
    ],
    changeSummary: "Added endpoints, token strategy. Data models still incomplete.",
  },
  {
    id: 3,
    title: "Edge Case Analysis",
    subtitle: "Error handling, validation, boundaries",
    quality: 62,
    planLines: [
      { text: "# Auth Service Plan", status: "unchanged" },
      { text: "", status: "unchanged" },
      { text: "## Overview", status: "unchanged" },
      { text: "JWT-based authentication service with REST API.", status: "unchanged" },
      { text: "", status: "unchanged" },
      { text: "## API Endpoints", status: "unchanged" },
      { text: "- POST /auth/login {email, password} -> {access, refresh}", status: "modified" },
      {
        text: "- POST /auth/signup {email, password, name} -> {access, refresh}",
        status: "modified",
      },
      { text: "- POST /auth/refresh {refreshToken} -> {access}", status: "modified" },
      { text: "", status: "unchanged" },
      { text: "## Validation Rules", status: "added" },
      { text: "- email: valid format, max 255 chars", status: "added" },
      { text: "- password: min 8 chars, 1 uppercase, 1 number", status: "added" },
      { text: "- name: 1-100 chars, trimmed", status: "added" },
      { text: "", status: "unchanged" },
      { text: "## Error Responses", status: "added" },
      { text: "- 400: Malformed request body", status: "added" },
      { text: "- 401: Invalid credentials (generic msg)", status: "added" },
      { text: "- 409: Email already registered", status: "added" },
      { text: "- 422: Validation errors array", status: "added" },
      { text: "- 429: Rate limit exceeded", status: "added" },
      { text: "", status: "unchanged" },
      { text: "## Token Strategy", status: "unchanged" },
      { text: "- Access token: JWT, 15min expiry", status: "unchanged" },
      { text: "- Refresh token: opaque, 7d expiry", status: "unchanged" },
    ],
    checks: [
      {
        category: "architecture",
        label: "API endpoints defined",
        status: "pass",
        detail: "Response shapes added",
      },
      {
        category: "architecture",
        label: "Data models present",
        status: "warn",
        detail: "Schema still needs types",
      },
      {
        category: "security",
        label: "Auth strategy defined",
        status: "pass",
        detail: "JWT + refresh token",
      },
      {
        category: "security",
        label: "Input validation",
        status: "pass",
        detail: "Rules defined per field",
      },
      {
        category: "performance",
        label: "Rate limiting",
        status: "warn",
        detail: "Mentioned in errors but no config",
      },
      {
        category: "edge-cases",
        label: "Error handling",
        status: "pass",
        detail: "5 error codes documented",
      },
    ],
    comments: [
      {
        line: 12,
        author: "Edge Case Analyzer",
        text: "Good validation. Consider adding password deny-list (common passwords).",
        type: "suggestion",
      },
      {
        line: 20,
        author: "Edge Case Analyzer",
        text: "Rate limit error defined but no rate limit configuration section.",
        type: "issue",
      },
      {
        line: 6,
        author: "Architecture Review",
        text: "Endpoint shapes look solid now.",
        type: "praise",
      },
    ],
    terminalLines: [
      "$ apr run 3",
      "Running edge case analysis...",
      "[PASS] Input validation rules added",
      "[PASS] Error responses documented",
      "[WARN] Rate limit config missing",
      "Quality: 45% -> 62% (+17)",
    ],
    changeSummary: "Added validation rules, error responses. Rate limiting needs config.",
  },
  {
    id: 4,
    title: "Performance Optimization",
    subtitle: "Rate limits, caching, indexing",
    quality: 78,
    planLines: [
      { text: "# Auth Service Plan", status: "unchanged" },
      { text: "", status: "unchanged" },
      { text: "## Overview", status: "unchanged" },
      { text: "JWT-based authentication service with REST API.", status: "unchanged" },
      { text: "", status: "unchanged" },
      { text: "## API Endpoints", status: "unchanged" },
      {
        text: "| Method | Path           | Body                    | Response          |",
        status: "modified",
      },
      {
        text: "|--------|----------------|-------------------------|-------------------|",
        status: "added",
      },
      {
        text: "| POST   | /auth/login    | {email, password}       | {access, refresh} |",
        status: "modified",
      },
      {
        text: "| POST   | /auth/signup   | {email, password, name} | {access, refresh} |",
        status: "modified",
      },
      {
        text: "| POST   | /auth/refresh  | {refreshToken}          | {access}          |",
        status: "modified",
      },
      {
        text: "| POST   | /auth/logout   | {refreshToken}          | 204 No Content    |",
        status: "added",
      },
      { text: "", status: "unchanged" },
      { text: "## Rate Limiting", status: "added" },
      { text: "- Login: 5 req/min/IP, exponential backoff", status: "added" },
      { text: "- Signup: 3 req/min/IP", status: "added" },
      { text: "- Refresh: 10 req/min/user", status: "added" },
      { text: "- Redis-backed sliding window counter", status: "added" },
      { text: "", status: "unchanged" },
      { text: "## Database Schema", status: "modified" },
      { text: "- users(id UUID PK, email UNIQUE, password_hash, name, ...)", status: "modified" },
      { text: "- refresh_tokens(id UUID PK, user_id FK, token_hash, ...)", status: "added" },
      { text: "- Index: users(email), refresh_tokens(token_hash)", status: "added" },
    ],
    checks: [
      {
        category: "architecture",
        label: "API endpoints defined",
        status: "pass",
        detail: "Table format with logout",
      },
      {
        category: "architecture",
        label: "Data models present",
        status: "pass",
        detail: "Full schema with indices",
      },
      {
        category: "security",
        label: "Auth strategy defined",
        status: "pass",
        detail: "JWT + refresh token",
      },
      {
        category: "security",
        label: "Input validation",
        status: "pass",
        detail: "Rules defined per field",
      },
      {
        category: "performance",
        label: "Rate limiting",
        status: "pass",
        detail: "Per-endpoint with Redis",
      },
      {
        category: "edge-cases",
        label: "Error handling",
        status: "pass",
        detail: "5 error codes documented",
      },
    ],
    comments: [
      {
        line: 11,
        author: "Performance Review",
        text: "Logout endpoint added -- good for token revocation.",
        type: "praise",
      },
      {
        line: 14,
        author: "Performance Review",
        text: "Redis sliding window is the right choice here.",
        type: "praise",
      },
      {
        line: 20,
        author: "Architecture Review",
        text: "Add created_at/updated_at timestamps and soft delete.",
        type: "suggestion",
      },
    ],
    terminalLines: [
      "$ apr run 4",
      "Running performance optimization...",
      "[PASS] Rate limiting configured",
      "[PASS] Database indices added",
      "[PASS] All 6 checks passing",
      "Quality: 62% -> 78% (+16)",
    ],
    changeSummary: "Added rate limiting, database schema with indices, logout endpoint.",
  },
  {
    id: 5,
    title: "Security Audit",
    subtitle: "Hardening, secrets, threat model",
    quality: 90,
    planLines: [
      { text: "# Auth Service Plan (v5 - security hardened)", status: "modified" },
      { text: "", status: "unchanged" },
      { text: "## Overview", status: "unchanged" },
      { text: "JWT-based auth service. RS256 signed tokens.", status: "modified" },
      { text: "", status: "unchanged" },
      { text: "## API Endpoints", status: "unchanged" },
      {
        text: "| Method | Path           | Body                    | Response          |",
        status: "unchanged",
      },
      {
        text: "|--------|----------------|-------------------------|-------------------|",
        status: "unchanged",
      },
      {
        text: "| POST   | /auth/login    | {email, password}       | {access, refresh} |",
        status: "unchanged",
      },
      {
        text: "| POST   | /auth/signup   | {email, password, name} | {access, refresh} |",
        status: "unchanged",
      },
      {
        text: "| POST   | /auth/refresh  | {refreshToken}          | {access}          |",
        status: "unchanged",
      },
      {
        text: "| POST   | /auth/logout   | {refreshToken}          | 204 No Content    |",
        status: "unchanged",
      },
      { text: "", status: "unchanged" },
      { text: "## Security", status: "added" },
      { text: "- Passwords: bcrypt cost 12, reject top-10k common", status: "added" },
      { text: "- Tokens: RS256, kid header, 15min access / 7d refresh", status: "added" },
      { text: "- Refresh rotation: single-use, reuse detection -> revoke family", status: "added" },
      { text: "- CORS: allow-list origins, no wildcards", status: "added" },
      { text: "- Headers: HSTS, X-Content-Type-Options, X-Frame-Options", status: "added" },
      { text: "", status: "unchanged" },
      { text: "## Rate Limiting", status: "unchanged" },
      { text: "- Login: 5 req/min/IP, exponential backoff on failure", status: "modified" },
      { text: "- Account lockout after 10 consecutive failures (30min)", status: "added" },
      { text: "- Signup: 3 req/min/IP", status: "unchanged" },
    ],
    checks: [
      {
        category: "architecture",
        label: "API endpoints defined",
        status: "pass",
        detail: "Table format with logout",
      },
      {
        category: "architecture",
        label: "Data models present",
        status: "pass",
        detail: "Full schema with indices",
      },
      {
        category: "security",
        label: "Auth strategy defined",
        status: "pass",
        detail: "RS256 with kid rotation",
      },
      {
        category: "security",
        label: "Input validation",
        status: "pass",
        detail: "With password deny-list",
      },
      {
        category: "performance",
        label: "Rate limiting",
        status: "pass",
        detail: "Backoff + account lockout",
      },
      {
        category: "edge-cases",
        label: "Error handling",
        status: "pass",
        detail: "Generic messages, no leaks",
      },
    ],
    comments: [
      {
        line: 16,
        author: "Security Audit",
        text: "Refresh token family revocation is excellent for detecting token theft.",
        type: "praise",
      },
      {
        line: 14,
        author: "Security Audit",
        text: "bcrypt(12) + common password reject -- solid password policy.",
        type: "praise",
      },
      {
        line: 22,
        author: "Security Audit",
        text: "Account lockout prevents brute-force while backoff slows automation.",
        type: "praise",
      },
    ],
    terminalLines: [
      "$ apr run 5",
      "Running security audit...",
      "[PASS] Password hashing hardened",
      "[PASS] Token rotation secured",
      "[PASS] Security headers specified",
      "Quality: 78% -> 90% (+12)",
    ],
    changeSummary: "Added security section, password policy, CORS, token rotation, lockout.",
  },
  {
    id: 6,
    title: "Final Polish",
    subtitle: "Converged -- production-ready spec",
    quality: 97,
    planLines: [
      { text: "# Auth Service Plan (v6 - final)", status: "modified" },
      { text: "", status: "unchanged" },
      { text: "## Overview", status: "unchanged" },
      { text: "Production-ready JWT auth. RS256, refresh rotation,", status: "modified" },
      { text: "bcrypt(12), Redis rate-limits. Deploys as standalone", status: "added" },
      { text: "microservice behind API gateway.", status: "added" },
      { text: "", status: "unchanged" },
      { text: "## API Endpoints", status: "unchanged" },
      {
        text: "| Method | Path           | Body                    | Response          |",
        status: "unchanged",
      },
      {
        text: "|--------|----------------|-------------------------|-------------------|",
        status: "unchanged",
      },
      {
        text: "| POST   | /auth/login    | {email, password}       | {access, refresh} |",
        status: "unchanged",
      },
      {
        text: "| POST   | /auth/signup   | {email, password, name} | {access, refresh} |",
        status: "unchanged",
      },
      {
        text: "| POST   | /auth/refresh  | {refreshToken}          | {access}          |",
        status: "unchanged",
      },
      {
        text: "| POST   | /auth/logout   | {refreshToken}          | 204 No Content    |",
        status: "unchanged",
      },
      { text: "", status: "unchanged" },
      { text: "## Observability", status: "added" },
      { text: "- Structured JSON logs (login_success, login_fail, ...)", status: "added" },
      { text: "- Prometheus metrics: auth_requests_total, auth_latency_ms", status: "added" },
      { text: "- Distributed tracing via OpenTelemetry", status: "added" },
      { text: "", status: "unchanged" },
      { text: "## Deployment", status: "added" },
      { text: "- Docker image, Helm chart, health check on /healthz", status: "added" },
      { text: "- Graceful shutdown with 30s drain period", status: "added" },
      { text: "- Config via env vars (12-factor)", status: "added" },
    ],
    checks: [
      {
        category: "architecture",
        label: "API endpoints defined",
        status: "pass",
        detail: "Complete with all verbs",
      },
      {
        category: "architecture",
        label: "Data models present",
        status: "pass",
        detail: "Full schema, indices, FK",
      },
      {
        category: "security",
        label: "Auth strategy defined",
        status: "pass",
        detail: "RS256, rotation, lockout",
      },
      {
        category: "security",
        label: "Input validation",
        status: "pass",
        detail: "Comprehensive rules",
      },
      {
        category: "performance",
        label: "Rate limiting",
        status: "pass",
        detail: "Redis sliding window",
      },
      {
        category: "edge-cases",
        label: "Error handling",
        status: "pass",
        detail: "All codes documented",
      },
    ],
    comments: [
      {
        line: 16,
        author: "Final Review",
        text: "Observability section ensures production debuggability.",
        type: "praise",
      },
      {
        line: 21,
        author: "Final Review",
        text: "Deployment spec with health checks -- ready for k8s.",
        type: "praise",
      },
      {
        line: 0,
        author: "APR Engine",
        text: "Converged. Quality delta < 3% -- no further passes needed.",
        type: "praise",
      },
    ],
    terminalLines: [
      "$ apr run 6",
      "Running final polish...",
      "[PASS] All 6 checks passing",
      "[INFO] Quality delta: +7 (< 10 threshold)",
      "[DONE] Converged after 6 rounds",
      "Quality: 90% -> 97% -- FINAL",
      "",
      "$ apr show 6 | wc -l",
      "  87 lines (was 13)",
    ],
    changeSummary: "Added observability, deployment. Converged -- production-ready.",
  },
];

// --- Helpers ---

const VERDICTS = {
  pass: { Icon: Check, color: "text-green" },
  praise: { Icon: Check, color: "text-green" },
  warn: { Icon: AlertTriangle, color: "text-amber" },
  suggestion: { Icon: AlertTriangle, color: "text-amber" },
  fail: { Icon: X, color: "text-destructive" },
  issue: { Icon: X, color: "text-destructive" },
};

function VerdictIcon({ verdict }: { verdict: keyof typeof VERDICTS }) {
  const { Icon, color } = VERDICTS[verdict];
  return (
    <>
      <Icon className={cn("mt-0.5 h-4 w-4 shrink-0", color)} aria-hidden="true" />
      <span className="sr-only">{verdict}</span>
    </>
  );
}

const LINE_STYLES: Record<PlanLine["status"], { char: string; mark: string; row: string }> = {
  added: { char: "+", mark: "text-green", row: "bg-green/10 text-foreground" },
  removed: { char: "-", mark: "text-destructive", row: "bg-destructive/10 text-muted-foreground" },
  modified: { char: "~", mark: "text-amber", row: "bg-amber/10 text-foreground" },
  unchanged: { char: " ", mark: "", row: "text-muted-foreground" },
};

// --- Sub-components ---

function QualityChart({
  iterations,
  currentIdx,
}: {
  iterations: IterationData[];
  currentIdx: number;
}) {
  return (
    <div className="min-w-0 p-4 sm:p-5">
      <p className="flex justify-between gap-3 text-sm font-semibold text-foreground">
        Quality Progression
        <span className="font-mono text-primary">{iterations[currentIdx].quality}%</span>
      </p>
      <div className="mt-4 flex gap-2 text-center text-xs text-muted-foreground">
        {iterations.map((iter, i) => (
          <div key={iter.id} className="flex-1">
            <div className="flex h-56 flex-col justify-end border-b border-border md:h-72">
              {i <= currentIdx && (
                <>
                  <span
                    className={cn("mb-1 font-mono", i === currentIdx && "text-primary")}
                  >
                    {iter.quality}
                  </span>
                  <div
                    className={i === currentIdx ? "bg-primary" : "bg-muted-foreground/40"}
                    style={{ height: `${iter.quality * 0.9}%` }}
                  />
                </>
              )}
            </div>
            <p className={cn("mt-1.5 font-mono", i === currentIdx && "text-primary")}>
              P{iter.id}
            </p>
          </div>
        ))}
      </div>
    </div>
  );
}

function ReviewPanel({ checks }: { checks: ReviewCheck[] }) {
  const passCount = checks.filter((c) => c.status === "pass").length;
  const failCount = checks.filter((c) => c.status === "fail").length;
  const warnCount = checks.filter((c) => c.status === "warn").length;

  return (
    <div>
      <p className="mb-2 flex flex-wrap justify-between gap-x-3 text-sm font-semibold text-foreground">
        Automated Checks
        <span className="flex gap-3 font-mono text-xs font-normal leading-5">
          {passCount > 0 && <span className="text-green">{passCount} pass</span>}
          {warnCount > 0 && <span className="text-amber">{warnCount} warn</span>}
          {failCount > 0 && <span className="text-destructive">{failCount} fail</span>}
        </span>
      </p>
      <ul className="divide-y divide-border border-y border-border text-sm">
        {checks.map((check) => (
          <li key={`${check.category}-${check.label}`} className="flex gap-2.5 py-2">
            <VerdictIcon verdict={check.status} />
            <span className="min-w-0">
              <span className="block text-foreground">{check.label}</span>
              <span className="block text-xs text-muted-foreground">{check.detail}</span>
            </span>
          </li>
        ))}
      </ul>
    </div>
  );
}

function PlanDocument({
  lines,
  comments,
  showComments,
}: {
  lines: PlanLine[];
  comments: ReviewerComment[];
  showComments: boolean;
}) {
  // Map comments to line indices for annotation display
  const commentsByLine: Record<number, ReviewerComment[]> = {};
  for (const c of comments) {
    if (!commentsByLine[c.line]) commentsByLine[c.line] = [];
    commentsByLine[c.line].push(c);
  }

  return (
    <div>
      <p className="flex justify-between gap-3 border-t border-border px-4 py-2.5 font-mono text-xs text-muted-foreground sm:px-5">
        plan.md
        <span>{lines.filter((l) => l.status !== "removed").length} lines</span>
      </p>

      {/* Plan content with diff markers */}
      <div
        className="h-96 overflow-y-auto border-y border-border bg-background py-2 font-mono text-xs leading-5 focus-visible:-outline-offset-2"
        tabIndex={0}
        role="region"
        aria-label="Plan content (scrollable)"
      >
        {lines.map((line, i) => {
          const style = LINE_STYLES[line.status];
          const lineComments = showComments ? commentsByLine[i] || [] : [];

          return (
            <div key={i}>
              <div className={cn("flex pr-4", style.row)}>
                <span className="w-9 shrink-0 select-none text-right text-muted-foreground">
                  {i + 1}
                </span>
                <span className={cn("w-6 shrink-0 select-none text-center", style.mark)}>
                  {style.char}
                </span>
                <span
                  className={cn(
                    "min-w-0 flex-1 whitespace-pre-wrap break-words",
                    line.status === "removed" && "line-through",
                  )}
                >
                  {line.text || "\u00A0"}
                </span>
              </div>
              {lineComments.map((comment, ci) => (
                <div
                  key={ci}
                  className="my-1.5 ml-[3.75rem] mr-4 flex max-w-[34rem] gap-2 rounded-md border border-border bg-card px-3 py-2 font-sans"
                >
                  <VerdictIcon verdict={comment.type} />
                  <p className="min-w-0 text-foreground">
                    <span className="block text-muted-foreground">{comment.author}</span>
                    {comment.text}
                  </p>
                </div>
              ))}
            </div>
          );
        })}
      </div>
    </div>
  );
}

function MiniTerminal({ lines }: { lines: string[] }) {
  return (
    <pre
      className="max-h-80 overflow-y-auto whitespace-pre-wrap rounded-md border border-border bg-background p-3 font-mono text-xs leading-5 text-muted-foreground"
      tabIndex={0}
      role="region"
      aria-label="Terminal output (scrollable)"
    >
      {lines.map((line, i) => (
        <span
          key={i}
          className={cn(
            "block min-h-5",
            line.startsWith("$") && "text-foreground",
            (line.includes("[PASS]") || line.includes("[DONE]")) && "text-green",
            line.includes("[FAIL]") && "text-destructive",
            line.includes("[WARN]") && "text-amber",
          )}
        >
          {line}
        </span>
      ))}
    </pre>
  );
}

// --- Active tab type for bottom panels ---
type ActiveTab = "checks" | "terminal" | "comments";

// --- Main Component ---

function InteractiveRefinementLoop() {
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });
  const reduceMotion = useReducedMotion();
  const [currentIdx, setCurrentIdx] = useState(0);
  // null until the reader presses Play or Pause: plays by itself unless motion is reduced.
  const [playChoice, setPlayChoice] = useState<boolean | null>(null);
  const [showComments, setShowComments] = useState(true);
  const [activeTab, setActiveTab] = useState<ActiveTab>("checks");

  const iteration = ITERATION_DATA[currentIdx];
  const totalIterations = ITERATION_DATA.length;
  const isLastPass = currentIdx === totalIterations - 1;
  const isPlaying = (playChoice ?? !reduceMotion) && !isLastPass;

  // Advance while on screen, and stop at the converged plan.
  useEffect(() => {
    if (!isPlaying || !inView) return;
    const timer = setTimeout(() => setCurrentIdx(currentIdx + 1), 4500);
    return () => clearTimeout(timer);
  }, [isPlaying, inView, currentIdx]);

  const togglePlay = useCallback(() => {
    if (isLastPass) setCurrentIdx(0);
    setPlayChoice(!isPlaying);
  }, [isLastPass, isPlaying]);

  const toggleComments = useCallback(() => {
    setShowComments((prev) => !prev);
  }, []);

  // Count stats for current iteration
  const passCount = iteration.checks.filter((c) => c.status === "pass").length;
  const totalChecks = iteration.checks.length;
  const commentCount = iteration.comments.length;

  return (
    <div ref={rootRef} className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="p-4 sm:p-5">
        <div className="flex flex-wrap items-start justify-between gap-3">
          <div className="min-w-0">
            <h3 className="font-semibold text-foreground">
              Pass {iteration.id}: {iteration.title}
            </h3>
            <p className="mt-1 text-sm text-muted-foreground">{iteration.subtitle}</p>
          </div>

          <div className="flex gap-2">
            <button
              type="button"
              onClick={toggleComments}
              aria-pressed={showComments}
              className={cn(
                "flex min-h-11 items-center gap-2 rounded-md border px-3 text-sm font-medium transition-colors",
                showComments
                  ? "border-primary text-primary"
                  : "border-border text-muted-foreground hover:text-foreground",
              )}
            >
              <MessageSquare className="h-4 w-4" />
              Comments
            </button>
            <button
              type="button"
              onClick={togglePlay}
              className="flex min-h-11 w-24 items-center justify-center gap-2 rounded-md border border-border text-sm font-semibold text-foreground transition-colors hover:bg-muted"
            >
              {isPlaying ? <Pause className="h-4 w-4" /> : <Play className="h-4 w-4" />}
              {isPlaying ? "Pause" : "Play"}
            </button>
          </div>
        </div>

        <div className="mt-4 grid grid-cols-2 gap-2 sm:grid-cols-3">
          {ITERATION_DATA.map((iter, i) => (
            <button
              key={iter.id}
              type="button"
              aria-pressed={i === currentIdx}
              onClick={() => {
                // A pass picked by hand stays put to be read.
                setCurrentIdx(i);
                setPlayChoice(false);
              }}
              className={cn(
                "min-h-11 rounded-md border px-3 py-2 text-left text-sm font-medium transition-colors",
                i === currentIdx
                  ? "border-primary text-primary"
                  : i < currentIdx
                    ? "border-border text-foreground"
                    : "border-border text-muted-foreground hover:text-foreground",
              )}
            >
              {iter.id}. {iter.title}
            </button>
          ))}
        </div>

        <p className="mt-4 flex justify-between gap-3 text-sm text-muted-foreground">
          Convergence
          <span className="font-mono text-foreground">{iteration.quality}%</span>
        </p>
        <div className="mt-1.5 h-1.5 overflow-hidden rounded-full bg-muted">
          <div
            className="h-full bg-primary transition-[width] duration-300"
            style={{ width: `${iteration.quality}%` }}
          />
        </div>
      </div>

      <PlanDocument
        lines={iteration.planLines}
        comments={iteration.comments}
        showComments={showComments}
      />

      <div className="flex flex-wrap justify-between gap-x-6 gap-y-2 border-b border-border px-4 py-3 text-sm sm:px-5">
        <p className="text-foreground">{iteration.changeSummary}</p>
        <p className="flex flex-wrap gap-x-4 text-muted-foreground">
          <span>
            <span className="font-mono text-green">+</span> Added
          </span>
          <span>
            <span className="font-mono text-destructive">-</span> Removed
          </span>
          <span>
            <span className="font-mono text-amber">~</span> Modified
          </span>
          <span>Unchanged</span>
        </p>
      </div>

      <div className="grid max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
        <QualityChart iterations={ITERATION_DATA} currentIdx={currentIdx} />

        <div className="min-w-0 md:min-h-[27rem]">
          <div className="flex gap-6 border-b border-border px-4 sm:px-5">
            {(
              [
                { key: "checks", label: "Checks", badge: `${passCount}/${totalChecks}` },
                { key: "terminal", label: "Terminal", badge: null },
                { key: "comments", label: "Reviews", badge: `${commentCount}` },
              ] as const
            ).map((tab) => (
              <button
                key={tab.key}
                type="button"
                aria-pressed={activeTab === tab.key}
                onClick={() => setActiveTab(tab.key)}
                className={cn(
                  "-mb-px min-h-11 border-b-2 text-sm font-medium transition-colors focus-visible:-outline-offset-2",
                  activeTab === tab.key
                    ? "border-primary text-primary"
                    : "border-transparent text-muted-foreground hover:text-foreground",
                )}
              >
                {tab.label}
                {tab.badge && <span className="ml-1.5 font-mono text-xs">{tab.badge}</span>}
              </button>
            ))}
          </div>

          <div className="p-4 sm:p-5">
            {activeTab === "checks" && <ReviewPanel checks={iteration.checks} />}
            {activeTab === "terminal" && <MiniTerminal lines={iteration.terminalLines} />}
            {activeTab === "comments" && (
              <ul className="divide-y divide-border border-y border-border text-sm">
                {iteration.comments.map((comment, ci) => (
                  <li key={ci} className="flex gap-2.5 py-3">
                    <VerdictIcon verdict={comment.type} />
                    <div className="min-w-0 flex-1">
                      <p className="flex justify-between gap-3 text-muted-foreground">
                        {comment.author}
                        <span className="shrink-0 font-mono text-xs leading-5">
                          line {comment.line + 1}
                        </span>
                      </p>
                      <p className="mt-0.5 text-foreground">{comment.text}</p>
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
