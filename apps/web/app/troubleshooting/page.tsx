"use client";

import { ChevronDown } from "lucide-react";
import Link from "next/link";
import { type ReactNode, useCallback, useEffect, useState } from "react";
import { CommandCard } from "@/components/command-card";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { belowFilterBar, FilterBar, Highlight, NoMatches } from "@/components/tldr/filter-bar";
import { CodeBlock } from "@/components/ui/code-block";
import { buildRootKeyRepairCommand, buildUserKeyRepairCommand } from "@/lib/commandBuilder";
import { cn } from "@/lib/utils";

type IssueCategory = "ssh" | "installation" | "agents" | "provider";
type CategoryFilter = "all" | IssueCategory;
type CommandRunLocation = "vps" | "local";

interface TroubleshootingIssue {
  id: string;
  title: string;
  category: IssueCategory;
  /** What the reader sees, most recognisable first. "..." stands for text that varies. */
  symptoms: string[];
  causes: string[];
  solutions: Array<{
    title: string;
    steps: string[];
    command?: string;
    runLocation?: CommandRunLocation;
    /** Lines to put in a file, as opposed to a command to run. */
    file?: { name: string; content: string };
  }>;
  prevention?: string;
}

/** `tab` is the filter's label, `heading` the one above the group. */
const CATEGORIES: { id: IssueCategory; tab: string; heading: string }[] = [
  { id: "ssh", tab: "SSH", heading: "Connecting with SSH" },
  { id: "installation", tab: "Installation", heading: "Installation" },
  { id: "agents", tab: "Agents", heading: "Coding agents" },
  { id: "provider", tab: "Provider", heading: "VPS provider" },
];

const DEFAULT_TROUBLESHOOTING_USER = "ubuntu";
const TROUBLESHOOTING_HOST_PLACEHOLDER = "YOUR_VPS_IP";
const userKeyRepairCommand = buildUserKeyRepairCommand(
  DEFAULT_TROUBLESHOOTING_USER,
  TROUBLESHOOTING_HOST_PLACEHOLDER,
);
const rootKeyRepairCommand = buildRootKeyRepairCommand(
  DEFAULT_TROUBLESHOOTING_USER,
  TROUBLESHOOTING_HOST_PLACEHOLDER,
);

