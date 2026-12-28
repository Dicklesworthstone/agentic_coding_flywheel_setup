"use client";

import type { ReactNode } from "react";
import home from "@/components/home/home.module.css";
import { Spectrum } from "@/components/home/spectrum";
import { Jargon } from "@/components/jargon";
import { StepHeading } from "@/components/wizard/step-heading";
import { aiAgents, rootUser, ssh, vps } from "@/lib/page-terms/wizard";

// The headings of the wizard's steps, shared by each page and by the first
// screen the server sends (first-screen.tsx), so the two can't differ. Step 1
// (os-selection-view.tsx) and the optional Windows guide have theirs elsewhere:
// neither explains a term, so neither should load these.

export function InstallTerminalHeading() {
  return (
    <StepHeading
      title={
        <>
          Install a terminal <Spectrum>you&apos;ll love</Spectrum>
        </>
      }
      time="About 2 minutes"
    >
      It&apos;s the window you&apos;ll talk to your server through, so get a good one.
    </StepHeading>
  );
}

export function GenerateSSHKeyHeading() {
  return (
    <StepHeading
      title={
        <>
          Create your <Spectrum>SSH key</Spectrum>
        </>
      }
      time="About 2 minutes"
    >
      It gets you into your <Jargon term={vps}>VPS</Jargon> without a password, and keeps everybody else out.
    </StepHeading>
  );
}

export function RentVPSHeading() {
  return (
    <StepHeading
      title={
        <>
          Rent a <Spectrum>VPS</Spectrum>
        </>
      }
      time="About 10 minutes. Some providers check new accounts first, which can take hours."
    >
      A <Jargon term={vps}>VPS</Jargon> is a computer in a data center that never sleeps. Your{" "}
      <Jargon term={aiAgents}>coding agents</Jargon> will live there.
    </StepHeading>
  );
}

export function CreateVPSHeading({ existingServer = false }: { existingServer?: boolean }) {
  return (
    <StepHeading
      title={
        existingServer ? (
          <>
            Set up your <Spectrum>existing VPS</Spectrum>
          </>
        ) : (
          <>
            Create your <Spectrum>VPS instance</Spectrum>
          </>
        )
      }
      time="About 5 minutes"
    >
      {existingServer
        ? "Use the IP address and Linux release of the server where you plan to install ACFS."
        : "Now tell your provider to switch your server on. All you need from it is an IP address."}
    </StepHeading>
  );
}

export function SSHConnectHeading() {
  return (
    <StepHeading
      title={
        <>
          SSH <Spectrum>into your VPS</Spectrum>
        </>
      }
      time="About 1 minute"
    >
      Connect to your new <Jargon term={vps}>VPS</Jargon> for the first time, over{" "}
      <Jargon term={ssh}>SSH</Jargon>.
    </StepHeading>
  );
}

export function AccountsHeading() {
  return (
    <StepHeading
      title={
        <>
          Set up <Spectrum>your accounts</Spectrum>
        </>
      }
      time="5 to 10 minutes"
    >
      The tools you picked for your <Jargon term={vps}>VPS</Jargon> need accounts with these services. Signing in on
      the server can wait until everything is installed.
    </StepHeading>
  );
}

export function PreflightCheckHeading() {
  return (
    <StepHeading
      title={
        <>
          Pre-flight check <Spectrum>your VPS</Spectrum>
        </>
      }
      time="About 1 minute"
    >
      One command tells you whether your <Jargon term={vps}>VPS</Jargon> is ready, before anything gets installed.
    </StepHeading>
  );
}

export function RunInstallerHeading() {
  return (
    <StepHeading
      title={
        <>
          Run the Agent Flywheel <Spectrum>installer</Spectrum>
        </>
      }
      time="15 to 25 minutes, and another 30 to 60 for each Ubuntu release it has to upgrade"
    >
      This is the big one. A single command installs the profile you review below, with everything it needs.
    </StepHeading>
  );
}

export function ReconnectUbuntuHeading({ username = "ubuntu" }: { username?: string }) {
  return (
    <StepHeading
      title={
        <>
          Reconnect with <Spectrum>your SSH user</Spectrum>
        </>
      }
      time="About 1 minute"
    >
      If you ran the installer as <Jargon term={rootUser}>root</Jargon>, come back in as your normal user,{" "}
      <code className={home.code}>{username}</code>. That&apos;s where your new shell is.
    </StepHeading>
  );
}

export function VerifyKeyConnectionHeading() {
  return (
    <StepHeading
      title={
        <>
          Verify <span className="whitespace-nowrap">key-based</span> <Spectrum>connection</Spectrum>
        </>
      }
      time="About 1 minute"
    >
      Make sure your <Jargon term={ssh}>SSH</Jargon> key works, and you&apos;ll never need the password again.
    </StepHeading>
  );
}

export function StatusCheckHeading() {
  return (
    <StepHeading
      title={
        <>
          Agent Flywheel <Spectrum>status check</Spectrum>
        </>
      }
      time="1 minute, and about 2 for each tool you sign in to"
    >
      Let&apos;s see whether everything on your <Jargon term={vps}>VPS</Jargon> got installed properly.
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
