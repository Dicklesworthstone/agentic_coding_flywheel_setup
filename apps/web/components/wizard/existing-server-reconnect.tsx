"use client";

import { DetailsSection } from "@/components/alert-card";
import { CommandCard } from "@/components/command-card";
import styles from "@/components/wizard/wizard.module.css";
import {
  buildRootSessionKeyRepairCommand,
  formatSshTarget,
  SSH_KEY_PATH_UNIX,
  SSH_PUBLIC_KEY_PATH_WINDOWS_POWERSHELL,
  SSH_KEY_PATH_WINDOWS_POWERSHELL,
} from "@/lib/sshCommands";

export function ExistingServerReconnect({ username, host }: { username: string; host: string }) {
  const target = formatSshTarget(username, host);
  const ssh = "ssh -o IdentitiesOnly=yes -o PreferredAuthentications=publickey -i";
  return (
    <section className={styles.section}>
      <h2>Test the new login in a second terminal</h2>
      <p>
        Keep the terminal where you&apos;re the admin open. On your laptop, open another one and check that the ACFS
        key lets you in as <strong>{username}</strong>.
      </p>
      <CommandCard
        command={`${ssh} ${SSH_KEY_PATH_UNIX} ${target}`}
        windowsCommand={`${ssh} ${SSH_KEY_PATH_WINDOWS_POWERSHELL} ${target}`}
        description={`Connect to the VPS as ${username} with the ACFS key`}
        runLocation="local"
      />
      <p>
        When you&apos;re in, run <code>whoami</code>. It should answer <code>{username}</code>.
      </p>
      <DetailsSection summary="If SSH says permission denied">
        <div className="space-y-4">
          <p className={styles.text}>
            The key you used so far may belong to a different account. Go back to the terminal where you&apos;re root,
            and run this. It then waits for a public key.
          </p>
          <CommandCard
            command={buildRootSessionKeyRepairCommand(username)}
            description={`Authorize the ACFS public key for ${username}`}
            runLocation="vps"
          />
          <p className={styles.text}>
            On your laptop, show the public key. Copy the whole line, paste it into the terminal that&apos;s waiting,
            and press <kbd>Enter</kbd>. Then try the login in your second terminal again.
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
