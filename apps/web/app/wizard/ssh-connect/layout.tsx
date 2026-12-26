import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/ssh-connect");

export default function SshConnectLayout({ children }: { children: ReactNode }) {
  return children;
}
