/** Glossary terms explained inside the wizard's setup steps. See ./wizard.ts. */

import type { PageTerm } from "../jargon";

export const terminal: PageTerm = {
  key: "terminal",
  term: "Terminal",
  short: "A text-based interface to control your computer by typing commands",
  long: "The terminal (also called the command line, console, or command prompt) is a way to control your computer by typing text commands instead of clicking icons with a mouse. When you open a terminal, you see a mostly blank window with a blinking cursor waiting for you to type something. You type a command (like 'ls' to list files), press Enter, and the computer responds with text output. It might look intimidating at first, like something from an old movie about hackers, but it's actually incredibly powerful and, once you get used to it, often faster than clicking through folders and menus. Before graphical interfaces with icons and windows existed, the terminal was the only way to use a computer. It never went away because it's still the most efficient way to do many things.",
  analogy:
    "Instead of pointing and clicking at pictures (icons) on screen, you're having a text conversation with your computer. You type what you want in a specific format ('show me the files in this folder'), press Enter, and it responds in text. It's like texting with your computer rather than playing a point-and-click game. 'list all files' becomes 'ls', 'change to this folder' becomes 'cd foldername', and 'show me what's in this file' becomes 'cat filename'.",
  why: "AI coding assistants work primarily through the terminal because it's the most direct, precise way to tell a computer what to do. When you click icons, the computer has to interpret where you clicked and what you meant. With typed commands, there's no ambiguity. Commands can also be saved and replayed perfectly, which is how the automated installer works: it runs dozens of commands automatically that would take hours to click through manually. You don't need to master the terminal to use this setup; the wizard guides you through the exact commands to copy and paste.",
  related: ["bash", "zsh", "cli"],
};

export const ubuntu: PageTerm = {
  key: "ubuntu",
  term: "Ubuntu",
  short: "A popular, beginner-friendly version of Linux",
  long: "Ubuntu is one of the most popular versions ('distributions') of Linux. It's completely free, extremely well-documented, has a huge community ready to help with questions, and is the default choice on most cloud server providers. When you create a VPS, 'Ubuntu' will likely be the first operating system option listed. Ubuntu releases new versions every 6 months, with special 'LTS' (Long Term Support) versions every 2 years that receive security updates for 5 years. Because Ubuntu is so popular, most tutorials and guides assume you're using it, and AI assistants have seen so much Ubuntu-related training data that they're particularly good at helping with it.",
  analogy:
    "If Linux is a type of cuisine (like 'Italian food'), Ubuntu is a specific popular restaurant chain serving that cuisine. There are other Linux restaurants (Debian, Fedora, Arch), but Ubuntu is the one most people recognize, most delivery services support, and most recipes are written for. Choosing Ubuntu means you'll find the most help and the fewest surprises.",
  why: "The Agent Flywheel targets Ubuntu because it's the most common server operating system. Almost every cloud provider offers Ubuntu, almost every tutorial assumes Ubuntu, and almost every AI assistant can help with Ubuntu questions. When the installer runs, it's running commands designed and tested for Ubuntu.",
  related: ["linux", "vps", "lts"],
};

export const privateKey: PageTerm = {
  key: "private-key",
  term: "Private Key",
  short: "The secret half of your SSH key pair. NEVER share this.",
  long: "Your private key is the secret half of your SSH key pair. It lives on your computer (in ~/.ssh/) and should NEVER be shared, copied to servers, or shown to anyone. When you connect to a VPS, your computer uses the private key to prove your identity. If someone gets your private key, they can access all your servers. Keep it secret!",
  analogy:
    "Like the PIN to your bank card: anyone can know your card number (public key), but only you should know the PIN (private key). Together, they prove you're authorized.",
  why: "The private key is your proof of identity. Guard it carefully; it's the only thing standing between your servers and unauthorized access.",
  related: ["public-key", "ssh", "ssh-key"],
};

export const publicKey: PageTerm = {
  key: "public-key",
  term: "Public Key",
  short: "The shareable half of your SSH key pair, like your email address",
  long: "Your public key is one half of an SSH key pair. It's designed to be shared freely: you give it to servers you want to access. When you add your public key to a VPS, you're telling that server: \"Allow logins from whoever can prove they have the matching private key.\" The server can use your public key to verify that proof, without ever needing your private key. Your public key typically starts with 'ssh-ed25519' or 'ssh-rsa'.",
  analogy:
    "Like your email address: you share it with everyone who needs to contact you. Anyone can send you encrypted messages using your public key, but only you (with your private key) can read them.",
  why: "Public keys enable passwordless, secure authentication. You share this with every VPS provider; they use it to verify you're really you.",
  related: ["private-key", "ssh", "ssh-key"],
};

