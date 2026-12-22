"use client";

import {
  AlertTriangle,
  CheckCircle2,
  Pause,
  Play,
  SkipBack,
  SkipForward,
  XCircle,
} from "lucide-react";
import { type ReactNode, useCallback, useEffect, useRef, useState } from "react";
import { useReducedMotion } from "@/components/motion";
import { cn } from "@/lib/utils";
import {
  BulletList,
  CodeBlock,
  Divider,
  DiagramScroller,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function AgentsLoginLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Login to your coding agents and understand the shortcuts.</GoalBanner>

      {/* The Three Agents */}
      <Section title="The Three Agents">
        <Paragraph>
          ACFS installs three coding agents by default, each from a different AI company (Grok CLI,
          oh-my-pi, and OpenCode are optional add-ons):
        </Paragraph>

        <table className="w-full border-y border-border text-left">
          <thead className="text-sm text-muted-foreground">
            <tr>
              <th scope="col" className="py-2.5 pr-4 font-normal">
                Agent
              </th>
              <th scope="col" className="py-2.5 pr-4 font-normal">
                Command
              </th>
              <th scope="col" className="py-2.5 font-normal">
                Shortcut
              </th>
            </tr>
          </thead>
          <tbody>
            <AgentRow name="Claude Code" command="claude" alias="cc" company="Anthropic" />
            <AgentRow name="Codex CLI" command="codex" alias="cod" company="OpenAI" />
            <AgentRow name="Antigravity CLI" command="agy" alias="agy" company="Google" />
          </tbody>
        </table>

        <Paragraph>
          The Antigravity CLI (<Highlight>agy</Highlight>) is pinned to Gemini 4 Neon (XHigh). It
          replaced the Gemini CLI (<Highlight>gmi</Highlight>), which retired 2026-06-18.{" "}
          <Highlight>gmi</Highlight> is kept only as a legacy shortcut and now launches the same
          locked Antigravity launcher as <Highlight>agy</Highlight>. Old{" "}
          <Highlight>~/.gemini/tmp</Highlight> history stays on disk for session-search tools such
          as cass; use <Highlight>agy</Highlight> for all new work.
        </Paragraph>

        <InteractiveAgentComparison />
      </Section>

      <Divider />

      {/* What The Aliases Do */}
      <Section title="What The Aliases Do">
        <Paragraph>
          The aliases start each agent <Highlight>without permission prompts</Highlight> (vibe
          mode):
        </Paragraph>

        <div className="space-y-10">
          <AliasEntry
            alias="cc"
            name="Claude Code"
            code={`NODE_OPTIONS="--max-old-space-size=32768" \\
  claude --dangerously-skip-permissions --model claude-opus-5-6`}
            features={[
              "Extra memory for large projects",
              "Background tasks enabled by default",
              "No permission prompts",
            ]}
          />

          <AliasEntry
            alias="cod"
            name="Codex CLI"
            code={`codex --dangerously-bypass-approvals-and-sandbox --search \\
  -c model=gpt-6.3-astra -c model_reasoning_effort=persistent`}
            features={[
              "Bypass safety prompts",
              "No approval/sandbox checks",
              "Model pinned to gpt-6.3-astra at persistent effort",
            ]}
          />

          <AliasEntry
            alias="agy"
            name="Antigravity CLI"
            code={`$HOME/.local/bin/agy-locked
# = agy-real --model "Gemini 4 Neon (XHigh)" --dangerously-skip-permissions`}
            features={[
              'Model pinned to "Gemini 4 Neon (XHigh)"',
              "Auto-approves tool permissions (no confirmations)",
              "Successor to the retired Gemini CLI",
            ]}
          />
        </div>

        <Paragraph>
          Legacy: <Highlight>gmi</Highlight> is still defined, but it now launches the same locked
          Antigravity path as <Highlight>agy</Highlight>. The Gemini CLI retired 2026-06-18, so use{" "}
          <Highlight>agy</Highlight> for new work and treat old Gemini references as history/context
          only.
        </Paragraph>
      </Section>

      <Divider />

      {/* First Login */}
      <Section title="First Login">
        <Paragraph>Each agent needs to be authenticated once:</Paragraph>

        <div className="space-y-10">
          {/* Claude Login */}
          <LoginStep
            agent="Claude Code"
            command="claude auth login"
            description="Follow the browser link to authenticate with your Anthropic account."
          />

          {/* Codex Login */}
          <CodexLoginSection />

          {/* Antigravity Login */}
          <LoginStep
            agent="Antigravity CLI"
            command="agy"
            description="Run agy once and follow the prompts to authenticate with your Google account. The model is pinned to Gemini 4 Neon (XHigh)."
          />

          {/* Gemini Login (legacy) */}
          <LoginStep
            agent="Gemini CLI (legacy)"
            command='export GEMINI_API_KEY="your-gemini-api-key"'
            description="Only for intentionally opening the retired gemini binary or old ~/.gemini/tmp material. The gmi shortcut now launches locked agy."
          />
        </div>
      </Section>

      <Divider />

      {/* Backup Credentials */}
      <Section title="Backup Your Credentials!">
        <Paragraph>
          After logging in, <Highlight>immediately</Highlight> back up your credentials:
        </Paragraph>

        <CodeBlock
          code={`caam backup claude my-main-account
caam backup codex my-main-account
caam backup agy my-main-account`}
        />

        <Paragraph>Now you can switch accounts later with:</Paragraph>

        <CodeBlock code="caam activate claude my-other-account" />

        <TipBox variant="tip">
          This is useful when you hit rate limits. Switch to a backup account and keep working.
        </TipBox>
      </Section>

      <Divider />

      {/* Test Your Agents */}
      <Section title="Test Your Agents">
        <Paragraph>Try each one to verify they&apos;re working:</Paragraph>

        <div className="space-y-3">
          <CodeBlock code={`cc "Hello! Please confirm you're working."`} />
          <CodeBlock code={`cod "Hello! Please confirm you're working."`} />
          <CodeBlock code={`agy -p "Hello! Please confirm you're working."`} />
        </div>
        <Paragraph>
          Antigravity takes its prompt through <InlineCode>-p</InlineCode> (print mode) or{" "}
          <InlineCode>-i</InlineCode> (interactive), where Claude and Codex accept it as a plain
          argument. The ACFS <InlineCode>agy</InlineCode> launcher also forwards a bare quoted
          prompt as <InlineCode>-p</InlineCode>, but <InlineCode>-p</InlineCode> is the form that
          works everywhere.
        </Paragraph>
      </Section>

      <Divider />

      {/* Quick Tips */}
      <Section title="Quick Tips">
        <BulletList
          items={[
            <span key="1">
              <Highlight>Start simple:</Highlight> let agents do small tasks first
            </span>,
            <span key="2">
              <Highlight>Be specific:</Highlight> clear instructions get better results
            </span>,
            <span key="3">
              <Highlight>Check the output:</Highlight> agents can make mistakes
            </span>,
            <span key="4">
              <Highlight>Use multiple agents:</Highlight> different agents have different strengths
            </span>,
          ]}
        />
      </Section>

      <Divider />

      {/* Practice */}
      <Section title="Practice This Now">
        <Paragraph>Let&apos;s verify your agents are ready:</Paragraph>

        <CodeBlock
          code={`# Check which agents are installed
$ which claude codex agy

# Check your agent credential backups
$ caam ls

# If you haven't logged in yet, start with Claude:
$ claude auth login`}
          showLineNumbers
        />

        <TipBox variant="tip">
          If you set up your accounts during the wizard (Step 7: Set Up Accounts), you already have
          the credentials ready. Just run the login commands.
        </TipBox>
      </Section>
    </div>
  );
}

