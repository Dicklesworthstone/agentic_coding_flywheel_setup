import type { ReactNode } from "react";
import { DoctorReportPanel } from "@/components/doctor-report-panel";
import { getStaticRouteMetadata } from "@/lib/social-image-routes";

export const metadata = getStaticRouteMetadata("/wizard/status-check");

export default function StatusCheckLayout({ children }: { children: ReactNode }) {
  return (
    <div className="space-y-8">
      {children}
      <DoctorReportPanel />
    </div>
  );
}
