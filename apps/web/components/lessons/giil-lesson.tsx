"use client";

import {
  AlertCircle,
  Check,
  CheckCircle,
  ChevronDown,
  Circle,
  Cloud,
  Download,
  Eye,
  Image as ImageIcon,
  Loader2,
  Share2,
  Terminal,
} from "lucide-react";
import { useEffect, useState } from "react";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  StepList,
  TipBox,
} from "./lesson-components";

export function GiilLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Download cloud-hosted images for visual debugging with giil.</GoalBanner>

      {/* Section 1: What Is GIIL */}
      <Section title="What Is GIIL?" icon={<ImageIcon className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>GIIL</Highlight> (Get Image from Internet Link) downloads full-resolution
          images from cloud sharing services directly to your terminal. When a user shares a
          screenshot via iCloud, Dropbox, or Google Photos, GIIL fetches the actual image for AI
          agent analysis.
        </Paragraph>
        <Paragraph>
          This bridges the gap between mobile screenshots and terminal-based debugging. Users
          capture bugs on their phone, share a link, and agents can immediately view and analyze the
          image.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Cloud className="h-5 w-5" />}
              title="Multi-Platform"
              description="iCloud, Dropbox, Google Photos, Drive"
              gradient="from-blue-500/20 to-cyan-500/20"
            />
            <FeatureCard
              icon={<Download className="h-5 w-5" />}
              title="Full Resolution"
              description="Downloads original quality images"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Eye className="h-5 w-5" />}
              title="Visual Debugging"
              description="AI agents can analyze images"
              gradient="from-purple-500/20 to-pink-500/20"
            />
            <FeatureCard
              icon={<Share2 className="h-5 w-5" />}
              title="Album Support"
              description="Download all images with --all"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Section 2: Supported Platforms */}
      <Section title="Supported Platforms" icon={<Cloud className="h-5 w-5" />} delay={0.15}>
        <Paragraph>GIIL extracts images from these cloud sharing services:</Paragraph>
        <dl className="divide-y divide-border border-y border-border">
          {[
            ["iCloud", "share.icloud.com/*"],
            ["Dropbox", "dropbox.com/s/*, dropbox.com/scl/fi/*"],
            ["Google Photos", "photos.app.goo.gl/*, photos.google.com/share/*"],
            ["Google Drive", "drive.google.com/*"],
          ].map(([name, pattern]) => (
            <div
              key={name}
              className="grid items-baseline gap-x-4 gap-y-0.5 py-3 sm:grid-cols-[10rem_1fr]"
            >
              <dt className="font-semibold text-foreground">{name}</dt>
              <dd className="font-mono text-sm leading-normal text-muted-foreground [overflow-wrap:anywhere]">
                {pattern}
              </dd>
            </div>
          ))}
        </dl>
      </Section>

      <Divider />

      {/* Interactive Cloud Download Visualization */}
      <Section
        title="Try It: Cloud Download Simulator"
        icon={<Download className="h-5 w-5" />}
        delay={0.17}
      >
        <Paragraph>
          Click a cloud provider below to simulate downloading an image with{" "}
          <Highlight>giil</Highlight>. Watch the terminal command, progress bar, and image preview
          in action.
        </Paragraph>
        <div className="mt-6">
          <InteractiveCloudDownload />
        </div>
      </Section>

      <Divider />

      {/* Section 3: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: 'giil "<url>"', description: "Download image from cloud link" },
            {
              command: 'giil "<url>" --output ~/screenshots',
              description: "Save to custom directory",
            },
            { command: 'giil "<url>" --json', description: "Output JSON metadata" },
            { command: 'giil "<url>" --all', description: "Download all images from album" },
            { command: "giil --help", description: "Show all options" },
          ]}
        />

        <TipBox variant="info">
          Always wrap URLs in quotes to prevent shell expansion of special characters.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Visual Debugging Workflow */}
      <Section title="Visual Debugging Workflow" icon={<Eye className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          GIIL enables a visual debugging pattern for AI-assisted development:
        </Paragraph>

        <StepList
          steps={[
            {
              title: "User Screenshots Bug",
              description: "User captures the issue on their phone or desktop",
            },
            {
              title: "Share Cloud Link",
              description: "User shares iCloud/Dropbox/Google Photos link with agent",
            },
            {
              title: "GIIL Downloads Image",
              description: 'giil "<url>" fetches full-resolution image to working directory',
            },
            {
              title: "Agent Analyzes",
              description: "AI agent can now view and understand the visual context",
            },
          ]}
        />

        <CodeBlock
          code={`# Example: User reports UI bug
# They share: https://share.icloud.com/photos/abc123

# Download the screenshot
giil "https://share.icloud.com/photos/abc123"

# Image saved to current directory
# Agent can now analyze: screenshot.jpg`}
        />
      </Section>

      <Divider />

      {/* Section 5: Exit Codes */}
      <Section title="Exit Codes" icon={<CheckCircle className="h-5 w-5" />} delay={0.3}>
        <Paragraph>GIIL uses specific exit codes to indicate different outcomes:</Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          {[
            ["0", "Success", "Image downloaded"],
            ["10", "Network error", "Check connectivity"],
            ["11", "Auth required", "Link not publicly shared"],
            ["12", "Not found", "Link expired or deleted"],
            ["13", "Unsupported type", "Video or document"],
          ].map(([code, name, detail]) => (
            <div key={code} className="flex items-baseline gap-4 py-3">
              <dt className="w-6 shrink-0 font-mono font-bold text-foreground">{code}</dt>
              <dd className="grid flex-1 gap-x-4 sm:grid-cols-[10rem_1fr]">
                <span className="font-semibold text-foreground">{name}</span>
                <span className="text-muted-foreground">{detail}</span>
              </dd>
            </div>
          ))}
        </dl>

        <TipBox variant="warning">
          Exit code 11 (auth required) means the link is private. Ask the user to update sharing
          settings to &quot;Anyone with the link.&quot;
        </TipBox>
      </Section>

      <Divider />

      {/* Section 6: Advanced Usage */}
      <Section title="Advanced Usage" icon={<Terminal className="h-5 w-5" />} delay={0.35}>
        <CodeBlock
          code={`# Download to specific directory
giil "https://share.icloud.com/photos/abc123" --output ~/debug-screenshots

# Get JSON metadata (useful for scripting)
giil "https://dropbox.com/s/xyz789/screenshot.png" --json

# Download all images from a shared album
giil "https://photos.google.com/share/album123" --all

# Check if download succeeded in a script
if giil "$URL" 2>/dev/null; then
  echo "Image ready for analysis"
else
  echo "Download failed with code $?"
fi`}
        />

        <TipBox variant="info">
          GIIL is built for images. The exception is Google Photos, where it saves the original
          file: a shared video downloads as the video, and an album (<code>--all</code>) as a .zip.
          Other videos and documents exit with code 13.
        </TipBox>
      </Section>
    </div>
  );
}

