"use client";

import { useRouter } from "next/navigation";
import { useCallback, useState } from "react";
import { OSSelectionView } from "@/components/wizard/os-selection-view";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { type OperatingSystem, useDetectedOS, useUserOS } from "@/lib/userOS";
import { withCurrentSearch } from "@/lib/utils";
import { useShownByFirstScreen } from "@/lib/wizardFirstScreen";
import { markStepComplete } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";

export default function OSSelectionPage() {
  const router = useRouter();
  const [storedOS, setStoredOS] = useUserOS();
  const detectedOS = useDetectedOS();
  const [isNavigating, setIsNavigating] = useState(false);

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "os_selection",
    stepNumber: 1,
    stepTitle: "OS Selection",
  });

  // Use stored OS if available, otherwise use detected OS
  const selectedOS = storedOS ?? detectedOS;

  // Select OS without navigating
  const handleSelectOS = useCallback(
    (os: OperatingSystem) => {
      setStoredOS(os);
    },
    [setStoredOS],
  );

  // Navigate only when Continue is clicked
  const handleContinue = useCallback(() => {
    if (selectedOS) {
      // Confirm the selection explicitly so subsequent steps can rely on it.
      setStoredOS(selectedOS);
      markComplete({ selected_os: selectedOS });
      markStepComplete(1);
      setIsNavigating(true);

      // Linux users already have a terminal and SSH - skip to SSH key generation
      if (selectedOS === "linux") {
        // Also mark install-terminal step as complete since Linux users skip it
        markStepComplete(2);
        router.push(withCurrentSearch("/wizard/generate-ssh-key"));
      } else {
        router.push(withCurrentSearch("/wizard/install-terminal"));
      }
    }
  }, [selectedOS, router, markComplete, setStoredOS]);

  // The mobile dock's "Next" runs this same handler (Linux skip included).
  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: !selectedOS || isNavigating,
    loading: isNavigating,
    label: "Continue",
  });

  const view = (
    <OSSelectionView
      selectedOS={selectedOS}
      detectedOS={detectedOS}
      isNavigating={isNavigating}
      onSelect={handleSelectOS}
      onContinue={handleContinue}
      continueRef={forwardCtaRef}
    />
  );
  return useShownByFirstScreen(view) ? null : view;
}
