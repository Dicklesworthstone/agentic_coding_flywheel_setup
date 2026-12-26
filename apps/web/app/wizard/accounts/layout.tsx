import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/accounts");

export default function AccountsLayout({ children }: { children: ReactNode }) {
  return children;
}