/* ─── Provider data for InteractiveCloudDownload ─── */

interface CloudProvider {
  id: string;
  name: string;
  url: string;
  urlPattern: string;
  protocol: string;
  bypassMethod: string;
  file: {
    name: string;
    sizeBytes: number;
    size: string;
    dimensions: string;
    format: string;
    colorDepth: string;
  };
  pipelineSteps: string[];
}

const CLOUD_PROVIDERS: CloudProvider[] = [
  {
    id: "icloud",
    name: "iCloud",
    url: "https://share.icloud.com/photos/0a9Xk_login-bug-screenshot",
    urlPattern: "share.icloud.com/photos/*",
    protocol: "Headless Chromium (Playwright)",
    bypassMethod: "4-tier capture: Download button, CDN intercept, then screenshots",
    file: {
      name: "login-bug-screenshot.jpg",
      sizeBytes: 2516582,
      size: "2.4 MB",
      dimensions: "2532 x 1170",
      format: "JPEG",
      colorDepth: "24-bit sRGB",
    },
    pipelineSteps: [
      "Load share page in Chromium",
      "Click Download (original file)",
      "Fallback: intercept CDN response",
      "Fallback: element screenshot",
      "Process & save image",
    ],
  },
  {
    id: "dropbox",
    name: "Dropbox",
    url: "https://dropbox.com/s/xr7kz/dashboard-overflow.png",
    urlPattern: "dropbox.com/s/*, dropbox.com/scl/fi/*",
    protocol: "Direct curl (no browser)",
    bypassMethod: "raw=1 parameter returns the raw file with the right MIME type",
    file: {
      name: "dashboard-overflow.png",
      sizeBytes: 1887436,
      size: "1.8 MB",
      dimensions: "1920 x 1080",
      format: "PNG",
      colorDepth: "32-bit RGBA",
    },
    pipelineSteps: [
      "Rewrite URL: ?raw=1",
      "curl download (no Chromium)",
      "Check magic bytes (not HTML)",
      "Verify image format",
      "Process & save image",
    ],
  },
  {
    id: "google-photos",
    name: "Google Photos",
    url: "https://photos.google.com/share/AF1Q_mobile-crash",
    urlPattern: "photos.app.goo.gl/*, photos.google.com/share/*",
    protocol: "Headless Chromium (Playwright)",
    bypassMethod: "Native download (Shift+D) returns the original; =s0 CDN fallback",
    file: {
      name: "mobile-crash-report.jpg",
      sizeBytes: 3250585,
      size: "3.1 MB",
      dimensions: "2778 x 1284",
      format: "JPEG",
      colorDepth: "24-bit sRGB",
    },
    pipelineSteps: [
      "Load share page in Chromium",
      "Open the photo viewer",
      "Shift+D native download",
      "Fallback: CDN URL with =s0",
      "Save original file",
    ],
  },
  {
    id: "google-drive",
    name: "Google Drive",
    url: "https://drive.google.com/file/d/1Bk9q_error-toast/view",
    urlPattern: "drive.google.com/file/d/*",
    protocol: "Headless Chromium + direct download",
    bypassMethod: "Multi-tier: /uc?export=download, sz=w4000 thumbnail, screenshot",
    file: {
      name: "error-toast-dialog.png",
      sizeBytes: 945210,
      size: "923 KB",
      dimensions: "1440 x 900",
      format: "PNG",
      colorDepth: "32-bit RGBA",
    },
    pipelineSteps: [
      "Extract file ID from URL",
      "GET /uc?export=download&id=",
      "Detect login redirect (auth)",
      "Fallback: thumbnail sz=w4000",
      "Process & save image",
    ],
  },
  {
    id: "gphotos-video",
    name: "Photos Video",
    url: "https://photos.app.goo.gl/Vd7q_repro-video",
    urlPattern: "photos.app.goo.gl/* (video item)",
    protocol: "Headless Chromium (Playwright)",
    bypassMethod: "Native download keeps the original video, not a poster frame",
    file: {
      name: "repro-steps.mp4",
      sizeBytes: 18874368,
      size: "18 MB",
      dimensions: "1920 x 1080",
      format: "MP4",
      colorDepth: "original video",
    },
    pipelineSteps: [
      "Load share page in Chromium",
      "Open the video viewer",
      "Shift+D native download",
      "Detect video container (MP4)",
      "Save original file (no re-encode)",
    ],
  },
  {
    id: "batch-album",
    name: "Batch Album",
    url: "https://share.icloud.com/photos/album_3imgs",
    urlPattern: "shared album URL + --all flag",
    protocol: "Album mode (--all)",
    bypassMethod: "Open each thumbnail in turn and capture it with the 4-tier strategy",
    file: {
      name: "3 images (album)",
      sizeBytes: 7340032,
      size: "7.0 MB",
      dimensions: "various",
      format: "Mixed",
      colorDepth: "Mixed",
    },
    pipelineSteps: [
      "Load album share page",
      "Detect thumbnail grid",
      "Open each photo (1s apart)",
      "Capture via 4-tier strategy",
      "Save with index suffix",
    ],
  },
];

