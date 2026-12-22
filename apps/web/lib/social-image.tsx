import { readFile } from "node:fs/promises";
import { join } from "node:path";

import { ImageResponse } from "next/og";
import sharp from "sharp";
import { WHEEL_TOOLS } from "@/components/home/wheel-tools";
import { ART_HEIGHT, ART_WIDTH, SHARE_HUES, SHARE_POSE, SHARE_SPIN, type ShareTheme, wheelPoint } from "@/lib/share-wheel";

// One share-card system for every route, in the landing page's language: the
// real flywheel, photographed mid-spin, with the title in the same heavy mono
// and the same gradient. Each section keeps its own slice of the spectrum.
// The wheel is a picture (app/share-art, from `bun run generate:share-art`);
// this file draws the copy on it, plus the lamps, labels and progress that sit
// on its rim, which lib/share-wheel.ts knows how to place.
// The one exception is /presentation: the slide deck has its own look, so its
// card is the deck's cover sheet (lib/social-image-sheet.tsx).
//
// Satori rules this file follows (a violation renders an empty 200 response):
// every element is display:flex (or block for clamped text), no .map() or
// conditional children inside <svg>, no <text>/<polygon>/strokeDasharray, and
// colors are hex or rgba strings.

/**
 * The card design's version. Platforms cache a card by its URL, and Next
 * versions that URL by the content of the route file alone (not of this
 * template), so every opengraph-image.tsx and twitter-image.tsx carries a
 * "Share card design N" line. After a visible change to the cards, bump this
 * and those lines together; lib/social-image-routes.test.ts checks they agree.
 */
export const SOCIAL_CARD_DESIGN = 3;

export type SocialImageVariant = "opengraph" | "twitter";
export type SocialImageTheme = ShareTheme;

export type SocialImageStat = { value: string; label: string };

export type SocialImageData = {
  /** A short label beside the brand: the section, or the lesson's number. */
  badge: string;
  title: string;
  /** Words set on their own lines in the gradient. */
  accent?: string;
  /** Puts the gradient words above the title instead of under it. */
  accentFirst?: boolean;
  description: string;
  path: string;
  theme?: SocialImageTheme;
  // One of these goes under the description: the first that is set.
  /** Up to three figures. */
  stats?: SocialImageStat[];
  /** One shell command, shown as a terminal line. */
  command?: string;
  /** Up to four short labels. */
  tags?: string[];
  /** A place in a sequence: lights the rim that far round, and adds a progress bar. */
  step?: { current: number; total: number };
  /** What floats over the hub instead of the prompt mark: a number or a command. */
  hub?: string;
  hubLabel?: string;
  /** Labelled lamps along the top of the rim (up to six). */
  nodes?: string[];
};

// -----------------------------------------------------------------------------
// Files: static TTFs in app/fonts/og (Satori cannot read WOFF2) and the wheel
// art. The image routes run on the Node.js runtime, so both are read from disk
// relative to the project root, as the Next.js docs recommend. File tracing does
// not follow these paths through the bundle, so next.config.ts lists them in
// outputFileTracingIncludes for the cards rendered on request.
// process.cwd() is apps/web under `next` and under `bun test` from apps/web.
// -----------------------------------------------------------------------------
export type OgFont = {
  name: string;
  data: Buffer;
  weight: 400 | 500 | 600 | 700 | 800;
  style: "normal" | "italic";
};

const fileCache = new Map<string, Promise<Buffer>>();

/** Reads a file once. A failed read is forgotten, so the next request retries. */
export function readOnce(path: string): Promise<Buffer> {
  let file = fileCache.get(path);
  if (!file) {
    file = readFile(join(process.cwd(), path));
    fileCache.set(path, file);
    file.catch(() => fileCache.delete(path));
  }
  return file;
}

