"use client";

import {
  Activity,
  Check,
  ChevronDown,
  ChevronLeft,
  ChevronRight,
  Eye,
  Lock,
  Minus,
  Pause,
  Play,
  Settings,
  Shield,
  Terminal,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { motion, useInView, useReducedMotion } from "@/components/motion";
import { cn, handleHorizontalScrollKeyDown } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  DiagramScroller,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

const InteractiveTrafficInspector = InteractiveTrafficInspectorImpl;

export function RustProxyLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Route only selected domains through an upstream HTTP proxy, machine-wide, without a global
        system proxy.
      </GoalBanner>

      {/* Section 1: What Is Rust Proxy */}
      <Section title="What Is Rust Proxy?" icon={<Shield className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>Rust Proxy</Highlight> is a targeted, machine-wide transparent proxy for Linux.
          iptables + ipset redirect only the domains you list into a local daemon, which tunnels
          them through your chosen upstream HTTP proxy.
        </Paragraph>
        <Paragraph>
          Everything else stays direct, and no app needs proxy settings. It routes traffic; it does
          not inspect or decrypt it.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<Shield className="h-5 w-5" />}
              title="Transparent"
              description="No app changes needed"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<Lock className="h-5 w-5" />}
              title="HTTPS Support"
              description="Tunnels TLS via CONNECT, no MITM"
              gradient="from-violet-500/20 to-purple-500/20"
            />
            <FeatureCard
              icon={<Activity className="h-5 w-5" />}
              title="Low Latency"
              description="Minimal overhead in Rust"
              gradient="from-emerald-500/20 to-teal-500/20"
            />
            <FeatureCard
              icon={<Eye className="h-5 w-5" />}
              title="Proxy Stats"
              description="Bytes, ping, health, failover"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Section 2: Quick Start */}
      <Section title="Quick Start" icon={<Play className="h-5 w-5" />} delay={0.15}>
        <Paragraph>
          <code>init</code> writes a config that already targets the main AI and cloud provider
          domains (Anthropic, OpenAI, Google, AWS, Cloudflare, Vercel, Supabase). Register an
          upstream proxy, add any other domains, then start the routing daemon.
        </Paragraph>

        <CodeBlock
          code={`# Create ~/.config/rust_proxy/config.toml (with default targets)
rust_proxy init

# Register an upstream HTTP proxy
rust_proxy proxy add mesh-us us-wa.proxymesh.com:31280 \\
  --username-env PROXY_USER --password-env PROXY_PASS

# Add a domain that is not in the defaults
rust_proxy targets add api.x.ai

# Activate, then run the daemon (iptables + ipset need root)
rust_proxy activate --select
sudo rust_proxy daemon

# Verify
rust_proxy status`}
          filename="Basic Usage"
        />

        <TipBox variant="tip">
          No <code>HTTPS_PROXY</code> needed: the daemon redirects only traffic bound for your target
          domains, machine-wide. By default the ipset also includes the published AWS, Cloudflare and
          Google IPv4 ranges; set the <code>include_*_ip_ranges</code> settings to false to turn
          that off. Linux and IPv4 only.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "rust_proxy init", description: "Create the default config" },
            { command: "rust_proxy targets list", description: "Show the domains that get proxied" },
            { command: "rust_proxy activate --select", description: "Choose the active upstream proxy" },
            { command: "sudo rust_proxy daemon", description: "Run the routing daemon (root)" },
            { command: "rust_proxy status --json", description: "Daemon, routing and rule status" },
            { command: "rust_proxy list", description: "Upstream proxies with bytes and ping stats" },
            { command: "sudo rust_proxy deactivate", description: "Stop routing and clear iptables/ipset" },
          ]}
        />
      </Section>

      <Divider />

      {/* Section 4: Use Cases */}
      <Section title="Routing Diagnostics" icon={<Settings className="h-5 w-5" />} delay={0.25}>
        <Paragraph>
          Check how a destination will be routed and whether the upstream proxy is healthy.
        </Paragraph>

        <CodeBlock
          code={`# Would this destination be proxied?
rust_proxy test https://api.anthropic.com --verbose

# Trace the CONNECT flow
rust_proxy trace api.anthropic.com --tls

# Upstream latency
rust_proxy ping --count 5

# Health check
rust_proxy doctor`}
          filename="Diagnostics"
        />

        <TipBox variant="warning">
          The daemon edits iptables/ipset rules, so <code>daemon</code>, <code>deactivate</code> and{" "}
          <code>cleanup-stale</code> need sudo. Run <code>sudo rust_proxy deactivate</code> to
          restore direct routing.
        </TipBox>

        <div className="mt-8">
          <InteractiveTrafficInspector />
        </div>
      </Section>

      <Divider />

      {/* Section 5: Integration */}
      <Section title="Flywheel Integration" icon={<Zap className="h-5 w-5" />} delay={0.3}>
        <dl className="divide-y divide-border border-y border-border">
          {[
            [
              "RP + RANO",
              "RANO shows which process talks to which provider; RP decides which of those connections leave through the upstream proxy",
            ],
            ["RP + NTM", "Every agent pane gets the same routing, with no per-pane proxy env vars"],
            [
              "RP + CAAM",
              "CAAM switches accounts; RP only picks the network path and never sees API keys",
            ],
            ["RP + Beads", "Track network issues as beads"],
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

// =============================================================================
// INTERACTIVE TRAFFIC INSPECTOR
// =============================================================================

// --- Scenario Data Types ---

interface ProxyRule {
  id: string;
  type: "target" | "direct" | "upstream" | "health" | "policy" | "reload";
  pattern: string;
  action: string;
  matched: boolean;
}

interface RequestHeader {
  key: string;
  value: string;
  /** Added by rust_proxy itself (the client never sends it). */
  modified?: boolean;
  redacted?: boolean;
}

interface TimingBreakdown {
  dns: number;
  /** Daemon: accept the redirected socket and pick an upstream proxy. */
  proxyProcessing: number;
  /** CONNECT round trip to the upstream HTTP proxy. */
  connect: number;
  /** End-to-end TLS handshake, passed through the tunnel untouched. */
  tls: number;
  serverWait: number;
}

interface LogEntry {
  timestamp: string;
  level: "info" | "warn" | "error" | "debug";
  message: string;
}

interface ScenarioStep {
  id: string;
  label: string;
  description: string;
  /** CONNECT (tunneled), DIRECT (never redirected) or TRACE (diagnostic run). */
  method: string;
  url: string;
  /** Upstream proxy that carries the tunnel ("" when none does). */
  upstream: string;
  /** Status of the tunnel request; 0 when rust_proxy never handles the connection. */
  statusCode: number;
  statusText: string;
  /** What rust_proxy sends to the upstream proxy. */
  requestHeaders: RequestHeader[];
  /** What comes back (from the upstream proxy, or from the daemon itself). */
  responseHeaders: RequestHeader[];
  timing: TimingBreakdown;
  totalLatency: number;
  payloadNote: string;
  rules: ProxyRule[];
  logs: LogEntry[];
  flowState: "tunneled" | "direct" | "failover" | "rejected" | "reloaded" | "traced";
}

const SCENARIOS: ScenarioStep[] = [
  {
    id: "tunneled",
    label: "Target: Tunneled",
    description:
      "api.anthropic.com is a target, so iptables redirects it to the daemon, which tunnels it through the upstream proxy with CONNECT. TLS passes through untouched.",
    method: "CONNECT",
    url: "api.anthropic.com -> 160.79.104.10:443",
    upstream: "mesh-us",
    statusCode: 200,
    statusText: "Connection established",
    requestHeaders: [
      { key: "Request-Line", value: "CONNECT 160.79.104.10:443 HTTP/1.1" },
      { key: "Host", value: "160.79.104.10:443" },
      {
        key: "Proxy-Authorization",
        value: "Basic ...redacted",
        modified: true,
        redacted: true,
      },
    ],
    responseHeaders: [{ key: "Status-Line", value: "HTTP/1.1 200 Connection established" }],
    timing: { dns: 4, proxyProcessing: 0.3, connect: 38, tls: 52, serverWait: 1180 },
    totalLatency: 1274.3,
    payloadNote:
      "Encrypted TLS records, copied byte-for-byte in both directions.\nrust_proxy never terminates TLS, so request and response bodies\n(and the client's API key) are never visible to it.",
    rules: [
      {
        id: "r1",
        type: "target",
        pattern: "api.anthropic.com",
        action: "IP in ipset rust_proxy_targets",
        matched: true,
      },
      {
        id: "r2",
        type: "upstream",
        pattern: "mesh-us",
        action: "Active proxy (healthy)",
        matched: true,
      },
      {
        id: "r3",
        type: "direct",
        pattern: "everything else",
        action: "Not redirected",
        matched: false,
      },
    ],
    logs: [
      {
        timestamp: "14:22:01.342",
        level: "debug",
        message: "Selected proxy for connection proxy=mesh-us strategy=Single",
      },
      {
        timestamp: "14:22:01.342",
        level: "debug",
        message: "Daemon log: nothing else per tunnel (TLS is copied, never decrypted)",
      },
      {
        timestamp: "14:22:05.010",
        level: "info",
        message: "$ rust_proxy list   # Sent/Received for mesh-us now include this tunnel",
      },
    ],
    flowState: "tunneled",
  },
  {
    id: "direct",
    label: "Non-Target: Direct",
    description:
      "api.github.com is not a target, so its IPs are not in the ipset. iptables leaves the connection alone: it goes straight out and the daemon never sees it.",
    method: "DIRECT",
    url: "api.github.com -> 140.82.112.6:443",
    upstream: "",
    statusCode: 0,
    statusText: "Not redirected",
    requestHeaders: [],
    responseHeaders: [],
    timing: { dns: 4, proxyProcessing: 0, connect: 0, tls: 22, serverWait: 68 },
    totalLatency: 94,
    payloadNote:
      "Nothing to show: the connection was never redirected, so rust_proxy\nsent no CONNECT request and adds no overhead.",
    rules: [
      {
        id: "r1",
        type: "target",
        pattern: "api.github.com",
        action: "Not in targets list",
        matched: false,
      },
      {
        id: "r2",
        type: "direct",
        pattern: "140.82.112.6",
        action: "No ipset match: normal routing",
        matched: true,
      },
    ],
    logs: [
      { timestamp: "14:23:15.001", level: "info", message: "$ rust_proxy test api.github.com" },
      { timestamp: "14:23:15.006", level: "info", message: "Resolved IPs: 140.82.112.6" },
      {
        timestamp: "14:23:15.006",
        level: "warn",
        message: "WOULD NOT BE PROXIED (direct connection)",
      },
      {
        timestamp: "14:23:15.006",
        level: "debug",
        message: "Daemon log: no entry (connection never redirected)",
      },
    ],
    flowState: "direct",
  },
  {
    id: "failover",
    label: "Failover",
    description:
      "Health checks against mesh-us keep failing, so auto-failover sends new tunnels to the next proxy by priority. Failback returns to mesh-us after it recovers.",
    method: "CONNECT",
    url: "api.openai.com -> 162.159.140.245:443",
    upstream: "backup-eu",
    statusCode: 200,
    statusText: "Connection established",
    requestHeaders: [
      { key: "Request-Line", value: "CONNECT 162.159.140.245:443 HTTP/1.1" },
      { key: "Host", value: "162.159.140.245:443" },
      {
        key: "Proxy-Authorization",
        value: "Basic ...redacted",
        modified: true,
        redacted: true,
      },
    ],
    responseHeaders: [{ key: "Status-Line", value: "HTTP/1.1 200 Connection established" }],
    timing: { dns: 3, proxyProcessing: 0.4, connect: 64, tls: 58, serverWait: 940 },
    totalLatency: 1065.4,
    payloadNote:
      "Same encrypted TLS stream, now carried by backup-eu.\nFailover changes the route for new connections only;\nthe client needs no reconfiguration.",
    rules: [
      {
        id: "r1",
        type: "target",
        pattern: "api.openai.com",
        action: "IP in ipset rust_proxy_targets",
        matched: true,
      },
      {
        id: "r2",
        type: "health",
        pattern: "mesh-us",
        action: "Health check failed",
        matched: true,
      },
      {
        id: "r3",
        type: "upstream",
        pattern: "backup-eu",
        action: "Next by priority (healthy)",
        matched: true,
      },
    ],
    logs: [
      {
        timestamp: "14:24:02.100",
        level: "warn",
        message: "Proxy health check failed proxy_id=mesh-us",
      },
      {
        timestamp: "14:24:02.101",
        level: "warn",
        message: "Failover triggered from=mesh-us to=backup-eu reason=health check failure",
      },
      {
        timestamp: "14:24:05.410",
        level: "debug",
        message: "Selected proxy for connection proxy=backup-eu strategy=Single",
      },
      {
        timestamp: "14:26:32.200",
        level: "info",
        message: 'Failback triggered - returning to original proxy to=Some("mesh-us")',
      },
    ],
    flowState: "failover",
  },
  {
    id: "rejected",
    label: "All Proxies Down",
    description:
      "No upstream proxy is healthy. The default fail_closed policy refuses the connection instead of letting target traffic leak out directly.",
    method: "CONNECT",
    url: "api.anthropic.com -> 160.79.104.10:443",
    upstream: "",
    statusCode: 503,
    statusText: "No healthy proxy",
    requestHeaders: [],
    responseHeaders: [
      { key: "Status-Line", value: "HTTP/1.1 503 Service Unavailable" },
      { key: "Content-Type", value: "text/plain" },
      { key: "Connection", value: "close" },
    ],
    timing: { dns: 4, proxyProcessing: 0.4, connect: 0, tls: 0, serverWait: 0 },
    totalLatency: 4.4,
    payloadNote:
      "No tunnel was opened and nothing was sent upstream. The daemon\nanswers \"No healthy proxy available\" itself and closes the socket,\nso the client sees a failed connection.",
    rules: [
      {
        id: "r1",
        type: "target",
        pattern: "api.anthropic.com",
        action: "IP in ipset rust_proxy_targets",
        matched: true,
      },
      {
        id: "r2",
        type: "health",
        pattern: "mesh-us, backup-eu",
        action: "All unhealthy",
        matched: true,
      },
      {
        id: "r3",
        type: "policy",
        pattern: "fail_closed (default)",
        action: "Reject; never go direct",
        matched: true,
      },
    ],
    logs: [
      {
        timestamp: "14:25:30.001",
        level: "warn",
        message: "Proxy health check failed proxy_id=mesh-us",
      },
      {
        timestamp: "14:25:30.002",
        level: "warn",
        message: "Proxy health check failed proxy_id=backup-eu",
      },
      {
        timestamp: "14:25:41.310",
        level: "error",
        message:
          "Degradation policy failed error=No healthy proxy available (fail_closed policy) policy=FailClosed",
      },
      {
        timestamp: "14:25:41.310",
        level: "warn",
        message: "connection error: No healthy proxy available (fail_closed policy)",
      },
    ],
    flowState: "rejected",
  },
  {
    id: "reloaded",
    label: "Live Reload",
    description:
      "You add a target while the daemon runs. It applies the config change live and updates the ipset: no restart, no dropped tunnels.",
    method: "CONNECT",
    url: "generativelanguage.googleapis.com -> 142.250.72.10:443",
    upstream: "mesh-us",
    statusCode: 200,
    statusText: "Connection established",
    requestHeaders: [
      { key: "Request-Line", value: "CONNECT 142.250.72.10:443 HTTP/1.1" },
      { key: "Host", value: "142.250.72.10:443" },
      {
        key: "Proxy-Authorization",
        value: "Basic ...redacted",
        modified: true,
        redacted: true,
      },
    ],
    responseHeaders: [{ key: "Status-Line", value: "HTTP/1.1 200 Connection established" }],
    timing: { dns: 5, proxyProcessing: 0.3, connect: 40, tls: 48, serverWait: 620 },
    totalLatency: 713.3,
    payloadNote:
      "The new target applies to new connections. Tunnels opened before\nthe reload keep running untouched.",
    rules: [
      {
        id: "r1",
        type: "reload",
        pattern: "config.toml",
        action: "Change detected, applied live",
        matched: true,
      },
      {
        id: "r2",
        type: "target",
        pattern: "generativelanguage.googleapis.com",
        action: "Added to ipset",
        matched: true,
      },
      {
        id: "r3",
        type: "upstream",
        pattern: "mesh-us",
        action: "Active proxy (healthy)",
        matched: true,
      },
    ],
    logs: [
      {
        timestamp: "14:26:10.500",
        level: "info",
        message: "$ rust_proxy targets add generativelanguage.googleapis.com --provider google",
      },
      { timestamp: "14:26:10.742", level: "info", message: "Routing generation applied" },
      { timestamp: "14:26:10.743", level: "info", message: "Configuration hot-reloaded" },
      {
        timestamp: "14:26:12.031",
        level: "debug",
        message: "Selected proxy for connection proxy=mesh-us strategy=Single",
      },
    ],
    flowState: "reloaded",
  },
  {
    id: "traced",
    label: "Test & Trace",
    description:
      "test predicts whether a destination would be proxied. trace --tls runs DNS, proxy selection, CONNECT and a TLS handshake through the upstream, timing each step.",
    method: "TRACE",
    url: "rust_proxy trace api.anthropic.com --tls",
    upstream: "mesh-us",
    statusCode: 200,
    statusText: "Connection established",
    requestHeaders: [
      { key: "Request-Line", value: "CONNECT api.anthropic.com:443 HTTP/1.1" },
      { key: "Host", value: "api.anthropic.com:443" },
      {
        key: "Proxy-Authorization",
        value: "Basic ...redacted",
        modified: true,
        redacted: true,
      },
    ],
    responseHeaders: [{ key: "Status-Line", value: "HTTP/1.1 200 Connection established" }],
    timing: { dns: 6, proxyProcessing: 0.2, connect: 41, tls: 55, serverWait: 0 },
    totalLatency: 102.2,
    payloadNote:
      "trace stops after the TLS handshake and sends no API request.\nAdd --json (or --format toon) for machine-readable steps.",
    rules: [
      {
        id: "r1",
        type: "target",
        pattern: "api.anthropic.com",
        action: "test: WOULD BE PROXIED via 'mesh-us'",
        matched: true,
      },
      {
        id: "r2",
        type: "upstream",
        pattern: "mesh-us",
        action: "Proxy selection (strategy: Single)",
        matched: true,
      },
      {
        id: "r3",
        type: "health",
        pattern: "TLS handshake",
        action: "Completed through the tunnel",
        matched: true,
      },
    ],
    logs: [
      {
        timestamp: "14:27:05.100",
        level: "info",
        message: "DNS resolution: Resolved 1 IP(s): 160.79.104.10 (6ms)",
      },
      {
        timestamp: "14:27:05.100",
        level: "info",
        message: "Proxy selection: Selected mesh-us (strategy: Single)",
      },
      {
        timestamp: "14:27:05.100",
        level: "info",
        message: "CONNECT request: Sent CONNECT for api.anthropic.com:443 (with auth)",
      },
      {
        timestamp: "14:27:05.141",
        level: "info",
        message: "Proxy response: HTTP status 200 (41ms)",
      },
      {
        timestamp: "14:27:05.196",
        level: "info",
        message: "TLS handshake: Handshake completed (55ms)",
      },
    ],
    flowState: "traced",
  },
];

// --- SVG Flow Diagram Component ---

function FlowDiagram({ scenario, animating }: { scenario: ScenarioStep; animating: boolean }) {
  const isRejected = scenario.flowState === "rejected";
  const isDirect = scenario.flowState === "direct";
  const isTunneled = !isRejected && !isDirect;

  // SVG path coordinates: client -> rust_proxy daemon -> upstream HTTP proxy -> API
  const clientX = 50;
  const proxyX = 180;
  const upstreamX = 315;
  const serverX = 445;
  const midY = 42;
  const bypassY = 92;

  const activeText = "var(--foreground)";
  const idleText = "var(--muted-foreground)";

  return (
    <DiagramScroller label="Routing flow diagram" minWidth={500}>
      <svg
        viewBox="0 0 500 100"
        className="h-auto w-full font-mono"
        aria-label="Routing flow diagram"
      >
        {/* Connection lines (client -> daemon is the iptables REDIRECT hop) */}
        <line
          x1={clientX + 30}
          y1={midY}
          x2={proxyX - 34}
          y2={midY}
          stroke={isDirect ? "var(--border)" : idleText}
          strokeWidth={1.5}
        />
        <line
          x1={proxyX + 34}
          y1={midY}
          x2={upstreamX - 38}
          y2={midY}
          stroke={isTunneled ? idleText : "var(--border)"}
          strokeWidth={1.5}
        />
        <line
          x1={upstreamX + 38}
          y1={midY}
          x2={serverX - 30}
          y2={midY}
          stroke={isTunneled ? idleText : "var(--border)"}
          strokeWidth={1.5}
        />

        {/* Direct path: not in the ipset, so iptables never redirects it */}
        {isDirect && (
          <g>
            <polyline
              points={`${clientX},${midY + 20} ${clientX},${bypassY} ${serverX},${bypassY} ${serverX},${midY + 20}`}
              fill="none"
              stroke={idleText}
              strokeWidth={1.5}
            />
            <text
              x={(clientX + serverX) / 2}
              y={bypassY - 6}
              textAnchor="middle"
              fill={activeText}
              fontSize={12}
            >
              direct (no ipset match)
            </text>
          </g>
        )}

        <FlowNode x={clientX} y={midY} width={56} lines={["Client"]} active />
        <FlowNode x={proxyX} y={midY} width={64} lines={["Rust", "Proxy"]} active={!isDirect} />
        <FlowNode
          x={upstreamX}
          y={midY}
          width={72}
          lines={["Upstream", scenario.upstream || (isRejected ? "all down" : "unused")]}
          active={isTunneled}
          failed={isRejected}
        />
        <FlowNode x={serverX} y={midY} width={56} lines={["API"]} active={!isRejected} />

        {/* Rejected X mark: no tunnel is opened */}
        {isRejected && (
          <path
            d={`M${proxyX + 59} ${midY - 8}l16 16m0 -16l-16 16`}
            stroke="var(--destructive)"
            strokeWidth={2}
            strokeLinecap="round"
          />
        )}

        {/* Animated packet: client -> daemon (iptables REDIRECT) */}
        {animating && !isDirect && (
          <motion.circle
            cx={clientX + 30}
            cy={midY}
            r={4}
            fill="var(--primary)"
            initial={{ cx: clientX + 30, opacity: 0 }}
            animate={{ cx: proxyX - 34, opacity: [0, 1, 1, 0.5] }}
            transition={{ duration: 0.8, ease: "easeInOut", repeat: Infinity, repeatDelay: 1.4 }}
          />
        )}

        {/* Animated tunnel: daemon -> upstream proxy -> API */}
        {animating && isTunneled && (
          <motion.circle
            cx={proxyX + 34}
            cy={midY}
            r={4}
            fill="var(--primary)"
            initial={{ cx: proxyX + 34, opacity: 0 }}
            animate={{ cx: serverX - 30, opacity: [0, 1, 1, 0.5] }}
            transition={{
              duration: 0.8,
              ease: "easeInOut",
              delay: 0.5,
              repeat: Infinity,
              repeatDelay: 1.4,
            }}
          />
        )}

        {/* Animated response: API -> upstream -> daemon -> client */}
        {animating && isTunneled && (
          <motion.circle
            cx={serverX - 30}
            cy={midY + 8}
            r={3}
            fill="var(--green)"
            initial={{ cx: serverX - 30, opacity: 0 }}
            animate={{ cx: clientX + 30, opacity: [0, 0.8, 0.8, 0] }}
            transition={{
              duration: 1.2,
              ease: "easeInOut",
              delay: 1.2,
              repeat: Infinity,
              repeatDelay: 1,
            }}
          />
        )}

        {/* Direct traffic: client -> API, bypassing rust_proxy entirely */}
        {animating && isDirect && (
          <motion.circle
            cx={clientX}
            cy={bypassY}
            r={4}
            fill="var(--primary)"
            initial={{ cx: clientX, opacity: 0 }}
            animate={{ cx: serverX, opacity: [0, 1, 1, 0.5] }}
            transition={{ duration: 1, ease: "easeInOut", repeat: Infinity, repeatDelay: 1.2 }}
          />
        )}
        {animating && isDirect && (
          <motion.circle
            cx={serverX}
            cy={bypassY - 1}
            r={3}
            fill="var(--green)"
            initial={{ cx: serverX, opacity: 0 }}
            animate={{ cx: clientX, opacity: [0, 0.8, 0.8, 0] }}
            transition={{
              duration: 1,
              ease: "easeInOut",
              delay: 1.1,
              repeat: Infinity,
              repeatDelay: 1.2,
            }}
          />
        )}

        {/* Rejected: the daemon answers the client itself (fail_closed) */}
        {animating && isRejected && (
          <motion.circle
            cx={proxyX - 34}
            cy={midY + 8}
            r={3}
            fill="var(--destructive)"
            initial={{ cx: proxyX - 34, opacity: 0 }}
            animate={{ cx: clientX + 30, opacity: [0, 0.8, 0.8, 0] }}
            transition={{
              duration: 0.5,
              ease: "easeInOut",
              delay: 0.6,
              repeat: Infinity,
              repeatDelay: 1.7,
            }}
          />
        )}

        {/* Method + tunnel status labels */}
        <text x={clientX + 34} y={midY - 28} fill={idleText} fontSize={12}>
          {scenario.method}
        </text>
        {scenario.statusCode > 0 && (
          <text
            x={(proxyX + upstreamX) / 2}
            y={midY - 28}
            textAnchor="middle"
            fill={scenario.statusCode >= 400 ? "var(--destructive)" : "var(--green)"}
            fontSize={12}
          >
            {scenario.statusCode}
          </text>
        )}
      </svg>
    </DiagramScroller>
  );
}

function FlowNode({
  x,
  y,
  width,
  lines,
  active,
  failed,
}: {
  x: number;
  y: number;
  width: number;
  lines: string[];
  active: boolean;
  failed?: boolean;
}) {
  return (
    <g>
      <rect
        x={x - width / 2}
        y={y - 22}
        width={width}
        height={44}
        rx={6}
        fill="var(--background)"
        stroke={
          failed ? "var(--destructive)" : active ? "var(--muted-foreground)" : "var(--border)"
        }
      />
      {lines.map((line, i) => (
        <text
          key={line}
          x={x}
          y={y + (lines.length === 1 ? 4 : i * 15 - 3)}
          textAnchor="middle"
          fill={failed ? "var(--destructive)" : active ? "var(--foreground)" : "var(--muted-foreground)"}
          fontSize={12}
        >
          {line}
        </text>
      ))}
    </g>
  );
}

// --- Header Tree View ---

function HeaderTree({ headers, title }: { headers: RequestHeader[]; title: string }) {
  const [expanded, setExpanded] = useState(true);

  return (
    <div>
      <button
        type="button"
        aria-expanded={expanded}
        onClick={() => setExpanded(!expanded)}
        className="flex min-h-11 w-full items-center gap-2 text-left text-sm font-semibold text-foreground"
      >
        {title}
        <span className="font-mono text-xs font-normal text-muted-foreground">
          ({headers.length})
        </span>
        <ChevronDown
          aria-hidden="true"
          className={cn("ml-auto h-4 w-4 text-muted-foreground", expanded && "rotate-180")}
        />
      </button>
      {expanded && (
        <div className="space-y-1 pb-3 font-mono text-xs leading-relaxed">
          {headers.length === 0 && <p className="text-muted-foreground">Nothing sent</p>}
          {headers.map((h) => (
            <p key={h.key} className="break-words text-foreground">
              <span className="text-muted-foreground">{h.key}:</span>{" "}
              <span className={cn(h.redacted && "text-muted-foreground line-through")}>
                {h.value}
              </span>
              {h.modified && <span className="ml-2 text-primary">ADDED</span>}
              {h.redacted && <span className="ml-2 text-amber">REDACTED</span>}
            </p>
          ))}
        </div>
      )}
    </div>
  );
}

// --- Latency Waterfall Chart ---

function LatencyWaterfall({ timing, total }: { timing: TimingBreakdown; total: number }) {
  const segments = [
    { label: "DNS", value: timing.dns },
    { label: "Daemon", value: timing.proxyProcessing },
    { label: "CONNECT", value: timing.connect },
    { label: "TLS", value: timing.tls },
    { label: "Server", value: timing.serverWait },
  ];

  const maxVal = Math.max(total, 1);

  return (
    <div>
      <p className="mb-3 flex items-baseline justify-between gap-3 text-sm font-semibold text-foreground">
        Latency Waterfall
        <span className="font-mono text-xs font-normal text-muted-foreground">
          {formatMs(total)} total
        </span>
      </p>
      <div className="space-y-2 font-mono text-xs text-muted-foreground">
        {segments.map((seg) => {
          const pct = (seg.value / maxVal) * 100;
          return (
            <div key={seg.label} className="flex items-center gap-3">
              <span className="w-14">{seg.label}</span>
              <div className="h-1.5 flex-1 overflow-hidden rounded-full bg-muted">
                <motion.div
                  className="h-full bg-primary"
                  initial={false}
                  animate={{ width: `${Math.max(pct, pct > 0 ? 2 : 0)}%` }}
                  transition={{ duration: 0.3 }}
                />
              </div>
              <span className="w-14 text-right text-foreground">
                {seg.value > 0 ? formatMs(seg.value) : "0ms"}
              </span>
            </div>
          );
        })}
      </div>
    </div>
  );
}

function formatMs(ms: number) {
  return ms < 1 ? `${ms}ms` : `${Math.round(ms)}ms`;
}

// --- Rule Engine Panel ---

function RuleEnginePanel({ rules }: { rules: ProxyRule[] }) {
  return (
    <div>
      <p className="mb-2 text-sm font-semibold text-foreground">Routing Decision</p>
      <ul className="divide-y divide-border border-y border-border text-sm">
        {rules.map((rule) => (
          <li
            key={rule.id}
            className="grid grid-cols-[1.25rem_minmax(0,1fr)] gap-x-2 py-2.5 sm:grid-cols-[1.25rem_5rem_minmax(0,1fr)_minmax(0,1fr)]"
          >
            {rule.matched ? (
              <Check aria-label="Matched" className="mt-0.5 h-4 w-4 text-green" />
            ) : (
              <Minus aria-label="Not matched" className="mt-0.5 h-4 w-4 text-muted-foreground" />
            )}
            <span className="text-muted-foreground">{rule.type}</span>
            <span className="break-words font-mono text-xs leading-5 text-foreground max-sm:col-start-2">
              {rule.pattern}
            </span>
            <span className="text-muted-foreground max-sm:col-start-2">{rule.action}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

// --- Live Log Stream ---

const LEVEL_COLORS: Record<LogEntry["level"], string> = {
  info: "text-foreground",
  warn: "text-amber",
  error: "text-destructive",
  debug: "text-muted-foreground",
};

function LogStream({ logs }: { logs: LogEntry[] }) {
  return (
    <div>
      <p className="mb-2 text-sm font-semibold text-foreground">Log</p>
      <div
        tabIndex={0}
        role="region"
        aria-label="Log"
        className="max-h-48 space-y-1.5 overflow-y-auto rounded-md border border-border bg-background p-3 font-mono text-xs"
      >
        {logs.map((log, idx) => (
          <p key={`${log.timestamp}-${idx}`} className="break-words text-muted-foreground">
            {log.timestamp}{" "}
            <span className={LEVEL_COLORS[log.level]}>{log.level.toUpperCase()}</span>{" "}
            <span className="text-foreground">{log.message}</span>
          </p>
        ))}
      </div>
    </div>
  );
}

// --- Flow State ---

const FLOW_STATES: Record<ScenarioStep["flowState"], { label: string; color: string }> = {
  tunneled: { label: "Tunneled via Upstream", color: "text-green" },
  direct: { label: "Direct (Not Redirected)", color: "text-foreground" },
  failover: { label: "Failed Over", color: "text-amber" },
  rejected: { label: "Fail Closed", color: "text-destructive" },
  reloaded: { label: "Hot Reloaded", color: "text-green" },
  traced: { label: "Route Traced", color: "text-foreground" },
};

// --- Detail Tabs ---

type DetailTab = "headers" | "waterfall" | "rules" | "logs";

const DETAIL_TABS: { id: DetailTab; label: string }[] = [
  { id: "headers", label: "Tunnel" },
  { id: "waterfall", label: "Timing" },
  { id: "rules", label: "Routing" },
  { id: "logs", label: "Logs" },
];

// =============================================================================
// MAIN INTERACTIVE COMPONENT
// =============================================================================

function InteractiveTrafficInspectorImpl() {
  const [stepIndex, setStepIndex] = useState(0);
  const [activeTab, setActiveTab] = useState<DetailTab>("headers");
  const [isAnimating, setIsAnimating] = useState(true);
  const rootRef = useRef<HTMLDivElement>(null);
  const inView = useInView(rootRef, { amount: 0.15 });
  const reduceMotion = useReducedMotion();

  const scenario = SCENARIOS[stepIndex];

  const setScenarioStep = useCallback((nextStep: number | ((current: number) => number)) => {
    setStepIndex((current) => {
      const resolved = typeof nextStep === "function" ? nextStep(current) : nextStep;
      return Math.max(0, Math.min(SCENARIOS.length - 1, resolved));
    });
  }, []);

  const goNext = useCallback(() => {
    setScenarioStep((prev) => prev + 1);
  }, [setScenarioStep]);

  const goPrev = useCallback(() => {
    setScenarioStep((prev) => prev - 1);
  }, [setScenarioStep]);

  // Reset tab when switching scenarios so we always see something relevant
  useEffect(() => {
    const timer = setTimeout(() => {
      setActiveTab("headers");
    }, 0);
    return () => clearTimeout(timer);
  }, [stepIndex]);

  return (
    <div ref={rootRef} className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="p-4 sm:p-5">
        <h3 className="font-semibold text-foreground">Routing Inspector</h3>
        <p className="mt-1 max-w-[65ch] text-sm text-muted-foreground">
          Step through 6 routing scenarios. Each shows the path a connection takes, the CONNECT
          exchange with the upstream proxy, a latency breakdown, the routing decision, and log
          lines. Payloads never appear: rust_proxy does not decrypt TLS.
        </p>

        <div className="mt-4 grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
          {SCENARIOS.map((s, idx) => (
            <button
              key={s.id}
              type="button"
              aria-pressed={stepIndex === idx}
              onClick={() => setScenarioStep(idx)}
              className={cn(
                "min-h-11 rounded-md border px-3 text-sm font-medium transition-colors",
                stepIndex === idx
                  ? "border-primary text-primary"
                  : "border-border text-muted-foreground hover:text-foreground",
              )}
            >
              {s.label}
            </button>
          ))}
        </div>
      </div>

      <div className="border-t border-border p-4 sm:p-5">
        <div className="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm">
          <span className="font-semibold text-foreground">{scenario.label}</span>
          <span className={FLOW_STATES[scenario.flowState].color}>
            {FLOW_STATES[scenario.flowState].label}
          </span>
          <span className="font-mono text-xs text-muted-foreground">
            Step {stepIndex + 1}/{SCENARIOS.length}
          </span>
        </div>
        <p className="mt-1 max-w-[65ch] text-sm text-muted-foreground">{scenario.description}</p>

        <p className="mt-4 flex flex-wrap gap-x-3 gap-y-1 font-mono text-xs text-muted-foreground">
          <span className="text-primary">{scenario.method}</span>
          <span className="min-w-0 break-words text-foreground">{scenario.url}</span>
          <span className={cn(scenario.statusCode >= 400 && "text-destructive")}>
            {scenario.statusCode > 0 && `${scenario.statusCode} `}
            {scenario.statusText}
          </span>
          <span>{formatMs(scenario.totalLatency)}</span>
        </p>

        <div className="mt-4">
          <FlowDiagram
            key={scenario.id}
            scenario={scenario}
            animating={isAnimating && inView && !reduceMotion}
          />
        </div>

        <div className="mt-3 flex items-center gap-2">
          <button
            type="button"
            onClick={() => setIsAnimating(!isAnimating)}
            className="flex min-h-11 items-center gap-2 rounded-md border border-border px-4 text-sm font-semibold text-foreground transition-colors hover:bg-muted"
          >
            {isAnimating ? <Pause className="h-4 w-4" /> : <Play className="h-4 w-4" />}
            {isAnimating ? "Pause" : "Animate"}
          </button>
          <button
            type="button"
            onClick={goPrev}
            aria-label="Previous step"
            disabled={stepIndex === 0}
            className="ml-auto flex h-11 w-11 items-center justify-center rounded-md border border-border text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-50"
          >
            <ChevronLeft className="h-4 w-4" />
          </button>
          <button
            type="button"
            onClick={goNext}
            aria-label="Next step"
            disabled={stepIndex === SCENARIOS.length - 1}
            className="flex h-11 w-11 items-center justify-center rounded-md border border-border text-foreground transition-colors hover:bg-muted disabled:cursor-not-allowed disabled:opacity-50"
          >
            <ChevronRight className="h-4 w-4" />
          </button>
        </div>
      </div>

      <div className="flex gap-6 border-y border-border px-4 sm:px-5">
        {DETAIL_TABS.map((tab) => (
          <button
            key={tab.id}
            type="button"
            aria-pressed={activeTab === tab.id}
            onClick={() => setActiveTab(tab.id)}
            className={cn(
              "-mb-px min-h-11 border-b-2 text-sm font-medium transition-colors focus-visible:-outline-offset-2",
              activeTab === tab.id
                ? "border-primary text-primary"
                : "border-transparent text-muted-foreground hover:text-foreground",
            )}
          >
            {tab.label}
          </button>
        ))}
      </div>

      <div key={scenario.id} className="p-4 sm:min-h-72 sm:p-5">
        {activeTab === "headers" && (
          <div className="-mt-3 divide-y divide-border">
            <HeaderTree headers={scenario.requestHeaders} title="Sent to Upstream Proxy" />
            <HeaderTree headers={scenario.responseHeaders} title="Reply" />
            {/* Payload: rust_proxy never decrypts it */}
            <div className="pt-3">
              <p className="mb-2 text-sm font-semibold text-foreground">Payload</p>
              <pre
                tabIndex={0}
                role="region"
                aria-label="Payload"
                onKeyDown={handleHorizontalScrollKeyDown}
                className="overflow-x-auto whitespace-pre font-mono text-xs leading-relaxed text-muted-foreground"
              >
                {scenario.payloadNote}
              </pre>
            </div>
          </div>
        )}

        {activeTab === "waterfall" && (
          <div>
            <LatencyWaterfall timing={scenario.timing} total={scenario.totalLatency} />
            <dl className="mt-5 grid grid-cols-3 gap-4 border-t border-border pt-4">
              <Stat label="Total" value={formatMs(scenario.totalLatency)} />
              <Stat
                label="Tunnel Setup"
                value={`${Math.round(scenario.timing.proxyProcessing + scenario.timing.connect)}ms`}
              />
              <Stat
                label="Setup %"
                value={
                  scenario.totalLatency > 0
                    ? `${(((scenario.timing.proxyProcessing + scenario.timing.connect) / scenario.totalLatency) * 100).toFixed(1)}%`
                    : "0%"
                }
              />
            </dl>
          </div>
        )}

        {activeTab === "rules" && <RuleEnginePanel rules={scenario.rules} />}

        {activeTab === "logs" && <LogStream logs={scenario.logs} />}
      </div>
    </div>
  );
}

function Stat({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex min-w-0 flex-col-reverse">
      <dt className="text-sm text-muted-foreground">{label}</dt>
      <dd className="font-mono text-lg font-semibold text-foreground">{value}</dd>
    </div>
  );
}
