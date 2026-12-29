import {
  buildRootKeyRepairCommand,
  buildRootKeyRepairCommandWindows,
  buildUserKeyRepairCommand,
  buildUserKeyRepairCommandWindows,
  SSH_KEY_PERMISSIONS_COMMAND,
  SSH_KEY_PERMISSIONS_WINDOWS_COMMAND,
} from "@/lib/sshCommands";

export interface Fix {
  title: string;
  /** May have `code` in it. */
  text: string;
  command?: string;
  /** Shown instead of `command` to visitors on Windows. */
  windowsCommand?: string;
  /** Where to run the command. */
  on?: "vps" | "local";
  /** Something to put in a file, rather than run. */
  file?: { name: string; text: string };
}

export interface Issue {
  id: string;
  title: string;
  /** What's on the screen, the most telling first. A pasted error is matched against these. */
  says: string[];
  why: string[];
  fixes: Fix[];
  /** How not to see it again. */
  next?: string;
}

export interface Stop {
  id: string;
  title: string;
  /** Said when the signal gets no further than here. */
  stopsAt: string;
  note: string;
  issues: Issue[];
}

const HOST = "YOUR_VPS_IP";
const INSTALL =
  "curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/install.sh | bash -s --";

/** One entry in ~/.ssh/config settles which key, which user and how to stay connected. */
const SSH_CONFIG = {
  name: "~/.ssh/config",
  text: `Host my-vps
  HostName ${HOST}
  User ubuntu
  IdentityFile ~/.ssh/acfs_ed25519
  IdentitiesOnly yes
  ServerAliveInterval 60`,
};

