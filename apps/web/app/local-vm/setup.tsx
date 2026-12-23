"use client";

import { ArrowUpRight, Check } from "lucide-react";
import Link from "next/link";
import { type CSSProperties, type ReactNode, useState } from "react";
import { CommandCard } from "@/components/command-card";
import home from "@/components/home/home.module.css";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { buildPreflightCommand, getLocalVmInstallation, LOCAL_VM_GUEST_PROBE } from "@/lib/commandBuilder";
import { cn } from "@/lib/utils";
import { ACFS_RECOMMENDED_UBUNTU, VPS_UBUNTU_IMAGE_OPTIONS } from "@/lib/vpsProviders";
import { Hypercube } from "./hypercube";
import styles from "./local-vm.module.css";

const HUES = ["#19dfe8", "#6f9bff", "#b98aff", "#ff7acb"];

function Step({ number, title, children }: { number: number; title: string; children: ReactNode }) {
  return (
    <li style={{ "--c": HUES[number - 1] } as CSSProperties}>
      <span aria-hidden="true">{number}</span>
      <div className="grid min-w-0 content-start gap-4">
        <h3>{title}</h3>
        {children}
      </div>
    </li>
  );
}

export function Setup({ children }: { children: ReactNode }) {
  const [guestOutput, setGuestOutput] = useState("");
  const [checked, setChecked] = useState(false);
  const guest = getLocalVmInstallation(guestOutput);
  const ready = guest !== null && checked;

  return (
    <div className={cn(home.gutter, styles.layout)}>
      <div className={styles.copy}>{children}</div>

      <div className={styles.side}>
        <Hypercube power={ready ? 1 : guest ? 0.5 : 0} />
        <p aria-hidden="true" className="select-none">
          {ready ? "Ready for my installer" : guest ? `Ubuntu ${guest.release} for ${guest.user}` : "Nothing in it yet"}
        </p>
      </div>

      <section className={styles.body} aria-labelledby="steps">
        <h2 id="steps" className={home.title}>
          Four steps, <Spectrum>all in the VM.</Spectrum>
        </h2>
        <ol className={cn(story.steps, "mt-10")}>
          <Step number={1} title="Open the VM's own console">
            <p>
              Make a VM in your virtualization app from an{" "}
              <a href="https://ubuntu.com/download/server" target="_blank" rel="noopener noreferrer" className={home.link}>
                Ubuntu Server image
                <ArrowUpRight className="ml-0.5 inline size-4" aria-hidden="true" />
              </a>
              . Pick Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS, let it onto the internet, and leave at least
              20 GB free once Ubuntu is on there.
            </p>
            <p>
              Sign in to it with the account you just made, the one with{" "}
              <code className={home.code}>sudo</code> rights. Then run this in that window, and keep the
              window open:
            </p>
            <CommandCard command={LOCAL_VM_GUEST_PROBE} description="Says which Ubuntu it is and who you are" />
            <label htmlFor="guest-output" className="mt-2 font-bold text-white">
              Paste the line it prints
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
              data-ok={guest ? "" : undefined}
              onChange={(event) => {
                setGuestOutput(event.target.value);
                setChecked(false);
              }}
              className={styles.input}
            />
            <div role="status" className={styles.verdict} data-ok={guest ? "" : undefined}>
              {guest ? (
                <>
                  <Check className="size-5" strokeWidth={3} aria-hidden="true" />
                  Ubuntu {guest.release} on {guest.architecture}, signed in as {guest.user}. That works.
                </>
              ) : (
                guestOutput.trim() !== "" &&
                "I can't use that line. Paste only what it printed, without the prompt, and make sure you're signed in as yourself and not as root."
              )}
            </div>
            <p id="guest-help" className={styles.small}>
              If it printed nothing, you&apos;re probably not in the VM&apos;s console. It has to be a VM
              with systemd, running Ubuntu {VPS_UBUNTU_IMAGE_OPTIONS.join(", ")} on x86_64 or aarch64.
            </p>
            {!guest && (
              <p className={styles.small}>
                The other three steps show up as you go, so nothing gets run in the wrong place.
              </p>
            )}
          </Step>

          {guest && (
            <Step number={2} title="See if it has what it needs">
              <CommandCard command={buildPreflightCommand(null)} description="Checks the disk, your privileges and the network" />
              <p>
                If it finds errors, fix them and run it again. If it only has warnings, read them before
                you go on.
              </p>
              <label className={styles.confirm}>
                <input type="checkbox" checked={checked} onChange={(event) => setChecked(event.target.checked)} />
                <span>
                  I&apos;m in my disposable Ubuntu {guest.release} VM as {guest.user}. It finished with
                  zero errors, and I&apos;ve read the warnings.
                </span>
              </label>
            </Step>
          )}

          {ready && (
            <>
              <Step number={3} title="Run my installer">
                <p>
                  This puts in the Minimal profile: the coding agents, the project tools and the terminal
                  tutorial. It sets up your account and shell, leaves Ubuntu {guest.release} as it is, and
                  gives the agents safe-mode permissions. It may ask for your{" "}
                  <code className={home.code}>sudo</code> password.
                </p>
                <CommandCard command={guest.command} description="Run it in the same console" />
                <p>
                  If it gets interrupted, sign in as the same user and run it again. It picks up where it
                  stopped.
                </p>
              </Step>
              <Step number={4} title="Check that it worked">
                <p>
                  Sign out of the console and back in as {guest.user}, so your new shell settings load.
                </p>
                <CommandCard command="acfs doctor" description="Checks every tool, and says how to fix what's wrong" />
                <CommandCard command="onboard" description="Starts the lessons in your terminal, once Doctor passes" />
                <p>
                  Then{" "}
                  <Link href="/learn/project-bootstrap" className={home.link}>
                    create your first project
                  </Link>
                  .
                </p>
              </Step>
            </>
          )}
        </ol>
      </section>
    </div>
  );
}
