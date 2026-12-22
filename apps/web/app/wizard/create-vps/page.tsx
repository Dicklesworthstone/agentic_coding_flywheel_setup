"use client";

import { useForm, useStore } from "@tanstack/react-form";
import { AlertCircle, Check, ChevronDown } from "lucide-react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { useCallback, useEffect, useRef, useState } from "react";
import { Jargon } from "@/components/jargon";
import {
  GuideCaution,
  GuideExplain,
  GuideSection,
  GuideStep,
  GuideTip,
  SimplerGuide,
} from "@/components/simpler-guide";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Code, INLINE_LINK } from "@/components/wizard/inline";
import { STEP_HEADING, StepHeader } from "@/components/wizard/step-header";
import { useWizardAnalytics } from "@/lib/hooks/useWizardAnalytics";
import {
  type CreateVPSChecklistItemId,
  EXISTING_VPS,
  EXISTING_VPS_ADMIN,
  getCreateVPSChecklist,
  getExistingVPSRelease,
  getInPlaceUbuntuRelease,
  isCreateVPSChecklistComplete,
  isValidIP,
  useCreateVPSChecklist,
  useVPSIP,
} from "@/lib/userPreferences";
import { cn, withCurrentSearch } from "@/lib/utils";
import {
  ACFS_RECOMMENDED_MIN_RAM_GB,
  ACFS_RECOMMENDED_UBUNTU,
  describePlan,
  VPS_PROVIDERS,
  VPS_TOP_PICK,
  VPS_UBUNTU_IMAGE_OPTIONS,
} from "@/lib/vpsProviders";
import {
  getCompletedSteps,
  markStepComplete,
  setCompletedSteps,
  useWizardForwardNav,
} from "@/lib/wizardSteps";

type ScreenshotSpec = {
  file: string;
  alt: string;
  caption: string;
};

// Screenshots ship with the site (research_screenshots/ is gitignored, so
// raw.githubusercontent.com URLs 404, issue #363).
const SCREENSHOT_BASE = "/screenshots";

function screenshotUrl(file: string): string {
  return `${SCREENSHOT_BASE}/${file}`;
}

function ScreenshotFigure({ file, alt, caption }: ScreenshotSpec) {
  const src = screenshotUrl(file);
  return (
    <figure className="space-y-2">
      <a
        href={src}
        target="_blank"
        rel="noopener noreferrer"
        className="block overflow-hidden rounded-lg border border-border transition-colors hover:border-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
      >
        <Image
          src={src}
          alt={alt}
          width={1440}
          height={1000}
          unoptimized
          loading="lazy"
          sizes="(min-width: 640px) 50vw, 100vw"
          className="h-auto w-full"
        />
      </a>
      <figcaption className="text-sm text-muted-foreground">
        {caption} <span className="sr-only">(opens full size in a new tab)</span>
      </figcaption>
    </figure>
  );
}

const CHECKLIST_ITEMS = [
  { id: "ubuntu", label: `Selected Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS` },
  { id: "region", label: "Picked a region close to me" },
  { id: "password", label: "Set a root password (or received one via email)" },
  { id: "created", label: "Created the VPS and waited for it to start" },
] as const satisfies readonly { id: CreateVPSChecklistItemId; label: string }[];

const EXISTING_CHECKLIST_ITEMS = [
  { id: EXISTING_VPS_ADMIN, label: "I can sign in to this server with root or sudo access" },
] as const;

interface HelpRowProps {
  title: string;
  isExpanded: boolean;
  onToggle: () => void;
  children: React.ReactNode;
}

/** A ruled disclosure row; the parent keeps one open at a time. */
function HelpRow({ title, isExpanded, onToggle, children }: HelpRowProps) {
  return (
    <div>
      <button
        type="button"
        onClick={onToggle}
        aria-expanded={isExpanded}
        className="flex min-h-12 w-full items-center justify-between gap-4 rounded-sm py-3 text-left text-sm font-medium text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
      >
        <span className="min-w-0">{title}</span>
        <ChevronDown
          className={cn(
            "size-4 shrink-0 text-muted-foreground transition-transform duration-200",
            isExpanded && "rotate-180",
          )}
          aria-hidden="true"
        />
      </button>
      {isExpanded && (
        <div className="pb-6 pt-1 text-sm leading-relaxed text-muted-foreground">{children}</div>
      )}
    </div>
  );
}