export async function loadFonts(): Promise<OgFont[]> {
  const [sans, sansSemiBold, mono, monoHeavy] = await Promise.all([
    readOnce("app/fonts/og/InstrumentSans-Regular.ttf"),
    readOnce("app/fonts/og/InstrumentSans-SemiBold.ttf"),
    readOnce("app/fonts/og/JetBrainsMono-Medium.ttf"),
    readOnce("app/fonts/og/JetBrainsMono-ExtraBold.ttf"),
  ]);
  return [
    { name: "Instrument Sans", data: sans, weight: 400, style: "normal" },
    { name: "Instrument Sans", data: sansSemiBold, weight: 600, style: "normal" },
    { name: "JetBrains Mono", data: mono, weight: 500, style: "normal" },
    { name: "JetBrains Mono", data: monoHeavy, weight: 800, style: "normal" },
  ];
}

// -----------------------------------------------------------------------------
// Layout and color
// -----------------------------------------------------------------------------
const TEXT_LEFT = 64;
/** Titles may run to here; the wheel is in shadow this far left. */
const TITLE_WIDTH = 650;
const COPY_WIDTH = 610;
const INK = "#05060F";

/** JetBrains Mono's advance is 0.6em, and titles are tracked in by 0.055em. */
const TITLE_ADVANCE = 0.545;
const TITLE_LEADING = 1.05;

function mixHex(hex: string, other: string, amount: number): string {
  const channel = (value: string, at: number) => Number.parseInt(value.slice(at, at + 2), 16);
  const mixed = [1, 3, 5].map((at) => {
    const value = channel(hex, at) + (channel(other, at) - channel(hex, at)) * amount;
    return Math.round(value).toString(16).padStart(2, "0");
  });
  return `#${mixed.join("")}`;
}

/** A hue light enough to read as text on the dark side of the card. */
const lighten = (hex: string, amount = 0.3) => mixHex(hex, "#ffffff", amount);

/** A point on the theme's gradient, from 0 to 1. */
function hueAt(hues: readonly string[], at: number): string {
  const place = Math.min(Math.max(at, 0), 1) * (hues.length - 1);
  const index = Math.min(Math.floor(place), hues.length - 2);
  return mixHex(hues[index], hues[index + 1], place - index);
}

function titleGradient(hues: readonly string[]): string {
  const stops = [0, 24, 46, 70, 96].map((stop, index) => `${lighten(hues[index])} ${stop}%`);
  return `linear-gradient(100deg, ${stops.join(", ")})`;
}

function trimText(text: string, maxLength: number): string {
  const normalized = text.trim().replace(/\s+/g, " ");
  if (normalized.length <= maxLength) return normalized;
  const cut = normalized.slice(0, maxLength - 1);
  const lastSpace = cut.lastIndexOf(" ");
  return `${(lastSpace > maxLength * 0.6 ? cut.slice(0, lastSpace) : cut).replace(/[\s,.;:–—-]+$/, "")}…`;
}

/** Greedy wrap by character count, which is exact in a monospaced face. */
function wrap(text: string, columns: number): string[] {
  const lines: string[] = [];
  for (const word of text.split(/\s+/).filter(Boolean)) {
    const last = lines[lines.length - 1];
    if (last !== undefined && last.length + 1 + word.length <= columns) lines[lines.length - 1] = `${last} ${word}`;
    else lines.push(word);
  }
  return lines;
}

/** The largest size at which the title fits its column in this many lines. */
function fitLines(data: SocialImageData, maxHeight: number, maxLines: number) {
  for (let size = 96; ; size -= 2) {
    const columns = Math.floor(TITLE_WIDTH / (size * TITLE_ADVANCE));
    const plain = wrap(data.title, columns).map((text) => ({ text, lit: false }));
    const lit = wrap(data.accent ?? "", columns).map((text) => ({ text, lit: true }));
    const lines = data.accentFirst ? [...lit, ...plain] : [...plain, ...lit];
    const fits =
      lines.length <= maxLines &&
      lines.length * size * TITLE_LEADING <= maxHeight &&
      lines.every((line) => line.text.length <= columns);
    if (fits || size <= 40) return { size, lines };
  }
}

