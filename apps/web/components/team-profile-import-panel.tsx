"use client";

import { useEffect, useId, useMemo, useRef, useState } from "react";
import { CommandCard } from "@/components/command-card";
import { Button } from "@/components/ui/button";
import type { TeamProfileImportChange } from "@/lib/commandBuilder";
import {
  type ApprovedTeamProfileCommand,
  approveTeamProfileReview,
  reviewTeamProfileFile,
  type TeamProfileFileReview,
  TeamProfileImportError,
  type TeamProfileReviewContext,
  teamProfileReviewMatches,
} from "@/lib/teamProfileImport";
import {
  useSavedACFSRef as useACFSRef,
  useSavedInstallMode as useInstallMode,
  useSavedModuleSelection as useModuleSelection,
  useSavedSSHUsername as useSSHUsername,
  useVPSIP,
  useVPSReadinessSelection,
} from "@/lib/userPreferences";
import { VPS_UBUNTU_IMAGE_OPTIONS } from "@/lib/vpsProviders";
import { useWizardInstallation } from "@/lib/wizardInstallation";

const NOTE = "max-w-[68ch] text-sm leading-relaxed text-muted-foreground";
const SUBHEADING = "font-mono text-base font-bold tracking-tight text-foreground";
const MODULE_LIST = "break-words font-mono text-[0.8125rem] leading-relaxed text-muted-foreground";
const SELECT =
  "mt-1.5 h-11 w-full rounded-lg border border-border bg-background px-3 text-base font-normal text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50 sm:text-sm";
const CONSENT =
  "flex min-h-11 cursor-pointer items-start gap-3 py-2 text-sm leading-relaxed text-foreground";
const CONSENT_BOX =
  "mt-[0.1875rem] size-4 shrink-0 cursor-pointer accent-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-2 focus-visible:ring-offset-background";
/** Same row as DetailsSection, with the chevron drawn in CSS. */
const SUMMARY =
  "flex min-h-12 cursor-pointer list-none items-center justify-between gap-4 rounded-sm py-3 text-sm font-medium text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring after:mr-1 after:size-2 after:shrink-0 after:-translate-y-0.5 after:rotate-45 after:border-b-[1.5px] after:border-r-[1.5px] after:border-muted-foreground after:transition-transform after:content-[''] group-open:after:translate-y-0.5 group-open:after:rotate-[225deg] [&::-webkit-details-marker]:hidden";
/** The browser's own file picker, with its button made to match ours. */
const FILE_INPUT =
  "mt-2 block min-h-11 w-full cursor-pointer rounded-lg text-sm font-normal text-muted-foreground file:mr-4 file:h-11 file:cursor-pointer file:rounded-lg file:border file:border-solid file:border-border file:bg-transparent file:px-4 file:text-sm file:font-semibold file:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-50";

function Changes({ title, changes }: { title: string; changes: TeamProfileImportChange[] }) {
  return (
    <div className="space-y-2">
      <h3 className={SUBHEADING}>{title}</h3>
      {changes.length === 0 ? (
        <p className="text-sm text-muted-foreground">No changes.</p>
      ) : (
        <dl className="divide-y divide-border border-y border-border text-sm">
          {changes.map((change) => (
            <div
              key={change.field}
              className="grid gap-x-6 gap-y-0.5 py-2.5 sm:grid-cols-[14rem_minmax(0,1fr)]"
            >
              <dt className="min-w-0 break-words font-mono text-[0.8125rem] text-foreground">
                {change.field}
              </dt>
              <dd className="min-w-0 break-words text-muted-foreground">
                {JSON.stringify(change.current)} → {JSON.stringify(change.next)}
              </dd>
            </div>
          ))}
        </dl>
      )}
    </div>
  );
}

