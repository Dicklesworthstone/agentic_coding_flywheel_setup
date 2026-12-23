import { ArrowRight, ArrowUpRight, Check } from "lucide-react";
import type { Metadata } from "next";
import Link from "next/link";
import type { CSSProperties } from "react";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Footer } from "@/components/home/story";
import story from "@/components/home/story.module.css";
import { Checklist } from "./lock";
import styles from "./security.module.css";

export const metadata: Metadata = {
  title: "Account Security",
  description:
    "You sign in to almost everything here with one Google account. Here's how to guard it, what to do for the sites that don't take it, and what to do first if somebody gets in.",
  alternates: { canonical: "/docs/security" },
};

const OPENS = [
  { name: "Your server", hex: "#19dfe8", how: "Tailscale lets you onto it." },
  { name: "Your agents", hex: "#6f9bff", how: "Claude Code, Codex and Antigravity." },
  { name: "Your sites", hex: "#b98aff", how: "Vercel puts them online." },
  { name: "Your data", hex: "#ff7acb", how: "Supabase keeps it." },
];

const MANAGERS = [
  { name: "1Password", about: "The best all-round, with good tools for developers.", href: "https://1password.com/" },
  { name: "Bitwarden", about: "The best free one, and it's open source.", href: "https://bitwarden.com/" },
  { name: "Apple Passwords", about: "Already on your Mac and iPhone, if that's all you use." },
];

const RESCUE: { title: string; text: string; link?: { text: string; href: string } }[] = [
  {
    title: "Change your Google password",
    text: "Do it from a computer or phone you trust, not the one you think they got into.",
  },
  {
    title: "Take access away from every app",
    text: "All of them, even the ones you know. You can let them back in afterwards.",
    link: { text: "Apps with access", href: "https://myaccount.google.com/permissions" },
  },
  {
    title: "See where you're signed in",
    text: "Sign out anything that isn't yours.",
    link: { text: "Your devices", href: "https://myaccount.google.com/device-activity" },
  },
  {
    title: "Sign out of everything and back in",
    text: "That means every service you use your Google account for.",
  },
  {
    title: "Turn on Advanced Protection",
    text: "It's Google's strictest setting. You sign in with a passkey or a security key, so a stolen password isn't enough.",
    link: { text: "Advanced Protection", href: "https://landing.google.com/advancedprotection/" },
  },
];

