"use client";

import dynamic from "next/dynamic";
import { Activity, type ComponentType, type ReactNode, Suspense, useMemo } from "react";
import { Skeleton, SkeletonText } from "@/components/ui/skeleton";
import { useCameInHtml } from "@/lib/hooks/useCameInHtml";
import "./lessons.css";

// Shared lightweight fallback shown while a lesson chunk streams in on
// client-side navigation. SSR still renders the real lesson, so this only
// appears between route transitions.
function LessonLoading() {
  return (
    <div
      role="status"
      aria-live="polite"
      aria-busy="true"
      aria-label="Loading lesson"
      className="space-y-8"
    >
      <Skeleton className="h-8 w-2/3 bg-white/[0.06]" />
      <SkeletonText lines={3} className="[&>*]:bg-white/[0.05]" />
      <Skeleton className="h-40 w-full rounded-2xl bg-white/[0.04]" />
      <SkeletonText lines={2} className="[&>*]:bg-white/[0.05]" />
    </div>
  );
}

/**
 * A lesson opened by a link gets the skeleton above while its chunk arrives.
 * One that came in the HTML gets no Suspense boundary at all: React writes any
 * boundary over 500 bytes at the end of the page and puts the skeleton where
 * the lesson belongs until a script swaps them, so the first paint would show
 * no lesson, and a visitor without scripts never would. Activity keeps it where
 * it is, and lets React take over the page around it first. It has to stay the
 * same element: useCameInHtml always renders twice, and a new one would be an
 * update, for which React throws the lesson's HTML away and builds it again.
 */
function LessonBoundary({ children }: { children: ReactNode }) {
  const cameInHtml = useCameInHtml();
  const inHtml = useMemo(() => <Activity>{children}</Activity>, [children]);
  if (cameInHtml) return inHtml;
  return <Suspense fallback={<LessonLoading />}>{children}</Suspense>;
}

