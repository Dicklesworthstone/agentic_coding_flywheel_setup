"use client";

import {
  Cloud,
  HardDrive,
  Key,
  KeyRound,
  Rocket,
  ShieldCheck,
  Sparkles,
  Stethoscope,
  Terminal,
  UserCheck,
  Users,
} from "lucide-react";
import type { ReactNode } from "react";
import { Jargon } from "@/components/jargon";
import { StepHeading } from "@/components/wizard/step-heading";
import { aiAgents, rootUser, ssh, vps } from "@/lib/page-terms/wizard";

// The headings of the wizard's steps, shared by each page and by the first
// screen the server sends (first-screen.tsx), so the two can't differ. Step 1
// (os-selection-view.tsx) and the optional Windows guide have theirs elsewhere:
// neither explains a term, so neither should load these.

export function InstallTerminalHeading() {
  return (
    <StepHeading icon={Terminal} title={<>Install a terminal you&apos;ll love</>} time="~2 min">
      A good terminal makes everything easier.
    </StepHeading>
  );
}

export function GenerateSSHKeyHeading() {
  return (
    <StepHeading icon={Key} title="Create your SSH key" time="~2 min">
      This is your secure &quot;login key&quot; for connecting to your{" "}
      <Jargon term={vps}>VPS</Jargon>.
    </StepHeading>
  );
}

export function RentVPSHeading() {
  return (
    <StepHeading
      icon={Cloud}
      title={
        <>
          Rent a{" "}
          <Jargon term={vps} gradientHeading>
            VPS
          </Jargon>
        </>
      }
      time="~10 min (+ provider account verification, sometimes hours)"
    >
      Pick a <Jargon term={vps}>VPS</Jargon> provider and rent a server. This is where your{" "}
      <Jargon term={aiAgents}>coding agents</Jargon> will live.
    </StepHeading>
  );
}

export function CreateVPSHeading({ existingServer = false }: { existingServer?: boolean }) {
  return (
    <StepHeading
      icon={HardDrive}
      title={
        existingServer ? (
          "Set up your existing VPS"
        ) : (
          <>
            Create your{" "}
            <Jargon term={vps} gradientHeading>
              VPS
            </Jargon>{" "}
            instance
          </>
        )
      }
      time="~5 min"
    >
      {existingServer
        ? "Use the IP address and Linux release of the server where you plan to install ACFS."
        : "Use your provider account to create the server that will run your development environment."}
    </StepHeading>
  );
}

export function SSHConnectHeading() {
  return (
    <StepHeading
      icon={Terminal}
      title={
        <>
          <Jargon term={ssh} gradientHeading>
            SSH
          </Jargon>{" "}
          into your{" "}
          <Jargon term={vps} gradientHeading>
            VPS
          </Jargon>
        </>
      }
      time="~1 min"
    >
      Connect to your new <Jargon term={vps}>VPS</Jargon> for the first time.
    </StepHeading>
  );
}

export function AccountsHeading() {
  return (
    <StepHeading icon={Users} title="Set up your accounts" time="~5-10 min">
      Set up accounts for the tools selected for your <Jargon term={vps}>VPS</Jargon>. You can wait
      until installation is complete to sign in.
    </StepHeading>
  );
}

export function PreflightCheckHeading() {
  return (
    <StepHeading icon={ShieldCheck} title="Pre-flight check your VPS" time="~1 min">
      Before installing, let&apos;s confirm your <Jargon term={vps}>VPS</Jargon> is ready.
    </StepHeading>
  );
}

export function RunInstallerHeading() {
  return (
    <div className="space-y-2">
      <div className="flex items-center gap-3">
        <div className="relative flex h-12 w-12 items-center justify-center rounded-xl bg-gradient-to-br from-primary/30 to-magenta/30 shadow-lg shadow-primary/20">
          <Rocket className="h-6 w-6 text-primary" />
          <Sparkles className="absolute -right-1 -top-1 h-4 w-4 text-amber animate-pulse" />
        </div>
        <div>
          <h1 className="bg-gradient-to-r from-primary via-foreground to-magenta bg-clip-text text-2xl font-bold tracking-tight text-transparent sm:text-3xl">
            Run the Agent Flywheel installer
          </h1>
          <p className="text-sm text-muted-foreground">
            15–25 min (+30–60 min per Ubuntu upgrade hop)
          </p>
        </div>
      </div>
      <p className="text-lg text-muted-foreground">
        One command installs the profile you review below, including its required dependencies.
      </p>
    </div>
  );
}

export function ReconnectUbuntuHeading({ username = "ubuntu" }: { username?: string }) {
  return (
    <StepHeading icon={UserCheck} title="Reconnect with your SSH user" time="~1 min">
      If you ran the installer as <Jargon term={rootUser}>root</Jargon>, reconnect as your normal
      SSH user (
      <code className="rounded bg-muted px-1.5 py-0.5 font-mono text-xs">{username}</code>) to get
      the full shell experience.
    </StepHeading>
  );
}

export function VerifyKeyConnectionHeading() {
  return (
    <StepHeading icon={KeyRound} title="Verify key-based connection" time="~1 min">
      Make sure your <Jargon term={ssh}>SSH</Jargon> key works so you never need the password again.
    </StepHeading>
  );
}

export function StatusCheckHeading() {
  return (
    <StepHeading icon={Stethoscope} title="Agent Flywheel status check" time="~1 min">
      Let&apos;s verify everything installed correctly on your <Jargon term={vps}>VPS</Jargon>.
    </StepHeading>
  );
}

const HEADINGS: Record<string, ReactNode> = {
  "install-terminal": <InstallTerminalHeading />,
  "generate-ssh-key": <GenerateSSHKeyHeading />,
  "rent-vps": <RentVPSHeading />,
  "create-vps": <CreateVPSHeading />,
  "ssh-connect": <SSHConnectHeading />,
  accounts: <AccountsHeading />,
  "preflight-check": <PreflightCheckHeading />,
  "run-installer": <RunInstallerHeading />,
  "reconnect-ubuntu": <ReconnectUbuntuHeading />,
  "verify-key-connection": <VerifyKeyConnectionHeading />,
  "status-check": <StatusCheckHeading />,
};

/** A step's heading as the step opens, or the one the step has given in its place. */
export function StepHeadingFor({ slug, children }: { slug: string; children?: ReactNode }) {
  return children ?? HEADINGS[slug] ?? null;
}
