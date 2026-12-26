"use client";

import { ChevronDown } from "lucide-react";
import { useEffect, useId, useRef, useState } from "react";
import { CommandCard } from "@/components/command-card";
import home from "@/components/home/home.module.css";
import { PageLink as Link } from "@/components/page-link";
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
import styles from "./doctor-report-panel.module.css";

const STATUS_LABELS: Record<DoctorReportModuleStatus, string> = {
  pass: "Reported checks passed",
  fail: "Reported failure",
  warn: "Reported warning",
  timeout: "Check timed out",
  skip: "Check skipped",
  unreported: "No mapped checks",
};
function CountSummary({ value }: { value: Readonly<DoctorReportCounts> }) {
  return (
    <p>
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
    <details className={styles.panel}>
      <summary>
        <span>Diagnose a doctor JSON report locally</span>
        <ChevronDown aria-hidden="true" />
      </summary>
      <div className={styles.part}>
        <p>
          This compares a report with what you chose to install. Run the command on your VPS as the
          user you set up. Then paste what it prints, without the prompt or any other output, or
          choose a saved file. A report with failed checks is fine.
        </p>
        <CommandCard
          command="acfs doctor --json"
          description="Get a report from your VPS"
          runLocation="vps"
        />
        <p>
          A report can contain private paths or credentials. It stays in this page: nothing is
          uploaded or saved, and you won&apos;t see its raw details or suggested shell fixes here. This
          page also doesn&apos;t run anything or check off the doctor for you. A report can&apos;t prove
          which server or installation it came from, so make sure it&apos;s the right one.
        </p>
        <label htmlFor={`${id}-paste`} className={styles.field}>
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
          />
        </label>
        <label htmlFor={`${id}-report`} className={styles.field}>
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
          />
        </label>
        {busy && <p role="status">Reading and comparing the local doctor report...</p>}
        {error && (
          <p role="alert" className={styles.alert}>
            {error}
          </p>
        )}
        {(busy || review || error) && (
          <Button type="button" variant="outline" className="justify-self-start" onClick={clear}>
            Clear doctor report
          </Button>
        )}
        {current && (
          <div className={`${styles.part} ${styles.review}`}>
            <h2>Reported findings for your selection</h2>
            <p role="status">
              {needsAttention
                ? "Findings, coverage gaps or context differences need review."
                : "Mapped checks report passes. This is not a complete or authenticated verification of the installation."}
            </p>
            {!current.userMatches && (
              <p role="alert" className={styles.alert}>
                The reported account does not match the configured installation account. Capture a
                report as the intended user.
              </p>
            )}
            {!current.modeMatches && (
              <p role="alert" className={styles.alert}>
                The reported installation mode differs from your current selection. Check the source
                report and installer state.
              </p>
            )}
            {current.freshnessAtRead !== "recent" && (
              <p role="alert" className={styles.alert}>
                {current.freshnessAtRead === "stale"
                  ? "This report was over 24 hours old when read. Capture a fresh report before making recovery decisions."
                  : "This report was more than five minutes in the future when read. Check both clocks and capture a fresh report."}
              </p>
            )}
            {destinationDiffers && (
              <p role="alert" className={styles.alert}>
                The reported OS differs from the {keepUbuntuRelease ? "selected" : "recommended"} Ubuntu{" "}
                {targetRelease} destination. Check which machine produced the report and review its
                installation state.
              </p>
            )}
            <div>
              <h3>All checks in the report</h3>
              <CountSummary value={current.totals} />
            </div>
            <div
              className={styles.table}
              tabIndex={0}
              role="region"
              aria-label="Selected module report results"
            >
              <table>
                <caption>Selected modules, including dependencies</caption>
                <thead>
                  <tr>
                    <th scope="col">Module</th>
                    <th scope="col">Reported result</th>
                    <th scope="col">Checks</th>
                  </tr>
                </thead>
                <tbody>
                  {current.modules.map((module) => (
                    <tr key={module.id}>
                      <th scope="row">{module.id}</th>
                      <td data-status={module.status}>{STATUS_LABELS[module.status]}</td>
                      <td>{module.checkCount}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <p>
              Each row counts only the checks that belong to that module. A pass doesn&apos;t mean that
              every required check ran, and a check that was skipped, timed out or is missing tells you
              nothing. For the details, read the report itself.
            </p>
            <div>
              <h3>Known modules outside your selection</h3>
              <CountSummary value={current.outsideSelection} />
            </div>
            <div>
              <h3>Unmapped / system checks</h3>
              <CountSummary value={current.unmapped} />
            </div>
            <p>
              A finding outside your selection is no reason to install what you left out. Unmapped
              checks can be important ones, about the system or your sign-ins, so don&apos;t skip their
              failures.
            </p>
            {repairModules.length > 0 && (
              <div className={styles.part}>
                <h3>Review recovery for {repairModules.length} selected modules</h3>
                <p className={styles.mono}>{repairModules.map((module) => module.id).join(", ")}</p>
                <p>
                  Read the report and the installation logs first, and wait until any install or upgrade
                  that&apos;s still running has finished.
                </p>
                {preview && (
                  <>
                    <CommandCard
                      command={preview}
                      description="Preview repairs for these modules on your VPS"
                      runLocation="vps"
                    />
                    <p>
                      Run this on the VPS that the report came from. The doctor checks these modules again
                      and shows what it would fix, without changing anything. Do the manual steps it lists
                      yourself. If your version doesn&apos;t know module selectors, use the instructions
                      below instead.
                    </p>
                  </>
                )}
                <p>
                  To install again, use the command on this page, which keeps exactly what you selected. A
                  report alone is no reason to run an installer again or to add more to it.
                </p>
                <Link
                  href={keepUbuntuRelease ? "#in-place-install" : withCurrentSearch("/wizard/run-installer")}
                  className={`${home.link} inline-flex min-h-11 items-center justify-self-start`}
                >
                  Review the exact installation and recovery instructions
                </Link>
              </div>
            )}
            <p>
              Report timestamp: {current.reportedAt}. Reported OS: {current.reportedOS.id}{" "}
              {current.reportedOS.version}. Host identity and installation provenance are not
              verified.
            </p>
            <p className={styles.mono}>Report SHA-256: {current.sourceSha256}</p>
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
      <p role="status" className="text-muted-foreground">
        Loading installation context for local report review...
      </p>
    );
  }
  if (!health.vpsIP || !health.reinstallCommand || !health.selectedPlan?.ok) {
    if (!showUnavailableContext) return null;
    return (
      <p role="status" className="text-muted-foreground">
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