/* ─── InteractiveCloudDownload component ─── */

type DownloadPhase =
  | "idle"
  | "pasting"
  | "detecting"
  | "negotiating"
  | "downloading"
  | "processing"
  | "done";

const PHASES: DownloadPhase[] = [
  "idle",
  "pasting",
  "detecting",
  "negotiating",
  "downloading",
  "processing",
  "done",
];

const PHASE_LABELS: Record<DownloadPhase, string> = {
  idle: "Ready",
  pasting: "Pasting URL",
  detecting: "Detecting Provider",
  negotiating: "API Negotiation",
  downloading: "Downloading",
  processing: "Processing",
  done: "Complete",
};

function formatBytes(bytes: number, progress: number): string {
  const downloaded = Math.floor((bytes * Math.min(progress, 100)) / 100);
  if (downloaded < 1024) return `${downloaded} B`;
  if (downloaded < 1048576) return `${(downloaded / 1024).toFixed(0)} KB`;
  return `${(downloaded / 1048576).toFixed(1)} MB`;
}

function formatSpeed(bytes: number, progress: number): string {
  if (progress <= 0 || progress > 100) return "-- KB/s";
  const fraction = Math.min(progress, 100) / 100;
  const speed = (bytes * fraction) / (fraction * 2.5);
  if (speed < 1024) return `${speed.toFixed(0)} B/s`;
  if (speed < 1048576) return `${(speed / 1024).toFixed(0)} KB/s`;
  return `${(speed / 1048576).toFixed(1)} MB/s`;
}

