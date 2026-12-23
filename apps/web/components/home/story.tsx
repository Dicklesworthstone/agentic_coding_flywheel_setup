import { ArrowRight, Check, X } from "lucide-react";
import Image from "next/image";
import Link from "next/link";
import type { CSSProperties } from "react";
import { Jargon } from "@/components/jargon";
import { COMPLETE_GUIDE_PROMPT_COUNT } from "@/lib/complete-guide";
import { manifestModules } from "@/lib/generated/manifest-modules";
import { manifestTools } from "@/lib/generated/manifest-tools";
import {
  COMPLETE_GUIDE_EXHIBIT_COUNT,
  COMPLETE_GUIDE_OUTLINE,
  CORE_FLYWHEEL_EXHIBIT_COUNT,
  CORE_FLYWHEEL_OUTLINE,
  CORE_FLYWHEEL_PROMPT_COUNT,
  guidePartCount,
} from "@/lib/guide-outlines";
import { cn } from "@/lib/utils";
import { VPS_TOP_PICK } from "@/lib/vpsProviders";
import home from "./home.module.css";
import { Spectrum } from "./spectrum";
import styles from "./story.module.css";

const vars = (values: Record<`--${string}`, string | number>) => values as CSSProperties;

/* ------------------------------------------------------ Everything it installs */

/** Only what the plain command installs: opt-in tools would make it a false promise. */
const OPT_IN = new Set(manifestModules.filter((module) => !module.enabledByDefault).map((module) => module.id));
const INSTALLED = manifestTools.filter((tool) => !OPT_IN.has(tool.moduleId));

export function Marquee() {
  const half = Math.ceil(INSTALLED.length / 2);
  const rows = [INSTALLED.slice(0, half), INSTALLED.slice(half)];
  return (
    <div className={styles.marquee}>
      {rows.map((row, i) => (
        <div key={row[0].id} className={styles.track} data-reverse={i % 2 ? "" : undefined}>
          {/* The second copy makes the loop seamless and is hidden from readers. */}
          {[false, true].map((copy) => (
            <ul key={String(copy)} aria-hidden={copy || undefined}>
              {row.map((tool) => (
                <li key={tool.id} style={vars({ "--c": tool.color })}>
                  <i aria-hidden="true" />
                  {tool.displayName}
                </li>
              ))}
            </ul>
          ))}
        </div>
      ))}
    </div>
  );
}

/* --------------------------------------------------------------------- Guides */

function OrbitArt() {
  return (
    <svg viewBox="0 0 400 260" aria-hidden="true" className={styles.art}>
      <defs>
        <linearGradient id="orbit" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#19dfe8" />
          <stop offset="1" stopColor="#8b6bff" />
        </linearGradient>
      </defs>
      {[-60, 0, 60].map((turn, i) => (
        <g key={turn} transform={`rotate(${turn} 200 130)`}>
          <ellipse cx="200" cy="130" rx="124" ry="46" fill="none" stroke="url(#orbit)" strokeWidth="2.5" opacity="0.85" />
          <circle r="11" fill={["#a78bfa", "#ffb04a", "#34d399"][i]} className={styles.rider} style={vars({ "--i": i })} />
        </g>
      ))}
      <circle cx="200" cy="130" r="22" fill="#fff" className={styles.sun} />
    </svg>
  );
}

function WheelArt() {
  const parts = guidePartCount(COMPLETE_GUIDE_OUTLINE);
  return (
    <svg viewBox="0 0 400 260" aria-hidden="true" className={styles.art}>
      <defs>
        <linearGradient id="spoke" x1="0" y1="0" x2="1" y2="1">
          <stop offset="0" stopColor="#ff57bd" />
          <stop offset="1" stopColor="#ffb04a" />
        </linearGradient>
      </defs>
      <g className={styles.turning}>
        <circle cx="200" cy="130" r="118" fill="none" stroke="url(#spoke)" strokeWidth="3" />
        <circle cx="200" cy="130" r="82" fill="none" stroke="url(#spoke)" strokeWidth="26" strokeDasharray={`${(2 * Math.PI * 82) / parts - 7} 7`} opacity="0.9" />
        <circle cx="200" cy="130" r="48" fill="none" stroke="url(#spoke)" strokeWidth="2" strokeDasharray="2 9" strokeLinecap="round" />
      </g>
      <circle cx="200" cy="130" r="22" fill="#fff" className={styles.sun} />
    </svg>
  );
}

