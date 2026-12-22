"use client";

import { useQuery } from "@tanstack/react-query";
import { FileJson, FileText } from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { AlertCard, DetailsSection, OutputPreview } from "@/components/alert-card";
import { CommandCard, commandCompletionKeys } from "@/components/command-card";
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
import { STEP_HEADING, StepHeader, StepLoading } from "@/components/wizard/step-header";
import { Checkbox } from "@/components/ui/checkbox";
import {
  buildHandoffRunbook,
  buildInstallCommandDetails,
  buildTeamProfile,
  formatHandoffRunbookMarkdown,
  formatScpTarget,
  formatSshTarget,
  formatTeamProfileReviewMarkdown,
  serializeHandoffRunbookJson,
  serializeTeamProfileJson,
} from "@/lib/commandBuilder";
import { manifestProvenance, manifestSelectionProfiles } from "@/lib/generated/manifest-modules";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import {
  createInstallerCheckpoint,
  type InstallerCheckpoint,
  type InstallerCheckpointInput,
  installerCheckpointMatches,
} from "@/lib/installerCheckpoint";
import { getMissingWizardPrerequisites, resolveModuleSelection } from "@/lib/moduleSelection";
import {
  buildProviderProvisioningPacket,
  serializeProviderProvisioningPacketJson,
} from "@/lib/providerProvisioningPacket";
import {
  normalizeGitRef,
  useACFSRef,
  useInstallMode,
  useModuleProfile,
  useModuleSelection,
  useSSHUsername,
  useUserOS,
  useVPSIP,
  useVPSReadinessSelection,
  useWizardSetup,
  type VPSReadinessSelection,
} from "@/lib/userPreferences";
import { copyTextToClipboard, safeGetItem, withCurrentSearch } from "@/lib/utils";
import { ACFS_RECOMMENDED_UBUNTU } from "@/lib/vpsProviders";
import { useWizardInstallation } from "@/lib/wizardInstallation";
import {
  canAccessWizardStep,
  getCompletedSteps,
  getNextReachableWizardStep,
  markStepComplete,
  useWizardForwardNav,
} from "@/lib/wizardSteps";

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

const CODE =
  "rounded bg-muted px-1.5 py-0.5 font-mono text-[length:max(0.875em,0.75rem)] text-foreground [overflow-wrap:anywhere]";
const LINK =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";
const SELECT =
  "mt-1.5 h-11 w-full rounded-lg border border-border bg-background px-3 text-base text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-70 sm:max-w-md sm:text-sm";
