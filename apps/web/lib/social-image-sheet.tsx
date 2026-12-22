import { ImageResponse } from "next/og";
import { asJpeg, loadFonts, type OgFont, readOnce, type SocialImageData, type SocialImageVariant } from "./social-image";

// The /presentation card. The slide deck is drawn as a set of engineering
// sheets with its own type and colors, so its card is the deck's cover sheet
// instead of the wheel: the Blueprint paper and grid, the title in the deck's
// display face, the flywheel as sheet 1 draws it, and the title block along the
// bottom edge. The colors are the deck's dark tokens, and the faint grid is the
// deck's own (public/presentation/deck.css). The Satori rules at the top of
// social-image.tsx apply here too.

const WIDTH = 1200;

const SHEET = {
  paper: "#0B2239",
  ink: "#E9F1F7",
  dim: "#9DBDD6",
  line: "#2F5273",
  frame: "#58789A",
  accent: "#FF7A1A",
} as const;

/** Gap between the canvas edge and the sheet's frame. */
const SHEET_MARGIN = 24;
/** Height of the title block inside the frame's bottom edge. */
const SHEET_BAR = 58;
const SHEET_COPY_LEFT = 68;
const WHEEL_SIZE = 480;
const WHEEL_HALF = WHEEL_SIZE / 2;
/** Wheel centre on the canvas. */
const WHEEL_X = 940;
const RIM_RADIUS = 196;

async function loadSheetFonts(): Promise<OgFont[]> {
  const [site, display] = await Promise.all([loadFonts(), readOnce("app/fonts/og/BarlowCondensed-Bold.ttf")]);
  return [...site, { name: "Barlow Condensed", data: display, weight: 700, style: "normal" }];
}

type Point = { x: number; y: number };

function wheelPoint(radius: number, degrees: number): Point {
  const radians = (degrees * Math.PI) / 180;
  return { x: WHEEL_HALF + Math.cos(radians) * radius, y: WHEEL_HALF + Math.sin(radians) * radius };
}

/** Filled dots as one path: Satori has no stroke-dasharray and no .map() inside <svg>. */
function dotsPath(points: Point[], radius: number): string {
  const across = (radius * 2).toFixed(1);
  return points
    .map(
      ({ x, y }) =>
        `M${(x - radius).toFixed(1)} ${y.toFixed(1)}a${radius} ${radius} 0 1 0 ${across} 0a${radius} ${radius} 0 1 0 -${across} 0`,
    )
    .join("");
}

function ringDots(radius: number, count: number, dot: number): string {
  return dotsPath(
    Array.from({ length: count }, (_, index) => wheelPoint(radius, (index / count) * 360)),
    dot,
  );
}

/** Six dotted spokes from the hub to the inner rim, a little past twelve o'clock. */
function spokeDots(): string {
  const points: Point[] = [];
  for (let spoke = 0; spoke < 6; spoke++) {
    for (let radius = 55; radius <= RIM_RADIUS - 42; radius += 5.6) {
      points.push(wheelPoint(radius, 17 + spoke * 60));
    }
  }
  return dotsPath(points, 1.15);
}

/** The drafting convention for an axis: a line of long and short dashes. */
function centreLine(horizontal: boolean): string {
  const dashes = [26, 6, 5, 6];
  const parts: string[] = [];
  // Short of the box's edge, which on the canvas is past the sheet's frame.
  const inset = 14;
  let at = inset;
  for (let index = 0; at < WHEEL_SIZE - inset; index++) {
    const length = dashes[index % dashes.length];
    if (index % 2 === 0) {
      const end = Math.min(at + length, WHEEL_SIZE - inset);
      parts.push(
        horizontal
          ? `M${at} ${WHEEL_HALF}L${end} ${WHEEL_HALF}`
          : `M${WHEEL_HALF} ${at}L${WHEEL_HALF} ${end}`,
      );
    }
    at += length;
  }
  return parts.join("");
}

/** The push: a clockwise arc outside the rim, and its arrowhead. */
function pushArrow(): { arc: string; head: string } {
  const radius = RIM_RADIUS + 26;
  const endDegrees = -34;
  const from = wheelPoint(radius, -72);
  const to = wheelPoint(radius, endDegrees);
  const radians = (endDegrees * Math.PI) / 180;
  // Unit vectors at the arc's end: along the clockwise tangent, and outward.
  const along = { x: -Math.sin(radians), y: Math.cos(radians) };
  const out = { x: Math.cos(radians), y: Math.sin(radians) };
  const tip = { x: to.x + along.x * 5, y: to.y + along.y * 5 };
  const left = { x: to.x - along.x * 11 + out.x * 6, y: to.y - along.y * 11 + out.y * 6 };
  const right = { x: to.x - along.x * 11 - out.x * 6, y: to.y - along.y * 11 - out.y * 6 };
  const at = (point: Point) => `${point.x.toFixed(1)} ${point.y.toFixed(1)}`;
  return {
    arc: `M${at(from)}A${radius} ${radius} 0 0 1 ${at(to)}`,
    head: `M${at(tip)}L${at(left)}L${at(right)}Z`,
  };
}

