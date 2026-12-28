"use client";

import { AlertCircle, ArrowRight, Check, ChevronDown, Server, ShieldCheck, X } from "lucide-react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { type ReactNode, useCallback, useEffect, useRef, useState } from "react";
import { DetailsSection } from "@/components/alert-card";
import home from "@/components/home/home.module.css";
import {
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { StepPage } from "@/components/wizard/step-heading";
import { CreateVPSHeading } from "@/components/wizard/step-headings";
import styles from "@/components/wizard/wizard.module.css";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import { isValidIP } from "@/lib/inputValidation";
import {
  EXISTING_VPS,
  EXISTING_VPS_ADMIN,
  getCreateVPSChecklist,
  getExistingVPSRelease,
  getInPlaceUbuntuRelease,
  type CreateVPSChecklistItemId,
  isCreateVPSChecklistComplete,
  useCreateVPSChecklist,
  useVPSIP,
} from "@/lib/userPreferences";
import { withCurrentSearch } from "@/lib/utils";
import {
  ACFS_RECOMMENDED_MIN_RAM_GB,
  ACFS_RECOMMENDED_UBUNTU,
  CONTABO_US_FEE,
  type VPSPlan,
  VPS_PROVIDERS,
  VPS_TOP_PICK,
  VPS_UBUNTU_IMAGE_OPTIONS,
} from "@/lib/vpsProviders";
import { getCompletedSteps, markStepComplete, setCompletedSteps } from "@/lib/wizardProgress";
import { useWizardForwardNav } from "@/lib/wizardSteps";
import css from "./create-vps.module.css";

type ScreenshotSpec = {
  file: string;
  alt: string;
  caption: string;
};

// Screenshots ship with the site (research_screenshots/ is gitignored, so
// raw.githubusercontent.com URLs 404 — issue #363).
const SCREENSHOT_BASE = "/screenshots";

function screenshotUrl(file: string): string {
  return `${SCREENSHOT_BASE}/${file}`;
}

function ScreenshotFigure({ file, alt, caption }: ScreenshotSpec) {
  const src = screenshotUrl(file);
  return (
    <figure className={css.shot}>
      <a href={src} target="_blank" rel="noopener noreferrer">
        <Image
          src={src}
          alt={alt}
          width={1440}
          height={1000}
          unoptimized
          loading="lazy"
          sizes="(min-width: 640px) 40rem, 100vw"
          className="h-auto w-full"
        />
      </a>
      <figcaption>
        {caption} <span className="sr-only">(opens full size in a new tab)</span>
      </figcaption>
    </figure>
  );
}

interface ChecklistItem {
  id: string;
  label: string;
  hint?: string;
}

const CHECKLIST_ITEMS = [
  {
    id: "ubuntu",
    label: `Selected Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS`,
    hint: 'Your provider calls it the "image" or the "operating system". If there\'s only 24.04 or 22.04 LTS, take that.',
  },
  {
    id: "region",
    label: "Picked a region close to me",
    hint: "The closer the server, the faster it answers when you type.",
  },
  {
    id: "password",
    label: "Set a root password (or received one via email)",
    hint: "Save it, because you need it in the next step. OVH emails you one for the user ubuntu instead. If you're asked for SSH keys, skip that part.",
  },
  {
    id: "created",
    label: "Created the VPS and waited for it to start",
    hint: "That usually takes a few minutes.",
  },
] as const satisfies readonly (ChecklistItem & { id: CreateVPSChecklistItemId })[];

const EXISTING_CHECKLIST_ITEMS = [
  { id: EXISTING_VPS_ADMIN, label: "I can sign in to this server with root or sudo access" },
] as const satisfies readonly ChecklistItem[];

interface CheckRowProps extends ChecklistItem {
  checked: boolean;
  onChange: (checked: boolean) => void;
}

function CheckRow({ id, label, hint, checked, onChange }: CheckRowProps) {
  return (
    <label className={css.check}>
      <Checkbox
        checked={checked}
        onCheckedChange={(next) => onChange(next === true)}
        aria-labelledby={`check-${id}`}
        aria-describedby={hint ? `check-${id}-hint` : undefined}
      />
      <span>
        <strong id={`check-${id}`}>{label}</strong>
        {hint && <small id={`check-${id}-hint`}>{hint}</small>}
      </span>
    </label>
  );
}

const REGIONS = [
  { where: "US West Coast", pick: "US-West, Los Angeles or Seattle" },
  { where: "US East Coast", pick: "US-East, Virginia or New York" },
  { where: "Europe", pick: "Germany, France or Finland" },
  { where: "Asia-Pacific", pick: "Singapore, Sydney or Tokyo" },
];

// Plan names, specs, and prices come from VPS_PROVIDERS so these steps cannot
// drift from the data table.
const CONTABO = VPS_PROVIDERS.find((provider) => provider.id === "contabo") ?? VPS_TOP_PICK;
const OVH = VPS_PROVIDERS.find((provider) => provider.id === "ovh") ?? VPS_TOP_PICK;

function plan({ name, ramGB, priceUSD }: VPSPlan): string {
  return `${name} (${ramGB} GB of RAM, about $${priceUSD} a month)`;
}

const PROVIDER_GUIDES: { name: string; steps: ReactNode[]; screenshot?: ScreenshotSpec }[] = [
  {
    name: "Contabo",
    steps: [
      <>
        Go to contabo.com/en-us/vps, pick {plan(CONTABO.recommended)} or {plan(CONTABO.budget)}, and click
        &quot;Get Started&quot;.
      </>,
      <>
        Set the term length to 1 month. Contabo selects {CONTABO.recommended.commitmentMonths} months for you,
        and then all of them are due at checkout.
      </>,
      <>Pick the region closest to you. {CONTABO_US_FEE}</>,
      <>Under &quot;Image&quot;, pick Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS.</>,
      <>
        Leave the add-ons at their free defaults: no private networking, unlimited traffic, one IPv4 address,
        no object storage, an unmanaged server and no monitoring.
      </>,
      <>
        Under &quot;Login &amp; password for your server&quot;, keep the user name root, type a strong root
        password, and save it.
      </>,
      <>Check out. The server is ready within minutes, or now and then after an hour.</>,
      <>Go to &quot;Your services&quot;, then &quot;VPS control&quot;. Your IP address is there.</>,
    ],
    screenshot: {
      file: "contabo_us_04_order_form.png",
      alt: "Contabo's order form: 1 Month is selected as the term length, and the summary at the bottom shows the amount due today",
      caption: `Contabo's order form with 1 month selected. "Due Today" at the bottom is then the price of one month.`,
    },
  },
  {
    name: "OVH",
    steps: [
      <>
        Click &quot;Configure&quot; on {plan(OVH.recommended)}. It&apos;s the largest VPS that OVH sells, and
        it&apos;s still below the {ACFS_RECOMMENDED_MIN_RAM_GB} GB I recommend. If you want 48 to 64 GB, or if
        this plan is gray because it&apos;s sold out, use Contabo.
      </>,
      <>Under &quot;Image&quot;, pick Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS.</>,
      <>Pick the data center closest to you: US-East, US-West or EU.</>,
      <>If you&apos;re asked how you want to sign in, choose &quot;Password&quot;, and skip the SSH key for now.</>,
      <>Complete the order. OVH usually starts the server right away.</>,
      <>
        Wait for the email about your new server. OVH doesn&apos;t let you in as root, so the email names the user{" "}
        <code>ubuntu</code> and links to a temporary password. Keep both for the next step.
      </>,
      <>Copy the IP address from that email or from your control panel.</>,
    ],
  },
];

/** What to know while you order: where the server should be, and each provider's own pages. */
function OrderingHelp() {
  return (
    <div>
      <DetailsSection summary="Which region is close to me?">
        <dl className={styles.facts}>
          {REGIONS.map(({ where, pick }) => (
            <div key={where}>
              <dt>{where}</dt>
              <dd>{pick}</dd>
            </div>
          ))}
        </dl>
        <p className={`${styles.text} mt-5`}>
          Not sure? Pick any of them. They all work, and the difference is small.
        </p>
      </DetailsSection>
      {PROVIDER_GUIDES.map(({ name, steps, screenshot }) => (
        <DetailsSection key={name} summary={`${name}, step by step`}>
          <ol className={`${styles.text} list-decimal space-y-2.5 pl-6`}>
            {steps.map((step, i) => (
              <li key={i} className="pl-1">
                {step}
              </li>
            ))}
          </ol>
          {screenshot && <ScreenshotFigure {...screenshot} />}
        </DetailsSection>
      ))}
    </div>
  );
}

function CreateGuide() {
  return (
    <SimplerGuide>
      <GuideExplain term="an IP address">
        <p>
          It&apos;s like a phone number for computers. Yours needs the server&apos;s number to connect to it.
        </p>
        <p className="mt-3">
          Most look like <code>203.0.113.42</code>, four numbers with dots between them. That&apos;s IPv4. Newer
          ones look like <code>2001:db8::7</code>, with colons. That&apos;s IPv6, and it works too.
        </p>
      </GuideExplain>

      <GuideTip>
        <strong>Why a password first?</strong> Adding an SSH key on a provider&apos;s website is confusing and
        easy to get wrong. So you connect once with a password, and the installer sets up your key the right
        way. After that you don&apos;t need the password any more.
      </GuideTip>

      <GuideSection title="Create the server, click by click">
        <div className="space-y-6">
          <GuideStep number={1} title="Sign in to your provider">
            Go to the website of OVH or Contabo, wherever you made your account, and sign in with the email and
            password you chose there.
          </GuideStep>
          <GuideStep number={2} title="Find the button that creates a server">
            <ul className="list-disc space-y-1.5 pl-5">
              <li>
                <strong>OVH:</strong> click &quot;Configure&quot; under the plan you want.
              </li>
              <li>
                <strong>Contabo:</strong> go to &quot;Your services&quot; and click the VPS you ordered.
              </li>
            </ul>
          </GuideStep>
          <GuideStep number={3} title="Pick a data center near you">
            You&apos;ll type to this server all day, so a close one feels better. The list of regions above says
            which to take.
          </GuideStep>
          <GuideStep number={4} title="Pick Ubuntu">
            <p>
              Look for a list of &quot;images&quot; or &quot;operating systems&quot;, and take{" "}
              <strong>Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS</strong>.
            </p>
            <p className="mt-3">
              If there&apos;s only 24.04 or 22.04 LTS, that works too. My install command then upgrades it for
              you (that&apos;s the <code>--target-ubuntu={ACFS_RECOMMENDED_UBUNTU}</code> in it), which adds 30 to
              60 minutes and a restart for each release in between. Don&apos;t take one without LTS, like 25.10:
              those no longer get security updates.
            </p>
          </GuideStep>
          <GuideStep number={5} title="Set a root password">
            <p>
              Look for &quot;Authentication&quot; or &quot;Password&quot;, and choose <strong>Password</strong>.
              If you&apos;re asked for a user name, keep <strong>root</strong>. If you&apos;re asked about SSH
              keys, skip that part.
            </p>
            <p className="mt-3">
              Make it a strong one and save it. Some providers email you a password instead, and that&apos;s fine
              too. OVH does, for the user <code>ubuntu</code>.
            </p>
          </GuideStep>
          <GuideStep number={6} title="Pick the size">
            <ul className="list-disc space-y-1.5 pl-5">
              <li>12 to 16 vCPU (virtual CPUs)</li>
              <li>48 to 64 GB of RAM</li>
              <li>250 GB of NVMe storage or more</li>
            </ul>
            <p className="mt-3">
              I&apos;d take 64 GB, for about ${VPS_TOP_PICK.recommended.priceUSD} a month. Each agent uses about
              2 GB, and you&apos;ll want to run ten or more. If you pay $400 a month or more for AI subscriptions,
              don&apos;t slow them down with too little memory.
            </p>
          </GuideStep>
          <GuideStep number={7} title="Create it, and wait">
            Click &quot;Create&quot;, &quot;Deploy&quot; or &quot;Order&quot;. Your VPS takes 1 to 5 minutes to
            start. When it&apos;s ready you&apos;ll see something like &quot;Running&quot;, or a green light.
          </GuideStep>
          <GuideStep number={8} title="Copy the IP address">
            It&apos;s on the server&apos;s main page, or under &quot;Network&quot; or &quot;IP Addresses&quot;. Copy
            it exactly as it is, with no spaces around it, and paste it into the big field above.
          </GuideStep>
        </div>
      </GuideSection>
    </SimplerGuide>
  );
}

export default function CreateVPSPage() {
  const router = useRouter();
  const [storedIP, setStoredIP] = useVPSIP();
  const [storedChecklist, setStoredChecklist] = useCreateVPSChecklist();
  const [isNavigating, setIsNavigating] = useState(false);
  const existingServer = storedChecklist.includes(EXISTING_VPS);
  const checklistItems: readonly ChecklistItem[] = existingServer ? EXISTING_CHECKLIST_ITEMS : CHECKLIST_ITEMS;
  const checkedItems = new Set(storedChecklist);
  const release = getExistingVPSRelease(storedChecklist);
  const inPlaceRelease = getInPlaceUbuntuRelease(storedChecklist);
  const allChecked = isCreateVPSChecklistComplete(storedChecklist);
  const doneCount =
    checklistItems.filter((item) => checkedItems.has(item.id)).length + (existingServer && release ? 1 : 0);
  const totalCount = checklistItems.length + (existingServer ? 1 : 0);

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "create_vps",
    stepNumber: 5,
    stepTitle: "Create VPS Instance",
  });

  // Store markComplete in a ref for use in submitForm
  const markCompleteRef = useRef(markComplete);
  useEffect(() => {
    markCompleteRef.current = markComplete;
  }, [markComplete]);

  // Until the visitor types, the field shows the saved address, which arrives
  // after hydration. An error is only looked for when they leave the field (not
  // on every keystroke), and is hidden as soon as the address is valid again.
  const [typedIP, setTypedIP] = useState<string | null>(null);
  const [leftInvalid, setLeftInvalid] = useState(false);
  const ipAddress = typedIP ?? storedIP ?? "";
  const isValid = isValidIP(ipAddress);
  const showError = leftInvalid && !isValid;
  const canSubmit = allChecked && isValid && !isNavigating;

  const submitForm = useCallback(() => {
    if (!canSubmit) return;
    const normalizedIP = ipAddress.trim();
    markCompleteRef.current({ ip_entered: true });
    setStoredIP(normalizedIP);
    if (getInPlaceUbuntuRelease(storedChecklist)) {
      setCompletedSteps(getCompletedSteps().filter((step) => step < 6));
    }
    markStepComplete(5);
    setIsNavigating(true);
    router.push(withCurrentSearch("/wizard/ssh-connect"));
  }, [canSubmit, ipAddress, router, setStoredIP, storedChecklist]);

  // The mobile dock's "Next" submits this form, with the same gate as the
  // inline "Continue to SSH" button (checklist complete + valid IP).
  const forwardCtaRef = useWizardForwardNav({
    onContinue: submitForm,
    disabled: !canSubmit,
    loading: isNavigating,
    label: "Continue to SSH",
  });

  // Both handlers start from the saved checklist, not this render's copy: the
  // query re-renders on a later task, so a second input that arrives first
  // (ticking admin access, then picking the release) would otherwise drop the
  // first one.
  const handleCheckItem = (itemId: string, checked: boolean) => {
    const next = getCreateVPSChecklist().filter((id) => id !== itemId);
    if (checked) next.push(itemId);
    setStoredChecklist(next);
  };

  const setExistingRelease = (version: string) => {
    setStoredChecklist([
      EXISTING_VPS,
      ...(getCreateVPSChecklist().includes(EXISTING_VPS_ADMIN) ? [EXISTING_VPS_ADMIN] : []),
      ...VPS_UBUNTU_IMAGE_OPTIONS.filter((option) => option === version),
    ]);
  };

  const upgradeId = `upgrade-${release}-to-${ACFS_RECOMMENDED_UBUNTU}`;

  return (
    <StepPage heading={<CreateVPSHeading existingServer={existingServer} />}>
      <form
        onSubmit={(e) => {
          e.preventDefault();
          e.stopPropagation();
          submitForm();
        }}
        className="space-y-10"
      >
        <section className={styles.section}>
          <h2>
            <b>1</b>
            {existingServer ? "Check what's on it" : "Order it like this"}
          </h2>
          {existingServer ? (
            <p>
              This needs to be a development server that you administer yourself, with one of the Ubuntu releases
              in the list.
            </p>
          ) : (
            <p>
              Four things matter. Tick each one off when it&apos;s done, and leave everything else the way your
              provider set it.
            </p>
          )}

          <div
            className={css.checks}
            data-create-vps-checklist
            data-done={allChecked || undefined}
            // Focus target for the step-validation hook (focusSelector); a plain
            // <div> is not focusable without tabIndex.
            tabIndex={-1}
          >
            <p className={css.progress} data-done={allChecked || undefined}>
              <span aria-hidden="true">
                {Array.from({ length: totalCount }, (_, i) => (
                  <i key={i} data-on={i < doneCount || undefined} />
                ))}
              </span>
              {doneCount} of {totalCount}
            </p>
            {existingServer && (
              <div className="space-y-3 pb-6">
                <label htmlFor="existing-vps-release" className="block text-lg font-semibold text-white">
                  Which Ubuntu LTS release is running on this server?
                </label>
                <div className={css.pick}>
                  <select
                    id="existing-vps-release"
                    value={release ?? ""}
                    onChange={(event) => setExistingRelease(event.target.value)}
                    data-picked={release ? "" : undefined}
                  >
                    <option value="">Select the installed release</option>
                    {VPS_UBUNTU_IMAGE_OPTIONS.map((version) => (
                      <option key={version} value={version}>
                        Ubuntu {version} LTS
                      </option>
                    ))}
                  </select>
                  <ChevronDown aria-hidden="true" />
                </div>
                <p className={styles.text}>
                  Not sure? Run <code>cat /etc/os-release</code> on the VPS.
                </p>
              </div>
            )}
            {existingServer && release && release !== ACFS_RECOMMENDED_UBUNTU && (
              <CheckRow
                id={upgradeId}
                label={`Upgrade this server to Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS during guided installation`}
                hint="Only tick this if you have backed up your data and can allow downtime for reboots."
                checked={!inPlaceRelease}
                onChange={(checked) => handleCheckItem(upgradeId, checked)}
              />
            )}
            {checklistItems.map((item) => (
              <CheckRow
                key={item.id}
                {...item}
                checked={checkedItems.has(item.id)}
                onChange={(checked) => handleCheckItem(item.id, checked)}
              />
            ))}
          </div>

          {inPlaceRelease && (
            <p>Continue to SSH for an installation that keeps Ubuntu {inPlaceRelease} LTS.</p>
          )}
          {!existingServer && <OrderingHelp />}
        </section>

        <section className={`${styles.section} mt-16`}>
          <h2 id="vps-ip-heading">
            <b>2</b>Paste its IP address
          </h2>
          <p>You&apos;ll find it on the server&apos;s page in your provider&apos;s control panel.</p>

          <div>
            <div
              className={css.address}
              data-state={isValid ? "valid" : showError ? "invalid" : undefined}
            >
              <label htmlFor="vps-ip-input">IP address</label>
              <input
                id="vps-ip-input"
                data-vps-ip-input
                type="text"
                // "text" (not "decimal"): the validator accepts IPv6, which
                // needs ":" and hex letters the decimal keypad lacks.
                inputMode="text"
                autoComplete="off"
                autoCapitalize="none"
                spellCheck={false}
                aria-invalid={showError || undefined}
                aria-describedby={showError ? "vps-ip-error" : undefined}
                value={ipAddress}
                onChange={(e) => setTypedIP(e.target.value)}
                onBlur={() => setLeftInvalid(ipAddress !== "" && !isValid)}
                placeholder="e.g., 203.0.113.42"
                data-long={ipAddress.length > 18 || undefined}
              />
              <span className={css.orb} aria-hidden="true">
                <Server />
              </span>
              {(isValid || showError) && (
                <span key={isValid ? "valid" : "invalid"} className={css.mark} aria-hidden="true">
                  {isValid ? <Check /> : <X />}
                </span>
              )}
            </div>
            <div className="mt-3">
              {showError ? (
                <p id="vps-ip-error" role="alert" className={css.status} data-kind="invalid">
                  <AlertCircle aria-hidden="true" />
                  Please enter a valid IP address (e.g., 203.0.113.42)
                </p>
              ) : isValid ? (
                <p className={css.status} data-kind="valid">
                  <Check aria-hidden="true" />
                  Valid IP address
                </p>
              ) : (
                <p className={css.status}>Four numbers with dots between them, or an IPv6 address with colons.</p>
              )}
            </div>
          </div>

          <div className={css.status}>
            <ShieldCheck aria-hidden="true" />
            <p>
              It stays in your browser&apos;s local storage. If your browser blocks that, I only remember it in
              this tab, until you reload. The{" "}
              <a
                href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup"
                target="_blank"
                rel="noopener noreferrer"
                className={home.link}
              >
                code is open source
                <span className="sr-only"> (opens in new tab)</span>
              </a>
              , so you can check.
            </p>
          </div>
        </section>

        {!existingServer && <CreateGuide />}

        <div className="space-y-4">
          <Button
            ref={forwardCtaRef}
            data-wizard-primary-cta
            type="submit"
            disabled={!canSubmit}
            size="xl"
            className="max-sm:w-full"
          >
            {isNavigating ? "Loading..." : "Continue to SSH"}
            <ArrowRight className="size-5" />
          </Button>
          {isValid && !allChecked && (
            <p className={css.status}>
              <AlertCircle aria-hidden="true" />
              Complete the checklist above to continue
            </p>
          )}
          {allChecked && !ipAddress && (
            <p className={css.status}>
              <AlertCircle aria-hidden="true" />
              Enter your VPS IP address above to continue
            </p>
          )}
        </div>
      </form>
    </StepPage>
  );
}
