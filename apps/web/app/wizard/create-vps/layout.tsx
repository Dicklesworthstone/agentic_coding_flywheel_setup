import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/create-vps");

export default function CreateVpsLayout({ children }: { children: ReactNode }) {
  return children;
}
