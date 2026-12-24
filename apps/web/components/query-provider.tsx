"use client";

import { createSyncStoragePersister } from "@tanstack/query-sync-storage-persister";
import { type Query, QueryClient, QueryClientProvider } from "@tanstack/react-query";
import {
  type PersistQueryClientOptions,
  PersistQueryClientProvider,
} from "@tanstack/react-query-persist-client";
import { type ReactNode, useState } from "react";
import type { wizardStepsKeys } from "../lib/wizardProgress";

const PERSIST_KEY = "acfs-query-cache";
// Only the type is imported: this file is on every page, the wizard's steps aren't.
const WIZARD_STEPS_KEY: typeof wizardStepsKeys.completedSteps = ["wizardSteps", "completed"];

function makeQueryClient() {
  return new QueryClient({
    defaultOptions: {
      queries: {
        // With localStorage persistence, we want long cache times
        staleTime: Infinity,
        gcTime: Infinity,
        // Don't refetch on window focus for localStorage-backed data
        refetchOnWindowFocus: false,
        refetchOnReconnect: false,
        retry: false,
      },
    },
  });
}

/**
 * Build the persister exactly once per QueryProvider instance.
 *
 * `createSyncStoragePersister` with `storage: undefined` returns a no-op
 * persister (persist/restore/remove are all noops), so the same provider
 * element types can be rendered on the server, during hydration, and in
 * browsers where localStorage throws (private mode, storage quota, blocked
 * third-party contexts). Swapping `QueryClientProvider` for
 * `PersistQueryClientProvider` after mount — an earlier approach —
 * changed the element type at the root of the tree, which made React
 * unmount and recreate every descendant one tick after hydration (refs
 * reset, every effect ran twice, entrance animations replayed, and the
 * analytics `config` + session_start fired twice).
 */
function makePersister() {
  if (typeof window === "undefined") {
    return createSyncStoragePersister({ storage: undefined, key: PERSIST_KEY });
  }
  try {
    // Probe localStorage availability first (private browsing, restrictions)
    const testKey = "__acfs_test__";
    window.localStorage.setItem(testKey, "test");
    window.localStorage.removeItem(testKey);
    return createSyncStoragePersister({
      storage: window.localStorage,
      key: PERSIST_KEY,
    });
  } catch {
    // localStorage unavailable (private browsing, quota exceeded, etc.)
    // Fall back to the in-memory-only cache - app will still work
    console.warn("[ACFS] localStorage unavailable, running without query persistence");
    return createSyncStoragePersister({ storage: undefined, key: PERSIST_KEY });
  }
}

function shouldDehydrateQuery(query: Query): boolean {
  const queryKey = query.queryKey;
  // Exclude wizard steps (manually persisted to separate key)
  if (queryKey[0] === WIZARD_STEPS_KEY[0] && queryKey[1] === WIZARD_STEPS_KEY[1]) {
    return false;
  }
  // Exclude all user preferences (each preference has its own
  // canonical localStorage key — double-persisting in the query
  // cache would cause stale flashes on page reload)
  if (queryKey[0] === "userPreferences") {
    return false;
  }
  // CommandCard already owns a canonical storage flag. A second persisted
  // infinite-stale query can replay "true" after that flag was revoked.
  if (queryKey[0] === "commandCompletion") {
    return false;
  }
  // Older Run Installer pages put the raw host and exact command in both the
  // key and data. Never write those entries back during an in-flight upgrade.
  if (queryKey[0] === "installerCheckpoint") {
    return false;
  }
  return true;
}

export function QueryProvider({ children }: { children: ReactNode }) {
  const [queryClient] = useState(() => makeQueryClient());
  // Stable identity: PersistQueryClientProvider re-runs its restore effect
  // whenever the options object changes, so build it once.
  const [persistOptions] = useState<Omit<PersistQueryClientOptions, "queryClient">>(() => ({
    persister: makePersister(),
    // Reject old snapshots containing raw installation checkpoints. Canonical
    // step, preference and command flags are separate and are not cleared here.
    buster: "acfs-private-installation-checkpoints-v2",
    dehydrateOptions: { shouldDehydrateQuery },
  }));

  // The page goes beside the persisting provider, not inside it. In there every
  // query waits for the snapshot, and then everything that uses one renders
  // again. Ours read localStorage themselves, snapshot or not.
  return (
    <QueryClientProvider client={queryClient}>
      <PersistQueryClientProvider client={queryClient} persistOptions={persistOptions} />
      {children}
    </QueryClientProvider>
  );
}