const ROW = "grid gap-x-6 gap-y-1.5 py-4 sm:grid-cols-[13rem_minmax(0,1fr)]";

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
        ? `Download failed. Copied the contents of ${filename} to your clipboard instead.`
        : `Download failed. Copy the text instead (${filename}).`;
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
    return <StepLoading />;
  }

  return (
    <div className="space-y-10">
      <StepHeader
        step={9}
        time="15 to 25 minutes"
        lead="One command installs the profile you review below, including its required dependencies."
      >
        Run the Agent Flywheel installer
      </StepHeader>

      {/* The command */}
      <section className="space-y-4">
        <div>
          <h2 className={STEP_HEADING}>Paste this command in your SSH session</h2>
          <p className="mt-2 max-w-[62ch] text-muted-foreground">
            For a fresh VPS, your terminal prompt should look like{" "}
            <code className={CODE}>root@vps:~#</code>. Run this command from that root session; ACFS
            creates the <code className={CODE}>{effectiveSSHUsername}</code> user automatically
            during installation.
          </p>
        </div>

        {installCommand ? (
          <CommandCard
            key={currentCheckpoint?.persistKey ?? "preparing-installer-checkpoint"}
            command={installCommand}
            description="Agent Flywheel installer one-liner"
            runLocation="vps"
            showCheckbox={currentCheckpoint !== null && missingPrerequisites.length === 0}
            persistKey={currentCheckpoint?.persistKey}
          />
        ) : (
          <div
            role="alert"
            className="space-y-1 rounded-lg border border-destructive/50 bg-destructive/5 p-4 text-sm leading-relaxed text-foreground"
          >
            <p className="font-semibold">Installation command blocked</p>
            {hasRefError && (
              <p>Fix the pinned ref before copying commands or exporting artifacts.</p>
            )}
            {modulePlan.errors.map((error, index) => (
              <p key={index}>{error}</p>
            ))}
            {modulePlan.ok && modulePlan.selectedCount === 0 && (
              <p>Select a profile with at least one module.</p>
            )}
          </div>
        )}
        {installCommand && !currentCheckpoint && (
          <p role={checkpointError ? "alert" : "status"} className="text-sm text-muted-foreground">
            {checkpointError
              ? "This browser could not prepare the installation acknowledgement. Reload the wizard over HTTPS in a browser with secure hashing support. No earlier acknowledgement will be reused."
              : "Preparing the acknowledgement for this host and installer command…"}
          </p>
        )}
        <div className="max-w-[68ch] space-y-2 text-sm leading-relaxed text-muted-foreground">
          {installCommand && missingPrerequisites.length > 0 && (
            <p className="text-foreground">
              This selection leaves out modules that the rest of this setup needs. Fix that under{" "}
              <a href="#installer-options" className={LINK}>
                Change what gets installed
              </a>{" "}
              before you run the command.
            </p>
          )}
          {installCommand && (
            <p>
              It installs {modulePlan.selectedCount} modules with the{" "}
              {selectedProfile?.label ?? "selected"} profile, in {effectiveInstallMode} mode.{" "}
              <a href="#installer-options" className={LINK}>
                Change what gets installed
              </a>
            </p>
          )}
          <p>
            The script is open source and runs only on{" "}
            <strong className="text-foreground">your VPS</strong>, not your local computer. You can
            inspect every line first:{" "}
            <TrackedLink
              href={`https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/blob/${effectiveSourceRef}/install.sh`}
              trackingId="install-sh-source"
              className={LINK}
            >
              install.sh
            </TrackedLink>{" "}
            or the{" "}
            <TrackedLink
              href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup"
              trackingId="github-repo"
              className={LINK}
            >
              full repository
            </TrackedLink>
            .
          </p>
          {installCommand && currentCheckpoint && (
            <p>
              Tick the box only after this command finishes on this VPS. If you change the profile,
              mode, pinned ref, username, or host, you tick it again for the new command.
            </p>
          )}
        </div>
      </section>

      {/* What to expect while it runs, in the order it can come up. */}
      <section className="space-y-4">
        <h2 className={STEP_HEADING}>While it runs</h2>

        <AlertCard variant="warning" title="Don't close the terminal">
          Stay connected during installation. If disconnected, <Jargon term="ssh">SSH</Jargon> back
          in and check if it&apos;s still running.
        </AlertCard>

        <OutputPreview title="When it finishes, you should see">
          <p className="text-green">✔ Agent Flywheel installation complete!</p>
          <p className="text-muted-foreground">Please reconnect as: {reconnectCommand}</p>
        </OutputPreview>

        <dl className="divide-y divide-border border-y border-border text-sm leading-relaxed">
          <div className={ROW}>
            <dt className="font-semibold text-foreground">Lots of text scrolls by</dt>
            <dd className="min-w-0 space-y-2 text-muted-foreground">
              <p>That is normal. The marks tell you how it is going:</p>
              <ul className="space-y-1">
                <li>
                  <span className="font-medium text-green">✔ Green checkmark</span>: step completed
                  successfully
                </li>
                <li>
                  <span className="font-medium text-amber">⚠ Yellow warning</span>: non-critical
                  issue, installer continues
                </li>
                <li>
                  <span className="font-medium text-destructive">✖ Red X</span>: something failed,
                  but the installer will retry or skip
                </li>
              </ul>
              <p>
                Wait for the final &quot;Installation complete&quot; message. If you see errors, you
                can always re-run the installer; it will retry failed steps.
              </p>
            </dd>
          </div>
          <div className={ROW}>
            <dt className="font-semibold text-foreground">It asks for your public key</dt>
            <dd className="min-w-0 space-y-2 text-muted-foreground">
              <p>
                This can happen if you connected to root with a password and root has no SSH key yet.
                Paste the single line from <code className={CODE}>~/.ssh/acfs_ed25519.pub</code>, the
                public key you generated earlier, and press Enter.
              </p>
              <p>
                If your root account already has SSH keys, ACFS copies them to the{" "}
                <code className={CODE}>{effectiveSSHUsername}</code> user it creates.
              </p>
              <p>
                If you press Enter to skip the key prompt, finish the install and follow the red
                SSH-key command in the final summary before trying to reconnect as{" "}
                <code className={CODE}>{effectiveSSHUsername}</code>. If the same public key appears
                more than once from earlier setup attempts, ACFS keeps exact duplicates from being
                copied again.
              </p>
            </dd>
          </div>
          <div className={ROW}>
            <dt className="font-semibold text-foreground">It upgrades Ubuntu first</dt>
            <dd className="min-w-0 text-muted-foreground">
              Installing takes 15–25 minutes on a current Ubuntu. If your VPS started on an older
              Ubuntu, the installer upgrades it first: 30–60 minutes per version hop, with reboots.
            </dd>
          </div>
          <div className={ROW}>
            <dt className="font-semibold text-foreground">Your connection drops</dt>
            <dd className="min-w-0 space-y-2 text-muted-foreground">
              <ol className="list-decimal space-y-1 pl-5">
                <li>SSH back into the VPS.</li>
                <li>Check the latest ACFS log to see whether installation is still active.</li>
                <li>
                  If it stopped, run the same installer command again so the checkpointed install can
                  resume.
                </li>
              </ol>
              <p>The installer is designed to be run multiple times safely.</p>
              <p>
                If the installer log explicitly tells you to continue as{" "}
                <code className={CODE}>{effectiveSSHUsername}</code>, reconnect as that user and run
                the resume command from the log. Otherwise, stay in the root session and re-run the
                command above; it is designed to resume safely.
              </p>
            </dd>
          </div>
        </dl>

        {/* Optional drill on reading real installer output (bd-hjbld) */}
        <InstallerOutputDrill />
      </section>

      {/* Options. Each one rewrites the command above. */}
      <section
        id="installer-options"
        aria-labelledby="installer-options-heading"
        className="scroll-mt-20"
      >
        <h2 id="installer-options-heading" className={STEP_HEADING}>
          Change what gets installed
        </h2>
        <p className="mt-2 max-w-[62ch] text-muted-foreground">
          You can leave these as they are. Anything you change here updates the command above and
          every handoff file.
        </p>

        <div className="mt-5 divide-y divide-border border-y border-border">
          <div className="py-5">
            <label
              htmlFor="installer-profile"
              className="block text-sm font-medium text-foreground"
            >
              Installation profile
            </label>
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
              className={SELECT}
            >
              {manifestSelectionProfiles
                .filter(
                  (profile) =>
                    !profile.mode || (reviewedInstallation && profile.id === moduleProfile),
                )
                .map((profile) => (
                  <option key={profile.id} value={profile.id}>
                    {profile.label}
                  </option>
                ))}
            </select>
            <p
              id="installer-profile-summary"
              role="status"
              className="mt-2 max-w-[68ch] text-sm leading-relaxed text-muted-foreground"
            >
              {modulePlan.ok
                ? `${modulePlan.selectedCount} of ${modulePlan.availableCount} modules selected. Install mode: ${effectiveInstallMode}.`
                : "This profile cannot produce an executable installation plan."}{" "}
              The installer, cached command, runbook, provider packet, and team profile use this
              same selection.
              {reviewedInstallation &&
                " Exact module and skip overrides from the reviewed file remain active. Discard the reviewed installation before changing its choices."}
            </p>
            {modulePlan.warnings.map((warning, index) => (
              <p
                key={index}
                className="mt-2 max-w-[68ch] text-sm leading-relaxed text-muted-foreground"
              >
                {warning}
              </p>
            ))}

            {profilePrerequisites.length > 0 && (
              <AlertCard
                variant={missingPrerequisites.length > 0 ? "warning" : "info"}
                title="Set up SSH access and the health check"
                className="mt-4"
              >
                <div className="space-y-3">
                  <p>
                    The guided setup needs a working SSH account, workspace, and ACFS Doctor before
                    you can reconnect and verify this installation. This profile omits:
                  </p>
                  <ul className="list-disc pl-5 font-mono text-[0.8125rem] text-foreground">
                    {profilePrerequisites.map((id) => (
                      <li key={id}>{id}</li>
                    ))}
                  </ul>
                  {reviewedInstallation ? (
                    <p>
                      Your approved team profile is unchanged. Add the missing modules to that
                      profile and review it again, or discard the reviewed installation above and
                      use your saved wizard choices. You cannot continue this fresh setup without
                      these prerequisites.
                    </p>
                  ) : (
                    <>
                      <label
                        htmlFor="include-wizard-setup"
                        className="flex min-h-11 cursor-pointer items-start gap-3 py-2 text-foreground"
                      >
                        <Checkbox
                          id="include-wizard-setup"
                          checked={includeWizardSetup}
                          onCheckedChange={(checked) => setIncludeWizardSetup(checked === true)}
                          className="mt-0.5"
                        />
                        <span className="min-w-0">
                          Include these setup modules with my selected tools. I will review and run
                          the updated command above.
                        </span>
                      </label>
                      <p>
                        This choice applies to this profile. The updated command and every handoff
                        artifact list the selected tools plus these prerequisites and their required
                        dependencies. Until you opt in, the command above keeps the original CLI
                        selection and cannot unlock the next wizard step.
                      </p>
                    </>
                  )}
                </div>
              </AlertCard>
            )}
          </div>

          <div className="py-5">
            <label htmlFor="installer-mode" className="block text-sm font-medium text-foreground">
              Install mode
            </label>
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
              className={SELECT}
            >
              <option value="safe">Safe: keep agent confirmations</option>
              <option value="vibe">Vibe: skip agent confirmations</option>
            </select>
            <p
              id="installer-mode-summary"
              className="mt-2 max-w-[68ch] text-sm leading-relaxed text-muted-foreground"
            >
              Safe keeps agent confirmation prompts and does not enable passwordless sudo. Vibe
              enables passwordless sudo and skips agent confirmations for a throwaway VPS. Changing
              the mode keeps your selected tools.
            </p>
          </div>

          {/* Pinned ref toggle (bd-31ps.8.2) */}
          <div className="py-3">
            {/* The whole row is the label so the 20px box gets a 44px tap target. */}
            <label htmlFor="pin-ref" className="flex min-h-11 cursor-pointer items-start gap-3 py-2">
              <Checkbox
                id="pin-ref"
                checked={usePinnedRef}
                disabled={reviewedInstallation !== null}
                onCheckedChange={(checked) =>
                  handlePinnedRefToggle(checked ? checked !== "indeterminate" : false)
                }
              />
              <span className="min-w-0 flex-1">
                <span className="block text-sm font-medium text-foreground">
                  Pin to specific version
                </span>
                <span className="mt-0.5 block text-sm leading-relaxed text-muted-foreground">
                  Use a specific commit or tag for reproducible installs across multiple machines.
                </span>
              </span>
            </label>

            {usePinnedRef && (
              <div className="mb-2 mt-1 space-y-2 pl-8 text-sm leading-relaxed text-muted-foreground">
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
                  className="h-11 w-full rounded-lg border border-border bg-background px-3 font-mono text-base text-foreground placeholder:text-muted-foreground focus-visible:border-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring aria-invalid:border-destructive sm:max-w-md sm:text-sm"
                />
                <p className="max-w-[62ch]">
                  Use <code className={CODE}>main</code> for latest, a tag like{" "}
                  <code className={CODE}>v1.0.0</code> for stable releases, or a full SHA for exact
                  reproducibility.
                </p>
                {hasRefError && (
                  <p id="pin-ref-error" role="alert" className="max-w-[62ch] text-destructive">
                    Invalid ref format. Allowed characters: letters, numbers,{" "}
                    <code className={CODE}>.</code>, <code className={CODE}>_</code>,{" "}
                    <code className={CODE}>-</code>, and <code className={CODE}>/</code>. Enter a
                    valid ref or turn off pinning; no installer command or handoff artifact is
                    available until then.
                  </p>
                )}
              </div>
            )}
          </div>
        </div>
      </section>

      {/* Details for the curious, and the slow-network route */}
      <div>
        <DetailsSection summary="What this command installs">
          <p className="mb-3 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
            This is the resolved module list for {selectedProfile?.label ?? "the selected profile"},
            including dependency closure. Tools outside this list are not requested.
          </p>
          <ol className="grid gap-x-8 gap-y-3 text-sm leading-relaxed lg:grid-cols-2">
            {modulePlan.included.map((entry) => (
              <li key={entry.id} className="min-w-0">
                <span className="font-mono text-[0.8125rem] text-foreground [overflow-wrap:anywhere]">
                  [Phase {entry.phase}] {entry.id}
                </span>
                <p className="text-muted-foreground">
                  {entry.description} ({entry.reason})
                </p>
              </li>
            ))}
          </ol>
        </DetailsSection>

        <DetailsSection summary="What does this command actually do? (technical breakdown)">
          <dl className="max-w-[68ch] space-y-4 text-sm leading-relaxed text-muted-foreground">
            <div>
              <dt>
                <code className={CODE}>curl -fsSL &quot;https://...&quot;</code>
              </dt>
              <dd className="mt-1.5">
                Downloads the script from GitHub. <code className={CODE}>-f</code> fails on HTTP
                errors, <code className={CODE}>-s</code> is silent mode,{" "}
                <code className={CODE}>-S</code> shows errors, and{" "}
                <code className={`${CODE} whitespace-nowrap`}>-L</code> follows redirects.
              </dd>
            </div>
            <div>
              <dt>
                <code className={CODE}>| bash</code>
              </dt>
              <dd className="mt-1.5">Pipes the downloaded script to bash (the shell) to run it.</dd>
            </div>
            <div>
              <dt>
                <code className={CODE}>-s -- --yes</code>
              </dt>
              <dd className="mt-1.5">
                Passes <code className={CODE}>--yes</code> to the script, meaning &quot;don&apos;t
                ask for confirmation, just install.&quot;
              </dd>
            </div>
            <div>
              <dt>
                <code className={CODE}>--mode {effectiveInstallMode}</code>
              </dt>
              <dd className="mt-1.5">
                Tells the installer which mode to use based on your wizard selection.
              </dd>
            </div>
            {installerTargetUbuntuVersion &&
              installCommand?.includes(`--target-ubuntu=${installerTargetUbuntuVersion}`) && (
                <div>
                  <dt>
                    <code className={CODE}>--target-ubuntu={installerTargetUbuntuVersion}</code>
                  </dt>
                  <dd className="mt-1.5">
                    Opts this VPS into an Ubuntu release upgrade to {installerTargetUbuntuVersion}{" "}
                    first (30–60 minutes and a reboot per version hop). Without it, ACFS keeps a
                    supported 22.04 or 24.04 host on its current release; a VPS already on{" "}
                    {installerTargetUbuntuVersion} needs no upgrade.
                  </dd>
                </div>
              )}
            {usePinnedRef && safePinnedRef && (
              <div>
                <dt>
                  <code className={CODE}>--ref &quot;{safePinnedRef}&quot;</code>
                </dt>
                <dd className="mt-1.5">
                  Keeps downloaded installer files pinned to{" "}
                  <code className={CODE}>{safePinnedRef}</code>.
                </dd>
              </div>
            )}
            <div>
              <dt className="font-semibold text-foreground">Is curl | bash safe?</dt>
              <dd className="mt-1.5">
                You&apos;re right to be cautious. Piping scripts directly to bash is only safe when
                you trust the source. This script is fully open source: you can read every line
                before running it, and it only runs on your VPS, not your local computer.{" "}
                <TrackedLink
                  href={`https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/blob/${effectiveSourceRef}/install.sh`}
                  trackingId="install-sh-source-inline"
                  className={LINK}
                >
                  View install.sh source
                </TrackedLink>
              </dd>
            </div>
          </dl>
        </DetailsSection>

        {/* Poor-network & Pre-cached Install (Verified Installer Cache) */}
        <DetailsSection summary="Poor connection or slow network? Use a pre-cached installer">
          <div className="space-y-6 text-sm leading-relaxed text-muted-foreground">
            <p className="max-w-[68ch]">
              If your VPS has a flaky or slow connection to upstream script hosts, you can pre-build
              a verified installer entrypoint cache on a fast machine and transfer it to the VPS:
            </p>

            {cachedInstallCommand ? (
              <>
                <div className="space-y-3">
                  <p className="font-semibold text-foreground">
                    1. Build cache on your local/connected machine
                  </p>
                  <CommandCard
                    command={`acfs installer-cache build --arch ${reviewedInstallation?.architecture ?? "x86_64"} --ubuntu-version ${installerTargetUbuntuVersion} --output /tmp/acfs-cache`}
                    description="Build the verified installer cache"
                    runLocation="local"
                  />
                  <p className="max-w-[68ch]">
                    If your VPS uses ARM64, replace <code className={CODE}>x86_64</code> with{" "}
                    <code className={CODE}>aarch64</code>. The cache targets Ubuntu{" "}
                    {installerTargetUbuntuVersion}, the installer&apos;s destination after any
                    upgrade, not the older image originally provisioned.
                  </p>
                </div>

                <div className="space-y-3">
                  <p className="font-semibold text-foreground">
                    2. Transfer cache to your VPS via SCP
                  </p>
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
                  <p className="font-semibold text-foreground">
                    3. Run installer with cache flag on VPS
                  </p>
                  <CommandCard
                    command={cachedInstallCommand}
                    description="Installer one-liner using the local cache"
                    runLocation="vps"
                  />
                </div>
              </>
            ) : (
              <p className="text-destructive">
                Resolve the blocked installation plan above before preparing or using a cache.
              </p>
            )}

            <div className="max-w-[68ch] space-y-2">
              <p className="font-semibold text-foreground">What the cache does and does not cover</p>
              <ul className="list-disc space-y-1.5 pl-5">
                <li>
                  It verifies and loads SHA-256-approved third-party tool installer scripts locally.
                  The ACFS bootstrap command itself is still downloaded from the selected source
                  ref.
                </li>
                <li>
                  The VPS still needs basic internet connectivity for standard APT packages, Cargo
                  crates, and language registries.
                </li>
                <li>
                  The cache contains only public installer scripts. Credentials, API keys, and
                  tokens are never bundled.
                </li>
              </ul>
            </div>
          </div>
        </DetailsSection>
      </div>

      {/* Handoff artifacts */}
      <section>
        <h2 className="font-mono text-base font-bold tracking-tight text-foreground">
          Save handoff files (optional)
        </h2>
        <p className="mt-2 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
          For your records or a teammate: the exact installer command, redacted SSH recovery
          commands, provider readiness choices, team profile defaults, and support-bundle reference.
          Host addresses and provider credentials are redacted; keep the real values in your
          provider console or password manager.
        </p>
        {/* Three columns max: five columns in the 672px wizard column
            truncated every label ("Runbook J", "Team Prof"). */}
        <div className="mt-4 grid gap-2 min-[380px]:grid-cols-2 lg:grid-cols-3">
          <Button
            type="button"
            variant="outline"
            className="justify-start gap-2 px-3 sm:px-4"
            onClick={() => handleRunbookDownload("json")}
            disabled={!handoffRunbook}
            aria-label="Runbook JSON: download JSON handoff runbook"
            disableMotion
          >
            <FileJson className="size-4" />
            Runbook JSON
          </Button>
          <Button
            type="button"
            variant="outline"
            className="justify-start gap-2 px-3 sm:px-4"
            onClick={() => handleRunbookDownload("markdown")}
            disabled={!handoffRunbook}
            aria-label="Runbook Markdown: download Markdown handoff runbook"
            disableMotion
          >
            <FileText className="size-4" />
            Runbook Markdown
          </Button>
          <Button
            type="button"
            variant="outline"
            className="justify-start gap-2 px-3 sm:px-4"
            onClick={handleProviderPacketDownload}
            disabled={!providerProvisioningPacket}
            aria-label="Provider Packet: download the provider provisioning packet as JSON"
            disableMotion
          >
            <FileJson className="size-4" />
            Provider Packet
          </Button>
          <Button
            type="button"
            variant="outline"
            className="justify-start gap-2 px-3 sm:px-4"
            onClick={() => handleTeamProfileDownload("json")}
            disabled={!teamProfile}
            aria-label="Team Profile: download the redacted team profile as JSON"
            disableMotion
          >
            <FileJson className="size-4" />
            Team Profile
          </Button>
          <Button
            type="button"
            variant="outline"
            className="justify-start gap-2 px-3 sm:px-4"
            onClick={() => handleTeamProfileDownload("markdown")}
            disabled={!teamProfile}
            aria-label="Profile Review: download the team profile review as Markdown"
            disableMotion
          >
            <FileText className="size-4" />
            Profile Review
          </Button>
        </div>
        {/* Always rendered so the live region exists before its first message. */}
        <p
          role="status"
          aria-live="polite"
          className={downloadStatus ? "mt-3 text-sm font-medium text-foreground" : "sr-only"}
        >
          {downloadStatus ?? ""}
        </p>
      </section>

      {/* Beginner Guide */}
      <SimplerGuide>
        <div className="space-y-8">
          <GuideExplain term="What is this command doing?">
            <p>
              This command downloads and runs a setup script that automatically installs the
              selected profile and its dependencies on your VPS. Review the exact module list above
              before running it; a narrow profile does not install every tool.
            </p>
            <p className="mt-3">
              The script is <Jargon term="idempotent">&quot;idempotent&quot;</Jargon>, which means
              it&apos;s safe to run multiple times. If something fails, you can just run it again.
            </p>
          </GuideExplain>

          <GuideSection title="Step by step">
            <div className="space-y-5">
              <GuideStep number={1} title="Make sure you're in the root shell on your VPS">
                <p>
                  Your <Jargon term="terminal">terminal</Jargon> should show something like{" "}
                  <code className={CODE}>root@vps:~#</code>, and the prompt should end with{" "}
                  <code className={CODE}>#</code> before you paste the installer.
                </p>
                <p className="mt-3">
                  If it shows <code className={CODE}>ubuntu@vps:~$</code>, run{" "}
                  <code className={CODE}>sudo -i</code> first. Wait for the prompt to change to{" "}
                  <code className={CODE}>root@vps:~#</code> before running the command. If sudo asks
                  for a password, it wants the ubuntu Linux account password, not the VPS root
                  password or your provider website password. If you only have the VPS root password,
                  use root SSH or the provider console instead of retrying sudo.
                </p>
                <p className="mt-3">
                  If it shows your regular computer name, you need to SSH in first.
                </p>
              </GuideStep>

              <GuideStep number={2} title="Copy the install command">
                Click Copy, on the right side of the command box above. The command is long, so use
                the button instead of selecting the text by hand.
              </GuideStep>

              <GuideStep number={3} title="Paste and run">
                In your SSH terminal (where you&apos;re connected to the VPS), paste the command and
                press <kbd className={CODE}>Enter</kbd>. You&apos;ll see lots of text scrolling by.
                This is normal.
              </GuideStep>

              <GuideStep number={4} title="Wait patiently (15–25 minutes)">
                <p>
                  The installation takes time because it&apos;s downloading and installing many
                  tools. If your VPS started on an older Ubuntu, the installer upgrades it first,
                  which adds 30–60 minutes per version hop and reboots the VPS.
                </p>
                <OutputPreview title="Progress messages look like this" className="mt-4">
                  <p className="text-green">[1/9] User Setup...</p>
                  <p className="text-green">[3/9] Shell Setup (zsh + oh-my-zsh)...</p>
                  <p className="text-green">[5/9] Languages (bun, uv, rust, go)...</p>
                  <p className="text-muted-foreground">... lots of download output ...</p>
                  <p className="text-green">[6/9] Coding Agents...</p>
                  <p className="text-green">[9/9] Finalize...</p>
                  <p className="mt-1 font-medium text-green">
                    ✔ Agent Flywheel installation complete!
                  </p>
                </OutputPreview>
              </GuideStep>
            </div>
          </GuideSection>

          <GuideSection title="What gets installed?">
            The selected profile requests {modulePlan.selectedCount} modules. Open &ldquo;What this
            command installs&rdquo; above for the exact list and the dependencies added
            automatically. Changing the profile also changes all installer commands and handoff
            exports on this page.
          </GuideSection>

          <GuideCaution>
            <strong>Don&apos;t close the terminal window</strong> while the installation is running.
            If you accidentally close it, or your internet connection drops, SSH back in and run the
            command again. It will resume from where it stopped.
          </GuideCaution>

          <GuideSection title="If installation seems stuck">
            <p>
              Installation can look &quot;stuck&quot; at certain points. Here&apos;s what&apos;s
              actually happening:
            </p>
            <ul className="mt-3 space-y-3">
              <li>
                <strong>&quot;Installing Rust...&quot;</strong> Rust is a large download (~300MB).
                This step can take 2-5 minutes depending on your VPS speed. Just wait.
              </li>
              <li>
                <strong>&quot;Setting up oh-my-zsh...&quot;</strong> This step downloads plugins
                from GitHub. If GitHub is slow, it can take a minute. Wait it out.
              </li>
              <li>
                <strong>No output for 2+ minutes.</strong> Some steps don&apos;t show progress. If
                the terminal cursor is still blinking, it&apos;s still running. Wait.
              </li>
              <li>
                <strong>An actual error message appears.</strong> If you see red error text or
                &quot;Failed&quot;, SSH back in and run the install command again. The installer will
                skip completed steps and retry the failed one.
              </li>
            </ul>
            <GuideTip className="mt-5">
              If your VPS started on an older Ubuntu, the installer upgrades it first. That phase
              alone takes 30–60 minutes and reboots the VPS; do not re-run during it. To check
              whether it is still working, SSH back in and run{" "}
              <code className={CODE}>tail -f ~/.acfs/logs/install-*.log</code> (or{" "}
              <code className={CODE}>/var/lib/acfs/check_status.sh</code> during an upgrade). Re-run
              the same install command only once the log has stopped for 10+ minutes; it resumes from
              the last completed phase.
            </GuideTip>
          </GuideSection>
        </div>
      </SimplerGuide>

      {/* Continue button — unlocked by the installer card's "I ran this
          command" checkbox (mirrors the doctor gate on the status-check step). */}
      <div className="flex flex-col gap-4 sm:items-end">
        {!installerAcknowledged && (
          <p id="run-installer-continue-hint" className="text-sm text-muted-foreground">
            {missingPrerequisites.length > 0 ? (
              <>
                This selection leaves out setup modules the next steps need. Include them under{" "}
                <span className="font-medium text-foreground">Change what gets installed</span>.
              </>
            ) : (
              <>
                When it finishes, tick{" "}
                <span className="font-medium text-foreground">
                  &ldquo;I ran this command&rdquo;
                </span>{" "}
                under the installer command above to unlock the next step.
              </>
            )}
          </p>
        )}
        <Button
          ref={forwardCtaRef}
          data-wizard-primary-cta
          onClick={handleContinue}
          disabled={!canContinue}
          aria-describedby={!installerAcknowledged ? "run-installer-continue-hint" : undefined}
          size="lg"
          className="w-full sm:w-auto"
          disableMotion
        >
          {isNavigating ? "Loading…" : "Installation finished"}
        </Button>
      </div>
    </div>
  );
}