const ISSUES: TroubleshootingIssue[] = [
  {
    id: "ssh-connection-refused",
    title: "SSH connection refused",
    category: "ssh",
    symptoms: ["Error: Connection refused", "ssh: connect to host ... port 22: Connection refused"],
    causes: [
      "VPS is still starting up (not fully booted)",
      "SSH service not running on the VPS",
      "Firewall blocking port 22",
      "Wrong IP address",
    ],
    solutions: [
      {
        title: "Wait for the VPS to fully start",
        steps: [
          "New VPS instances can take 2-5 minutes to fully boot",
          "Check your VPS provider's dashboard to confirm status is 'Running'",
          "Wait another minute after the dashboard shows 'Running'",
        ],
      },
      {
        title: "Verify the IP address",
        steps: [
          "Double-check the IP in your VPS provider's dashboard",
          "Make sure you're not mixing up IPs from multiple VPS instances",
        ],
      },
      {
        title: "Check if port 22 is open",
        steps: [
          "Some providers require you to enable SSH in security settings",
          "Look for 'Security Groups' or 'Firewall Rules' in your provider's dashboard",
        ],
      },
    ],
    prevention: "Always wait for the VPS status to show 'Running' before attempting to connect.",
  },
  {
    id: "ssh-timeout",
    title: "SSH connection times out",
    category: "ssh",
    symptoms: ["Connection timed out", "SSH hangs without any response", "Operation timed out"],
    causes: [
      "Wrong IP address",
      "Firewall blocking your IP",
      "Network issues between you and the VPS",
      "VPS is in a region with poor connectivity to you",
    ],
    solutions: [
      {
        title: "Verify connectivity",
        steps: [
          "Try pinging the IP address to check basic connectivity",
          "If ping works but SSH doesn't, it's likely a firewall issue",
        ],
        command: "ping YOUR_VPS_IP",
        runLocation: "local",
      },
      {
        title: "Check your local network",
        steps: [
          "Try from a different network (e.g., mobile hotspot)",
          "Disable VPN if you're using one",
          "Check if your ISP or corporate firewall blocks port 22",
        ],
      },
    ],
    prevention: "Choose a VPS region geographically close to you for better connectivity.",
  },
  {
    id: "ssh-permission-denied",
    title: "Permission denied (publickey)",
    category: "ssh",
    symptoms: [
      "Permission denied (publickey)",
      "No more authentication methods to try",
      "Permission denied (publickey,keyboard-interactive)",
    ],
    causes: [
      "The installer did not finish adding the ACFS key to the configured SSH user",
      "Using root for a post-install key-based login instead of the configured SSH user",
      "SSH key file has wrong permissions",
      "Using wrong SSH key file",
    ],
    solutions: [
      {
        title: "Verify you're using the right username",
        steps: [
          "For post-install key logins, use ubuntu by default, not root",
          "If you configured a different SSH user, use that username instead",
          "For the first password login before installing, follow the wizard's root SSH step instead",
        ],
        command: "ssh -i ~/.ssh/acfs_ed25519 ubuntu@YOUR_VPS_IP",
        runLocation: "local",
      },
      {
        title: "Check SSH key permissions",
        steps: [
          "SSH keys must have restricted permissions (600 or 400)",
          "Run the chmod command to fix permissions",
        ],
        command: "chmod 600 ~/.ssh/acfs_ed25519",
        runLocation: "local",
      },
      {
        title: "Use password authentication first",
        steps: [
          "If you are still before the installer step, connect as root with the VPS password first",
          "If root login is disabled, connect as ubuntu and run sudo -i before continuing",
          "If sudo -i asks for a password, use the ubuntu Linux account password; if you only have the VPS root password, use the provider console or root SSH path instead",
          "Then run the installer so ACFS can set up key-based login for your normal SSH user",
        ],
      },
      {
        title: "Copy the ACFS key through ubuntu first",
        steps: [
          "If the installer finished but warned that no root SSH key was available, use the follow-up command printed in the installer summary",
          "This local command uses the ubuntu account and does not ask for the VPS root password",
          "This default troubleshooting command targets ubuntu; if you chose a different SSH user, use the personalized command from the installer summary or wizard handoff runbook",
        ],
        command: userKeyRepairCommand,
        runLocation: "local",
      },
      {
        title: "Use the root fallback if ubuntu still cannot connect",
        steps: [
          "Use this when the ubuntu repair command cannot connect or asks for a password you do not know",
          "This local command asks for the VPS root password once, then installs your ACFS public key for ubuntu",
          "This default troubleshooting command targets ubuntu; if you chose a different SSH user, use the personalized root-fallback command from the installer summary or wizard handoff runbook",
          "After it completes, retry the key-based SSH command for ubuntu or your configured SSH user",
        ],
        command: rootKeyRepairCommand,
        runLocation: "local",
      },
    ],
    prevention:
      "Use password authentication for the first root login, then follow the installer summary before switching to key-based SSH.",
  },
  {
    id: "session-disconnected",
    title: "SSH session disconnected",
    category: "ssh",
    symptoms: ["Connection reset by peer", "Broken pipe", "Session terminates unexpectedly"],
    causes: ["Network instability", "Idle timeout (no activity)", "VPS ran out of memory"],
    solutions: [
      {
        title: "Use tmux/ntm to persist sessions",
        steps: [
          "Always work inside a tmux session using ntm",
          "Even if disconnected, your work continues",
          "Just reconnect and reattach to your session",
        ],
        command: "ntm create myproject --panes=1",
        runLocation: "vps",
      },
      {
        title: "Configure SSH keep-alive",
        steps: [
          "Add ServerAliveInterval to your SSH config",
          "This sends periodic keep-alive packets",
        ],
      },
    ],
    prevention:
      "Always work inside tmux sessions. Use 'ntm create projectname --panes=1' (it reattaches if the session already exists) before starting work.",
  },
  {
    id: "ssh-host-key-changed",
    title: "Host key verification failed",
    category: "ssh",
    symptoms: [
      "WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!",
      "Host key verification failed",
      "Offending key in known_hosts",
    ],
    causes: [
      "You recreated your VPS but kept the same IP address",
      "The VPS was reinstalled with a new OS",
      "You're connecting to a different server with the same IP",
    ],
    solutions: [
      {
        title: "Remove the old host key (Mac/Linux)",
        steps: [
          "If you just recreated your VPS, this is expected",
          "Remove the old key and connect again",
          "You'll be prompted to accept the new key",
        ],
        command: "ssh-keygen -R YOUR_VPS_IP",
        runLocation: "local",
      },
      {
        title: "Remove the old host key (Windows)",
        steps: [
          "Open the known_hosts file in Notepad",
          "Delete the line containing your VPS IP",
          "Save and try connecting again",
        ],
        command: "notepad $HOME\\.ssh\\known_hosts",
        runLocation: "local",
      },
    ],
    prevention:
      "This warning is a security feature. Only remove old keys if you know why the key changed (e.g., VPS reinstall).",
  },
  {
    id: "ssh-too-many-auth",
    title: "Too many authentication failures",
    category: "ssh",
    symptoms: [
      "Too many authentication failures",
      "Received disconnect from host: Too many authentication failures",
      "Connection closed by remote host",
    ],
    causes: [
      "You have multiple SSH keys and the client tries them all",
      "Too many failed login attempts",
      "SSH agent has too many keys loaded",
    ],
    solutions: [
      {
        title: "Specify the exact key to use",
        steps: [
          "Tell SSH to only use your specific key file",
          "The IdentitiesOnly option prevents trying other keys",
        ],
        command: "ssh -i ~/.ssh/acfs_ed25519 -o IdentitiesOnly=yes ubuntu@YOUR_VPS_IP",
        runLocation: "local",
      },
      {
        title: "Clear SSH agent keys",
        steps: [
          "If you have many keys loaded in your SSH agent",
          "Clear them all and add only the one you need",
        ],
        command: "ssh-add -D && ssh-add ~/.ssh/acfs_ed25519",
        runLocation: "local",
      },
    ],
    prevention: "Use an SSH config file to specify which key to use for each server.",
  },
  {
    id: "ssh-slow-connection",
    title: "SSH connection is slow",
    category: "ssh",
    symptoms: [
      "Connection takes 30+ seconds",
      "Hangs after 'Connecting to...'",
      "Delays after password/key accepted",
    ],
    causes: [
      "DNS reverse lookup on the server",
      "GSSAPI authentication trying to connect to Kerberos",
      "Slow network route between you and VPS",
    ],
    solutions: [
      {
        title: "Disable GSSAPI authentication (quick fix)",
        steps: [
          "Add this option to skip Kerberos authentication",
          "This often fixes slow connections immediately",
        ],
        command: "ssh -o GSSAPIAuthentication=no ubuntu@YOUR_VPS_IP",
        runLocation: "local",
      },
      {
        title: "Make it permanent in SSH config",
        steps: ["Add this to the SSH config file on your computer"],
        file: {
          name: "~/.ssh/config",
          content: "Host *\n  GSSAPIAuthentication no\n  ServerAliveInterval 60",
        },
      },
    ],
    prevention: "Configure SSH options in ~/.ssh/config for persistent settings.",
  },
  {
    id: "install-curl-fails",
    title: "Installer download fails",
    category: "installation",
    symptoms: [
      "curl: (6) Could not resolve host",
      "curl: (7) Failed to connect",
      "404 Not Found when downloading installer",
    ],
    causes: [
      "DNS resolution issues on VPS",
      "GitHub is temporarily unreachable",
      "Network configuration problem",
    ],
    solutions: [
      {
        title: "Check DNS resolution",
        steps: ["Test if DNS is working", "If it fails, you may need to configure DNS manually"],
        command: "ping -c 3 github.com",
        runLocation: "vps",
      },
      {
        title: "Wait and retry",
        steps: ["GitHub occasionally has brief outages", "Wait a few minutes and try again"],
      },
    ],
  },
  {
    id: "installer-slow-network-cache",
    title: "Installer downloads time out on a slow network",
    category: "installation",
    symptoms: [
      "curl errors or timeout during installer execution",
      "Verified installer script downloads hanging or timing out",
      "Flaky VPS connection repeatedly interrupting installation",
    ],
    causes: [
      "VPS network route has low bandwidth or high latency to upstream CDNs",
      "Transient network drops interrupting live tool script downloads",
    ],
    solutions: [
      {
        title: "Re-run the installer",
        steps: [
          "The installer is checkpointed and idempotent",
          "Re-run the same one-line command; it will resume from the last completed phase",
        ],
        command:
          "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/install.sh | bash -s -- --yes --mode vibe",
        runLocation: "vps",
      },
      {
        title: "Build and transfer a verified installer cache",
        steps: [
          "Build the verified installer cache on a high-speed connected machine",
          "Transfer the cache directory to your VPS using scp",
          "Run the installer pointing to the local verified installer cache directory",
        ],
        command:
          "acfs installer-cache build --output /tmp/acfs-cache && scp -r /tmp/acfs-cache/acfs-installer-cache root@YOUR_VPS_IP:/tmp/acfs-installer-cache",
        runLocation: "local",
      },
      {
        title: "Run the installer with the cache on the VPS",
        steps: [
          "Run install.sh with --verified-installer-cache flag pointing to the transferred directory",
          "Note: VPS still requires basic internet access for APT packages and Cargo crates",
        ],
        command:
          "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/install.sh | bash -s -- --verified-installer-cache /tmp/acfs-installer-cache --yes --mode vibe",
        runLocation: "vps",
      },
    ],
    prevention:
      "Pre-building the verified installer cache avoids live entrypoint downloads during VPS installation.",
  },
  {
    id: "install-permission-denied",
    title: "Permission denied during installation",
    category: "installation",
    symptoms: [
      "Permission denied during installation",
      "Cannot write to /home/ubuntu",
      "sudo: command not found",
    ],
    causes: [
      "Installer was run from a non-root shell",
      "Incorrect sudo configuration",
      "Filesystem permissions issue",
    ],
    solutions: [
      {
        title: "Verify you're in a root shell",
        steps: [
          "Check your current user",
          "For the first install, the prompt should show root@...#",
          "If it shows ubuntu@...$, run sudo -i before continuing",
          "If sudo -i asks for a password, use the ubuntu Linux account password; if you only have the VPS root password, use the provider console or root SSH path instead",
        ],
        command: "whoami",
        runLocation: "vps",
      },
      {
        title: "Re-run the installer from root",
        steps: [
          "Run the ACFS install command only after you're in the root shell",
          "After the installer completes, reconnect as the configured SSH user (ubuntu by default) for daily work",
        ],
      },
    ],
  },
  {
    id: "install-disk-full",
    title: "Disk space exhausted",
    category: "installation",
    symptoms: [
      "No space left on device",
      "Cannot allocate memory",
      "Installation stops partway through",
    ],
    causes: [
      "VPS disk is too small",
      "Previous installation left junk files",
      "Log files consuming space",
    ],
    solutions: [
      {
        title: "Check available disk space",
        steps: ["View disk usage", "ACFS preflight requires at least 20GB free (40GB+ recommended)"],
        command: "df -h",
        runLocation: "vps",
      },
      {
        title: "Clean up if needed",
        steps: ["Clear apt cache", "Remove old log files"],
        command: "sudo apt clean && sudo journalctl --vacuum-time=1d",
        runLocation: "vps",
      },
    ],
    prevention: "Use a VPS with at least 40GB disk for comfortable development.",
  },
  {
    id: "p10k-wizard-stuck",
    title: "Powerlevel10k wizard appears",
    category: "installation",
    symptoms: [
      "Colorful terminal wizard appears on first login",
      "Prompts about font configuration",
      "Terminal looks different after installation",
    ],
    causes: ["This is normal: the P10k configuration wizard runs once"],
    solutions: [
      {
        title: "Skip or configure",
        steps: [
          "Press 'q' to quit and use ACFS defaults",
          "Or follow the prompts to customize your terminal appearance",
          "Either option is fine, because ACFS already set sensible defaults",
        ],
      },
    ],
    prevention: "This is expected on first login. Just press 'q' to skip if unsure.",
  },
  {
    id: "claude-auth-fail",
    title: "Claude Code authentication fails",
    category: "agents",
    symptoms: ["Authentication failed", "Invalid API key", "Unable to verify subscription"],
    causes: [
      "No active Claude subscription",
      "Authentication URL expired",
      "Browser blocking the auth redirect",
    ],
    solutions: [
      {
        title: "Complete the authentication flow",
        steps: [
          "Run 'claude auth login' in terminal",
          "Copy the URL displayed",
          "Open in your laptop's browser (not on VPS)",
          "Log in with your Claude account",
          "Paste the code the browser shows back into the terminal",
        ],
        command: "claude auth login",
        runLocation: "vps",
      },
      {
        title: "Check every agent's sign-in at once",
        steps: [
          "Run the readiness audit on the VPS",
          "It reports Claude Code, Codex, Antigravity and CAAM profile state without printing tokens",
          "Follow the next action it prints for each warning",
        ],
        command: "acfs agent-readiness",
        runLocation: "vps",
      },
      {
        title: "Check your subscription",
        steps: [
          "Verify you have an active Claude subscription",
          "Check your Pro/Max plan at claude.ai (Settings); console.anthropic.com covers API billing only",
        ],
      },
    ],
  },
  {
    id: "agent-rate-limited",
    title: "Agent rate limited",
    category: "agents",
    symptoms: ["Rate limit exceeded", "Too many requests", "429 error"],
    causes: [
      "Too many concurrent requests",
      "Hitting daily/monthly limits",
      "Multiple agents running simultaneously",
    ],
    solutions: [
      {
        title: "Wait and retry",
        steps: [
          "Rate limits usually reset within minutes",
          "Check your subscription tier's limits",
        ],
      },
      {
        title: "Reduce concurrent usage",
        steps: ["Don't run multiple AI sessions simultaneously", "Close unused agent sessions"],
      },
    ],
    prevention: "Monitor your API usage in each provider's dashboard.",
  },
  {
    id: "vps-provider-verification",
    title: "Provider account verification pending",
    category: "provider",
    symptoms: [
      "Account pending verification",
      "Cannot log into VPS provider dashboard",
      "Payment not processed",
    ],
    causes: [
      "New accounts often require identity verification",
      "Credit card verification still processing",
      "Email not verified",
    ],
    solutions: [
      {
        title: "Complete email verification",
        steps: [
          "Check your email inbox and spam folder",
          "Click the verification link from the provider",
          "Some providers require you to reply to a verification email",
        ],
      },
      {
        title: "Wait for payment processing",
        steps: [
          "New credit cards can take up to 24 hours to verify",
          "Prepaid cards may not be accepted",
          "Contact provider support if payment is stuck",
        ],
      },
      {
        title: "Check for an identity verification request",
        steps: [
          "Some providers (especially Contabo) require ID verification",
          "Check your email for requests for additional documents",
          "This is more common for new accounts with large orders",
        ],
      },
    ],
    prevention: "Use a verified payment method and respond promptly to verification emails.",
  },
];

