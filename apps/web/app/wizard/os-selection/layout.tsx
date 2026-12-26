import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/os-selection");

export default function OsSelectionLayout({ children }: { children: ReactNode }) {
  return children;
}
