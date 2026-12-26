import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/reconnect-ubuntu");

export default function ReconnectUbuntuLayout({ children }: { children: ReactNode }) {
  return children;
}