export default function SecurityDocsPage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <Checklist>
          <h1>
            <span>One login opens it all.</span> <span className={home.spectrum}>Close every other way in.</span>
          </h1>
          <p className={home.lede}>
            You sign in to almost everything here with Google, so there&apos;s one account to guard.
            It&apos;s also the one somebody else would want. Each thing you tick off closes another
            ring around it.
          </p>
        </Checklist>

        <section className={home.section} aria-labelledby="opens">
          <h2 id="opens" className={`${home.title} max-w-[60rem]`}>
            What that login <span className={home.spectrum}>gets you into.</span>
          </h2>
          <p className={home.lede}>
            This is why I do it this way. You have fewer passwords to look after, and if you&apos;re
            ever locked out of one of these, you get back in through Google.
          </p>
          <div className={styles.split}>
            <svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
              <defs>
                {OPENS.map((thing, i) => (
                  <linearGradient key={thing.name} id={`opens-${i}`} gradientUnits="userSpaceOnUse" x1="3" y1="0" x2={12.5 + i * 25} y2="100">
                    <stop offset="0" stopColor="#fff" stopOpacity="0" />
                    <stop offset="0.25" stopColor="#dfe6ff" stopOpacity="0.8" />
                    <stop offset="0.8" stopColor={thing.hex} />
                  </linearGradient>
                ))}
              </defs>
              {OPENS.map((thing, i) => {
                const x = 12.5 + i * 25;
                return <path key={thing.name} className={styles.wire} stroke={`url(#opens-${i})`} d={`M3 0C3 ${62 - i * 9} ${x} ${46 - i * 6} ${x} 100`} />;
              })}
            </svg>
            <ul>
              {OPENS.map((thing, i) => (
                <li key={thing.name} style={{ "--c": thing.hex, "--next": OPENS[i + 1]?.hex ?? thing.hex } as CSSProperties}>
                  <h3>{thing.name}</h3>
                  <p>{thing.how}</p>
                </li>
              ))}
            </ul>
          </div>
          <p className={home.lede}>
            It&apos;s also the catch. Anybody who gets into that account gets into all four, so guard
            it before you set up anything else.
          </p>
        </section>

        <section className={home.section} aria-labelledby="others">
          <div className="grid gap-10 lg:grid-cols-2 lg:gap-20">
            <div>
              <h2 id="others" className={home.title}>
                Some sites <span className={home.spectrum}>don&apos;t take Google.</span>
              </h2>
              <p className={home.lede}>GitHub and Cloudflare are two of them. For each one:</p>
              <ul className={styles.rules}>
                {[
                  "Give it a long password you don't use anywhere else.",
                  "Turn on its own 2FA.",
                  "Use an authenticator app or a security key for that, not text messages.",
                ].map((rule) => (
                  <li key={rule}>
                    <Check className="size-5" strokeWidth={3} aria-hidden="true" />
                    {rule}
                  </li>
                ))}
              </ul>
            </div>
            <div>
              <h3 className="mb-6 text-xl font-bold text-white lg:mt-3">
                A password manager makes up the passwords and remembers them
              </h3>
              <ul className={styles.managers}>
                {MANAGERS.map((manager) => (
                  <li key={manager.name}>
                    {manager.href ? (
                      <a href={manager.href} target="_blank" rel="noopener noreferrer">
                        <b>{manager.name}</b>
                        <span>{manager.about}</span>
                        <ArrowUpRight className="size-6" aria-hidden="true" />
                      </a>
                    ) : (
                      <div>
                        <b>{manager.name}</b>
                        <span>{manager.about}</span>
                      </div>
                    )}
                  </li>
                ))}
              </ul>
            </div>
          </div>
        </section>

        <section className={home.section} aria-labelledby="rescue">
          <div className="grid gap-12 lg:grid-cols-[minmax(0,5fr)_minmax(0,6fr)] lg:gap-20">
            <div className="lg:sticky lg:top-28 lg:self-start">
              <h2 id="rescue" className={home.title}>
                If somebody <span className={home.spectrum}>does get in.</span>
              </h2>
              <p className={home.lede}>
                Don&apos;t wait until you&apos;re sure. Do these five right away, in this order.
              </p>
            </div>
            <ol className={story.steps}>
              {RESCUE.map((step, i) => (
                <li key={step.title} style={{ "--c": ["#ff5f8f", "#ff7acb", "#b98aff", "#6f9bff", "#19dfe8"][i] } as CSSProperties}>
                  <span aria-hidden="true">{i + 1}</span>
                  <div>
                    <h3>{step.title}</h3>
                    <p>{step.text}</p>
                    {step.link && (
                      <a
                        href={step.link.href}
                        target="_blank"
                        rel="noopener noreferrer"
                        className={`${home.link} inline-flex min-h-11 items-center gap-1`}
                      >
                        {step.link.text}
                        <ArrowUpRight className="size-4" aria-hidden="true" />
                      </a>
                    )}
                  </div>
                </li>
              ))}
            </ol>
          </div>
        </section>

        <section className={story.finale} aria-labelledby="next">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="next" className={home.title}>
            Guarded? <span className={home.spectrum}>Now use it.</span>
          </h2>
          <p className={`${home.lede} mx-auto`}>
            This page is only about your accounts. It isn&apos;t a guide to hardening the server.
          </p>
          <div className="mt-9 flex justify-center">
            <Link href="/wizard/accounts" className={home.cta}>
              <span>
                Set up your accounts
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
