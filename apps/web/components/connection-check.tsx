"use client";

import { Check, Monitor, Server, X } from "lucide-react";
import type { ReactNode } from "react";
import { DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import styles from "@/components/wizard/wizard.module.css";
import { formatSshTarget } from "@/lib/sshCommands";
import { cn } from "@/lib/utils";

interface ConnectionCheckProps {
  /** The VPS IP address to show in examples */
  vpsIP?: string;
  /** The SSH username to show in reconnect examples */
  sshUser?: string;
  /** Whether the reconnect example should use the generated SSH key */
  useIdentityFile?: boolean;
  /** Additional class names */
  className?: string;
  /** Whether to show the "Two Computers" explainer */
  showExplainer?: boolean;
  /** Whether to show the "Where Am I?" section */
  showWhereAmI?: boolean;
}

const CURSOR = <span className="animate-pulse">▍</span>;

/**
 * Helps visitors see whether they're connected to their VPS before they run a
 * command there: the two prompts side by side, and how to get to the right one.
 */
export function ConnectionCheck({
  vpsIP = "YOUR_VPS_IP",
  sshUser = "ubuntu",
  useIdentityFile = true,
  className,
  showExplainer = false,
  showWhereAmI = true,
}: ConnectionCheckProps) {
  const sshTarget = formatSshTarget(sshUser, vpsIP);
  const promptSuffix = sshUser === "root" ? "#" : "$";
  const alternatePrompt = sshUser === "root" ? "ubuntu@vps:~$" : "root@vps:~#";
  const sshCommand = useIdentityFile
    ? `ssh -i ~/.ssh/acfs_ed25519 ${sshTarget}`
    : `ssh ${sshTarget}`;
  // PowerShell expands `$HOME`; `%USERPROFILE%` is cmd.exe syntax that
  // PowerShell passes through literally (ssh then reports "no such identity"
  // and falls back to password auth). Matches the generate-ssh-key step.
  const windowsSshCommand = useIdentityFile
    ? `ssh -i $HOME\\.ssh\\acfs_ed25519 ${sshTarget}`
    : `ssh ${sshTarget}`;

  return (
    <div className={cn("space-y-6", className)}>
      {showExplainer && <TwoComputersExplainer className="pt-3" />}

      <div className="space-y-4">
        <p className={styles.text}>
          The next command runs on your <strong>VPS</strong>. On your own computer it fails. So look at the prompt
          in your terminal first:
        </p>
        <div className="grid gap-4 sm:grid-cols-2">
          <PromptExample
            icon={<Check aria-hidden="true" className="size-5 flex-none text-green" strokeWidth={3} />}
            title="You're on the VPS"
            prompts={[`${sshUser}@vps:~${promptSuffix}`, alternatePrompt]}
            className="text-green"
          />
          <PromptExample
            icon={<X aria-hidden="true" className="size-5 flex-none text-destructive" strokeWidth={3} />}
            title="You're still on your computer"
            prompts={["C:\\Users\\YourName>", "yourname@YourMac ~ %"]}
            className="text-muted-foreground"
          />
        </div>
        <p className={styles.text}>Not connected? Run this first:</p>
        <CommandCard
          command={sshCommand}
          windowsCommand={windowsSshCommand}
          description="Connect to your VPS"
          runLocation="local"
        />
      </div>

      {showWhereAmI && <WhereAmICheck />}
    </div>
  );
}

function PromptExample({
  icon,
  title,
  prompts,
  className,
}: {
  icon: ReactNode;
  title: string;
  prompts: string[];
  className: string;
}) {
  return (
    <div className="min-w-0 space-y-2.5">
      <p className="flex items-center gap-2 font-semibold text-white">
        {icon}
        {title}
      </p>
      <OutputPreview>
        {prompts.map((prompt) => (
          <p key={prompt} className="whitespace-nowrap">
            <span className={className}>{prompt}</span> {CURSOR}
          </p>
        ))}
      </OutputPreview>
    </div>
  );
}

/**
 * The two computers and the connection between them, in the colors that every
 * command has: amber runs on your own computer, cyan on the VPS.
 */
export function TwoComputersExplainer({ vpsIP, className }: { vpsIP?: string; className?: string }) {
  return (
    <div className={cn("space-y-6", className)}>
      <div className="grid grid-cols-[minmax(0,7.5rem)_minmax(1.5rem,1fr)_minmax(0,7.5rem)] text-center sm:grid-cols-[12rem_minmax(0,1fr)_12rem]">
        <Computer
          icon={<Monitor aria-hidden="true" />}
          light="bg-[radial-gradient(circle_at_34%_28%,#fff,#ffd08a_24%,#ffb04a_62%,#c9690a)] shadow-[0_0_44px_-2px_rgb(255_176_74/0.75)]"
          name="Your computer"
        >
          Windows, Mac or Linux
        </Computer>
        <div className="flex h-20 items-center sm:h-24">
          <div className="relative h-1 w-full bg-gradient-to-r from-amber-400 to-cyan-400 shadow-[0_0_26px_1px_rgb(150_160_255/0.65)]">
            <span className="absolute inset-0 overflow-hidden" aria-hidden="true">
              <span className="absolute inset-0 animate-shimmer-sweep bg-gradient-to-r from-transparent via-white to-transparent" />
            </span>
            <span className="absolute left-1/2 top-1/2 -translate-1/2 rounded-full bg-white px-2.5 py-0.5 font-mono text-sm font-extrabold text-[#05060f] sm:px-3.5 sm:py-1 sm:text-base">
              SSH
            </span>
          </div>
        </div>
        <Computer
          icon={<Server aria-hidden="true" />}
          light="bg-[radial-gradient(circle_at_34%_28%,#fff,#a6f8fb_24%,#19dfe8_62%,#0a8f9c)] shadow-[0_0_44px_-2px_rgb(25_223_232/0.75)]"
          name="Your VPS"
        >
          {vpsIP ? <span className="break-all font-mono text-cyan-300">{vpsIP}</span> : "Linux, in a data center"}
        </Computer>
      </div>
      <p className={styles.text}>
        <strong>SSH</strong> is like a phone call between the two. You start it in the terminal on your own computer.
        Once you&apos;re connected, everything you type in that window happens on the VPS.
      </p>
      <p className={styles.text}>
        So every command here says where it goes: <strong className="!text-amber-400">amber</strong> ones run on your
        computer, <strong className="!text-cyan-400">cyan</strong> ones on the VPS.
      </p>
    </div>
  );
}

function Computer({
  icon,
  light,
  name,
  children,
}: {
  icon: ReactNode;
  light: string;
  name: string;
  children: ReactNode;
}) {
  return (
    <div className="flex min-w-0 flex-col items-center">
      <span
        className={cn(
          "flex size-20 items-center justify-center rounded-full text-[#05060f] sm:size-24 [&>svg]:size-9 sm:[&>svg]:size-11",
          light,
        )}
      >
        {icon}
      </span>
      <strong className="mt-4 text-lg leading-snug">{name}</strong>
      <span className="mt-0.5 leading-snug text-muted-foreground">{children}</span>
    </div>
  );
}

const LOCAL_PROMPTS = [
  { prompt: "C:\\Users\\YourName>", where: "Command Prompt on Windows" },
  { prompt: "PS C:\\Users\\YourName>", where: "PowerShell on Windows" },
  { prompt: "yourname@YourMac ~ %", where: "Terminal on a Mac" },
  { prompt: "yourname@laptop:~$", where: "a laptop with Linux" },
];

/** How to tell the two computers apart by the prompt. */
export function WhereAmICheck({ className }: { className?: string }) {
  return (
    <DetailsSection summary="How do I know if I'm connected to my VPS?" className={className}>
      <div className={cn(styles.text, "space-y-5")}>
        <p>Look at the prompt, the text before the place where you type.</p>
        <dl className={styles.facts}>
          <div>
            <dt>
              <span className="text-green">You&apos;re connected</span>
            </dt>
            <dd>
              It says <code>ubuntu@</code> or <code>root@</code>, and then the name of the VPS, not the one of your
              laptop. After the installer it&apos;s colorful too.
            </dd>
          </div>
          <div>
            <dt>
              <span className="text-destructive">You&apos;re on your computer</span>
            </dt>
            <dd>
              It has your own user name in it, or your laptop&apos;s name:
              <ul className="mt-2 space-y-1.5">
                {LOCAL_PROMPTS.map(({ prompt, where }) => (
                  <li key={prompt}>
                    <code>{prompt}</code> {where}
                  </li>
                ))}
              </ul>
              <p className="mt-2">
                A <code>$</code> at the end alone doesn&apos;t mean that you&apos;re on the VPS.
              </p>
            </dd>
          </div>
        </dl>
        <p>
          Still not sure? Type <code>hostname</code> and press <kbd>Enter</kbd>. Something like &quot;vps-12345&quot;
          is the VPS. Something like &quot;DESKTOP-ABC123&quot; or &quot;MacBook-Pro&quot; is your own computer.
        </p>
      </div>
    </DetailsSection>
  );
}
