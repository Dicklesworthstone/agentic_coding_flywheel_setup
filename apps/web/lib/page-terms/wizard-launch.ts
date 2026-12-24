/** Glossary terms explained on the wizard's last page. See ./wizard.ts. */

import type { PageTerm } from "../jargon";

export const agentic: PageTerm = {
  key: "agentic",
  term: "Agentic",
  short: "AI that takes independent action rather than just answering questions",
  long: "Agentic AI goes beyond answering questions; it takes actions in the real world. Give it a goal ('fix this bug' or 'add a login page'), and it figures out the steps needed: read the relevant code, understand the problem, write a solution, test that it works, save the changes. This is a fundamental shift from AI as a question-answering tool to AI as a capable assistant that does work for you. The key difference is autonomy: instead of you making every decision and the AI just executing, the AI makes many intermediate decisions on its own. You stay in the loop for important choices, but the AI handles the routine problem-solving and execution.",
  analogy:
    "Traditional AI is like asking a knowledgeable friend for advice: 'What should I do about X?' They tell you, but you still have to do everything yourself. Agentic AI is like hiring a capable contractor: 'I want X done.' They figure out the steps, gather the materials, do the work, and come back with results. You're still the decision-maker, but you're operating at the level of goals rather than individual actions.",
  why: "Agentic AI is why this setup matters. Instead of spending hours writing code yourself with AI suggestions, you can describe what you want and let AI assistants build it while you focus on bigger-picture decisions. It's like having a team of skilled helpers who can execute while you direct. This doesn't mean you're not involved; you're deeply involved in deciding what to build and reviewing results, just not in every keystroke.",
  related: ["ai-agents", "claude-code", "codex"],
};

export const tmux: PageTerm = {
  key: "tmux",
  term: "tmux",
  short: "A tool that keeps your terminal sessions running even when you disconnect",
  long: "tmux (terminal multiplexer) solves a critical problem: normally, when you close a terminal or lose your internet connection, anything running in that terminal stops. If you're running a long installation and your WiFi blips, you have to start over. tmux fixes this by running your terminal sessions inside a persistent container on the server itself. You can disconnect (intentionally or accidentally), reconnect hours later, and find everything exactly as you left it, still running. Beyond persistence, tmux also lets you split your terminal into multiple sections (called panes) so you can see several things at once: perhaps an AI assistant in one pane, its output logs in another, and a file editor in a third. You can create multiple tabs (called windows) for different tasks. And you can switch between these sessions at will.",
  analogy:
    "Think of tmux like leaving your work open on your desk at the office. You can go home (disconnect), come back later, and everything is still exactly where you left it, notes, processes, and all. A normal terminal connection is more like a phone call: if it drops, it's over.",
  why: "tmux is essential for AI coding assistants because they often run tasks that take hours. Without tmux, you'd have to sit and watch, keeping your connection stable the whole time. With tmux, you can start multiple AI assistants, close your laptop, go to dinner, and come back to find them still working. If one assistant finishes and you want to give it new instructions, it's right there waiting. The installer sets up tmux so you get this persistence automatically.",
  related: ["terminal", "ntm"],
};

export const git: PageTerm = {
  key: "git",
  term: "Git",
  short: "Version control that tracks every change to your code and lets you undo mistakes",
  long: "Git is a version control system that tracks every change you make to your project files. Imagine writing a document and having an automatic save after every paragraph, where each save remembers exactly what the document looked like at that moment, who made the change, when they made it, and a note about why. With Git, you can go back to any of these saved moments (called 'commits') at any time. If you break something, you can revert to a version from yesterday, last week, or last year. Git also enables multiple people (or multiple AI assistants!) to work on the same project simultaneously without overwriting each other's work. Created in 2005 by Linus Torvalds (who also created Linux), Git is now used by virtually every software company and developer in the world. GitHub, GitLab, and similar services provide cloud storage for Git projects.",
  analogy:
    'Think of Git like version history for an entire project. Each "commit" is a labeled snapshot: what changed, when, and why. You can compare snapshots, roll back to an earlier one, or create a separate line of work ("branch") to experiment safely and merge it back when it\'s ready.',
  why: "Git prevents disasters ('I accidentally deleted everything') because committed changes can be recovered from history. It enables collaboration because people (and agents) can work in parallel and merge changes. And for AI-assisted development specifically, it's a safety net: if an AI makes a change you don't like, you can review exactly what changed and revert cleanly.",
  related: ["lazygit", "repository", "github"],
};

