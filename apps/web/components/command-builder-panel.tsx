"use client";

import { Check, ChevronDown, Copy, Link2, Monitor, Server, X } from "lucide-react";
import { type ReactNode, useCallback, useId, useMemo, useRef, useState } from "react";
import css from "@/components/installation.module.css";
import { Button } from "@/components/ui/button";
import { CopyStatus } from "@/components/ui/code-block";
import { buildCommands, buildShareURL } from "@/lib/commandBuilder";
import { manifestModules, manifestSelectionProfiles } from "@/lib/generated/manifest-modules";
import { useCopyFeedback } from "@/lib/hooks/useCopyFeedback";
import { isValidIP, normalizeGitRef, normalizeSSHUsername } from "@/lib/inputValidation";
import { resolveModuleSelection } from "@/lib/moduleSelection";
import type { ApprovedTeamProfileInstallation } from "@/lib/teamProfileImport";
import { useUserOS } from "@/lib/userOS";
import {
  type InstallMode,
  type ModuleSelectionProfileId,
  useACFSRef,
  useInstallMode,
  useModuleProfile,
  useSavedModuleSelection,
  useSSHUsername,
  useVPSIP,
} from "@/lib/userPreferences";
import { useWizardInstallation } from "@/lib/wizardInstallation";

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

  const handleCopy = useCallback(() => {
    void copy(command, { selectOnFailure: codeRef.current });
  }, [command, copy]);

  return (
    <li data-on={runLocation}>
      <div className={css.about}>
        <div>
          <strong>{label}</strong>
          {description}
        </div>
        <span>
          {runLocation === "vps" ? <Server aria-hidden="true" /> : <Monitor aria-hidden="true" />}
          {runLocation === "vps" ? "Run on VPS" : "Run on your computer"}
        </span>
      </div>
      <div className={css.line}>
        {/* Focusable scroll region so keyboard users can pan a long command
            (WCAG 2.1.1); the sibling copy button is the default 44px icon size. */}
        <code
          ref={codeRef}
          tabIndex={0}
          role="region"
          aria-label={`${label} command`}
          className="overflow-x-auto"
        >
          {command}
        </code>
        <Button
          variant="ghost"
          size="icon"
          className="shrink-0"
          onClick={handleCopy}
          aria-label={`Copy ${label} command`}
        >
          {copied ? <Check className="size-5 text-green" /> : <Copy className="size-5" />}
        </Button>
      </div>
      <CopyStatus state={copyState} className="mt-2" />
    </li>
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
    <div className={css.field}>
      <span>{label}</span>
      <div className={css.pills} role="group" aria-label={`${label} selection`}>
        {options.map((opt) => (
          <button
            key={opt.value}
            type="button"
            onClick={() => onChange(opt.value)}
            aria-pressed={value === opt.value}
          >
            {opt.label}
          </button>
        ))}
      </div>
    </div>
  );
}

