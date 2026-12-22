"use client";

import {
  Check,
  Download,
  FileText,
  Globe,
  Play,
  RotateCcw,
  Settings,
  Shield,
  Terminal,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { motion } from "@/components/motion";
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
  TipBox,
} from "./lesson-components";

function InteractiveConversionPipeline() {
  return <InteractiveConversionPipelineImpl />;
}

export function CsctfLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Convert AI chat share links into clean Markdown and HTML files for archiving and reference.
      </GoalBanner>

      {/* Section 1: What Is CSCTF */}
      <Section title="What Is CSCTF?" icon={<FileText className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>CSCTF (Chat Shared Conversation to File)</Highlight> downloads conversations
          from ChatGPT, Claude, Gemini, and Grok share links, converting them into clean Markdown
          and HTML files you can keep forever.
        </Paragraph>
        <Paragraph>
          AI providers can remove shared conversations at any time. CSCTF preserves your best
          conversations locally with proper formatting, code blocks, and metadata intact.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Globe className="h-5 w-5" />}
              title="Multi-Provider"
              description="ChatGPT, Claude, Gemini, Grok"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<FileText className="h-5 w-5" />}
              title="Dual Output"
              description="Markdown + HTML per conversation"
              gradient="from-violet-500/20 to-purple-500/20"
            />
            <FeatureCard
              icon={<Download className="h-5 w-5" />}
              title="Offline Archive"
              description="Keep conversations forever"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Shield className="h-5 w-5" />}
              title="Code Preserved"
              description="Syntax highlighting intact"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <div className="mt-8">
        <InteractiveConversionPipeline />
      </div>

      <Divider />

      {/* Section 2: Quick Start */}
      <Section title="Quick Start" icon={<Play className="h-5 w-5" />} delay={0.15}>
        <Paragraph>Pass a share link and CSCTF handles the rest.</Paragraph>

        <CodeBlock
          code={`# Convert a ChatGPT share link
csctf "https://chatgpt.com/share/abc123"

# Convert a Claude share link
csctf "https://claude.ai/share/xyz789"

# Output goes to current directory:
#   conversation_title.md
#   conversation_title.html`}
          filename="Basic Usage"
        />

        <TipBox variant="tip">
          CSCTF auto-detects the provider from the URL. No flags needed.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: 'csctf "<share-url>"', description: "Convert a single conversation" },
            {
              command: 'csctf "<url>" --outfile ~/archive/chat.md',
              description: "Choose the output path (the .html twin shares the base name)",
            },
            { command: 'csctf --md-only "<url>"', description: "Output Markdown only" },
            { command: 'csctf --html-only "<url>"', description: "Output HTML only" },
          ]}
        />

        <TipBox variant="info">
          The generated Markdown works great as input for other tools like S2P or as context for new
          AI conversations.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Archiving many links */}
      <Section title="Archiving Many Links" icon={<Zap className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          CSCTF converts one share link per run. To archive a list, loop over a file of URLs; each
          transcript gets its own stable, slug-based filename in the current directory.
        </Paragraph>

        <CodeBlock
          code={`# Create a file with one URL per line
cat > ~/urls.txt << 'EOF'
https://chatgpt.com/share/abc123
https://claude.ai/share/xyz789
https://gemini.google.com/share/def456
EOF

# Convert each link into ~/ai-archive
mkdir -p ~/ai-archive && cd ~/ai-archive
while IFS= read -r url; do csctf "$url" --quiet; done < ~/urls.txt`}
          filename="Archive a list"
        />
      </Section>

      <Divider />

      {/* Section 5: Integration */}
      <Section title="Flywheel Integration" icon={<Settings className="h-5 w-5" />} delay={0.3}>
        <Paragraph>CSCTF fits naturally into the agent workflow.</Paragraph>

        <dl className="divide-y divide-border border-y border-border">
          {[
            ["CSCTF + CASS", "Archive conversations, then search them with CASS"],
            ["CSCTF + S2P", "Convert archived chats into LLM-ready prompts"],
            ["CSCTF + CM", "Extract patterns from past conversations into memory"],
            ["CSCTF + Beads", "Link archived conversations to task issues"],
          ].map(([term, detail]) => (
            <div
              key={term}
              className="grid gap-x-6 gap-y-0.5 py-3 sm:grid-cols-[11rem_minmax(0,1fr)]"
            >
              <dt className="font-semibold text-foreground">{term}</dt>
              <dd className="text-muted-foreground">{detail}</dd>
            </div>
          ))}
        </dl>
      </Section>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Interactive Conversion Pipeline Visualization
// ---------------------------------------------------------------------------

interface SourceInfo {
  id: string;
  name: string;
  url: string;
  title: string;
  messages: ChatMessage[];
  detectedFormats: FormatBadge[];
  fileSize: string;
  tokens: number;
  outputSize: string;
  outputTokens: number;
}

interface ChatMessage {
  role: "user" | "assistant";
  content: string;
  hasCode?: boolean;
  hasImage?: boolean;
  hasLink?: boolean;
  hasTable?: boolean;
}

interface FormatBadge {
  type: "code" | "image" | "link" | "table";
  count: number;
}

type PipelineStage = "idle" | "fetch" | "parse" | "clean" | "format" | "output" | "done";

const PIPELINE_STAGES: { key: PipelineStage; label: string }[] = [
  { key: "fetch", label: "Fetch" },
  { key: "parse", label: "Parse" },
  { key: "clean", label: "Clean" },
  { key: "format", label: "Format" },
  { key: "output", label: "Output" },
];

const SOURCES: SourceInfo[] = [
  {
    id: "chatgpt",
    name: "ChatGPT",
    url: "chatgpt.com/share/e8f2a1b3",
    title: "Building a REST API with Express",
    messages: [
      { role: "user", content: "How do I set up Express with TypeScript?" },
      {
        role: "assistant",
        content: "Here is a complete setup for Express + TypeScript with proper error handling:",
        hasCode: true,
      },
      { role: "user", content: "Can you add rate limiting middleware?" },
      {
        role: "assistant",
        content: "I'll add express-rate-limit with a sliding window configuration:",
        hasCode: true,
        hasLink: true,
      },
    ],
    detectedFormats: [
      { type: "code", count: 6 },
      { type: "link", count: 3 },
      { type: "table", count: 1 },
    ],
    fileSize: "24.3 KB",
    tokens: 4820,
    outputSize: "18.1 KB",
    outputTokens: 3640,
  },
  {
    id: "claude",
    name: "Claude",
    url: "claude.ai/share/conv_9x7kp2m",
    title: "Debug Memory Leak in Node Process",
    messages: [
      {
        role: "user",
        content: "My Node.js process keeps growing in memory. Here's my heap snapshot:",
      },
      {
        role: "assistant",
        content:
          "I can see the leak. The event listeners are never being removed. Let me trace the reference chain:",
        hasCode: true,
        hasImage: true,
      },
      { role: "user", content: "That fixed it! Can you also optimize the buffer allocation?" },
      {
        role: "assistant",
        content: "Yes, switching to a pool allocator will reduce GC pressure significantly:",
        hasCode: true,
        hasTable: true,
      },
    ],
    detectedFormats: [
      { type: "code", count: 4 },
      { type: "image", count: 2 },
      { type: "link", count: 1 },
      { type: "table", count: 2 },
    ],
    fileSize: "31.7 KB",
    tokens: 6340,
    outputSize: "22.4 KB",
    outputTokens: 4510,
  },
  {
    id: "gemini",
    name: "Gemini",
    url: "gemini.google.com/share/a3d7f1e2",
    title: "ML Pipeline with TensorFlow",
    messages: [
      { role: "user", content: "Design a data pipeline for training image classifiers." },
      {
        role: "assistant",
        content: "Here is an efficient tf.data pipeline with augmentation and prefetching:",
        hasCode: true,
        hasTable: true,
      },
      { role: "user", content: "How should I handle class imbalance in the dataset?" },
      {
        role: "assistant",
        content: "Use a combination of weighted loss and oversampling. Here's the comparison:",
        hasCode: true,
        hasTable: true,
        hasImage: true,
      },
    ],
    detectedFormats: [
      { type: "code", count: 9 },
      { type: "image", count: 3 },
      { type: "table", count: 4 },
      { type: "link", count: 2 },
    ],
    fileSize: "42.1 KB",
    tokens: 8420,
    outputSize: "34.6 KB",
    outputTokens: 6920,
  },
  {
    id: "grok",
    name: "Grok",
    url: "grok.com/share/r4v8n2q1",
    title: "Regex Patterns for Log Parsing",
    messages: [
      { role: "user", content: "I need regex patterns to parse nginx access logs." },
      {
        role: "assistant",
        content: "Here are battle-tested patterns for common nginx log formats:",
        hasCode: true,
      },
      { role: "user", content: "Now parse error logs with stack traces too." },
      {
        role: "assistant",
        content: "For multi-line stack traces you'll need a different approach:",
        hasCode: true,
        hasLink: true,
      },
    ],
    detectedFormats: [
      { type: "code", count: 5 },
      { type: "link", count: 2 },
    ],
    fileSize: "16.8 KB",
    tokens: 3360,
    outputSize: "12.2 KB",
    outputTokens: 2450,
  },
  {
    id: "discord",
    name: "Discord",
    url: "discord.com/channels/export/928371",
    title: "Team Debug Session - Auth Middleware",
    messages: [
      { role: "user", content: "Anyone know why JWT refresh tokens are expiring early?" },
      {
        role: "assistant",
        content:
          "Check your clock skew tolerance. Most JWT libs default to 0s which is too strict:",
        hasCode: true,
      },
      { role: "user", content: "That was it! Changed to 30s leeway and it's working." },
      {
        role: "assistant",
        content:
          "Good catch. Also consider rotating refresh tokens on each use for better security:",
        hasCode: true,
        hasLink: true,
      },
    ],
    detectedFormats: [
      { type: "code", count: 3 },
      { type: "link", count: 4 },
      { type: "image", count: 1 },
    ],
    fileSize: "19.5 KB",
    tokens: 3900,
    outputSize: "14.8 KB",
    outputTokens: 2960,
  },
  {
    id: "slack",
    name: "Slack",
    url: "slack.com/archives/C04NQKP/thread",
    title: "Deploy Pipeline Troubleshooting",
    messages: [
      { role: "user", content: "CI pipeline is failing on the Docker build step. Here's the log:" },
      {
        role: "assistant",
        content:
          "The multi-stage build is referencing a deleted base image tag. Pin it to a digest:",
        hasCode: true,
        hasTable: true,
      },
      { role: "user", content: "Fixed! But now the health check is timing out in k8s." },
      {
        role: "assistant",
        content:
          "Increase initialDelaySeconds and add a proper readiness probe separate from liveness:",
        hasCode: true,
      },
    ],
    detectedFormats: [
      { type: "code", count: 4 },
      { type: "table", count: 1 },
      { type: "link", count: 2 },
    ],
    fileSize: "21.2 KB",
    tokens: 4240,
    outputSize: "16.1 KB",
    outputTokens: 3220,
  },
];

// ---------------------------------------------------------------------------
// Sub-components
// ---------------------------------------------------------------------------

function MessageRow({
  message,
  speaker,
  isRead,
}: {
  message: ChatMessage;
  speaker: string;
  isRead: boolean;
}) {
  const formats = [
    message.hasCode && "code",
    message.hasImage && "img",
    message.hasLink && "link",
    message.hasTable && "table",
  ].filter(Boolean);

  return (
    <li className="py-2.5 text-sm">
      <p className="flex justify-between gap-3 text-xs text-muted-foreground">
        {speaker}
        <span className="font-mono">{formats.join(", ")}</span>
      </p>
      <p
        className={cn(
          "mt-0.5 transition-colors duration-300",
          isRead ? "text-foreground" : "text-muted-foreground",
        )}
      >
        {message.content}
      </p>
    </li>
  );
}

const MARKDOWN_STYLES = {
  heading: "font-bold text-foreground",
  text: "text-foreground",
  code: "text-primary",
  metadata: "text-muted-foreground",
};

function PipelineProgressBar({ stage }: { stage: PipelineStage }) {
  const stageIdx = PIPELINE_STAGES.findIndex((s) => s.key === stage);
  const totalStages = PIPELINE_STAGES.length;
  const progressPercent =
    stage === "done" ? 100 : stage === "idle" ? 0 : ((stageIdx + 0.5) / totalStages) * 100;

  return (
    <div>
      <ol className="grid grid-cols-5 gap-1 text-center text-xs">
        {PIPELINE_STAGES.map((s, i) => {
          const isPast = stage === "done" || stageIdx > i;
          const isCurrent = stageIdx === i && stage !== "done";
          return (
            <li
              key={s.key}
              className={
                isPast ? "text-green" : isCurrent ? "text-primary" : "text-muted-foreground"
              }
            >
              {s.label}
            </li>
          );
        })}
      </ol>
      <div className="mt-2 h-1.5 overflow-hidden rounded-full bg-muted">
        <motion.div
          className={cn("h-full", stage === "done" ? "bg-green" : "bg-primary")}
          initial={{ width: "0%" }}
          animate={{ width: `${progressPercent}%` }}
          transition={{ duration: 0.4 }}
        />
      </div>
    </div>
  );
}

// ---------------------------------------------------------------------------
// Markdown output lines for each source
// ---------------------------------------------------------------------------
function getMarkdownLines(
  source: SourceInfo,
): { type: "heading" | "text" | "code" | "metadata"; content: string }[] {
  return [
    { type: "metadata", content: `<!-- Converted by CSCTF from ${source.name} -->` },
    { type: "heading", content: `# ${source.title}` },
    { type: "metadata", content: `*Source: ${source.url} | ${source.messages.length} messages*` },
    { type: "text", content: `**User:** ${source.messages[0].content}` },
    { type: "text", content: `**${source.name}:** ${source.messages[1].content.slice(0, 60)}...` },
    { type: "code", content: "```typescript\n  // extracted code block\n```" },
    { type: "text", content: `**User:** ${source.messages[2].content}` },
    { type: "text", content: `**${source.name}:** ${source.messages[3].content.slice(0, 60)}...` },
    { type: "code", content: "```typescript\n  // extracted code block\n```" },
    {
      type: "metadata",
      content: `<!-- ${source.detectedFormats.map((f) => `${f.count} ${f.type}(s)`).join(", ")} -->`,
    },
  ];
}

// ---------------------------------------------------------------------------
// Main Pipeline Component
// ---------------------------------------------------------------------------

function InteractiveConversionPipelineImpl() {
  const [selectedSource, setSelectedSource] = useState<string | null>(null);
  const [stage, setStage] = useState<PipelineStage>("idle");
  const [highlightedMsg, setHighlightedMsg] = useState(-1);
  const [visibleMdLines, setVisibleMdLines] = useState(0);
  const [formatDetectionIdx, setFormatDetectionIdx] = useState(-1);
  const timerIdsRef = useRef<ReturnType<typeof setTimeout>[]>([]);

  const source = useMemo(
    () => SOURCES.find((s) => s.id === selectedSource) ?? null,
    [selectedSource],
  );

  const markdownLines = useMemo(() => (source ? getMarkdownLines(source) : []), [source]);

  const clearTimers = useCallback(() => {
    timerIdsRef.current.forEach(clearTimeout);
    timerIdsRef.current = [];
  }, []);

  // Cleanup on unmount
  useEffect(() => clearTimers, [clearTimers]);

  const isRunning = stage !== "idle" && stage !== "done";

  const handleSelectSource = useCallback(
    (id: string) => {
      if (isRunning) return;
      clearTimers();

      setSelectedSource(id);
      setStage("fetch");
      setHighlightedMsg(-1);
      setVisibleMdLines(0);
      setFormatDetectionIdx(-1);

      const t = (fn: () => void, delay: number) => {
        const tid = setTimeout(fn, delay);
        timerIdsRef.current.push(tid);
      };

      // Stage: fetch -> parse (highlight chat messages one by one)
      t(() => setStage("parse"), 700);
      t(() => setHighlightedMsg(0), 800);
      t(() => setHighlightedMsg(1), 1100);
      t(() => setHighlightedMsg(2), 1400);
      t(() => setHighlightedMsg(3), 1700);

      // Stage: clean (detect formats)
      t(() => setStage("clean"), 2000);
      t(() => setFormatDetectionIdx(0), 2100);
      t(() => setFormatDetectionIdx(1), 2400);
      t(() => setFormatDetectionIdx(2), 2700);
      t(() => setFormatDetectionIdx(3), 3000);

      // Stage: format (generate markdown lines)
      t(() => setStage("format"), 3200);
      t(() => setVisibleMdLines(1), 3300);
      t(() => setVisibleMdLines(2), 3500);
      t(() => setVisibleMdLines(3), 3700);
      t(() => setVisibleMdLines(4), 3900);
      t(() => setVisibleMdLines(5), 4100);
      t(() => setVisibleMdLines(6), 4300);
      t(() => setVisibleMdLines(7), 4500);
      t(() => setVisibleMdLines(8), 4700);
      t(() => setVisibleMdLines(9), 4900);
      t(() => setVisibleMdLines(10), 5100);

      // Stage: output -> done
      t(() => setStage("output"), 5200);
      t(() => {
        setStage("done");
        timerIdsRef.current = [];
      }, 5800);
    },
    [clearTimers, isRunning],
  );

  const handleReset = useCallback(() => {
    clearTimers();
    setStage("idle");
    setSelectedSource(null);
    setHighlightedMsg(-1);
    setVisibleMdLines(0);
    setFormatDetectionIdx(-1);
  }, [clearTimers]);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="p-4 sm:p-5">
        <h3 className="font-semibold text-foreground">Interactive Conversion Pipeline</h3>
        <p className="mt-1 text-sm text-muted-foreground">
          Select a source to watch CSCTF fetch, parse, and convert a conversation into clean
          Markdown
        </p>

        <div className="mt-4 grid grid-cols-1 gap-2 min-[360px]:grid-cols-2 sm:grid-cols-3">
          {SOURCES.map((s) => (
            <button
              key={s.id}
              type="button"
              onClick={() => handleSelectSource(s.id)}
              disabled={isRunning}
              aria-pressed={selectedSource === s.id}
              className={cn(
                "flex min-w-0 flex-col rounded-md border px-3 py-2.5 text-left transition-colors disabled:cursor-not-allowed",
                selectedSource === s.id ? "border-primary" : "border-border enabled:hover:bg-muted",
              )}
            >
              <span
                className={cn(
                  "block text-sm font-medium",
                  selectedSource === s.id ? "text-primary" : "text-foreground",
                )}
              >
                {s.name}
              </span>
              <span className="mt-0.5 block truncate font-mono text-xs text-muted-foreground">
                {s.url}
              </span>
              <span className="mt-0.5 block text-xs text-muted-foreground">{s.title}</span>
            </button>
          ))}
        </div>
      </div>

      {stage !== "idle" && source && (
        <>
          <div className="border-t border-border p-4 sm:p-5">
            <p className="mb-3 flex justify-between gap-3 font-mono text-xs text-muted-foreground">
              <span className="min-w-0 break-all">https://{source.url}</span>
              <span className="shrink-0">{source.messages.length} msgs</span>
            </p>
            <PipelineProgressBar stage={stage} />
          </div>

          <div className="grid border-t border-border max-md:divide-y max-md:divide-border md:grid-cols-2 md:divide-x md:divide-border">
            <div className="min-w-0 p-4 sm:p-5">
              <p className="flex justify-between gap-3 text-sm font-semibold text-foreground">
                Source Conversation
                <span className="font-normal text-muted-foreground">{source.name}</span>
              </p>
              <ul className="mt-2 divide-y divide-border border-y border-border">
                {source.messages.map((msg, i) => (
                  <MessageRow
                    key={i}
                    message={msg}
                    speaker={msg.role === "user" ? "User" : source.name}
                    isRead={highlightedMsg >= i}
                  />
                ))}
              </ul>
              <p className="mt-3 flex flex-wrap gap-x-4 gap-y-1 text-sm text-muted-foreground">
                <span className="basis-full">Detected Formats</span>
                {source.detectedFormats.map((badge, i) => {
                  const isDetected =
                    formatDetectionIdx > i ||
                    stage === "format" ||
                    stage === "output" ||
                    stage === "done";
                  return (
                    <span
                      key={badge.type}
                      className={cn("font-mono text-xs leading-5", isDetected && "text-foreground")}
                    >
                      {badge.type} {isDetected ? `x${badge.count}` : "–"}
                    </span>
                  );
                })}
              </p>
            </div>

            <div className="min-w-0 p-4 sm:p-5">
              <p className="flex justify-between gap-3 text-sm font-semibold text-foreground">
                Markdown Output
                {stage === "done" ? (
                  <span className="font-normal text-green">Complete</span>
                ) : (
                  visibleMdLines === 0 && (
                    <span className="font-normal text-muted-foreground">
                      Waiting for pipeline...
                    </span>
                  )
                )}
              </p>
              {/* Every line holds its place from the start, so the panel never jumps. */}
              <div className="mt-2 space-y-2 border-t border-border pt-3 font-mono text-xs leading-relaxed">
                {markdownLines.map((line, i) => (
                  <p
                    key={i}
                    className={cn(
                      "whitespace-pre-wrap break-words",
                      MARKDOWN_STYLES[line.type],
                      i >= visibleMdLines && "invisible",
                    )}
                  >
                    {line.content}
                  </p>
                ))}
              </div>
            </div>
          </div>
        </>
      )}

      {stage === "done" && source && (
        <div className="border-t border-border p-4 sm:p-5">
          <div className="flex flex-wrap items-center justify-between gap-3">
            <p className="flex items-center gap-2 text-sm font-medium text-green">
              <Check className="h-4 w-4 shrink-0" />
              Conversion complete
            </p>
            <button
              type="button"
              onClick={handleReset}
              className="flex min-h-11 items-center gap-2 rounded-md border border-border px-4 text-sm font-semibold text-foreground transition-colors hover:bg-muted"
            >
              <RotateCcw className="h-4 w-4" />
              Try Another Source
            </button>
          </div>

          <div className="mt-4 grid gap-x-10 gap-y-6 sm:grid-cols-2">
            <MetricList
              title="Markdown"
              detail={`${source.title.toLowerCase().replace(/\s+/g, "_")}.md`}
              rows={[
                ["Messages", source.messages.length * 2],
                [
                  "Code blocks",
                  source.detectedFormats.find((f) => f.type === "code")?.count ?? 0,
                ],
                ["Headings", source.messages.length],
              ]}
            />
            <MetricList
              title="HTML"
              detail={`${source.title.toLowerCase().replace(/\s+/g, "_")}.html`}
              rows={[
                ["Syntax highlighting", "Yes"],
                ["Self-contained", "Yes"],
                ["Offline-ready", "Yes"],
              ]}
            />
            <MetricList
              title="Raw Input"
              rows={[
                ["Size", source.fileSize],
                ["Tokens", source.tokens.toLocaleString()],
              ]}
            />
            <MetricList
              title="Clean Output"
              rows={[
                ["Size", source.outputSize],
                ["Tokens", source.outputTokens.toLocaleString()],
              ]}
            />
          </div>
          <p className="mt-4 text-sm text-green">
            {Math.round((1 - source.outputTokens / source.tokens) * 100)}% smaller after cleaning (
            {(source.tokens - source.outputTokens).toLocaleString()} tokens saved)
          </p>
        </div>
      )}
    </div>
  );
}

function MetricList({
  title,
  detail,
  rows,
}: {
  title: string;
  detail?: string;
  rows: [label: string, value: string | number][];
}) {
  return (
    <div className="min-w-0 text-sm">
      <p className="font-semibold text-foreground">{title}</p>
      {detail && <p className="break-all font-mono text-xs text-muted-foreground">{detail}</p>}
      <dl className="mt-2 divide-y divide-border border-y border-border">
        {rows.map(([label, value]) => (
          <div key={label} className="flex justify-between gap-3 py-1.5">
            <dt className="text-muted-foreground">{label}</dt>
            <dd className="font-mono text-foreground">{value}</dd>
          </div>
        ))}
      </dl>
    </div>
  );
}