/** Everything an issue says, for matching a search against. */
const SEARCHABLE = new Map(
  ISSUES.map((issue) => [
    issue.id,
    [
      issue.title,
      ...issue.symptoms,
      ...issue.causes,
      ...issue.solutions.flatMap((s) => [
        s.title,
        ...s.steps,
        s.command ?? "",
        s.file?.content ?? "",
      ]),
    ]
      .join(" ")
      .toLowerCase(),
  ]),
);

/**
 * Whether a symptom and a search are about the same message. People paste the
 * whole line from their terminal, which has their own host name and address in
 * it, so the line may contain the symptom rather than the other way round.
 */
function isSameMessage(symptom: string, needle: string): boolean {
  const message = symptom.toLowerCase();
  return (
    message.includes(needle) ||
    message.split("...").every((part) => needle.includes(part.trim()))
  );
}

/** Issues that match, with those whose title or message matches first. */
function searchIssues(issues: TroubleshootingIssue[], needle: string): TroubleshootingIssue[] {
  if (!needle) return issues;
  const isDirect = (issue: TroubleshootingIssue) =>
    [issue.title, ...issue.symptoms].some((text) => isSameMessage(text, needle));
  const direct = issues.filter(isDirect);
  const mentions = issues.filter(
    (issue) => !direct.includes(issue) && SEARCHABLE.get(issue.id)?.includes(needle),
  );
  return [...direct, ...mentions];
}

