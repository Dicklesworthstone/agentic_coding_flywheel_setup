"use client";

import { ArrowLeft } from "lucide-react";
import Link from "next/link";
import { type ReactNode, useState } from "react";
import { CommandCard } from "@/components/command-card";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { Checkbox } from "@/components/ui/checkbox";
import { buildPreflightCommand, getLocalVmInstallation, LOCAL_VM_GUEST_PROBE } from "@/lib/commandBuilder";
import { ACFS_RECOMMENDED_UBUNTU, VPS_UBUNTU_IMAGE_OPTIONS } from "@/lib/vpsProviders";

const inlineLink =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function Step({ id, title, children }: { id: string; title: string; children: ReactNode }) {
  return (
    <section
      aria-labelledby={id}
      className="grid gap-x-12 gap-y-4 border-t border-border py-10 sm:py-12 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]"
    >
      <h2 id={id} className="font-mono text-xl font-bold leading-snug tracking-tight lg:pr-6">
        {title}
      </h2>
      <div className="min-w-0 max-w-[44rem] space-y-5 leading-relaxed text-muted-foreground">
        {children}
      </div>
    </section>
  );
}

export default function LocalVmPage() {
  const [guestOutput, setGuestOutput] = useState("");
  const [checked, setChecked] = useState(false);
  const guest = getLocalVmInstallation(guestOutput);

  return (
    <>
      <SiteHeader themeable />
      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 pb-10 sm:px-8 sm:pb-16">
          <PageIntro title="Set up a local Ubuntu virtual machine">
            Run ACFS inside a fresh, disposable VM on your computer. You can use the guest console
            from installation through your first project.
            <Link
              href="/wizard/os-selection"
              className={`${inlineLink} mt-3 flex min-h-11 w-fit items-center gap-2 text-base`}
            >
              <ArrowLeft className="size-4" aria-hidden="true" />
              Back to VPS setup
            </Link>
          </PageIntro>

          <Step id="guest-heading" title="1. Open the Ubuntu guest console">
            <p>
              Create a VM in your virtualization app using an{" "}
              <a href="https://ubuntu.com/download/server" className={inlineLink}>
                Ubuntu Server image
              </a>
              . Choose Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS, provide internet access and leave at
              least 20 GB free after installing Ubuntu. Sign in inside the VM as the regular account
              you created with sudo access. Keep this console open.
            </p>
            <CommandCard
              command={LOCAL_VM_GUEST_PROBE}
              description="Read the guest release, architecture and login name inside the VM"
            />
            <div className="space-y-2">
              <label htmlFor="guest-output" className="block font-medium text-foreground">
                Paste the single line printed by the guest check
              </label>
              <input
                id="guest-output"
                type="text"
                value={guestOutput}
                maxLength={128}
                autoComplete="off"
                autoCapitalize="none"
                spellCheck={false}
                placeholder={`ubuntu ${ACFS_RECOMMENDED_UBUNTU} aarch64 dev`}
                aria-describedby="guest-help"
                onChange={(event) => {
                  setGuestOutput(event.target.value);
                  setChecked(false);
                }}
                className="h-12 w-full rounded-lg border border-border bg-card px-4 font-mono text-base text-foreground transition-colors placeholder:text-muted-foreground hover:border-muted-foreground/60"
              />
              {guestOutput && (
                <p role="status" className={guest ? "text-green" : "text-amber"}>
                  {guest
                    ? `Ubuntu ${guest.release}, signed in as ${guest.user}. Continue with step 2.`
                    : "Use a supported Ubuntu guest and a regular, non-root account. Paste only the output line, without the shell prompt."}
                </p>
              )}
              <p id="guest-help" className="text-sm leading-relaxed">
                The guest check recognizes virtual machines with systemd. For blank output, check
                that you opened a VM console. This guide supports Ubuntu{" "}
                {VPS_UBUNTU_IMAGE_OPTIONS.join(", ")} on x86_64 and aarch64.
              </p>
            </div>
          </Step>

          {guest ? (
            <Step id="preflight-heading" title="2. Check the VM before installation">
              <CommandCard
                command={buildPreflightCommand(null)}
                description="Check disk space, privileges and network access in the guest"
              />
              <p>
                Read the final result. Fix any errors and run the check again. Review any warnings
                before continuing.
              </p>
              <label
                htmlFor="preflight-passed"
                className="flex cursor-pointer items-start gap-3 rounded-lg border border-border p-4 text-foreground"
              >
                <Checkbox
                  id="preflight-passed"
                  checked={checked}
                  onCheckedChange={(value) => setChecked(value === true)}
                  className="mt-0.5"
                />
                <span className="min-w-0">
                  I am in my disposable Ubuntu {guest.release} VM as {guest.user}. Preflight finished
                  with zero errors, and I have reviewed its warnings.
                </span>
              </label>
            </Step>
          ) : (
            <p className="border-t border-border py-10 leading-relaxed text-muted-foreground">
              The remaining steps appear here once the guest check is recognized: check the VM,
              install, then verify the installation.
            </p>
          )}

          {guest && checked && (
            <>
              <Step id="install-heading" title="3. Install the Minimal profile in safe mode">
                <p>
                  ACFS installs the Minimal profile and its dependencies in the guest, including
                  coding agents, project tools and the terminal tutorial. It configures your guest
                  account and shell, keeps Ubuntu {guest.release}, and uses the safe-mode agent
                  permissions. The installer can ask for the guest account&apos;s sudo password.
                </p>
                <CommandCard
                  command={guest.command}
                  description="Run the installer in the same VM console"
                />
                <p>
                  If installation is interrupted, return to this guest as the same user and rerun the
                  command to resume.
                </p>
              </Step>
              <Step id="verify-heading" title="4. Verify the installation and start onboarding">
                <p>
                  After installation finishes, log out of the VM console and sign back in as{" "}
                  {guest.user} to load the new shell settings.
                </p>
                <CommandCard
                  command="acfs doctor"
                  description="Check your installed tools and review any reported fixes"
                />
                <CommandCard
                  command="onboard"
                  description="Start the interactive terminal lessons when Doctor passes"
                />
                <p>
                  Then{" "}
                  <Link href="/learn/project-bootstrap" className={inlineLink}>
                    create your first project
                  </Link>
                  .
                </p>
              </Step>
            </>
          )}
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
