import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/windows-terminal-setup");

export default function WindowsTerminalSetupLayout({ children }: { children: ReactNode }) {
  return children;
}
