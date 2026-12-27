/**
 * Per-step help content for the "Need help?" wizard button.
 *
 * Each step optionally defines common issues (symptom + solution)
 * and general tips. Steps without entries show a generic fallback.
 *
 * @see bd-1yfv for the full spec
 */

import { getUserOS } from "./userOS";
import { getVPSIP } from "./userPreferences";
import { ACFS_RECOMMENDED_UBUNTU } from "./vpsProviders";
import { getCompletedSteps } from "./wizardProgress";
import { TOTAL_STEPS } from "./wizardStepList";

export interface StepIssue {
  symptom: string;
  solution: string;
}

export interface StepHelp {
  commonIssues: StepIssue[];
  tips: string[];
}

export const STEP_HELP: Partial<Record<number, StepHelp>> = {
  1: {
    commonIssues: [
      {
        symptom: "I don't know which one to pick",
        solution:
          "Pick the system of the computer in front of you. That's Mac for a MacBook, and Windows for most other laptops. It isn't about the server, which always runs Ubuntu.",
      },
    ],
    tips: [
      "It only decides which instructions you see, and you can come back and change it.",
      "On Linux you skip the terminal step, because you have one already.",
    ],
  },

  2: {
    commonIssues: [
      {
        symptom: "I already have a terminal, do I need another one?",
        solution:
          "No. On a Mac, the built-in Terminal works. I recommend Ghostty or WezTerm because they're faster and show the installer's output better. On Windows, I recommend Windows Terminal.",
      },
      {
        symptom: "Windows Terminal won't install from the Store",
        solution:
          "Get it from GitHub instead: search for \"Windows Terminal GitHub releases\" and download the newest .msixbundle file.",
      },
    ],
    tips: ["Any terminal that can do SSH works."],
  },

  3: {
    commonIssues: [
      {
        symptom: "ssh-keygen: command not found",
        solution:
          "On Windows, use PowerShell or Windows Terminal, not Command Prompt. On a Mac or on Linux, open a new terminal window and try again.",
      },
      {
        symptom: "option requires an argument -- N (Windows)",
        solution:
          "That happens when you type the command yourself, because older versions of PowerShell lose the empty passphrase. If it's waiting for something now, press Ctrl+C. Then copy the command from this page, which works in every version.",
      },
      {
        symptom: "I already have this key",
        solution:
          "Then you're nearly done. Run the command anyway: it keeps your key and only writes the public half again. Then save the public key, as in part 3.",
      },
      {
        symptom: "Permission denied when creating the key",
        solution:
          "The .ssh folder is missing, or it isn't yours. Run part 1 again. If that doesn't help, open \"Permission denied\" at the bottom of this page.",
      },
    ],
    tips: [
      "The key has no passphrase on purpose, so that later steps can connect without asking you for one.",
    ],
  },

  4: {
    commonIssues: [
      {
        symptom: "Which plan should I pick?",
        solution:
          "For most people, Contabo's plan with 64 GB of RAM and 16 vCPU. Take 48 GB only if you want to run a few agents. For 25 or more busy ones, get a larger server or several of them.",
      },
      {
        symptom: "The calculator says that my plan is undersized",
        solution:
          "Lower the number of agents, choose lighter work, or rent a larger server. You can also split your agents across several servers.",
      },
    ],
    tips: [
      "Prices change all the time. RAM, vCPU, storage and the region matter more than a few dollars a month.",
    ],
  },

  5: {
    commonIssues: [
      {
        symptom: "I entered my IP address but can't continue",
        solution:
          "First tick all four boxes in part 1. Then check the address: it has to be numbers like 123.45.67.89, not a name like vps.example.com.",
      },
      {
        symptom: "My VPS shows \"initializing\" or \"building\"",
        solution:
          "It's still being set up. Wait a minute or two, then reload your provider's page.",
      },
    ],
    tips: [
      "Copy the address from your provider's page instead of typing it.",
      `Order Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS, not Debian and not a release that's out of support, such as 25.10.`,
    ],
  },

  6: {
    commonIssues: [
      {
        symptom: "Connection refused",
        solution:
          "The server may still be starting. Wait 30 seconds and try again. Check the IP address too.",
      },
      {
        symptom: "Connection timed out",
        solution:
          "Check the IP address first. If you use a VPN or a firewall, turn it off for a moment. A new server can also need a few minutes before it answers.",
      },
      {
        symptom: "Permission denied (publickey)",
        solution:
          "You log in with a password this time, so there's no -i in the command yet: ssh root@YOUR_IP. If the server never asks for a password, use the console on your provider's website, or create the server again with password login for root. If you're at OVH, or only root is locked, use ssh ubuntu@YOUR_IP, then run sudo -i and wait until the prompt ends with #. That sudo password is the one of the ubuntu account, not the one for your provider's website.",
      },
      {
        symptom: "Host key verification failed",
        solution:
          "Your computer remembers the old server at this address. That's normal if you created the server again. Run ssh-keygen -R YOUR_IP, then connect once more.",
      },
    ],
    tips: [
      "The first time, SSH asks whether you trust this server. Type yes, the whole word.",
      "On Windows, use PowerShell or Windows Terminal, not Command Prompt.",
    ],
  },

  8: {
    commonIssues: [
      {
        symptom: "'bash' is not recognized (Windows)",
        solution:
          "The command ran on your own computer. Connect to your VPS with SSH first, then paste it there.",
      },
      {
        symptom: "Ubuntu is installing updates right now",
        solution:
          "That's normal on a new server, and you can go on. The installer waits until Ubuntu is done, which usually takes a few minutes.",
      },
      {
        symptom: "Cannot reach github.com",
        solution:
          "On the VPS, try ping 8.8.8.8. If that works, the network is fine and looking up names isn't: resolvectl status shows you more, and a reboot often fixes it.",
      },
    ],
    tips: ["Everything on this page runs on the VPS, not on your own computer."],
  },

  9: {
    commonIssues: [
      {
        symptom: "It looks stuck",
        solution:
          "Some tools take 5 to 15 minutes to build and print nothing in between. As long as the cursor blinks, let it work, and don't close the terminal.",
      },
      {
        symptom: "The SSH connection dropped",
        solution:
          "If it was upgrading Ubuntu, that's normal: the server reboots after each release and carries on by itself. Connect again, and its greeting names the command to watch it with. If it refuses you, wait and try again later, because halfway through an upgrade SSH can be out for ten minutes or longer. Otherwise connect as root and run the same command again. It skips what's done.",
      },
      {
        symptom: "Permission denied",
        solution:
          "The installer needs root, so your prompt should start with root@ and end with #. If you're connected as ubuntu, run sudo -i first. It wants the password of the ubuntu account, not root's and not the one for your provider's website. If you only have root's, connect as root or use your provider's console.",
      },
    ],
    tips: ["Stay connected until it says that the installation is complete."],
  },

  10: {
    commonIssues: [
      {
        symptom: "I can't connect as my SSH user",
        solution:
          "Use the command from this page, with the key: ssh -i ~/.ssh/acfs_ed25519 ubuntu@YOUR_IP. If you chose another user name, put it in place of ubuntu. If it says \"permission denied\", connect as root and look whether the installer finished.",
      },
    ],
    tips: ["From here on you work as this user, not as root."],
  },

  12: {
    commonIssues: [
      {
        symptom: "acfs doctor shows failures",
        solution:
          "Connect as your SSH user (ubuntu, unless you changed it) and run source ~/.zshrc && acfs doctor. If it's still red, run the installer again. It skips what works.",
      },
      {
        symptom: "Command not found: acfs",
        solution:
          "Run source ~/.zshrc, which loads the command into your shell. If that doesn't help, the installer probably didn't finish.",
      },
    ],
    tips: ["If other commands are missing right after the installation, source ~/.zshrc helps too."],
  },
};

/**
 * Build a debug info string for the current wizard state.
 * Useful for users to share when seeking support, often in a public issue, so
 * it says whether there's a VPS address and never which one.
 */
export function getDebugInfo(currentStep: number): string {
  const os = getUserOS();
  const completed = getCompletedSteps();
  const ua = typeof navigator !== "undefined" ? navigator.userAgent : "unknown";

  return [
    "# ACFS Wizard Debug Info",
    `Step: ${currentStep} of ${TOTAL_STEPS}`,
    `OS: ${os ?? "not selected"}`,
    `VPS IP: ${getVPSIP() ? "entered" : "not entered"}`,
    `Completed steps: ${completed.length > 0 ? completed.join(", ") : "none"}`,
    `Browser: ${ua}`,
    `Time: ${new Date().toISOString()}`,
  ].join("\n");
}
