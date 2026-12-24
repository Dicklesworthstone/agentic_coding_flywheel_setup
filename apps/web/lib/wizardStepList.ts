/**
 * What the wizard's steps are called, in order. On its own so that a page that
 * only lists the steps doesn't load the wizard: lib/wizardSteps.ts has the rest.
 */
export const WIZARD_STEP_LIST = [
  {
    id: 1,
    title: "Choose Your OS",
    description: "Select whether you're using Mac, Windows, or Linux",
    slug: "os-selection",
  },
  {
    id: 2,
    title: "Install Terminal",
    description: "Get a proper terminal application set up",
    slug: "install-terminal",
  },
  {
    id: 3,
    title: "Generate SSH Key",
    description: "Create your SSH key pair for secure VPS access",
    slug: "generate-ssh-key",
  },
  {
    id: 4,
    title: "Rent a VPS",
    description: "Choose and sign up for a VPS provider",
    slug: "rent-vps",
  },
  {
    id: 5,
    title: "Create VPS Instance",
    description: "Launch your VPS with password authentication",
    slug: "create-vps",
  },
  {
    id: 6,
    title: "SSH Into Your VPS",
    description: "Connect to your VPS for the first time",
    slug: "ssh-connect",
  },
  {
    id: 7,
    title: "Set Up Accounts",
    description: "Create accounts for the services you'll use",
    slug: "accounts",
  },
  {
    id: 8,
    title: "Pre-Flight Check",
    description: "Verify your VPS is ready before installing",
    slug: "preflight-check",
  },
  {
    id: 9,
    title: "Run Installer",
    description: "Paste and run the one-liner to install everything",
    slug: "run-installer",
  },
  {
    id: 10,
    title: "Reconnect as Ubuntu",
    description: "Switch from root to your ubuntu user",
    slug: "reconnect-ubuntu",
  },
  {
    id: 11,
    title: "Verify Key Connection",
    description: "Reconnect using your SSH key and confirm it works",
    slug: "verify-key-connection",
  },
  {
    id: 12,
    title: "Status Check",
    description: "Verify everything installed correctly",
    slug: "status-check",
  },
  {
    id: 13,
    title: "Launch Onboarding",
    description: "Start the interactive tutorial",
    slug: "launch-onboarding",
  },
] as const;

/** Total number of wizard steps */
export const TOTAL_STEPS: number = WIZARD_STEP_LIST.length;
