"use client";

import Link from "next/link";
import { type ReactNode, useCallback, useEffect, useState } from "react";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { cn, safeGetJSON, safeSetJSON } from "@/lib/utils";

type ChecklistItem = {
  id: string;
  label: string;
  href?: string;
};

const CHECKLIST_STORAGE_KEY = "acfs-security-checklist-v1";

const CHECKLIST_ITEMS: ChecklistItem[] = [
  {
    id: "google-2sv",
    label: "Enable Google 2‑Step Verification (use an authenticator app, not SMS).",
    href: "https://myaccount.google.com/signinoptions/two-step-verification",
  },
  {
    id: "google-recovery",
    label: "Set recovery email + recovery phone (so you can recover access).",
    href: "https://myaccount.google.com/security",
  },
  {
    id: "google-permissions",
    label: "Review and revoke unknown connected apps.",
    href: "https://myaccount.google.com/permissions",
  },
  {
    id: "password-manager",
    label: "Use a password manager for anything that isn’t Google SSO.",
  },
  {
    id: "github-2fa",
    label: "Enable GitHub 2FA (email/password services need their own 2FA).",
    href: "https://github.com/settings/security",
  },
  {
    id: "cloudflare-2fa",
    label: "Enable Cloudflare 2FA (email/password service).",
    href: "https://dash.cloudflare.com/profile/authentication",
  },
];

const CHECKLIST_IDS = new Set(CHECKLIST_ITEMS.map((item) => item.id));

const ACCOUNT_MODEL = `Your Google Account
├── Tailscale (VPS access)
├── Claude (primary coding agent)
├── ChatGPT / Codex (secondary agent)
├── Gemini (optional agent)
├── Vercel (deployments)
└── Supabase / Cloudflare (optional)`;

const inlineLink =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

function linkHost(href: string): string {
  try {
    return new URL(href).host;
  } catch {
    return href;
  }
}

function ExternalLink({
  href,
  children,
  className,
}: {
  href: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <a
      href={href}
      target="_blank"
      rel="noopener noreferrer"
      className={cn(inlineLink, className)}
    >
      {children}
    </a>
  );
}

function DocSection({
  id,
  title,
  children,
}: {
  id: string;
  title: string;
  children: ReactNode;
}) {
  return (
    <section
      id={id}
      aria-labelledby={`${id}-heading`}
      className="grid scroll-mt-16 gap-x-12 gap-y-4 border-t border-border py-10 sm:py-12 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]"
    >
      <h2
        id={`${id}-heading`}
        className="font-mono text-xl font-bold leading-snug tracking-tight lg:pr-6"
      >
        {title}
      </h2>
      <div className="min-w-0 max-w-[44rem] space-y-5 leading-relaxed text-muted-foreground">
        {children}
      </div>
    </section>
  );
}