/** Two lines read better than three, unless they cost too much size. */
function fitTitle(data: SocialImageData, maxHeight: number) {
  const two = fitLines(data, maxHeight, 2);
  const three = fitLines(data, maxHeight, 3);
  return two.lines.length <= 2 && two.size >= three.size * 0.82 ? two : three;
}

// -----------------------------------------------------------------------------
// On the wheel
// -----------------------------------------------------------------------------
/** Progress runs clockwise over the top of the rim, clear of the badge and the copy. */
const RIM_FROM = 0.37;
const RIM_TO = 0.105;
/** Labelled lamps start further along, so their labels miss the badge and the title. */
const LABELS_FROM = 0.325;
const LABELS_TO = 0.105;
/** Past this many steps the rim shows only the lit stretch and where it has got to. */
const MOST_LAMPS = 20;

const between = (from: number, to: number, at: number) => from + (to - from) * at;

function rimPath(from: number, to: number, drop: number): string {
  const steps = Math.max(2, Math.ceil(Math.abs(to - from) * 160));
  const points = Array.from({ length: steps + 1 }, (_, index) => {
    const { x, y } = wheelPoint(between(from, to, index / steps));
    return `${x.toFixed(1)} ${(y - drop).toFixed(1)}`;
  });
  return `M${points.join("L")}`;
}

/** A glowing lamp. Satori clips gradients at the canvas edge, so one near it shrinks to fit. */
function lamp(key: string, x: number, y: number, color: string, radius: number, height: number) {
  const reach = Math.min(radius, x, y, ART_WIDTH - x, height - y);
  if (reach < 12) return null;
  return (
    <div
      key={key}
      style={{
        display: "flex",
        position: "absolute",
        left: x - reach,
        top: y - reach,
        width: reach * 2,
        height: reach * 2,
        background: `radial-gradient(circle closest-side, #ffffff 0%, #ffffff 13%, ${color} 24%, ${color}66 42%, ${color}1f 68%, ${color}00 100%)`,
      }}
    />
  );
}

function chip(text: string, x: number, y: number, color: string) {
  return (
    <div
      key={`chip-${text}`}
      style={{
        display: "flex",
        position: "absolute",
        left: x - 110,
        top: y + 20,
        width: 220,
        justifyContent: "center",
      }}
    >
      <div
        style={{
          display: "flex",
          alignItems: "center",
          height: 34,
          padding: "0 14px",
          borderRadius: 999,
          border: `1.5px solid ${color}`,
          background: "rgba(7,10,24,0.88)",
          boxShadow: `0 0 22px ${color}73`,
          fontFamily: "JetBrains Mono",
          fontWeight: 800,
          fontSize: 17,
          color: "#ffffff",
        }}
      >
        {trimText(text, 16)}
      </div>
    </div>
  );
}

