"use client";

import dynamic from "next/dynamic";
import { usePathname } from "next/navigation";
import { type ReactNode, useState } from "react";
import { followsInstallation } from "@/lib/wizardInstallation";

// The pages that need it also import it themselves, so it comes with their own
// scripts and nobody waits for it here. No `loading` option, which would keep
// the page out of the server's HTML.
const WizardInstallationProvider = dynamic(() =>
  import("@/components/wizard-installation-provider").then((m) => ({
    default: m.WizardInstallationProvider,
  })),
);

/**
 * The installation provider, for the pages that follow the installation. It
 * brings the wizard's commands and catalogue with it, and most pages use none of
 * that. Once a visitor has needed it, it stays for as long as the document does:
 * another page and back never drops the approved choice.
 */
export function WizardInstallation({ children }: { children: ReactNode }) {
  const needed = followsInstallation(usePathname());
  const [neededAtFirst] = useState(needed);
  const [kept, setKept] = useState(needed);
  if (needed && !kept) setKept(true);

  if (!needed && !kept) return children;
  return (
    <WizardInstallationProvider arrivedByLink={!neededAtFirst}>
      {children}
    </WizardInstallationProvider>
  );
}
