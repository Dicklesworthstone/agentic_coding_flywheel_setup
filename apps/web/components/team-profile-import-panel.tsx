"use client";

import { ArrowRight, ChevronDown } from "lucide-react";
import { useEffect, useId, useMemo, useRef, useState } from "react";
import { CommandCard } from "@/components/command-card";
import css from "@/components/installation.module.css";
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

function Changes({ title, changes }: { title: string; changes: TeamProfileImportChange[] }) {
  return (
    <div className="space-y-3">
      <h3>{title}</h3>
      {changes.length === 0 ? (
        <p className={css.text}>No changes.</p>
      ) : (
        <dl className={css.changes}>
          {changes.map((change) => (
            <div key={change.field}>
              <dt data-code>{change.field}</dt>
              <dd data-code>
                {JSON.stringify(change.current)}
                <ArrowRight aria-hidden="true" />
                <span className="sr-only"> becomes </span>
                <span className="text-white">{JSON.stringify(change.next)}</span>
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
    <div className={css.rows}>
    <details>
      <summary>
        Have a shared team profile? Review it locally
        <ChevronDown aria-hidden="true" />
      </summary>
      <div className={`${css.opened} ${css.panel}`}>
        <p className={css.text}>
          Load the JSON file and see what it would change. Then either get its command by itself, or use its
          whole installation in this wizard tab. Neither one rents a server, runs anything or marks the
          installation as done, and your saved settings stay as they are. The file stays in this
          browser&apos;s memory. It isn&apos;t uploaded or saved.
        </p>
        <p className={css.text}>
          First tell me what your server is. I can&apos;t check that from here, so look it up if you&apos;re not
          sure. The installer may still upgrade an older Ubuntu.
        </p>
        <div className="grid gap-x-6 gap-y-5 sm:grid-cols-2">
          <label className={css.field} htmlFor={`${id}-image`}>
            <span>VPS Ubuntu image before installation</span>
            <select
              id={`${id}-image`}
              value={imageSupported ? ubuntuVersion : ""}
              disabled={!ready}
              onChange={(event) => setImageOverride(event.target.value)}
              className={css.select}
            >
              <option value="">Choose the VPS image</option>
              {VPS_UBUNTU_IMAGE_OPTIONS.map((version) => (
                <option key={version} value={version}>
                  Ubuntu {version}
                </option>
              ))}
            </select>
          </label>
          <label className={css.field} htmlFor={`${id}-arch`}>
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
              className={css.select}
            >
              <option value="">Choose the VPS architecture</option>
              <option value="x86_64">x86-64 (Intel / AMD)</option>
              <option value="aarch64">ARM64</option>
            </select>
          </label>
        </div>
        {!context && (
          <p role="status" className={css.text}>
            {!ready
              ? "Loading your saved wizard settings..."
              : !host
                ? "The wizard needs your server's address first. You enter it in step 5."
                : "Once you've picked both, you can choose the file."}
          </p>
        )}
        <label className={css.field} htmlFor={`${id}-file`}>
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
            className={css.file}
          />
        </label>
        {busy && (
          <p role="status" className={css.text}>
            Reading and validating the local profile...
          </p>
        )}
        {error && (
          <p role="alert" className={css.wrong}>
            {error}
          </p>
        )}
        {(busy || review || error) && (
          <Button type="button" variant="outline" className="justify-self-start" onClick={clear}>
            Clear imported profile
          </Button>
        )}
        {activeReview && (
          <div className="space-y-8 pt-6">
            <div className="space-y-2">
              <h2>Review {activeReview.diff.profile?.displayName}</h2>
              <p className="font-mono text-[0.875rem] leading-relaxed break-all text-muted-foreground">
                File SHA-256: {activeReview.sourceSha256}
              </p>
            </div>
            <Changes
              title="What it changes in the installation"
              changes={activeReview.diff.installerCommand.changes}
            />
            <Changes
              title="Provider and access defaults (just for you to know, nothing uses them)"
              changes={activeReview.diff.safeDefaults.changes}
            />
            <div className="space-y-3">
              <h3>Modules and sign-ins</h3>
              <dl className={css.changes}>
                <div>
                  <dt>Added because something needs them</dt>
                  <dd data-code>{activeReview.diff.dependencyClosure.join(", ") || "None"}</dd>
                </div>
                <div>
                  <dt>Skipped on purpose</dt>
                  <dd data-code>{activeReview.diff.skips.requested.join(", ") || "None"}</dd>
                </div>
                <div>
                  <dt>Sign-ins you&apos;ll need</dt>
                  <dd data-code>{activeReview.diff.secretSlots.required.join(", ") || "None"}</dd>
                </div>
                <div>
                  <dt>Optional sign-ins</dt>
                  <dd data-code>{activeReview.diff.secretSlots.optional.join(", ") || "None"}</dd>
                </div>
              </dl>
              <p className={css.text}>
                Only sign in where the provider or its command asks you to. Never paste a password or key into a
                profile.
              </p>
              {activeReview.diff.skips.warnings.map((warning, index) => (
                <p key={index} className={css.text}>
                  {warning}
                </p>
              ))}
            </div>
            <div className={css.way}>
              <h3>Get its command by itself</h3>
              <label htmlFor={`${id}-confirm`} className={css.tick}>
                <input
                  id={`${id}-confirm`}
                  type="checkbox"
                  checked={confirmed}
                  onChange={(event) => {
                    setReviewGeneration(++request.current);
                    setConfirmed(event.target.checked);
                    setApproval(null);
                  }}
                />
                <span>
                  I&apos;ve read these changes and I trust whoever made this profile. Give me the command, and
                  leave my wizard settings and my progress alone.
                </span>
              </label>
              <Button type="button" disabled={!confirmed || busy} onClick={approve}>
                Approve profile command
              </Button>
            </div>
            {approved && (
              <div className="space-y-3">
                <p role="status" className={css.text}>
                  Here it is. Run it in the root shell of the server you meant,{" "}
                  <strong>instead of the wizard&apos;s own command</strong>. Nothing has been installed yet.
                </p>
                <CommandCard
                  command={approved.command}
                  description="Approved team-profile installer"
                  runLocation="vps"
                />
              </div>
            )}
            {installationSession && (
              <div className={css.way}>
                <h3>Use it for this whole wizard</h3>
                <label htmlFor={`${id}-adopt`} className={css.tick}>
                  <input
                    id={`${id}-adopt`}
                    type="checkbox"
                    checked={adoptionConfirmed}
                    onChange={(event) => {
                      setReviewGeneration(++request.current);
                      setAdoptionConfirmed(event.target.checked);
                    }}
                  />
                  <span>
                    I&apos;ve read these changes and I trust whoever made this profile. Use its exact mode,
                    version, username and modules in this tab, for every command that installs, retries,
                    reconnects or hands over. Don&apos;t run anything or mark it as done.
                  </span>
                </label>
                <Button
                  type="button"
                  className="h-auto min-h-11 py-2 whitespace-normal"
                  disabled={!adoptionConfirmed || busy}
                  onClick={adopt}
                >
                  Use reviewed installation in this wizard
                </Button>
                <p>
                  The profile stays in memory. All this tab saves is a note that there was one, so after a
                  reload you review it again or discard it. Clearing the file here doesn&apos;t discard an
                  installation you&apos;re already using.
                </p>
              </div>
            )}
          </div>
        )}
      </div>
    </details>
    </div>
  );
}
