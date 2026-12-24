/**
 * Glossary terms that the wizard's headings explain in place, so every step
 * loads them. A term explained inside a page lives in one of the files in this
 * folder, and a page only loads the ones it uses; lib/jargon.ts has the rest.
 */

import type { PageTerm } from "../jargon";

export const vps: PageTerm = {
  key: "vps",
  term: "VPS",
  short: "Virtual Private Server, a remote computer you rent by the hour or month",
  long: "A VPS (Virtual Private Server) is a computer that you rent from a company, but instead of being delivered to your house, it lives in a specialized building called a data center. You never touch it physically; instead, you connect to it over the internet and control it by typing commands, just as if you were sitting in front of it. The 'virtual' part means the physical machine is shared with other customers, but you each get your own isolated section that acts like a completely separate computer. You have full control over your section: you can install any software, run programs 24/7, and restart it whenever you want. Unlike your laptop which you close and carry around, a VPS stays on continuously, connected to very fast internet, ready to work. I recommend OVH and Contabo because they're such good value: you can get a capable VPS for around $10-25/month.",
  analogy:
    "Think of it like renting an apartment instead of buying a house. You get your own private space (your VPS) inside a large building (the data center). Someone else handles the electricity, internet connection, physical security, and maintenance of the building. You just move in and use your space however you want. You can decorate it (install software), have guests over (run services others can access), and leave your appliances running 24/7 (keep programs running continuously). If the building's power goes out, backup generators kick in automatically, something you probably don't have at home.",
  why: "I use a VPS because coding agents work best on a computer that's always on and has plenty of memory and CPU. Your laptop could technically work, but it has drawbacks: it sleeps when you close it, its internet connection varies as you move around, and you need it for other things. A VPS gives you a dedicated workspace that keeps running even when your laptop is off. Your AI assistants can work through the night while you sleep. And if something goes wrong, you can wipe the VPS and start fresh without affecting your personal computer at all.",
  related: ["ssh", "cloud-server", "ubuntu"],
};

export const ssh: PageTerm = {
  key: "ssh",
  term: "SSH",
  short: "Secure Shell, the encrypted tunnel you use to control remote computers",
  long: "SSH (Secure Shell) is the standard way to securely log into and control a remote computer over the internet. When you 'SSH into' your cloud server, you get a text session where you can type commands as if you were sitting at that server's keyboard. The \"Secure\" part matters: the contents of the session are encrypted, so people on the network can't read what you type or what the server sends back. (They can still see that you connected to a server, just not the content.) An SSH command typically looks like 'ssh ubuntu@203.0.113.10', which means 'connect to the computer at address 203.0.113.10 as the user named ubuntu.'",
  analogy:
    "Think of SSH like the lock icon (HTTPS) in your browser, but for a remote command line. You and the server can talk freely, and outsiders can't read the conversation.",
  why: "SSH is how you'll control your cloud server. Without SSH, you'd have no way to interact with a computer that's physically in a building hundreds of miles away. It's been the industry standard for over 25 years because it just works: it's simple to use, incredibly secure, and supported everywhere. When the wizard asks you to 'SSH into your server,' it's asking you to use this secure connection to start typing commands on your new cloud server.",
  related: ["terminal", "vps", "bash"],
};

export const aiAgents: PageTerm = {
  key: "ai-agents",
  term: "AI Agents",
  short: "AI programs that can take actions to complete tasks on their own",
  long: "AI agents are programs that combine large AI models (the technology behind ChatGPT, Claude, etc.) with the ability to take actions in the real world: writing and modifying code, creating and editing files, running programs, searching the internet, and more. The word 'agent' emphasizes that these programs have agency; they can decide what to do next based on results, recover when something goes wrong, and pursue multi-step goals. For example, if you ask an AI agent to 'add user authentication to this application,' it might: search the codebase to understand its structure, decide which authentication approach fits best, write the necessary code across potentially multiple files, and can run tests to verify the changes work. It's designed for substantial tasks, not just quick questions. By default Claude Code asks for your permission before making changes; ACFS's vibe-mode `cc` shortcut turns those prompts off (safe-mode installs keep them), and DCG still blocks destructive commands.",
  analogy:
    "Regular AI is like a brilliant consultant who sits in a chair and answers questions. AI agents are like that same brilliant consultant, but now they can get up, walk around your office, use your computer, look through your files, and actually do work. They still need your guidance on what work to do, but they can execute tasks independently rather than just advising you on how to do them yourself.",
  why: "AI agents are the core of what this setup enables. Once your cloud server is configured with these tools, AI agents can work on your projects: writing code, fixing problems, running tests, and building features. You become like a manager directing a team, deciding priorities and reviewing work, rather than doing every task personally. This doesn't replace understanding what's being built; you're deeply involved in guiding and reviewing. But the agents handle execution.",
  related: ["agentic", "claude-code", "codex", "antigravity-cli"],
};

export const rootUser: PageTerm = {
  key: "root-user",
  term: "Root User",
  short: "The superuser account with unlimited control over a Linux system",
  long: "The root user (also called 'superuser') has complete control over a Linux system: it can modify any file, install any software, and change any setting. Root access is powerful but dangerous; a mistake as root can break your entire system. That's why the installer switches to a regular 'ubuntu' user for day-to-day work, only using root powers when absolutely necessary.",
  analogy:
    "Like the master key to a building. The janitor with the master key can open any door, but you wouldn't use it for everyday access since it's too risky if it gets lost or misused.",
  why: "The installer runs as root to set everything up, then creates a safer 'ubuntu' user for your actual work. This follows security best practices.",
  related: ["sudo", "ubuntu-user"],
};
