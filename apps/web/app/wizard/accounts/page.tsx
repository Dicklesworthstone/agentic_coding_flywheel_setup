"use client";

import { ChevronDown, ExternalLink } from "lucide-react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useCallback, useMemo, useState } from "react";
import { AgentRoster } from "@/components/agent-roster";
import { AlertCard, DetailsSection } from "@/components/alert-card";
import { Jargon } from "@/components/jargon";
import {
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { TrackedLink } from "@/components/tracked-link";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { STEP_HEADING, StepHeader } from "@/components/wizard/step-header";
import { manifestSelectionProfiles } from "@/lib/generated/manifest-modules";
import { manifestAgents } from "@/lib/generated/manifest-web-index";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { resolveModuleSelection } from "@/lib/moduleSelection";
import { getSelectedAuthServices, type Service, type ServiceTier } from "@/lib/services";
import { useCheckedServices, useModuleProfile, useModuleSelection } from "@/lib/userPreferences";
import { cn, withCurrentSearch } from "@/lib/utils";
import { useWizardInstallation } from "@/lib/wizardInstallation";
import { markStepComplete, useWizardForwardNav } from "@/lib/wizardSteps";

const TIER_META: Record<
  ServiceTier,
  {
    title: string;
    description: string;
    defaultOpen: boolean;
  }
> = {
  essential: {
    title: "Essential",
    description: "Start here. Core services for the tools in your selected setup.",
    defaultOpen: true,
  },
  recommended: {
    title: "Recommended",
    description: "After your first project, when you want more AI agents.",
    defaultOpen: false,
  },
  optional: {
    title: "Optional",
    description: "Deployment, databases, and infrastructure, when you need them.",
    defaultOpen: false,
  },
};

const LINK =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function sortByOrder(a: Service, b: Service) {
  return a.sortOrder - b.sortOrder;
}

interface ServiceRowProps {
  service: Service;
  isChecked: boolean;
  onToggle: () => void;
}

function getSignupCheckboxLabel(service: Service): string {
  return service.tier === "essential" ? "Signed up" : "Optional signup";
}

function ServiceRow({ service, isChecked, onToggle }: ServiceRowProps) {
  const checkboxId = `service-${service.id}`;
  const checkboxLabel = getSignupCheckboxLabel(service);

  return (
    <li className="py-4">
      {/* Checkbox + service name share one label, so the whole header row
          (min 44px tall) toggles the box instead of a detached 20px target. */}
      <label htmlFor={checkboxId} className="flex min-h-11 cursor-pointer items-center gap-3">
        <Checkbox id={checkboxId} checked={isChecked} onCheckedChange={onToggle} />
        <span className="flex min-w-0 flex-1 flex-wrap items-baseline gap-x-2">
          <span className="font-semibold text-foreground">{service.name}</span>
          <span className="text-sm text-muted-foreground">by {service.provider}</span>
        </span>
        <span
          className={cn(
            "shrink-0 text-sm",
            isChecked ? "font-medium text-green" : "text-muted-foreground",
          )}
        >
          {checkboxLabel}
        </span>
      </label>
      <div className="min-w-0 max-w-[68ch] space-y-2 pl-8 text-sm leading-relaxed text-muted-foreground">
        <p>
          {service.shortDescription}. {service.whyNeeded}
        </p>
        {service.requiresSubscription && (
          <p>
            <strong className="text-foreground">Paid plan needed to use it on your VPS.</strong>{" "}
            {service.subscriptionNote && `${service.subscriptionNote}.`}
          </p>
        )}
        {/* Post-install command preview */}
        {service.postInstallCommand && (
          <p>
            After install:{" "}
            <code className="font-mono text-[0.8125rem] text-foreground [overflow-wrap:anywhere]">
              {service.postInstallCommand}
            </code>
          </p>
        )}
        <div className="flex flex-wrap items-center gap-x-5 gap-y-2 pt-1">
          {service.supportsGoogleSso && (
            <TrackedLink
              href={service.googleSsoUrl || service.signupUrl}
              trackingId={`service-google-sso-${service.id}`}
              className="inline-flex min-h-11 items-center gap-2 rounded-lg border border-border px-4 font-medium text-foreground transition-colors hover:border-primary hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
            >
              Sign up with Google
              <ExternalLink className="size-3.5" aria-hidden="true" />
            </TrackedLink>
          )}
          <TrackedLink
            href={service.signupUrl}
            trackingId={`service-signup-${service.id}`}
            className={cn(LINK, "inline-flex min-h-11 items-center")}
          >
            {service.supportsGoogleSso ? "Other signup options" : "Sign up"}
          </TrackedLink>
          <TrackedLink
            href={service.docsUrl}
            trackingId={`service-docs-${service.id}`}
            className={cn(LINK, "inline-flex min-h-11 items-center")}
          >
            Docs
          </TrackedLink>
        </div>
      </div>
    </li>
  );
}

interface TierSectionProps {
  tier: ServiceTier;
  services: Service[];
  checkedServices: Set<string>;
  onToggleService: (serviceId: string) => void;
}

function TierSection({ tier, services, checkedServices, onToggleService }: TierSectionProps) {
  const [isOpen, setIsOpen] = useState(TIER_META[tier].defaultOpen);
  const checkedCount = services.filter((service) => checkedServices.has(service.id)).length;
  const meta = TIER_META[tier];

  if (services.length === 0) return null;

  return (
    <div>
      <h3>
        <button
          type="button"
          onClick={() => setIsOpen((prev) => !prev)}
          className="group flex w-full items-center justify-between gap-4 rounded-sm py-4 text-left focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
          aria-expanded={isOpen}
        >
          <span className="min-w-0">
            <span className="block font-mono text-base font-bold tracking-tight text-foreground group-hover:text-primary">
              {meta.title}
            </span>
            <span className="mt-0.5 block text-sm font-normal text-muted-foreground">
              {meta.description}
            </span>
          </span>
          <span className="flex shrink-0 items-center gap-3 text-sm font-normal text-muted-foreground">
            {checkedCount} of {services.length}
            <ChevronDown
              className={cn("size-4 transition-transform duration-200", isOpen && "rotate-180")}
              aria-hidden="true"
            />
          </span>
        </button>
      </h3>
      {isOpen && (
        <ul className="divide-y divide-border border-t border-border">
          {services.map((service) => (
            <ServiceRow
              key={service.id}
              service={service}
              isChecked={checkedServices.has(service.id)}
              onToggle={() => onToggleService(service.id)}
            />
          ))}
        </ul>
      )}
    </div>
  );
}

export default function AccountsPage() {
  const router = useRouter();
  const [isNavigating, setIsNavigating] = useState(false);
  const [checkedServiceIds, toggleService, checkedServicesLoaded] = useCheckedServices();
  const checkedServices = useMemo(() => new Set(checkedServiceIds), [checkedServiceIds]);
  const [moduleProfile, setModuleProfile, moduleProfileLoaded] = useModuleProfile();
  const [moduleSelection, moduleSelectionLoaded] = useModuleSelection();
  const installationSession = useWizardInstallation();
  const reviewedInstallation =
    installationSession?.status === "active" ? installationSession.installation : null;
  const ready =
    checkedServicesLoaded &&
    moduleProfileLoaded &&
    moduleSelectionLoaded &&
    (!installationSession || ["saved", "active"].includes(installationSession.status));
  const modulePlan = useMemo(
    () => (ready ? resolveModuleSelection(moduleSelection) : null),
    [ready, moduleSelection],
  );
  const canContinue = ready && modulePlan?.ok === true && modulePlan.selectedCount > 0;
  const selectedModules = useMemo(
    () => new Set(modulePlan?.included.map((module) => module.id) ?? []),
    [modulePlan],
  );
  // The same dependency-complete plan supplies signup guidance and the later
  // Status Check authentication cards. A profile label alone loses exact skips.
  const selectedServices = useMemo(
    () => Object.values(getSelectedAuthServices(selectedModules)).flat(),
    [selectedModules],
  );
  const selectedAgents = manifestAgents.filter((agent) => selectedModules.has(agent.moduleId));
  const subscriptionServices = selectedServices.filter((service) => service.requiresSubscription);
  const googleServices = selectedServices.filter((service) => service.supportsGoogleSso);
  const selectedCheckedIds = useMemo(
    () =>
      selectedServices
        .filter((service) => checkedServices.has(service.id))
        .map((service) => service.id),
    [selectedServices, checkedServices],
  );

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "accounts",
    stepNumber: 7,
    stepTitle: "Set Up Accounts",
  });

  const handleContinue = useCallback(() => {
    if (!canContinue || isNavigating) return;
    markComplete({
      accounts_checked: selectedCheckedIds,
      accounts_count: selectedCheckedIds.length,
    });
    markStepComplete(7);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/preflight-check"));
  }, [router, markComplete, selectedCheckedIds, canContinue, isNavigating]);

  const handleSkip = useCallback(() => {
    if (!canContinue || isNavigating) return;
    markComplete({ skipped: true });
    markStepComplete(7);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/preflight-check"));
  }, [router, markComplete, canContinue, isNavigating]);

  // Dock "Next" = Continue; "Skip for now" stays an explicit inline choice.
  const forwardCtaRef = useWizardForwardNav({
    onContinue: handleContinue,
    disabled: isNavigating || !canContinue,
    loading: isNavigating,
    label: "Continue to pre-flight",
  });

  const tieredServices: Record<ServiceTier, Service[]> = {
    essential: selectedServices.filter((service) => service.tier === "essential").sort(sortByOrder),
    recommended: selectedServices
      .filter((service) => service.tier === "recommended")
      .sort(sortByOrder),
    optional: selectedServices.filter((service) => service.tier === "optional").sort(sortByOrder),
  };

  const essentialServices = tieredServices.essential;

  if (!ready) {
    return (
      <p role="status" className="py-12 text-sm text-muted-foreground">
        Loading your selected setup before showing account guidance…
      </p>
    );
  }

  const header = (
    <StepHeader
      step={7}
      time="about 5 to 10 minutes"
      lead={
        <>
          The tools on your <Jargon term="vps">VPS</Jargon> need accounts to work. You can wait
          until installation is complete to sign in.
        </>
      }
    >
      Set up your accounts
    </StepHeader>
  );

  const selectionControl = (
    <section aria-labelledby="accounts-selection-heading">
      <h2 id="accounts-selection-heading" className={STEP_HEADING}>
        Choose your tools before signing up
      </h2>
      {reviewedInstallation ? (
        <p role="status" className="mt-2 max-w-[62ch] text-muted-foreground">
          Using reviewed team profile: {reviewedInstallation.displayName}. These accounts follow its
          exact module selection. Discard the reviewed installation above before changing it.
        </p>
      ) : (
        <>
          <label
            htmlFor="accounts-profile"
            className="mt-4 block text-sm font-medium text-foreground"
          >
            Installation profile
          </label>
          <select
            id="accounts-profile"
            value={moduleProfile}
            onChange={(event) => {
              const profile = manifestSelectionProfiles.find(
                (item) => item.id === event.target.value && !item.mode,
              );
              if (profile) setModuleProfile(profile.id);
            }}
            className="mt-1.5 h-11 w-full rounded-lg border border-border bg-background px-3 text-base text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:max-w-sm sm:text-sm"
          >
            {manifestSelectionProfiles
              .filter((profile) => !profile.mode)
              .map((profile) => (
                <option key={profile.id} value={profile.id}>
                  {profile.label}
                </option>
              ))}
          </select>
          <p className="mt-3 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
            This choice also applies to Run Installer. The account checkboxes below only record your
            progress; they do not add or remove tools from the installation.
          </p>
        </>
      )}
      <p role="status" className="mt-2 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
        {canContinue
          ? `${modulePlan.selectedCount} modules selected, including dependencies.`
          : "This selection cannot produce an installation plan. Choose a valid profile before continuing."}
      </p>
    </section>
  );

  if (!canContinue) {
    return (
      <div className="space-y-10">
        {header}
        {selectionControl}
        <AlertCard variant="error" title="Account guidance unavailable">
          Review the selected modules before creating accounts. No signup or authentication commands
          are shown for an invalid or empty installation.
        </AlertCard>
      </div>
    );
  }

  return (
    <div className="space-y-10">
      {header}

      {selectionControl}

      {selectedServices.length === 0 && (
        <AlertCard
          variant="info"
          title={
            selectedAgents.length > 0
              ? "Review your selected agents' sign-in options"
              : "No listed accounts needed for this selection"
          }
        >
          {selectedAgents.length > 0 ? (
            <>
              Use the agent documentation below to choose the accounts or providers you need. After
              installation, Status Check will show sign-in guidance for these selected agents.
            </>
          ) : (
            <>
              Your selected modules do not use the services listed in this step. Continue to
              pre-flight checks; you can create additional accounts later if you add tools that need
              them.
            </>
          )}
        </AlertCard>
      )}

      {/* Service tiers. Each heading counts only accounts that belong to the
          current installation. */}
      {selectedServices.length > 0 && (
        <section>
          <h2 className={STEP_HEADING}>Create the accounts you will use</h2>
          <div className="mt-2 max-w-[62ch] space-y-3 text-muted-foreground">
            {subscriptionServices.length > 0 && (
              <p>
                Start with the agent you plan to use. Installing an agent does not require signing
                up for every service, and an existing eligible account may be sufficient. Check the
                plan each one needs before you subscribe.
              </p>
            )}
            {googleServices.length > 0 && (
              <p>
                {googleServices.length} of these {selectedServices.length} services support signing
                up with Google. Using the same Google account for all of them is quicker, and makes
                that one account worth protecting:{" "}
                <Link href="/docs/security" className={LINK}>
                  how to secure it, and what to do if it is compromised
                </Link>
                .
              </p>
            )}
          </div>
          <div className="mt-5 divide-y divide-border border-y border-border">
            {(["essential", "recommended", "optional"] as ServiceTier[]).map((tier) => (
              <TierSection
                key={tier}
                tier={tier}
                services={tieredServices[tier]}
                checkedServices={checkedServices}
                onToggleService={toggleService}
              />
            ))}
          </div>
        </section>
      )}

      {/* Compatible agents roster - generated from acfs.manifest.yaml so the
          accounts you sign up for always match the agents ACFS can install. */}
      {selectedAgents.length > 0 && (
        <DetailsSection
          summary={`Coding agents in your selection, and how each signs in (${selectedAgents.length})`}
          defaultOpen={selectedServices.length === 0}
        >
          <p className="mb-4 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
            Use these sign-in commands after installation, and create accounts only for the agents
            you intend to use.
          </p>
          <AgentRoster variant="surface" agents={selectedAgents} />
        </DetailsSection>
      )}

      {/* Beginner Guide */}
      {selectedServices.length > 0 && (
        <SimplerGuide>
          <div className="space-y-8">
            <GuideExplain term="Which accounts do I need?">
              <p>
                This page lists services for your selected tools, including their dependencies. Set
                up the accounts you expect to use; signing up can wait until after installation.
              </p>
              {essentialServices.length > 0 && (
                <p className="mt-3">
                  <strong>Start here:</strong>{" "}
                  {essentialServices.map((service) => service.name).join(" and ")}. The other listed
                  services can wait until your project needs them.
                </p>
              )}
            </GuideExplain>

            <GuideSection title="Signing up, step by step">
              <div className="space-y-5">
                <GuideStep number={1} title="Use Google when it is offered">
                  Click &quot;Sign up with Google&quot;. This is fastest, and you won&apos;t need to
                  remember extra passwords.
                </GuideStep>

                <GuideStep number={2} title="Check the box after signing up">
                  Check the box next to each account you already have or create. These are progress
                  notes; they do not change the tools you selected.
                </GuideStep>

                <GuideStep number={3} title="Start with the tools you plan to use">
                  Create accounts for your immediate work. You can return for the remaining services
                  when you need them.
                </GuideStep>

                <GuideStep number={4} title="Come back later if you like">
                  If you don&apos;t want to create accounts now, click &quot;Skip for now&quot; and
                  create them after installation.
                </GuideStep>
              </div>
            </GuideSection>

            <GuideTip>
              Open each signup link in a new tab (Cmd+click on Mac, Ctrl+click on Linux/Windows).
              That way you can create several accounts without losing your place here.
            </GuideTip>

            {selectedAgents.length > 0 && (
              <p className="text-base leading-relaxed text-muted-foreground">
                For help with agent logins, see the{" "}
                <Link href="/learn/agent-commands" className={LINK}>
                  Agent Commands lesson
                </Link>
                .
              </p>
            )}
          </div>
        </SimplerGuide>
      )}

      {/* Action buttons */}
      <div className="space-y-5">
        <p className="max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
          <strong className="text-foreground">Rather not create accounts now?</strong> Skip this
          step and do it after installation. The ACFS installer follows your selected modules;
          authenticate the tools you need when you&apos;re ready to use them.
        </p>
        <div className="flex flex-col-reverse gap-3 sm:flex-row sm:justify-end">
          <Button
            variant="outline"
            size="lg"
            onClick={handleSkip}
            disabled={isNavigating || !canContinue}
            disableMotion
          >
            Skip for now
          </Button>
          <Button
            ref={forwardCtaRef}
            data-wizard-primary-cta
            onClick={handleContinue}
            disabled={isNavigating || !canContinue}
            size="lg"
            disableMotion
          >
            {isNavigating ? "Loading…" : "Continue to pre-flight"}
          </Button>
        </div>
      </div>
    </div>
  );
}
