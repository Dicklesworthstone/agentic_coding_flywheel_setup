import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/preflight-check");

export default function PreflightCheckLayout({ children }: { children: ReactNode }) {
  return children;
}
