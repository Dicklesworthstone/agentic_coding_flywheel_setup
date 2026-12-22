"use client";

import Link from "next/link";
import { useState } from "react";
import { CommandCard } from "@/components/command-card";
import { buildPreflightCommand, getLocalVmInstallation, LOCAL_VM_GUEST_PROBE } from "@/lib/commandBuilder";
import { ACFS_RECOMMENDED_UBUNTU, VPS_UBUNTU_IMAGE_OPTIONS } from "@/lib/vpsProviders";

export default function LocalVmPage() {
  const [guestOutput, setGuestOutput] = useState("");
  const [checked, setChecked] = useState(false);
  const guest = getLocalVmInstallation(guestOutput);

  return (
    <main id="main-content" tabIndex={-1} className="mx-auto max-w-3xl space-y-10 px-5 py-12">
      <header className="space-y-3">
        <Link href="/wizard/os-selection" className="text-sm text-primary underline">Back to VPS setup</Link>
        <h1 className="text-3xl font-bold tracking-tight">Set up a local Ubuntu virtual machine</h1>
        <p>Run ACFS inside a fresh, disposable VM on your computer. You can use the guest console from installation through your first project.</p>
      </header>

      <section className="space-y-4" aria-labelledby="guest-heading">
        <h2 id="guest-heading" className="text-xl font-semibold">1. Open the Ubuntu guest console</h2>
        <p>
          Create a VM in your virtualization app using an <a href="https://ubuntu.com/download/server" className="text-primary underline">Ubuntu Server image</a>.
          Choose Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS, provide internet access and leave at least 20 GB free after installing Ubuntu.
          Sign in inside the VM as the regular account you created with sudo access. Keep this console open.
        </p>
        <CommandCard command={LOCAL_VM_GUEST_PROBE} description="Read the guest release, architecture and login name inside the VM" />
        <label htmlFor="guest-output" className="block font-medium">Paste the single line printed by the guest check</label>
        <input id="guest-output" type="text" value={guestOutput} maxLength={128}
          autoComplete="off" spellCheck={false} placeholder={`ubuntu ${ACFS_RECOMMENDED_UBUNTU} aarch64 dev`}
          aria-describedby="guest-help"
          onChange={(event) => { setGuestOutput(event.target.value); setChecked(false); }}
          className="w-full rounded-md border border-border bg-background px-3 py-2 font-mono"
        />
        <p id="guest-help" className="text-sm text-muted-foreground">
          The guest check recognizes virtual machines with systemd. For blank output, check that you opened a VM console.
          This guide supports Ubuntu {VPS_UBUNTU_IMAGE_OPTIONS.join(", ")} on x86_64 and aarch64.
        </p>
        {guestOutput && !guest && <p role="status">Use a supported Ubuntu guest and a regular, non-root account. Paste only the output line, without the shell prompt.</p>}
      </section>

      {guest && <section className="space-y-4" aria-labelledby="preflight-heading">
        <h2 id="preflight-heading" className="text-xl font-semibold">2. Check the VM before installation</h2>
        <CommandCard command={buildPreflightCommand(null)} description="Check disk space, privileges and network access in the guest" />
        <p>Read the final result. Fix any errors and run the check again. Review any warnings before continuing.</p>
        <label className="flex items-start gap-3 rounded-md border border-border p-4">
          <input type="checkbox" checked={checked} onChange={(event) => setChecked(event.target.checked)} className="mt-1" />
          I am in my disposable Ubuntu {guest.release} VM as {guest.user}. Preflight finished with zero errors, and I have reviewed its warnings.
        </label>
      </section>}

      {guest && checked && <>
        <section className="space-y-4" aria-labelledby="install-heading">
          <h2 id="install-heading" className="text-xl font-semibold">3. Install the Minimal profile in safe mode</h2>
          <p>
            ACFS installs the Minimal profile and its dependencies in the guest, including coding agents, project tools and the terminal tutorial.
            It configures your guest account and shell, keeps Ubuntu {guest.release}, and uses the safe-mode agent permissions.
            The installer can ask for the guest account&apos;s sudo password.
          </p>
          <CommandCard command={guest.command} description="Run the installer in the same VM console" />
          <p>If installation is interrupted, return to this guest as the same user and rerun the command to resume.</p>
        </section>
        <section className="space-y-4" aria-labelledby="verify-heading">
          <h2 id="verify-heading" className="text-xl font-semibold">4. Verify the installation and start onboarding</h2>
          <p>After installation finishes, log out of the VM console and sign back in as {guest.user} to load the new shell settings.</p>
          <CommandCard command="acfs doctor" description="Check your installed tools and review any reported fixes" />
          <CommandCard command="onboard" description="Start the interactive terminal lessons when Doctor passes" />
          <Link href="/learn/project-bootstrap" className="inline-block text-primary underline">Create your first project</Link>
        </section>
      </>}
    </main>
  );
}
