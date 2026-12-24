/** Glossary terms explained at the top of the home page. See ./wizard.ts. */

import type { PageTerm } from "../jargon";

export const cloudServer: PageTerm = {
  key: "cloud-server",
  term: "Cloud Server",
  short: "A computer running 24/7 in a data center that you access remotely",
  long: 'A cloud server is essentially the same idea as a VPS: a computer you rent that lives in a specialized facility and that you control over the internet. "Cloud" just means you don\'t manage the physical hardware yourself. You rent computing power from a provider, and you can access it from anywhere. Major cloud providers include AWS (Amazon Web Services), Google Cloud, and Microsoft Azure for enterprise use, while OVH and Contabo offer excellent value for individual developers. Prices range from around $10/month for a capable VPS to thousands for large, enterprise-grade systems.',
  analogy:
    "Imagine renting a really powerful computer that lives in a building specifically designed for computers: perfect climate control so nothing overheats, backup power generators so it never turns off, super-fast internet connections, and 24/7 security guards. You can access this computer from your laptop at a coffee shop, from your phone on a train, or from a friend's computer across the world. The computer is always there, always on, waiting for your commands.",
  why: "Cloud servers give you access to powerful computing resources without buying, housing, or maintaining physical hardware. You don't need a server closet in your home. You don't need to replace failed hard drives. You don't need to worry about power outages. For AI coding assistants, cloud servers provide the consistent, stable environment these tools need to work reliably. And if you mess something up badly, you can delete the whole server and create a fresh one in minutes.",
  related: ["vps", "ssh", "ubuntu"],
};

export const claudeCode: PageTerm = {
  key: "claude-code",
  term: "Claude Code",
  short: "Anthropic's AI coding assistant that runs in your terminal and can edit your files",
  long: "Claude Code is an AI coding assistant made by Anthropic (the company behind Claude). Unlike chatbot interfaces where you copy and paste code back and forth, Claude Code runs directly in your terminal and can read your project files, write new code, edit existing files, run programs to test things, and search the web for information. When you give it a task like 'add a password reset feature,' it explores your project to understand how it's structured, writes the necessary code across potentially multiple files, and can run tests to verify the changes work. It's designed for substantial tasks, not just quick questions. By default Claude Code asks for your permission before making changes; ACFS's vibe-mode `cc` shortcut turns those prompts off (safe-mode installs keep them), and DCG still blocks destructive commands.",
  analogy:
    "Most AI chatbots are like texting a smart friend for coding advice: they give you suggestions, but you still have to do everything yourself. Claude Code is more like having a developer join a video call where they can see your screen and you can say 'go ahead and make that change.' They understand your project, make the edits directly, and you can review what they did. The difference is between receiving instructions and receiving completed work.",
  why: "Claude Code is one of the primary AI assistants in the Agent Flywheel setup. It's known for producing high-quality code and being able to handle complex, multi-step tasks. When you have substantial work to do (implementing features, fixing complex bugs, restructuring code), Claude Code can often complete it with minimal guidance. The installer sets it up so you can start using it immediately after setup completes.",
  related: ["ai-agents", "codex", "antigravity-cli", "agentic"],
};

export const codex: PageTerm = {
  key: "codex",
  term: "Codex CLI",
  short: "OpenAI's command-line coding assistant",
  long: "Codex CLI is OpenAI's terminal-based coding assistant, built on the same AI technology that powers ChatGPT. Like Claude Code, it runs in your terminal and can understand your project, write code, run commands, and help with development tasks. It integrates directly into your workflow, meaning you don't have to copy and paste back and forth. Different AI models have different strengths; some excel at certain types of problems or coding styles. Having Codex available alongside Claude Code gives you options when one approach isn't working or when you want a second opinion on a complex problem.",
  analogy:
    "If Claude Code is like having one brilliant developer available to help, Codex is like having a second brilliant developer from a different background. They might approach problems differently, have different knowledge, or excel at different types of tasks. Having both available means you can get diverse perspectives and choose the best solution.",
  why: "Having multiple AI assistants gives you flexibility. Sometimes one model produces better results for a particular task, or you want to compare approaches. The Agent Flywheel installs Codex alongside Claude Code so you can easily switch between them or even use them on different parts of a project.",
  related: ["ai-agents", "claude-code", "antigravity-cli"],
};

export const antigravityCli: PageTerm = {
  key: "antigravity-cli",
  term: "Antigravity CLI",
  short: "Google's current terminal coding assistant, launched with agy",
  long: "Antigravity CLI is Google's current command-line coding agent. In this setup it launches through the `agy` command, with ACFS pinning the model to Gemini 4 Neon (XHigh), always-proceed tool permissions in vibe mode (review prompts plus --sandbox in safe mode), terminal rendering, telemetry off, and the DCG destructive-command guard wired in before each shell command. It replaces the retired Gemini CLI for new work while keeping old Gemini history readable through legacy tooling.",
  analogy:
    "If Claude Code and Codex are two senior developers with different instincts, Antigravity is the Google-side third reviewer. It is most useful when you want another model family to inspect a plan, challenge assumptions, or work through a large codebase from a different angle.",
  why: "Having multiple AI assistants gives you flexibility. Antigravity provides the Google/Gemini model family as the third default agent in the Agent Flywheel setup, so you can compare approaches or assign different agents to parallel work.",
  related: ["ai-agents", "claude-code", "codex", "gemini-cli"],
};

export const openSource: PageTerm = {
  key: "open-source",
  term: "Open-source",
  short: "Software whose code is publicly available for anyone to inspect, use, and improve",
  long: "Open-source software makes its underlying code freely available to the public. Unlike proprietary software where the code is secret, open-source projects are transparent: you can see how they work, modify them, and share your changes. This collaborative model has produced world-class tools like Linux, Git, and countless development libraries. Open-source projects are maintained by communities of users who contribute improvements.",
  analogy:
    "Open-source is like a recipe that anyone can read, cook from, modify, and share. A restaurant might keep its recipes secret, but open-source is like a community cookbook where everyone contributes their best recipes. No secrets, no license fees, and if you want to add more garlic, you're free to fork off and make your own version.",
  why: "All tools in the Agent Flywheel are open-source. This matters for several reasons: (1) Security: you can verify the code isn't malicious, (2) Cost: there are no license fees, (3) Longevity: even if the original author disappears, the community can continue maintaining it, (4) Customization: if something doesn't work for you, you or others can fix it. Open-source is the foundation of modern software development.",
  related: ["linux"],
};