/** Lamps and labels on the rim, or the wizard's progress round it. */
function rimLights(data: SocialImageData, hues: readonly string[], drop: number, height: number) {
  if (data.step) {
    const { current, total } = data.step;
    const at = (slot: number) => between(RIM_FROM, RIM_TO, total === 1 ? 1 : (slot - 1) / (total - 1));
    const done = rimPath(RIM_FROM, at(current), drop);
    const glow = lighten(hues[0], 0.15);
    return [
      <svg
        key="progress"
        width={ART_WIDTH}
        height={height}
        viewBox={`0 0 ${ART_WIDTH} ${height}`}
        fill="none"
        style={{ display: "flex", position: "absolute", left: 0, top: 0 }}
      >
        <path d={done} stroke={glow} strokeOpacity="0.16" strokeWidth="26" strokeLinecap="round" />
        <path d={done} stroke={glow} strokeOpacity="0.38" strokeWidth="12" strokeLinecap="round" />
        <path d={done} stroke="#FFFFFF" strokeOpacity="0.95" strokeWidth="4" strokeLinecap="round" />
      </svg>,
      ...(total > MOST_LAMPS ? [current] : Array.from({ length: total }, (_, index) => index + 1)).map((slot) => {
        const { x, y } = wheelPoint(at(slot));
        if (slot <= current) {
          return lamp(`lamp-${slot}`, x, y - drop, hueAt(hues, (slot - 1) / total), slot === current ? 58 : 27, height);
        }
        return (
          <div
            key={`lamp-${slot}`}
            style={{
              display: "flex",
              position: "absolute",
              left: x - 7,
              top: y - drop - 7,
              width: 14,
              height: 14,
              borderRadius: 999,
              border: "2.5px solid rgba(255,255,255,0.75)",
              background: INK,
            }}
          />
        );
      }),
    ];
  }

  // The landing page's own art has its ten tools on it already.
  const named = data.nodes
    ? data.nodes.slice(0, 6).map((name, index, all) => ({
        name,
        turn: between(LABELS_FROM, LABELS_TO, all.length === 1 ? 0.5 : index / (all.length - 1)),
        color: lighten(hueAt(hues, all.length === 1 ? 0 : index / (all.length - 1)), 0.1),
      }))
    : data.path === "/"
      ? WHEEL_TOOLS.map((tool, index) => ({
          name: tool.name as string,
          turn: index / WHEEL_TOOLS.length + SHARE_SPIN / (Math.PI * 2),
          color: tool.hex as string,
        }))
      : [];
  return named.flatMap(({ name, turn, color }) => {
    const { x, y } = wheelPoint(turn);
    // Clear of the copy, and with room for the label inside the card.
    const behindCopy = x < 740 && y - drop > 120;
    if (behindCopy || x > ART_WIDTH - 50 || y - drop < 30 || y - drop > height - 70) return [];
    return [lamp(`lamp-${name}`, x, y - drop, color, 46, height), chip(name, x, y - drop, color)];
  });
}

/** The hub: the site's prompt mark, or a step number, lesson number or command. */
function hubMark(data: SocialImageData, hues: readonly string[], drop: number) {
  const hub = data.hub?.trim() ?? "";
  const top = SHARE_POSE.y - drop;
  if (!hub) {
    return (
      <svg
        width="150"
        height="150"
        viewBox="0 0 150 150"
        fill="none"
        style={{ display: "flex", position: "absolute", left: SHARE_POSE.x - 75, top: top - 75 }}
      >
        <path d="M41 44L72 75L41 106M84 107H116" stroke={hues[0]} strokeOpacity="0.22" strokeWidth="36" strokeLinecap="round" strokeLinejoin="round" />
        <path d="M41 44L72 75L41 106M84 107H116" stroke={lighten(hues[0], 0.2)} strokeOpacity="0.45" strokeWidth="22" strokeLinecap="round" strokeLinejoin="round" />
        <path d="M41 44L72 75L41 106M84 107H116" stroke="#FFFFFF" strokeWidth="12" strokeLinecap="round" strokeLinejoin="round" />
      </svg>
    );
  }
  return (
    <div
      style={{
        display: "flex",
        position: "absolute",
        left: SHARE_POSE.x - 150,
        top: top - 90,
        width: 300,
        height: 180,
        flexDirection: "column",
        alignItems: "center",
        justifyContent: "center",
        fontFamily: "JetBrains Mono",
        fontWeight: 800,
        color: "#ffffff",
      }}
    >
      <div
        style={{
          display: "flex",
          fontSize: Math.min(112, Math.floor(270 / (hub.length * 0.56))),
          lineHeight: 1,
          letterSpacing: "-0.05em",
          textShadow: "0 0 26px rgba(5,6,15,0.6)",
        }}
      >
        {hub}
      </div>
      {data.hubLabel ? (
        <div style={{ display: "flex", marginTop: 4, fontSize: 24, textShadow: "0 0 14px rgba(5,6,15,0.8)" }}>
          {data.hubLabel}
        </div>
      ) : null}
    </div>
  );
}