const inlineLink =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function IssueRow({ issue, query }: { issue: TroubleshootingIssue; query: string }) {
  const needle = query.trim().toLowerCase();
  // The message being searched for, or else the first one the title does not
  // already quote.
  const message =
    issue.symptoms.find((symptom) =>
      needle ? isSameMessage(symptom, needle) : symptom !== issue.title,
    ) ?? issue.symptoms[0];

  return (
    <details id={issue.id} className={cn("group border-b border-border", belowFilterBar)}>
      <summary className="grid cursor-pointer list-none grid-cols-[minmax(0,1fr)_1.25rem] items-start gap-x-4 rounded-sm py-3.5 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring [&::-webkit-details-marker]:hidden">
        <div className="min-w-0 lg:grid lg:grid-cols-[21rem_minmax(0,1fr)] lg:gap-x-10">
          <h3 className="font-semibold leading-6">
            <Highlight text={issue.title} query={query} />
          </h3>
          <p className="mt-0.5 font-mono text-[0.8125rem] leading-6 text-muted-foreground [overflow-wrap:anywhere] lg:mt-0">
            <Highlight text={message} query={query} />
          </p>
        </div>
        <ChevronDown
          className="mt-0.5 size-5 text-muted-foreground transition-transform group-open:rotate-180"
          aria-hidden="true"
        />
      </summary>

      <div className="grid gap-x-10 gap-y-7 pb-10 pt-2 lg:grid-cols-[21rem_minmax(0,1fr)] lg:grid-rows-[auto_1fr]">
        <div>
          <h4 className="text-sm font-semibold">Likely causes</h4>
          <ul className="mt-2 list-disc space-y-1.5 pl-4 text-[0.9375rem] leading-relaxed text-muted-foreground">
            {issue.causes.map((cause) => (
              <li key={cause}>{cause}</li>
            ))}
          </ul>
        </div>

        <div className="min-w-0 lg:col-start-2 lg:row-span-2 lg:row-start-1">
          <h4 className="text-sm font-semibold">
            {issue.solutions.length > 1 ? "Fixes, in the order to try them" : "Fix"}
          </h4>
          <ol className="mt-3 space-y-7">
            {issue.solutions.map((solution, index) => (
              <li key={solution.title} className="grid grid-cols-[1.5rem_minmax(0,1fr)]">
                <span aria-hidden="true" className="font-mono font-bold leading-6 text-primary">
                  {index + 1}
                </span>
                <div className="min-w-0">
                  <h5 className="font-semibold leading-6">{solution.title}</h5>
                  <ul className="mt-1.5 max-w-[42rem] list-disc space-y-1 pl-4 text-[0.9375rem] leading-relaxed text-muted-foreground">
                    {solution.steps.map((step) => (
                      <li key={step}>{step}</li>
                    ))}
                  </ul>
                  {solution.command && (
                    <CommandCard
                      command={solution.command}
                      runLocation={solution.runLocation}
                      className="mt-3"
                    />
                  )}
                  {solution.file && (
                    <CodeBlock
                      code={solution.file.content}
                      filename={solution.file.name}
                      className="mt-3"
                    />
                  )}
                </div>
              </li>
            ))}
          </ol>
          {issue.prevention && (
            <div className="mt-8 border-t border-border pt-5">
              <h4 className="text-sm font-semibold">Next time</h4>
              <p className="mt-1.5 max-w-[42rem] text-[0.9375rem] leading-relaxed text-muted-foreground">
                {issue.prevention}
              </p>
            </div>
          )}
        </div>

        <div>
          <h4 className="text-sm font-semibold">What you may see</h4>
          <ul className="mt-2 space-y-2 font-mono text-[0.8125rem] leading-relaxed text-muted-foreground [overflow-wrap:anywhere]">
            {issue.symptoms.map((symptom) => (
              <li key={symptom}>{symptom}</li>
            ))}
          </ul>
        </div>
      </div>
    </details>
  );
}

