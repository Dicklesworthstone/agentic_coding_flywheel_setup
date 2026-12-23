import { ArrowRight } from "lucide-react";
import type { Metadata } from "next";
import Link from "next/link";
import type { CSSProperties, ReactNode } from "react";
import { CommandCard } from "@/components/command-card";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Footer } from "@/components/home/story";
import story from "@/components/home/story.module.css";
import { CopyButton } from "@/components/ui/copy-button";
import { Prompt } from "@/components/ui/prompt";
import { COMPLETE_GUIDE_MODELS as MODELS } from "@/lib/complete-guide";
import { VPS_TOP_PICK } from "@/lib/vpsProviders";
import { Library } from "./library";
import { getPrompt, PROMPT_COUNT } from "./prompts";
import { Run, type Stage } from "./run";
import styles from "./workflow.module.css";

export const metadata: Metadata = {
  title: "The Workflow",
  description:
    "How I build software with a room full of coding agents: argue over the plan, cut it into beads, let the swarm build it, and have the agents check each other. Every prompt is here to copy.",
  alternates: { canonical: "/workflow" },
};

const STAGES: Stage[] = [
  { id: "plan", name: "Plan", about: "Four models write one each", hex: "#19dfe8" },
  { id: "beads", name: "Beads", about: "The best plan, cut up small", hex: "#6f9bff" },
  { id: "swarm", name: "Swarm", about: "Agents take a bead at a time", hex: "#b98aff" },
  { id: "review", name: "Review", about: "They check each other", hex: "#ff7acb" },
  { id: "ship", name: "Ship", about: "Then round again tomorrow", hex: "#ffb04a" },
];

/** What I line up for Codex before I walk away. */
const QUEUE: { say: string; key?: string }[] = [
  { say: "Find what could be better.", key: "scrutinize_ui" },
  { say: "Turn that into beads.", key: "create_beads" },
  { say: "Go over the beads again.", key: "improve_beads" },
  { say: "Build them.", key: "work_on_beads" },
  { say: "Keep going. I send this one twice, in case it stops to ask." },
  { say: "Reread it all with fresh eyes.", key: "fresh_review" },
  { say: "Commit it and push.", key: "git_commit" },
];

const SERVICES = [
  { name: "Cloudflare", about: "Domains, DNS and caching", tool: "wrangler" },
  { name: "Vercel", about: "Where the site runs", tool: "vercel" },
  { name: "Supabase", about: "Database, sign-in and files", tool: "supabase" },
  { name: "Google Cloud", about: "Analytics. My installer leaves this one to you.", tool: "gcloud" },
];

const STACK = [
  { name: "Next.js 16", about: "with React 19 and the App Router" },
  { name: "TypeScript", about: "in strict mode" },
  { name: "Tailwind CSS", about: "for styling" },
  { name: "Framer Motion", about: "for animation" },
  { name: "TanStack", about: "for queries, tables and forms" },
  { name: "Supabase", about: "for Postgres, sign-in and storage" },
  { name: "Drizzle", about: "for typed database queries" },
  { name: "Vercel AI SDK", about: "for anything that calls a model" },
];

const tint = (hex: string) => ({ "--c": hex }) as CSSProperties;

function Code({ children }: { children: ReactNode }) {
  return <code className={home.code}>{children}</code>;
}

/** One stage of the run: what it's for on the left, and how to do it on the right. */
function Phase({ stage, title, about, note, children }: { stage: Stage; title: ReactNode; about: ReactNode; note: ReactNode; children: ReactNode }) {
  return (
    <section id={stage.id} className={`${home.section} ${styles.phase}`} style={tint(stage.hex)} aria-labelledby={`${stage.id}-title`}>
      <div className={styles.about}>
        <span aria-hidden="true" className={styles.bead} />
        <h2 id={`${stage.id}-title`} className={home.title}>
          {title}
        </h2>
        <p className={home.lede}>{about}</p>
        <p className={styles.note}>{note}</p>
      </div>
      <ol className={styles.steps}>{children}</ol>
    </section>
  );
}

function Step({ title, prompt, children }: { title: string; prompt?: string; children?: ReactNode }) {
  const entry = prompt ? getPrompt(prompt) : undefined;
  return (
    <li>
      <h3>{title}</h3>
      {children}
      {entry && <Prompt text={entry.text} name={entry.name} />}
    </li>
  );
}

/** Commands and what each one does. */
function Commands({ rows }: { rows: [command: string, about: string][] }) {
  return (
    <dl className={styles.commands}>
      {rows.map(([command, about]) => (
        <div key={command}>
          <dt>{command}</dt>
          <dd>{about}</dd>
        </div>
      ))}
    </dl>
  );
}

