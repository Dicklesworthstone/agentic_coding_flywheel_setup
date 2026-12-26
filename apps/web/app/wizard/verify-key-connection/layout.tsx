import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/verify-key-connection");

export default function VerifyKeyConnectionLayout({ children }: { children: ReactNode }) {
  return children;
}
