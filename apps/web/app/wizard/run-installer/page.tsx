"use client";

import { useQuery } from "@tanstack/react-query";
import {
  AlertCircle,
  AlertTriangle,
  ArrowRight,
  CheckCircle2,
  FileJson,
  FileText,
  Rocket,
  XCircle,
} from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { AlertCard, DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard, commandCompletionKeys } from "@/components/command-card";
import form from "@/components/installation.module.css";
import { Jargon } from "@/components/jargon";
import {
  GuideCaution,
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { TrackedLink } from "@/components/tracked-link";
import { Button } from "@/components/ui/button";
import { InstallerOutputDrill } from "@/components/wizard/InstallerOutputDrill";
import { StepPage } from "@/components/wizard/step-heading";
import { RunInstallerHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { Checkbox } from "@/components/ui/checkbox";
import {
  buildHandoffRunbook,
  buildInstallCommandDetails,
  buildTeamProfile,
  formatHandoffRunbookMarkdown,
  formatTeamProfileReviewMarkdown,
  serializeHandoffRunbookJson,
  serializeTeamProfileJson,
} from "@/lib/commandBuilder";
import { manifestProvenance, manifestSelectionProfiles } from "@/lib/generated/manifest-modules";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { normalizeGitRef } from "@/lib/inputValidation";
import {
  createInstallerCheckpoint,
  type InstallerCheckpoint,
  type InstallerCheckpointInput,
  installerCheckpointMatches,
} from "@/lib/installerCheckpoint";
import { getMissingWizardPrerequisites, resolveModuleSelection } from "@/lib/moduleSelection";
import { ssh } from "@/lib/page-terms/wizard";
import { idempotent, terminal } from "@/lib/page-terms/wizard-setup";
import {
  buildProviderProvisioningPacket,
  serializeProviderProvisioningPacketJson,
} from "@/lib/providerProvisioningPacket";
import { formatScpTarget, formatSshTarget } from "@/lib/sshCommands";
import { useUserOS } from "@/lib/userOS";
import {
  useACFSRef,
  useInstallMode,
  useModuleProfile,
  useModuleSelection,
  useSSHUsername,
  useVPSIP,
  useVPSReadinessSelection,
  useWizardSetup,
  type VPSReadinessSelection,
} from "@/lib/userPreferences";
import { copyTextToClipboard, safeGetItem, withCurrentSearch } from "@/lib/utils";
import { ACFS_RECOMMENDED_UBUNTU } from "@/lib/vpsProviders";
import { useWizardInstallation } from "@/lib/wizardInstallation";
import { canAccessWizardStep, getCompletedSteps, markStepComplete } from "@/lib/wizardProgress";
import { getNextReachableWizardStep, useWizardForwardNav } from "@/lib/wizardSteps";
import css from "./run-installer.module.css";

const DEFAULT_VPS_READINESS_SELECTION: VPSReadinessSelection = {
  providerId: "other",
  planName: "custom plan",
  // A provisioning preference when no image was saved, not detected host state.
  ubuntuVersion: ACFS_RECOMMENDED_UBUNTU,
  region: "not-listed",
  targetAgents: 10,
  workloadId: "standard",
};

const VERIFIED_INSTALLER_CACHE_PATH = "/var/cache/acfs-installer-cache";

const REPOSITORY_URL = "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup";

/** What install.sh prints as each phase starts (`log_step`). */
const PHASES = [
  "Normalizing user account...",
  "Setting up filesystem...",
  "Setting up shell...",
  "Installing CLI tools...",
  "Installing language runtimes...",
  "Installing coding agents...",
  "Installing cloud & database tools...",
  "Installing Agent Flywheel stack...",
  "Finalizing installation...",
];

const LINK =
  "rounded-sm font-semibold text-white underline decoration-primary decoration-2 underline-offset-4 focus-visible:outline-2 focus-visible:outline-offset-3 focus-visible:outline-white";

/**
 * Trigger a client-side download. Returns false when the browser could not
 * start one (no DOM, blocked navigation, etc.) so the caller can fall back to
 * copying the text. Object URLs are revoked on a timer: Safari and older
 * Firefox cancel a download whose URL is revoked before the navigation begins.
 */
function downloadTextFile(filename: string, contents: string, mimeType: string): boolean {
  if (typeof document === "undefined") return false;
  try {
    const link = document.createElement("a");
    link.download = filename;
    link.rel = "noopener";
    const canUseObjectUrl = typeof URL !== "undefined" && typeof URL.createObjectURL === "function";
    let objectUrl: string | null = null;
    if (canUseObjectUrl) {
      objectUrl = URL.createObjectURL(new Blob([contents], { type: mimeType }));
      link.href = objectUrl;
    } else {
      // Older WebViews / some privacy modes have no object URLs; a data: URL
      // still downloads (or opens) the text.
      link.href = `data:${mimeType};charset=utf-8,${encodeURIComponent(contents)}`;
    }
    document.body.appendChild(link);
    link.click();
    link.remove();
    if (objectUrl) {
      const url = objectUrl;
      setTimeout(() => URL.revokeObjectURL(url), 1000);
    }
    return true;
  } catch {
    return false;
  }
}

export default function RunInstallerPage() {
  const router = useRouter();
  const [isNavigating, setIsNavigating] = useState(false);
  const [userOS, , userOSLoaded] = useUserOS();
  const [installMode, setInstallMode, installModeLoaded] = useInstallMode();
  const [moduleProfile, setModuleProfile, moduleProfileLoaded] = useModuleProfile();
  const [moduleSelection, moduleSelectionLoaded] = useModuleSelection();
  const [includeWizardSetup, setIncludeWizardSetup, wizardSetupLoaded] = useWizardSetup();
  const installationSession = useWizardInstallation();
  const reviewedInstallation =
    installationSession?.status === "active" ? installationSession.installation : null;
  const [pinnedRef, setPinnedRef, acfsRefLoaded] = useACFSRef();
  const [vpsIP, , vpsIPLoaded] = useVPSIP();
  const [sshUsername, , sshUsernameLoaded] = useSSHUsername();
  const [vpsReadinessSelection, , vpsReadinessSelectionLoaded] = useVPSReadinessSelection();
  const [pinEditorOpen, setPinEditorOpen] = useState(false);
  const [refDraftOverride, setRefDraftOverride] = useState<string | null>(null);
  // Transient "Saved <file>" / "Download failed" message for the handoff buttons.
  const [downloadStatus, setDownloadStatus] = useState<string | null>(null);
  const downloadStatusTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const usePinnedRef = reviewedInstallation
    ? reviewedInstallation.ref !== null
    : pinEditorOpen || pinnedRef !== null;
  // A previously edited local draft cannot override the newly approved snapshot.
  const refDraft = reviewedInstallation
    ? (reviewedInstallation.ref ?? "main")
    : pinEditorOpen
      ? (refDraftOverride ?? pinnedRef ?? "main")
      : (pinnedRef ?? "main");
  const safePinnedRef = useMemo(() => normalizeGitRef(refDraft), [refDraft]);
  const hasRefError = usePinnedRef && !safePinnedRef;
  const ready =
    userOSLoaded &&
    installModeLoaded &&
    moduleProfileLoaded &&
    moduleSelectionLoaded &&
    wizardSetupLoaded &&
    acfsRefLoaded &&
    vpsIPLoaded &&
    sshUsernameLoaded &&
    vpsReadinessSelectionLoaded;
  const modulePlan = useMemo(() => resolveModuleSelection(moduleSelection), [moduleSelection]);
  const missingPrerequisites = getMissingWizardPrerequisites(modulePlan);
  const profilePrerequisites = reviewedInstallation
    ? missingPrerequisites
    : getMissingWizardPrerequisites(resolveModuleSelection({ profile: moduleProfile }));
  const selectedProfile = manifestSelectionProfiles.find((profile) => profile.id === moduleProfile);
  const effectiveInstallMode = reviewedInstallation?.mode ?? selectedProfile?.mode ?? installMode;
  const canBuildInstall =
    ready && vpsIP !== null && !hasRefError && modulePlan.ok && modulePlan.selectedCount > 0;
  const effectiveRef = usePinnedRef ? safePinnedRef : null;
  const effectiveUserOS = userOS ?? "mac";
  const effectiveVpsIP = vpsIP ?? "";
  const effectiveSSHUsername = sshUsername.trim() || "ubuntu";
  const effectiveProviderSelection = useMemo(
    () =>
      reviewedInstallation
        ? {
            ...(vpsReadinessSelection ?? DEFAULT_VPS_READINESS_SELECTION),
            ubuntuVersion: reviewedInstallation.ubuntuVersion,
          }
        : (vpsReadinessSelection ?? DEFAULT_VPS_READINESS_SELECTION),
    [reviewedInstallation, vpsReadinessSelection],
  );
  const reconnectCommand = useMemo(
    () => `ssh -i ~/.ssh/acfs_ed25519 ${formatSshTarget(effectiveSSHUsername, effectiveVpsIP)}`,
    [effectiveSSHUsername, effectiveVpsIP],
  );
  const effectiveSourceRef = useMemo(
    () => (usePinnedRef && safePinnedRef ? safePinnedRef : "main"),
    [usePinnedRef, safePinnedRef],
  );

  const handlePinnedRefToggle = useCallback(
    (checked: boolean) => {
      if (reviewedInstallation) return;
      if (!checked) {
        setPinEditorOpen(false);
        setRefDraftOverride(null);
        setPinnedRef(null);
        return;
      }
      const nextRef = pinnedRef ?? "main";
      setRefDraftOverride(nextRef);
      setPinEditorOpen(true);
      if (!pinnedRef || !pinnedRef.trim()) {
        setPinnedRef("main");
      }
    },
    [pinnedRef, setPinnedRef, reviewedInstallation],
  );

  const handlePinnedRefChange = useCallback(
    (value: string) => {
      if (reviewedInstallation) return;
      setPinEditorOpen(true);
      setRefDraftOverride(value);

      const trimmed = value.trim();
      if (!trimmed) {
        setPinnedRef(null);
        return;
      }

      const normalized = normalizeGitRef(trimmed);
      if (normalized) {
        setPinnedRef(normalized);
      }
    },
    [setPinnedRef, reviewedInstallation],
  );

  // One validated selection drives every executable command and exported artifact.
  // Never turn an invalid draft into a default/full installation or a main ref.
  const installDetails = useMemo(
    () =>
      canBuildInstall
        ? buildInstallCommandDetails(
            effectiveInstallMode,
            effectiveRef,
            effectiveSSHUsername,
            moduleSelection,
          )
        : null,
    [canBuildInstall, effectiveInstallMode, effectiveRef, effectiveSSHUsername, moduleSelection],
  );
  const canGenerateInstall =
    canBuildInstall &&
    (!reviewedInstallation || installDetails?.command === reviewedInstallation.command);
  const installCommand = canGenerateInstall ? (installDetails?.command ?? null) : null;
  // The cache is consumed AFTER Ubuntu auto-upgrade. Preserve the original
  // provisioning image in exports, but cache for the actual command destination.
  const installerTargetUbuntuVersion = installDetails?.targetUbuntu;
  const checkpointInput = useMemo<InstallerCheckpointInput | null>(
    () =>
      installCommand
        ? {
            command: installCommand,
            host: effectiveVpsIP,
            manifestSha256: manifestProvenance.manifestSha256,
            checksumsYamlSha256: manifestProvenance.checksumsYamlSha256,
          }
        : null,
    [
      installCommand,
      effectiveVpsIP,
      manifestProvenance.manifestSha256,
      manifestProvenance.checksumsYamlSha256,
    ],
  );
  // Host and command may come from a reviewed team profile. Keep them outside
  // the shared query cache so discarding a profile or leaving this page cannot
  // persist its contents, and a restored query cannot bypass secure hashing.
  const [checkpoint, setCheckpoint] = useState<{
    input: InstallerCheckpointInput;
    value: InstallerCheckpoint;
  }>();
  const [hashFailure, setHashFailure] = useState<InstallerCheckpointInput | null>(null);
  useEffect(() => {
    let current = true;
    if (checkpointInput) {
      void createInstallerCheckpoint(checkpointInput)
        .then((value) => {
          if (current) {
            setCheckpoint({ input: checkpointInput, value });
            setHashFailure(null);
          }
        })
        .catch(() => {
          if (current) setHashFailure(checkpointInput);
        });
    }
    return () => {
      current = false;
    };
  }, [checkpointInput]);
  const checkpointError = Boolean(checkpointInput) && hashFailure === checkpointInput;
  // Returning to the same host/command still requires this request's digest.
  // Value equality alone would revive A's earlier result during A -> B -> A
  // while the new hash is pending or has failed.
  const currentCheckpoint =
    !checkpointError &&
    checkpoint?.input === checkpointInput &&
    installerCheckpointMatches(checkpoint?.value, checkpointInput)
      ? checkpoint.value
      : null;
  const completionKey = currentCheckpoint ? `acfs-command-${currentCheckpoint.persistKey}` : null;
  // No migration from the old unbound boolean: it cannot identify the host,
  // command or manifest the user acknowledged. Share the card's exact scoped key.
  const { data: installerAcknowledged = false } = useQuery({
    queryKey: commandCompletionKeys.completion(completionKey ?? "unbound-run-installer"),
    queryFn: () => completionKey !== null && safeGetItem(completionKey) === "true",
    enabled: completionKey !== null,
    placeholderData: false,
  });
  const canContinue =
    canGenerateInstall &&
    missingPrerequisites.length === 0 &&
    currentCheckpoint !== null &&
    installerAcknowledged &&
    !isNavigating;
  // A registered mobile/desktop callback must not retain authority after the
  // command, acknowledgement, or guided setup prerequisites change.
  const currentCompletion = useRef<string | null>(null);
  useEffect(() => {
    currentCompletion.current = canContinue ? completionKey : null;
    return () => {
      currentCompletion.current = null;
    };
  }, [canContinue, completionKey]);
  const cacheTransferTarget = useMemo(
    () => formatSshTarget("root", effectiveVpsIP),
    [effectiveVpsIP],
  );
  const cacheScpTarget = useMemo(
    () => formatScpTarget("root", effectiveVpsIP),
    [effectiveVpsIP],
  );
  const cachedInstallCommand = useMemo(
    () =>
      installCommand
        ? `${installCommand} --verified-installer-cache "${VERIFIED_INSTALLER_CACHE_PATH}"`
        : null,
    [installCommand],
  );
  const handoffRunbook = useMemo(
    () =>
      canGenerateInstall
        ? buildHandoffRunbook({
            ip: effectiveVpsIP,
            os: effectiveUserOS,
            username: effectiveSSHUsername,
            mode: effectiveInstallMode,
            ref: effectiveRef,
            moduleSelection,
          })
        : null,
    [
      canGenerateInstall,
      effectiveVpsIP,
      effectiveUserOS,
      effectiveSSHUsername,
      effectiveInstallMode,
      effectiveRef,
      moduleSelection,
    ],
  );
  const providerProvisioningPacket = useMemo(
    () =>
      canGenerateInstall
        ? buildProviderProvisioningPacket({
            ...effectiveProviderSelection,
            installMode: effectiveInstallMode,
            sourceRef: effectiveSourceRef,
            username: effectiveSSHUsername,
            targetHost: effectiveVpsIP,
            moduleSelection,
          })
        : null,
    [
      canGenerateInstall,
      effectiveInstallMode,
      effectiveSourceRef,
      effectiveSSHUsername,
      effectiveVpsIP,
      effectiveProviderSelection,
      moduleSelection,
    ],
  );
  const teamProfile = useMemo(
    () =>
      canGenerateInstall
        ? buildTeamProfile({
            ip: effectiveVpsIP,
            os: effectiveUserOS,
            username: effectiveSSHUsername,
            mode: effectiveInstallMode,
            ref: effectiveRef,
            providerSelection: effectiveProviderSelection,
            architecture: reviewedInstallation?.architecture,
            compatibilityTargets: reviewedInstallation?.compatibilityTargets,
            moduleSelection,
          })
        : null,
    [
      canGenerateInstall,
      effectiveVpsIP,
      effectiveUserOS,
      effectiveSSHUsername,
      effectiveInstallMode,
      effectiveRef,
      effectiveProviderSelection,
      reviewedInstallation,
      moduleSelection,
    ],
  );

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "run_installer",
    stepNumber: 9,
    stepTitle: "Run Installer",
  });

  useEffect(() => {
    if (!ready) return;

    const completedSteps = getCompletedSteps();
    if (!canAccessWizardStep(completedSteps, 9)) {
      const redirectStep = getNextReachableWizardStep(completedSteps);
      router.replace(withCurrentSearch(`/wizard/${redirectStep.slug}`));
      return;
    }

    if (vpsIP === null) {
      router.replace(withCurrentSearch("/wizard/create-vps"));
    }
  }, [ready, router, vpsIP]);

  const handleContinue = useCallback(() => {
    if (!canContinue || !completionKey || currentCompletion.current !== completionKey) return;
    currentCompletion.current = null;
    markComplete();
    markStepComplete(9);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/reconnect-ubuntu"));
  }, [canContinue, completionKey, router, markComplete]);
  useEffect(() => {
    return () => {
      if (downloadStatusTimerRef.current) {
        clearTimeout(downloadStatusTimerRef.current);
      }
    };
  }, []);

  // Downloads a handoff artifact and announces the outcome in the role="status"
  // line under the buttons. When the browser cannot start a download, the text
  // is copied to the clipboard instead so nothing is silently lost.
  const saveArtifact = useCallback(async (filename: string, contents: string, mimeType: string) => {
    const downloaded = downloadTextFile(filename, contents, mimeType);
    let message: string;
    if (downloaded) {
      message = `Saved ${filename}`;
    } else {
      const copied = await copyTextToClipboard(contents);
      message = copied
        ? `Your browser wouldn't download ${filename}, so I copied its contents to your clipboard instead`
        : `Your browser wouldn't download or copy ${filename}`;
    }
    setDownloadStatus(message);
    if (downloadStatusTimerRef.current) {
      clearTimeout(downloadStatusTimerRef.current);
    }
    downloadStatusTimerRef.current = setTimeout(() => {
      setDownloadStatus(null);
      downloadStatusTimerRef.current = null;
    }, 6000);
  }, []);
  const handleRunbookDownload = useCallback(
    (format: "json" | "markdown") => {
      if (!handoffRunbook) return;
      if (format === "json") {
        void saveArtifact(
          "acfs-handoff-runbook.json",
          serializeHandoffRunbookJson(handoffRunbook),
          "application/json",
        );
        return;
      }

      void saveArtifact(
        "acfs-handoff-runbook.md",
        formatHandoffRunbookMarkdown(handoffRunbook),
        "text/markdown",
      );
    },
    [handoffRunbook, saveArtifact],
  );
  const handleProviderPacketDownload = useCallback(() => {
    if (!providerProvisioningPacket) return;
    void saveArtifact(
      "acfs-provider-provisioning-packet.json",
      serializeProviderProvisioningPacketJson(providerProvisioningPacket),
      "application/json",
    );
  }, [providerProvisioningPacket, saveArtifact]);
  const handleTeamProfileDownload = useCallback(
    (format: "json" | "markdown") => {
      if (!teamProfile) return;
      if (format === "json") {
        void saveArtifact(
          "acfs-team-profile.json",
          serializeTeamProfileJson(teamProfile),
          "application/json",
        );
        return;
      }

      void saveArtifact(
        "acfs-team-profile-review.md",
        formatTeamProfileReviewMarkdown(teamProfile),
        "text/markdown",
      );
    },
    [teamProfile, saveArtifact],
  );

  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: !canContinue,
    loading: isNavigating,
    label: "Installation finished",
  });

  if (!ready || vpsIP === null) {
    return (
      <div className="flex items-center justify-center py-12">
        <Rocket className="h-8 w-8 animate-pulse text-muted-foreground" />
      </div>
    );
  }

  return (
    <StepPage heading={<RunInstallerHeading />}>
      <section className={styles.section}>
        <h2>
          <b>1</b>Check your choices
        </h2>
        <p>
          {reviewedInstallation
            ? "These come from the team profile you reviewed, down to the exact modules it adds and skips. To change them, discard the reviewed installation at the top of the page."
            : "The command, the module list and the downloads on this page all follow these. If they look right, go straight to the command."}
        </p>
        <div className="grid gap-x-6 gap-y-5 sm:grid-cols-2">
          <div className={form.field}>
            <label htmlFor="installer-mode">Install mode</label>
            <select
              id="installer-mode"
              value={effectiveInstallMode}
              disabled={reviewedInstallation !== null}
              onChange={(event) => {
                if (reviewedInstallation) return;
                const mode = event.target.value;
                if (mode === "safe" || mode === "vibe") setInstallMode(mode);
              }}
              aria-describedby="installer-mode-summary"
              className={form.select}
            >
              <option value="safe">Safe: agents ask first</option>
              <option value="vibe">Vibe: agents don&apos;t ask</option>
            </select>
            <p id="installer-mode-summary">
              {effectiveInstallMode === "vibe"
                ? "Agents just get on with it, and sudo needs no password. That's for a server you could throw away."
                : "Agents ask before they do something, and sudo keeps asking for your password."}
            </p>
          </div>
          <div className={form.field}>
            <label htmlFor="installer-profile">Installation profile</label>
            <select
              id="installer-profile"
              value={moduleProfile}
              disabled={reviewedInstallation !== null}
              onChange={(event) => {
                if (reviewedInstallation) return;
                const profile = manifestSelectionProfiles.find(
                  (item) => item.id === event.target.value && !item.mode,
                );
                if (profile) setModuleProfile(profile.id);
              }}
              aria-describedby="installer-profile-summary"
              className={form.select}
            >
              {manifestSelectionProfiles.filter(
                (profile) => !profile.mode || (reviewedInstallation && profile.id === moduleProfile),
              ).map((profile) => (
                <option key={profile.id} value={profile.id}>
                  {profile.label}
                </option>
              ))}
            </select>
            <p id="installer-profile-summary" role="status">
              {modulePlan.ok
                ? `${modulePlan.selectedCount} of ${modulePlan.availableCount} modules. You'll find the list under the command.`
                : "This profile can't be installed as it is."}
            </p>
          </div>
        </div>
        {modulePlan.warnings.map((warning, index) => (
          <p key={index}>{warning}</p>
        ))}

        {profilePrerequisites.length > 0 && (
          <AlertCard
            variant={missingPrerequisites.length > 0 ? "warning" : "success"}
            title="Set up SSH access and the health check"
          >
            <p>
              For the next steps you need an account you can log in to, a workspace and ACFS Doctor. This
              profile leaves out:
            </p>
            <ul className="my-2 list-disc pl-5">
              {profilePrerequisites.map((id) => (
                <li key={id}>
                  <code>{id}</code>
                </li>
              ))}
            </ul>
            {reviewedInstallation ? (
              <p>
                Your approved team profile is unchanged. Add the missing modules to it and review it again,
                or discard the reviewed installation at the top of the page and use your own choices. You
                can&apos;t go on to the next step without them.
              </p>
            ) : (
              <>
                <label htmlFor="include-wizard-setup" className={form.tick}>
                  <Checkbox
                    id="include-wizard-setup"
                    checked={includeWizardSetup}
                    onCheckedChange={(checked) => setIncludeWizardSetup(checked === true)}
                  />
                  <span>
                    <strong>Include these with the tools I picked.</strong> I&apos;ll look over the updated
                    command before I run it.
                  </span>
                </label>
                <p>
                  It only counts for this profile. The command and every download then have your tools, these
                  modules and whatever they depend on. Until you tick it, the command installs just the
                  profile, and you can&apos;t go on to the next step.
                </p>
              </>
            )}
          </AlertCard>
        )}

        {/* Pinned ref toggle (bd-31ps.8.2) */}
        <div>
          <label htmlFor="pin-ref" className={form.tick}>
            <Checkbox
              id="pin-ref"
              checked={usePinnedRef}
              disabled={reviewedInstallation !== null}
              onCheckedChange={(checked) =>
                handlePinnedRefToggle(checked ? checked !== "indeterminate" : false)
              }
            />
            <span>
              <strong>Pin to specific version</strong>
              For when several machines have to come out exactly the same.
            </span>
          </label>

          {usePinnedRef && (
            <div className={`${form.field} mt-2 sm:ml-9.5`}>
              <input
                type="text"
                value={refDraft}
                disabled={reviewedInstallation !== null}
                onChange={(e) => handlePinnedRefChange(e.target.value)}
                placeholder="main, v1.0.0, or commit SHA"
                aria-label="Git ref to pin the installer to"
                aria-invalid={hasRefError || undefined}
                aria-describedby={hasRefError ? "pin-ref-error" : undefined}
                autoComplete="off"
                spellCheck={false}
                className={form.input}
              />
              {hasRefError && (
                <p id="pin-ref-error" role="alert" className={form.wrong}>
                  That can&apos;t be a version. Use only letters, numbers, dots, dashes, underscores and
                  slashes, or turn pinning off. Until then there&apos;s no command and nothing to download.
                </p>
              )}
              <p>
                <code>main</code> is the latest, a tag like <code>v1.0.0</code> is a stable release, and a full
                commit SHA is exactly the same files every time.
              </p>
            </div>
          )}
        </div>
      </section>

      <section className={styles.section}>
        <h2>
          <b>2</b>Paste this into your VPS
        </h2>
        <p>
          Go to the terminal where you&apos;re connected to your server. On a fresh one, the prompt looks like{" "}
          <code>root@vps:~#</code>. Run this command from that root session. It creates the{" "}
          <code>{effectiveSSHUsername}</code> user automatically during installation.
        </p>

        <div className={installCommand ? css.hero : undefined}>
          {installCommand ? (
            <CommandCard
              key={currentCheckpoint?.persistKey ?? "preparing-installer-checkpoint"}
              command={installCommand}
              description="Agent Flywheel installer one-liner"
              runLocation="vps"
              showCheckbox={currentCheckpoint !== null && missingPrerequisites.length === 0}
              persistKey={currentCheckpoint?.persistKey}
              className={css.card}
            />
          ) : (
            <div role="alert" className={styles.note} data-kind="error">
              <AlertCircle aria-hidden="true" />
              <div>
                <p className={styles.noteTitle}>Installation command blocked</p>
                {hasRefError && (
                  <p>Fix the version you pinned first. Then you get the command and the downloads.</p>
                )}
                {modulePlan.errors.map((error, index) => (
                  <p key={index}>{error}</p>
                ))}
                {modulePlan.ok && modulePlan.selectedCount === 0 && (
                  <p>Pick a profile with at least one module.</p>
                )}
              </div>
            </div>
          )}
        </div>
        {installCommand && !currentCheckpoint && (
          <p role={checkpointError ? "alert" : "status"}>
            {checkpointError
              ? "This browser could not prepare the installation acknowledgement, the box you tick when the command is done. Reload the wizard over HTTPS in a browser with secure hashing support. A box you ticked earlier doesn't count for this command."
              : "Preparing the box you tick when this command is done..."}
          </p>
        )}
        {installCommand && currentCheckpoint && (
          <p>
            Tick the box only when the installer has finished on this server. It belongs to this exact command:
            with another profile, mode, version, username or server, you tick it again.
          </p>
        )}
        <p>
          It runs on your VPS, not on your own computer, and it&apos;s all open source. You can read{" "}
          <TrackedLink
            href={`${REPOSITORY_URL}/blob/${effectiveSourceRef}/install.sh`}
            trackingId="install-sh-source"
            className={LINK}
          >
            install.sh
          </TrackedLink>{" "}
          or{" "}
          <TrackedLink href={REPOSITORY_URL} trackingId="github-repo" className={LINK}>
            the whole repository
          </TrackedLink>{" "}
          before you run it.
        </p>

        <div>
          <DetailsSection summary="What this command installs">
            <p className={styles.text}>
              Everything in {selectedProfile?.label ?? "the selected profile"}, with what those tools need to
              run. It doesn&apos;t ask for anything that isn&apos;t in this list.
            </p>
            <ol className="mt-5 grid gap-x-8 gap-y-3.5 sm:grid-cols-2">
              {modulePlan.included.map((entry) => (
                <li key={entry.id} className="min-w-0 leading-normal text-muted-foreground">
                  <strong className="font-mono text-[0.9375rem]">
                    [Phase {entry.phase}] {entry.id}
                  </strong>
                  <span className="block">
                    {entry.description}
                    {entry.reason.startsWith("dependency") && ` (${entry.reason})`}
                  </span>
                </li>
              ))}
            </ol>
          </DetailsSection>

          <DetailsSection summary="What every part of the command does">
            <dl className={styles.facts}>
              <div>
                <dt>
                  <code>curl -fsSL &quot;https://...&quot;</code>
                </dt>
                <dd>
                  Downloads the script from GitHub. <code>-f</code> stops at an HTTP error, <code>-s</code> keeps
                  it quiet, <code>-S</code> still shows errors, and <code>-L</code> follows redirects.
                </dd>
              </div>
              <div>
                <dt>
                  <code>| bash</code>
                </dt>
                <dd>Hands the script to bash, the shell, which runs it.</dd>
              </div>
              <div>
                <dt>
                  <code>-s -- --yes</code>
                </dt>
                <dd>
                  Gives <code>--yes</code> to the script: don&apos;t ask me to confirm, just install.
                </dd>
              </div>
              <div>
                <dt>
                  <code>--mode {effectiveInstallMode}</code>
                </dt>
                <dd>The install mode from above.</dd>
              </div>
              {installerTargetUbuntuVersion &&
                installCommand?.includes(`--target-ubuntu=${installerTargetUbuntuVersion}`) && (
                  <div>
                    <dt>
                      <code>--target-ubuntu={installerTargetUbuntuVersion}</code>
                    </dt>
                    <dd>
                      Lets it upgrade your server to Ubuntu {installerTargetUbuntuVersion} first. Without this, a
                      server on 22.04 or 24.04 stays on that. If yours is on {installerTargetUbuntuVersion}{" "}
                      already, there&apos;s nothing to upgrade.
                    </dd>
                  </div>
                )}
              {usePinnedRef && safePinnedRef && (
                <div>
                  <dt>
                    <code>--ref &quot;{safePinnedRef}&quot;</code>
                  </dt>
                  <dd>Takes every installer file from the version you pinned.</dd>
                </div>
              )}
            </dl>
            <h3 className="mt-7">Is curl | bash safe?</h3>
            <p className={`${styles.text} mt-1.5`}>
              Only if you trust where the script comes from, so you&apos;re right to be careful. This one you can{" "}
              <TrackedLink
                href={`${REPOSITORY_URL}/blob/${effectiveSourceRef}/install.sh`}
                trackingId="install-sh-source-inline"
                className={LINK}
              >
                read line by line
              </TrackedLink>{" "}
              first.
            </p>
          </DetailsSection>

          {/* Poor-network & Pre-cached Install (Verified Installer Cache) */}
          <DetailsSection summary="Slow or flaky connection? Use a pre-cached installer">
            <p className={styles.text}>
              If your VPS has trouble reaching the sites that the install scripts come from, download those
              scripts on another machine first and copy them over. That has to be one with ACFS on it already,
              because <code>acfs</code> does the downloading. If you don&apos;t have one, run the normal command
              again: it picks up where it stopped.
            </p>
            {cachedInstallCommand ? (
              <div className="mt-6 space-y-8">
                <div className="space-y-3">
                  <h3>1. Build the cache where the connection is good</h3>
                  <CommandCard
                    command={`acfs installer-cache build --arch ${reviewedInstallation?.architecture ?? "x86_64"} --ubuntu-version ${installerTargetUbuntuVersion} --output /tmp/acfs-cache`}
                    description="Build the verified installer cache"
                    runLocation="local"
                  />
                  <p className={styles.text}>
                    For a VPS with an ARM64 processor, write <code>aarch64</code> instead of <code>x86_64</code>.
                    The cache is for Ubuntu {installerTargetUbuntuVersion}, which is what your server runs
                    after any upgrade, even if you rented it with an older one.
                  </p>
                </div>
                <div className="space-y-3">
                  <h3>2. Copy it to your VPS</h3>
                  <CommandCard
                    command={`ssh ${cacheTransferTarget} 'install -d -m 700 ${VERIFIED_INSTALLER_CACHE_PATH}'`}
                    description="Create the cache directory on the VPS"
                    runLocation="local"
                  />
                  <CommandCard
                    command={`scp -r /tmp/acfs-cache/acfs-installer-cache/. '${cacheScpTarget}:${VERIFIED_INSTALLER_CACHE_PATH}/'`}
                    description="Copy the cache to the VPS"
                    runLocation="local"
                  />
                </div>
                <div className="space-y-3">
                  <h3>3. Run the installer with the cache</h3>
                  <CommandCard
                    command={cachedInstallCommand}
                    description="Installer one-liner using the local cache"
                    runLocation="vps"
                  />
                </div>
              </div>
            ) : (
              <p className={`${form.wrong} mt-4`}>
                Fix what blocks the installation above first. Then you can build a cache for it.
              </p>
            )}
            <h3 className="mt-8">What the cache is, and what it isn&apos;t</h3>
            <ul className={`${styles.text} mt-2 list-disc space-y-1.5 pl-5`}>
              <li>
                It holds the install scripts of the tools, each checked against its approved SHA-256. My own
                installer still comes from GitHub.
              </li>
              <li>The VPS still needs the internet for APT packages, Cargo crates and the language registries.</li>
              <li>There are only public scripts in it, never credentials, API keys or tokens.</li>
            </ul>
          </DetailsSection>
        </div>
      </section>

      <section className={styles.section}>
        <h2>
          <b>3</b>Let it work
        </h2>
        <p>
          Once you press <kbd>Enter</kbd>, a lot of text scrolls by. That&apos;s normal, and you don&apos;t have
          to read it. This is what happens:
        </p>
        <AlertCard variant="warning" title="Don't close the terminal">
          Stay connected until it&apos;s done, and keep your computer awake.
        </AlertCard>

        <ol className={css.timeline}>
          <li>
            <h3>
              <small>Only if your server has an older Ubuntu</small>
              It upgrades Ubuntu first
            </h3>
            <p>
              Going to {installerTargetUbuntuVersion ?? ACFS_RECOMMENDED_UBUNTU} takes 30 to 60 minutes for each
              release on the way. The server reboots after each one, which cuts your connection, and the upgrade
              carries on by itself.{" "}
              <strong>Don&apos;t start the installer again while that&apos;s going on.</strong> Wait a minute,{" "}
              <Jargon term={ssh}>SSH</Jargon> back in, and watch it with this:
            </p>
            <CommandCard
              command="journalctl -u acfs-upgrade-resume -f"
              description="Follow the Ubuntu upgrade"
              runLocation="vps"
            />
            <p>
              In the middle of an upgrade the server can refuse SSH for ten minutes or longer. That&apos;s normal,
              so try again later. Don&apos;t restart it from your provider&apos;s website, because that can break
              Ubuntu.
            </p>
            <p>
              After the last reboot the installation starts by itself. SSH in once more and watch it with this:
            </p>
            <CommandCard
              command="journalctl -u acfs-continue-install -f"
              description="Follow the installation"
              runLocation="vps"
            />
            <p>If the server greets you with a command instead, run that one.</p>
          </li>
          <li>
            <h3>
              <small>At the start</small>
              It may ask for your public key
            </h3>
            <p>
              That&apos;s if you logged in with a password and root has no key yet. Paste the one line from{" "}
              <code>~/.ssh/acfs_ed25519.pub</code> on your computer, the key you made in step 3, and press{" "}
              <kbd>Enter</kbd>. If root has keys already, it copies them to <code>{effectiveSSHUsername}</code>,
              each one only once.
            </p>
            <p>
              Did you press <kbd>Enter</kbd> without a key? Let it finish. Its last message then has a red part
              about SSH keys. Do what it says before you reconnect as <code>{effectiveSSHUsername}</code>.
            </p>
          </li>
          <li>
            <h3>
              <small>25 to 35 minutes</small>
              It goes through nine phases
            </h3>
            <OutputPreview>
              {PHASES.map((phase, index) => (
                <p key={phase} className="pl-[6ch] -indent-[6ch]">
                  <span className="text-[#7fa6ff]">[{index + 1}/9]</span> {phase}
                </p>
              ))}
            </OutputPreview>
            <p>Between those, the sign at the start of a line tells you how it&apos;s going:</p>
            <ul className={css.signs}>
              <li>
                <CheckCircle2 aria-hidden="true" className="text-green" />
                <span>
                  <strong>A green check:</strong> that part is done.
                </span>
              </li>
              <li>
                <AlertTriangle aria-hidden="true" className="text-amber" />
                <span>
                  <strong>A yellow warning:</strong> not serious, it carries on.
                </span>
              </li>
              <li>
                <XCircle aria-hidden="true" className="text-destructive" />
                <span>
                  <strong>A red X:</strong> something failed. It goes on with the rest if it can, and lists what
                  failed at the end.
                </span>
              </li>
            </ul>
          </li>
          <li>
            <h3>
              <small>At the end</small>
              It says it&apos;s complete
            </h3>
            <OutputPreview>
              <p className="text-green">ACFS Installation Complete!</p>
              <p>...</p>
              <p>{reconnectCommand}</p>
            </OutputPreview>
            <p>
              That last line is how you log in as <code>{effectiveSSHUsername}</code>, and you&apos;ll do it in
              the next step. Leave this terminal open until that works.
            </p>
          </li>
        </ol>
      </section>

      <section className={styles.section}>
        <h2>If something looks wrong</h2>
        <p>
          You can run the installer as often as you like. It skips what&apos;s done and goes on from there.
        </p>
        <dl className={styles.facts}>
          <div>
            <dt>The connection drops</dt>
            <dd>
              Unless it&apos;s upgrading Ubuntu, SSH back in as root and run the same command again. If the
              installer is still going, you see its progress. If it stopped, it picks up after the last phase it
              finished.
            </dd>
          </div>
          <div>
            <dt>Nothing seems to happen</dt>
            <dd>
              Some parts print nothing for minutes. While the cursor blinks, it&apos;s working. To be sure, SSH in
              from a second terminal and look at the log. If nothing new has come for 10 minutes or more, run the
              installer again.
              <CommandCard
                command={`tail -f /home/${effectiveSSHUsername}/.acfs/logs/install-*.log`}
                description="Follow the installer's log"
                runLocation="vps"
                className="mt-3.5 mb-1.5"
              />
            </dd>
          </div>
          <div>
            <dt>It stops with an error, or finishes with failures</dt>
            <dd>
              Run the same command again, and it retries what failed. If the log tells you to continue as{" "}
              <code>{effectiveSSHUsername}</code>, reconnect as that user and run the resume command it gives you.
              Otherwise, stay in the root session.
            </dd>
          </div>
        </dl>
        {/* Optional drill on reading real installer output (bd-hjbld) */}
        <InstallerOutputDrill />
      </section>

      <section className={styles.section}>
        <h2>Keep a copy of this setup</h2>
        <p>
          For the next server, or for somebody who has to look after this one. Your server&apos;s address and
          your provider credentials aren&apos;t in there, so keep those in your password manager.
        </p>
        <dl className={styles.facts}>
          <div>
            <dt>Runbook</dt>
            <dd>
              The exact installer command, the SSH commands to get back in, and how to collect what you need
              when you ask for help.
              <span className="mt-3 flex flex-wrap gap-2.5">
                <Button
                  type="button"
                  variant="outline"
                  onClick={() => handleRunbookDownload("json")}
                  disabled={!handoffRunbook}
                  aria-label="Runbook JSON — download JSON handoff runbook"
                >
                  <FileJson />
                  Runbook JSON
                </Button>
                <Button
                  type="button"
                  variant="outline"
                  onClick={() => handleRunbookDownload("markdown")}
                  disabled={!handoffRunbook}
                  aria-label="Runbook Markdown — download Markdown handoff runbook"
                >
                  <FileText />
                  Runbook Markdown
                </Button>
              </span>
            </dd>
          </div>
          <div>
            <dt>Provider packet</dt>
            <dd>
              The provider, plan and Ubuntu version you chose.
              <span className="mt-3 flex flex-wrap gap-2.5">
                <Button
                  type="button"
                  variant="outline"
                  onClick={handleProviderPacketDownload}
                  disabled={!providerProvisioningPacket}
                  aria-label="Provider Packet — download the provider provisioning packet as JSON"
                >
                  <FileJson />
                  Provider Packet
                </Button>
              </span>
            </dd>
          </div>
          <div>
            <dt>Team profile</dt>
            <dd>
              Your choices as a file that a teammate can load at the bottom of this page. The review is the same
              thing for reading.
              <span className="mt-3 flex flex-wrap gap-2.5">
                <Button
                  type="button"
                  variant="outline"
                  onClick={() => handleTeamProfileDownload("json")}
                  disabled={!teamProfile}
                  aria-label="Team Profile — download the redacted team profile as JSON"
                >
                  <FileJson />
                  Team Profile
                </Button>
                <Button
                  type="button"
                  variant="outline"
                  onClick={() => handleTeamProfileDownload("markdown")}
                  disabled={!teamProfile}
                  aria-label="Profile Review — download the team profile review as Markdown"
                >
                  <FileText />
                  Profile Review
                </Button>
              </span>
            </dd>
          </div>
        </dl>
        {/* Always rendered so the live region exists before its first message. */}
        <p role="status" aria-live="polite" className={downloadStatus ? undefined : "sr-only"}>
          {downloadStatus ?? ""}
        </p>
      </section>

      <SimplerGuide>
        <GuideExplain term="the installer">
          <p>
            A script that sets up your server for you. The command downloads it and runs it, and it installs the
            profile you picked with everything that profile needs. A small profile doesn&apos;t install every
            tool.
          </p>
          <p className="mt-3">
            It&apos;s <Jargon term={idempotent}>idempotent</Jargon>, which means you can safely run it again.
          </p>
        </GuideExplain>

        <GuideSection title="Every step">
          <div className="space-y-6">
            <GuideStep number={1} title="Make sure you're in the root shell on your VPS">
              <p>
                Your <Jargon term={terminal}>terminal</Jargon> should show something like{" "}
                <code>root@vps:~#</code>, with a <code>#</code> at the end, before you paste the installer.
              </p>
              <p className="mt-3">
                If it shows <code>ubuntu@vps:~$</code>, run <code>sudo -i</code> first and wait until it says{" "}
                <code>root@vps:~#</code>. If sudo asks for a password, it wants the one of the ubuntu account on
                the server, not the VPS root password or your provider website password. If you only have the VPS
                root password, use root SSH or the provider console instead of retrying sudo.
              </p>
              <p className="mt-3">
                If it shows the name of your own computer, you&apos;re not on the server yet. SSH in first.
              </p>
            </GuideStep>
            <GuideStep number={2} title="Copy the install command">
              Click the big white <strong>Copy</strong> button under the command. It&apos;s a long one, and the
              button takes all of it.
            </GuideStep>
            <GuideStep number={3} title="Paste it and press Enter">
              Click into the terminal that&apos;s connected to your VPS, paste the command, and press{" "}
              <kbd>Enter</kbd>.
            </GuideStep>
            <GuideStep number={4} title="Wait">
              Get a coffee. It downloads and installs a lot of tools. Leave the terminal window open until you
              see &quot;ACFS Installation Complete!&quot;.
            </GuideStep>
            <GuideStep number={5} title="Tick the box under the command">
              Then you can go on to the next step.
            </GuideStep>
          </div>
        </GuideSection>

        <GuideSection title="Where it can look stuck">
          <ul className="list-disc space-y-2 pl-5">
            <li>
              <strong>Rust</strong> is a download of about 300 MB. That can take 2 to 5 minutes, depending on
              your server.
            </li>
            <li>
              <strong>Oh My Zsh</strong> gets its plugins from GitHub. When GitHub is slow, that takes a minute.
            </li>
          </ul>
        </GuideSection>

        <GuideTip>
          Did your server start on an older Ubuntu? While it&apos;s upgrading, you can also SSH in and run{" "}
          <code>/var/lib/acfs/check_status.sh</code> to see how far it is.
        </GuideTip>

        <GuideCaution>
          If you close the window by accident, SSH back in and run the same command again. Only while it&apos;s
          upgrading Ubuntu do you leave it alone.
        </GuideCaution>
      </SimplerGuide>

      {/* Unlocked by the installer card's "I ran this command" checkbox
          (mirrors the doctor gate on the status-check step). */}
      <div className="space-y-4">
        {!installerAcknowledged && (
          <p id="run-installer-continue-hint" className={styles.text}>
            Is it done? Tick <strong>&ldquo;I ran this command&rdquo;</strong> under the command, and you can go
            on.
          </p>
        )}
        <Button
          ref={forwardCtaRef}
          data-wizard-primary-cta
          onClick={handleContinue}
          disabled={!canContinue}
          aria-describedby={!installerAcknowledged ? "run-installer-continue-hint" : undefined}
          size="xl"
          className="max-sm:w-full"
          disableMotion
        >
          {isNavigating ? "Loading..." : "Installation finished"}
          <ArrowRight className="size-5" />
        </Button>
      </div>
    </StepPage>
  );
}