export default function WorkflowPage() {
  const [plan, beads, swarm, review, ship] = STAGES;
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <Run stages={STAGES}>
          <h1>
            <span>One idea rolls in.</span> <span className={home.spectrum}>Finished code rolls out.</span>
          </h1>
          <p className={home.lede}>
            This is how I build everything now, from the first rough idea to the release. It&apos;s five
            stages, and all {PROMPT_COUNT} prompts I paste along the way are here for you to copy.
          </p>
        </Run>

        <Phase
          stage={plan}
          title={
            <>
              Argue about the plan, <span className={home.spectrum}>not the code.</span>
            </>
          }
          about="It's a lot easier and faster to operate in plan space, before anything has been built. So nobody writes a line of code until the plan is good."
          note="It takes an hour or two, and the models do most of it without you. You end up with a plan that often runs past 5,000 lines."
        >
          <Step title="Describe it to the lead">
            <p>
              Open Claude Code, pick {MODELS.leadPlanner} with <Code>/model</Code> and set{" "}
              <Code>/effort xhigh</Code>. Tell it what you want to build, what it should be like to
              use, what it has to work with, and which of your earlier projects to model it on. Then
              ask for a complete plan. This session leads the project from here on.
            </p>
          </Step>
          <Step title="Get some rivals">
            <p>
              Give the same request to {MODELS.gptPro} in{" "}
              <a href="https://chatgpt.com" target="_blank" rel="noopener noreferrer" className={home.link}>
                {MODELS.gptProSurface}
              </a>{" "}
              (any ChatGPT Pro plan has it), to {MODELS.openaiPlanner} in Codex, and to{" "}
              {MODELS.antigravity} in Antigravity. Don&apos;t show any of them the other plans. Each
              family of models has its own tastes and blind spots, so the plans come out very
              different.
            </p>
          </Step>
          <Step title="Merge the best of all of them" prompt="combine_plans">
            <p>
              Paste the rival plans into the lead under this. Then do it again: I had mine go over
              everything two more times, and it found a few small oversights on each pass.
            </p>
          </Step>
          <Step title="Send it back to GPT Pro">
            <p>
              Paste the merged plan into a new {MODELS.gptPro} conversation and ask for its best
              revisions as git-diff style changes, with the reason for each. Give those to the lead
              and have it work them in, telling you which ones it agrees with and which it rejects.
            </p>
            <p>
              Start a new conversation every round. A simple plan settles down after about five. I
              usually do at least 8 to 10, and stop when all that&apos;s left is nitpicking.
            </p>
          </Step>
          <Step title="Ask for a hundred ideas" prompt="100_ideas">
            <p>
              You only see the ten best, and having to think of a hundred is what makes those good.
              Do it three times or more, because the best ideas build on each other.
            </p>
          </Step>
        </Phase>

        <Phase
          stage={beads}
          title={
            <>
              Cut it into <span className={home.spectrum}>beads.</span>
            </>
          }
          about="A bead is a task that knows why it exists and what has to be finished before it. That's what lets a lot of agents work at once: nobody starts on something that isn't ready."
          note="Put everything an agent will need in the bead itself. Once they're done, nobody should have to go back to the plan. My CASS project came to 347 beads, and SLB to 76."
        >
          <Step title="Open a session for the project">
            <CommandCard command="ntm spawn myproject --cc=1" runLocation="vps" />
            <p>That&apos;s a tmux session with one Claude Code agent in it. The rest join later.</p>
          </Step>
          <Step title="Turn the plan into beads" prompt="create_beads">
            <p>
              Send this to {MODELS.leadPlanner} with the final plan. It writes every bead with{" "}
              <Code>br</Code>, along with what depends on what.
            </p>
          </Step>
          <Step title="Go over them again" prompt="improve_beads">
            <p>
              Fixing a bead takes seconds. Fixing the code that came out of a bad one doesn&apos;t. So
              I send this again and again, until it stops finding anything worth changing.
            </p>
          </Step>
          <Step title="See what's ready to start">
            <Commands
              rows={[
                ["bv --robot-triage", "What to do first, and why. Start with this one."],
                ["br ready", "Every bead that isn't waiting on another"],
                ["br blocked", "The ones that are"],
                ["br stats", "How far along you are"],
              ]}
            />
            <p>
              <Code>bv</Code> ranks beads by how much other work each one is holding up. Agents use
              it too.
            </p>
          </Step>
        </Phase>

        <Phase
          stage={swarm}
          title={
            <>
              Fill the room <span className={home.spectrum}>with agents.</span>
            </>
          }
          about="Claude Code, Codex and Antigravity all work at the same time, each on its own bead, and write to each other through Agent Mail. That's how CASS got about 11,000 lines in five hours, with 204 commits and 151 passing tests."
          note="Watch out for communication purgatory, where they all talk and nothing gets built. An agent that's waiting for an answer should take another bead."
        >
          <Step title="Bring in the others">
            <CommandCard command="ntm add myproject --cc=3 --cod=2 --agy=2" runLocation="vps" />
            <p>
              With the one you already have, that&apos;s eight: four Claude Code, two Codex and two
              Antigravity. I like Claude for tasteful code, Codex for long stretches on its own, and
              Antigravity for reviews.
            </p>
          </Step>
          <Step title="Send each of them this" prompt="new_agent" />
          <Step title="Let them sort it out">
            <p>They claim work, keep off each other&apos;s files and leave messages with these:</p>
            <Commands
              rows={[
                ["br update ID --status=in_progress", "I'm on this one"],
                ["br close ID", "It's finished"],
                ["file_reservation_paths", "Nobody else touch these files"],
                ["send_message, fetch_inbox", "Agent Mail"],
              ]}
            />
          </Step>
          <Step title="Keep the guards on">
            <p>
              DCG stops a destructive command before it runs. For the really dangerous ones, like
              deleting a Kubernetes node, SLB holds the command until reviewers in other sessions have
              approved it.
            </p>
          </Step>
        </Phase>

        <Phase
          stage={review}
          title={
            <>
              Make them check <span className={home.spectrum}>each other.</span>
            </>
          }
          about="Agents miss things on the first pass, just like people do. They're also very good at finding what they missed, as long as you ask."
          note={
            <>
              Turn <Code>/effort max</Code> on for the big ones, like the interface and the database.
              Afterwards <Code>cm</Code> turns what they learned into rules, so the next session starts
              out knowing it.
            </>
          }
        >
          <Step title="First, their own work" prompt="fresh_review">
            <p>Send this after every stretch of coding, and again until it comes back with nothing.</p>
          </Step>
          <Step title="Then everybody else's" prompt="check_other_agents">
            <p>A different agent has no attachment to the code, so it sees different problems.</p>
          </Step>
          <Step title="How it feels to use" prompt="scrutinize_ui" />
          <Step title="What a scanner can see" prompt="apply_ubs">
            <p>UBS is my bug scanner. Some of what it reports won&apos;t be real, which is why this says to check.</p>
          </Step>
          <Step title="What isn't tested yet" prompt="create_tests">
            <p>The tests are what let you leave them alone later, so don&apos;t skip this one.</p>
          </Step>
        </Phase>

        <Phase
          stage={ship}
          title={
            <>
              Ship it, and <span className={home.spectrum}>leave it to them.</span>
            </>
          }
          about="Don't edit files by hand while the agents are working. Your changes and theirs will collide. Tell one of them what you want instead."
          note="Everything they said to each other stays in Agent Mail, and bv can show you the beads as they were on any earlier commit. So you can always find out how something happened."
        >
          <Step title="Give one agent the commits" prompt="git_commit">
            <p>With several agents working, I send this every 15 to 20 minutes.</p>
          </Step>
          <Step title="Then the release" prompt="gh_flow" />
        </Phase>

        <section className={home.section} aria-labelledby="daily">
          <h2 id="daily" className={`${home.title} max-w-[62rem]`}>
            Every project moves forward, <span className={home.spectrum}>every day.</span>
          </h2>
          <p className={home.lede}>
            Even the ones I&apos;m too busy to think about. I run this on eight or more projects a day,
            and it keeps three machines busy around the clock.
          </p>
          <ol className={styles.day}>
            <li style={tint("#19dfe8")}>
              <h3>Sit down</h3>
              <p>
                Get back to your agents with <Code>ntm attach myproject</Code>. They&apos;re where you
                left them.
              </p>
            </li>
            <li style={tint("#b98aff")}>
              <h3>Send each one a prompt</h3>
              <p>
                <a href="#randomly_inspect" className={home.link}>
                  Poke around at random
                </a>{" "}
                and{" "}
                <a href="#check_other_agents" className={home.link}>
                  check the other agents
                </a>{" "}
                always find something.
              </p>
            </li>
            <li style={tint("#ffb04a")}>
              <h3>Walk away</h3>
              <p>Come back in three hours or more. If one of them made a mistake, another has probably fixed it.</p>
            </li>
          </ol>
          <p className={styles.caution}>
            This is only safe with good tests, both unit tests and end-to-end ones. They&apos;re what
            stops an agent from quietly breaking something while you&apos;re out.
          </p>
        </section>

        <section className={`${home.section} ${styles.queued}`} aria-labelledby="queue">
          <div>
            <h2 id="queue" className={home.title}>
              Or line up <span className={home.spectrum}>the whole afternoon.</span>
            </h2>
            <p className={home.lede}>
              Codex keeps a queue. Send it several messages and it does them one at a time, each when
              the last is finished. So I send all of these at once, and it improves the project for
              hours without me.
            </p>
            <p className={styles.note}>
              It has to be Codex. Send Claude Code a message while it&apos;s working and it joins the
              job in progress, so give Claude these one by one.
            </p>
          </div>
          <ol className={styles.queue}>
            {QUEUE.map(({ say, key }, i) => (
              <li key={say} style={{ "--i": i } as CSSProperties}>
                <span>{say}</span>
                <CopyButton text={key ? getPrompt(key).text : "proceed"} label="Copy" name={key ? getPrompt(key).name : "proceed"} />
              </li>
            ))}
          </ol>
        </section>

        <section className={home.section} aria-labelledby="models">
          <h2 id="models" className={`${home.title} max-w-[60rem]`}>
            Which model <span className={home.spectrum}>for what?</span>
          </h2>
          <div className={story.facts}>
            <p>
              <b>The hard thinking</b>
              {MODELS.claudeExecutor} at xhigh effort, or {MODELS.codexExecutor} the way{" "}
              <Code>cod</Code> starts it. That&apos;s for picking at the interface, checking the
              database, and anything that would be expensive to get wrong.
            </p>
            <p>
              <b>The everyday work</b>
              The same two at high effort. They&apos;re quicker that way, and plenty good enough for
              fixing bugs, working through beads and rereading their own code.
            </p>
            <p>
              <b>The chores</b>
              Whatever you have. Checking mail, rereading <Code>AGENTS.md</Code> and committing
              don&apos;t need a clever model.
            </p>
          </div>
        </section>

        <section className={`${home.section} ${styles.libraryTop}`} aria-labelledby="library">
          <h2 id="library" className={`${home.title} max-w-[60rem]`}>
            All {PROMPT_COUNT} prompts, <span className={home.spectrum}>word for word.</span>
          </h2>
          <p className={home.lede}>
            Put them in <Code>~/.config/ntm/command_palette.md</Code> and run <Code>ntm bind</Code>.
            From then on F6 opens the list, and a number key picks which agents get the one you chose.
            I keep a small programmable keypad next to each machine, about $60 on Temu, so my favorites
            are one button each.
          </p>
        </section>
        <Library />

        <section className={home.section} aria-labelledby="needs">
          <h2 id="needs" className={`${home.title} max-w-[60rem]`}>
            What you need <span className={home.spectrum}>before you start.</span>
          </h2>
          <p className={home.lede}>
            A 64 GB server is about ${VPS_TOP_PICK.recommended.priceUSD} a month. The agents need
            subscriptions too: Claude Max at $200 a month, ChatGPT Pro from $100, and a Google account
            for Antigravity. Start with one of each and add more as they earn their keep. Flat out,
            it&apos;s three machines or more, with five Claude Max, five ChatGPT Pro and three Google
            accounts between them.
          </p>
          <div className={styles.needs}>
            <div>
              <h3>Sign in to everything</h3>
              <CommandCard command="acfs services-setup" runLocation="vps" />
              <p>
                My installer can&apos;t do this part for you, because the accounts are yours. This
                walks you through signing in to the agents and to the services I put most projects on.
              </p>
              <dl className={styles.commands}>
                {SERVICES.map((service) => (
                  <div key={service.name}>
                    <dt>{service.name}</dt>
                    <dd>
                      {service.about} <Code>{service.tool}</Code>
                    </dd>
                  </div>
                ))}
              </dl>
              <p>
                Some Supabase projects only offer their database over IPv6. If your server only has
                IPv4, use the address of Supabase&apos;s pooler instead.
              </p>
            </div>
            <div>
              <h3>Pick tools with types</h3>
              <p>
                Agents write better code when the types tell them they&apos;ve got it wrong. For a new
                website, this is what I reach for:
              </p>
              <ul className={styles.stack}>
                {STACK.map((part) => (
                  <li key={part.name}>
                    <b>{part.name}</b> {part.about}
                  </li>
                ))}
              </ul>
            </div>
          </div>
        </section>

        <section className={story.finale} aria-labelledby="go">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="go" className={`${home.title} max-w-[56rem]`}>
            Got an idea? <span className={home.spectrum}>Roll it in.</span>
          </h2>
          <p className={home.lede}>
            If you don&apos;t have a server yet, the wizard gets you one with all of this on it in about
            30 minutes.
          </p>
          <div className="mt-10 grid justify-items-center gap-7">
            <Link href="/wizard/os-selection" className={home.cta}>
              <span>
                Start the Wizard
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
            <Link href="/complete-guide" className={home.link}>
              Or read the complete guide
            </Link>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
