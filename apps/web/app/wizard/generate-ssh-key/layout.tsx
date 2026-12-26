import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/generate-ssh-key");

export default function GenerateSshKeyLayout({ children }: { children: ReactNode }) {
  return children;
}
