/**
 * Which wizard steps the visitor has completed. On its own so that a page that
 * only shows progress, such as a lesson, doesn't load what the steps check:
 * lib/wizardSteps.ts has that.
 */

import { useMutation, useQuery, useQueryClient } from "@tanstack/react-query";
import { useCallback, useEffect } from "react";
import { safeGetJSON, safeSetJSON, stripSensitiveQueryState } from "./utils";
import { TOTAL_STEPS } from "./wizardStepList";

/** localStorage key for storing completed steps */
export const COMPLETED_STEPS_KEY = "agent-flywheel-wizard-completed-steps";
const COMPLETED_STEPS_QUERY_KEY = "steps";
const COMPLETED_STEPS_BASE_QUERY_KEY = "stepsBase";

// A successful durable write is authoritative even if history.replaceState
// cannot remove the preceding fallback from this document's URL.
let supersededFallback: { document: Window; search: string } | null = null;

export const COMPLETED_STEPS_CHANGED_EVENT = "acfs:wizard:completed-steps-changed";

// Query keys for TanStack Query
export const wizardStepsKeys = {
  completedSteps: ["wizardSteps", "completed"] as const,
};

type CompletedStepsChangedDetail = {
  steps: number[];
};

function normalizeCompletedSteps(steps: unknown[]): number[] {
  const validSteps = steps.filter(
    (n): n is number => typeof n === "number" && Number.isInteger(n) && n >= 1 && n <= TOTAL_STEPS,
  );
  return Array.from(new Set(validSteps)).sort((a, b) => a - b);
}

function getCompletedStepsFromQuery(): number[] | null {
  if (typeof window === "undefined") return null;
  try {
    const raw = new URLSearchParams(window.location.search).get(COMPLETED_STEPS_QUERY_KEY);
    // An explicitly empty fallback is a saved reset, not an absent value.
    if (raw === null) return null;
    if (raw === "") return [];
    if (!/^(?:[1-9][0-9]?)(?:,[1-9][0-9]?)*$/.test(raw)) return null;
    const steps = raw.split(",").map(Number);
    if (steps.some((step) => step > TOTAL_STEPS)) return null;
    return normalizeCompletedSteps(steps);
  } catch {
    return null;
  }
}

function setCompletedStepsQuery(steps: number[], fallbackBase?: string): boolean {
  if (typeof window === "undefined") return false;
  try {
    const normalized = normalizeCompletedSteps(steps);
    const url = new URL(window.location.href);
    url.search = stripSensitiveQueryState(url.search);
    if (fallbackBase === undefined) {
      url.searchParams.delete(COMPLETED_STEPS_QUERY_KEY);
      url.searchParams.delete(COMPLETED_STEPS_BASE_QUERY_KEY);
    } else {
      url.searchParams.set(COMPLETED_STEPS_QUERY_KEY, normalized.join(","));
      url.searchParams.set(COMPLETED_STEPS_BASE_QUERY_KEY, fallbackBase);
    }
    window.history.replaceState(window.history.state, "", url.toString());
    return true;
  } catch {
    return false;
  }
}

function fallbackMatchesStoredSteps(storedSteps: number[]): boolean {
  if (typeof window === "undefined") return false;
  try {
    const search = window.location.search;
    if (supersededFallback?.document === window && supersededFallback.search === search) {
      return false;
    }
    // Only a fallback written against this exact durable snapshot can take
    // precedence. Ordinary shared links and a fallback superseded by another
    // tab's saved progress must not replace the current stored value.
    return new URLSearchParams(search).get(COMPLETED_STEPS_BASE_QUERY_KEY) === storedSteps.join(",");
  } catch {
    return false;
  }
}

export function getHighestContiguousCompletedStep(steps: number[]): number {
  const normalized = normalizeCompletedSteps(steps);
  let highestContiguous = 0;

  for (const step of normalized) {
    if (step !== highestContiguous + 1) {
      break;
    }
    highestContiguous = step;
  }

  return highestContiguous;
}

export function canAccessWizardStep(steps: number[], stepId: number): boolean {
  if (!Number.isInteger(stepId) || stepId < 1 || stepId > TOTAL_STEPS) {
    return false;
  }

  return stepId <= getHighestContiguousCompletedStep(steps) + 1;
}

function emitCompletedStepsChanged(steps: number[]): void {
  if (typeof window === "undefined") return;
  window.dispatchEvent(
    new CustomEvent<CompletedStepsChangedDetail>(COMPLETED_STEPS_CHANGED_EVENT, {
      detail: { steps },
    }),
  );
}

/** Get completed steps from localStorage, with URL fallback when storage is unavailable. */
export function getCompletedSteps(): number[] {
  const querySteps = getCompletedStepsFromQuery();
  const parsed = safeGetJSON<unknown[]>(COMPLETED_STEPS_KEY);
  if (Array.isArray(parsed)) {
    const storedSteps = normalizeCompletedSteps(parsed);
    if (querySteps !== null && fallbackMatchesStoredSteps(storedSteps)) {
      return querySteps;
    }
    return storedSteps;
  }
  return querySteps ?? [];
}