/** Every `step`th line of the sheet's grid, verticals then horizontals, as one path. */
function sheetGrid(step: number, width: number, height: number): string {
  const parts: string[] = [];
  for (let x = step; x < width; x += step) parts.push(`M${x + 0.5} 0V${height}`);
  for (let y = step; y < height; y += step) parts.push(`M0 ${y + 0.5}H${width}`);
  return parts.join("");
}

const WHEEL_CENTRE_LINES = centreLine(true) + centreLine(false);
const WHEEL_RIM_DOTS = ringDots(RIM_RADIUS - 10, 120, 1.7);
const WHEEL_RIM_FINE_DOTS = ringDots(RIM_RADIUS - 26, 104, 1);
const WHEEL_HUB_DOTS = ringDots(35, 34, 1.05);
const WHEEL_SPOKES = spokeDots();
const WHEEL_PUSH = pushArrow();
/** Four marks on the rim, one for each bottleneck removed. */
const WHEEL_MARKS = [-62, 28, 118, 208].map((degrees) => wheelPoint(RIM_RADIUS, degrees));

function sheetLabel(title: string, lines: string[], left: number, top: number) {
  return (
    <div
      style={{
        display: "flex",
        position: "absolute",
        left,
        top,
        width: 218,
        flexDirection: "column",
        fontFamily: "JetBrains Mono",
        fontSize: 13,
        lineHeight: 1.3,
        color: SHEET.dim,
      }}
    >
      <div style={{ display: "flex", width: 168, height: 1, background: SHEET.dim, opacity: 0.7 }} />
      <div style={{ display: "flex", marginTop: 7, fontSize: 14, letterSpacing: "0.09em", color: SHEET.ink }}>
        {title}
      </div>
      {lines.map((line) => (
        <div key={line} style={{ display: "flex" }}>
          {line}
        </div>
      ))}
    </div>
  );
}

