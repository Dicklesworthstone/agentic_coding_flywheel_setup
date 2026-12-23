import type { Metadata } from "next";
import { tldrFlywheelTools } from "@/lib/tldr-content";

export const metadata: Metadata = {
  title: "The Agentic Coding Flywheel - TL;DR",
  description: `What each of my ${tldrFlywheelTools.length} open-source tools for coding agents does, in one plain sentence: NTM, Agent Mail, Beads Viewer, CASS, DCG, UBS and the rest, sorted by the job you need done.`,
  alternates: {
    canonical: "/tldr",
  },
};

export default function TldrLayout({ children }: { children: React.ReactNode }) {
  // Dark-only: keep the dark tokens even when the wizard's light theme is on.
  return <div className="dark bg-background text-foreground">{children}</div>;
}
