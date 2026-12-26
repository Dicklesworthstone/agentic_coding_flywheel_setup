import type { Metadata } from "next";

export const metadata: Metadata = {
  // A plain string here would take the template away from the pages below.
  title: { default: "Learning Hub", template: "%s | Agent Flywheel" },
  description:
    "Short interactive lessons on Linux, SSH, tmux, git, the coding agents and every tool in the Agent Flywheel, from your first login to running many agents at once.",
};

export default function LearnLayout({ children }: { children: React.ReactNode }) {
  return <div className="bg-background text-foreground">{children}</div>;
}