/** Long lists of modules scroll by themselves, with the keyboard too. */
function ModuleList({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div role="region" aria-label={label} tabIndex={0} className={css.modules}>
      <ul>{children}</ul>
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
    <div className={css.field}>
      <label htmlFor={id}>Exclude {kind}</label>
      <select
        id={id}
        value=""
        onChange={(event) => {
          const value = event.target.value;
          if (options.some((option) => option.value === value) && !selected.includes(value)) {
            onChange([...selected, value]);
          }
        }}
        className={css.select}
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
        <div className="flex flex-wrap gap-2">
          {selected.map((value) => (
            <Button
              key={value}
              type="button"
              variant="outline"
              aria-label={`Remove excluded ${kind} ${value}`}
              onClick={() => onChange(selected.filter((entry) => entry !== value))}
            >
              {value}
              <X aria-hidden="true" />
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
      <p role="status" className={css.text}>
        Review or discard the pending installation before generating commands.
      </p>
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
    <section className={css.panel}>
      <h2>Your reviewed installation commands</h2>
      <p className={css.text}>
        They install exactly what you reviewed. For anything else, discard the reviewed installation at the
        top of the page first. You can&apos;t share a reviewed installation as a link.
      </p>
      {commands ? (
        <ol className={css.commands}>
          {commands.map((command) => (
            <CommandRow
              key={command.id}
              label={command.label}
              description={command.description}
              runLocation={command.runLocation}
              command={
                os === "windows" && command.windowsCommand ? command.windowsCommand : command.command
              }
            />
          ))}
        </ol>
      ) : (
        <p role="alert" className={css.wrong}>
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
      <p role="status" className={css.text}>
        Loading your saved installation settings...
      </p>
    );
  }

  return (
    <div className={css.panel}>
      <div className={css.top}>
        {/* h2: the panel is mounted directly under the page's h1 on
            launch-onboarding, so an h3 here skipped a level. */}
        <h2>Your Commands</h2>
        {effectiveIP && (
          <Button
            variant="outline"
            onClick={handleShare}
            disabled={!plan.ok || hasInvalidDraft || hasUnshareableSelection}
            title={
              hasUnshareableSelection
                ? "A shared link can't hold these modules. Copy the installer command instead."
                : undefined
            }
          >
            {shareCopied ? <Check className="text-green" /> : <Link2 />}
            {shareCopied ? "Copied!" : "Share link"}
          </Button>
        )}
      </div>
      <CopyStatus state={shareCopyState} />
      {savedModuleSelection.onlyModules?.length ? (
        <p className={css.text} role="status">
          The setup modules you included in the wizard are in these commands. A shared link can&apos;t hold
          them, so to give this to somebody else, copy the installer command itself.
        </p>
      ) : null}

      {/* IP input (only if no IP stored from wizard) */}
      {!vpsIP && (
        <div className={css.field}>
          <label htmlFor="cb-ip">VPS IP address</label>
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
            className={css.input}
          />
          {ipError && (
            <p id={ipErrorId} role="alert" className={css.wrong}>
              {ipError}
            </p>
          )}
        </div>
      )}

      {/* The settings stay above the commands: some of them can take the commands
          away, and then nothing you're looking at moves. */}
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

      <div className={css.rows}>
        <div>
          <button
            type="button"
            onClick={() => setShowPlan(!showPlan)}
            aria-expanded={showPlan}
            aria-controls={showPlan ? planPanelId : undefined}
          >
            <span>
              {plan.ok
                ? `Install Plan: ${plan.selectedCount} of ${plan.availableCount} modules`
                : "Install Plan: blocked"}
              {plan.ok && plan.availableCount > plan.selectedCount
                ? ` (${plan.availableCount - plan.selectedCount} skipped)`
                : ""}
            </span>
            <ChevronDown aria-hidden="true" />
          </button>
          {showPlan && (
            <div id={planPanelId} className={css.opened}>
              {plan.included.length > 0 && (
                <div>
                  <h3>Included Modules ({plan.included.length}):</h3>
                  <ModuleList label="Included modules">
                    {plan.included.map((item) => (
                      <li key={item.id}>
                        <span>
                          [P{item.phase}] {item.id}
                        </span>
                        <span>
                          {item.reason === "default" || item.reason === "explicitly requested"
                            ? "included"
                            : item.reason}
                        </span>
                      </li>
                    ))}
                  </ModuleList>
                </div>
              )}
              {plan.excluded.length > 0 && (
                <div>
                  <h3>Skipped Modules ({plan.excluded.length}):</h3>
                  <ModuleList label="Skipped modules">
                    {plan.excluded.map((item) => (
                      <li key={item.id}>
                        <span>{item.id}</span>
                        <span>{item.reason}</span>
                      </li>
                    ))}
                  </ModuleList>
                </div>
              )}
            </div>
          )}
        </div>

        <details>
          <summary>
            {hasExclusions
              ? `Customize exclusions (${skipTags.length + skipCategories.length})`
              : "Customize exclusions"}
            <ChevronDown aria-hidden="true" />
          </summary>
          <fieldset className={css.opened}>
            <legend className="sr-only">Customize exclusions</legend>
            <p className={css.text}>
              Leave out whole groups of modules. If something you keep needs one of them, I can&apos;t give you
              a command until you change that. Nothing gets installed from this page.
            </p>
            <div className="grid gap-x-6 gap-y-5 sm:grid-cols-2">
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
              <>
                <p className={css.text} role="status">
                  These only count in this panel, and they stay when you pick another profile. Shared links,
                  saved profiles and the wizard&apos;s other commands don&apos;t have them, so to hand this over,
                  copy the installer command below.
                </p>
                <Button
                  type="button"
                  variant="outline"
                  className="justify-self-start"
                  onClick={() => {
                    setSkipTags([]);
                    setSkipCategories([]);
                  }}
                >
                  Clear all exclusions
                </Button>
              </>
            )}
          </fieldset>
        </details>

        <div>
          <button
            type="button"
            onClick={() => setShowAdvanced(!showAdvanced)}
            aria-expanded={showAdvanced}
            aria-controls={showAdvanced ? advancedPanelId : undefined}
          >
            Advanced
            <ChevronDown aria-hidden="true" />
          </button>
          {showAdvanced && (
            <div id={advancedPanelId} className={css.opened}>
              <div className={css.field}>
                <label htmlFor="cb-user">SSH username</label>
                <input
                  id="cb-user"
                  type="text"
                  autoCapitalize="none"
                  autoComplete="off"
                  spellCheck={false}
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
                  className={css.input}
                />
                {usernameError && (
                  <p id={usernameErrorId} role="alert" className={css.wrong}>
                    {usernameError}
                  </p>
                )}
              </div>
              <div className={css.field}>
                <label htmlFor="cb-ref">Pin to git ref (optional)</label>
                <input
                  id="cb-ref"
                  type="text"
                  autoCapitalize="none"
                  autoComplete="off"
                  spellCheck={false}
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
                  className={css.input}
                />
                {refError && (
                  <p id={refErrorId} role="alert" className={css.wrong}>
                    {refError}
                  </p>
                )}
              </div>
            </div>
          )}
        </div>
      </div>

      {commands ? (
        <ol className={css.commands}>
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
        </ol>
      ) : !plan.ok ? (
        <div role="alert" className={css.problem}>
          <p>Install plan blocked</p>
          {plan.errors.map((error, index) => (
            <p key={index}>{error}</p>
          ))}
          <p>
            Take back the exclusion that causes this, or pick another profile. Until then there&apos;s no
            command to run.
          </p>
        </div>
      ) : hasInvalidDraft ? (
        <p role="alert" className={css.wrong}>
          Correct the SSH username or git ref in Advanced settings to get your commands.
        </p>
      ) : (
        <p className={css.text}>Enter your VPS IP address, and you get your commands.</p>
      )}
    </div>
  );
}