/** Save completed steps to localStorage, falling back to the URL for storage-blocked browsers. */
export function setCompletedSteps(steps: number[]): boolean {
  const normalized = normalizeCompletedSteps(steps);
  const stored = safeGetJSON<unknown[]>(COMPLETED_STEPS_KEY);
  const fallbackBase = Array.isArray(stored) ? normalizeCompletedSteps(stored).join(",") : "-";
  const didPersist = safeSetJSON(COMPLETED_STEPS_KEY, normalized);
  const didPersistQuery = didPersist
    ? setCompletedStepsQuery([])
    : setCompletedStepsQuery(normalized, fallbackBase);
  if (didPersistQuery) {
    supersededFallback = null;
  } else if (didPersist && typeof window !== "undefined") {
    try {
      supersededFallback = { document: window, search: window.location.search };
    } catch {
      // There is no usable URL fallback in a document without location access.
      supersededFallback = null;
    }
  }
  if (didPersist || didPersistQuery) {
    emitCompletedStepsChanged(normalized);
  }
  return didPersist || didPersistQuery;
}

/** Mark a step as completed (pure function, returns new array) */
export function addCompletedStep(currentSteps: number[], stepId: number): number[] {
  if (
    !Number.isInteger(stepId) ||
    stepId < 1 ||
    stepId > TOTAL_STEPS ||
    currentSteps.includes(stepId)
  ) {
    return currentSteps;
  }
  const newSteps = [...currentSteps, stepId];
  newSteps.sort((a, b) => a - b);
  return newSteps;
}

// --- React Hooks using TanStack Query ---

/**
 * Hook to get and manage completed wizard steps.
 * Uses TanStack Query for state management with localStorage persistence.
 */
export function useCompletedSteps(): [number[], (stepId: number) => void] {
  const queryClient = useQueryClient();

  useEffect(() => {
    if (typeof window === "undefined") return;

    const handleCompletedStepsChanged = (event: Event) => {
      const customEvent = event as CustomEvent<CompletedStepsChangedDetail>;
      const nextSteps = customEvent.detail?.steps ?? getCompletedSteps();
      queryClient.setQueryData(wizardStepsKeys.completedSteps, nextSteps);
    };

    const handleStorage = (event: StorageEvent) => {
      // The key is null when another tab cleared all of the site's storage.
      if (event.key !== null && event.key !== COMPLETED_STEPS_KEY) return;
      queryClient.setQueryData(wizardStepsKeys.completedSteps, getCompletedSteps());
    };

    window.addEventListener(
      COMPLETED_STEPS_CHANGED_EVENT,
      handleCompletedStepsChanged as EventListener,
    );
    window.addEventListener("storage", handleStorage);

    return () => {
      window.removeEventListener(
        COMPLETED_STEPS_CHANGED_EVENT,
        handleCompletedStepsChanged as EventListener,
      );
      window.removeEventListener("storage", handleStorage);
    };
  }, [queryClient]);

  const { data: steps } = useQuery({
    queryKey: wizardStepsKeys.completedSteps,
    queryFn: getCompletedSteps,
    // The stepper lives in a persistent Next.js layout, so it won't remount
    // between steps. We keep this query in sync by listening for:
    // - `COMPLETED_STEPS_CHANGED_EVENT` (same-tab writes)
    // - `storage` events (cross-tab writes)
    staleTime: 0,
    gcTime: Infinity,
  });

  const mutation = useMutation({
    mutationFn: async (stepId: number) => {
      // Always read from localStorage so the write is never skipped.
      // The onMutate optimistic update gives instant UI feedback, but
      // reading the cache here would see the step already added and
      // short-circuit without persisting to localStorage. On the
      // subsequent onSettled invalidation the cache would then revert
      // to the stale localStorage value, silently losing the step.
      const currentSteps = getCompletedSteps();
      const newSteps = addCompletedStep(currentSteps, stepId);
      if (newSteps === currentSteps) {
        return currentSteps;
      }
      if (!setCompletedSteps(newSteps)) {
        throw new Error("Unable to persist completed steps.");
      }
      return newSteps;
    },
    onMutate: async (stepId) => {
      // Cancel any outgoing refetches to prevent overwrites
      await queryClient.cancelQueries({
        queryKey: wizardStepsKeys.completedSteps,
      });

      // Snapshot previous value for rollback
      const cachedSteps = queryClient.getQueryData<number[]>(wizardStepsKeys.completedSteps);

      // Optimistically update cache immediately (synchronous) so subsequent
      // rapid mutations see the updated value
      // Important: fall back to localStorage when cache is empty to avoid
      // overwriting existing progress on first mutation before hydration.
      const baseSteps = cachedSteps ?? getCompletedSteps();
      const newSteps = addCompletedStep(baseSteps, stepId);
      queryClient.setQueryData(wizardStepsKeys.completedSteps, newSteps);

      return { previousSteps: cachedSteps };
    },
    onError: (_err, _stepId, context) => {
      // Rollback to previous value on error
      if (context?.previousSteps !== undefined) {
        queryClient.setQueryData(wizardStepsKeys.completedSteps, context.previousSteps);
      } else {
        queryClient.invalidateQueries({
          queryKey: wizardStepsKeys.completedSteps,
        });
      }
    },
    onSettled: () => {
      // Refetch to ensure cache is in sync with localStorage
      queryClient.invalidateQueries({
        queryKey: wizardStepsKeys.completedSteps,
      });
    },
  });

  const { mutate } = mutation;
  const markComplete = useCallback(
    (stepId: number) => {
      mutate(stepId);
    },
    [mutate],
  );

  return [steps ?? [], markComplete];
}

/**
 * Imperatively mark a step as complete (for use outside React components).
 * This writes to localStorage and notifies any mounted `useCompletedSteps()`
 * hooks (e.g., the Stepper in the wizard layout) via a DOM event.
 */
export function markStepComplete(stepId: number): number[] {
  const completed = getCompletedSteps();
  const newSteps = addCompletedStep(completed, stepId);
  if (newSteps !== completed) {
    if (!setCompletedSteps(newSteps)) {
      return getCompletedSteps();
    }
  }
  return newSteps;
}
