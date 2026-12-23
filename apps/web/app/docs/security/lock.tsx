"use client";

import { ArrowUpRight, KeyRound, RotateCcw } from "lucide-react";
import { type CSSProperties, type ReactNode, useEffect, useState } from "react";
import home from "@/components/home/home.module.css";
import { cn, safeGetJSON, safeSetJSON, spectrumRgb } from "@/lib/utils";
import styles from "./security.module.css";

const STORAGE_KEY = "acfs-security-checklist-v1";

interface Item {
  id: string;
  title: string;
  why: string;
  link?: { text: string; href: string };
}

/** From the one that matters most outwards: each is the next ring around your account. */
const ITEMS: Item[] = [
  {
    id: "google-2sv",
    title: "Turn on Google's 2-Step Verification",
    why: "Use an authenticator app. A text message can go to somebody else if they talk your phone company into moving your number.",
    link: { text: "Google's 2-Step page", href: "https://myaccount.google.com/signinoptions/two-step-verification" },
  },
  {
    id: "google-recovery",
    title: "Add a recovery email and phone",
    why: "They're how you get back in if you ever lose the rest.",
    link: { text: "Google's security page", href: "https://myaccount.google.com/security" },
  },
  {
    id: "google-permissions",
    title: "Remove any app you don't know",
    why: "Something you signed in to years ago may still have access to your account.",
    link: { text: "Apps with access", href: "https://myaccount.google.com/permissions" },
  },
  {
    id: "password-manager",
    title: "Get a password manager",
    why: "It's for every site that doesn't take Google. I list three below.",
  },
  {
    id: "github-2fa",
    title: "Turn on 2FA at GitHub",
    why: "GitHub has its own password, and all your code is behind it.",
    link: { text: "GitHub's security page", href: "https://github.com/settings/security" },
  },
  {
    id: "cloudflare-2fa",
    title: "Turn on 2FA at Cloudflare",
    why: "That has its own password too, and it decides where your domains point.",
    link: { text: "Cloudflare's sign-in page", href: "https://dash.cloudflare.com/profile/authentication" },
  },
];

const colour = (i: number) => `rgb(${spectrumRgb(i / (ITEMS.length - 1))})`;

/* ---------------------------------------------------------------------- Lock */

/* Six rings standing round your account, seen from above and to one side, so
   the ground is drawn squashed to SQUASH of its depth. Every ring has a gap in
   it. With all the gaps in line there's a straight way in from outside. */

const SQUASH = 0.62;
/** Which way the open gaps face, in degrees clockwise from the right. */
const WAY_IN = -26;
const RADII = ITEMS.map((_, i) => 29 + i * 12.6);
const THICK = 8.2;
const CORRIDOR = 14;
/** How far each ring turns to close, so the closed gaps never line up again. */
const TURNS = [152, -118, 96, -164, 128, -84];
const HEIGHT = 11;
const LAYERS = 14;

const radians = (degrees: number) => (degrees * Math.PI) / 180;
const facing = { x: Math.cos(radians(WAY_IN)), y: Math.sin(radians(WAY_IN)) * SQUASH };
/** How long one unit of ground looks when it runs along the way in. */
const along = Math.hypot(facing.x, facing.y);
const tilt = (Math.atan2(facing.y, facing.x) * 180) / Math.PI;

/** Leaves the gap facing `angle` in a circle whose length counts as 360. */
function gapAt(ring: number, closed: boolean): CSSProperties {
  const gap = (2 * Math.asin(CORRIDOR / 2 / RADII[ring]) * 180) / Math.PI;
  return {
    strokeDasharray: `${360 - gap} ${gap}`,
    strokeDashoffset: 360 - gap / 2 - WAY_IN - (closed ? TURNS[ring] : 0),
  };
}

function Ring({ ring, closed, z = 0, r = RADII[ring], ...circle }: { ring: number; closed: boolean; z?: number; r?: number } & React.SVGProps<SVGCircleElement>) {
  return <circle r={r} cy={-z / SQUASH} pathLength={360} {...circle} style={{ ...gapAt(ring, closed), ...circle.style }} />;
}

const VIEW = "-120 -92 240 172";