export async function renderSheetSocialImage(
  data: SocialImageData,
  variant: SocialImageVariant,
): Promise<Response> {
  const fonts = await loadSheetFonts();
  const twitter = variant === "twitter";
  const height = twitter ? 600 : 630;
  const innerWidth = WIDTH - SHEET_MARGIN * 2;
  const innerHeight = height - SHEET_MARGIN * 2;
  const barTop = height - SHEET_MARGIN - SHEET_BAR;
  // The X card is 30px shorter: the wheel shrinks so its lower label clears the title block.
  const wheelScale = twitter ? 0.94 : 1;
  const wheelY = Math.round((SHEET_MARGIN + barTop) / 2);
  const wheelDrawn = WHEEL_SIZE * wheelScale;
  const rim = RIM_RADIUS * wheelScale;

  const titleSize = twitter ? 126 : 134;
  const titleLines = data.title.toUpperCase().split(/\s+/).filter(Boolean);
  const byline = data.badge.toUpperCase().split(" · ");
  const sheet = data.step ?? { current: 1, total: 1 };
  const ticks = Array.from({ length: sheet.total }, (_, index) => index + 1);
  const two = (value: number) => String(value).padStart(2, "0");
  const mark = WHEEL_MARKS;

  const card = new ImageResponse(
    <div
      style={{
        display: "flex",
        position: "relative",
        width: "100%",
        height: "100%",
        overflow: "hidden",
        background: SHEET.paper,
        color: SHEET.ink,
        fontFamily: "Instrument Sans",
      }}
    >
      {/* The lamp over the paper, then the falloff toward the edges. */}
      <div
        style={{
          display: "flex",
          position: "absolute",
          left: 0,
          top: 0,
          width: WIDTH,
          height,
          background: "radial-gradient(circle at 30% 24%, rgba(70,140,205,0.28) 0%, rgba(11,34,57,0) 58%)",
        }}
      />
      <div
        style={{
          display: "flex",
          position: "absolute",
          left: 0,
          top: 0,
          width: WIDTH,
          height,
          background: "radial-gradient(circle at 50% 44%, rgba(1,8,18,0) 56%, rgba(1,8,18,0.5) 100%)",
        }}
      />

      {/* The sheet: its frame, with the drafting grid kept faint behind the copy. */}
      <svg
        width={innerWidth}
        height={innerHeight}
        viewBox={`0 0 ${innerWidth} ${innerHeight}`}
        fill="none"
        style={{ display: "flex", position: "absolute", left: SHEET_MARGIN, top: SHEET_MARGIN }}
      >
        <path d={sheetGrid(24, innerWidth, innerHeight)} stroke={SHEET.ink} strokeOpacity="0.022" strokeWidth="1" />
        <path d={sheetGrid(96, innerWidth, innerHeight)} stroke={SHEET.ink} strokeOpacity="0.05" strokeWidth="1" />
        <rect x="0.5" y="0.5" width={innerWidth - 1} height={innerHeight - 1} stroke={SHEET.frame} strokeWidth="1" />
      </svg>

      {/* The flywheel of sheet 1: rim, spokes and hub over the centre lines. */}
      <svg
        width={wheelDrawn}
        height={wheelDrawn}
        viewBox={`0 0 ${WHEEL_SIZE} ${WHEEL_SIZE}`}
        fill="none"
        style={{
          display: "flex",
          position: "absolute",
          left: WHEEL_X - wheelDrawn / 2,
          top: wheelY - wheelDrawn / 2,
        }}
      >
        <defs>
          <radialGradient
            id="af-sheet-halo"
            cx={String(WHEEL_HALF)}
            cy={String(WHEEL_HALF)}
            r={String(WHEEL_HALF)}
            gradientUnits="userSpaceOnUse"
          >
            <stop offset="0" stopColor={SHEET.accent} stopOpacity="0.2" />
            <stop offset="0.62" stopColor={SHEET.accent} stopOpacity="0.06" />
            <stop offset="1" stopColor={SHEET.accent} stopOpacity="0" />
          </radialGradient>
        </defs>
        <circle cx={WHEEL_HALF} cy={WHEEL_HALF} r={WHEEL_HALF} fill="url(#af-sheet-halo)" />
        <path d={WHEEL_CENTRE_LINES} stroke={SHEET.dim} strokeOpacity="0.55" strokeWidth="1" />
        <circle cx={WHEEL_HALF} cy={WHEEL_HALF} r={RIM_RADIUS} stroke={SHEET.ink} strokeOpacity="0.92" strokeWidth="1.7" />
        <path d={WHEEL_RIM_DOTS} fill={SHEET.ink} fillOpacity="0.92" />
        <path d={WHEEL_RIM_FINE_DOTS} fill={SHEET.ink} fillOpacity="0.6" />
        <circle cx={WHEEL_HALF} cy={WHEEL_HALF} r={RIM_RADIUS - 36} stroke={SHEET.ink} strokeOpacity="0.8" strokeWidth="1.3" />
        <path d={WHEEL_SPOKES} fill={SHEET.ink} fillOpacity="0.85" />
        <circle cx={WHEEL_HALF} cy={WHEEL_HALF} r="49" stroke={SHEET.ink} strokeOpacity="0.85" strokeWidth="1.3" />
        <path d={WHEEL_HUB_DOTS} fill={SHEET.ink} fillOpacity="0.8" />
        <circle cx={WHEEL_HALF} cy={WHEEL_HALF} r="16" stroke={SHEET.ink} strokeOpacity="0.85" strokeWidth="1.3" />
        <circle cx={mark[0].x.toFixed(1)} cy={mark[0].y.toFixed(1)} r="13" fill={SHEET.accent} fillOpacity="0.2" />
        <circle cx={mark[0].x.toFixed(1)} cy={mark[0].y.toFixed(1)} r="5.2" fill={SHEET.accent} />
        <circle cx={mark[1].x.toFixed(1)} cy={mark[1].y.toFixed(1)} r="13" fill={SHEET.accent} fillOpacity="0.2" />
        <circle cx={mark[1].x.toFixed(1)} cy={mark[1].y.toFixed(1)} r="5.2" fill={SHEET.accent} />
        <circle cx={mark[2].x.toFixed(1)} cy={mark[2].y.toFixed(1)} r="13" fill={SHEET.accent} fillOpacity="0.2" />
        <circle cx={mark[2].x.toFixed(1)} cy={mark[2].y.toFixed(1)} r="5.2" fill={SHEET.accent} />
        <circle cx={mark[3].x.toFixed(1)} cy={mark[3].y.toFixed(1)} r="13" fill={SHEET.accent} fillOpacity="0.2" />
        <circle cx={mark[3].x.toFixed(1)} cy={mark[3].y.toFixed(1)} r="5.2" fill={SHEET.accent} />
        <path d={WHEEL_PUSH.arc} stroke={SHEET.accent} strokeWidth="2.2" strokeLinecap="round" />
        <path d={WHEEL_PUSH.head} fill={SHEET.accent} />
      </svg>

      {/* The two callouts sit clear of the rim: above its left shoulder and under its right. */}
      {sheetLabel("MASS", ["tools, skills, tests,", "ledgers, libraries"], 700, SHEET_MARGIN + 22)}
      {sheetLabel("PUSH", ["every bottleneck removed"], WHEEL_X + 14, wheelY + rim + 12)}

      {/* Copy: the cover's byline, title and opening line. */}
      <div
        style={{
          display: "flex",
          position: "absolute",
          left: SHEET_COPY_LEFT,
          top: twitter ? 58 : 64,
          width: 620,
          flexDirection: "column",
        }}
      >
        <div
          style={{
            display: "flex",
            alignItems: "center",
            marginLeft: 4,
            fontFamily: "JetBrains Mono",
            fontSize: 15,
            letterSpacing: "0.09em",
            color: SHEET.dim,
          }}
        >
          <div style={{ display: "flex" }}>{byline[0]}</div>
          {byline.slice(1).map((part) => (
            <div key={part} style={{ display: "flex", alignItems: "center" }}>
              <div style={{ display: "flex", width: 7, height: 7, margin: "0 13px", background: SHEET.accent }} />
              <div style={{ display: "flex" }}>{part}</div>
            </div>
          ))}
        </div>
        <div style={{ display: "flex", flexDirection: "column", marginTop: twitter ? 14 : 16 }}>
          {titleLines.map((line) => (
            <div
              key={line}
              style={{
                display: "flex",
                fontFamily: "Barlow Condensed",
                fontWeight: 700,
                fontSize: titleSize,
                lineHeight: 0.86,
                letterSpacing: "-0.005em",
                color: SHEET.ink,
              }}
            >
              {line}
            </div>
          ))}
        </div>
        <div
          style={{
            display: "block",
            lineClamp: 2,
            width: 600,
            marginLeft: 4,
            marginTop: twitter ? 14 : 16,
            fontSize: 22,
            lineHeight: 1.4,
            color: "#C5D6E4",
          }}
        >
          {data.description}
        </div>
      </div>

      {/* Title block, as along the bottom of every sheet in the deck. */}
      <div
        style={{
          display: "flex",
          position: "absolute",
          left: SHEET_MARGIN + 1,
          top: barTop,
          width: innerWidth - 2,
          height: SHEET_BAR - 1,
          alignItems: "stretch",
          background: SHEET.paper,
          borderTop: `1px solid ${SHEET.frame}`,
          fontFamily: "JetBrains Mono",
          fontSize: 14,
          letterSpacing: "0.09em",
        }}
      >
        <div
          style={{
            display: "flex",
            alignItems: "center",
            padding: "0 22px",
            borderRight: `1px solid ${SHEET.frame}`,
            fontFamily: "Barlow Condensed",
            fontWeight: 700,
            fontSize: 25,
            letterSpacing: "0.1em",
            color: SHEET.ink,
          }}
        >
          {data.title.toUpperCase()}
        </div>
        <div
          style={{
            display: "flex",
            alignItems: "center",
            padding: "0 22px",
            borderRight: `1px solid ${SHEET.frame}`,
            color: SHEET.ink,
          }}
        >
          {`SHEET ${two(sheet.current)} OF ${two(sheet.total)}`}
        </div>
        <div style={{ display: "flex", flexGrow: 1, alignItems: "center", padding: "0 24px" }}>
          <div
            style={{
              display: "flex",
              flexGrow: 1,
              height: 24,
              alignItems: "flex-end",
              justifyContent: "space-between",
              borderBottom: `1px solid ${SHEET.line}`,
            }}
          >
            {ticks.map((tick) => (
              <div
                key={tick}
                style={{
                  display: "flex",
                  width: tick === sheet.current ? 3 : 1,
                  height: tick === sheet.current ? 23 : 11,
                  background: tick === sheet.current ? SHEET.accent : SHEET.frame,
                }}
              />
            ))}
          </div>
        </div>
        <div
          style={{
            display: "flex",
            alignItems: "center",
            padding: "0 22px",
            borderLeft: `1px solid ${SHEET.frame}`,
            fontSize: 15,
            letterSpacing: "0.04em",
          }}
        >
          <span style={{ display: "flex", color: SHEET.dim }}>agent-flywheel.com</span>
          <span style={{ display: "flex", color: SHEET.ink }}>{data.path}</span>
        </div>
      </div>
    </div>,
    { width: WIDTH, height, fonts },
  );
  return asJpeg(card);
}