const GUIDES = [
  {
    href: "/core-flywheel",
    title: "The Core Flywheel",
    text: "Start here. Three tools carry most of the method: Agent Mail, beads and bv. This one explains them from scratch, then follows them through a worked example.",
    counts: [guidePartCount(CORE_FLYWHEEL_OUTLINE), CORE_FLYWHEEL_EXHIBIT_COUNT, CORE_FLYWHEEL_PROMPT_COUNT],
    from: "#19dfe8",
    to: "#8b6bff",
    art: <OrbitArt />,
  },
  {
    href: "/complete-guide",
    title: "The Agentic Coding Flywheel",
    text: "The whole method: refine a plan across several models, turn it into beads, run a coordinated swarm, then review and harden what it builds.",
    counts: [guidePartCount(COMPLETE_GUIDE_OUTLINE), COMPLETE_GUIDE_EXHIBIT_COUNT, COMPLETE_GUIDE_PROMPT_COUNT],
    from: "#ff57bd",
    to: "#ffb04a",
    art: <WheelArt />,
  },
];

export function Guides() {
  return (
    <div className="grid gap-4 lg:grid-cols-2 lg:gap-6">
      {GUIDES.map((guide) => (
        <Link key={guide.href} href={guide.href} className={styles.guide} style={vars({ "--from": guide.from, "--to": guide.to })}>
          {guide.art}
          <h3>{guide.title}</h3>
          <p>{guide.text}</p>
          <p className={styles.counts}>
            {["parts", "exhibits", "prompts"].map((label, i) => (
              <span key={label}>
                <b>{guide.counts[i]}</b> {label}
              </span>
            ))}
            <ArrowRight className="ml-auto size-6 text-white max-sm:hidden" aria-hidden="true" />
          </p>
        </Link>
      ))}
    </div>
  );
}

/* ------------------------------------------------------------------ Always on */

/** Waking hours in an ordinary day, as [start, end] on a 24-hour clock. */
const LAPTOP_HOURS = [[8.5, 12], [13, 17.5], [20, 22]] as const;

export function AlwaysOn() {
  return (
    <div className={styles.day}>
      <div>
        <p>Your laptop, on a normal day</p>
        <div className={styles.hours}>
          {LAPTOP_HOURS.map(([start, end]) => (
            <i key={start} style={{ left: `${(start / 24) * 100}%`, width: `${((end - start) / 24) * 100}%` }} />
          ))}
        </div>
      </div>
      <div>
        <p className="text-white">Your server</p>
        <div className={cn(styles.hours, styles.allDay)} />
      </div>
      <p aria-hidden="true" className={styles.axis}>
        <span>12am</span>
        <span>6am</span>
        <span>noon</span>
        <span>6pm</span>
        <span>12am</span>
      </p>
      <ul className={styles.facts}>
        <li>
          <b>2 GB</b>
          is roughly what each agent uses, before the builds and tests it starts. Ten of them want
          48 to 64 GB, more than most laptops have.
        </li>
        <li>
          <b>~${VPS_TOP_PICK.recommended.priceUSD} a month</b>
          gets you a 64 GB <Jargon term="vps">VPS</Jargon> at a flat price, if you take the{" "}
          {VPS_TOP_PICK.recommended.commitmentMonths}-month term. The big clouds charge by the hour,
          often 3 to 5 times more.
        </li>
        <li>
          <b>Overnight</b>
          is when it pays off. Queue the work before bed and read the commits over coffee.
        </li>
      </ul>
    </div>
  );
}

/* ----------------------------------------------------------------------- Cost */

const vps = VPS_TOP_PICK.recommended.priceUSD;
const COSTS = [
  { name: "Claude Max", price: "$200", amount: 200, hex: "#ffb04a", note: "Claude Code. Heavy users run two accounts for $400." },
  { name: "ChatGPT Pro", price: "$100–200", amount: 150, hex: "#34d399", note: "GPT Pro for plan reviews, plus Codex." },
  { name: "Cloud VPS", price: `~$${vps}`, amount: vps, hex: "#4d9dff", note: "64 GB of RAM on Ubuntu, enough for 10+ agents." },
];

export function Cost() {
  return (
    <div className={styles.cost}>
      {/* Low: VPS, one Claude Max, the $100 ChatGPT Pro tier.
          High: VPS, two Claude Max, the $200 tier. */}
      <p className={styles.total}>
        <Spectrum>
          ${vps + 300}–${vps + 600}
        </Spectrum>
        <small>a month, all in</small>
      </p>
      <div aria-hidden="true" className={styles.split}>
        {COSTS.map((cost) => (
          <i key={cost.name} style={{ flexGrow: cost.amount, background: cost.hex, boxShadow: `0 0 40px -4px ${cost.hex}` }} />
        ))}
      </div>
      <ul className={styles.costs}>
        {COSTS.map((cost) => (
          <li key={cost.name} style={vars({ "--c": cost.hex })}>
            <h3>{cost.name}</h3>
            <b>{cost.price}</b>
            <p>{cost.note}</p>
          </li>
        ))}
        <li style={vars({ "--c": "#ffffff" })}>
          <h3>All my tools</h3>
          <b>$0</b>
          <p>Free and open source. No hidden fees.</p>
        </li>
      </ul>
    </div>
  );
}