function Lock({ closed, lit }: { closed: boolean[]; lit: number | null }) {
  const outermost = closed.lastIndexOf(true);
  const sealed = closed.every(Boolean);
  // Where the light is stopped: at the outermost closed ring, or at your account.
  const reach = outermost < 0 ? 13 : (RADII[outermost] + THICK / 2) * along;
  const state = (i: number) => ({
    "data-closed": closed[i] || undefined,
    "data-lit": lit === i || undefined,
    style: { "--c": colour(i) } as CSSProperties,
  });

  return (
    <div aria-hidden="true" className={styles.lock} data-safe={outermost >= 0 || undefined} data-sealed={sealed || undefined}>
      <svg viewBox={VIEW}>
        <defs>
          <radialGradient id="lock-floor">
            <stop offset="0" stopColor="#7a5cff" stopOpacity="0.42" />
            <stop offset="0.6" stopColor="#3a35c0" stopOpacity="0.2" />
            <stop offset="1" stopColor="#1a1c60" stopOpacity="0" />
          </radialGradient>
          <linearGradient id="lock-sheen" gradientUnits="userSpaceOnUse" x1="-60" y1="-110" x2="60" y2="110">
            <stop offset="0" stopColor="#fff" stopOpacity="0.42" />
            <stop offset="0.36" stopColor="#fff" stopOpacity="0" />
            <stop offset="0.64" stopColor="#05060f" stopOpacity="0.3" />
            <stop offset="1" stopColor="#fff" stopOpacity="0.2" />
          </linearGradient>
        </defs>
        <ellipse rx="150" ry={150 * SQUASH} fill="url(#lock-floor)" />
        <g transform={`scale(1 ${SQUASH})`} fill="none">
          <g className={styles.glow}>
            {ITEMS.map((item, i) => (
              <Ring key={item.id} ring={i} closed={closed[i]} strokeWidth={THICK + 9} {...state(i)} />
            ))}
          </g>
          {/* Level by level, not ring by ring, so near walls cover what's behind them. */}
          {Array.from({ length: LAYERS }, (_, k) => (
            <g key={k} className={styles.wall} style={{ "--up": `${Math.round(12 + (k / (LAYERS - 1)) * 34)}%` } as CSSProperties}>
              {ITEMS.map((item, i) => {
                const { style, ...data } = state(i);
                return <Ring key={item.id} ring={i} closed={closed[i]} z={(k / LAYERS) * HEIGHT} strokeWidth={THICK} {...data} style={style} />;
              })}
            </g>
          ))}
          <g className={styles.top}>
            {ITEMS.map((item, i) => {
              const { style, ...data } = state(i);
              return <Ring key={item.id} ring={i} closed={closed[i]} z={HEIGHT} strokeWidth={THICK} {...data} style={style} />;
            })}
          </g>
          <g stroke="url(#lock-sheen)">
            {ITEMS.map((item, i) => (
              <Ring key={item.id} ring={i} closed={closed[i]} z={HEIGHT} strokeWidth={THICK} />
            ))}
          </g>
          <g className={styles.edge} strokeWidth="0.7">
            {ITEMS.flatMap((item, i) =>
              [-1, 1].map((side) => (
                <Ring
                  key={`${item.id}${side}`}
                  ring={i}
                  closed={closed[i]}
                  z={HEIGHT}
                  r={RADII[i] + (side * THICK) / 2}
                  style={{ "--c": colour(i) } as CSSProperties}
                />
              )),
            )}
          </g>
        </g>
      </svg>

      {/* The light coming in. On its own, so that it alone is redrawn as it moves. */}
      <svg viewBox={VIEW} className={styles.beam}>
        <defs>
          <linearGradient id="lock-beam" gradientUnits="userSpaceOnUse" x1="0" y1="0" x2="420" y2="0">
            <stop offset="0" stopColor="#ffb27a" />
            <stop offset="0.12" stopColor="#ff5f8f" />
            <stop offset="1" stopColor="#ff3f9d" stopOpacity="0" />
          </linearGradient>
          <radialGradient id="lock-hit">
            <stop offset="0" stopColor="#fff" />
            <stop offset="0.22" stopColor="#ffb98a" stopOpacity="0.9" />
            <stop offset="0.55" stopColor="#ff4f8d" stopOpacity="0.32" />
            <stop offset="1" stopColor="#ff4f8d" stopOpacity="0" />
          </radialGradient>
        </defs>
        <g transform={`translate(0 ${-HEIGHT * 0.62}) rotate(${tilt})`}>
          <g className={styles.reach} style={{ transform: `translateX(${reach}px)` }}>
            <path d="M0 -2.4 420 -14V14L0 2.4Z" fill="url(#lock-beam)" opacity="0.2" />
            <path d="M0 -1.4 420 -5V5L0 1.4Z" fill="url(#lock-beam)" opacity="0.5" />
            <path d="M0 -0.5 420 -1V1L0 0.5Z" fill="#ffe9dc" opacity="0.9" />
            {[0, 1, 2, 3, 4, 5, 6].map((n) => (
              <circle key={n} r={n % 3 === 0 ? 1.5 : 1} cy={((n * 5) % 7) - 3} className={styles.mote} style={{ "--n": n } as CSSProperties} />
            ))}
            <circle r="15" fill="url(#lock-hit)" className={styles.hit} />
            {[-72, -40, -14, 16, 44, 70].map((angle, n) => (
              <g key={angle} transform={`rotate(${angle})`}>
                <path d="M4 0H9" className={styles.spark} style={{ "--n": n } as CSSProperties} />
              </g>
            ))}
          </g>
        </g>
      </svg>

      <div className={styles.account}>
        <KeyRound strokeWidth={2.2} />
      </div>
    </div>
  );
}

