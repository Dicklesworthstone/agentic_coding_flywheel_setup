import type { ReactNode } from "react";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/launch-onboarding");

export default function LaunchOnboardingLayout({ children }: { children: ReactNode }) {
  return children;
}
