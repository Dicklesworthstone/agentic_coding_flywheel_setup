import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/install-terminal");

export default function InstallTerminalLayout({ children }: { children: ReactNode }) {
  return children;
}
