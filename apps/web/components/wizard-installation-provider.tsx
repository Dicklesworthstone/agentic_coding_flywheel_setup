"use client";

import dynamic from "next/dynamic";
import { usePathname } from "next/navigation";
import {
  type ReactNode,
  useCallback,
  useDeferredValue,
  useEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import css from "@/components/installation.module.css";
import { TeamProfileImportPanel } from "@/components/team-profile-import-panel";
import { Button } from "@/components/ui/button";
import { buildInstallCommand } from "@/lib/commandBuilder";
import {
  type ApprovedTeamProfileInstallation,
  activateTeamProfileInstallation,
  discardTeamProfileInstallation,
  readTeamProfileSessionGuard,
  type TeamProfileFileReview,
  TeamProfileImportError,
  type TeamProfileReviewContext,
  teamProfileInstallationMatches,
  teamProfileReviewMatches,
} from "@/lib/teamProfileImport";
import {
  getACFSRef,
  getInstallMode,
  getSavedModuleSelection,
  getSSHUsername,
  getVPSIP,
  getVPSReadinessSelection,
  useSavedACFSRef,
  useSavedInstallationAtOnce,
  useSavedInstallMode,
  useSavedModuleSelection,
  useSavedSSHUsername,
  useVPSIP,
  useVPSReadinessSelection,
} from "@/lib/userPreferences";
import {
  WizardInstallationContext,
  type WizardInstallationSession,
} from "@/lib/wizardInstallation";

// Split off: the Learning Hub loads this provider too, only the wizard needs its
// first screen. No `loading` option, which would keep it out of the first paint.
const WizardFirstScreen = dynamic(() =>
  import("@/components/wizard/first-screen").then((m) => ({ default: m.WizardFirstScreen })),
);

type Active = { installation: ApprovedTeamProfileInstallation; context: TeamProfileReviewContext };
type Guard = ReturnType<typeof readTeamProfileSessionGuard>;
const INITIALIZING = "loading" as const;
const LOADING_TEXT = "Loading installation choices...";

function guard(): Guard {
  try {
    return readTeamProfileSessionGuard(window.sessionStorage);
  } catch {
    return "unavailable";
  }
}

/** Read saved facts, not the hook overlays we expose to installation consumers. */
function currentContext(reviewed: TeamProfileReviewContext): TeamProfileReviewContext {
  return {
    targetHost: getVPSIP() ?? "",
    current: {
      providerSelection: getVPSReadinessSelection(),
      installMode: getInstallMode(),
      ref: getACFSRef(),
      username: getSSHUsername(),
      architecture: reviewed.current.architecture,
      ubuntuVersion: reviewed.current.ubuntuVersion,
      moduleSelection: getSavedModuleSelection(),
    },
  };
}

interface WizardInstallationProviderProps {
  children: ReactNode;
  /** The visitor came by a link from a page without this provider: nothing to hydrate. */
  arrivedByLink?: boolean;
}

/** Root-mounted so client-side wizard navigation never drops the approved choice. */
export function WizardInstallationProvider({
  children,
  arrivedByLink = false,
}: WizardInstallationProviderProps) {
  const pathname = usePathname();
  useSavedInstallationAtOnce(arrivedByLink);
  const inWizard =
    pathname === null || pathname === "/wizard" || pathname?.startsWith("/wizard/") === true;
  const inLearning = pathname === "/learn" || pathname?.startsWith("/learn/") === true;
  const [, , modeReady] = useSavedInstallMode();
  const [, profileReady] = useSavedModuleSelection();
  const [, , refReady] = useSavedACFSRef();
  const [, , userReady] = useSavedSSHUsername();
  const [, , hostReady] = useVPSIP();
  const [, , providerReady] = useVPSReadinessSelection();
  const ready = modeReady && profileReady && refReady && userReady && hostReady && providerReady;
  // The server's HTML for this visit was a wizard page: its first screen stays.
  const [openedInWizard] = useState(inWizard && !arrivedByLink);
  const [hydrated, setHydrated] = useState(arrivedByLink);
  const [active, setActive] = useState<Active | null>(null);
  const [reviewRequired, setReviewRequired] = useState(false);
  // Latches once this document has seen evidence of a reviewed installation.
  const [pendingSeen, setPendingSeen] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [, refresh] = useState(0);
  const mounted = useRef(false);

  useEffect(() => {
    mounted.current = true;
    // eslint-disable-next-line react-hooks/set-state-in-effect -- browser session hydration
    setHydrated(true);
    const changed = () => refresh((revision) => revision + 1);
    const events = ["storage", "popstate", "pageshow", "focus", "acfs:user-preferences-updated"];
    for (const event of events) window.addEventListener(event, changed);
    return () => {
      mounted.current = false;
      for (const event of events) window.removeEventListener(event, changed);
    };
  }, []);

  // Check synchronously on render (including navigation), before children can
  // expose commands. Events also catch raw preference writes and bfcache return.
  const storedGuard = hydrated ? guard() : INITIALIZING;
  let activeMatches = false;
  if (active && ready && storedGuard === "review_required") {
    try {
      const value = active.installation;
      activeMatches =
        teamProfileInstallationMatches(value, currentContext(active.context)) &&
        buildInstallCommand(value.mode, value.ref, value.username, value.moduleSelection) ===
          value.command;
    } catch {
      activeMatches = false;
    }
  }
  if (active && hydrated && ready && !activeMatches) {
    // Conditional render-time adjustment prevents even one committed frame of
    // stale commands, and latches invalidation if old preferences are restored.
    setActive(null);
    setReviewRequired(true);
  }
  const current: WizardInstallationSession["status"] =
    pathname === null || !hydrated || !ready
      ? "loading"
      : storedGuard === "unavailable"
        ? "unavailable"
        : active && activeMatches
          ? "active"
          : reviewRequired || active !== null || storedGuard === "review_required"
            ? "review_required"
            : "saved";
  // A step can take a slow phone most of a second to draw for the first time.
  // Deferred, React does it in parts, and the page can answer in between.
  const isArriving = useDeferredValue(current === "loading");
  const status = isArriving && openedInWizard && current === "saved" ? "loading" : current;
  const installation = status === "active" ? active!.installation : null;
  if (!pendingSeen && (storedGuard === "review_required" || active !== null || reviewRequired)) {
    setPendingSeen(true);
  }

  const activate = useCallback(
    (review: TeamProfileFileReview, reviewed: TeamProfileReviewContext, confirmed: boolean) => {
      if (!mounted.current || !ready || !inWizard || pathname === null) {
        throw new TeamProfileImportError(
          "team_profile_context_required",
          "Wait for the current wizard settings before selecting an installation.",
        );
      }
      const current = currentContext(reviewed);
      if (!teamProfileReviewMatches(review, current)) {
        throw new TeamProfileImportError(
          "team_profile_review_changed",
          "Saved settings or the target changed. Review the profile again.",
        );
      }
      try {
        const value = activateTeamProfileInstallation(
          review,
          current,
          confirmed,
          window.sessionStorage,
        );
        if (
          buildInstallCommand(value.mode, value.ref, value.username, value.moduleSelection) !==
          value.command
        ) {
          throw new TeamProfileImportError(
            "team_profile_review_changed",
            "The installation command changed. Review the profile again.",
          );
        }
        setActive({ installation: value, context: current });
        setReviewRequired(false);
        setMessage(null);
      } catch (error) {
        // A failed storage readback may already have written the guard. Never
        // let that failure restore a prior/default executable installation.
        if (guard() !== "clear") {
          setActive(null);
          setReviewRequired(true);
        }
        throw error;
      }
    },
    [ready, inWizard, pathname],
  );

  const discard = useCallback(() => {
    if (!mounted.current) return;
    try {
      discardTeamProfileInstallation(window.sessionStorage);
      setActive(null);
      setReviewRequired(false);
      setMessage(null);
      refresh((revision) => revision + 1);
    } catch {
      setMessage(
        "The pending-profile guard could not be cleared. No saved/default installation has been selected.",
      );
    }
  }, []);
  const blockEdit = useCallback(() => {
    setMessage(
      "Discard the reviewed installation explicitly before editing individual saved settings. Its approved choices have not changed.",
    );
  }, []);
  const session = useMemo<WizardInstallationSession>(
    () => ({ status, installation, activate, discard, blockEdit }),
    [status, installation, activate, discard, blockEdit],
  );

  // Learning follows the same installation through the post-install handoff.
  // Keep the catalogue public even when a review is pending: consumers must
  // withhold personalized commands/reports until their context is ready, while
  // lessons remain readable. Activation still requires the wizard review flow.
  if (inLearning) {
    return (
      <WizardInstallationContext.Provider value={session}>
        {children}
      </WizardInstallationContext.Provider>
    );
  }
  // Other public routes keep their original preference behavior. The root
  // provider retains the installation for a later return to setup or learning.
  if (!inWizard) return <>{children}</>;
  // An unreadable guard blocks everything once this document has seen a pending
  // or active review. Storage that was never readable here (cookies/site data
  // blocked) carries no such evidence: render the setup steps, while every
  // installation-command consumer still withholds on a non-saved status.
  const blocked = status === "review_required" || (status === "unavailable" && pendingSeen);
  return (
    <WizardInstallationContext.Provider value={session}>
      {blocked ? (
        <main id="main-content" className={`dark ${css.blocked}`}>
          <section role="alert">
            <h1>Review the pending team installation</h1>
            <p className={css.text}>
              {status === "unavailable"
                ? "I can't read whether this tab still has a team installation waiting, so I'm not showing you the default commands."
                : "This tab was using a team profile, and now it's been reloaded or something about it changed. Reloading never restores approval, and I won't quietly give you the default installation instead."}
            </p>
            <p className={css.text}>
              Review the file again below, or discard it and go back to your saved wizard settings.
            </p>
            <Button
              type="button"
              variant="outline"
              className="h-auto min-h-11 py-2 whitespace-normal"
              onClick={discard}
            >
              Discard reviewed installation and use saved settings
            </Button>
            {message && <p className={css.wrong}>{message}</p>}
          </section>
          <TeamProfileImportPanel />
        </main>
      ) : (
        <>
          {status === "unavailable" && (
            <aside role="status" className={css.band} data-kind="warning">
              <div>
                <p>Installation commands are hidden in this tab</p>
                <p>
                  Your browser doesn&apos;t let this site save anything, so I can&apos;t tell if a team
                  installation is waiting here. The setup steps still work. To see your commands, allow site
                  data for this site and reload.
                </p>
              </div>
            </aside>
          )}
          {installation && (
            <aside className={css.band} aria-label="Active reviewed installation">
              <div>
                <p>Using reviewed team profile: {installation.displayName}</p>
                <p>
                  This whole tab uses its mode, version, username and modules. Your saved settings
                  haven&apos;t changed.
                </p>
                {message && (
                  <p role="alert" className={css.wrong}>
                    {message}
                  </p>
                )}
              </div>
              <Button
                type="button"
                variant="outline"
                className="h-auto min-h-11 py-2 whitespace-normal"
                onClick={discard}
              >
                Discard reviewed installation and use saved settings
              </Button>
            </aside>
          )}
          {openedInWizard ? (
            <WizardFirstScreen pathname={pathname} waiting={status === "loading"}>
              {status === "loading" ? LOADING_TEXT : children}
            </WizardFirstScreen>
          ) : status === "loading" ? (
            <main id="main-content" className="mx-auto max-w-2xl p-8" role="status">
              {LOADING_TEXT}
            </main>
          ) : (
            children
          )}
        </>
      )}
    </WizardInstallationContext.Provider>
  );
}