export const lazygit: PageTerm = {
  key: "lazygit",
  term: "lazygit",
  short: "A friendlier way to use Git, with menus instead of commands",
  long: "lazygit is a visual, keyboard-driven interface for Git that runs inside your terminal. Instead of typing Git commands from memory and trying to visualize what's happening, lazygit shows you everything at once in organized panels: files you've changed, changes ready to be saved, your history of saves, and different versions you're working on. You navigate with the keyboard and perform common actions with single-key shortcuts. It makes version control feel concrete by turning it into a clear dashboard you can browse and operate.",
  analogy:
    "Using Git commands is like navigating a city by typing street addresses and turn-by-turn directions. Using lazygit is like having a visual map where you can see the whole city, click on your destination, and see the route highlighted. Both get you there, but the visual approach is much easier when you're learning or when the situation is complex.",
  why: "Git is powerful but has a steep learning curve. There are hundreds of commands with subtle differences, and it's easy to make mistakes. lazygit makes Git accessible by showing you what's happening instead of making you imagine it. AI coding assistants interact with Git constantly, and if you want to understand what they're doing or fix something they got wrong, lazygit helps you see and manage the situation visually.",
  related: ["git", "terminal", "repository"],
};

export const ripgrep: PageTerm = {
  key: "ripgrep",
  term: "ripgrep",
  short: "Lightning-fast search tool that finds text across thousands of files instantly",
  long: "ripgrep (you type 'rg' to use it) searches through all your files for any text pattern incredibly fast. You've probably used Ctrl+F (or Cmd+F on Mac) to search within a single document. ripgrep does the same thing but across your entire project, potentially thousands of files, in milliseconds. Type 'rg login' and it shows you every file that contains the word 'login', with the matching line, its line number, and a few lines of surrounding context so you understand what you're seeing. It's smart enough to skip irrelevant files (like downloaded dependencies or compiled output) automatically. ripgrep is written in Rust, a language known for producing extremely fast programs, which is why it can search so quickly.",
  analogy:
    "Imagine needing to find every mention of a name in a library with 10,000 books. Normally, you'd have to open each book and scan through it, which would take months. ripgrep is like a librarian with superhuman speed who can check every book in seconds and hand you a list of exact page numbers with the surrounding sentences for context. What was once impractical becomes instant.",
  why: "When working on code, you constantly need to find things: where is this function used? where is this error message defined? what files reference this configuration? Without fast search, these questions take minutes of clicking around. With ripgrep, they take seconds. AI coding assistants use ripgrep behind the scenes to quickly understand codebases. And when you want to find something yourself, 'rg something' gets you answers instantly.",
  related: ["fzf", "terminal"],
};

export const ntm: PageTerm = {
  key: "ntm",
  term: "NTM",
  short: "Named Tmux Manager, a control center for running multiple AI agents",
  long: "NTM (Named Tmux Manager) is a tool for organizing and managing multiple terminal sessions where AI agents are running. When you're working with several AI assistants simultaneously (perhaps one writing code, one running tests, one fixing bugs), keeping track of them becomes challenging. NTM provides a unified interface: you can see all your running sessions at a glance, switch between them instantly, and manage the whole operation from one place. It builds on top of tmux (the terminal persistence tool) by adding a layer of organization specifically designed for managing AI agent workflows.",
  analogy:
    "NTM is like air traffic control for AI agents. Instead of looking out the window and trying to spot planes (terminal windows scattered across your screen), you have a radar display showing all flights (agent sessions) with their status. You can communicate with any flight, see which ones are active, and keep everything organized even when many things are happening simultaneously.",
  why: "When running multiple AI agents, organization becomes critical. Without NTM, you'd have multiple terminal windows scattered around, possibly losing track of which agent is doing what. NTM prevents that chaos by giving you a single command center. You can start work, step away for hours, come back, and immediately see the status of all your agents and what they've accomplished.",
  related: ["tmux", "ai-agents", "parallel-agents"],
};
