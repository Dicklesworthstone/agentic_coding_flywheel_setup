"use client";

import Link from "next/link";
import { useEffect, useId, useRef, useState } from "react";
import { CommandCard } from "@/components/command-card";
import { Button } from "@/components/ui/button";
import {
  DOCTOR_REPORT_MAX_BYTES,
  type DoctorReportContext,
  type DoctorReportCounts,
  DoctorReportError,
  type DoctorReportModuleStatus,
  type DoctorReportReview,
  doctorReportMatches,
  reviewDoctorReportFile,
} from "@/lib/doctorReport";
import { manifestModules, manifestProvenance } from "@/lib/generated/manifest-modules";
import { useInstallationHealth } from "@/lib/hooks/useInstallationHealth";
import { useInstallMode } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { ACFS_RECOMMENDED_UBUNTU } from "@/lib/vpsProviders";

const STATUS_LABELS: Record<DoctorReportModuleStatus, string> = {
  pass: "Reported checks passed",
  fail: "Reported failure",
  warn: "Reported warning",
  timeout: "Check timed out",
  skip: "Check skipped",
  unreported: "No mapped checks",
};
const NOTE = "max-w-[68ch] text-sm leading-relaxed text-muted-foreground";
const SUBHEADING = "font-mono text-base font-bold tracking-tight text-foreground";
/** Same row as DetailsSection, with the chevron drawn in CSS. */
const SUMMARY =
  "flex min-h-12 cursor-pointer list-none items-center justify-between gap-4 rounded-sm py-3 text-sm font-medium text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring after:mr-1 after:size-2 after:shrink-0 after:-translate-y-0.5 after:rotate-45 after:border-b-[1.5px] after:border-r-[1.5px] after:border-muted-foreground after:transition-transform after:content-[''] group-open:after:translate-y-0.5 group-open:after:rotate-[225deg] [&::-webkit-details-marker]:hidden";
/** The browser's own file picker, with its button made to match ours. */
const FILE_INPUT =
  "mt-2 block min-h-11 w-full cursor-pointer rounded-lg text-sm font-normal text-muted-foreground file:mr-4 file:h-11 file:cursor-pointer file:rounded-lg file:border file:border-solid file:border-border file:bg-transparent file:px-4 file:text-sm file:font-semibold file:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring disabled:cursor-not-allowed disabled:opacity-50";

function CountSummary({ value }: { value: Readonly<DoctorReportCounts> }) {
  return (
    <p className="text-sm text-muted-foreground">
      {value.pass} passed · {value.fail} failed · {value.warn} warnings · {value.timeout} timed out
      · {value.skip} skipped
    </p>
  );
}

