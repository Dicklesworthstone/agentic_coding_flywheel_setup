"use client";

import { ArrowRight, ArrowUpRight, ChevronDown, DollarSign } from "lucide-react";
import { useRouter } from "next/navigation";
import { useCallback, useMemo, useState } from "react";
import { AgentRoster } from "@/components/agent-roster";
import { AlertCard, DetailsSection } from "@/components/alert-card";
import home from "@/components/home/home.module.css";
import { PageLink as Link } from "@/components/page-link";
import { GuideSection, GuideStep, SimplerGuide } from "@/components/simpler-guide";
import { TrackedLink } from "@/components/tracked-link";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { StepPage } from "@/components/wizard/step-heading";
import { AccountsHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { manifestSelectionProfiles } from "@/lib/generated/manifest-modules";
import { manifestAgents } from "@/lib/generated/manifest-web-index";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { resolveModuleSelection } from "@/lib/moduleSelection";
import {
  getSelectedAuthServices,
  type Service,
  type ServiceTier,
} from "@/lib/services";
import { useCheckedServices, useModuleProfile, useModuleSelection } from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import { useWizardInstallation } from "@/lib/wizardInstallation";
import { markStepComplete } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";
import accounts from "./accounts.module.css";

const TIER_META: Record<ServiceTier, { title: string; description: string }> = {
  essential: {
    title: "Essential: start here",
    description: "The core ones for the tools you picked.",
  },
  recommended: {
    title: "Recommended, after your first project",
    description: "More AI agents, when you want extra coverage.",
  },
  optional: {
    title: "Optional, when you need them",
    description: "Things like remote access, deployment and databases.",
  },
};

function sortByOrder(a: Service, b: Service) {
  return a.sortOrder - b.sortOrder;
}

interface ServiceCardProps {
  service: Service;
  isChecked: boolean;
  onToggle: () => void;
}

function getSignupCheckboxLabel(service: Service): string {
  return service.tier === "essential" ? "Signed up" : "Optional signup";
}

function ServiceCard({ service, isChecked, onToggle }: ServiceCardProps) {
  const checkboxId = `service-${service.id}`;

  return (
    <li className={accounts.account}>
      {/* The whole row is the label, so that all of it ticks the box. */}
      <label htmlFor={checkboxId} className={accounts.tick}>
        <Checkbox id={checkboxId} checked={isChecked} onCheckedChange={onToggle} />
        <span>
          <strong>{service.name}</strong>
          <small>by {service.provider}</small>
        </span>
        <span className="sr-only">{getSignupCheckboxLabel(service)}</span>
        {isChecked && <em aria-hidden="true">Signed up</em>}
      </label>
      <div className={accounts.about}>
        <p>{service.whyNeeded}</p>
        {service.requiresSubscription && (
          <p className={accounts.price}>
            <DollarSign aria-hidden="true" />
            <span>{service.subscriptionNote ?? "Paid plan required"}</span>
          </p>
        )}
        <div className={accounts.links}>
          {service.supportsGoogleSso && (
            <TrackedLink
              href={service.googleSsoUrl || service.signupUrl}
              trackingId={`service-google-sso-${service.id}`}
            >
              Sign up with Google
              <ArrowUpRight aria-hidden="true" />
            </TrackedLink>
          )}
          <TrackedLink href={service.signupUrl} trackingId={`service-signup-${service.id}`}>
            {service.supportsGoogleSso ? "Other signup options" : "Sign up"}
            <ArrowUpRight aria-hidden="true" />
          </TrackedLink>
          <TrackedLink href={service.docsUrl} trackingId={`service-docs-${service.id}`}>
            Docs
            <ArrowUpRight aria-hidden="true" />
          </TrackedLink>
        </div>
        {service.postInstallCommand && (
          <p>
            After install: <code>{service.postInstallCommand}</code>
          </p>
        )}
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
  const [isOpen, setIsOpen] = useState(false);
  const checkedCount = services.filter((service) => checkedServices.has(service.id)).length;
  const meta = TIER_META[tier];

  if (services.length === 0) return null;

  const isDone = checkedCount === services.length;
  const list = (
    <ul>
      {services.map((service) => (
        <ServiceCard
          key={service.id}
          service={service}
          isChecked={checkedServices.has(service.id)}
          onToggle={() => onToggleService(service.id)}
        />
      ))}
    </ul>
  );

  if (tier === "essential") {
    return (
      <div className={accounts.first}>
        <header>
          <div>
            <h3>{meta.title}</h3>
            <p>{meta.description}</p>
          </div>
          <p className={accounts.count} data-done={isDone || undefined}>
            <span aria-hidden="true">
              {services.map((service, index) => (
                <i key={service.id} data-on={index < checkedCount || undefined} />
              ))}
            </span>
            {checkedCount} of {services.length}
          </p>
        </header>
        {list}
      </div>
    );
  }

  return (
    <div className={accounts.more}>
      <h3>
        <button type="button" onClick={() => setIsOpen((prev) => !prev)} aria-expanded={isOpen}>
          <span>
            {meta.title}
            <small>{meta.description}</small>
          </span>
          <em data-on={isDone || undefined}>
            {checkedCount}/{services.length}
          </em>
          <ChevronDown aria-hidden="true" />
        </button>
      </h3>
      {isOpen && list}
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
  const googleServices = selectedServices.filter((service) => service.supportsGoogleSso);
  const selectedCheckedIds = useMemo(
    () => selectedServices.filter((service) => checkedServices.has(service.id))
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
    label: "Continue to pre-flight check",
  });

  const tieredServices: Record<ServiceTier, Service[]> = {
    essential: selectedServices.filter((service) => service.tier === "essential").sort(sortByOrder),
    recommended: selectedServices.filter((service) => service.tier === "recommended").sort(sortByOrder),
    optional: selectedServices.filter((service) => service.tier === "optional").sort(sortByOrder),
  };
  const otherTiers = (["recommended", "optional"] as const).filter((tier) => tieredServices[tier].length > 0);

  if (!ready) {
    return (
      <p role="status" className="py-8 text-lg text-muted-foreground">
        Loading your selected setup before showing account guidance...
      </p>
    );
  }

  const selectionControl = (
    <section aria-labelledby="accounts-selection-heading" className={styles.section}>
      <h2 id="accounts-selection-heading">
        <b>1</b>Pick what gets installed
      </h2>
      {reviewedInstallation ? (
        <p role="status">
          Using the reviewed team profile <strong>{reviewedInstallation.displayName}</strong>. These accounts
          follow its exact module selection. To change it, discard the reviewed installation above first.
        </p>
      ) : (
        <>
          <p>The accounts you need depend on it, and the installer uses the same choice later on.</p>
          <div>
            <label htmlFor="accounts-profile" className="mb-2 block font-semibold">
              Installation profile
            </label>
            <div className={accounts.pick}>
              <select
                id="accounts-profile"
                value={moduleProfile}
                onChange={(event) => {
                  const profile = manifestSelectionProfiles.find(
                    (item) => item.id === event.target.value && !item.mode,
                  );
                  if (profile) setModuleProfile(profile.id);
                }}
              >
                {manifestSelectionProfiles.filter((profile) => !profile.mode).map((profile) => (
                  <option key={profile.id} value={profile.id}>{profile.label}</option>
                ))}
              </select>
              <ChevronDown aria-hidden="true" />
            </div>
          </div>
        </>
      )}
      <p role="status">
        {canContinue
          ? `${modulePlan.selectedCount} modules selected, including dependencies.`
          : "This selection cannot produce an installation plan. Choose a valid profile before continuing."}
      </p>
    </section>
  );

  if (!canContinue) {
    return (
      <StepPage heading={<AccountsHeading />}>
        {selectionControl}
        <AlertCard variant="error" title="Account guidance unavailable">
          Review the selected modules before creating accounts. No signup or authentication
          commands are shown for an invalid or empty installation.
        </AlertCard>
      </StepPage>
    );
  }

  return (
    <StepPage heading={<AccountsHeading />}>
      {selectionControl}

      <section className={styles.section}>
        <h2>
          <b>2</b>Get the accounts
        </h2>
        {selectedServices.length > 0 ? (
          <>
            <p>
              Tick each one you have, or sign up for it here. The ticks are only for keeping track: they
              don&apos;t change what gets installed.
            </p>
            {googleServices.length > 0 && (
              <p>
                {googleServices.length} of these {selectedServices.length} take a Google account. It&apos;s
                quickest to use the same one for all of them, and that makes it an account worth protecting:{" "}
                <Link href="/docs/security" className={home.link}>
                  how to secure it, and what to do if it&apos;s compromised
                </Link>
                .
              </p>
            )}
            {selectedServices.some((service) => service.requiresSubscription) && (
              <AlertCard variant="warning" icon={DollarSign} title="Before you pay for a plan">
                The coding agents only work on your VPS with a paid plan or an account that has access. Check
                what you have first, because it may be enough. You don&apos;t need all of them either: start
                with the one you plan to use.
              </AlertCard>
            )}
            <TierSection
              tier="essential"
              services={tieredServices.essential}
              checkedServices={checkedServices}
              onToggleService={toggleService}
            />
            {otherTiers.length > 0 && (
              <div>
                {otherTiers.map((tier) => (
                  <TierSection
                    key={tier}
                    tier={tier}
                    services={tieredServices[tier]}
                    checkedServices={checkedServices}
                    onToggleService={toggleService}
                  />
                ))}
              </div>
            )}
          </>
        ) : (
          <AlertCard
            variant="info"
            title={selectedAgents.length > 0
              ? "Review your selected agents' sign-in options"
              : "No listed accounts needed for this selection"}
          >
            {selectedAgents.length > 0 ? (
              <>
                Pick the accounts or providers you need with the documentation of your agents, below. After
                installation, Status Check shows you how to sign in to each of them.
              </>
            ) : (
              <>
                None of the modules you selected uses an account from this step, so you can go straight on. If
                you add tools later that need one, you can create it then.
              </>
            )}
          </AlertCard>
        )}
      </section>

      {/* Compatible agents roster - generated from acfs.manifest.yaml so the
          accounts you sign up for always match the agents ACFS can install. */}
      {selectedAgents.length > 0 && (
        <section aria-labelledby="compatible-agents-heading" className={styles.section}>
          <h2 id="compatible-agents-heading">Coding agents in your selection</h2>
          <p>
            Your plan includes {selectedAgents.length} coding agent{selectedAgents.length === 1 ? "" : "s"}. After
            installation you sign in to each one you want to use, with its own command.
          </p>
          <DetailsSection summary="Show the agents and their commands" defaultOpen={selectedServices.length === 0}>
            <AgentRoster agents={selectedAgents} />
          </DetailsSection>
          <Link href="/learn/agent-commands" className={styles.choice}>
            <span>
              <strong>Need help with agent logins?</strong>
              <small>My Agent Commands lesson has sign-in tips and shortcuts.</small>
            </span>
            <ArrowRight aria-hidden="true" />
          </Link>
        </section>
      )}

      {selectedServices.length > 0 && (
        <SimplerGuide>
          <GuideSection title="Which accounts do I need?">
            {tieredServices.essential.length > 0 ? (
              <p>
                Start with <strong>{tieredServices.essential.map((service) => service.name).join(" and ")}</strong>.
                The others can wait until one of your projects needs them.
              </p>
            ) : (
              <p>Only the ones you expect to use. The others can wait until one of your projects needs them.</p>
            )}
          </GuideSection>

          <GuideSection title="How to sign up">
            <div className="space-y-6">
              <GuideStep number={1} title="Pick an account and click its button">
                If there&apos;s one that says &quot;Sign up with Google&quot;, take that. It&apos;s the fastest
                way, and there&apos;s no new password to remember.
              </GuideStep>
              <GuideStep number={2} title="Sign up in the new tab">
                The signup page opens next to this one, so you don&apos;t lose your place here.
              </GuideStep>
              <GuideStep number={3} title="Come back and tick the box">
                Do the same for the next one. If you had the account already, just tick it.
              </GuideStep>
            </div>
          </GuideSection>
        </SimplerGuide>
      )}

      <div className="space-y-6">
        <p className={styles.text}>
          <strong>Not now?</strong> That&apos;s completely fine. You can wait until installation is complete to
          sign in, and to create the accounts too.
        </p>
        <div className="flex flex-col gap-3 sm:flex-row sm:items-center">
          <Button
            ref={forwardCtaRef}
            data-wizard-primary-cta
            onClick={handleContinue}
            disabled={isNavigating || !canContinue}
            size="xl"
            className="max-sm:w-full"
            disableMotion
          >
            {isNavigating ? "Loading..." : "Continue to pre-flight check"}
            <ArrowRight className="size-5" />
          </Button>
          <Button variant="ghost" size="xl" onClick={handleSkip} disabled={isNavigating || !canContinue}>
            Skip for now
          </Button>
        </div>
      </div>
    </StepPage>
  );
}