/* ─── Typing effect for URL pasting ─── */

function useTypingEffect(text: string, isActive: boolean, speed: number = 20) {
  const [displayed, setDisplayed] = useState("");
  const [isDone, setIsDone] = useState(false);

  useEffect(() => {
    if (!isActive) {
      // eslint-disable-next-line react-hooks/set-state-in-effect -- reset the typing animation when it is deactivated
      setDisplayed("");
      setIsDone(false);
      return;
    }
    let i = 0;
    setDisplayed("");
    setIsDone(false);
    const interval = setInterval(() => {
      i++;
      if (i > text.length) {
        clearInterval(interval);
        setIsDone(true);
        return;
      }
      setDisplayed(text.slice(0, i));
    }, speed);
    return () => clearInterval(interval);
  }, [text, isActive, speed]);

  return { displayed, isDone };
}

/* ─── Main InteractiveCloudDownload component ─── */

function InteractiveCloudDownload() {
  const [selectedProvider, setSelectedProvider] = useState<string | null>(null);
  const [phase, setPhase] = useState<DownloadPhase>("idle");
  const [progress, setProgress] = useState(0);
  const [pipelineStep, setPipelineStep] = useState(0);
  const [showProtocol, setShowProtocol] = useState(false);
  const [completedDownloads, setCompletedDownloads] = useState<string[]>([]);

  const activeProvider = CLOUD_PROVIDERS.find((p) => p.id === selectedProvider);

  const typingActive = phase === "pasting" && !!activeProvider;
  const { displayed: typedUrl, isDone: typingDone } = useTypingEffect(
    activeProvider?.url ?? "",
    typingActive,
    15,
  );

  // Typing done -> move to detecting
  useEffect(() => {
    if (!typingDone || phase !== "pasting") return;
    const id = setTimeout(() => setPhase("detecting"), 300);
    return () => clearTimeout(id);
  }, [typingDone, phase]);

  // Each phase owns one timer and moves to the next phase from inside it.
  // Leaving the phase, or switching provider, clears that timer.
  useEffect(() => {
    if (!activeProvider) return;

    if (phase === "detecting" || phase === "processing") {
      const id = setTimeout(
        () => setPhase(phase === "detecting" ? "negotiating" : "done"),
        phase === "detecting" ? 900 : 500,
      );
      return () => clearTimeout(id);
    }

    if (phase === "negotiating") {
      const lastStep = activeProvider.pipelineSteps.length - 1;
      let step = 0;
      const id = setInterval(() => {
        step++;
        setPipelineStep(step);
        if (step >= lastStep) setPhase("downloading");
      }, 400);
      return () => clearInterval(id);
    }

    if (phase === "downloading") {
      let percent = 0;
      const id = setInterval(() => {
        percent += 2;
        setProgress(percent);
        if (percent >= 100) {
          setPhase("processing");
          setCompletedDownloads((prev) =>
            prev.includes(activeProvider.id) ? prev : [...prev, activeProvider.id],
          );
        }
      }, 40);
      return () => clearInterval(id);
    }
  }, [phase, activeProvider]);

  const handleSelectProvider = (providerId: string) => {
    setSelectedProvider(providerId);
    setProgress(0);
    setPipelineStep(0);
    setShowProtocol(false);
    setPhase("pasting");
  };

  const phaseIndex = PHASES.indexOf(phase);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-0.5 border-b border-border px-4 py-3">
        <h3 className="font-mono text-sm font-bold text-foreground">
          Cloud Image Download Pipeline
        </h3>
        <p className="text-sm text-muted-foreground">Select a provider to run it</p>
      </div>

      <div className="grid grid-cols-2 gap-px border-b border-border bg-border sm:grid-cols-3">
        {CLOUD_PROVIDERS.map((provider) => (
          <button
            key={provider.id}
            type="button"
            aria-pressed={selectedProvider === provider.id}
            onClick={() => handleSelectProvider(provider.id)}
            className={cn(
              "flex min-h-11 items-center justify-between gap-2 px-4 py-2 text-left text-sm font-semibold leading-snug transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
              selectedProvider === provider.id
                ? "bg-muted text-primary"
                : "bg-card text-foreground hover:bg-muted",
            )}
          >
            {provider.name}
            {completedDownloads.includes(provider.id) && (
              <Check className="size-3.5 shrink-0 text-green" aria-label="downloaded" />
            )}
          </button>
        ))}
      </div>

      {/* Phases */}
      <ol className="grid grid-cols-2 gap-x-4 gap-y-1.5 px-4 py-3 text-xs sm:grid-cols-3">
        {PHASES.slice(1).map((p, i) => (
          <li key={p} className="flex items-center gap-2">
            <StepMark
              state={
                phaseIndex > i + 1 || phase === "done"
                  ? "done"
                  : phaseIndex === i + 1
                    ? "active"
                    : "pending"
              }
            />
            <span className={phaseIndex >= i + 1 ? "text-foreground" : "text-muted-foreground"}>
              {PHASE_LABELS[p]}
            </span>
          </li>
        ))}
      </ol>

      {/* Transcript. The height holds every line of a run, so nothing below it jumps. */}
      <div
        className={cn(
          "border-t border-border bg-background px-4 py-3 font-mono text-xs leading-relaxed text-muted-foreground [overflow-wrap:anywhere]",
          activeProvider && "min-h-[23rem] sm:min-h-[20rem]",
        )}
      >
        {activeProvider ? (
          <>
            <p className="text-foreground">
              <span className="text-green">$</span> giil &quot;
              {phase === "pasting" ? typedUrl : activeProvider.url}&quot;
              {activeProvider.id === "batch-album" && " --all"}
            </p>
            {phaseIndex >= 2 && (
              <>
                <p>Detecting provider from URL pattern...</p>
                <p>Pattern match: {activeProvider.urlPattern}</p>
                <p>
                  Identified: <span className="text-foreground">{activeProvider.name}</span>
                </p>
              </>
            )}
            {phaseIndex >= 3 && (
              <>
                <p>Negotiating with {activeProvider.protocol}...</p>
                <ol className="pl-4">
                  {activeProvider.pipelineSteps.map((step, i) => {
                    const complete = phaseIndex > 3 || pipelineStep > i;
                    const active = !complete && pipelineStep === i;
                    return (
                      <li
                        key={step}
                        className={cn("flex items-center gap-2", active && "text-foreground")}
                      >
                        <StepMark state={complete ? "done" : active ? "active" : "pending"} />
                        {step}
                      </li>
                    );
                  })}
                </ol>
              </>
            )}
            {phaseIndex >= 4 && (
              <>
                <p>Access granted - downloading {activeProvider.file.name}</p>
                <div aria-hidden="true" className="my-1.5 h-1 rounded-full bg-border">
                  <div
                    className="h-full rounded-full bg-primary"
                    style={{ width: `${Math.min(progress, 100)}%` }}
                  />
                </div>
                <p>
                  {formatBytes(activeProvider.file.sizeBytes, progress)} / {activeProvider.file.size}{" "}
                  | {Math.min(progress, 100)}%
                  {phase === "downloading" &&
                    ` | ${formatSpeed(activeProvider.file.sizeBytes, progress)}`}
                </p>
              </>
            )}
            {phase === "done" && (
              <p className="text-green">
                {activeProvider.id === "batch-album"
                  ? "Saved 3 images: icloud_<date>_001.jpg … _003.jpg"
                  : `Saved to ./${activeProvider.file.name}`}
              </p>
            )}
          </>
        ) : (
          <p>Select a cloud provider to see the full download pipeline</p>
        )}
      </div>

      {activeProvider && (
        <>
          <button
            type="button"
            aria-expanded={showProtocol}
            onClick={() => setShowProtocol((v) => !v)}
            className="flex min-h-11 w-full items-center gap-2 border-t border-border px-4 py-2 text-left text-sm transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
          >
            <ChevronDown
              aria-hidden="true"
              className={cn(
                "size-3.5 shrink-0 text-muted-foreground",
                !showProtocol && "-rotate-90",
              )}
            />
            <span className="text-muted-foreground">
              <span className="mr-1.5 font-semibold text-foreground">Protocol Analysis</span>
              {activeProvider.protocol}
            </span>
          </button>
          {showProtocol && (
            <dl className="space-y-3 px-4 pb-4 pl-9 pt-2 text-sm">
              <div>
                <dt className="font-semibold text-foreground">Bypass Method</dt>
                <dd className="mt-0.5 text-muted-foreground">{activeProvider.bypassMethod}</dd>
              </div>
              <div>
                <dt className="font-semibold text-foreground">Request Pipeline</dt>
                <dd>
                  <ol className="mt-0.5 list-decimal pl-5 text-muted-foreground">
                    {activeProvider.pipelineSteps.map((step) => (
                      <li key={step}>{step}</li>
                    ))}
                  </ol>
                </dd>
              </div>
            </dl>
          )}
        </>
      )}

      {/* The saved file */}
      {activeProvider && phase === "done" && (
        <div className="border-t border-border">
          <div className="grid gap-px bg-border sm:grid-cols-2">
            <div className="bg-card p-4">
              <p className="flex justify-between gap-3 text-sm">
                <span className="font-semibold text-foreground">Image Preview</span>
                <span className="text-green">Ready for AI analysis</span>
              </p>
              <ScreenshotSketch />
            </div>
            <dl className="grid content-start gap-3 bg-card p-4 text-sm">
              {[
                ["File", activeProvider.file.name],
                ["Size", activeProvider.file.size],
                ["Dimensions", activeProvider.file.dimensions],
                ["Format", `${activeProvider.file.format} / ${activeProvider.file.colorDepth}`],
              ].map(([label, value]) => (
                <div key={label} className="grid grid-cols-[6rem_minmax(0,1fr)] gap-2">
                  <dt className="text-muted-foreground">{label}</dt>
                  <dd className="font-mono text-[0.8125rem] text-foreground [overflow-wrap:anywhere]">
                    {value}
                  </dd>
                </div>
              ))}
            </dl>
          </div>

          {completedDownloads.length > 1 && (
            <div className="border-t border-border px-4 py-3 text-sm">
              <p className="font-semibold text-foreground">
                Downloaded Images ({completedDownloads.length})
              </p>
              <ul className="mt-1 flex flex-wrap gap-x-5 gap-y-1 font-mono text-[0.8125rem]">
                {CLOUD_PROVIDERS.filter((p) => completedDownloads.includes(p.id)).map((p) => (
                  <li
                    key={p.id}
                    className={p.id === selectedProvider ? "text-primary" : "text-muted-foreground"}
                  >
                    {p.file.name}
                  </li>
                ))}
              </ul>
            </div>
          )}
        </div>
      )}
    </div>
  );
}

