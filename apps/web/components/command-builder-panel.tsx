"use client";

import { Check, ChevronDown, Copy, Link2, Monitor, Server } from "lucide-react";
import { useCallback, useId, useMemo, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { CopyStatus } from "@/components/ui/code-block";
import { buildCommands, buildShareURL } from "@/lib/commandBuilder";
import { manifestModules, manifestSelectionProfiles } from "@/lib/generated/manifest-modules";
import { useCopyFeedback } from "@/lib/hooks/useCopyFeedback";
import { resolveModuleSelection } from "@/lib/moduleSelection";
import type { ApprovedTeamProfileInstallation } from "@/lib/teamProfileImport";
import {
  type InstallMode,
  isValidIP,
  type ModuleSelectionProfileId,
  normalizeGitRef,
  normalizeSSHUsername,
  useACFSRef,
  useInstallMode,
  useModuleProfile,
  useSavedModuleSelection,
  useSSHUsername,
  useUserOS,
  useVPSIP,
} from "@/lib/userPreferences";
import { cn } from "@/lib/utils";
import { useWizardInstallation } from "@/lib/wizardInstallation";

const HEADING =
  "font-mono text-xl font-bold leading-tight tracking-[-0.03em] text-foreground";
const NOTE = "max-w-[68ch] text-sm leading-relaxed text-muted-foreground";
const FIELD =
  "mt-1.5 h-11 w-full max-w-md rounded-lg border bg-background px-3 font-mono text-base text-foreground placeholder:text-muted-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:text-sm";
/** One ruled row that opens in place; used by every option group below. */
const DISCLOSURE_ROW =
  "flex min-h-12 w-full cursor-pointer list-none items-center justify-between gap-4 rounded-sm py-3 text-left text-sm font-medium text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring [&::-webkit-details-marker]:hidden";

function CommandRow({
  label,
  description,
  command,
  runLocation,
}: {
  label: string;
  description: string;
  command: string;
  runLocation: "local" | "vps";
}) {
  const { state: copyState, copy } = useCopyFeedback();
  const copied = copyState === "copied";
  const codeRef = useRef<HTMLElement | null>(null);
  const LocationIcon = runLocation === "vps" ? Server : Monitor;

  const handleCopy = useCallback(() => {
    void copy(command, { selectOnFailure: codeRef.current });
  }, [command, copy]);

  return (
    <div className="py-4">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 text-sm">
        <span className="font-semibold text-foreground">{label}</span>
        <span className="inline-flex items-baseline gap-1.5 text-muted-foreground">
          <LocationIcon className="size-3.5 self-center" aria-hidden="true" />
          {runLocation === "vps" ? "Run on the server (VPS)" : "Run on your computer"}
        </span>
      </div>
      <p className="mt-0.5 text-sm text-muted-foreground">{description}</p>
      <div className="mt-2.5 flex items-center gap-2">
        {/* Focusable scroll region so keyboard users can pan a long command
            (WCAG 2.1.1); the sibling copy button is 44px tall. */}
        <code
          ref={codeRef}
          tabIndex={0}
          role="region"
          aria-label={`${label} command`}
          className="flex h-11 min-w-0 flex-1 items-center overflow-x-auto whitespace-nowrap rounded-lg bg-muted px-3 font-mono text-sm text-foreground scrollbar-hide focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
        >
          {command}
        </code>
        <Button
          variant="ghost"
          className={cn(
            "shrink-0 px-3 text-primary hover:text-primary sm:min-w-24",
            copied && "text-green hover:text-green",
          )}
          onClick={handleCopy}
          aria-label={`Copy ${label} command`}
          disableMotion
        >
          {copied ? (
            <Check className="size-4 text-green" aria-hidden="true" />
          ) : (
            <Copy className="size-4" aria-hidden="true" />
          )}
          {copied ? "Copied" : "Copy"}
        </Button>
      </div>
      <CopyStatus state={copyState} className="mt-2" />
    </div>
  );
}

function SettingsToggle({
  label,
  options,
  value,
  onChange,
}: {
  label: string;
  options: { value: string; label: string }[];
  value: string;
  onChange: (value: string) => void;
}) {
  return (
    <div className="gap-4 sm:flex sm:items-center">
      <span className="mb-2 block w-16 shrink-0 text-sm font-medium text-foreground sm:mb-0">
        {label}
      </span>
      <div
        className="flex flex-wrap gap-2"
        role="group"
        aria-label={`${label} selection`}
      >
        {options.map((opt) => (
          <button
            key={opt.value}
            type="button"
            onClick={() => onChange(opt.value)}
            aria-pressed={value === opt.value}
            className={cn(
              "min-h-11 rounded-lg border px-4 text-sm font-medium transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring",
              value === opt.value
                ? "border-primary bg-primary/10 text-foreground"
                : "border-border text-muted-foreground hover:text-foreground",
            )}
          >
            {opt.label}
          </button>
        ))}
      </div>
    </div>
  );
}

function ExclusionPicker({
  kind,
  options,
  selected,
  onChange,
}: {
  kind: "category" | "tag";
  options: { value: string; count: number }[];
  selected: string[];
  onChange: (values: string[]) => void;
}) {
  const id = useId();
  return (
    <div className="min-w-0">
      <label htmlFor={id} className="text-sm font-medium text-foreground">
        Exclude {kind}
      </label>
      <select
        id={id}
        value=""
        onChange={(event) => {
          const value = event.target.value;
          if (options.some((option) => option.value === value) && !selected.includes(value)) {
            onChange([...selected, value]);
          }
        }}
        className="mt-1.5 h-11 w-full rounded-lg border border-border bg-background px-3 text-base text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:text-sm"
      >
        <option value="">Choose a {kind} to exclude</option>
        {options
          .filter((option) => !selected.includes(option.value))
          .map((option) => (
            <option key={option.value} value={option.value}>
              {option.value} ({option.count} modules)
            </option>
          ))}
      </select>
      {selected.length > 0 && (
        <div className="mt-3 flex flex-wrap gap-2">
          {selected.map((value) => (
            <Button
              key={value}
              type="button"
              variant="outline"
              className="px-4"
              aria-label={`Remove excluded ${kind} ${value}`}
              onClick={() => onChange(selected.filter((entry) => entry !== value))}
              disableMotion
            >
              {value} <span aria-hidden="true">×</span>
            </Button>
          ))}
        </div>
      )}
    </div>
  );
}

export function CommandBuilderPanel() {
  const session = useWizardInstallation();
  if (session?.status === "active" && session.installation) {
    return <ReviewedCommandBuilderPanel installation={session.installation} />;
  }
  if (session && session.status !== "saved") {
    return (
      <p role="status">Review or discard the pending installation before generating commands.</p>
    );
  }
  return <SavedCommandBuilderPanel />;
}

/** Active approval is immutable; editable drafts and lossy links are separate. */
function ReviewedCommandBuilderPanel({
  installation,
}: {
  installation: ApprovedTeamProfileInstallation;
}) {
  const [host, , hostLoaded] = useVPSIP();
  const [os, , osLoaded] = useUserOS();
  const commands = useMemo(() => {
    if (!hostLoaded || !osLoaded || !host) return null;
    try {
      const next = buildCommands({
        ip: host,
        os: os ?? "mac",
        username: installation.username,
        mode: installation.mode,
        ref: installation.ref,
        moduleSelection: installation.moduleSelection,
      });
      return next.find((entry) => entry.id === "installer")?.command === installation.command
        ? next
        : null;
    } catch {
      return null;
    }
  }, [host, os, hostLoaded, osLoaded, installation]);
  return (
    <section>
      <h2 className={HEADING}>Your reviewed installation commands</h2>
      <p className={`mt-2 ${NOTE}`}>
        These commands retain the exact reviewed selection. Discard the active installation using
        the banner before editing saved defaults or creating a different command. Sharing an
        approval through a URL is not supported.
      </p>
      {commands ? (
        <div className="mt-4 divide-y divide-border border-y border-border">
          {commands.map((command) => (
            <CommandRow
              key={command.id}
              label={command.label}
              description={command.description}
              runLocation={command.runLocation}
              command={
                os === "windows" && command.windowsCommand
                  ? command.windowsCommand
                  : command.command
              }
            />
          ))}
        </div>
      ) : (
        <p role="alert" className="mt-4 text-sm text-destructive">
          Reviewed commands are unavailable or changed. Review the installation again before
          continuing.
        </p>
      )}
    </section>
  );
}

function SavedCommandBuilderPanel() {
  const [vpsIP, setVPSIP, vpsIPLoaded] = useVPSIP();
  const [os, , osLoaded] = useUserOS();
  const [mode, setMode, modeLoaded] = useInstallMode();
  const [username, setUsername, usernameLoaded] = useSSHUsername();
  const [ref, setRef, refLoaded] = useACFSRef();
  const [profile, setProfile, profileLoaded] = useModuleProfile();
  const [savedModuleSelection, moduleSelectionLoaded] = useSavedModuleSelection();
  const ready =
    vpsIPLoaded && osLoaded && modeLoaded && usernameLoaded && refLoaded &&
    profileLoaded && moduleSelectionLoaded;
  const [showAdvanced, setShowAdvanced] = useState(false);
  const [showPlan, setShowPlan] = useState(false);
  // These are local command customizations, not silently lossy profile exports.
  const [skipTags, setSkipTags] = useState<string[]>([]);
  const [skipCategories, setSkipCategories] = useState<string[]>([]);
  const { state: shareCopyState, copy: copyShareLink } = useCopyFeedback();
  const shareCopied = shareCopyState === "copied";
  const [localIP, setLocalIP] = useState("");
  const [ipError, setIpError] = useState<string | null>(null);
  // A draft belongs to the saved value it edits. Hydration or a change in
  // another tab must replace fallback values before a command can be copied,
  // rather than waiting for a post-render effect to update the draft.
  const [usernameEdit, setUsernameEdit] = useState<{ saved: string; value: string } | null>(null);
  const [refEdit, setRefEdit] = useState<{ saved: string | null; value: string } | null>(null);
  // Discard on the first observed change, not just while the values differ:
  // returning to an earlier saved value must not resurrect its stale draft.
  if (usernameEdit && usernameEdit.saved !== username) {
    setUsernameEdit(null);
  }
  if (refEdit && refEdit.saved !== ref) {
    setRefEdit(null);
  }
  const usernameDraft = usernameEdit?.saved === username ? usernameEdit.value : username;
  const refDraft = refEdit?.saved === ref ? refEdit.value : (ref ?? "");
  const setUsernameDraft = useCallback(
    (value: string) => setUsernameEdit({ saved: username, value }),
    [username],
  );
  const setRefDraft = useCallback(
    (value: string) => setRefEdit({ saved: ref, value }),
    [ref],
  );
  const panelId = useId();
  const advancedPanelId = `${panelId}-advanced`;
  const planPanelId = `${panelId}-plan`;
  const ipErrorId = `${panelId}-ip-error`;
  const usernameErrorId = `${panelId}-user-error`;
  const refErrorId = `${panelId}-ref-error`;

  const effectiveIP = vpsIP || (isValidIP(localIP) ? localIP : "");
  const effectiveOS = os || "mac";
  const usernameError = useMemo(() => {
    const trimmed = usernameDraft.trim();
    if (!trimmed) return "Enter a Linux username such as ubuntu or devuser.";
    if (trimmed === "root")
      return "Use ubuntu or another non-root Linux user; root is only for the first SSH login.";
    if (normalizeSSHUsername(trimmed)) return null;
    return "Use lowercase letters, numbers, dots, underscores, or hyphens, and start with a lowercase letter or underscore.";
  }, [usernameDraft]);
  const effectiveUsername = useMemo(
    () => normalizeSSHUsername(usernameDraft),
    [usernameDraft],
  );
  const normalizedRefDraft = useMemo(() => {
    const trimmed = refDraft.trim();
    if (!trimmed) return null;
    return normalizeGitRef(trimmed);
  }, [refDraft]);
  const effectiveRef = useMemo(() => {
    const trimmed = refDraft.trim();
    if (!trimmed) return null;
    return normalizedRefDraft;
  }, [normalizedRefDraft, refDraft]);
  const refError = useMemo(() => {
    const value = refDraft.trim();
    if (!value || normalizedRefDraft) return null;
    return "Enter a valid git branch, tag, or commit before generating commands.";
  }, [normalizedRefDraft, refDraft]);
  const hasInvalidDraft = Boolean(usernameError || refError);

  const moduleSelection = useMemo(
    () => ({
      ...savedModuleSelection,
      skipTags: [...new Set([...(savedModuleSelection.skipTags ?? []), ...skipTags])],
      skipCategories: [...new Set([...(savedModuleSelection.skipCategories ?? []), ...skipCategories])],
    }),
    [savedModuleSelection, skipTags, skipCategories],
  );
  const hasExclusions = skipTags.length > 0 || skipCategories.length > 0;
  // Shared links encode a profile ID only. Guided setup deliberately lowers
  // that profile into exact roots/phases, which a link would otherwise lose.
  const hasUnshareableSelection = Boolean(
    moduleSelection.onlyModules?.length || moduleSelection.onlyPhases?.length ||
    moduleSelection.skipModules?.length || moduleSelection.skipTags.length ||
    moduleSelection.skipCategories.length || moduleSelection.noDeps,
  );
  const exclusionOptions = useMemo(() => {
    const categories = new Map<string, number>();
    const tags = new Map<string, number>();
    for (const manifestModule of manifestModules) {
      categories.set(manifestModule.category, (categories.get(manifestModule.category) ?? 0) + 1);
      for (const tag of new Set(manifestModule.tags)) tags.set(tag, (tags.get(tag) ?? 0) + 1);
    }
    const options = (counts: Map<string, number>) =>
      [...counts.keys()].sort().map((value) => ({ value, count: counts.get(value)! }));
    return { categories: options(categories), tags: options(tags) };
  }, []);

  const plan = useMemo(() => {
    return resolveModuleSelection(moduleSelection);
  }, [moduleSelection]);

  const commands = useMemo(() => {
    if (!ready || !effectiveIP || !effectiveUsername || !plan.ok || hasInvalidDraft) return null;
    return buildCommands({
      ip: effectiveIP,
      os: effectiveOS,
      username: effectiveUsername,
      mode,
      ref: effectiveRef,
      moduleSelection,
    });
  }, [ready, effectiveIP, effectiveOS, effectiveUsername, mode, effectiveRef, moduleSelection, plan.ok, hasInvalidDraft]);

  const handleShare = useCallback(() => {
    if (
      !ready || !effectiveIP || !effectiveUsername || !plan.ok ||
      hasInvalidDraft || hasUnshareableSelection
    ) return;
    const url = buildShareURL({
      ip: effectiveIP,
      os: effectiveOS,
      username: effectiveUsername,
      mode,
      ref: effectiveRef,
      moduleSelection,
    });
    void copyShareLink(url);
  }, [
    copyShareLink,
    ready,
    effectiveIP,
    effectiveOS,
    effectiveUsername,
    mode,
    effectiveRef,
    moduleSelection,
    plan.ok,
    hasInvalidDraft,
    hasUnshareableSelection,
  ]);

  const handleIPChange = useCallback((e: React.ChangeEvent<HTMLInputElement>) => {
    const val = e.target.value.trim();
    setLocalIP(val);
    if (val && !isValidIP(val)) {
      setIpError("Enter a valid IP (e.g., 203.0.113.42)");
    } else {
      setIpError(null);
    }
  }, []);

  // Persist a valid inline IP so the rest of the page (which reads the stored
  // VPS IP) stops saying YOUR_VPS_IP. Committed on blur/Enter rather than per
  // keystroke: "203.0.113.4" is a valid IP halfway through typing
  // "203.0.113.42", and persisting it would lock in the wrong host.
  const commitLocalIP = useCallback(() => {
    if (localIP && isValidIP(localIP)) {
      setVPSIP(localIP);
    }
  }, [localIP, setVPSIP]);

  const handleUsernameChange = useCallback((e: React.ChangeEvent<HTMLInputElement>) => {
    setUsernameDraft(e.target.value);
  }, [setUsernameDraft]);

  const commitUsernameDraft = useCallback(() => {
    const trimmed = usernameDraft.trim();
    const normalized = normalizeSSHUsername(trimmed);
    if (!normalized) {
      // Keep the rejected choice visible. Resetting on blur would re-enable
      // commands for the saved account while the user tries to copy them.
      return;
    }

    setUsernameDraft(normalized);
    if (normalized !== username) {
      setUsername(normalized);
    }
  }, [username, usernameDraft, setUsername, setUsernameDraft]);

  const handleRefChange = useCallback((e: React.ChangeEvent<HTMLInputElement>) => {
    setRefDraft(e.target.value);
  }, [setRefDraft]);

  const commitRefDraft = useCallback(() => {
    const trimmed = refDraft.trim();
    if (!trimmed) {
      setRefDraft("");
      if (ref !== null) {
        setRef(null);
      }
      return;
    }

    if (!normalizedRefDraft) {
      return;
    }

    setRefDraft(normalizedRefDraft);
    if (normalizedRefDraft !== ref) {
      setRef(normalizedRefDraft);
    }
  }, [normalizedRefDraft, ref, refDraft, setRef, setRefDraft]);

  const profileOptions = useMemo(() => {
    return manifestSelectionProfiles
      .filter((p) => !p.mode)
      .map((p) => ({
        value: p.id,
        label: p.label,
      }));
  }, []);

  if (!ready) {
    return (
      <p role="status" className="text-sm text-muted-foreground">
        Loading your saved installation settings…
      </p>
    );
  }

  return (
    <section>
      <div className="flex items-start justify-between gap-4">
        {/* h2: the panel is mounted directly under the page's h1 on
            launch-onboarding, so an h3 here skipped a level. */}
        <h2 className={`pt-2 ${HEADING}`}>Your Commands</h2>
        {effectiveIP && (
          <Button
            variant="outline"
            onClick={handleShare}
            disabled={!plan.ok || hasInvalidDraft || hasUnshareableSelection}
            title={
              hasUnshareableSelection
                ? "Copy the exact command below; shared links cannot preserve this module selection."
                : undefined
            }
            disableMotion
          >
            {shareCopied ? (
              <Check className="size-4 text-green" aria-hidden="true" />
            ) : (
              <Link2 className="size-4" aria-hidden="true" />
            )}
            {shareCopied ? "Copied!" : "Share link"}
          </Button>
        )}
      </div>
      <p className="mt-2 max-w-[62ch] text-muted-foreground">
        The setup commands with your server&apos;s details filled in. Change an option and they
        update; nothing is installed from this page.
      </p>
      <CopyStatus state={shareCopyState} className="mt-2" />
      {savedModuleSelection.onlyModules?.length ? (
        <p className={`mt-3 ${NOTE}`} role="status">
          These commands retain the setup modules you included in the wizard. Shared links cannot
          preserve this selection; copy the exact installer command below when sharing it.
        </p>
      ) : null}

      {/* IP input (only if no IP stored from wizard) */}
      {!vpsIP && (
        <div className="mt-5">
          <label className="text-sm font-medium text-foreground" htmlFor="cb-ip">
            VPS IP address
          </label>
          <input
            id="cb-ip"
            type="text"
            autoComplete="off"
            value={localIP}
            onChange={handleIPChange}
            onBlur={commitLocalIP}
            onKeyDown={(e) => {
              if (e.key === "Enter") {
                e.currentTarget.blur();
              }
            }}
            placeholder="203.0.113.42"
            aria-invalid={ipError ? "true" : "false"}
            aria-describedby={ipError ? ipErrorId : undefined}
            className={cn(FIELD, "block", ipError ? "border-destructive" : "border-border")}
          />
          {ipError && (
            <p id={ipErrorId} role="alert" className="mt-1.5 text-sm text-destructive">
              {ipError}
            </p>
          )}
        </div>
      )}

      {/* Controls: Mode & Profile */}
      <div className="mt-6 space-y-4">
        <SettingsToggle
          label="Mode"
          options={[
            { value: "vibe", label: "Vibe" },
            { value: "safe", label: "Safe" },
          ]}
          value={mode}
          onChange={(v) => setMode(v as InstallMode)}
        />
        <SettingsToggle
          label="Profile"
          options={profileOptions}
          value={profile}
          onChange={(v) => setProfile(v as ModuleSelectionProfileId)}
        />
      </div>

      {/* The commands, or the one reason there are none */}
      {commands ? (
        <div className="mt-6 divide-y divide-border border-y border-border">
          {commands.map((cmd) => (
            <CommandRow
              key={cmd.id}
              label={cmd.label}
              description={cmd.description}
              command={
                effectiveOS === "windows" && cmd.windowsCommand ? cmd.windowsCommand : cmd.command
              }
              runLocation={cmd.runLocation}
            />
          ))}
        </div>
      ) : !plan.ok ? (
        <div
          role="alert"
          className="mt-6 space-y-1 rounded-lg border border-destructive p-4 text-sm text-destructive"
        >
          <p className="font-semibold">Install plan blocked</p>
          {plan.errors.map((error, index) => (
            <p key={index}>{error}</p>
          ))}
          <p>
            Remove the conflicting exclusion or choose another profile. No runnable command is
            shown.
          </p>
        </div>
      ) : hasInvalidDraft ? (
        <p role="alert" className="mt-6 text-sm text-destructive">
          Correct the SSH username or git ref in Advanced settings to generate commands.
        </p>
      ) : (
        <p className="mt-6 text-sm text-muted-foreground">
          Enter your VPS IP to generate personalized commands.
        </p>
      )}

      {/* Everything past the defaults, one quiet row each */}
      <div className={cn("divide-y divide-border border-b border-border", !commands && "mt-6 border-t")}>
        <div>
          <button
            type="button"
            onClick={() => setShowPlan(!showPlan)}
            className={DISCLOSURE_ROW}
            aria-expanded={showPlan}
            aria-controls={planPanelId}
          >
            <span className="min-w-0">
              {plan.ok
                ? `Install Plan: ${plan.selectedCount} of ${plan.availableCount} modules`
                : "Install Plan: blocked"}
              {plan.ok && plan.availableCount > plan.selectedCount
                ? ` (${plan.availableCount - plan.selectedCount} skipped)`
                : ""}
            </span>
            <ChevronDown
              className={cn(
                "size-4 shrink-0 text-muted-foreground transition-transform",
                showPlan && "rotate-180",
              )}
              aria-hidden="true"
            />
          </button>

          {showPlan && (
            <div id={planPanelId} className="space-y-6 pb-6 pt-1 text-sm">
              <div>
                <h3 className="font-semibold text-foreground">
                  Included Modules ({plan.included.length}):
                </h3>
                <ul
                  className="mt-2 max-h-72 divide-y divide-border overflow-y-auto border-y border-border font-mono text-[0.8125rem] focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                  tabIndex={0}
                  aria-label="Included modules"
                >
                  {plan.included.map((item) => (
                    <li
                      key={item.id}
                      className="flex flex-wrap items-baseline justify-between gap-x-4 py-1.5"
                    >
                      <span className="min-w-0 text-foreground [overflow-wrap:anywhere]">
                        <span className="text-muted-foreground">[P{item.phase}]</span> {item.id}
                      </span>
                      <span className="text-muted-foreground [overflow-wrap:anywhere]">
                        {item.reason === "default" || item.reason === "explicitly requested"
                          ? "included"
                          : item.reason}
                      </span>
                    </li>
                  ))}
                </ul>
              </div>

              {plan.excluded.length > 0 && (
                <div>
                  <h3 className="font-semibold text-foreground">
                    Skipped Modules ({plan.excluded.length}):
                  </h3>
                  <ul
                    className="mt-2 max-h-56 divide-y divide-border overflow-y-auto border-y border-border font-mono text-[0.8125rem] text-muted-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                    tabIndex={0}
                    aria-label="Skipped modules"
                  >
                    {plan.excluded.map((item) => (
                      <li
                        key={item.id}
                        className="flex flex-wrap items-baseline justify-between gap-x-4 py-1.5"
                      >
                        <span className="min-w-0 [overflow-wrap:anywhere]">{item.id}</span>
                        <span className="[overflow-wrap:anywhere]">{item.reason}</span>
                      </li>
                    ))}
                  </ul>
                </div>
              )}
            </div>
          )}
        </div>

        <details className="group">
          <summary className={DISCLOSURE_ROW}>
            <span className="min-w-0">Leave parts out</span>
            <ChevronDown
              className="size-4 shrink-0 text-muted-foreground transition-transform group-open:rotate-180"
              aria-hidden="true"
            />
          </summary>
          <fieldset className="min-w-0 pb-6 pt-1">
            <legend className="sr-only">Customize exclusions</legend>
            <p className={NOTE}>
              Exclude groups from this panel&apos;s commands. Required dependency conflicts block
              command generation; nothing is installed from this page.
            </p>
            <div className="mt-4 grid gap-4 sm:grid-cols-2">
              <ExclusionPicker
                kind="category"
                options={exclusionOptions.categories}
                selected={skipCategories}
                onChange={setSkipCategories}
              />
              <ExclusionPicker
                kind="tag"
                options={exclusionOptions.tags}
                selected={skipTags}
                onChange={setSkipTags}
              />
            </div>
            {hasExclusions && (
              <div className="mt-4 space-y-3">
                <p className={NOTE} role="status">
                  These exclusions apply only to this panel and stay selected when switching
                  profiles. They are not saved in shared links, saved profiles, or other wizard
                  commands. Copy the exact installer command from this panel for handoff.
                </p>
                <Button
                  type="button"
                  variant="outline"
                  onClick={() => {
                    setSkipTags([]);
                    setSkipCategories([]);
                  }}
                  disableMotion
                >
                  Clear all exclusions
                </Button>
              </div>
            )}
          </fieldset>
        </details>

        <div>
          <button
            type="button"
            onClick={() => setShowAdvanced(!showAdvanced)}
            aria-expanded={showAdvanced}
            aria-controls={advancedPanelId}
            className={DISCLOSURE_ROW}
          >
            Advanced
            <ChevronDown
              className={cn(
                "size-4 shrink-0 text-muted-foreground transition-transform",
                showAdvanced && "rotate-180",
              )}
              aria-hidden="true"
            />
          </button>

          {showAdvanced && (
            <div id={advancedPanelId} className="space-y-5 pb-6 pt-1">
              <div>
                <label className="text-sm font-medium text-foreground" htmlFor="cb-user">
                  SSH username
                </label>
                <input
                  id="cb-user"
                  type="text"
                  value={usernameDraft}
                  onChange={handleUsernameChange}
                  onBlur={commitUsernameDraft}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") {
                      e.currentTarget.blur();
                    }
                  }}
                  placeholder="ubuntu"
                  aria-invalid={usernameError ? "true" : "false"}
                  aria-describedby={usernameError ? usernameErrorId : undefined}
                  className={cn(
                    FIELD,
                    "block",
                    usernameError ? "border-destructive" : "border-border",
                  )}
                />
                {usernameError && (
                  <p id={usernameErrorId} role="alert" className="mt-1.5 text-sm text-destructive">
                    {usernameError}
                  </p>
                )}
              </div>
              <div>
                <label className="text-sm font-medium text-foreground" htmlFor="cb-ref">
                  Pin to git ref{" "}
                  <span className="font-normal text-muted-foreground">(optional)</span>
                </label>
                <input
                  id="cb-ref"
                  type="text"
                  value={refDraft}
                  onChange={handleRefChange}
                  onBlur={commitRefDraft}
                  onKeyDown={(e) => {
                    if (e.key === "Enter") {
                      e.currentTarget.blur();
                    }
                  }}
                  placeholder="main"
                  aria-invalid={refError ? "true" : "false"}
                  aria-describedby={refError ? refErrorId : undefined}
                  className={cn(
                    FIELD,
                    "block",
                    refError ? "border-destructive" : "border-border",
                  )}
                />
                {refError && (
                  <p id={refErrorId} role="alert" className="mt-1.5 text-sm text-destructive">
                    {refError}
                  </p>
                )}
              </div>
            </div>
          )}
        </div>
      </div>
    </section>
  );
}
