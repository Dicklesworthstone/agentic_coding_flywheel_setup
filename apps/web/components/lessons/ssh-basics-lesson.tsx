"use client";

import {
  CheckCircle2,
  Eye,
  EyeOff,
  HelpCircle,
  Key,
  Lock,
  RefreshCw,
  Shield,
  Terminal,
  Unlock,
  Wifi,
  WifiOff,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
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

export function SSHBasicsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Understand how to stay connected to your VPS.</GoalBanner>

      {/* What Is SSH */}
      <Section title="What Is SSH?" icon={<Lock className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>SSH (Secure Shell)</Highlight> is how you&apos;re connected to this VPS right
          now.
        </Paragraph>
        <Paragraph>It&apos;s an encrypted tunnel between your laptop and this server.</Paragraph>

        <InteractiveSSHTunnel />
      </Section>

      <Divider />

      {/* How You Got Here */}
      <Section title="How You Got Here" icon={<Key className="h-5 w-5" />} delay={0.15}>
        <Paragraph>Your VPS connection happened in two stages:</Paragraph>

        <ol className="divide-y divide-border border-y border-border">
          <LoginStage
            number={1}
            title="Password Login"
            subtitle="During Setup"
            description="When you first created your VPS, you connected as root with a password"
            code="ssh root@YOUR_SERVER_IP"
          />
          <LoginStage
            number={2}
            title="Key-Based Login"
            subtitle="Now"
            description="The installer copied your SSH key, so now you connect securely"
            code="ssh -i ~/.ssh/acfs_ed25519 ubuntu@YOUR_SERVER_IP"
          />
        </ol>

        <h3 className="pt-2 font-mono text-lg font-bold text-foreground">
          Breaking down the command:
        </h3>
        <dl className="divide-y divide-border border-y border-border">
          {[
            ["ssh", "The command"],
            ["-i ~/.ssh/acfs_ed25519", "Your private key"],
            ["ubuntu", "Your regular user (safer than root)"],
            ["@YOUR_SERVER_IP", "The server address"],
          ].map(([part, meaning]) => (
            <div
              key={part}
              className="grid items-baseline gap-x-4 gap-y-0.5 py-3 sm:grid-cols-[15rem_1fr]"
            >
              <dt className="font-mono text-sm text-foreground">{part}</dt>
              <dd className="text-muted-foreground">{meaning}</dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* If Connection Drops */}
      <Section
        title="If Your Connection Drops"
        icon={<RefreshCw className="h-5 w-5" />}
        delay={0.2}
      >
        <TipBox variant="info">
          SSH connections drop sometimes. Reconnect and carry on: your work is safe in tmux (next
          lesson).
        </TipBox>
      </Section>

      <Divider />

      {/* SSH Keys vs Passwords */}
      <Section title="SSH Keys vs Passwords" icon={<Shield className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          You&apos;re now using <Highlight>key-based authentication</Highlight>:
        </Paragraph>

        <FeatureGrid>
          <FeatureCard
            icon={<Key className="h-5 w-5" />}
            title="Private Key"
            description="Stays on your laptop at ~/.ssh/acfs_ed25519"
          />
          <FeatureCard
            icon={<Lock className="h-5 w-5" />}
            title="Public Key"
            description="Lives on the VPS at ~/.ssh/authorized_keys"
          />
        </FeatureGrid>

        <Paragraph>
          This is more secure than passwords and lets you connect without typing anything.
        </Paragraph>
      </Section>

      <Divider />

      {/* Keeping Connections Alive */}
      <Section title="Keeping Connections Alive" icon={<Wifi className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          Add this to your laptop&apos;s <InlineCode>~/.ssh/config</InlineCode>:
        </Paragraph>

        <CodeBlock
          code={`Host *
    ServerAliveInterval 60
    ServerAliveCountMax 3`}
          language="ssh-config"
          filename="~/.ssh/config"
        />

        <Paragraph>This sends keepalive packets every 60 seconds.</Paragraph>
      </Section>

      <Divider />

      {/* Quick Connect Alias */}
      <Section title="Quick Connect Alias" icon={<Terminal className="h-5 w-5" />} delay={0.35}>
        <Paragraph>
          On your laptop, add to <InlineCode>~/.zshrc</InlineCode> or{" "}
          <InlineCode>~/.bashrc</InlineCode>:
        </Paragraph>

        <CodeBlock
          code={`alias vps='ssh -i ~/.ssh/acfs_ed25519 ubuntu@YOUR_SERVER_IP'`}
          language="bash"
        />

        <Paragraph>
          Then just type <InlineCode>vps</InlineCode> to connect.
        </Paragraph>
      </Section>

      <Divider />

      {/* Verify Section */}
      <Section
        title="Verify Your Understanding"
        icon={<HelpCircle className="h-5 w-5" />}
        delay={0.4}
      >
        <dl className="divide-y divide-border border-y border-border">
          {[
            ["Where does your private key live?", "~/.ssh/acfs_ed25519 on your laptop"],
            ["What happens if SSH drops?", "Reconnect; tmux saves your work"],
            ["What's the quick way to reconnect?", "Use an alias"],
          ].map(([question, answer]) => (
            <div key={question} className="py-4">
              <dt className="font-semibold text-foreground">{question}</dt>
              <dd className="mt-1 text-muted-foreground">{answer}</dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Practice Commands */}
      <Section title="Practice This Now" icon={<CheckCircle2 className="h-5 w-5" />} delay={0.45}>
        <Paragraph>Try these commands to confirm your SSH setup is working:</Paragraph>

        <CodeBlock
          code={`# Check your current user (should say "ubuntu")
$ whoami

# Check how long you've been connected
$ w

# View the public keys authorized to access this account
$ cat ~/.ssh/authorized_keys`}
          showLineNumbers
        />

        <TipBox variant="tip">
          When you see your public key (starts with <InlineCode>ssh-ed25519</InlineCode>), you know
          the setup worked.
        </TipBox>
      </Section>
    </div>
  );
}

function LoginStage({
  number,
  title,
  subtitle,
  description,
  code,
}: {
  number: number;
  title: string;
  subtitle: string;
  description: string;
  code: string;
}) {
  return (
    <li className="grid grid-cols-[2rem_minmax(0,1fr)] py-5">
      <span aria-hidden="true" className="font-mono text-sm leading-6 text-primary">
        {number}
      </span>
      <div>
        <h3 className="flex flex-wrap items-baseline gap-x-3 leading-6">
          <span className="font-semibold text-foreground">{title}</span>
          <span className="text-sm font-normal text-muted-foreground">{subtitle}</span>
        </h3>
        <p className="mt-0.5 text-muted-foreground">{description}</p>
        <code className="mt-3 block rounded-md border border-border bg-card px-3 py-2 font-mono text-[0.8125rem] text-foreground [overflow-wrap:anywhere]">
          {code}
        </code>
      </div>
    </li>
  );
}

// =============================================================================
// INTERACTIVE SSH TUNNEL - what each side sees, in 4 scenarios
// =============================================================================
type TunnelScenario = "connect" | "keyauth" | "portforward" | "reconnect";

const SCENARIO_META: Record<
  TunnelScenario,
  { label: string; description: string; command: string }
> = {
  connect: {
    label: "SSH Connect",
    description: "Watch the handshake: key exchange, authentication, and tunnel establishment",
    command: "ssh -i ~/.ssh/acfs_ed25519 ubuntu@YOUR_VPS_IP",
  },
  keyauth: {
    label: "Key Auth",
    description: "See how public/private key pairs authenticate without passwords",
    command: "ssh-keygen -t ed25519 -f ~/.ssh/acfs_ed25519",
  },
  portforward: {
    label: "Port Forward",
    description: "Local port maps through the tunnel to a remote service",
    command: "ssh -L 5432:localhost:5432 ubuntu@YOUR_VPS_IP",
  },
  reconnect: {
    label: "Reconnect",
    description: "Connections drop. mosh and tmux keep your session alive",
    command: "mosh ubuntu@YOUR_VPS_IP -- tmux attach",
  },
};

interface Message {
  text: string;
  /** The same bytes as anyone on the network sees them. */
  wire: string;
  /** Sent by the VPS rather than by your laptop. */
  reply?: boolean;
}

const COMMANDS: Message[] = [
  { text: "ls -la", wire: "x9#kQ!" },
  { text: "cd /var", wire: "aZ&2mP" },
  { text: "whoami", wire: "!Rv8$f" },
  { text: "cat log", wire: "qW3@nL" },
  { text: "git pull", wire: "7b*Yj#" },
];

const PLAINTEXT: Message[] = ["password", "ls -la", "secret", "cat .env", "token=X"].map(
  (text) => ({ text, wire: text }),
);

const DATABASE_TRAFFIC: Message[] = [
  { text: "GET /api", wire: "a#F2!q" },
  { text: "POST /db", wire: "kP9&xZ" },
  { text: "SELECT *", wire: "mR$7jL" },
  { text: "200 OK", wire: "vN3@wQ", reply: true },
  { text: "JSON {}", wire: "bY8*hT", reply: true },
];

const SESSION: Message[] = [
  { text: "vim app", wire: "x9#kQ!" },
  { text: "npm run", wire: "aZ&2mP" },
  { text: "git push", wire: "!Rv8$f" },
  { text: "make", wire: "qW3@nL" },
  { text: "tail -f", wire: "7b*Yj#" },
];

/** Starts on the last phase, so the finished picture is there first; replay runs it. */
function usePhases(times: number[]) {
  const [phase, setPhase] = useState(times.length);
  const timersRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const clear = useCallback(() => {
    timersRef.current.forEach(clearTimeout);
    timersRef.current = [];
  }, []);
  useEffect(() => clear, [clear]);

  const replay = () => {
    clear();
    setPhase(0);
    timersRef.current = times.map((ms, i) => setTimeout(() => setPhase(i + 1), ms));
  };

  return { phase, replay };
}

function InteractiveSSHTunnel() {
  const [scenario, setScenario] = useState<TunnelScenario>("connect");
  const [showUnencrypted, setShowUnencrypted] = useState(false);
  const meta = SCENARIO_META[scenario];

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="grid grid-cols-2 gap-px border-b border-border bg-border sm:grid-cols-4">
        {(Object.keys(SCENARIO_META) as TunnelScenario[]).map((key) => (
          <button
            key={key}
            type="button"
            aria-pressed={scenario === key}
            onClick={() => {
              setScenario(key);
              setShowUnencrypted(false);
            }}
            className={cn(
              "min-h-11 px-4 py-2 text-left text-sm font-semibold leading-snug transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              scenario === key
                ? "bg-muted text-primary"
                : "bg-card text-foreground hover:bg-muted",
            )}
          >
            {SCENARIO_META[key].label}
          </button>
        ))}
      </div>

      <div className="border-b border-border bg-background px-4 py-3">
        <p className="font-mono text-[0.8125rem] text-foreground [overflow-wrap:anywhere]">
          <span className="text-green">$</span> {meta.command}
        </p>
        <p className="mt-1 text-sm text-muted-foreground">{meta.description}</p>
      </div>

      {scenario === "connect" && (
        <ScenarioConnect
          unencrypted={showUnencrypted}
          onToggle={() => setShowUnencrypted((v) => !v)}
        />
      )}
      {scenario === "keyauth" && <ScenarioKeyAuth />}
      {scenario === "portforward" && <ScenarioPortForward />}
      {scenario === "reconnect" && <ScenarioReconnect />}
    </div>
  );
}

function ScenarioConnect({
  unencrypted,
  onToggle,
}: {
  unencrypted: boolean;
  onToggle: () => void;
}) {
  const { phase, replay } = usePhases([400, 2000, 3600]);
  const connected = unencrypted || phase === 3;

  return (
    <>
      <Wire
        messages={unencrypted ? PLAINTEXT : COMMANDS}
        state={unencrypted ? "exposed" : connected ? "secured" : "connecting"}
        status={
          unencrypted ? "Unencrypted, 42ms" : connected ? "Secured, 42ms" : "Building the tunnel"
        }
      />
      {unencrypted ? (
        <p className="border-t border-border px-4 py-3 text-sm text-destructive">
          Without encryption, data travels as plaintext, and an eavesdropper anywhere on the
          network can read it.
        </p>
      ) : (
        <PhaseStrip
          phase={phase}
          columns="grid-cols-2 sm:grid-cols-4"
          phases={[
            { label: "Initiating", detail: "Client sends hello" },
            { label: "Key Exchange", detail: "Diffie-Hellman negotiation" },
            { label: "Authentication", detail: "Verifying identity" },
            { label: "Tunnel Active", detail: "Encrypted channel ready" },
          ]}
        />
      )}
      <Controls>
        <button
          type="button"
          aria-label={`Traffic view: ${unencrypted ? "Unencrypted" : "Encrypted"}`}
          onClick={onToggle}
          className={cn(quietButton, unencrypted && "border-destructive text-destructive")}
        >
          {unencrypted ? (
            <EyeOff className="size-3.5" aria-hidden="true" />
          ) : (
            <Eye className="size-3.5" aria-hidden="true" />
          )}
          {unencrypted ? "Unencrypted" : "Encrypted"}
        </button>
        {!unencrypted && <ReplayButton onClick={replay} />}
      </Controls>
    </>
  );
}

function ScenarioKeyAuth() {
  const { phase, replay } = usePhases([500, 2200]);
  const matched = phase === 2;

  return (
    <>
      <div className="px-4 pb-4 pt-3">
        <Connection
          state={matched ? "secured" : "connecting"}
          status={
            matched ? "Keys matched, authenticated" : phase === 1 ? "Comparing keys" : "Waiting..."
          }
        />
        <div className="mt-3 grid grid-cols-2 gap-4 text-sm">
          {[
            {
              name: "Private key",
              where: "Stays on laptop",
              file: "acfs_ed25519",
            },
            {
              name: "Public key",
              where: "Lives on server",
              file: "authorized_keys",
            },
          ].map((key, i) => (
            <div key={key.name} className={cn("min-w-0", i === 1 && "text-right")}>
              <p className="font-semibold text-foreground">{key.name}</p>
              <p className="text-muted-foreground">{key.where}</p>
              <p className="mt-2 font-mono text-xs leading-relaxed text-muted-foreground [overflow-wrap:anywhere]">
                ~/.ssh/
                <wbr />
                {key.file}
                <br />
                <span className={cn(phase >= 1 && (matched ? "text-green" : "text-primary"))}>
                  SHA256:xR3...9kQ
                </span>
              </p>
            </div>
          ))}
        </div>
      </div>
      <Controls>
        <ReplayButton onClick={replay} />
      </Controls>
    </>
  );
}

function ScenarioPortForward() {
  return (
    <>
      <Wire messages={DATABASE_TRAFFIC} state="secured" status="Secured, 38ms" />
      <dl className="grid grid-cols-2 gap-px border-t border-border bg-border text-sm">
        <div className="bg-card px-4 py-3">
          <dt className="text-muted-foreground">Local port (your machine)</dt>
          <dd className="font-mono text-[0.8125rem] text-foreground">localhost:5432</dd>
        </div>
        <div className="bg-card px-4 py-3 text-right">
          <dt className="text-muted-foreground">Remote port (VPS service)</dt>
          <dd className="font-mono text-[0.8125rem] text-foreground">postgres:5432</dd>
        </div>
      </dl>
    </>
  );
}

function ScenarioReconnect() {
  const { phase, replay } = usePhases([2000, 3000, 5000, 6500]);
  const connected = phase === 0 || phase === 4;

  return (
    <>
      <Wire
        messages={SESSION}
        state={connected ? "secured" : phase === 2 ? "down" : "connecting"}
        status={
          connected
            ? "Secured, 45ms"
            : phase === 1
              ? "Signal lost"
              : phase === 2
                ? "Disconnected"
                : "Reconnecting"
        }
        sessionOnVps
      />
      <PhaseStrip
        phase={phase}
        columns="grid-cols-3 sm:grid-cols-5"
        phases={["Connected", "Signal lost", "Disconnected", "Reconnecting", "Restored"].map(
          (label) => ({ label }),
        )}
      />
      <Controls>
        <p className="text-sm text-muted-foreground">
          {phase === 0
            ? "Session running in tmux"
            : phase === 4
              ? "Session fully restored"
              : "tmux session preserved on VPS"}
        </p>
        <ReplayButton onClick={replay} />
      </Controls>
    </>
  );
}

type LinkState = "secured" | "exposed" | "connecting" | "down";

const LINK: Record<LinkState, { icon: typeof Lock; tone: string; line: string }> = {
  secured: { icon: Lock, tone: "text-green", line: "border-solid" },
  exposed: { icon: Unlock, tone: "text-destructive", line: "border-solid" },
  connecting: { icon: Wifi, tone: "text-amber", line: "border-dashed" },
  down: { icon: WifiOff, tone: "text-destructive", line: "border-dotted" },
};

/** The line between the two machines, with its state written on it. */
function Connection({ state, status }: { state: LinkState; status: string }) {
  const { icon: Icon, tone, line } = LINK[state];
  return (
    <div>
      <div className="flex justify-between text-sm font-semibold text-foreground">
        <span>Your Laptop</span>
        <span>Your VPS</span>
      </div>
      <p className={cn("mt-1.5 flex items-center gap-3 text-sm", tone)}>
        <span aria-hidden="true" className={cn("flex-1 border-t-2 border-current", line)} />
        <span className="flex items-center gap-1.5">
          <Icon className="size-3.5" aria-hidden="true" />
          {status}
        </span>
        <span aria-hidden="true" className={cn("flex-1 border-t-2 border-current", line)} />
      </p>
    </div>
  );
}

/**
 * Every message in three columns: at your laptop, on the network, at the VPS.
 * While the link is down nothing crosses it; with `sessionOnVps` the VPS keeps its side.
 */
function Wire({
  messages,
  state,
  status,
  sessionOnVps = false,
}: {
  messages: Message[];
  state: LinkState;
  status: string;
  sessionOnVps?: boolean;
}) {
  const open = state === "secured" || state === "exposed";
  return (
    <div className="px-4 pb-4 pt-3">
      <Connection state={state} status={status} />
      <table className="mt-3 w-full table-fixed font-mono text-[0.8125rem] leading-7">
        <thead className="font-sans text-xs text-muted-foreground">
          <tr>
            <th className="pb-1 text-left font-normal">At your laptop</th>
            <th className="pb-1 text-center font-normal">On the network</th>
            <th className="pb-1 text-right font-normal">At the VPS</th>
          </tr>
        </thead>
        <tbody>
          {messages.map((m) => {
            const arrow = m.reply ? "←" : "→";
            return (
              <tr key={m.text} className="border-t border-border">
                <td className="text-foreground">{(open || !sessionOnVps) && m.text}</td>
                <td
                  className={cn(
                    "text-center",
                    state === "exposed" ? "text-destructive" : "text-muted-foreground",
                  )}
                >
                  {open && (
                    <>
                      <span aria-hidden="true">{arrow}</span> {m.wire}{" "}
                      <span aria-hidden="true">{arrow}</span>
                    </>
                  )}
                </td>
                <td className="text-right text-foreground">
                  {(open || sessionOnVps) && m.text}
                </td>
              </tr>
            );
          })}
        </tbody>
      </table>
    </div>
  );
}

function PhaseStrip({
  phase,
  phases,
  columns,
}: {
  phase: number;
  phases: { label: string; detail?: string }[];
  columns: string;
}) {
  return (
    <ol className={cn("grid gap-x-1.5 gap-y-3 border-t border-border px-4 py-3 text-xs", columns)}>
      {phases.map((p, i) => {
        const current = i === phase;
        return (
          <li
            key={p.label}
            aria-current={current ? "step" : undefined}
            className={cn(
              "border-t-2 pt-1.5",
              current ? "border-primary" : i < phase ? "border-green" : "border-border",
            )}
          >
            <span
              className={cn(
                "block",
                current
                  ? "font-semibold text-primary"
                  : i < phase
                    ? "text-foreground"
                    : "text-muted-foreground",
              )}
            >
              {p.label}
            </span>
            {p.detail && <span className="text-muted-foreground">{p.detail}</span>}
          </li>
        );
      })}
    </ol>
  );
}

const quietButton =
  "flex min-h-11 items-center gap-2 rounded-md border border-border px-3 text-sm font-medium text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function Controls({ children }: { children: React.ReactNode }) {
  return (
    <div className="flex items-center justify-between gap-3 border-t border-border px-4 py-3">
      {children}
    </div>
  );
}

function ReplayButton({ onClick }: { onClick: () => void }) {
  return (
    <button type="button" onClick={onClick} className={quietButton}>
      <RefreshCw className="size-3.5" aria-hidden="true" />
      Replay
    </button>
  );
}