// =============================================================================
// STATIC BLOCKS
// =============================================================================
function AgentRow({
  name,
  command,
  alias,
  company,
}: {
  name: string;
  command: string;
  alias: string;
  company: string;
}) {
  return (
    <tr className="border-t border-border align-baseline">
      <th scope="row" className="py-3 pr-4 font-semibold text-foreground">
        {name}
        <span className="block text-sm font-normal text-muted-foreground">{company}</span>
      </th>
      <td className="py-3 pr-4 font-mono text-sm text-secondary-foreground">{command}</td>
      <td className="py-3 font-mono text-sm font-bold text-primary">{alias}</td>
    </tr>
  );
}

function AliasEntry({
  alias,
  name,
  code,
  features,
}: {
  alias: string;
  name: string;
  code: string;
  features: string[];
}) {
  return (
    <div className="space-y-3">
      <h3 className="flex items-baseline gap-2.5 text-lg font-semibold text-foreground">
        <code className="font-mono font-bold text-primary">{alias}</code>
        <span>{name}</span>
      </h3>
      <CodeBlock code={code} />
      <ul className="space-y-1 text-[0.9375rem] leading-relaxed text-muted-foreground">
        {features.map((feature) => (
          <li key={feature} className="flex items-start gap-2.5">
            <CheckCircle2 className="mt-1 size-4 shrink-0 text-green" aria-hidden="true" />
            <span className="min-w-0">{feature}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

function LoginStep({
  agent,
  command,
  description,
}: {
  agent: string;
  command: string;
  description: string;
}) {
  return (
    <div className="space-y-3">
      <h3 className="text-lg font-semibold text-foreground">{agent}</h3>
      <CodeBlock code={command} />
      <p className="max-w-[65ch] text-[0.9375rem] leading-relaxed text-muted-foreground">
        {description}
      </p>
    </div>
  );
}

// =============================================================================
// CODEX LOGIN SECTION - Headless VPS auth options, and which account to use
// =============================================================================
function CodexLoginSection() {
  return (
    <div className="space-y-6">
      <div>
        <h3 className="text-lg font-semibold text-foreground">Codex CLI</h3>
        <p className="mt-1 max-w-[65ch] leading-relaxed text-secondary-foreground">
          <strong className="text-amber">On a headless VPS</strong>, Codex requires special
          handling because its OAuth callback expects <InlineCode>localhost:1455</InlineCode>.
        </p>
      </div>

      <CodexOption
        title="Option 1: Device Auth (Recommended)"
        steps={[
          <>
            Enable &quot;Device code login&quot; in{" "}
            <a
              href="https://chatgpt.com/settings/security"
              target="_blank"
              rel="noopener noreferrer"
              className="text-primary underline underline-offset-4"
            >
              ChatGPT Settings → Security
            </a>
          </>,
          "Then run the command below",
        ]}
        code="codex login --device-auth"
      />

      <CodexOption
        title="Option 2: SSH Tunnel"
        steps={[
          "On your laptop, create a tunnel",
          <>
            Then run <InlineCode>codex login</InlineCode> on the VPS through that tunneled SSH
            session
          </>,
        ]}
        code={`# On laptop:
ssh -L 1455:localhost:1455 ubuntu@YOUR_VPS_IP
# Then on VPS:
codex login`}
      />

      <CodexOption
        title="Option 3: Standard localhost callback (if you're not on a headless VPS)"
        code="codex login"
      />

      <OpenAIAccountWarning />
    </div>
  );
}

function CodexOption({
  title,
  steps,
  code,
}: {
  title: string;
  steps?: ReactNode[];
  code: string;
}) {
  return (
    <div className="space-y-2.5">
      <h4 className="font-semibold text-foreground">{title}</h4>
      {steps && (
        <ol className="list-decimal space-y-1 pl-5 text-[0.9375rem] leading-relaxed text-muted-foreground">
          {steps.map((step, i) => (
            <li key={i}>{step}</li>
          ))}
        </ol>
      )}
      <CodeBlock code={code} />
    </div>
  );
}

function OpenAIAccountWarning() {
  return (
    <div className="rounded-lg border border-amber/50 bg-card px-4 py-3.5 sm:px-5 sm:py-4">
      <h4 className="flex items-center gap-2 font-mono text-sm font-bold text-amber">
        <AlertTriangle className="size-4 shrink-0" aria-hidden="true" />
        OpenAI Has TWO Account Types
      </h4>

      <div className="mt-3 grid gap-x-8 gap-y-4 text-[0.9375rem] leading-relaxed text-muted-foreground md:grid-cols-2">
        <div>
          <p className="font-semibold text-foreground">ChatGPT (Plus/Pro/Business)</p>
          <ul className="mt-1 list-disc space-y-1 pl-5">
            <li>For Codex CLI, ChatGPT web</li>
            <li>
              Auth via ChatGPT login (<InlineCode>codex login --device-auth</InlineCode> is
              recommended on a VPS)
            </li>
            <li>
              Get at <span className="text-foreground">chatgpt.com</span>
            </li>
          </ul>
        </div>
        <div>
          <p className="font-semibold text-foreground">API (pay-as-you-go)</p>
          <ul className="mt-1 list-disc space-y-1 pl-5">
            <li>For OpenAI API, libraries</li>
            <li>
              Uses <InlineCode>OPENAI_API_KEY</InlineCode> env var
            </li>
            <li>
              Get at <span className="text-foreground">platform.openai.com</span>
            </li>
          </ul>
        </div>
      </div>

      <p className="mt-4 leading-relaxed text-secondary-foreground">
        Codex CLI normally signs in with <strong>ChatGPT OAuth</strong> (your ChatGPT plan). An{" "}
        <InlineCode>OPENAI_API_KEY</InlineCode> is pay-as-you-go API billing. Only use it on
        purpose via <InlineCode>codex login --with-api-key</InlineCode>.
      </p>
      <p className="mt-3 leading-relaxed text-secondary-foreground">
        <strong className="text-foreground">If login fails:</strong> Check ChatGPT Settings →
        Security → &quot;API/Device access&quot;
      </p>
    </div>
  );
}

// =============================================================================
// INTERACTIVE AGENT COMPARISON - Six auth scenarios, played by three agents
// =============================================================================

type AgentId = "claude" | "codex" | "antigravity";
const AGENT_KEYS: AgentId[] = ["claude", "codex", "antigravity"];
const AGENT_START_X: Record<AgentId, number> = {
  claude: 100,
  codex: 300,
  antigravity: 500,
};
const AGENT_LABELS: Record<AgentId, string> = {
  claude: "Claude Code",
  codex: "Codex CLI",
  antigravity: "Antigravity CLI",
};
/** The same three colours the home page gives these agents. */
const AGENT_TONES: Record<AgentId, { text: string; fill: string }> = {
  claude: { text: "text-amber", fill: "fill-amber" },
  codex: { text: "text-green", fill: "fill-green" },
  antigravity: { text: "text-primary", fill: "fill-primary" },
};

interface TerminalLine {
  text: string;
  type: "command" | "output" | "success" | "error" | "info" | "blank";
  delay: number; // ms from scenario start
}

interface ScenarioAgent {
  lines: TerminalLine[];
  result: "success" | "fail";
  finishDelay: number; // total ms to complete
}

interface Scenario {
  id: string;
  title: string;
  description: string;
  agents: {
    claude: ScenarioAgent;
    codex: ScenarioAgent;
    antigravity: ScenarioAgent;
  };
}

const SCENARIOS: Scenario[] = [
  {
    id: "ssh-keygen",
    title: "SSH Key Generation",
    description: "Generate and register SSH keys for Git authentication",
    agents: {
      claude: {
        lines: [
          { text: '$ claude "Generate SSH key for GitHub"', type: "command", delay: 0 },
          { text: "Analyzing current SSH configuration...", type: "info", delay: 400 },
          { text: '$ ssh-keygen -t ed25519 -C "user@dev"', type: "command", delay: 900 },
          { text: "Generating public/private ed25519 key pair.", type: "output", delay: 1300 },
          { text: "Your identification has been saved.", type: "output", delay: 1700 },
          {
            text: "$ eval $(ssh-agent -s) && ssh-add ~/.ssh/id_ed25519",
            type: "command",
            delay: 2100,
          },
          { text: "Identity added: /home/user/.ssh/id_ed25519", type: "success", delay: 2600 },
          { text: "$ gh ssh-key add ~/.ssh/id_ed25519.pub", type: "command", delay: 3000 },
          { text: "SSH key added to GitHub account.", type: "success", delay: 3500 },
        ],
        result: "success",
        finishDelay: 3800,
      },
      codex: {
        lines: [
          { text: '$ codex "Set up SSH key for Git"', type: "command", delay: 0 },
          { text: "$ ssh-keygen -t rsa -b 4096", type: "command", delay: 300 },
          { text: "Generating public/private rsa key pair.", type: "output", delay: 700 },
          { text: "Your identification has been saved.", type: "output", delay: 1100 },
          { text: "$ cat ~/.ssh/id_rsa.pub", type: "command", delay: 1400 },
          { text: "ssh-rsa AAAB3NzaC1yc2EAAAA...", type: "output", delay: 1700 },
          { text: "Copy the above key to GitHub Settings.", type: "info", delay: 2000 },
          { text: "Manual step required: paste key in browser", type: "error", delay: 2300 },
        ],
        result: "fail",
        finishDelay: 2600,
      },
      antigravity: {
        lines: [
          { text: '$ agy -p "Create SSH keys for GitHub"', type: "command", delay: 0 },
          { text: "Let me explain SSH key cryptography...", type: "info", delay: 500 },
          { text: "Ed25519 uses Edwards-curve Digital Sig...", type: "info", delay: 1000 },
          { text: '$ ssh-keygen -t ed25519 -C "user@dev"', type: "command", delay: 1600 },
          { text: "Generating public/private ed25519 key pair.", type: "output", delay: 2000 },
          { text: "$ eval $(ssh-agent -s)", type: "command", delay: 2500 },
          { text: "Agent pid 12345", type: "output", delay: 2800 },
          { text: "$ ssh-add ~/.ssh/id_ed25519", type: "command", delay: 3200 },
          { text: "Identity added successfully.", type: "success", delay: 3600 },
          { text: "Now add to GitHub via Settings > SSH...", type: "info", delay: 4000 },
        ],
        result: "success",
        finishDelay: 4300,
      },
    },
  },
  {
    id: "api-auth",
    title: "API Key Authentication",
    description: "Configure API keys and validate credentials",
    agents: {
      claude: {
        lines: [
          { text: '$ claude "Set up OpenAI API key"', type: "command", delay: 0 },
          { text: "Checking environment configuration...", type: "info", delay: 400 },
          {
            text: "$ echo 'export OPENAI_API_KEY=sk-...' >> ~/.bashrc",
            type: "command",
            delay: 800,
          },
          { text: "$ source ~/.bashrc", type: "command", delay: 1200 },
          { text: "Validating API key with test request...", type: "info", delay: 1600 },
          { text: '$ curl -s api.openai.com/v1/models -H "Auth..."', type: "command", delay: 2000 },
          { text: '{"data":[{"id":"gpt-6.2-astra"...}]}', type: "output", delay: 2500 },
          { text: "API key validated. 47 models accessible.", type: "success", delay: 2900 },
        ],
        result: "success",
        finishDelay: 3200,
      },
      codex: {
        lines: [
          { text: '$ codex "Configure my API keys"', type: "command", delay: 0 },
          { text: "$ export OPENAI_API_KEY=sk-...", type: "command", delay: 250 },
          {
            text: "$ python -c 'import openai; print(openai.OpenAI().models.list())'",
            type: "command",
            delay: 600,
          },
          { text: '{"data": [{"id": "gpt-6.2-sol"...}]}', type: "output", delay: 1000 },
          { text: "API key is working. Done!", type: "success", delay: 1300 },
        ],
        result: "success",
        finishDelay: 1600,
      },
      antigravity: {
        lines: [
          { text: '$ agy -p "Help me set up API auth"', type: "command", delay: 0 },
          { text: "There are several auth approaches:", type: "info", delay: 500 },
          { text: "1. Environment variables (recommended)", type: "info", delay: 900 },
          { text: "2. Config files (~/.config/...)", type: "info", delay: 1200 },
          { text: "3. Secret managers (Vault, AWS SM)", type: "info", delay: 1500 },
          { text: "$ export OPENAI_API_KEY=sk-...", type: "command", delay: 2000 },
          { text: "$ echo $OPENAI_API_KEY | head -c 8", type: "command", delay: 2400 },
          { text: "sk-proj-... (key set successfully)", type: "success", delay: 2800 },
        ],
        result: "success",
        finishDelay: 3100,
      },
    },
  },
  {
    id: "oauth-flow",
    title: "OAuth Browser Flow",
    description: "Handle OAuth callbacks on a headless VPS",
    agents: {
      claude: {
        lines: [
          { text: "$ claude auth login", type: "command", delay: 0 },
          { text: "Opening browser for authentication...", type: "info", delay: 400 },
          { text: "Waiting for OAuth callback...", type: "info", delay: 800 },
          { text: "Visit: https://claude.ai/oauth/auth?...", type: "output", delay: 1200 },
          { text: "Callback received on localhost:7771", type: "output", delay: 2200 },
          { text: "Token exchange successful.", type: "success", delay: 2700 },
          { text: "Logged in as user@example.com", type: "success", delay: 3100 },
        ],
        result: "success",
        finishDelay: 3400,
      },
      codex: {
        lines: [
          { text: "$ codex login", type: "command", delay: 0 },
          { text: "Opening browser for ChatGPT auth...", type: "info", delay: 300 },
          { text: "Callback URL: http://localhost:1455", type: "output", delay: 700 },
          { text: "Error: Connection refused on :1455", type: "error", delay: 1800 },
          { text: "Headless VPS has no browser!", type: "error", delay: 2200 },
          { text: "Hint: Use --device-auth or SSH tunnel", type: "info", delay: 2600 },
          { text: "$ codex login --device-auth", type: "command", delay: 3000 },
          { text: "Visit: https://chatgpt.com/device?code=ABCD-1234", type: "output", delay: 3400 },
          { text: "Device authorized. Logged in!", type: "success", delay: 4400 },
        ],
        result: "success",
        finishDelay: 4700,
      },
      antigravity: {
        lines: [
          { text: "$ agy", type: "command", delay: 0 },
          { text: "Opening browser for Google sign-in...", type: "info", delay: 500 },
          { text: "Visit: https://accounts.google.com/o/oauth2/...", type: "output", delay: 900 },
          { text: "Welcome to Antigravity CLI!", type: "info", delay: 1300 },
          { text: "Model pinned: Gemini 4 Neon (XHigh)", type: "success", delay: 1800 },
          { text: "Ready to chat as user@gmail.com", type: "success", delay: 2400 },
        ],
        result: "success",
        finishDelay: 2800,
      },
    },
  },
  {
    id: "token-rotation",
    title: "Token Rotation (caam)",
    description: "Backup and rotate agent credentials with caam",
    agents: {
      claude: {
        lines: [
          { text: "$ caam backup claude main-acct", type: "command", delay: 0 },
          { text: "Backing up Claude credentials...", type: "info", delay: 400 },
          {
            text: "Saved to ~/.local/share/caam/vault/claude/main-acct",
            type: "success",
            delay: 900,
          },
          { text: "$ caam ls", type: "command", delay: 1300 },
          { text: "claude: main-acct (active)", type: "output", delay: 1600 },
          { text: "$ caam activate claude backup-acct", type: "command", delay: 2000 },
          { text: "Switched Claude to backup-acct", type: "success", delay: 2500 },
          { text: "Rate-limit bypassed! Ready to work.", type: "success", delay: 2900 },
        ],
        result: "success",
        finishDelay: 3200,
      },
      codex: {
        lines: [
          { text: "$ caam backup codex main-acct", type: "command", delay: 0 },
          { text: "Backing up Codex credentials...", type: "info", delay: 350 },
          {
            text: "Saved to ~/.local/share/caam/vault/codex/main-acct",
            type: "success",
            delay: 800,
          },
          { text: "$ caam activate codex alt-team-acct", type: "command", delay: 1200 },
          { text: "Switched Codex to alt-team-acct", type: "success", delay: 1700 },
          { text: "Ready with new credentials!", type: "success", delay: 2100 },
        ],
        result: "success",
        finishDelay: 2400,
      },
      antigravity: {
        lines: [
          { text: "$ caam backup agy main-acct", type: "command", delay: 0 },
          { text: "Backing up Antigravity credentials...", type: "info", delay: 400 },
          {
            text: "Saved to ~/.local/share/caam/vault/agy/main-acct",
            type: "success",
            delay: 900,
          },
          { text: "$ caam activate agy work-acct", type: "command", delay: 1300 },
          { text: "Switched Antigravity to work-acct", type: "success", delay: 1800 },
        ],
        result: "success",
        finishDelay: 2100,
      },
    },
  },
  {
    id: "rate-limit",
    title: "Rate Limit Recovery",
    description: "Handle rate limiting by switching agent accounts",
    agents: {
      claude: {
        lines: [
          { text: '$ cc "Refactor the auth module"', type: "command", delay: 0 },
          { text: "Error 429: Rate limit exceeded", type: "error", delay: 600 },
          { text: "Retry after: 3600 seconds", type: "error", delay: 1000 },
          { text: "$ caam activate claude backup-acct", type: "command", delay: 1500 },
          { text: "Switched to backup-acct", type: "success", delay: 2000 },
          { text: '$ cc "Refactor the auth module"', type: "command", delay: 2400 },
          { text: "Analyzing auth module structure...", type: "info", delay: 2900 },
          { text: "Refactoring complete! 12 files updated.", type: "success", delay: 3800 },
        ],
        result: "success",
        finishDelay: 4100,
      },
      codex: {
        lines: [
          { text: '$ cod "Fix the login bug"', type: "command", delay: 0 },
          { text: "Error: Rate limit hit (429)", type: "error", delay: 500 },
          { text: "No backup accounts configured!", type: "error", delay: 900 },
          { text: "$ caam ls", type: "command", delay: 1300 },
          { text: "codex: main-acct (active) - no backups", type: "error", delay: 1700 },
          { text: "Must wait 1 hour or add backup account.", type: "error", delay: 2100 },
        ],
        result: "fail",
        finishDelay: 2400,
      },
      antigravity: {
        lines: [
          { text: '$ agy -p "Update the documentation"', type: "command", delay: 0 },
          { text: "Processing request...", type: "info", delay: 400 },
          { text: "Error: Quota exceeded for Gemini 4 Neon", type: "error", delay: 1000 },
          { text: "$ caam activate agy work-acct", type: "command", delay: 1500 },
          { text: "Switched to work-acct", type: "success", delay: 2000 },
          { text: '$ agy -p "Update the documentation"', type: "command", delay: 2400 },
          { text: "Documentation updated across 8 files.", type: "success", delay: 3400 },
        ],
        result: "success",
        finishDelay: 3700,
      },
    },
  },
  {
    id: "multi-agent",
    title: "Multi-Agent Workflow",
    description: "Use all three agents on different parts of a project",
    agents: {
      claude: {
        lines: [
          { text: '$ cc "Architect the new payment module"', type: "command", delay: 0 },
          { text: "Planning module structure...", type: "info", delay: 500 },
          { text: "Created: src/payments/types.ts", type: "output", delay: 1200 },
          { text: "Created: src/payments/processor.ts", type: "output", delay: 1800 },
          { text: "Created: src/payments/validator.ts", type: "output", delay: 2400 },
          { text: "Created: src/payments/index.ts", type: "output", delay: 2800 },
          { text: "Architecture complete: 4 files, 380 lines", type: "success", delay: 3400 },
        ],
        result: "success",
        finishDelay: 3700,
      },
      codex: {
        lines: [
          { text: '$ cod "Write tests for payments module"', type: "command", delay: 0 },
          { text: "Scanning payment module exports...", type: "info", delay: 300 },
          { text: "$ touch src/payments/__tests__/processor.test.ts", type: "command", delay: 600 },
          { text: "Writing 24 test cases...", type: "info", delay: 1000 },
          { text: "$ bun test src/payments/", type: "command", delay: 1800 },
          { text: "24 passed, 0 failed (1.2s)", type: "success", delay: 2400 },
        ],
        result: "success",
        finishDelay: 2700,
      },
      antigravity: {
        lines: [
          { text: '$ agy -p "Document the payments module"', type: "command", delay: 0 },
          { text: "Analyzing module public API...", type: "info", delay: 500 },
          { text: "Generating JSDoc annotations...", type: "info", delay: 1100 },
          { text: "Created: docs/payments-guide.md", type: "output", delay: 1800 },
          { text: "Updated: README.md with API section", type: "output", delay: 2400 },
          { text: "Added: inline docs to all exports", type: "output", delay: 3000 },
          { text: "Documentation complete! Coverage: 100%", type: "success", delay: 3600 },
        ],
        result: "success",
        finishDelay: 3900,
      },
    },
  },
];

const ICON_BUTTON =
  "flex size-11 items-center justify-center rounded-md border border-border text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function InteractiveAgentComparison() {
  const [scenarioIndex, setScenarioIndex] = useState(0);
  const [isPlaying, setIsPlaying] = useState(false);
  const [visibleLines, setVisibleLines] = useState<Record<AgentId, number>>({
    claude: 0,
    codex: 0,
    antigravity: 0,
  });
  const [agentDone, setAgentDone] = useState<Record<AgentId, boolean>>({
    claude: false,
    codex: false,
    antigravity: false,
  });
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const scenario = SCENARIOS[scenarioIndex];

  const clearTimers = useCallback(() => {
    for (const t of timersRef.current) clearTimeout(t);
    timersRef.current = [];
  }, []);

  const resetState = useCallback(() => {
    clearTimers();
    setVisibleLines({ claude: 0, codex: 0, antigravity: 0 });
    setAgentDone({ claude: false, codex: false, antigravity: false });
    setIsPlaying(false);
  }, [clearTimers]);

  const playScenario = useCallback(
    (sc: Scenario) => {
      clearTimers();
      setVisibleLines({ claude: 0, codex: 0, antigravity: 0 });
      setAgentDone({ claude: false, codex: false, antigravity: false });
      setIsPlaying(true);

      for (const agentKey of AGENT_KEYS) {
        const agentScenario = sc.agents[agentKey];
        for (let i = 0; i < agentScenario.lines.length; i++) {
          const line = agentScenario.lines[i];
          const timer = setTimeout(() => {
            setVisibleLines((prev) => ({
              ...prev,
              [agentKey]: i + 1,
            }));
          }, line.delay + 300);
          timersRef.current.push(timer);
        }

        // Mark done
        const doneTimer = setTimeout(() => {
          setAgentDone((prev) => ({ ...prev, [agentKey]: true }));
        }, agentScenario.finishDelay + 300);
        timersRef.current.push(doneTimer);
      }

      // Auto-stop playing after longest agent finishes
      const maxDelay = Math.max(...AGENT_KEYS.map((k) => sc.agents[k].finishDelay));
      const stopTimer = setTimeout(() => {
        setIsPlaying(false);
      }, maxDelay + 800);
      timersRef.current.push(stopTimer);
    },
    [clearTimers],
  );

  const handlePlay = useCallback(() => {
    if (isPlaying) {
      resetState();
    } else {
      playScenario(scenario);
    }
  }, [isPlaying, resetState, playScenario, scenario]);

  const handlePrev = useCallback(() => {
    resetState();
    setScenarioIndex((prev) => (prev > 0 ? prev - 1 : SCENARIOS.length - 1));
  }, [resetState]);

  const handleNext = useCallback(() => {
    resetState();
    setScenarioIndex((prev) => (prev < SCENARIOS.length - 1 ? prev + 1 : 0));
  }, [resetState]);

  // Clean up timers on unmount
  useEffect(() => {
    return () => {
      for (const t of timersRef.current) clearTimeout(t);
    };
  }, []);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="border-b border-border px-4 py-3 sm:px-5">
        <h3 className="font-mono text-sm font-bold text-foreground">Agent Authentication Race</h3>
        <p className="mt-0.5 text-sm text-muted-foreground">
          Watch how each agent handles real authentication scenarios
        </p>
      </div>

      {/* Scenario picker: numbers on a phone, titles where there is room */}
      <div className="grid grid-cols-6 border-b border-border px-2 sm:grid-cols-3 sm:px-3">
        {SCENARIOS.map((sc, i) => (
          <button
            key={sc.id}
            type="button"
            aria-label={`Scenario ${i + 1}: ${sc.title}`}
            aria-current={i === scenarioIndex ? "step" : undefined}
            onClick={() => {
              resetState();
              setScenarioIndex(i);
            }}
            className={cn(
              "min-h-11 rounded-sm px-2 text-center text-sm transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:text-left",
              i === scenarioIndex
                ? "font-semibold text-primary hover:text-primary"
                : "text-muted-foreground",
            )}
          >
            <span className="font-mono sm:mr-2">{i + 1}</span>
            <span className="max-sm:hidden">{sc.title}</span>
          </button>
        ))}
      </div>

      {/* Scenario info + controls */}
      <div className="flex items-center justify-between gap-4 px-4 py-4 sm:px-5">
        <div className="min-w-0">
          <h4 className="font-semibold leading-snug text-foreground">{scenario.title}</h4>
          <p className="mt-0.5 text-sm leading-snug text-muted-foreground">
            {scenario.description}
          </p>
        </div>

        <div className="flex shrink-0 items-center gap-2">
          <button
            type="button"
            onClick={handlePrev}
            aria-label="Previous scenario"
            className={cn(ICON_BUTTON, "max-sm:hidden")}
          >
            <SkipBack className="size-4" aria-hidden="true" />
          </button>
          <button
            type="button"
            onClick={handlePlay}
            aria-label={isPlaying ? "Pause scenario" : "Play scenario"}
            className={cn(
              ICON_BUTTON,
              "border-primary bg-primary text-primary-foreground hover:bg-primary/90",
            )}
          >
            {isPlaying ? (
              <Pause className="size-4" aria-hidden="true" />
            ) : (
              <Play className="size-4" aria-hidden="true" />
            )}
          </button>
          <button
            type="button"
            onClick={handleNext}
            aria-label="Next scenario"
            className={ICON_BUTTON}
          >
            <SkipForward className="size-4" aria-hidden="true" />
          </button>
        </div>
      </div>

      {/* Below md the terminals stack. Each geometry keeps its logical width
          so 12px labels stay readable instead of shrinking with the strip. */}
      <div className="border-t border-border px-4 pt-3 sm:px-0">
        <div className="md:hidden">
          <AuthFlowSvg compact scenario={scenario} agentDone={agentDone} isPlaying={isPlaying} />
        </div>
        <div className="hidden md:block">
          <AuthFlowSvg
            compact={false}
            scenario={scenario}
            agentDone={agentDone}
            isPlaying={isPlaying}
          />
        </div>
      </div>

      <div className="grid divide-y divide-border border-t border-border md:grid-cols-3 md:divide-x md:divide-y-0">
        {AGENT_KEYS.map((agentKey) => (
          <AgentTerminalPanel
            key={`${scenario.id}-${agentKey}`}
            agentKey={agentKey}
            agentScenario={scenario.agents[agentKey]}
            visibleCount={visibleLines[agentKey]}
            isDone={agentDone[agentKey]}
            isPlaying={isPlaying}
          />
        ))}
      </div>
    </div>
  );
}

// =============================================================================
// AUTH FLOW SVG - Agents connecting to the auth server. `compact` is a 300-wide
// geometry for phones; the 600-wide one lines up with the three terminal
// columns at md+. The lines move only while a scenario is playing.
// =============================================================================
function AuthFlowSvg({
  compact,
  scenario,
  agentDone,
  isPlaying,
}: {
  compact: boolean;
  scenario: Scenario;
  agentDone: Record<AgentId, boolean>;
  isPlaying: boolean;
}) {
  const reducedMotion = useReducedMotion();
  const width = compact ? 300 : 600;
  const hubX = width / 2;
  const serverW = 104;
  // Compact labels need room for descenders below the agent endpoint.
  const agentY = compact ? 58 : 68;
  const labelY = compact ? 76 : 86;

  return (
    <DiagramScroller label="Agent authentication flow diagram" minWidth={width}>
      <svg viewBox={`0 0 ${width} 96`} className="h-auto w-full" preserveAspectRatio="xMidYMid meet">
        {/* Central auth server */}
        <rect
          x={hubX - serverW / 2}
          y={10}
          width={serverW}
          height={30}
          rx="4"
          className="fill-muted stroke-border"
          strokeWidth="1"
        />
        <text x={hubX} y={29} textAnchor="middle" className="fill-foreground text-xs font-medium">
          AUTH SERVER
        </text>

        {AGENT_KEYS.map((agentKey) => {
          const startX = AGENT_START_X[agentKey] * (width / 600);
          const isDone = agentDone[agentKey];
          const isWaiting = isPlaying && !isDone;
          const isSuccess = scenario.agents[agentKey].result === "success";

          return (
            <g key={agentKey}>
              {/* Line from agent to server */}
              <line
                x1={startX}
                y1={agentY}
                x2={hubX}
                y2={40}
                className={
                  isDone
                    ? isSuccess
                      ? "stroke-green"
                      : "stroke-destructive"
                    : "stroke-muted-foreground"
                }
                strokeWidth={isDone ? 2 : 1}
                strokeDasharray={isDone ? undefined : "4 4"}
              >
                {isWaiting && !reducedMotion && (
                  <animate
                    attributeName="stroke-dashoffset"
                    from="8"
                    to="0"
                    dur="0.6s"
                    repeatCount="indefinite"
                  />
                )}
              </line>

              {/* Success/fail indicator at agent */}
              {isDone && (
                <circle
                  cx={startX}
                  cy={agentY}
                  r="5"
                  className={isSuccess ? "fill-green" : "fill-destructive"}
                />
              )}

              {/* Agent label */}
              <text
                x={startX}
                y={labelY}
                textAnchor="middle"
                className={cn("text-xs font-medium", AGENT_TONES[agentKey].fill)}
              >
                {agentKey === "claude" ? "Claude" : agentKey === "codex" ? "Codex" : "Antigravity"}
              </text>
            </g>
          );
        })}
      </svg>
    </DiagramScroller>
  );
}

// =============================================================================
// AGENT TERMINAL PANEL - One agent's output, line by line
// =============================================================================
function AgentTerminalPanel({
  agentKey,
  agentScenario,
  visibleCount,
  isDone,
  isPlaying,
}: {
  agentKey: AgentId;
  agentScenario: ScenarioAgent;
  visibleCount: number;
  isDone: boolean;
  isPlaying: boolean;
}) {
  const terminalRef = useRef<HTMLDivElement>(null);
  const isIdle = visibleCount === 0 && !isPlaying;

  // Auto-scroll terminal to bottom
  useEffect(() => {
    if (terminalRef.current) {
      terminalRef.current.scrollTop = terminalRef.current.scrollHeight;
    }
  }, [visibleCount]);

  return (
    <div className="flex min-w-0 flex-col px-4 py-3 sm:px-5">
      <p className="flex items-baseline justify-between gap-2 text-sm">
        <span className={cn("font-semibold", AGENT_TONES[agentKey].text)}>
          {AGENT_LABELS[agentKey]}
        </span>
        {isDone ? (
          agentScenario.result === "success" ? (
            <span className="flex items-center gap-1 text-xs font-semibold text-green">
              <CheckCircle2 className="size-3.5" aria-hidden="true" />
              PASS
            </span>
          ) : (
            <span className="flex items-center gap-1 text-xs font-semibold text-destructive">
              <XCircle className="size-3.5" aria-hidden="true" />
              FAIL
            </span>
          )
        ) : (
          <span className="text-xs text-muted-foreground">{isPlaying ? "running" : "idle"}</span>
        )}
      </p>

      <div
        ref={terminalRef}
        tabIndex={0}
        role="region"
        aria-label={`${AGENT_LABELS[agentKey]} output`}
        className={cn(
          "mt-2 space-y-1 overflow-y-auto font-mono text-xs leading-relaxed [overflow-wrap:anywhere] focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
          isIdle ? "flex-1" : "h-48 md:h-56",
        )}
      >
        {isIdle && (
          <>
            {/* What this agent is about to be asked, so the idle exhibit says something. */}
            <p className="text-secondary-foreground">{agentScenario.lines[0].text}</p>
            <p className="text-muted-foreground">Press play to start</p>
          </>
        )}
        {agentScenario.lines.slice(0, visibleCount).map((line, i) => (
          <p key={`${agentKey}-line-${i}`} className={getLineColor(line.type)}>
            {line.type === "command" && !line.text.startsWith("$") && (
              <span className="select-none text-muted-foreground">$ </span>
            )}
            {line.text}
          </p>
        ))}
        {isPlaying && !isDone && (
          <span aria-hidden="true" className="inline-block h-3.5 w-1.5 bg-muted-foreground" />
        )}
      </div>

      <p className="mt-2 flex items-center justify-between text-xs text-muted-foreground">
        <span>
          {visibleCount}/{agentScenario.lines.length} steps
        </span>
        {isDone && <span>{(agentScenario.finishDelay / 1000).toFixed(1)}s</span>}
      </p>
    </div>
  );
}

function getLineColor(type: TerminalLine["type"]): string {
  switch (type) {
    case "command":
      return "text-foreground";
    case "output":
    case "info":
      return "text-muted-foreground";
    case "success":
      return "text-green";
    case "error":
      return "text-destructive";
    case "blank":
      return "";
  }
}