/* ------------------------------------------------------------------------ Fit */

const YES = [
  "You want AI writing real production code, whole features at a time",
  "Lovable and friends are too limiting for what you have in mind",
  "Around $500 a month for AI subscriptions is worth it to you",
  "You can follow step-by-step instructions, even if you've never coded",
];
const NO = [
  "You need it to cost nothing",
  "You only want occasional help with snippets",
  "You plan to do all of this from a phone",
  "You need enterprise compliance out of the box",
];

export function Fit() {
  return (
    <div className="grid gap-4 lg:grid-cols-2 lg:gap-6">
      {[
        { title: "It's for you if", items: YES, Icon: Check, hex: "#34e0a1" },
        { title: "Skip it if", items: NO, Icon: X, hex: "#ff6b81" },
      ].map(({ title, items, Icon, hex }) => (
        <div key={title} className={styles.fit} style={vars({ "--c": hex })}>
          <h3>{title}</h3>
          <ul>
            {items.map((item) => (
              <li key={item}>
                <Icon className="mt-1 size-5 shrink-0" strokeWidth={3} aria-hidden="true" />
                <span>{item}</span>
              </li>
            ))}
          </ul>
        </div>
      ))}
    </div>
  );
}

/* ---------------------------------------------------------------------- About */

const outside = { target: "_blank", rel: "noopener noreferrer" } as const;

export function About() {
  return (
    <div className="grid items-center gap-10 lg:grid-cols-[21rem_minmax(0,1fr)] lg:gap-20">
      <div className={styles.portrait}>
        <Image src="/je_headshot.jpg" alt="Jeffrey Emanuel" width={336} height={336} loading="lazy" />
      </div>
      <div>
        <h2 id="about-title" className={home.title}>
          Who made this, and why is it free?
        </h2>
        <div className="mt-6 max-w-[44rem] space-y-4 text-[1.0625rem] leading-relaxed text-slate-300 sm:text-lg sm:leading-relaxed">
          <p>
            I&apos;m{" "}
            <a href="https://jeffreyemanuel.com/" {...outside} className="font-semibold text-cyan-300 underline underline-offset-4">
              Jeffrey Emanuel
            </a>
            , and I built this because friends, older relatives, and strangers on the internet kept
            asking me how to get started using AI for software development.
          </p>
          <p>
            I wanted one place I could send people that would take them from soup to nuts, even if
            they have almost no computer expertise, just motivation and desire.
          </p>
          <p>
            It&apos;s also how I share my own <Jargon term="agentic">agentic</Jargon> coding tools. I
            built them for myself, to move faster in my consulting work with private equity and hedge
            funds. Now I want to help other people be more productive and creative too.
          </p>
        </div>
        <p className="mt-7 flex flex-wrap gap-3">
          <a href="https://x.com/doodlestein" {...outside} className={styles.pill}>
            Follow me on X
          </a>
          <a href="https://github.com/Dicklesworthstone" {...outside} className={styles.pill}>
            See my projects
          </a>
        </p>
      </div>
    </div>
  );
}

/* --------------------------------------------------------------------- Footer */

const FOOTER = [
  { href: "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup", label: "GitHub" },
  { href: "/learn", label: "Learning Hub" },
  { href: "/tldr", label: "TL;DR" },
  { href: "https://github.com/Dicklesworthstone/ntm", label: "NTM" },
  { href: "https://github.com/Dicklesworthstone/mcp_agent_mail_rust", label: "Agent Mail" },
  { href: "https://jeffreyemanuel.com/", label: "Jeffrey Emanuel" },
];

export function Footer() {
  return (
    <footer className="relative border-t border-white/10 bg-[#05060f]">
      <div className={cn(home.gutter, "mx-auto flex max-w-[88rem] flex-wrap items-center gap-x-7 py-6 text-[0.9375rem] text-slate-300")}>
        <span className="mr-auto py-3 font-mono font-bold text-white max-sm:w-full">Agent Flywheel</span>
        {FOOTER.map((link) => (
          <a
            key={link.href}
            href={link.href}
            {...(link.href.startsWith("http") ? outside : {})}
            className="flex min-h-11 items-center underline-offset-4 hover:text-white hover:underline focus-visible:outline-2 focus-visible:outline-cyan-300"
          >
            {link.label}
          </a>
        ))}
      </div>
    </footer>
  );
}