/** Everything between your keyboard and a working agent, in the order it has to work. */
export const STOPS: Stop[] = [
  {
    id: "your-laptop",
    title: "Your laptop",
    stopsAt: "It stops at your laptop",
    note: "Your key, and the SSH program that uses it.",
    issues: [
      {
        id: "ssh-permission-denied",
        title: "The server won't take your key",
        says: [
          "Permission denied (publickey)",
          "Permission denied (publickey,keyboard-interactive)",
          "No more authentication methods to try",
          "WARNING: UNPROTECTED PRIVATE KEY FILE!",
        ],
        why: [
          "You're logging in as `root` after the installer has finished, when it should be `ubuntu`.",
          "The installer never added your key, usually because it hasn't run yet.",
          "Your key file can be read by other people, so SSH won't use it.",
        ],
        fixes: [
          {
            title: "Check the username",
            text: "Once the installer has finished, you log in as `ubuntu`, not `root`. If you picked a different username in the wizard, use that one.",
            command: `ssh -i ~/.ssh/acfs_ed25519 ubuntu@${HOST}`,
            on: "local",
          },
          {
            title: "Not run the installer yet? Use the password",
            text: "Your key isn't on the server until the installer has run. Log in as `root` with the password from your provider. If they've turned `root` logins off, log in as `ubuntu` and run `sudo -i`. When that asks for a password, it wants the one for `ubuntu`; if all you have is the `root` password, use the web console on your provider's site.",
          },
          {
            title: "Lock down the key file",
            text: "SSH ignores a private key that anyone else on your computer could read. This makes it yours alone.",
            command: SSH_KEY_PERMISSIONS_COMMAND,
            windowsCommand: SSH_KEY_PERMISSIONS_WINDOWS_COMMAND,
            on: "local",
          },
          {
            title: "Put your key on the server again",
            text: "If the installer finished but warned that it couldn't find a key, this adds yours for `ubuntu`. It doesn't need the `root` password. If you picked a different username, run the command from the end of the installer's output instead, because that one has your username in it.",
            command: buildUserKeyRepairCommand("ubuntu", HOST),
            windowsCommand: buildUserKeyRepairCommandWindows("ubuntu", HOST),
            on: "local",
          },
          {
            title: "Still locked out? Go in through root",
            text: "This asks for the `root` password once, then adds your key for `ubuntu`. Afterward, try logging in as `ubuntu` again.",
            command: buildRootKeyRepairCommand("ubuntu", HOST),
            windowsCommand: buildRootKeyRepairCommandWindows("ubuntu", HOST),
            on: "local",
          },
        ],
        next: "Use the password for the very first login, and your key for every one after the installer has finished.",
      },
      {
        id: "ssh-unknown-hostname",
        title: "SSH can't find that server",
        says: [
          "ssh: Could not resolve hostname",
          "nodename nor servname provided, or not known",
          "No such host is known",
        ],
        why: [
          "The command still says `YOUR_VPS_IP`, where your server's IP address belongs.",
          "There's a typo in the address, such as a comma where a dot should be.",
          "You used a short name, such as `my-vps`, that isn't in your SSH config file.",
        ],
        fixes: [
          {
            title: "Put in the real IP address",
            text: "SSH only looks up names, so it didn't see an IP address after the `@`. Copy yours from your provider's dashboard. It's usually four numbers with dots between them, such as `203.0.113.7`, and no spaces.",
          },
          {
            title: "Using a short name? Say which server it is",
            text: "`ssh my-vps` only works once this is in your SSH config file, with your own IP address in it.",
            file: SSH_CONFIG,
          },
        ],
        next: "Paste the address instead of typing it.",
      },
      {
        id: "ssh-config-permissions",
        title: "SSH refuses its own config file",
        says: ["Bad owner or permissions", "Bad permissions. Try removing permissions for user"],
        why: [
          "Someone else on your computer could change `~/.ssh/config`, so SSH won't trust what's in it.",
          "You copied the file from another computer or a USB stick, and it came with looser permissions.",
        ],
        fixes: [
          {
            title: "Lock down the config file",
            text: "This makes the file yours alone. Then run your SSH command again.",
            command: "chmod 600 ~/.ssh/config",
            windowsCommand: 'icacls $HOME\\.ssh\\config /inheritance:r /grant:r "$($env:USERNAME):F"',
            on: "local",
          },
        ],
      },
      {
        id: "ssh-host-key-changed",
        title: "SSH says the server has changed",
        says: [
          "Host key verification failed",
          "WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!",
          "Offending key in known_hosts",
        ],
        why: [
          "You rebuilt your VPS, or reinstalled its system, and it kept the same IP address.",
          "Your provider gave you an IP address you'd used before, with a different server behind it.",
        ],
        fixes: [
          {
            title: "Forget the old server",
            text: "Your laptop remembers each server it has met, and this one no longer matches. If you've just rebuilt it, that's expected. Clear the old entry, connect again, and say yes to the new one.",
            command: `ssh-keygen -R ${HOST}`,
            on: "local",
          },
          {
            title: "Or take the line out by hand",
            text: "If that command won't work on Windows, open the file in Notepad, delete the line with your server's IP address in it, and save.",
            command: "nano ~/.ssh/known_hosts",
            windowsCommand: "notepad $HOME\\.ssh\\known_hosts",
            on: "local",
          },
        ],
        next: "This warning is there to protect you. If you haven't rebuilt anything, find out why the server changed before you clear it.",
      },
      {
        id: "ssh-too-many-auth",
        title: "SSH tried too many keys",
        says: [
          "Too many authentication failures",
          "Received disconnect from host: Too many authentication failures",
          "Connection closed by remote host",
        ],
        why: [
          "You have several SSH keys, and your laptop tried the wrong ones until the server gave up on you.",
          "You've had too many wrong passwords in a row.",
        ],
        fixes: [
          {
            title: "Offer only the right key",
            text: "This tells SSH to use this one key and leave the rest alone.",
            command: `ssh -i ~/.ssh/acfs_ed25519 -o IdentitiesOnly=yes ubuntu@${HOST}`,
            on: "local",
          },
          {
            title: "Make it stick",
            text: "Put this in your SSH config file. From then on, `ssh my-vps` is all you have to type.",
            file: SSH_CONFIG,
          },
          {
            title: "Empty the key agent",
            text: "This makes the agent forget every key it's holding, then hands back the one you need. Your key files stay where they are.",
            command: "ssh-add -D && ssh-add ~/.ssh/acfs_ed25519",
            windowsCommand: "ssh-add -D; ssh-add $HOME\\.ssh\\acfs_ed25519",
            on: "local",
          },
        ],
      },
    ],
  },
  {
    id: "the-connection",
    title: "The connection",
    stopsAt: "It stops on the way there",
    note: "The internet between you and the server.",
    issues: [
      {
        id: "ssh-timeout",
        title: "Nothing answers",
        says: ["Connection timed out", "Operation timed out", "No route to host"],
        why: [
          "The IP address is wrong, so nothing is there to answer.",
          "A firewall is dropping your connection, either your provider's or the one on your own network.",
          "A VPN is in the way.",
        ],
        fixes: [
          {
            title: "See if the server answers at all",
            text: "Check the IP address against your provider's dashboard first. If this gets replies but SSH doesn't, it's almost certainly a firewall. No replies proves less, since some servers ignore pings.",
            command: `ping ${HOST}`,
            on: "local",
          },
          {
            title: "Try another network",
            text: "Turn off your VPN, or use your phone as a hotspot. Office, school and hotel networks often block port 22, the one SSH uses.",
          },
        ],
        next: "Pick a server region close to you. It'll feel faster every day, too.",
      },
      {
        id: "session-disconnected",
        title: "You keep getting disconnected",
        says: ["Broken pipe", "Connection reset by peer", "client_loop: send disconnect"],
        why: [
          "Your laptop went to sleep, or your Wi-Fi dropped for a moment.",
          "Nothing was typed for a while, and something in the middle closed the connection.",
          "The server ran out of memory.",
        ],
        fixes: [
          {
            title: "Work inside a session that survives",
            text: "Whatever runs in here keeps running when your connection doesn't. To get back to it, log in and run `ntm attach myproject`.",
            command: "ntm create myproject --panes=1",
            on: "vps",
          },
          {
            title: "Keep the line open",
            text: "Put this in your SSH config file. It sends a tiny message every minute, so nothing decides you've gone. Then connect with `ssh my-vps`.",
            file: SSH_CONFIG,
          },
        ],
        next: "Start every session with NTM and a dropped connection costs you nothing but a few seconds.",
      },
      {
        id: "ssh-slow-connection",
        title: "Connecting takes forever",
        says: ["debug1: Next authentication method: gssapi-with-mic", "A wait of 30 seconds or more", "A long pause after your password"],
        why: [
          "Your laptop is trying a kind of login called Kerberos, which your server doesn't use, and waiting for it to fail.",
          "The server is looking up the name behind your IP address, and getting no answer.",
          "The server is a long way from you.",
        ],
        fixes: [
          {
            title: "Skip the Kerberos step",
            text: "This often fixes it at once.",
            command: `ssh -o GSSAPIAuthentication=no -i ~/.ssh/acfs_ed25519 ubuntu@${HOST}`,
            on: "local",
          },
          {
            title: "Make it stick",
            text: "If that helped, add this line under your server's entry in your SSH config file.",
            file: { name: "~/.ssh/config", text: "  GSSAPIAuthentication no" },
          },
        ],
      },
    ],
  },
  {
    id: "your-vps",
    title: "Your VPS",
    stopsAt: "It stops at your VPS",
    note: "The server you rent.",
    issues: [
      {
        id: "ssh-connection-refused",
        title: "The server turns you away",
        says: ["Connection refused", "ssh: connect to host port 22: Connection refused"],
        why: [
          "The server is still starting up.",
          "The IP address belongs to a different server.",
          "SSH isn't running on it, or a firewall is turning you away.",
        ],
        fixes: [
          {
            title: "Give it a few minutes",
            text: "A new VPS takes 2 to 5 minutes to start. Wait until your provider's dashboard says it's running, then wait one more minute.",
          },
          {
            title: "Check the IP address",
            text: "Copy it from the dashboard again. If you have more than one server, it's easy to pick up the wrong one.",
          },
          {
            title: "Look for a firewall setting",
            text: "Some providers keep SSH closed until you open it. Look for “Security Groups” or “Firewall Rules” in the dashboard, and allow port 22.",
          },
        ],
        next: "Let the dashboard say it's running before you connect for the first time.",
      },
      {
        id: "ssh-reset-during-upgrade",
        title: "The server drops you before you can log in",
        says: [
          "kex_exchange_identification: read: Connection reset by peer",
          "kex_exchange_identification: read: Connection reset",
        ],
        why: [
          "My installer is upgrading Ubuntu. Halfway through, the SSH service is still the old one but its files are new, so it drops everyone who connects until it's restarted. That can take 20 minutes or longer.",
        ],
        fixes: [
          {
            title: "Wait, then try again",
            text: "The upgrade carries on without you. Try again every ten minutes or so. Once you're in, the server's greeting tells you what it's doing and how to watch it.",
          },
          {
            title: "Don't restart the server",
            text: "Restarting it from your provider's website in the middle of an upgrade can leave you with half an Ubuntu.",
          },
          {
            title: "If two hours go by",
            text: "Open the console on your provider's website, the one that works without SSH, and see what's on the screen.",
          },
        ],
        next: "Rent your server with Ubuntu 26.04 and there's nothing to upgrade.",
      },
      {
        id: "install-disk-full",
        title: "The disk is full",
        says: ["No space left on device", "Disk quota exceeded"],
        why: [
          "The server's disk is too small. My installer needs at least 20 GB free, and 40 GB or more is comfortable.",
          "Old logs and downloads have piled up.",
        ],
        fixes: [
          {
            title: "See how much is left",
            text: "Look at the row that ends in `/`.",
            command: "df -h",
            on: "vps",
          },
          {
            title: "Clear out what's safe to lose",
            text: "This removes downloaded installer packages, and system logs more than a day old. It won't touch your projects.",
            command: "sudo apt clean && sudo journalctl --vacuum-time=1d",
            on: "vps",
          },
        ],
        next: "Rent a server with at least 40 GB of disk. Projects grow faster than you'd think.",
      },
      {
        id: "out-of-memory",
        title: "The server runs out of memory",
        says: ["Cannot allocate memory", "Out of memory", "Killed"],
        why: [
          "Several agents and a big build are running at once, on a small server.",
          "When memory runs out, Linux stops the program using the most of it, and all you see is “Killed”.",
        ],
        fixes: [
          {
            title: "See what's free",
            text: "The number to look at is under “available”.",
            command: "free -h",
            on: "vps",
          },
          {
            title: "Run less at once, or rent more",
            text: "Close agents you aren't using. 4 GB is the least I'd run this on, and you'll want 8 GB or more for several agents. Most providers let you move up a size without starting over.",
          },
        ],
      },
      {
        id: "vps-provider-verification",
        title: "Your provider hasn't approved you yet",
        says: ["Account pending verification", "Payment not processed", "You can't log in to the dashboard"],
        why: [
          "They want to check who you are, which is common for a new account.",
          "Your card is still being checked.",
          "You haven't confirmed your email address.",
        ],
        fixes: [
          {
            title: "Search your email, spam included",
            text: "Look for a link to click, or a request for ID. Contabo in particular often asks new customers for ID, and nothing happens until you reply.",
          },
          {
            title: "Give your card a day",
            text: "A new card can take up to 24 hours to go through, and prepaid cards are often turned down. After that, write to their support.",
          },
        ],
      },
    ],
  },
  {
    id: "the-installer",
    title: "The installer",
    stopsAt: "It stops in the installer",
    note: "The one command that sets everything up.",
    issues: [
      {
        id: "install-curl-fails",
        title: "The installer won't download",
        says: ["curl: (6) Could not resolve host", "curl: (7) Failed to connect", "404 Not Found"],
        why: [
          "The server can't look up names like github.com.",
          "GitHub is down for a moment.",
          "The address in the command got cut off when you copied it.",
        ],
        fixes: [
          {
            title: "See if the server can find GitHub",
            text: "If it says it doesn't know the name, the server's DNS is broken. Restart the server from your provider's dashboard, and if that doesn't help, ask their support.",
            command: "ping -c 3 github.com",
            on: "vps",
          },
          {
            title: "Copy the command again",
            text: "Use the Copy button in the wizard, so you get all of it. If GitHub is having a bad day, wait a few minutes first.",
          },
        ],
      },
      {
        id: "installer-slow-network-cache",
        title: "Downloads hang or time out",
        says: ["curl: (28) Operation timed out", "Connection timed out while downloading", "The installer keeps stopping partway"],
        why: ["Your server's connection is slow, or keeps dropping."],
        fixes: [
          {
            title: "Run it again",
            text: "It remembers what it finished, and picks up from there.",
            command: `${INSTALL} --yes --mode vibe`,
            on: "vps",
          },
          {
            title: "Download on a better connection first",
            text: "On a computer that already has my tools on it, this collects and checks the install scripts, then copies them to your server.",
            command: `acfs installer-cache build --output /tmp/acfs-cache && scp -r /tmp/acfs-cache/acfs-installer-cache root@${HOST}:/tmp/acfs-installer-cache`,
            on: "local",
          },
          {
            title: "Then install from that copy",
            text: "The server still needs some internet, because Ubuntu's packages and Rust's come from their own sites.",
            command: `${INSTALL} --verified-installer-cache /tmp/acfs-installer-cache --yes --mode vibe`,
            on: "vps",
          },
        ],
      },
      {
        id: "install-permission-denied",
        title: "The installer isn't allowed to change things",
        says: ["Cannot write to /home/ubuntu", "sudo: command not found", "Permission denied, partway through installing"],
        why: ["The first install has to run as `root`, and you're logged in as someone else."],
        fixes: [
          {
            title: "Check who you are",
            text: "It should say `root`, and your prompt should end in `#`. If it says `ubuntu`, run `sudo -i`. When that asks for a password, it wants the one for `ubuntu`; if all you have is the `root` password, use the web console on your provider's site.",
            command: "whoami",
            on: "vps",
          },
          {
            title: "Run the installer again as root",
            text: "When it finishes, log out and come back as `ubuntu`. That's the user you'll work as from then on.",
          },
        ],
      },
      {
        id: "acfs-command-broken",
        title: "The acfs command stopped working",
        says: ["acfs: cannot use custom runtime checkpoint", "No such file or directory: 'scripts'"],
        why: [
          "Until December 26, 2026, picking up an interrupted install put the wrong file where `acfs` belongs. That was a bug in my installer, not something you did.",
        ],
        fixes: [
          {
            title: "Fetch my current files",
            text: "Log in as `ubuntu` and run this, with the hyphen in `acfs-update`. It puts the right `acfs` back first, then updates your tools. It also replaces my files in `~/.acfs`, so if you've changed any of them, copy yours somewhere else before you start.",
            command: "acfs-update --bootstrap-self-update",
            on: "vps",
          },
        ],
        next: "You only need that option once. From then on, a plain `acfs-update` keeps `acfs` itself up to date too.",
      },
      {
        id: "p10k-wizard-stuck",
        title: "A colorful wizard asks about fonts",
        says: ["Does this look like a diamond?", "Powerlevel10k configuration wizard", "p10k configure"],
        why: [
          "It belongs to Powerlevel10k, which draws your prompt. My setup answers its questions for you and turns it off, so if you're seeing it, your shell isn't using my settings.",
        ],
        fixes: [
          {
            title: "Press q",
            text: "That gets you out. Nothing bad happens if you answer the questions instead; you'll just get a different-looking prompt.",
          },
          {
            title: "Check the install",
            text: "This lists what's set up and what isn't. If it finds something wrong with your shell, run the installer again.",
            command: "acfs doctor",
            on: "vps",
          },
        ],
      },
    ],
  },
  {
    id: "your-agents",
    title: "Your agents",
    stopsAt: "It stops at your agents",
    note: "Claude Code, Codex and Antigravity, and the accounts behind them.",
    issues: [
      {
        id: "claude-auth-fail",
        title: "Claude Code won't sign in",
        says: ["Authentication failed", "Invalid API key", "Unable to verify subscription"],
        why: [
          "The sign-in link expired before you used it.",
          "Your browser blocked the page it sends you to.",
          "You don't have a paid Claude plan on that account.",
        ],
        fixes: [
          {
            title: "Sign in from your own browser",
            text: "Run this on the server, then open the link it prints on your laptop. Sign in there, and paste the code you get back into the terminal.",
            command: "claude auth login",
            on: "vps",
          },
          {
            title: "Check every agent at once",
            text: "This shows which agents are signed in and what to do about the ones that aren't. It never prints your tokens.",
            command: "acfs agent-readiness",
            on: "vps",
          },
          {
            title: "Check your plan",
            text: "Look under Settings on claude.ai for a Pro or Max plan. The Console is a separate thing, and only covers paying for the API.",
          },
        ],
      },
      {
        id: "agent-rate-limited",
        title: "An agent hits its limit",
        says: ["Rate limit exceeded", "Too many requests", "429", "usage limit reached"],
        why: [
          "Several agents are sharing one account, and together they've used up what it allows.",
          "You've reached the plan's limit for the day or the week.",
        ],
        fixes: [
          {
            title: "See when it comes back",
            text: "The agent usually says when the limit resets. A short burst clears in minutes; a daily or weekly limit takes as long as it says.",
          },
          {
            title: "Hand the work to another agent",
            text: "Codex and Claude Code have separate limits. That's one of the reasons I install more than one, and any agent can pick up the next bead.",
          },
          {
            title: "Switch to another account",
            text: "If you pay for a second one and you've saved it with `caam`, this lists what you have. Then `caam activate claude my-other-account` swaps it in.",
            command: "caam ls",
            on: "vps",
          },
        ],
        next: "Start agents a minute or so apart, so they don't all hit the same limit together.",
      },
    ],
  },
];
