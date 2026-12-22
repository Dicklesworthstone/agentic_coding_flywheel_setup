"use client";

import { Check, ChevronDown, Monitor, Server, X } from "lucide-react";
import type { ReactNode } from "react";
import { formatSshTarget } from "@/lib/commandBuilder";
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

/** A terminal prompt as it looks on screen. Stays dark in both themes; the
    `dark` island makes the nested tokens resolve to the dark palette instead
    of light-mode foreground on a near-black box. */
function Prompt({ children }: { children: ReactNode }) {
  return (
    <code className="dark inline-block max-w-full break-words rounded-md border border-border bg-background px-2.5 py-1 font-mono text-[0.8125rem] text-foreground">
      {children}
    </code>
  );
}

const inlineCode = "font-mono text-[length:max(0.9em,0.75rem)] text-foreground";

/**
 * Helps someone tell, from the prompt alone, whether the next command will run
 * on the server or on their own computer.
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
      <section>
        <h2 className="font-mono text-xl font-bold leading-tight tracking-[-0.03em] text-foreground">
          Are you on the VPS? Look at your prompt
        </h2>
        <p className="mt-2 max-w-[62ch] text-muted-foreground">
          This command has to run on your VPS, not on your laptop. The prompt is the text before the
          spot where you type, and it tells you which computer is listening.
        </p>

        <dl className="mt-4 divide-y divide-border border-y border-border">
          <div className="grid gap-x-6 gap-y-3 py-4 sm:grid-cols-[13rem_minmax(0,1fr)]">
            <dt className="flex items-start gap-2 font-semibold text-foreground">
              <Check className="mt-1 size-4 shrink-0 text-green" aria-hidden="true" />
              You&apos;re on the VPS
            </dt>
            <dd className="space-y-2 pl-6 text-sm text-muted-foreground sm:pl-0">
              <p className="flex flex-wrap items-center gap-2">
                <Prompt>
                  {sshUser}@vps:~{promptSuffix}
                </Prompt>
                or
                <Prompt>{alternatePrompt}</Prompt>
              </p>
              <p>Go ahead.</p>
            </dd>
          </div>
          <div className="grid gap-x-6 gap-y-3 py-4 sm:grid-cols-[13rem_minmax(0,1fr)]">
            <dt className="flex items-start gap-2 font-semibold text-foreground">
              <X className="mt-1 size-4 shrink-0 text-destructive" aria-hidden="true" />
              You&apos;re on your laptop
            </dt>
            <dd className="min-w-0 space-y-2 pl-6 text-sm text-muted-foreground sm:pl-0">
              <p className="flex flex-wrap items-center gap-2">
                <Prompt>C:\Users\YourName&gt;</Prompt>
                or
                <Prompt>yourname@YourMac ~ %</Prompt>
              </p>
              <p>
                Connect first with <code className={cn(inlineCode, "break-all")}>{sshCommand}</code>
                {windowsSshCommand !== sshCommand && (
                  <>
                    {" "}
                    (on Windows:{" "}
                    <code className={cn(inlineCode, "break-all")}>{windowsSshCommand}</code>)
                  </>
                )}
              </p>
            </dd>
          </div>
        </dl>
      </section>

      {/* Two Computers Explainer */}
      {showExplainer && <TwoComputersExplainer />}

      {/* Where Am I section */}
      {showWhereAmI && <WhereAmICheck />}
    </div>
  );
}

/**
 * Explains the "two computers" mental model for beginners
 */
export function TwoComputersExplainer({ className }: { className?: string }) {
  return (
    <section className={className}>
      <h2 className="font-mono text-xl font-bold leading-tight tracking-[-0.03em] text-foreground">
        You now have two computers
      </h2>
      <dl className="mt-4 grid gap-x-8 gap-y-4 sm:grid-cols-2">
        <div>
          <dt className="flex items-center gap-3 font-semibold text-foreground">
            <Monitor className="size-5 shrink-0 text-muted-foreground" aria-hidden="true" />
            Your computer
          </dt>
          <dd className="mt-1 pl-8 text-sm leading-relaxed text-muted-foreground">
            The Windows, Mac, or Linux machine in front of you. You open PowerShell or Terminal here
            to start the connection.
          </dd>
        </div>
        <div>
          <dt className="flex items-center gap-3 font-semibold text-foreground">
            <Server className="size-5 shrink-0 text-muted-foreground" aria-hidden="true" />
            Your VPS
          </dt>
          <dd className="mt-1 pl-8 text-sm leading-relaxed text-muted-foreground">
            A Linux server in a data center. Once you are connected, everything you type runs here,
            not on your laptop.
          </dd>
        </div>
      </dl>
      <p className="mt-4 max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
        <strong className="text-foreground">SSH</strong> is the link between them. It works like a
        phone call: you dial the server from your computer, and what you say is heard at the other
        end until you hang up.
      </p>
    </section>
  );
}

/**
 * Quick check to help users verify where they are
 */
export function WhereAmICheck({ className }: { className?: string }) {
  return (
    <details className={cn("group border-y border-border", className)}>
      <summary className="flex min-h-12 cursor-pointer list-none items-center justify-between gap-4 rounded-sm py-3 text-sm font-medium text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring [&::-webkit-details-marker]:hidden">
        <span>How do I know if I&apos;m connected to my VPS?</span>
        <ChevronDown
          className="size-4 shrink-0 text-muted-foreground transition-transform duration-200 group-open:rotate-180"
          aria-hidden="true"
        />
      </summary>
      <div className="space-y-5 pb-6 pt-1 text-sm leading-relaxed text-muted-foreground">
        <p>Look at your terminal prompt, the text before the spot where you type.</p>

        <div>
          <p className="font-semibold text-foreground">You are connected if you see:</p>
          <ul className="mt-2 list-disc space-y-1 pl-5">
            <li>
              <code className={inlineCode}>ubuntu@...</code> or{" "}
              <code className={inlineCode}>root@...</code>
            </li>
            <li>
              A name after the <code className={inlineCode}>@</code> that is your VPS&apos;s
              hostname. Run <code className={inlineCode}>hostname</code> to check; it should not be
              your laptop&apos;s name.
            </li>
            <li>A colorful prompt, if you ran the installer already</li>
          </ul>
        </div>

        <div>
          <p className="font-semibold text-foreground">
            You are still on your laptop if you see:
          </p>
          <ul className="mt-2 list-disc space-y-1 pl-5">
            <li>
              <code className={inlineCode}>C:\Users\YourName&gt;</code> (Windows Command Prompt)
            </li>
            <li>
              <code className={inlineCode}>PS C:\Users\YourName&gt;</code> (PowerShell)
            </li>
            <li>
              <code className={inlineCode}>yourname@YourMac ~ %</code> (Mac Terminal)
            </li>
            <li>
              <code className={inlineCode}>yourname@laptop:~$</code> (Linux laptop). A{" "}
              <code className={inlineCode}>$</code> alone does not mean you&apos;re on the VPS.
            </li>
            <li>Any mention of your laptop&apos;s name or your Windows, Mac, or Linux username</li>
          </ul>
        </div>

        <p>
          <strong className="text-foreground">Still not sure?</strong> Type{" "}
          <code className={inlineCode}>hostname</code> and press Enter. If it shows your
          laptop&apos;s name (like &quot;DESKTOP-ABC123&quot; or &quot;MacBook-Pro&quot;),
          you&apos;re not connected. If it shows something like &quot;vps-12345&quot;, you&apos;re
          on the VPS.
        </p>
      </div>
    </details>
  );
}
