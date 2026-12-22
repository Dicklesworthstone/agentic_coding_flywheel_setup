"use client";

import { DetailsSection } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import { Code } from "@/components/wizard/inline";
import { STEP_HEADING } from "@/components/wizard/step-header";
import {
  buildRootSessionKeyRepairCommand,
  formatSshTarget,
  SSH_KEY_PATH_UNIX,
  SSH_KEY_PATH_WINDOWS_POWERSHELL,
  SSH_PUBLIC_KEY_PATH_WINDOWS_POWERSHELL,
} from "@/lib/commandBuilder";

export function ExistingServerReconnect({ username, host }: { username: string; host: string }) {
  const target = formatSshTarget(username, host);
  const ssh = "ssh -o IdentitiesOnly=yes -o PreferredAuthentications=publickey -i";
  return (
    <section className="space-y-4 pt-4">
      <div>
        <h2 className={STEP_HEADING}>Test the new login in a second terminal</h2>
        <p className="mt-2 max-w-[62ch] text-muted-foreground">
          Keep your working admin session open. On your laptop, open another terminal and test the
          dedicated ACFS key for <strong className="text-foreground">{username}</strong>.
        </p>
      </div>
      <CommandCard
        command={`${ssh} ${SSH_KEY_PATH_UNIX} ${target}`}
        windowsCommand={`${ssh} ${SSH_KEY_PATH_WINDOWS_POWERSHELL} ${target}`}
        description={`Connect to the VPS as ${username} with the ACFS key`}
        runLocation="local"
      />
      <p className="max-w-[62ch] text-muted-foreground">
        After the new login succeeds, run <Code>whoami</Code> and check it prints{" "}
        <Code>{username}</Code>.
      </p>
      <DetailsSection summary="If SSH says permission denied">
        <div className="space-y-4 text-sm leading-relaxed text-muted-foreground">
          <p>
            A sudo admin&apos;s existing key may belong to a different account. In your original
            root shell, run the command below. It waits for one public key.
          </p>
          <CommandCard
            command={buildRootSessionKeyRepairCommand(username)}
            description={`Authorize the ACFS public key for ${username}`}
            runLocation="vps"
          />
          <p>
            On the laptop, display the public key. Copy the complete output line, paste it into the
            waiting root shell and press Enter. Retry the login in your second terminal.
          </p>
          <CommandCard
            command="cat ~/.ssh/acfs_ed25519.pub"
            windowsCommand={`Get-Content ${SSH_PUBLIC_KEY_PATH_WINDOWS_POWERSHELL}`}
            description="Display the public key on your laptop"
            runLocation="local"
          />
        </div>
      </DetailsSection>
    </section>
  );
}