/** Review compares saved preferences; adopting a review never writes those preferences. */
export function TeamProfileImportPanel() {
  const installationSession = useWizardInstallation();
  const [mode, , modeLoaded] = useInstallMode();
  const [moduleSelection, profileLoaded] = useModuleSelection();
  const [ref, , refLoaded] = useACFSRef();
  const [username, , usernameLoaded] = useSSHUsername();
  const [host, , hostLoaded] = useVPSIP();
  const [provider, , providerLoaded] = useVPSReadinessSelection();
  const [architecture, setArchitecture] = useState<"" | "x86_64" | "aarch64">("");
  const [imageOverride, setImageOverride] = useState("");
  const [review, setReview] = useState<TeamProfileFileReview | null>(null);
  const [approval, setApproval] = useState<{
    review: TeamProfileFileReview;
    value: ApprovedTeamProfileCommand;
  } | null>(null);
  const [confirmed, setConfirmed] = useState(false);
  const [adoptionConfirmed, setAdoptionConfirmed] = useState(false);
  const [reviewGeneration, setReviewGeneration] = useState(0);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const request = useRef(0);
  const id = useId();
  const ready =
    modeLoaded && profileLoaded && refLoaded && usernameLoaded && hostLoaded && providerLoaded;
  const ubuntuVersion = imageOverride || provider?.ubuntuVersion || "";
  const imageSupported = VPS_UBUNTU_IMAGE_OPTIONS.some((value) => value === ubuntuVersion);
  const context = useMemo<TeamProfileReviewContext | null>(() => {
    if (!ready || !host || !architecture || !imageSupported) return null;
    return {
      targetHost: host,
      current: {
        providerSelection: provider,
        installMode: mode,
        ref,
        username,
        architecture,
        ubuntuVersion,
        moduleSelection,
      },
    };
  }, [
    ready,
    host,
    architecture,
    imageSupported,
    provider,
    mode,
    ref,
    username,
    ubuntuVersion,
    moduleSelection,
  ]);
  const [previousContext, setPreviousContext] = useState(context);
  const activeReview = teamProfileReviewMatches(review, context) ? review : null;
  const approved = activeReview && approval?.review === activeReview ? approval.value : null;

  // Reset this component's state before committing a changed target's UI, not
  // in an effect after painting a stale loading/confirmation state.
  if (previousContext !== context) {
    setPreviousContext(context);
    setReview(null);
    setApproval(null);
    setConfirmed(false);
    setBusy(false);
    setError(null);
    setAdoptionConfirmed(false);
  }
  useEffect(() => {
    request.current++;
    return () => {
      request.current++;
    };
  }, [context]);

  function clear(): void {
    request.current++;
    setReview(null);
    setApproval(null);
    setConfirmed(false);
    setBusy(false);
    setError(null);
    setAdoptionConfirmed(false);
  }
  function failure(value: unknown): void {
    setError(
      value instanceof TeamProfileImportError
        ? [value.message, ...value.findingCodes].join(" ")
        : "The profile could not be reviewed. No command or settings were changed.",
    );
  }
  async function read(file: File | undefined): Promise<void> {
    if (!context || !file) return;
    const generation = ++request.current;
    setReview(null);
    setApproval(null);
    setConfirmed(false);
    setError(null);
    setBusy(true);
    setAdoptionConfirmed(false);
    try {
      const next = await reviewTeamProfileFile(file, context);
      if (generation === request.current) {
        setReview(next);
        setReviewGeneration(generation);
      }
    } catch (value) {
      if (generation === request.current) failure(value);
    } finally {
      if (generation === request.current) setBusy(false);
    }
  }
  function approve(): void {
    if (!activeReview || !context || !confirmed || busy || reviewGeneration !== request.current)
      return;
    setReviewGeneration(++request.current);
    try {
      const value = approveTeamProfileReview(activeReview, context, confirmed);
      setApproval({ review: activeReview, value });
      setError(null);
    } catch (value) {
      setApproval(null);
      setConfirmed(false);
      failure(value);
    }
  }
  function adopt(): void {
    if (
      !installationSession ||
      !activeReview ||
      !context ||
      !adoptionConfirmed ||
      busy ||
      reviewGeneration !== request.current
    )
      return;
    setReviewGeneration(++request.current);
    try {
      installationSession.activate(activeReview, context, adoptionConfirmed);
      setApproval(null);
      setError(null);
      setAdoptionConfirmed(false);
    } catch (value) {
      setAdoptionConfirmed(false);
      failure(value);
    }
  }

  return (
    <details className="group border-y border-border">
      <summary className={SUMMARY}>Have a shared team profile? Review it locally</summary>
      <div className="space-y-5 pb-6 pt-1">
        <p className={NOTE}>
          Load a team-profile JSON file, review its differences from your saved wizard profile, then
          approve a separate manual command or explicitly use the complete reviewed installation in
          this wizard tab. Neither choice provisions a server, runs commands, or marks installation
          complete. Saved wizard preferences are never overwritten. The file stays in browser
          memory: it is not uploaded or saved to local storage.
        </p>
        <p className={NOTE}>
          Confirm the intended VPS image and architecture below. These are your declarations, not
          detected host facts. An older LTS image may still be upgraded by the installer.
        </p>
        <div className="grid gap-4 sm:grid-cols-2">
          <label
            className="min-w-0 text-sm font-medium text-foreground"
            htmlFor={`${id}-image`}
          >
            <span>VPS Ubuntu image before installation</span>
            <select
              id={`${id}-image`}
              value={imageSupported ? ubuntuVersion : ""}
              disabled={!ready}
              onChange={(event) => setImageOverride(event.target.value)}
              className={SELECT}
            >
              <option value="">Choose the VPS image</option>
              {VPS_UBUNTU_IMAGE_OPTIONS.map((version) => (
                <option key={version} value={version}>
                  Ubuntu {version}
                </option>
              ))}
            </select>
          </label>
          <label
            className="min-w-0 text-sm font-medium text-foreground"
            htmlFor={`${id}-arch`}
          >
            <span>VPS architecture</span>
            <select
              id={`${id}-arch`}
              value={architecture}
              disabled={!ready}
              onChange={(event) => {
                const value = event.target.value;
                if (value === "" || value === "x86_64" || value === "aarch64")
                  setArchitecture(value);
              }}
              className={SELECT}
            >
              <option value="">Choose the VPS architecture</option>
              <option value="x86_64">x86-64 (Intel / AMD)</option>
              <option value="aarch64">ARM64</option>
            </select>
          </label>
        </div>
        {!context && (
          <p role="status" className="text-sm text-muted-foreground">
            {!ready
              ? "Loading your saved wizard settings…"
              : !host
                ? "Record the target VPS address in the wizard first."
                : "Confirm the VPS image and architecture before choosing a profile."}
          </p>
        )}
        <label
          className="block text-sm font-medium text-foreground"
          htmlFor={`${id}-file`}
        >
          <span>Team-profile JSON (maximum 256 KiB)</span>
          <input
            id={`${id}-file`}
            type="file"
            accept=".json,application/json"
            disabled={!context || busy}
            onChange={(event) => {
              const file = event.currentTarget.files?.[0];
              event.currentTarget.value = "";
              void read(file);
            }}
            className={FILE_INPUT}
          />
        </label>
        {busy && (
          <p role="status" className="text-sm">
            Reading and validating the local profile…
          </p>
        )}
        {error && (
          <p role="alert" className="break-words text-sm text-destructive">
            {error}
          </p>
        )}
        {(busy || review || error) && (
          <Button type="button" variant="outline" onClick={clear}>
            Clear imported profile
          </Button>
        )}
        {activeReview && (
          <div className="space-y-6 border-t border-border pt-6">
            <h2 className="font-mono text-xl font-bold leading-tight tracking-[-0.03em] text-foreground">
              Review {activeReview.diff.profile?.displayName}
            </h2>
            <p className="break-all font-mono text-[0.8125rem] text-muted-foreground">
              File SHA-256: {activeReview.sourceSha256}
            </p>
            <Changes
              title="Provider and access defaults (not applied)"
              changes={activeReview.diff.safeDefaults.changes}
            />
            <Changes
              title="Installer and module-selection changes"
              changes={activeReview.diff.installerCommand.changes}
            />
            <div className="space-y-2">
              <h3 className={SUBHEADING}>Required dependencies added by the resolver</h3>
              <p className={MODULE_LIST}>
                {activeReview.diff.dependencyClosure.join(", ") || "None."}
              </p>
              <h3 className={`pt-3 ${SUBHEADING}`}>Explicitly skipped modules</h3>
              <p className={MODULE_LIST}>
                {activeReview.diff.skips.requested.join(", ") || "None."}
              </p>
              <h3 className={`pt-3 ${SUBHEADING}`}>Required sign-ins / secret slots</h3>
              <p className={MODULE_LIST}>
                {activeReview.diff.secretSlots.required.join(", ") || "None declared."}
              </p>
              <h3 className={`pt-3 ${SUBHEADING}`}>Optional sign-ins / secret slots</h3>
              <p className={MODULE_LIST}>
                {activeReview.diff.secretSlots.optional.join(", ") || "None declared."}
              </p>
              <p className={`pt-1 ${NOTE}`}>
                Supply credentials only through the normal provider or CLI login. Never paste them
                into a profile.
              </p>
              {activeReview.diff.skips.warnings.map((warning, index) => (
                <p key={index} className={NOTE}>
                  {warning}
                </p>
              ))}
            </div>
            <label htmlFor={`${id}-confirm`} className={CONSENT}>
              <input
                id={`${id}-confirm`}
                type="checkbox"
                checked={confirmed}
                className={CONSENT_BOX}
                onChange={(event) => {
                  setReviewGeneration(++request.current);
                  setConfirmed(event.target.checked);
                  setApproval(null);
                }}
              />
              <span>
                I reviewed these changes and trust this profile&apos;s source. Generate its manual
                command only; leave my wizard settings and completion state unchanged.
              </span>
            </label>
            <Button type="button" disabled={!confirmed || busy} onClick={approve}>
              Approve profile command
            </Button>
            {installationSession && (
              <div className="space-y-4 border-t border-border pt-4">
                <label htmlFor={`${id}-adopt`} className={CONSENT}>
                  <input
                    id={`${id}-adopt`}
                    type="checkbox"
                    checked={adoptionConfirmed}
                    className={CONSENT_BOX}
                    onChange={(event) => {
                      setReviewGeneration(++request.current);
                      setAdoptionConfirmed(event.target.checked);
                    }}
                  />
                  <span>
                    I reviewed these changes and trust the source. Use its exact mode, ref, username
                    and module selections throughout this wizard tab, including installer, handoff,
                    reconnection and retry commands. Do not run anything or mark it complete.
                  </span>
                </label>
                <Button
                  type="button"
                  disabled={!adoptionConfirmed || busy}
                  onClick={adopt}
                  className="h-auto min-h-11 whitespace-normal py-2.5"
                >
                  Use reviewed installation in this wizard
                </Button>
                <p className={NOTE}>
                  Reloading requires a new review or explicit discard. Only a constant reload guard
                  is saved in this tab; the profile, target and approval remain in memory. Clearing
                  this file review does not discard an already active installation.
                </p>
              </div>
            )}
            {approved && (
              <div className="space-y-3 border-t border-border pt-5">
                <p role="status" className="max-w-[68ch] text-sm leading-relaxed text-foreground">
                  Separate manual command approved. Run it only in the intended VPS root shell,
                  instead of the wizard&apos;s default command. No installation has been performed.
                </p>
                <CommandCard
                  command={approved.command}
                  description="Approved team-profile installer"
                  runLocation="vps"
                />
              </div>
            )}
          </div>
        )}
      </div>
    </details>
  );
}