// Plan names, specs, and prices come from VPS_PROVIDERS so these steps cannot
// drift from the data table.
const CONTABO = VPS_PROVIDERS.find((provider) => provider.id === "contabo") ?? VPS_TOP_PICK;
const OVH = VPS_PROVIDERS.find((provider) => provider.id === "ovh") ?? VPS_TOP_PICK;

const PROVIDER_GUIDES = [
  {
    name: "Contabo",
    steps: [
      `Go to contabo.com/en-us/vps and select ${describePlan(CONTABO.recommended)} or ${describePlan(CONTABO.budget)} (USD approximate; Contabo lists EUR)`,
      'Click "Configure" and select your preferred region (US recommended for best latency)',
      `Under "Image", select Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS`,
      "Leave add-ons at their free/default values unless you specifically want them: no private networking, no object storage, unmanaged server, monitoring none",
      'In "Login & password for your server", keep Username as root, enter a strong root password, and save it; you\'ll need it once',
      "Complete checkout (servers activate within minutes, occasionally up to 1 hour)",
      'Go to "Your services" > "VPS control" to find your IP address',
    ],
    screenshots: [
      {
        file: "contabo_us_03_order_page.png",
        alt: "Contabo order/configure page with region and Ubuntu image selections",
        caption: "Contabo order page. Select the region and Ubuntu image here.",
      },
    ],
  },
  {
    name: "OVH",
    steps: [
      `Click "Order" on ${describePlan(OVH.recommended)}. It is the largest VPS OVH sells, below the ${ACFS_RECOMMENDED_MIN_RAM_GB}GB ACFS target; use Contabo if you want 48-64GB`,
      `Under "Image", select Ubuntu ${ACFS_RECOMMENDED_UBUNTU} LTS`,
      "Pick the data center/region closest to you (US-East, US-West, or EU)",
      'Choose "Password" authentication (skip SSH key section for now)',
      "Set a strong root password and save it somewhere safe",
      "Complete the order (activation is usually instant)",
      "Copy the IP address from your control panel",
    ],
    screenshots: [
      {
        file: "ovh_us_03_order.png",
        alt: "OVH order/configuration flow showing OS and region selections",
        caption: "OVH order flow. Select Ubuntu and a region during configuration.",
      },
    ],
  },
];

const REGIONS = [
  { where: "USA", pick: "US-West (California) or US-East (Virginia)" },
  { where: "Europe", pick: "Germany, France, or Finland" },
  { where: "Asia-Pacific", pick: "Singapore, Sydney, or Tokyo" },
  { where: "Unsure?", pick: "Any region works fine" },
];

