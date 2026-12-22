import type { Metadata } from "next";

const siteUrl = "https://agent-flywheel.com";

export const metadata: Metadata = {
  title: "Learning Hub",
  description:
    "Master agentic coding with interactive lessons covering Linux basics, tmux, git, AI agents, and the complete Agent Flywheel stack. From zero to autonomous coding workflows.",
  alternates: {
    canonical: `${siteUrl}/learn`,
  },
};

export default function LearnLayout({ children }: { children: React.ReactNode }) {
  // The hub, the command list and the tool pages follow the visitor's theme.
  // Lesson bodies hardcode dark colours, so lesson-content.tsx carries its own
  // `dark` wrapper.
  return <div className="bg-background text-foreground">{children}</div>;
}
