import type { ReactNode } from "react";
import { TeamProfileImportPanel } from "@/components/team-profile-import-panel";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/run-installer");

export default function RunInstallerLayout({ children }: { children: ReactNode }) {
  return (
    <div className="space-y-8">
      {children}
      <TeamProfileImportPanel />
    </div>
  );
}
