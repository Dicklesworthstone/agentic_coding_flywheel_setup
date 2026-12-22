/**
 * The site's map, used by the shared header, the phone menu and the footer.
 * Every public page except the wizard's own steps should be reachable from
 * here; site-nav.test.ts checks each href against lib/site-routes.ts.
 */
export const REPO_URL = "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup";

export interface SiteLink {
  href: string;
  label: string;
  /** One line for the phone menu, where there is room to say what a page is. */
  hint: string;
}

export interface SiteLinkGroup {
  title: string;
  links: readonly SiteLink[];
}

export const SITE_NAV: readonly SiteLinkGroup[] = [
  {
    title: "Set up",
    links: [
      { href: "/wizard/os-selection", label: "Setup wizard", hint: "From your laptop to a working server" },
      { href: "/omarchy", label: "Omarchy and Arch", hint: "Install on the machine you already use" },
      { href: "/cloud-agents", label: "Cloud agents", hint: "Add the tools to a hosted session" },
      { href: "/local-vm", label: "Local virtual machine", hint: "Try it without renting a server" },
    ],
  },
  {
    title: "Learn",
    links: [
      { href: "/learn", label: "Learning Hub", hint: "Short lessons, from Linux basics up" },
      { href: "/core-flywheel", label: "Core Flywheel guide", hint: "The method with three tools" },
      { href: "/complete-guide", label: "Complete guide", hint: "The whole method, end to end" },
      { href: "/workflow", label: "Agentic workflow", hint: "What to do once you are set up" },
    ],
  },
  {
    title: "Reference",
    links: [
      { href: "/tldr", label: "Tool catalog", hint: "Every tool in one searchable page" },
      { href: "/flywheel", label: "Flywheel map", hint: "How the tools feed each other" },
      { href: "/learn/commands", label: "Commands", hint: "The ones you will use most" },
      { href: "/glossary", label: "Glossary", hint: "Plain-English definitions" },
      { href: "/troubleshooting", label: "Troubleshooting", hint: "Fixes for common errors" },
      { href: "/docs/security", label: "Security", hint: "Protect the accounts your agents use" },
    ],
  },
];

/** The few links the desktop bar has room for. */
export const PRIMARY_NAV: readonly { href: string; label: string }[] = [
  { href: "/learn", label: "Learn" },
  { href: "/complete-guide", label: "Guide" },
  { href: "/tldr", label: "Tools" },
  { href: "/flywheel", label: "Flywheel" },
  { href: "/troubleshooting", label: "Help" },
];