// Each lesson is code-split into its own chunk via next/dynamic (SSR stays on).
// Keeping the map at module scope means no component is created during render,
// which is what the previous static switch guaranteed. Don't pass `loading`
// here: next/dynamic would add the boundary that LessonBoundary leaves out.
const LESSON_COMPONENTS = new Map<string, ComponentType>([
  [
    "welcome",
    dynamic(() => import("./welcome-lesson").then((m) => ({ default: m.WelcomeLesson }))),
  ],
  [
    "linux-basics",
    dynamic(() => import("./linux-basics-lesson").then((m) => ({ default: m.LinuxBasicsLesson }))),
  ],
  [
    "ssh-basics",
    dynamic(() => import("./ssh-basics-lesson").then((m) => ({ default: m.SSHBasicsLesson }))),
  ],
  [
    "tmux-basics",
    dynamic(() => import("./tmux-basics-lesson").then((m) => ({ default: m.TmuxBasicsLesson }))),
  ],
  [
    "git-basics",
    dynamic(() => import("./git-basics-lesson").then((m) => ({ default: m.GitBasicsLesson }))),
  ],
  [
    "github-cli",
    dynamic(() => import("./github-cli-lesson").then((m) => ({ default: m.GithubCliLesson }))),
  ],
  [
    "agent-commands",
    dynamic(() => import("./agents-login-lesson").then((m) => ({ default: m.AgentsLoginLesson }))),
  ],
  [
    "ntm-core",
    dynamic(() => import("./ntm-core-lesson").then((m) => ({ default: m.NtmCoreLesson }))),
  ],
  [
    "ntm-palette",
    dynamic(() => import("./ntm-palette-lesson").then((m) => ({ default: m.NtmPaletteLesson }))),
  ],
  [
    "flywheel-loop",
    dynamic(() =>
      import("./flywheel-loop-lesson").then((m) => ({ default: m.FlywheelLoopLesson })),
    ),
  ],
  [
    "keeping-updated",
    dynamic(() =>
      import("./keeping-updated-lesson").then((m) => ({ default: m.KeepingUpdatedLesson })),
    ),
  ],
  ["ubs", dynamic(() => import("./ubs-lesson").then((m) => ({ default: m.UbsLesson })))],
  [
    "agent-mail",
    dynamic(() => import("./agent-mail-lesson").then((m) => ({ default: m.AgentMailLesson }))),
  ],
  ["cass", dynamic(() => import("./cass-lesson").then((m) => ({ default: m.CassLesson })))],
  ["cm", dynamic(() => import("./cm-lesson").then((m) => ({ default: m.CmLesson })))],
  ["beads", dynamic(() => import("./beads-lesson").then((m) => ({ default: m.BeadsLesson })))],
  [
    "safety-tools",
    dynamic(() => import("./safety-tools-lesson").then((m) => ({ default: m.SafetyToolsLesson }))),
  ],
  ["dcg", dynamic(() => import("./dcg-lesson").then((m) => ({ default: m.DcgLesson })))],
  [
    "prompt-engineering",
    dynamic(() =>
      import("./prompt-engineering-lesson").then((m) => ({ default: m.PromptEngineeringLesson })),
    ),
  ],
  [
    "real-world-case-study",
    dynamic(() =>
      import("./real-world-case-study-lesson").then((m) => ({
        default: m.RealWorldCaseStudyLesson,
      })),
    ),
  ],
  [
    "slb-case-study",
    dynamic(() =>
      import("./slb-case-study-lesson").then((m) => ({ default: m.SlbCaseStudyLesson })),
    ),
  ],
  ["ru", dynamic(() => import("./ru-lesson").then((m) => ({ default: m.RuLesson })))],
  ["ms", dynamic(() => import("./ms-lesson").then((m) => ({ default: m.MsLesson })))],
  ["apr", dynamic(() => import("./apr-lesson").then((m) => ({ default: m.AprLesson })))],
  ["jfp", dynamic(() => import("./jfp-lesson").then((m) => ({ default: m.JfpLesson })))],
  ["pt", dynamic(() => import("./pt-lesson").then((m) => ({ default: m.PtLesson })))],
  ["xf", dynamic(() => import("./xf-lesson").then((m) => ({ default: m.XfLesson })))],
  ["srps", dynamic(() => import("./srps-lesson").then((m) => ({ default: m.SrpsLesson })))],
  ["rch", dynamic(() => import("./rch-lesson").then((m) => ({ default: m.RchLesson })))],
  ["wa", dynamic(() => import("./wa-lesson").then((m) => ({ default: m.WaLesson })))],
  [
    "brenner",
    dynamic(() => import("./brenner-lesson").then((m) => ({ default: m.BrennerLesson }))),
  ],
  ["giil", dynamic(() => import("./giil-lesson").then((m) => ({ default: m.GiilLesson })))],
  ["s2p", dynamic(() => import("./s2p-lesson").then((m) => ({ default: m.S2pLesson })))],
  ["fsfs", dynamic(() => import("./fsfs-lesson").then((m) => ({ default: m.FsfsLesson })))],
  ["sbh", dynamic(() => import("./sbh-lesson").then((m) => ({ default: m.SbhLesson })))],
  ["casr", dynamic(() => import("./casr-lesson").then((m) => ({ default: m.CasrLesson })))],
  ["dsr", dynamic(() => import("./dsr-lesson").then((m) => ({ default: m.DsrLesson })))],
  ["asb", dynamic(() => import("./asb-lesson").then((m) => ({ default: m.AsbLesson })))],
  ["pcr", dynamic(() => import("./pcr-lesson").then((m) => ({ default: m.PcrLesson })))],
  ["csctf", dynamic(() => import("./csctf-lesson").then((m) => ({ default: m.CsctfLesson })))],
  ["tru", dynamic(() => import("./tru-lesson").then((m) => ({ default: m.TruLesson })))],
  ["mdwb", dynamic(() => import("./mdwb-lesson").then((m) => ({ default: m.MdwbLesson })))],
  ["rano", dynamic(() => import("./rano-lesson").then((m) => ({ default: m.RanoLesson })))],
  ["caut", dynamic(() => import("./caut-lesson").then((m) => ({ default: m.CautLesson })))],
  ["aadc", dynamic(() => import("./aadc-lesson").then((m) => ({ default: m.AadcLesson })))],
  [
    "rust-proxy",
    dynamic(() => import("./rust-proxy-lesson").then((m) => ({ default: m.RustProxyLesson }))),
  ],
  ["bv", dynamic(() => import("./bv-lesson").then((m) => ({ default: m.BvLesson })))],
  ["caam", dynamic(() => import("./caam-lesson").then((m) => ({ default: m.CaamLesson })))],
  [
    "swarm-coordination",
    dynamic(() =>
      import("./swarm-coordination-lesson").then((m) => ({ default: m.SwarmCoordinationLesson })),
    ),
  ],
  [
    "debugging-agents",
    dynamic(() =>
      import("./debugging-agents-lesson").then((m) => ({ default: m.DebuggingAgentsLesson })),
    ),
  ],
  [
    "context-mastery",
    dynamic(() =>
      import("./context-mastery-lesson").then((m) => ({ default: m.ContextMasteryLesson })),
    ),
  ],
  ["ci-cd", dynamic(() => import("./ci-cd-lesson").then((m) => ({ default: m.CiCdLesson })))],
  [
    "project-bootstrap",
    dynamic(() =>
      import("./project-bootstrap-lesson").then((m) => ({ default: m.ProjectBootstrapLesson })),
    ),
  ],
  [
    "ast-grep",
    dynamic(() => import("./ast-grep-lesson").then((m) => ({ default: m.AstGrepLesson }))),
  ],
  [
    "agents-md",
    dynamic(() => import("./agents-md-lesson").then((m) => ({ default: m.AgentsMdLesson }))),
  ],
  [
    "modern-cli",
    dynamic(() => import("./modern-cli-lesson").then((m) => ({ default: m.ModernCliLesson }))),
  ],
  [
    "tailscale",
    dynamic(() => import("./tailscale-lesson").then((m) => ({ default: m.TailscaleLesson }))),
  ],
  [
    "lang-runtimes",
    dynamic(() =>
      import("./lang-runtimes-lesson").then((m) => ({ default: m.LangRuntimesLesson })),
    ),
  ],
  [
    "cloud-infra",
    dynamic(() => import("./cloud-infra-lesson").then((m) => ({ default: m.CloudInfraLesson }))),
  ],
  [
    "security-layers",
    dynamic(() =>
      import("./security-layers-lesson").then((m) => ({ default: m.SecurityLayersLesson })),
    ),
  ],
  [
    "acfs-doctor",
    dynamic(() => import("./acfs-doctor-lesson").then((m) => ({ default: m.AcfsDoctorLesson }))),
  ],
  ["ee", dynamic(() => import("./ee-lesson").then((m) => ({ default: m.EeLesson })))],
  ["fmd", dynamic(() => import("./fmd-lesson").then((m) => ({ default: m.FmdLesson })))],
  ["pi", dynamic(() => import("./pi-lesson").then((m) => ({ default: m.PiLesson })))],
  ["pfr", dynamic(() => import("./pfr-lesson").then((m) => ({ default: m.PfrLesson })))],
]);

// Render the lesson content for a given slug. Returns null for unknown slugs.
export function renderLessonComponent(slug: string): ReactNode | null {
  const LessonComponent = LESSON_COMPONENTS.get(slug);
  if (!LessonComponent) {
    return null;
  }
  return (
    <LessonBoundary>
      <LessonComponent />
    </LessonBoundary>
  );
}
