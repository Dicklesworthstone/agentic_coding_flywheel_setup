/**
 * Wizard Steps Configuration
 *
 * Defines the steps of the Agent Flywheel setup wizard: their titles, text and
 * order are in wizardStepList.ts, which ones are completed is in
 * wizardProgress.ts, what each one checks is here.
 * The actual count is derived from the list (see TOTAL_STEPS).
 * Each step guides beginners from "I have a laptop" to "fully configured VPS".
 */

import { createContext, useContext, useEffect, useState } from "react";
import { isRenderedCheckpointComplete } from "./installerCheckpoint";
import { detectOS, getUserOS, setUserOS } from "./userOS";
import {
  getCreateVPSChecklist,
  getInPlaceUbuntuRelease,
  getVPSIP,
  isCreateVPSChecklistComplete,
} from "./userPreferences";
import { getHighestContiguousCompletedStep } from "./wizardProgress";
import { TOTAL_STEPS, WIZARD_STEP_LIST } from "./wizardStepList";

export interface ValidationResult {
  valid: boolean;
  errors: string[];
  /** CSS selector to scroll-to and focus on failure */
  focusSelector?: string;
}

export interface WizardStep {
  /** Step number (1..TOTAL_STEPS) */
  id: number;
  /** Short title for the step */
  title: string;
  /** Longer description of what happens in this step */
  description: string;
  /** URL slug for this step (e.g., "os-selection") */
  slug: string;
  /** Optional validation; called before forward navigation from this step */
  validate?: () => ValidationResult;
}

// --- Step validation functions ---

function validateOSSelection(): ValidationResult {
  // Try auto-detection as a last resort before failing
  if (!getUserOS()) {
    const detected = detectOS();
    if (detected) setUserOS(detected);
  }
  return getUserOS()
    ? { valid: true, errors: [] }
    : {
        valid: false,
        errors: ["Select your operating system to continue"],
        focusSelector: "[data-os-selection]",
      };
}

function validateVPSCreation(): ValidationResult {
  const errors: string[] = [];
  const checklistComplete = isCreateVPSChecklistComplete(getCreateVPSChecklist());
  const hasIP = Boolean(getVPSIP());

  if (!checklistComplete) {
    errors.push("Complete the VPS setup checklist to continue");
  }
  if (!hasIP) {
    errors.push("Enter your VPS IP address to continue");
  }

  return errors.length === 0
    ? { valid: true, errors: [] }
    : {
        valid: false,
        errors,
        focusSelector: checklistComplete ? "[data-vps-ip-input]" : "[data-create-vps-checklist]",
      };
}

/**
 * Step 9 advances only after the visitor confirms they actually ran the
 * installer: every later step (reconnect as ubuntu, key-based login, doctor)
 * assumes it, so a reflexive "Installation finished" tap used to strand
 * people three steps later with commands that could not work.
 */
function validateRunInstaller(): ValidationResult {
  return isRenderedCheckpointComplete("installer")
    ? { valid: true, errors: [] }
    : {
        valid: false,
        errors: ['Run the installer command and tick "I ran this command" before continuing'],
        focusSelector: '[data-acfs-completion-key^="run-flywheel-installer-v2-"]',
      };
}

function validateStatusCheck(): ValidationResult {
  return isRenderedCheckpointComplete("doctor")
    ? { valid: true, errors: [] }
    : {
        valid: false,
        errors: ["Run the doctor command and mark it complete before continuing"],
        focusSelector: "#flywheel-doctor",
      };
}

const VALIDATORS: Partial<
  Record<(typeof WIZARD_STEP_LIST)[number]["slug"], () => ValidationResult>
> = {
  "os-selection": validateOSSelection,
  "create-vps": validateVPSCreation,
  "ssh-connect": () =>
    getInPlaceUbuntuRelease(getCreateVPSChecklist())
      ? { valid: false, errors: ["Follow the in-place installation instructions on this page."] }
      : { valid: true, errors: [] },
  "run-installer": validateRunInstaller,
  "status-check": validateStatusCheck,
};

export const WIZARD_STEPS: WizardStep[] = WIZARD_STEP_LIST.map((step) => ({
  ...step,
  validate: VALIDATORS[step.slug],
}));

/** Get a step by its ID (1-indexed) */
export function getStepById(id: number): WizardStep | undefined {
  return WIZARD_STEPS.find((step) => step.id === id);
}