export default function CreateVPSPage() {
  const router = useRouter();
  const [storedIP, setStoredIP] = useVPSIP();
  const [storedChecklist, setStoredChecklist] = useCreateVPSChecklist();
  const [expandedHelp, setExpandedHelp] = useState<string | null>(null);
  const [isNavigating, setIsNavigating] = useState(false);
  const existingServer = storedChecklist.includes(EXISTING_VPS);
  const checklistItems = existingServer ? EXISTING_CHECKLIST_ITEMS : CHECKLIST_ITEMS;
  const checkedItems = new Set(storedChecklist);
  const release = getExistingVPSRelease(storedChecklist);
  const allChecked = isCreateVPSChecklistComplete(storedChecklist);
  const doneCount =
    checklistItems.filter((item) => checkedItems.has(item.id)).length +
    (existingServer && release ? 1 : 0);
  const totalCount = checklistItems.length + (existingServer ? 1 : 0);

  // Analytics tracking for this wizard step
  const { markComplete } = useWizardAnalytics({
    step: "create_vps",
    stepNumber: 5,
    stepTitle: "Create VPS Instance",
  });

  // Store markComplete in a ref for use in form's onSubmit
  const markCompleteRef = useRef(markComplete);
  useEffect(() => {
    markCompleteRef.current = markComplete;
  }, [markComplete]);

  const form = useForm({
    defaultValues: {
      ipAddress: storedIP ?? "",
    },
    onSubmit: async ({ value }) => {
      const normalizedIP = value.ipAddress.trim();
      if (!allChecked || !isValidIP(normalizedIP)) {
        return;
      }

      markCompleteRef.current({ ip_entered: true });
      setStoredIP(normalizedIP);
      if (getInPlaceUbuntuRelease(storedChecklist)) {
        setCompletedSteps(getCompletedSteps().filter((step) => step < 6));
      }
      markStepComplete(5);
      setIsNavigating(true);
      router.push(withCurrentSearch("/wizard/ssh-connect"));
    },
  });

  // The mobile dock's "Next" submits this form, with the same gate as the
  // inline "Continue to SSH" button (checklist complete + valid IP).
  const ipAddress = useStore(form.store, (state) => state.values.ipAddress);
  const submitForm = useCallback(() => {
    void form.handleSubmit();
  }, [form]);
  const forwardCtaRef = useWizardForwardNav({
    onContinue: submitForm,
    disabled: !allChecked || !isValidIP(ipAddress.trim()) || isNavigating,
    loading: isNavigating,
    label: "Continue to SSH",
  });

  // Track if we've synced the stored IP to avoid overwriting user edits
  const hasSyncedStoredIP = useRef(false);

  // Sync stored IP to form after hydration (storedIP is null during SSR)
  useEffect(() => {
    if (storedIP && !hasSyncedStoredIP.current && !form.state.values.ipAddress) {
      form.setFieldValue("ipAddress", storedIP);
      hasSyncedStoredIP.current = true;
    }
  }, [storedIP, form]);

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

  const toggleHelp = (id: string) => setExpandedHelp((prev) => (prev === id ? null : id));

  return (
    <div className="space-y-10">
      <StepHeader
        step={5}
        time="about 5 minutes"
        lead={
          existingServer ? (
            "Use the IP address and Linux release of the server where you plan to install ACFS."
          ) : (
            <>
              On your provider&apos;s website, create the server (your{" "}
              <Jargon term="vps">VPS</Jargon>). Come back here with its IP address.
            </>
          )
        }
      >
        {existingServer ? "Set up your existing VPS" : "Create your VPS instance"}
      </StepHeader>

      <form
        onSubmit={(e) => {
          e.preventDefault();
          e.stopPropagation();
          form.handleSubmit();
        }}
        className="space-y-10"
      >
        {/* Universal checklist */}
        <div
          data-create-vps-checklist
          // Focus target for the step-validation hook (focusSelector); a plain
          // <div> is not focusable without tabIndex.
          tabIndex={-1}
          className="rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring focus-visible:ring-offset-8 focus-visible:ring-offset-background"
        >
          <div className="flex items-baseline justify-between gap-4">
            <h2 className={STEP_HEADING}>Setup checklist</h2>
            <p
              className={cn(
                "shrink-0 text-sm font-medium",
                allChecked ? "text-green" : "text-muted-foreground",
              )}
            >
              {doneCount} of {totalCount}
            </p>
          </div>
          <p className="mt-2 text-muted-foreground">
            Check each item as you finish it. All of them unlock the next step.
          </p>

          <div className="mt-4 divide-y divide-border border-y border-border">
            {existingServer && (
              <div className="space-y-3 py-4">
                <label
                  htmlFor="existing-vps-release"
                  className="block text-sm font-medium text-foreground"
                >
                  Which Ubuntu LTS release is running on this server?
                </label>
                <select
                  id="existing-vps-release"
                  value={release ?? ""}
                  onChange={(event) => setExistingRelease(event.target.value)}
                  className="h-11 w-full rounded-lg border border-border bg-background px-3 text-base text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:w-auto sm:min-w-64 sm:text-sm"
                >
                  <option value="">Select the installed release</option>
                  {VPS_UBUNTU_IMAGE_OPTIONS.map((version) => (
                    <option key={version} value={version}>
                      Ubuntu {version} LTS
                    </option>
                  ))}
                </select>
                <p className="max-w-[62ch] text-sm leading-relaxed text-muted-foreground">
                  Check <Code>cat /etc/os-release</Code> on the VPS. This wizard supports the listed
                  releases on a development server you administer.
                </p>
                {release && release !== ACFS_RECOMMENDED_UBUNTU && (
                  <div className="space-y-2 text-sm">
                    <p className="text-foreground">
                      Continue to SSH for an installation that keeps Ubuntu {release} LTS.
                    </p>
                    <label className="flex min-h-11 cursor-pointer items-start gap-3 py-2 leading-relaxed text-foreground">
                      <Checkbox
                        className="mt-0.5"
                        checked={!getInPlaceUbuntuRelease(storedChecklist)}
                        onCheckedChange={(checked) =>
                          handleCheckItem(
                            `upgrade-${release}-to-${ACFS_RECOMMENDED_UBUNTU}`,
                            checked === true,
                          )
                        }
                      />
                      <span className="min-w-0">
                        Upgrade this server to Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS during guided
                        installation. I have backed up my data and can allow downtime for reboots.
                      </span>
                    </label>
                  </div>
                )}
              </div>
            )}
            {checklistItems.map((item) => (
              <label
                key={item.id}
                // At least 44px of touch target around the 20px checkbox.
                className="flex min-h-13 cursor-pointer items-center gap-3 py-3"
              >
                <Checkbox
                  checked={checkedItems.has(item.id)}
                  onCheckedChange={(checked) => handleCheckItem(item.id, checked === true)}
                />
                <span
                  className={cn(
                    "min-w-0",
                    checkedItems.has(item.id) ? "text-muted-foreground" : "text-foreground",
                  )}
                >
                  {item.label}
                </span>
              </label>
            ))}
          </div>
        </div>

        {!existingServer && (
          <section>
            <h2 className="font-mono text-base font-bold tracking-tight text-foreground">
              Need help with your provider?
            </h2>
            <div className="mt-3 divide-y divide-border border-y border-border">
              {PROVIDER_GUIDES.map((provider) => (
                <HelpRow
                  key={provider.name}
                  title={`${provider.name} specific steps`}
                  isExpanded={expandedHelp === provider.name}
                  onToggle={() => toggleHelp(provider.name)}
                >
                  <ol className="max-w-[68ch] list-decimal space-y-2 pl-5">
                    {provider.steps.map((step) => (
                      <li key={step}>{step}</li>
                    ))}
                  </ol>
                  <div className="mt-5 max-w-lg">
                    {provider.screenshots.map((shot) => (
                      <ScreenshotFigure key={shot.file} {...shot} />
                    ))}
                  </div>
                </HelpRow>
              ))}
              <HelpRow
                title="Which region should I pick?"
                isExpanded={expandedHelp === "region"}
                onToggle={() => toggleHelp("region")}
              >
                <p className="max-w-[68ch]">
                  The one closest to you. When you type, your keys reach a nearby server sooner, and
                  what the agents write appears on your screen sooner.
                </p>
                <dl className="mt-3 space-y-2">
                  {REGIONS.map(({ where, pick }) => (
                    <div key={where} className="grid grid-cols-[7rem_minmax(0,1fr)] gap-3">
                      <dt className="font-medium text-foreground">{where}</dt>
                      <dd>{pick}</dd>
                    </div>
                  ))}
                </dl>
              </HelpRow>
            </div>
          </section>
        )}

        {/* IP address */}
        <section>
          <h2 id="vps-ip-heading" className={STEP_HEADING}>
            Your VPS IP address
          </h2>
          <p className="mt-2 text-muted-foreground">
            Enter the server&apos;s IP address from your provider&apos;s control panel.
          </p>

          <form.Field
            name="ipAddress"
            validators={{
              // Errors surface on blur/submit only (not on every keystroke);
              // the live "Valid IP address" hint is derived from the value.
              onBlur: ({ value }) => {
                if (!value) return undefined;
                if (!isValidIP(value)) {
                  return "Please enter a valid IP address (e.g., 203.0.113.42)";
                }
                return undefined;
              },
              onSubmit: ({ value }) => {
                if (!value) {
                  return "Please enter your VPS IP address";
                }
                if (!isValidIP(value)) {
                  return "Please enter a valid IP address";
                }
                return undefined;
              },
            }}
          >
            {(field) => {
              const isValid = isValidIP(field.state.value);
              // Errors come from the blur/submit validators. Once the value is
              // valid again the stale message is hidden immediately (without
              // waiting for the next blur) so the field never shows "invalid"
              // and "Valid IP address" at the same time.
              const showError = field.state.meta.errors.length > 0 && !isValid;

              return (
                <div className="mt-4 space-y-2">
                  <label
                    htmlFor="vps-ip-input"
                    className="block text-sm font-medium text-foreground"
                  >
                    IP address
                  </label>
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
                    value={field.state.value}
                    onChange={(e) => field.handleChange(e.target.value)}
                    onBlur={field.handleBlur}
                    placeholder="e.g., 203.0.113.42"
                    className={cn(
                      "h-13 w-full rounded-lg border bg-card px-4 font-mono text-base text-foreground transition-colors placeholder:text-muted-foreground focus-visible:outline-hidden focus-visible:ring-2 sm:max-w-md",
                      showError
                        ? "border-destructive focus-visible:ring-destructive"
                        : "border-input focus-visible:border-primary focus-visible:ring-ring",
                    )}
                  />
                  {showError && (
                    <p
                      id="vps-ip-error"
                      role="alert"
                      className="flex items-start gap-1.5 text-sm text-destructive"
                    >
                      <AlertCircle className="mt-0.5 size-4 shrink-0" aria-hidden="true" />
                      {field.state.meta.errors[0]}
                    </p>
                  )}
                  {isValid && (
                    <p className="flex items-center gap-1.5 text-sm text-green">
                      <Check className="size-4 shrink-0" aria-hidden="true" />
                      Valid IP address
                    </p>
                  )}

                  {/* What is still missing before Continue unlocks */}
                  {isValid && !allChecked && (
                    <p className="text-sm text-foreground">
                      Complete the checklist above to continue.
                    </p>
                  )}
                  {allChecked && !field.state.value && (
                    <p className="text-sm text-foreground">
                      The checklist is done. Enter the IP address to continue.
                    </p>
                  )}
                </div>
              );
            }}
          </form.Field>

          <p className="mt-4 max-w-[68ch] text-sm leading-relaxed text-muted-foreground">
            This address is stored in your browser&apos;s local storage and stays on your device. If
            browser storage is blocked, the wizard keeps it in memory for this tab only, and
            you&apos;ll be asked again after a reload. The{" "}
            <a
              href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup"
              target="_blank"
              rel="noopener noreferrer"
              className={INLINE_LINK}
            >
              entire codebase is open source
              <span className="sr-only"> (opens in new tab)</span>
            </a>
            , so you can verify this yourself.
          </p>
        </section>

        {/* Beginner Guide */}
        {!existingServer && (
          <SimplerGuide>
            <div className="space-y-8">
              <GuideExplain term="an IP address">
                An IP address is like a phone number for computers. It&apos;s a series of numbers
                (like 203.0.113.42) that identifies your VPS on the internet. You&apos;ll need it to
                connect to your VPS from your computer, the way you need someone&apos;s phone number
                to call them.
              </GuideExplain>

              <GuideExplain term="Why a password first, and not my SSH key?">
                Adding SSH keys on the provider&apos;s website is confusing and easy to get wrong.
                Instead, you connect once with a password, and the installer then sets up your SSH
                key the right way.
              </GuideExplain>

              <GuideSection title="Create the VPS, step by step">
                <div className="space-y-5">
                  <GuideStep number={1} title="Log into your VPS provider">
                    Go to the website where you created your account (OVH or Contabo) and sign in
                    with the email and password you created earlier.
                  </GuideStep>

                  <GuideStep number={2} title="Find the 'Create Server' or 'Add VPS' button">
                    Look for a button that says something like:
                    <ul className="mt-2 list-disc space-y-1 pl-5">
                      <li>
                        <strong>OVH:</strong> click &quot;Create an instance&quot; or
                        &quot;Order&quot;
                      </li>
                      <li>
                        <strong>Contabo:</strong> go to &quot;Your services&quot; and click the VPS
                        you ordered
                      </li>
                    </ul>
                  </GuideStep>

                  <GuideStep number={3} title="Choose your server location">
                    Pick a data center close to you. The closer the server, the sooner your typing
                    appears and the agents&apos; replies come back.
                    <ul className="mt-2 list-disc space-y-1 pl-5">
                      <li>
                        <strong>USA West Coast:</strong> US-West, Los Angeles, or Seattle
                      </li>
                      <li>
                        <strong>USA East Coast:</strong> US-East, Virginia, or New York
                      </li>
                      <li>
                        <strong>Europe:</strong> Germany (Nuremberg/Frankfurt), France, or Finland
                      </li>
                      <li>
                        <strong>Asia-Pacific:</strong> Singapore, Sydney, or Tokyo
                      </li>
                      <li>
                        <strong>If unsure:</strong> pick any. They all work, and the difference is
                        small.
                      </li>
                    </ul>
                  </GuideStep>

                  <GuideStep number={4} title="Select Ubuntu as the operating system">
                    <p>
                      You&apos;ll see a list of &quot;images&quot; or &quot;operating systems&quot;.
                      Look for <strong>Ubuntu {ACFS_RECOMMENDED_UBUNTU} LTS</strong>.
                    </p>
                    <p className="mt-2">
                      If your provider or region only offers Ubuntu 24.04 or 22.04 LTS, that works
                      too: ACFS never upgrades those releases unless asked, and this wizard&apos;s
                      install command asks (it passes{" "}
                      <Code>--target-ubuntu={ACFS_RECOMMENDED_UBUNTU}</Code>, adding 30–60 minutes
                      and a reboot per hop). Avoid non-LTS images such as 25.10, which no longer get
                      security updates.
                    </p>
                  </GuideStep>

                  <GuideStep number={5} title="Set a root password">
                    Look for a section called &quot;Authentication&quot; or &quot;Password&quot;.
                    <ul className="mt-2 list-disc space-y-1 pl-5">
                      <li>
                        If asked about SSH keys, <strong>skip that section</strong>
                      </li>
                      <li>Choose &quot;Password&quot; authentication</li>
                      <li>
                        If the provider asks for a username, keep it as <strong>root</strong>
                      </li>
                      <li>Set a strong root password</li>
                      <li>
                        <strong>Save this password.</strong> You&apos;ll need it once to connect
                      </li>
                    </ul>
                    <p className="mt-2">
                      Some providers email you a password instead. That&apos;s fine too.
                    </p>
                    <p className="mt-2">
                      <strong>Contabo add-ons:</strong> in the &quot;Additional Features&quot;
                      section, the default/free options are fine: no private networking, unlimited
                      traffic, one IPv4 address, no object storage, unmanaged server, and monitoring
                      none.
                    </p>
                  </GuideStep>

                  <GuideStep number={6} title="Choose your plan size">
                    Look for a plan with:
                    <ul className="mt-2 list-disc space-y-1 pl-5">
                      <li>12-16 vCPU (virtual CPUs)</li>
                      <li>48-64 GB RAM (each AI agent uses ~2GB, and you want to run 10+)</li>
                      <li>250GB+ NVMe storage</li>
                      <li>Cost: ~${VPS_TOP_PICK.recommended.priceUSD}/month for 64GB</li>
                    </ul>
                    <p className="mt-2">
                      64GB is strongly recommended. You&apos;re spending $400+/month on AI
                      subscriptions, so don&apos;t hold them back with too little RAM.
                    </p>
                  </GuideStep>

                  <GuideStep number={7} title="Create and wait">
                    Click the &quot;Create&quot;, &quot;Deploy&quot;, or &quot;Order&quot; button.
                    Your VPS will take 1-5 minutes to start up. You&apos;ll see a status like
                    &quot;Running&quot; or a green indicator when it&apos;s ready.
                  </GuideStep>

                  <GuideStep number={8} title="Find and copy the IP address">
                    <p>
                      Once your VPS is running, look for its IP address on the main server overview
                      page, or in a &quot;Network&quot; or &quot;IP Addresses&quot; section. It looks
                      like <Code>203.0.113.42</Code>.
                    </p>
                    <p className="mt-2">
                      Copy it and paste it in the &quot;IP address&quot; box above.
                    </p>
                  </GuideStep>
                </div>
              </GuideSection>

              <GuideTip>
                Your address will be either IPv4 like <Code>203.0.113.42</Code> (four numbers
                separated by periods) or IPv6 like <Code>2001:db8::7</Code> (groups separated by
                colons). Copy it exactly as your provider shows it, with no spaces or extra
                characters.
              </GuideTip>

              <GuideCaution>
                <strong>Save your password.</strong> You&apos;ll need it once to connect for the
                first time. After that, the installer will set up SSH key access so you won&apos;t
                need the password anymore.
              </GuideCaution>
            </div>
          </SimplerGuide>
        )}

        {/* Continue button */}
        <div className="flex justify-end">
          <Button
            ref={forwardCtaRef}
            data-wizard-primary-cta
            type="submit"
            disabled={!allChecked || !isValidIP(ipAddress) || isNavigating}
            size="lg"
            className="w-full sm:w-auto"
            disableMotion
          >
            {isNavigating ? "Loading…" : "Continue to SSH"}
          </Button>
        </div>
      </form>
    </div>
  );
}
