import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/rent-vps");

export default function RentVpsLayout({ children }: { children: ReactNode }) {
  return children;
}