// -----------------------------------------------------------------------------
// The copy
// -----------------------------------------------------------------------------
function brandRow(data: SocialImageData, hues: readonly string[]) {
  return (
    <div style={{ display: "flex", alignItems: "center" }}>
      <div
        style={{
          display: "flex",
          width: 46,
          height: 46,
          alignItems: "center",
          justifyContent: "center",
          borderRadius: 14,
          background: "linear-gradient(135deg, #67e8f9, #8b5cf6 55%, #ec4899)",
          boxShadow: "0 0 30px rgba(160,92,255,0.6)",
        }}
      >
        <svg width="26" height="26" viewBox="0 0 24 24" fill="none" style={{ display: "flex" }}>
          <path d="M4 17L10 11L4 5M12 19H20" stroke="#FFFFFF" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round" />
        </svg>
      </div>
      <div
        style={{
          display: "flex",
          marginLeft: 14,
          fontFamily: "JetBrains Mono",
          fontWeight: 800,
          fontSize: 23,
          letterSpacing: "-0.03em",
          color: "#ffffff",
        }}
      >
        Agent Flywheel
      </div>
      {data.path === "/" ? null : (
        <div
          style={{
            display: "flex",
            marginLeft: 18,
            padding: "6px 14px",
            borderRadius: 999,
            border: `1.5px solid ${hues[0]}8c`,
            background: `${hues[0]}24`,
            fontWeight: 600,
            fontSize: 18,
            color: lighten(hues[0], 0.6),
          }}
        >
          {trimText(data.badge, 40)}
        </div>
      )}
    </div>
  );
}

function titleBlock(data: SocialImageData, hues: readonly string[], maxHeight: number) {
  const { size, lines } = fitTitle(data, maxHeight);
  return (
    <div
      style={{
        display: "flex",
        flexDirection: "column",
        alignItems: "flex-start",
        width: TITLE_WIDTH + 20,
        fontFamily: "JetBrains Mono",
        fontWeight: 800,
        fontSize: size,
        lineHeight: TITLE_LEADING,
        letterSpacing: "-0.055em",
        color: "#ffffff",
      }}
    >
      {lines.map((line, index) =>
        line.lit ? (
          <div
            key={`${line.text}-${index}`}
            style={{
              display: "flex",
              // Room for descenders, which the clipped background would cut off.
              paddingBottom: Math.round(size * 0.16),
              marginBottom: -Math.round(size * 0.16),
              paddingRight: Math.round(size * 0.08),
              backgroundImage: titleGradient(hues),
              backgroundClip: "text",
              color: "transparent",
            }}
          >
            {line.text}
          </div>
        ) : (
          <div key={`${line.text}-${index}`} style={{ display: "flex" }}>
            {line.text}
          </div>
        ),
      )}
    </div>
  );
}

function statsRow(stats: SocialImageStat[], hues: readonly string[]) {
  return (
    <div style={{ display: "flex" }}>
      {stats.slice(0, 3).map((stat, index) => (
        <div key={stat.label} style={{ display: "flex", flexDirection: "column", marginRight: 40 }}>
          <div
            style={{
              display: "flex",
              fontFamily: "JetBrains Mono",
              fontWeight: 800,
              fontSize: 54,
              lineHeight: 1,
              letterSpacing: "-0.05em",
              color: lighten(hueAt(hues, index / 2), 0.3),
            }}
          >
            {stat.value}
          </div>
          <div style={{ display: "flex", marginTop: 8, fontSize: 19, color: "#D3DBF2" }}>{stat.label}</div>
        </div>
      ))}
    </div>
  );
}

