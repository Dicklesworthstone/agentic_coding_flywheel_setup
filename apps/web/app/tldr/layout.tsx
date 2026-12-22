import type { Metadata } from "next";
import { tldrFlywheelTools } from "@/lib/tldr-content";

export const metadata: Metadata = {
  title: "Tool Catalog",
  description: `${tldrFlywheelTools.length} open-source tools for running AI coding agents: what each one does, the command to type, what it works with, and where to learn it. NTM, Agent Mail, Beads, UBS, CASS, DCG and more.`,
  alternates: {
    canonical: "/tldr",
  },
};

export default function TldrLayout({ children }: { children: React.ReactNode }) {
  return children;
}
