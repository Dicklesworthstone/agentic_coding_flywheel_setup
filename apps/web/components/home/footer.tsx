import { cn } from "@/lib/utils";
import home from "./home.module.css";

// Kept out of story.tsx: a page that imports anything from there also loads the
// code of every interactive part the home page has.

const FOOTER = [
  { href: "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup", label: "GitHub" },
  { href: "/learn", label: "Learning Hub" },
  { href: "/tldr", label: "TL;DR" },
  { href: "https://github.com/Dicklesworthstone/ntm", label: "NTM" },
  { href: "https://github.com/Dicklesworthstone/mcp_agent_mail_rust", label: "Agent Mail" },
  { href: "https://jeffreyemanuel.com/", label: "Jeffrey Emanuel" },
];

const outside = { target: "_blank", rel: "noopener noreferrer" } as const;

export function Footer() {
  return (
    <footer className="relative border-t border-white/10 bg-[#05060f]">
      <div className={cn(home.gutter, "mx-auto flex max-w-[88rem] flex-wrap items-center gap-x-7 py-6 text-[0.9375rem] text-slate-300")}>
        <span className="mr-auto py-3 font-mono font-bold text-white max-sm:w-full">Agent Flywheel</span>
        {FOOTER.map((link) => (
          <a
            key={link.href}
            href={link.href}
            {...(link.href.startsWith("http") ? outside : {})}
            className="flex min-h-11 items-center underline-offset-4 hover:text-white hover:underline focus-visible:outline-2 focus-visible:outline-cyan-300"
          >
            {link.label}
          </a>
        ))}
      </div>
    </footer>
  );
}