function stepRail(step: { current: number; total: number }, hues: readonly string[]) {
  const gap = 7;
  const width = Math.floor((540 - (step.total - 1) * gap) / step.total);
  return (
    <div style={{ display: "flex", alignItems: "center" }}>
      {Array.from({ length: step.total }, (_, index) => index + 1).map((slot) => (
        <div
          key={slot}
          style={{
            display: "flex",
            width,
            height: 12,
            marginRight: slot === step.total ? 0 : gap,
            borderRadius: 999,
            background: slot <= step.current ? hueAt(hues, (slot - 1) / Math.max(1, step.total - 1)) : "rgba(255,255,255,0.16)",
          }}
        />
      ))}
    </div>
  );
}

function commandLine(command: string) {
  const text = trimText(command, 52);
  // The longest command (the install line) still fits the title's column.
  const size = Math.min(24, Math.floor((TITLE_WIDTH - 84) / (text.length * 0.6)));
  return (
    <div
      style={{
        display: "flex",
        alignItems: "center",
        padding: "15px 24px",
        borderRadius: 18,
        border: "1.5px solid rgba(255,255,255,0.2)",
        background: "rgba(10,13,32,0.86)",
        fontFamily: "JetBrains Mono",
        fontWeight: 500,
        fontSize: size,
        color: "#ffffff",
      }}
    >
      <span style={{ display: "flex", marginRight: 14, color: "#34D399" }}>$</span>
      <span style={{ display: "flex" }}>{text}</span>
    </div>
  );
}

function tagRow(tags: string[], hues: readonly string[]) {
  const shown = tags.slice(0, 4);
  return (
    <div style={{ display: "flex", alignItems: "center" }}>
      {shown.map((tag, index) => {
        const color = hueAt(hues, shown.length === 1 ? 0 : index / (shown.length - 1));
        return (
          <div
            key={tag}
            style={{
              display: "flex",
              alignItems: "center",
              marginRight: 12,
              padding: "9px 17px",
              borderRadius: 999,
              border: `1.5px solid ${color}80`,
              background: mixHex("#080a19", color, 0.16),
              fontFamily: "JetBrains Mono",
              fontWeight: 500,
              fontSize: 18,
              color: "#ffffff",
            }}
          >
            <div
              style={{
                display: "flex",
                width: 10,
                height: 10,
                marginRight: 10,
                borderRadius: 999,
                background: lighten(color, 0.2),
                boxShadow: `0 0 12px ${color}`,
              }}
            />
            {trimText(tag, 22)}
          </div>
        );
      })}
    </div>
  );
}

function extras(data: SocialImageData, hues: readonly string[]) {
  if (data.stats?.length) return statsRow(data.stats, hues);
  if (data.command) return commandLine(data.command);
  if (data.tags?.length) return tagRow(data.tags, hues);
  if (data.step) return stepRail(data.step, hues);
  return null;
}

// -----------------------------------------------------------------------------
// Renderer
// -----------------------------------------------------------------------------
/**
 * Satori only writes PNG, which takes about 900 KB for a picture this rich.
 * A JPEG is a fifth of that with no visible difference, and WhatsApp drops
 * preview images over about 600 KB.
 */
export async function asJpeg(card: ImageResponse): Promise<Response> {
  const png = Buffer.from(await card.arrayBuffer());
  const jpeg = await sharp(png).jpeg({ quality: 91, chromaSubsampling: "4:4:4", mozjpeg: true }).toBuffer();
  const headers = new Headers(card.headers);
  headers.set("content-type", "image/jpeg");
  headers.delete("content-length");
  return new Response(new Uint8Array(jpeg), { headers });
}