/** Get a step by its URL slug */
export function getStepBySlug(slug: string): WizardStep | undefined {
  // Some pages under `/wizard/*` are optional "bonus" routes that should still
  // highlight a canonical step in the sidebar.
  const canonicalSlug = slug === "windows-terminal-setup" ? "verify-key-connection" : slug;
  return WIZARD_STEPS.find((step) => step.slug === canonicalSlug);
}

export function validateStep(stepId: number): ValidationResult {
  const step = getStepById(stepId);
  if (!step?.validate) {
    return { valid: true, errors: [] };
  }

  return step.validate();
}

export function getNextReachableWizardStep(steps: number[]): WizardStep {
  const nextStepId = Math.min(TOTAL_STEPS, getHighestContiguousCompletedStep(steps) + 1);
  return getStepById(nextStepId) ?? WIZARD_STEPS[0];
}

// --- Shared forward navigation -------------------------------------------
//
// Every wizard step renders its own contextual forward button ("I'm
// connected, continue", "Continue to SSH", ...). The wizard layout also owns
// a fixed mobile dock with a thumb-reachable "Next". Without coordination the
// two were independent code paths: the dock advanced the step without the
// page's validation, analytics, or special routing (e.g. the Linux terminal
// skip), and the desktop layout stacked a second forward button directly
// under the page's own. A page registers its forward action here and the
// dock's "Next" delegates to it, so each step has exactly one forward
// behavior no matter which control the visitor presses.

export interface WizardForwardAction {
  /** Runs when the dock's shared "Next" control is pressed. */
  onContinue: () => void;
  /** Disable the shared control (selection missing, checklist incomplete). */
  disabled?: boolean;
  /** Mirror the page button's busy state while navigation is in flight. */
  loading?: boolean;
  /**
   * The page button's own affirmative label ("I saved my public key"). The
   * dock shows it verbatim so the two controls read as one action, not as
   * "Next" plus an unrelated confirmation.
   */
  label?: string;
  /**
   * The page's primary forward button, once mounted. While it is on screen
   * the dock hides its duplicate, so phones never show two forward controls
   * at once; when the visitor scrolls back up to read, the dock's copy takes
   * over. Attached through the callback ref that useWizardForwardNav returns.
   */
  ctaElement?: HTMLElement | null;
}

/**
 * What each page's forward button says when the page opens, by step, and
 * whether something on the page has to be done first. The server's HTML shows
 * it in the mobile dock before the page can register its own.
 */
export const WIZARD_FORWARD_AT_FIRST: Record<number, { label: string; disabled?: boolean }> = {
  1: { label: "Continue", disabled: true },
  2: { label: "I installed it, continue" },
  3: { label: "I saved my public key" },
  4: { label: "I rented a VPS" },
  5: { label: "Continue to SSH", disabled: true },
  6: { label: "I'm connected, continue" },
  7: { label: "Continue to pre-flight check" },
  8: { label: "Continue to installer", disabled: true },
  9: { label: "Installation finished", disabled: true },
  10: { label: "I'm connected as ubuntu" },
  11: { label: "My key works, continue" },
  12: { label: "Everything looks good!", disabled: true },
};

/** What a page passes to useWizardForwardNav (the element is attached via the returned ref). */
export type WizardForwardNavInput = Omit<WizardForwardAction, "ctaElement">;

export interface WizardForwardNavRegistry {
  register: (action: WizardForwardAction | null) => void;
}

export const WizardForwardNavContext = createContext<WizardForwardNavRegistry | null>(null);

/**
 * Register this step's forward action with the wizard layout. Call it once
 * per page, after the handler is defined and before any early return, so the
 * hook order stays stable across loading states.
 */
export function useWizardForwardNav(
  action: WizardForwardNavInput,
): (element: HTMLElement | null) => void {
  const registry = useContext(WizardForwardNavContext);
  const { onContinue, disabled = false, loading = false, label } = action;
  // The primary button usually mounts after the page's loading state clears,
  // i.e. after the first registration. A callback ref (the state setter)
  // re-registers with the element the moment it mounts or unmounts, which a
  // `ref.current` read at render time would miss.
  const [ctaElement, setCtaElement] = useState<HTMLElement | null>(null);

  useEffect(() => {
    if (!registry) return;
    registry.register({ onContinue, disabled, loading, label, ctaElement });
    return () => registry.register(null);
  }, [registry, onContinue, disabled, loading, label, ctaElement]);

  return setCtaElement;
}