export const github: PageTerm = {
  key: "github",
  term: "GitHub",
  short: "The world's largest code hosting platform, owned by Microsoft",
  long: "GitHub is where most open-source code lives. It hosts Git repositories in the cloud, provides collaboration tools (pull requests, issues, code review), and offers GitHub Actions for CI/CD automation. Public repositories are free and unlimited. Private repositories are free for individuals (with some limits) but teams and heavy Actions usage may require a paid plan ($4-21/user/month). GitHub is the de facto standard; having your code on GitHub means it's backed up, shareable, and ready for collaboration.",
  analogy:
    "Think of GitHub like a massive shared workspace where developers can collaborate, share code, and work on projects together. It's like a shared office where everyone can access and contribute to code projects.",
  why: "GitHub IS your backup strategy. If your VPS dies, your code is safe on GitHub. You can do nearly everything on it from the terminal with the 'gh' command. For open-source projects, everything (repos, Actions, Pages) is free. Private projects may need GitHub Pro or Team for unlimited Actions minutes and advanced features.",
  related: ["git", "repository", "deployment"],
};

export const beads: PageTerm = {
  key: "beads",
  term: "Beads",
  short: "A task tracking system designed specifically for AI coding agents",
  long: "Beads is a task management system that solves a critical problem: AI agents lose their memory between sessions. When you close a session and come back later, the AI doesn't remember what was done, what's left to do, or what depends on what. Beads provides that memory. It stores tasks in a structured format within your project (in a .beads/ folder that's saved with your code). Each task has a unique ID, can list other tasks it depends on, and tracks its status. Crucially, Beads understands dependencies: if Task B depends on Task A, it won't show Task B as 'ready to work on' until Task A is complete. This makes complex, multi-step projects manageable across many sessions and multiple AI agents.",
  analogy:
    "Beads is like a project manager who never forgets anything and never goes home. They know every task, every dependency, every completion status. When a new AI agent shows up and asks 'what should I work on?', Beads can instantly answer: 'Task 14 and 17 are ready because their dependencies are complete, but Task 15 is blocked until Task 12 finishes.' This coordination happens automatically, without requiring humans to track everything manually.",
  why: "Beads is central to how the Agent Flywheel workflow operates. You start by planning (with a lead planner such as Claude Fable 5.2 in Claude Code), then break that plan into tasks tracked by Beads. AI agents check Beads to find available work. They mark tasks complete when done. Everything persists in your project's version control, so work is never lost. Commands like 'br ready' (show tasks ready to work on), 'br create' (add a new task), and 'br close' (mark a task done) make it easy to interact with.",
  related: ["ai-agents", "ntm", "agent-mail", "git"],
};

export const idempotent: PageTerm = {
  key: "idempotent",
  term: "Idempotent",
  short: "Safe to run multiple times without causing duplicate effects",
  long: "An idempotent operation produces the same result no matter how many times you run it. The Agent Flywheel installer is designed to be idempotent: if you run it once, it installs everything. If you run it again, it checks what's already installed and only fixes what's missing. You don't end up with duplicate installations or corrupted settings. This is critical for reliability because installations often fail partway through (network interruptions, temporary server problems, etc.). With idempotent design, you can safely re-run the installer from the beginning whenever something goes wrong, without needing to clean up or uninstall first.",
  analogy:
    "Think about pressing an elevator button. Pressing it once calls the elevator to your floor. Pressing it ten more times doesn't call ten more elevators or make the first one arrive faster; the outcome is exactly the same regardless of how many times you press. Similarly, running an idempotent installer multiple times leaves your system in exactly the same correct state, not a more-installed or broken state.",
  why: "Real-world installations frequently fail partway through. Internet connections drop, servers have temporary outages, permissions sometimes need adjustment. Without idempotent design, a failed installation leaves your system in a broken half-installed state that's hard to fix. With idempotent design, you just run the installer again, and it picks up where it left off or verifies everything is correct. It removes the fear of 'what if something goes wrong?'",
  related: ["sha256"],
};