export async function renderSocialImage(
  data: SocialImageData,
  variant: SocialImageVariant,
): Promise<Response> {
  const theme = data.theme ?? "default";
  const hues = SHARE_HUES[theme];
  const [fonts, art] = await Promise.all([loadFonts(), readOnce(`app/share-art/${theme}.jpg`)]);
  const twitter = variant === "twitter";
  const height = twitter ? 600 : ART_HEIGHT;
  // The shorter X card trims the art evenly at the top and bottom.
  const drop = (ART_HEIGHT - height) / 2;
  const more = extras(data, hues);
  const titleHeight = (data.stats?.length ? 204 : 224) - (twitter ? 14 : 0);

  const card = new ImageResponse(
    <div
      style={{
        display: "flex",
        position: "relative",
        width: "100%",
        height: "100%",
        overflow: "hidden",
        background: INK,
        color: "#ffffff",
        fontFamily: "Instrument Sans",
      }}
    >
      {/* eslint-disable-next-line @next/next/no-img-element -- Satori draws plain <img> only */}
      <img
        alt=""
        src={`data:image/jpeg;base64,${art.toString("base64")}`}
        width={ART_WIDTH}
        height={ART_HEIGHT}
        style={{ position: "absolute", left: 0, top: -drop }}
      />
      {rimLights(data, hues, drop, height)}
      {hubMark(data, hues, drop)}

      <div
        style={{
          display: "flex",
          position: "absolute",
          left: TEXT_LEFT,
          top: twitter ? 42 : 50,
          bottom: twitter ? 38 : 46,
          width: TITLE_WIDTH + 20,
          flexDirection: "column",
          justifyContent: "space-between",
        }}
      >
        {brandRow(data, hues)}

        <div style={{ display: "flex", flexDirection: "column", alignItems: "flex-start" }}>
          {titleBlock(data, hues, titleHeight)}
          {/* The copy is budgeted to two lines (see social-image-routes.test.ts).
              No lineClamp here: with balanced lines, Satori cuts the text short. */}
          <div
            style={{
              display: "flex",
              textWrap: "balance",
              width: COPY_WIDTH,
              marginTop: 18,
              fontSize: 24,
              lineHeight: 1.4,
              color: "#D3DBF2",
              textShadow: "0 1px 14px rgba(5,6,15,0.9)",
            }}
          >
            {trimText(data.description, 104)}
          </div>
          {more ? <div style={{ display: "flex", marginTop: 26 }}>{more}</div> : null}
        </div>

        <div style={{ display: "flex", fontFamily: "JetBrains Mono", fontWeight: 500, fontSize: 19 }}>
          <span style={{ display: "flex", color: "#ffffff" }}>agent-flywheel.com</span>
          {data.path === "/" ? null : (
            <span style={{ display: "flex", color: lighten(hues[0], 0.35) }}>{trimText(data.path, 44)}</span>
          )}
        </div>
      </div>
    </div>,
    { width: ART_WIDTH, height, fonts },
  );
  return asJpeg(card);
}

function createCloudAgentSocialImage(variant: SocialImageVariant): Response {
  // /cloud-agents serves pre-rendered images (regenerate them with
  // `bun run generate:cloud-social-images` after changing its card data or
  // this template). Lazy loading keeps the art out of other routes' hot paths.
  const body = new ReadableStream<Uint8Array>({
    async start(controller) {
      try {
        const { default: images } = await import("./cloud-social-images.json");
        controller.enqueue(Uint8Array.from(atob(images[variant]), (character) => character.charCodeAt(0)));
        controller.close();
      } catch (error) {
        controller.error(error);
      }
    },
  });
  return new Response(body, {
    headers: {
      "content-type": "image/jpeg",
      "cache-control": process.env.NODE_ENV === "development"
        ? "no-cache, no-store"
        : "public, max-age=0, must-revalidate",
    },
  });
}

export async function createSocialImage(
  data: SocialImageData,
  variant: SocialImageVariant,
): Promise<Response> {
  if (data.path === "/cloud-agents") return createCloudAgentSocialImage(variant);
  if (data.path === "/presentation") {
    const { renderSheetSocialImage } = await import("./social-image-sheet");
    return renderSheetSocialImage(data, variant);
  }
  return renderSocialImage(data, variant);
}