/** Keyed by the entire effective context: changed targets unmount pending readers. */
function DoctorReportContent({ context, keepUbuntuRelease, onFindingsChange }: {
  context: DoctorReportContext;
  keepUbuntuRelease?: string;
  onFindingsChange?: (needsAttention: boolean | null) => void;
}) {
  const [review, setReview] = useState<DoctorReportReview | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const generation = useRef(0);
  const mounted = useRef(false);
  const findingsListener = useRef(onFindingsChange);
  const id = useId();
  const current = doctorReportMatches(review, context) ? review : null;
  const targetRelease = keepUbuntuRelease ?? ACFS_RECOMMENDED_UBUNTU;
  const destinationDiffers = Boolean(
    current &&
    (current.reportedOS.id !== "ubuntu" || current.reportedOS.version !== targetRelease),
  );
  const needsAttention = current ? current.needsAttention || destinationDiffers : null;
  // A listener change is not a new installation or a reason to abandon a read.
  // Project exactly the findings shown by this reader, including OS differences.
  useEffect(() => {
    findingsListener.current = onFindingsChange;
    onFindingsChange?.(needsAttention);
  }, [onFindingsChange, needsAttention]);
  useEffect(() => {
    mounted.current = true;
    return () => {
      mounted.current = false;
      generation.current++;
      findingsListener.current?.(null);
    };
  }, []);

  function clear(): void {
    if (!mounted.current) return;
    generation.current++;
    setReview(null);
    setError(null);
    setBusy(false);
    findingsListener.current?.(null);
  }
  async function read(file: Blob | undefined): Promise<void> {
    if (!file || !mounted.current) return;
    const request = ++generation.current;
    setReview(null);
    setError(null);
    setBusy(true);
    findingsListener.current?.(null);
    try {
      const next = await reviewDoctorReportFile(file, context);
      if (mounted.current && request === generation.current) {
        setReview(next);
      }
    } catch (failure) {
      if (mounted.current && request === generation.current) {
        setError(
          failure instanceof DoctorReportError
            ? failure.message
            : "The report could not be reviewed. No commands, preferences or completion state were changed.",
        );
      }
    } finally {
      if (mounted.current && request === generation.current) setBusy(false);
    }
  }
  // Module IDs come from the acknowledged local plan. Doctor resolves their
  // checks again on the VPS; raw report IDs and fix strings never enter a command.
  const repairModules = current?.modules.filter(({ counts }) => counts.fail || counts.warn) ?? [];
  const preview = current && current.freshnessAtRead === "recent" && current.userMatches &&
    current.modeMatches && !destinationDiffers && repairModules.length > 0
    ? `acfs doctor${current.deepMode ? " --deep" : ""} --fix --dry-run --yes --only ${repairModules.map(({ id }) => `module:${id}`).join(",")}`
    : null;

  return (
    <details className="group border-y border-border">
      <summary className={SUMMARY}>
        Diagnose a doctor JSON report locally
      </summary>
      <div className="space-y-5 pb-6 pt-1">
        <p className={NOTE}>
          Compare an actual report with your selected installation. Run the command on the intended
          VPS as the configured account. Paste its JSON output from your terminal or choose a saved
          report. Failed checks can still produce a useful report. Omit terminal prompts and
          other output.
        </p>
        <CommandCard
          command="acfs doctor --json"
          description="Capture a doctor report on the VPS"
          runLocation="vps"
        />
        <p className={NOTE}>
          Reports can contain private paths or credentials. This reader does not upload or persist
          the report, display raw details or suggested shell fixes, run commands, or mark the doctor
          checkbox complete. The report cannot prove which host or installation produced it; confirm
          its origin yourself.
        </p>
        <label
          htmlFor={`${id}-paste`}
          className="block text-sm font-medium text-foreground"
        >
          <span>Paste doctor JSON from your terminal (maximum 1 MiB)</span>
          <textarea
            id={`${id}-paste`}
            rows={2}
            spellCheck={false}
            autoComplete="off"
            placeholder="Paste to review immediately"
            onPaste={(event) => {
              event.preventDefault();
              const source = event.clipboardData.getData("text/plain");
              // Bound the encoding allocation while keeping oversized inputs
              // above the reader's byte limit so it rejects the entire report.
              void read(new Blob([source.slice(0, DOCTOR_REPORT_MAX_BYTES + 1)]));
            }}
            onChange={(event) => { event.currentTarget.value = ""; }}
            className="mt-2 block w-full rounded-lg border border-border bg-background px-3 py-2.5 font-mono text-base font-normal text-foreground placeholder:text-muted-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:text-sm"
          />
        </label>
        <label
          htmlFor={`${id}-report`}
          className="block text-sm font-medium text-foreground"
        >
          <span>Doctor JSON report (maximum 1 MiB)</span>
          <input
            id={`${id}-report`}
            type="file"
            accept=".json,application/json"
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
            Reading and comparing the local doctor report…
          </p>
        )}
        {error && (
          <p role="alert" className="text-sm text-destructive">
            {error}
          </p>
        )}
        {(busy || review || error) && (
          <Button type="button" variant="outline" onClick={clear}>
            Clear doctor report
          </Button>
        )}
        {current && (
          <div className="space-y-5 border-t border-border pt-6">
            <h2 className="font-mono text-xl font-bold leading-tight tracking-[-0.03em] text-foreground">
              Reported findings for your selection
            </h2>
            <p role="status" className="max-w-[68ch] font-medium text-foreground">
              {needsAttention
                ? "Findings, coverage gaps or context differences need review."
                : "Mapped checks report passes. This is not a complete or authenticated verification of the installation."}
            </p>
            <p className="break-all font-mono text-[0.8125rem] text-muted-foreground">
              Report SHA-256: {current.sourceSha256}
            </p>
            <p className={NOTE}>
              Report timestamp: {current.reportedAt}. Reported OS: {current.reportedOS.id}{" "}
              {current.reportedOS.version}. Host identity and installation provenance are not
              verified.
            </p>
            {!current.userMatches && (
              <p role="alert" className="text-sm text-destructive">
                The reported account does not match the configured installation account. Capture a
                report as the intended user.
              </p>
            )}
            {!current.modeMatches && (
              <p role="alert" className="text-sm text-destructive">
                The reported installation mode differs from your current selection. Check the source
                report and installer state.
              </p>
            )}
            {current.freshnessAtRead !== "recent" && (
              <p role="alert" className="text-sm text-destructive">
                {current.freshnessAtRead === "stale"
                  ? "This report was over 24 hours old when read. Capture a fresh report before making recovery decisions."
                  : "This report was more than five minutes in the future when read. Check both clocks and capture a fresh report."}
              </p>
            )}
            {destinationDiffers && (
              <p role="alert" className="text-sm text-destructive">
                The reported OS differs from the {keepUbuntuRelease ? "selected" : "recommended"} Ubuntu{" "}
                {targetRelease} destination. Check which machine produced the report and review its
                installation state.
              </p>
            )}
            <div className="space-y-1">
              <h3 className={SUBHEADING}>All checks in the report</h3>
              <CountSummary value={current.totals} />
            </div>
            <p className={NOTE}>
              Each row aggregates only checks mapped to that module. A pass does not establish that
              every required check ran. Skipped, timed-out and absent checks remain unverified;
              unmapped checks may include important system or authentication findings. Inspect the
              original report privately for details.
            </p>
            <div
              className="max-h-96 overflow-auto border-y border-border focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
              tabIndex={0}
              role="region"
              aria-label="Selected module report results"
            >
              <table className="w-full text-left text-sm">
                <caption className="py-2.5 text-left font-medium text-foreground">
                  Selected modules, including dependencies
                </caption>
                <thead className="text-muted-foreground">
                  <tr>
                    <th scope="col" className="py-2 pr-4 font-medium">
                      Module
                    </th>
                    <th scope="col" className="py-2 pr-4 font-medium">
                      Reported result
                    </th>
                    <th scope="col" className="py-2 text-right font-medium">
                      Checks
                    </th>
                  </tr>
                </thead>
                <tbody>
                  {current.modules.map((module) => (
                    <tr key={module.id} className="border-t border-border align-baseline">
                      <th
                        scope="row"
                        className="break-all py-2 pr-4 font-mono text-[0.8125rem] font-normal"
                      >
                        {module.id}
                      </th>
                      <td
                        className={
                          module.status === "fail"
                            ? "py-2 pr-4 text-destructive"
                            : "py-2 pr-4 text-muted-foreground"
                        }
                      >
                        {STATUS_LABELS[module.status]}
                      </td>
                      <td className="py-2 text-right tabular-nums">{module.checkCount}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <div className="space-y-5">
              <div className="space-y-1">
                <h3 className={SUBHEADING}>Known modules outside your selection</h3>
                <CountSummary value={current.outsideSelection} />
              </div>
              <div className="space-y-1">
                <h3 className={SUBHEADING}>Unmapped / system checks</h3>
                <CountSummary value={current.unmapped} />
              </div>
              <p className={NOTE}>
                Outside-selection findings do not authorize installing excluded modules. Unmapped
                failures are not ignored or treated as successes. This comparison never executes a
                report&apos;s fix field.
              </p>
            </div>
            {repairModules.length > 0 && (
              <div className="space-y-3 border-t border-border pt-5">
                <h3 className={SUBHEADING}>
                  Review recovery for {repairModules.length} selected modules
                </h3>
                <p className="break-words font-mono text-[0.8125rem] text-foreground">
                  {repairModules.map((module) => module.id).join(", ")}
                </p>
                {preview && (
                  <>
                    <CommandCard
                      command={preview}
                      description="Preview repairs for these modules on your VPS"
                      runLocation="vps"
                    />
                    <p className={NOTE}>
                      Run this on the VPS that produced the report. Doctor checks its current state
                      and previews fixes for failures and warnings in the listed modules.
                      Review any manual steps it reports. If your Doctor rejects module selectors,
                      follow the installation recovery instructions below.
                    </p>
                  </>
                )}
                <p className={NOTE}>
                  Inspect the private report and installation logs first. Wait for any active
                  install or upgrade to finish. The existing retry on this page preserves your exact
                  selected installation; a report alone is not permission to replay an installer or
                  broaden the selection.
                </p>
                <Link
                  href={keepUbuntuRelease ? "#in-place-install" : withCurrentSearch("/wizard/run-installer")}
                  className="inline-flex min-h-11 items-center text-sm font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                >
                  Review the exact installation and recovery instructions
                </Link>
              </div>
            )}
          </div>
        )}
      </div>
    </details>
  );
}

/** The ordinary health workflow remains independent; file review never sets acknowledgements. */
export function DoctorReportPanel({ onFindingsChange, showUnavailableContext = true, keepUbuntuRelease }: {
  /** Only an in-memory boolean projection; never report contents or identifiers. */
  onFindingsChange?: (needsAttention: boolean | null) => void;
  showUnavailableContext?: boolean;
  keepUbuntuRelease?: string;
} = {}) {
  const health = useInstallationHealth(keepUbuntuRelease);
  const [mode, , modeLoaded] = useInstallMode();
  if (!health.ready || !modeLoaded) {
    if (!showUnavailableContext) return null;
    return (
      <p role="status" className="text-sm text-muted-foreground">
        Loading installation context for local report review…
      </p>
    );
  }
  if (!health.vpsIP || !health.reinstallCommand || !health.selectedPlan?.ok) {
    if (!showUnavailableContext) return null;
    return (
      <p role="status" className={NOTE}>
        Review the target and selected installation before loading a doctor report. No report is
        read while the plan is blocked.
      </p>
    );
  }
  const context: DoctorReportContext = {
    host: health.vpsIP,
    username: health.sshUsername,
    mode,
    installerCommand: health.reinstallCommand,
    manifestSha256: manifestProvenance.manifestSha256,
    checksumsYamlSha256: manifestProvenance.checksumsYamlSha256,
    selectedModuleIds: health.selectedPlan.included.map((module) => module.id).sort(),
    knownModuleIds: manifestModules.map((module) => module.id).sort(),
  };
  // This key stays in React memory only. A change, including A -> B -> A, destroys
  // the old reader instead of letting a delayed result or previous review revive.
  return (
    <DoctorReportContent
      key={JSON.stringify([context, keepUbuntuRelease])}
      context={context}
      keepUbuntuRelease={keepUbuntuRelease}
      onFindingsChange={onFindingsChange}
    />
  );
}