export default function SecurityDocsPage() {
  const [checked, setChecked] = useState<Set<string>>(new Set());

  useEffect(() => {
    const saved = safeGetJSON<string[]>(CHECKLIST_STORAGE_KEY);
    if (Array.isArray(saved)) {
      // eslint-disable-next-line react-hooks/set-state-in-effect -- localStorage access must happen after mount (SSR-safe)
      setChecked(new Set(saved.filter((id) => CHECKLIST_IDS.has(id))));
    }
  }, []);

  const persist = useCallback((next: Set<string>) => {
    safeSetJSON(CHECKLIST_STORAGE_KEY, Array.from(next));
  }, []);

  const toggle = useCallback(
    (id: string) => {
      setChecked((prev) => {
        const next = new Set(prev);
        if (next.has(id)) next.delete(id);
        else next.add(id);
        persist(next);
        return next;
      });
    },
    [persist],
  );

  const reset = useCallback(() => {
    const next = new Set<string>();
    setChecked(next);
    persist(next);
  }, [persist]);

  return (
    <>
      <SiteHeader themeable />
      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 pb-10 sm:px-8 sm:pb-16">
          <PageIntro title="Account security">
            The setup signs you in to most services with one Google account, so that account is the
            one to protect. This page covers sign-ins, passwords and recovery. It is not a guide to
            hardening a VPS.
          </PageIntro>

          <DocSection id="checklist" title="Checklist">
            <ul className="divide-y divide-border border-y border-border">
              {CHECKLIST_ITEMS.map((item) => {
                const isChecked = checked.has(item.id);
                return (
                  <li key={item.id} className="flex flex-wrap items-start gap-x-6 sm:flex-nowrap">
                    {/* The whole row is the toggle target and names the checkbox.
                        The external link stays outside the label: nested
                        interactive content inside a <label> is invalid. */}
                    <label
                      htmlFor={`security-check-${item.id}`}
                      className="flex min-h-11 min-w-0 flex-1 basis-full cursor-pointer items-start gap-3 py-3 sm:basis-0"
                    >
                      <Checkbox
                        id={`security-check-${item.id}`}
                        checked={isChecked}
                        onCheckedChange={() => toggle(item.id)}
                        aria-label={item.label}
                        className="mt-0.5"
                      />
                      <span className={cn("min-w-0", !isChecked && "text-foreground")}>
                        {item.label}
                      </span>
                    </label>
                    {item.href && (
                      <ExternalLink
                        href={item.href}
                        className="inline-flex min-h-11 items-center text-sm max-sm:-mt-2 max-sm:ml-8 sm:min-h-12"
                      >
                        {linkHost(item.href)}
                      </ExternalLink>
                    )}
                  </li>
                );
              })}
            </ul>
            <div className="flex flex-wrap items-center justify-between gap-x-6 gap-y-2 text-sm">
              <p>
                {checked.size} of {CHECKLIST_ITEMS.length} done. Your progress is saved in this
                browser.
              </p>
              <Button variant="outline" size="sm" onClick={reset}>
                Reset
              </Button>
            </div>
            <p>
              If you came here from the wizard, go back to{" "}
              <Link href="/wizard/accounts" className={inlineLink}>
                Accounts
              </Link>{" "}
              once your Google account is secured.
            </p>
          </DocSection>

          <DocSection id="google-sso" title="Why I recommend Google sign-in">
            <ul className="list-disc space-y-2 pl-5">
              <li>Fewer passwords means fewer weak points.</li>
              <li>One identity across services makes setup smoother, especially for beginners.</li>
              <li>If you lose access to a service, you recover through Google.</li>
            </ul>
            <pre className="overflow-x-auto border-l border-border py-1 pl-4 font-mono text-xs leading-relaxed text-foreground sm:text-sm">
              {ACCOUNT_MODEL}
            </pre>
            <p>
              The trade-off is a{" "}
              <strong className="font-semibold text-foreground">single point of failure</strong>.
              Anyone who gets into your Google account can reach everything under it, which is why
              securing that account comes first.
            </p>
          </DocSection>

          <DocSection id="secure-google" title="Secure your Google account">
            <p>
              If you do only one thing, enable{" "}
              <ExternalLink href="https://myaccount.google.com/signinoptions/two-step-verification">
                2‑Step Verification
              </ExternalLink>{" "}
              with an authenticator app, not SMS.
            </p>
            <p>
              For stronger protection with security keys, join Google&apos;s{" "}
              <ExternalLink href="https://landing.google.com/advancedprotection/">
                Advanced Protection Program
              </ExternalLink>
              .
            </p>
          </DocSection>

          <DocSection id="without-sso" title="Services without Google sign-in">
            <p>Some services do not support it, or you may choose not to use it. For those:</p>
            <ul className="list-disc space-y-2 pl-5">
              <li>Use a strong, unique password, ideally from a password manager.</li>
              <li>Enable the service&apos;s built-in 2FA.</li>
              <li>Prefer authenticator apps or security keys over SMS.</li>
            </ul>
          </DocSection>

          <DocSection id="password-managers" title="Password managers">
            <p>A password manager generates and stores a strong, unique password per service.</p>
            <dl className="divide-y divide-border border-y border-border">
              {[
                {
                  name: "1Password",
                  href: "https://1password.com/",
                  note: "Best overall. Easy to use, with developer tools.",
                },
                {
                  name: "Bitwarden",
                  href: "https://bitwarden.com/",
                  note: "Best free option. Open source.",
                },
                {
                  name: "Apple Keychain",
                  note: "Built into macOS and iOS. Good if you already use Apple devices.",
                },
              ].map(({ name, href, note }) => (
                <div
                  key={name}
                  className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[10rem_minmax(0,1fr)]"
                >
                  <dt className="font-medium text-foreground">
                    {href ? <ExternalLink href={href}>{name}</ExternalLink> : name}
                  </dt>
                  <dd>{note}</dd>
                </div>
              ))}
            </dl>
          </DocSection>

          <DocSection id="compromised" title="If your Google account is compromised">
            <p>If you suspect that someone else has access, act immediately:</p>
            <ol className="list-decimal space-y-2 pl-5 marker:font-mono marker:text-foreground">
              <li>Change your Google password from a trusted device.</li>
              <li>
                Revoke all app permissions at{" "}
                <ExternalLink
                  href="https://myaccount.google.com/permissions"
                  className="[overflow-wrap:anywhere]"
                >
                  myaccount.google.com/permissions
                </ExternalLink>
                .
              </li>
              <li>
                Check recent activity at{" "}
                <ExternalLink
                  href="https://myaccount.google.com/device-activity"
                  className="[overflow-wrap:anywhere]"
                >
                  myaccount.google.com/device-activity
                </ExternalLink>
                .
              </li>
              <li>Log out of every service that uses Google sign-in, then sign back in.</li>
              <li>Enable Advanced Protection to prevent it happening again.</li>
            </ol>
          </DocSection>
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