/* ---------------------------------------------------------------------- Page */

export function Checklist({ children }: { children: ReactNode }) {
  const [done, setDone] = useState<ReadonlySet<string>>(new Set());
  const [lit, setLit] = useState<number | null>(null);

  useEffect(() => {
    const saved = safeGetJSON<string[]>(STORAGE_KEY);
    if (!Array.isArray(saved)) return;
    // eslint-disable-next-line react-hooks/set-state-in-effect -- the server can't know what's saved in this browser
    setDone(new Set(ITEMS.map((item) => item.id).filter((id) => saved.includes(id))));
  }, []);

  const save = (next: ReadonlySet<string>) => {
    setDone(next);
    safeSetJSON(STORAGE_KEY, [...next]);
  };

  const toggle = (id: string) => {
    const next = new Set(done);
    if (!next.delete(id)) next.add(id);
    save(next);
  };

  return (
    <div className={cn(home.gutter, styles.hero)}>
      <div className={styles.headline}>{children}</div>
      <div className={styles.stage}>
        <Lock closed={ITEMS.map((item) => done.has(item.id))} lit={lit} />
      </div>

      <div className={styles.list}>
        <div className={styles.tally}>
          <p role="status">
            {done.size === ITEMS.length ? "All six. It's well guarded now." : `${done.size} of ${ITEMS.length} done`}
          </p>
          {done.size > 0 && (
            <button type="button" onClick={() => save(new Set())}>
              <RotateCcw className="size-4" aria-hidden="true" />
              Start over
            </button>
          )}
        </div>
        <ul>
          {ITEMS.map((item, i) => (
            <li
              key={item.id}
              style={{ "--c": colour(i) } as CSSProperties}
              onPointerEnter={() => setLit(i)}
              onPointerLeave={() => setLit(null)}
              onFocus={() => setLit(i)}
              onBlur={() => setLit(null)}
            >
              <label>
                <input
                  type="checkbox"
                  checked={done.has(item.id)}
                  onChange={() => toggle(item.id)}
                  aria-describedby={`${item.id}-why`}
                />
                <span>{item.title}</span>
              </label>
              <p id={`${item.id}-why`}>{item.why}</p>
              {item.link && (
                <a href={item.link.href} target="_blank" rel="noopener noreferrer">
                  {item.link.text}
                  <ArrowUpRight className="size-4" aria-hidden="true" />
                </a>
              )}
            </li>
          ))}
        </ul>
      </div>
    </div>
  );
}