/** A plain drawing of an app window with the bug marked, standing in for the photo. */
function ScreenshotSketch() {
  return (
    <div aria-hidden="true" className="mt-3 rounded-md border border-border bg-background p-3">
      <div className="flex gap-2 border-b border-border pb-2">
        <span className="h-1.5 w-16 rounded-full bg-border" />
        <span className="ml-auto h-1.5 w-6 rounded-full bg-border" />
        <span className="h-1.5 w-6 rounded-full bg-border" />
      </div>
      <div className="flex gap-3 pt-3">
        <div className="w-1/3 space-y-2">
          <span className="block h-1.5 w-full rounded-full bg-border" />
          <span className="block h-1.5 w-3/4 rounded-full bg-border" />
          <span className="block h-1.5 w-5/6 rounded-full bg-border" />
          <span className="block h-1.5 w-2/3 rounded-full bg-border" />
        </div>
        <div className="flex h-20 flex-1 items-center justify-center rounded border border-destructive">
          <AlertCircle className="size-5 text-destructive" />
        </div>
      </div>
    </div>
  );
}

function StepMark({ state }: { state: "done" | "active" | "pending" }) {
  const Icon = state === "done" ? Check : state === "active" ? Loader2 : Circle;
  return (
    <Icon
      aria-hidden="true"
      className={cn(
        "size-3 shrink-0",
        state === "done" && "text-green",
        state === "active" && "animate-spin text-primary motion-reduce:animate-none",
        state === "pending" && "text-muted-foreground",
      )}
    />
  );
}
