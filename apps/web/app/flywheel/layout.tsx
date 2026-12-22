import type { Metadata } from "next";
import { flywheelTools } from "@/lib/flywheel";

const siteUrl = "https://agent-flywheel.com";

export const metadata: Metadata = {
  title: "The Flywheel",
  // Derived from the same data the page renders so the share text cannot
  // drift from the catalog (it said "Twenty" while the page listed 39).
  description: `An interactive map of ${flywheelTools.length} tools for running several AI coding agents at once: what each one does, which others it connects to, and how they work together day to day.`,
  alternates: {
    canonical: `${siteUrl}/flywheel`,
  },
};

export default function FlywheelLayout({ children }: { children: React.ReactNode }) {
  return children;
}
