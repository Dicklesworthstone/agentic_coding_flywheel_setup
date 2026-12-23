/**
 * Every prompt on /workflow, word for word. `key` is what I call it in NTM's
 * command palette, and its id on the page.
 */

export interface PromptEntry {
  key: string;
  name: string;
  about: string;
  text: string;
}

export interface PromptGroup {
  id: string;
  title: string;
  prompts: PromptEntry[];
}

export const PROMPT_GROUPS: PromptGroup[] = [
  {
    id: "prompts-plan",
    title: "Plan it",
    prompts: [
      {
        key: "combine_plans",
        name: "Combine the plans",
        about: "Takes the best parts of the rival plans and works them into yours.",
        text: `I asked 3 competing LLMs to do the exact same thing and they came up with pretty different plans which you can read below. I want you to REALLY carefully analyze their plans with an open mind and be intellectually honest about what they did that's better than your plan. Then I want you to come up with the best possible revisions to your plan (you should simply update your existing document for your original plan with the revisions) that artfully and skillfully blends the "best of all worlds" to create a true, ultimate, superior hybrid version of the plan that best achieves our stated goals and will work the best in real-world practice to solve the problems we are facing and our overarching goals while ensuring the extreme success of the enterprise as best as possible; you should provide me with a complete series of git-diff style changes to your original plan to turn it into the new, enhanced, much longer and detailed plan that integrates the best of all the plans with every good idea included (you don't need to mention which ideas came from which models in the final revised enhanced plan):`,
      },
      {
        key: "100_ideas",
        name: "Think of a hundred",
        about: "Has it come up with a hundred ideas and show you only the best ten.",
        text: `OK so now I want you to come up with your top 10 most brilliant ideas for adding extremely powerful and cool functionality that will make this system far more compelling, useful, intuitive, versatile, powerful, robust, reliable, etc for the users. Use /effort max. But be pragmatic and don't think of features that will be extremely hard to implement or which aren't necessarily worth the additional complexity burden they would introduce. But I don't want you to just think of 10 ideas: I want you to seriously think hard and come up with one HUNDRED ideas and then only tell me your 10 VERY BEST and most brilliant, clever, and radically innovative and powerful ideas.`,
      },
      {
        key: "create_beads",
        name: "Create the beads",
        about: "Turns the finished plan into tasks that carry their own background.",
        text: `OK so please take ALL of that and elaborate on it more and then create a comprehensive and granular set of beads for all this with tasks, subtasks, and dependency structure overlaid, with detailed comments so that the whole thing is totally self-contained and self-documenting (including relevant background, reasoning/justification, considerations, etc.-- anything we'd want our "future self" to know about the goals and intentions and thought process and how it serves the over-arching goals of the project.) Use the \`br\` tool repeatedly to create the actual beads. Use /effort max.`,
      },
      {
        key: "improve_beads",
        name: "Improve the beads",
        about: "Goes back over every bead while changing one is still cheap.",
        text: `Check over each bead super carefully-- are you sure it makes sense? Is it optimal? Could we change anything to make the system work better for users? If so, revise the beads. It's a lot easier and faster to operate in "plan space" before we start implementing these things! Use /effort max.`,
      },
    ],
  },
  {
    id: "prompts-agents",
    title: "Start the agents",
    prompts: [
      {
        key: "new_agent",
        name: "Start a new agent",
        about: "Reads up on the project, says hello to the others and takes a bead.",
        text: `First read ALL of the AGENTS.md file and README.md file super carefully and understand ALL of both! Then use your code investigation agent mode to fully understand the code, and technical architecture and purpose of the project. Then register with MCP Agent Mail and introduce yourself to the other agents. Be sure to check your agent mail and to promptly respond if needed to any messages; then proceed meticulously with your next assigned beads, working on the tasks systematically and meticulously and tracking your progress via beads and agent mail messages. Don't get stuck in "communication purgatory" where nothing is getting done; be proactive about starting tasks that need to be done, but inform your fellow agents via messages when you do so and mark beads appropriately. When you're not sure what to do next, use the bv tool mentioned in AGENTS.md to prioritize the best beads to work on next; pick the next one that you can usefully work on and get started. Make sure to acknowledge all communication requests from other agents and that you are aware of all active agents and their names. Use /effort max.`,
      },
      {
        key: "introduce",
        name: "Introduce yourself",
        about: "Signs the agent up for Agent Mail before it does anything else.",
        text: `Before doing anything else, read ALL of AGENTS.md, then register with MCP Agent Mail and introduce yourself to the other agents.`,
      },
      {
        key: "check_mail",
        name: "Check the mail",
        about: "Reads its messages, answers them, and learns who else is working.",
        text: `Be sure to check your agent mail and to promptly respond if needed to any messages, and also acknowledge any contact requests; make sure you know the names of all active agents using the MCP Agent Mail system.`,
      },
      {
        key: "start_with_mail",
        name: "Mail first, then work",
        about: "Clears its messages, then gets on with its next bead.",
        text: `Be sure to check your agent mail and to promptly respond if needed to any messages; then proceed meticulously with your next assigned beads, working on the tasks systematically and meticulously and tracking your progress via beads and agent mail messages. Don't get stuck in "communication purgatory" where nothing is getting done; be proactive about starting tasks that need to be done, but inform your fellow agents via messages when you do so and mark beads appropriately. When you're really not sure what to do, pick the next bead that you can usefully work on and get started. Make sure to acknowledge all communication requests from other agents and that you are aware of all active agents and their names. Use /effort max.`,
      },
      {
        key: "read_investigate",
        name: "Read up on the project",
        about: "For an agent that needs to understand the code before it's any use.",
        text: `First read ALL of the AGENTS.md file and README.md file super carefully and understand ALL of both! Then use your code investigation agent mode to fully understand the code, and technical architecture and purpose of the project.`,
      },
      {
        key: "reread_agents",
        name: "Reread AGENTS.md",
        about: "The first thing to send after an agent's context has been compacted.",
        text: `Reread AGENTS.md so it's still fresh in your mind.`,
      },
    ],
  },
  {
    id: "prompts-work",
    title: "Keep them working",
    prompts: [
      {
        key: "work_on_beads",
        name: "Work through the beads",
        about: "Does what's left, in the order that makes sense.",
        text: `OK, so start systematically and methodically and meticulously and diligently executing those remaining beads tasks that you created in the optimal logical order! Don't forget to mark beads as you work on them.`,
      },
      {
        key: "next_bead",
        name: "Take the next bead",
        about: "Picks something useful, starts on it and tells the others.",
        text: `Pick the next bead you can actually do usefully now and start coding on it immediately; communicate what you're working on to your fellow agents and mark beads appropriately as you work. And respond to any agent mail messages you've received.`,
      },
      {
        key: "use_bv",
        name: "Ask bv what matters",
        about: "Finds the bead that will unblock the most, and starts there.",
        text: `Use bv with the robot flags (see AGENTS.md for info on this) to find the most impactful bead(s) to work on next and then start on it. Remember to mark the beads appropriately and communicate with your fellow agents.`,
      },
      {
        key: "analyze_beads",
        name: "Hand out the work",
        about: "One agent works out what each of the others should do, and tells them.",
        text: `Re-read AGENTS.md first. Then, can you try using bv to get some insights on what each agent should most usefully work on? Then share those insights with the other agents via agent mail and strongly suggest in your messages the optimal work for each one and explain how/why you came up with that using bv. Use /effort max.`,
      },
      {
        key: "do_all",
        name: "Do all of it",
        about: "For when it has listed what could be done and you want everything.",
        text: `OK, please do ALL of that now. Track work via br beads (no markdown TODO lists): create/claim/update/close beads as you go so nothing gets lost, and keep communicating via Agent Mail when you start/finish work.`,
      },
    ],
  },
  {
    id: "prompts-build",
    title: "Build and fix",
    prompts: [
      {
        key: "fix_bug",
        name: "Fix it for real",
        about: "Goes after the cause of a bug instead of covering it up.",
        text: `I want you to very carefully diagnose and then fix the root underlying cause of the bugs/errors shown here, but fix them FOR REAL, not a superficial "bandaid" fix! Here are the details:`,
      },
      {
        key: "create_tests",
        name: "Fill in the tests",
        about: "Finds what isn't tested and makes beads for it.",
        text: `Do we have full unit test coverage without using mocks/fake stuff? What about complete e2e integration test scripts with great, detailed logging? If not, then create a comprehensive and granular set of beads for all this with tasks, subtasks, and dependency structure overlaid with detailed comments.`,
      },
      {
        key: "build_ui_ux",
        name: "Build a better interface",
        about: "Sets the bar for how it should look and feel.",
        text: `I also want you to do a spectacular job building absolutely world-class UI/UX components, with an intense focus on making the most visually appealing, user-friendly, intuitive, slick, polished, "Stripe level" of quality UI/UX possible for this that leverages the good libraries that are already part of the project.`,
      },
      {
        key: "leverage_tanstack",
        name: "Look for a library",
        about: "Finds code that a TanStack library would do better.",
        text: `Ok I want you to look through the ENTIRE project and look for areas where, if we leveraged one of the many TanStack libraries (e.g., query, table, forms, etc), we could make part of the code much better, simpler, more performant, more maintainable, elegant, shorter, more reliable, etc.`,
      },
    ],
  },
  {
    id: "prompts-review",
    title: "Check the work",
    prompts: [
      {
        key: "fresh_review",
        name: "Look again with fresh eyes",
        about: "The agent rereads what it just wrote, looking for its own mistakes.",
        text: `Great, now I want you to carefully read over all of the new code you just wrote and other existing code you just modified with "fresh eyes" looking super carefully for any obvious bugs, errors, problems, issues, confusion, etc. Carefully fix anything you uncover.`,
      },
      {
        key: "check_other_agents",
        name: "Check the other agents",
        about: "Reviews everyone else's code, going well past the last commit.",
        text: `Ok can you now turn your attention to reviewing the code written by your fellow agents and checking for any issues, bugs, errors, problems, inefficiencies, security problems, reliability issues, etc. and carefully diagnose their underlying root causes using first-principle analysis and then fix or revise them if necessary? Don't restrict yourself to the latest commits, cast a wider net and go super deep! Use /effort max.`,
      },
      {
        key: "randomly_inspect",
        name: "Poke around at random",
        about: "Starts anywhere in the code, follows where it leads and fixes what's wrong.",
        text: `I want you to sort of randomly explore the code files in this project, choosing code files to deeply investigate and understand and trace their functionality and execution flows through the related code files which they import or which they are imported by. Once you understand the purpose of the code in the larger context of the workflows, I want you to do a super careful, methodical, and critical check with "fresh eyes" to find any obvious bugs, problems, errors, issues, silly mistakes, etc. and then systematically and meticulously and intelligently correct them. Be sure to comply with ALL rules in AGENTS.md.`,
      },
      {
        key: "scrutinize_ui",
        name: "Pick at the interface",
        about: "Uses the thing like a fussy customer and lists what could be better.",
        text: `Great, now I want you to super carefully scrutinize every aspect of the application workflow and implementation and look for things that just seem sub-optimal or even wrong/mistaken to you, things that could very obviously be improved from a user-friendliness and intuitiveness standpoint, places where our UI/UX could be improved and polished to be slicker, more visually appealing, and more premium feeling and just ultra high quality, like Stripe-level apps.`,
      },
      {
        key: "check_orm",
        name: "Check the database",
        about: "Reads the whole schema for mistakes in how the data is modeled.",
        text: `Now reread AGENTS.md, read your README.md, and then I want you to use /effort max to super carefully and critically read the entire data ORM schema/models and look for any issues or problems, conceptual mistakes, logical errors, or anything that doesn't fit your understanding of the business strategy and accepted best practices for the design and architecture of databases for these sorts of ecommerce/saas projects/companies.`,
      },
      {
        key: "apply_ubs",
        name: "Scan it for bugs",
        about: "Runs UBS and fixes everything it finds that's real.",
        text: `Read about the ubs tool in AGENTS.md. Now run UBS and investigate and fix literally every single UBS issue once you determine (after reasoned consideration and close inspection) that it's legit.`,
      },
      {
        key: "use_dcg",
        name: "Stay out of trouble",
        about: "Has it test anything destructive with DCG before running it.",
        text: `Before running any destructive command, use DCG to test it. If DCG blocks, propose a safer alternative and proceed only when explicitly approved. Also verify the hook is installed with dcg doctor.`,
      },
    ],
  },
  {
    id: "prompts-ship",
    title: "Ship it",
    prompts: [
      {
        key: "git_commit",
        name: "Commit everything",
        about: "Sorts the changes into sensible commits, writes them up and pushes.",
        text: `Now, based on your knowledge of the project, commit all changed files now in a series of logically connected groupings with super detailed commit messages for each and then push. Take your time to do it right. Don't edit the code at all. Don't commit obviously ephemeral files. Use /effort max.`,
      },
      {
        key: "gh_flow",
        name: "Do the release",
        about: "Everything GitHub needs, from the version number to the checksums.",
        text: `Do all the GitHub stuff: commit, deploy, create tag, bump version, release, monitor gh actions, compute checksums, etc.`,
      },
      {
        key: "complete_docs",
        name: "Finish the docs",
        about: "Finds what the docs site never explains, and explains it.",
        text: `Now I need you to look through the existing documentation in our docusaurus site here and look for the (many, many) instances of functionality in our project that are not described or explained at all yet (or explained inadequately) in the docusaurus site, and then create and expand the documentation in the site to cover these in an exhaustive, intuitive, helpful, useful, pragmatic way. Don't just make a dump of methods, parameters, etc. Add actually well-written narrative explaining what the stuff does, how it is organized, etc. to help another developer understand how it all works so that they can usefully contribute to the system.`,
      },
      {
        key: "improve_readme",
        name: "Say more in the README",
        about: "Adds what's missing without rewriting what's there.",
        text: `What else can we put in there to make the README longer and more detailed about what we built, why it's useful, how it works, the algorithms/design principles used, etc. This is incremental NEW content, not replacement for what is there already.`,
      },
    ],
  },
];

const BY_KEY = new Map(PROMPT_GROUPS.flatMap((group) => group.prompts).map((prompt) => [prompt.key, prompt]));

export function getPrompt(key: string): PromptEntry {
  const prompt = BY_KEY.get(key);
  if (!prompt) throw new Error(`No prompt called ${key}`);
  return prompt;
}

export const PROMPT_COUNT = BY_KEY.size;