function HelpRow({ title, children }: { title: ReactNode; children: ReactNode }) {
  return (
    <div className="grid gap-x-8 gap-y-1 py-4 sm:grid-cols-[12rem_minmax(0,1fr)]">
      <dt>{title}</dt>
      <dd className="max-w-[42rem] leading-relaxed text-muted-foreground">{children}</dd>
    </div>
  );
}

export default function TroubleshootingPage() {
  const [query, setQuery] = useState("");
  const [category, setCategory] = useState<CategoryFilter>("all");

  const needle = query.trim().toLowerCase();
  const inCategory = ISSUES.filter((issue) => category === "all" || issue.category === category);
  const shown = searchIssues(inCategory, needle);

  const reset = useCallback(() => {
    setQuery("");
    setCategory("all");
  }, []);

  // /troubleshooting#ssh-timeout opens that problem, so a fix can be linked to.
  useEffect(() => {
    const open = (id: string) => {
      const entry = document.getElementById(id);
      if (!(entry instanceof HTMLDetailsElement)) return false;
      entry.open = true;
      entry.scrollIntoView({ block: "start" });
      return true;
    };
    const openFromHash = () => {
      const id = window.location.hash.slice(1);
      if (!ISSUES.some((issue) => issue.id === id) || open(id)) return;
      reset();
      // Two frames: one for React to render the full list, one for layout.
      requestAnimationFrame(() => requestAnimationFrame(() => open(id)));
    };
    openFromHash();
    window.addEventListener("hashchange", openFromHash);
    return () => window.removeEventListener("hashchange", openFromHash);
  }, [reset]);

  return (
    <>
      <SiteHeader themeable sticky={false} />
      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 pb-16 sm:px-8 sm:pb-24">
          <PageIntro title="Troubleshooting" className="pb-6 sm:pb-8">
            Paste the error you see, or look for the problem below. Every command says whether to
            run it on your computer or on the server.
          </PageIntro>

          <FilterBar
            query={query}
            onQueryChange={setQuery}
            searchLabel="Search troubleshooting issues"
            placeholder="Paste an error message"
            filterLabel="Problem category"
            options={[
              { id: "all", label: "All" },
              ...CATEGORIES.map(({ id, tab }) => ({ id, label: tab })),
            ]}
            active={category}
            onSelect={setCategory}
            status={needle || category !== "all" ? `${shown.length} of ${ISSUES.length}` : ""}
          />

          {shown.length === 0 ? (
            <NoMatches action="Show every problem" onReset={reset}>
              Nothing matches that. Try a few words from the middle of the message, without your
              own host name or IP address.
            </NoMatches>
          ) : needle ? (
            <section aria-labelledby="matches-heading" className="pt-2">
              <h2 id="matches-heading" className="sr-only">
                Matching problems
              </h2>
              {shown.map((issue) => (
                <IssueRow key={issue.id} issue={issue} query={query} />
              ))}
            </section>
          ) : (
            CATEGORIES.map(({ id, heading }) => {
              const issues = shown.filter((issue) => issue.category === id);
              if (issues.length === 0) return null;
              return (
                <section key={id} aria-labelledby={`${id}-heading`} className="mt-8 sm:mt-10">
                  <h2
                    id={`${id}-heading`}
                    className="border-b border-border pb-3 font-mono text-xl font-bold tracking-tight"
                  >
                    {heading}
                  </h2>
                  {issues.map((issue) => (
                    <IssueRow key={issue.id} issue={issue} query={query} />
                  ))}
                </section>
              );
            })
          )}
        </div>

        <section aria-labelledby="stuck-heading" className="border-t border-border">
          <div className="mx-auto grid max-w-6xl gap-x-12 gap-y-6 px-5 py-14 sm:px-8 sm:py-20 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
            <h2
              id="stuck-heading"
              className="font-mono text-3xl font-bold leading-[1.15] tracking-[-0.04em]"
            >
              Still stuck?
            </h2>
            <dl className="divide-y divide-border border-y border-border">
              <HelpRow
                title={
                  <a
                    href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues"
                    target="_blank"
                    rel="noopener noreferrer"
                    className={inlineLink}
                  >
                    GitHub Issues
                  </a>
                }
              >
                Search what others have reported, or open an issue with the exact error and the
                command you ran.
              </HelpRow>
              <HelpRow
                title={
                  <Link href="/glossary" className={inlineLink}>
                    Glossary
                  </Link>
                }
              >
                Look up a word you do not recognize.
              </HelpRow>
              <HelpRow
                title={
                  <Link href="/learn" className={inlineLink}>
                    Learning Hub
                  </Link>
                }
              >
                Guided lessons on the terminal, SSH, tmux and the agents.
              </HelpRow>
            </dl>
          </div>
        </section>
      </main>
      <SiteFooter />
    </>
  );
}
