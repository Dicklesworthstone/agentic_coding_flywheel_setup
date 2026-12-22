"use client";

import {
  CheckCircle2,
  ChevronRight,
  Database,
  Eye,
  FileCode,
  FileJson,
  FileLock,
  FileText,
  Folder,
  FolderOpen,
  Home,
  Key,
  MapPin,
  Move,
  Plus,
  ScrollText,
  Search,
  Settings,
  Trash2,
} from "lucide-react";
import { useCallback, useMemo, useState } from "react";
import { cn } from "@/lib/utils";
import {
  CodeBlock,
  CommandList,
  Divider,
  GoalBanner,
  Highlight,
  InlineCode,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function LinuxBasicsLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>Navigate the filesystem in 3 minutes.</GoalBanner>

      {/* Where Am I */}
      <Section title="Where Am I?" icon={<MapPin className="h-5 w-5" />} delay={0.1}>
        <Paragraph>First, let&apos;s find out where you are in the filesystem:</Paragraph>
        <div className="mt-6">
          <CodeBlock code="$ pwd" />
        </div>
        <div className="mt-8">
          <InteractiveFilesystemTree />
        </div>
        <Paragraph>
          This prints your current directory. You should see <InlineCode>/home/ubuntu</InlineCode>.
        </Paragraph>
      </Section>

      <Divider />

      {/* What's Here */}
      <Section title="What's Here?" icon={<FolderOpen className="h-5 w-5" />} delay={0.15}>
        <Paragraph>List the contents of your current directory:</Paragraph>
        <div className="mt-6">
          <CodeBlock code="$ ls" />
        </div>
        <Paragraph>
          With ACFS, this is aliased to <InlineCode>lsd</InlineCode>, which adds icons.
        </Paragraph>

        <div className="mt-8">
          <h3 className="mb-4 text-lg font-semibold text-foreground">Try these variations:</h3>
          <CommandList
            commands={[
              { command: "ll", description: "Long format with details" },
              { command: "la", description: "Show hidden files" },
              { command: "tree", description: "Tree view of directories" },
            ]}
          />
        </div>
      </Section>

      <Divider />

      {/* Moving Around */}
      <Section title="Moving Around" icon={<Move className="h-5 w-5" />} delay={0.2}>
        <Paragraph>
          Navigate the filesystem with the <InlineCode>cd</InlineCode> command:
        </Paragraph>

        <div className="mt-6">
          <CommandList
            commands={[
              {
                command: "cd /data/projects",
                description: "Go to the projects directory",
              },
              { command: "cd ~", description: "Go home (shortcut)" },
              { command: "cd ..", description: "Go up one level" },
              { command: "cd -", description: "Go to previous directory" },
            ]}
          />
        </div>

        <div className="mt-8">
          <TipBox variant="tip">
            With <Highlight>zoxide</Highlight> installed, you can use{" "}
            <InlineCode>z projects</InlineCode> to jump to <InlineCode>/data/projects</InlineCode>{" "}
            after visiting it once.
          </TipBox>
        </div>
      </Section>

      <Divider />

      {/* Creating Things */}
      <Section title="Creating Things" icon={<Plus className="h-5 w-5" />} delay={0.25}>
        <Paragraph>Create new directories and files:</Paragraph>

        <div className="mt-6">
          <CommandList
            commands={[
              { command: "mkdir my-project", description: "Create a directory" },
              {
                command: "mkcd my-project",
                description: "Create AND cd into it (ACFS function)",
              },
              { command: "touch file.txt", description: "Create an empty file" },
            ]}
          />
        </div>
      </Section>

      <Divider />

      {/* Viewing Files */}
      <Section title="Viewing Files" icon={<Eye className="h-5 w-5" />} delay={0.3}>
        <Paragraph>Read file contents in different ways:</Paragraph>

        <div className="mt-6">
          <CommandList
            commands={[
              {
                command: "cat file.txt",
                description: "Print entire file (aliased to bat)",
              },
              {
                command: "less file.txt",
                description: "Scroll through file (q to quit)",
              },
              { command: "head -20 file.txt", description: "First 20 lines" },
              { command: "tail -20 file.txt", description: "Last 20 lines" },
            ]}
          />
        </div>
      </Section>

      <Divider />

      {/* Deleting Things */}
      <Section title="Deleting Things" icon={<Trash2 className="h-5 w-5" />} delay={0.35}>
        <div className="mb-6">
          <TipBox variant="warning">
            There&apos;s no trash can in Linux. <strong>Deleted = gone.</strong>
          </TipBox>
        </div>

        <CommandList
          commands={[
            { command: "rm file.txt", description: "Delete a file" },
            {
              command: "rm -rf directory/",
              description: "Delete a directory (DANGEROUS!)",
            },
          ]}
        />
      </Section>

      <Divider />

      {/* Searching */}
      <Section title="Searching" icon={<Search className="h-5 w-5" />} delay={0.4}>
        <Paragraph>Find files and search their contents:</Paragraph>

        <div className="mt-6">
          <CommandList
            commands={[
              {
                command: 'rg "search term"',
                description: "Search file contents (ripgrep)",
              },
              { command: 'fd "pattern"', description: "Find files by name" },
            ]}
          />
        </div>
      </Section>

      <Divider />

      {/* Verify Section */}
      <Section
        title="Verify You Learned It"
        icon={<CheckCircle2 className="h-5 w-5" />}
        delay={0.45}
      >
        <Paragraph>Try this sequence to test your new skills:</Paragraph>

        <div className="mt-6">
          <CodeBlock
            code={`$ cd /data/projects
$ mkcd acfs-test
$ pwd
$ touch hello.txt
$ ls
$ cat hello.txt
$ cd ..
$ ls`}
            showLineNumbers
          />
        </div>

        <div className="mt-8">
          <VerificationCard />
        </div>
      </Section>
    </div>
  );
}

// =============================================================================
// INTERACTIVE FILESYSTEM TREE - Immersive filesystem explorer
// =============================================================================

type FileKind =
  | "folder"
  | "file"
  | "config"
  | "script"
  | "key"
  | "log"
  | "json"
  | "lock"
  | "binary";

interface TreeNode {
  name: string;
  type: "folder" | "file";
  kind?: FileKind;
  children?: TreeNode[];
  isHome?: boolean;
  permissions?: string;
  owner?: string;
  group?: string;
  size?: string;
  modified?: string;
  description?: string;
}

interface ScenarioDef {
  id: string;
  label: string;
  description: string;
  tree: TreeNode;
  defaultExpanded: string[];
  defaultSelected: string;
  terminalLines: string[];
}

// ---- Scenario data ----

const HOME_TREE: TreeNode = {
  name: "/",
  type: "folder",
  permissions: "drwxr-xr-x",
  owner: "root",
  group: "root",
  size: "4.0K",
  modified: "2026-01-15",
  children: [
    {
      name: "home",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-01-15",
      children: [
        {
          name: "ubuntu",
          type: "folder",
          isHome: true,
          permissions: "drwxr-x---",
          owner: "ubuntu",
          group: "ubuntu",
          size: "4.0K",
          modified: "2026-03-12",
          description: "Your home directory. This is where you start.",
          children: [
            {
              name: ".acfs",
              type: "folder",
              permissions: "drwxr-xr-x",
              owner: "ubuntu",
              group: "ubuntu",
              size: "4.0K",
              modified: "2026-03-10",
              description: "ACFS configuration and scripts.",
              children: [
                {
                  name: "config.yaml",
                  type: "file",
                  kind: "config",
                  permissions: "-rw-r--r--",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "1.2K",
                  modified: "2026-03-10",
                  description: "Main ACFS configuration.",
                },
                {
                  name: "scripts",
                  type: "folder",
                  permissions: "drwxr-xr-x",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "4.0K",
                  modified: "2026-03-08",
                  children: [],
                },
              ],
            },
            {
              name: ".ssh",
              type: "folder",
              permissions: "drwx------",
              owner: "ubuntu",
              group: "ubuntu",
              size: "4.0K",
              modified: "2026-02-20",
              description: "SSH keys and configuration. Permissions must be strict!",
              children: [
                {
                  name: "authorized_keys",
                  type: "file",
                  kind: "key",
                  permissions: "-rw-------",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "580",
                  modified: "2026-02-20",
                  description: "Public keys allowed to connect.",
                },
                {
                  name: "acfs_ed25519",
                  type: "file",
                  kind: "key",
                  permissions: "-rw-------",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "411",
                  modified: "2026-02-20",
                  description: "Private SSH key (never share!).",
                },
                {
                  name: "acfs_ed25519.pub",
                  type: "file",
                  kind: "key",
                  permissions: "-rw-r--r--",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "97",
                  modified: "2026-02-20",
                  description: "Public SSH key (safe to share).",
                },
                {
                  name: "config",
                  type: "file",
                  kind: "config",
                  permissions: "-rw-r--r--",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "245",
                  modified: "2026-02-18",
                  description: "SSH client configuration.",
                },
              ],
            },
            {
              name: ".local",
              type: "folder",
              permissions: "drwxr-xr-x",
              owner: "ubuntu",
              group: "ubuntu",
              size: "4.0K",
              modified: "2026-03-01",
              children: [
                {
                  name: "bin",
                  type: "folder",
                  permissions: "drwxr-xr-x",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "4.0K",
                  modified: "2026-03-01",
                  description: "User-local executables (on your PATH).",
                  children: [],
                },
              ],
            },
            {
              name: ".bashrc",
              type: "file",
              kind: "config",
              permissions: "-rw-r--r--",
              owner: "ubuntu",
              group: "ubuntu",
              size: "3.7K",
              modified: "2026-03-05",
              description: "Bash startup script.",
            },
            {
              name: ".zshrc",
              type: "file",
              kind: "config",
              permissions: "-rw-r--r--",
              owner: "ubuntu",
              group: "ubuntu",
              size: "4.1K",
              modified: "2026-03-11",
              description: "Zsh startup script (loaded by ACFS).",
            },
            {
              name: ".gitconfig",
              type: "file",
              kind: "config",
              permissions: "-rw-r--r--",
              owner: "ubuntu",
              group: "ubuntu",
              size: "312",
              modified: "2026-02-28",
              description: "Git user configuration.",
            },
          ],
        },
      ],
    },
    {
      name: "data",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-03-12",
      children: [
        {
          name: "projects",
          type: "folder",
          permissions: "drwxrwxr-x",
          owner: "ubuntu",
          group: "ubuntu",
          size: "4.0K",
          modified: "2026-03-12",
          description: "All your coding projects live here.",
          children: [
            {
              name: "my-first-project",
              type: "folder",
              permissions: "drwxrwxr-x",
              owner: "ubuntu",
              group: "ubuntu",
              size: "4.0K",
              modified: "2026-03-12",
              children: [],
            },
          ],
        },
      ],
    },
  ],
};

const ETC_TREE: TreeNode = {
  name: "/",
  type: "folder",
  permissions: "drwxr-xr-x",
  owner: "root",
  group: "root",
  size: "4.0K",
  modified: "2026-01-15",
  children: [
    {
      name: "etc",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "12K",
      modified: "2026-03-12",
      description: "System-wide configuration files.",
      children: [
        {
          name: "hostname",
          type: "file",
          kind: "config",
          permissions: "-rw-r--r--",
          owner: "root",
          group: "root",
          size: "12",
          modified: "2026-01-15",
          description: "Machine hostname.",
        },
        {
          name: "hosts",
          type: "file",
          kind: "config",
          permissions: "-rw-r--r--",
          owner: "root",
          group: "root",
          size: "221",
          modified: "2026-01-15",
          description: "Static hostname-to-IP mappings.",
        },
        {
          name: "passwd",
          type: "file",
          kind: "config",
          permissions: "-rw-r--r--",
          owner: "root",
          group: "root",
          size: "1.8K",
          modified: "2026-02-10",
          description: "User account information.",
        },
        {
          name: "shadow",
          type: "file",
          kind: "lock",
          permissions: "-rw-r-----",
          owner: "root",
          group: "shadow",
          size: "1.1K",
          modified: "2026-02-10",
          description: "Encrypted passwords (restricted!).",
        },
        {
          name: "fstab",
          type: "file",
          kind: "config",
          permissions: "-rw-r--r--",
          owner: "root",
          group: "root",
          size: "570",
          modified: "2026-01-15",
          description: "Filesystem mount table.",
        },
        {
          name: "ssh",
          type: "folder",
          permissions: "drwxr-xr-x",
          owner: "root",
          group: "root",
          size: "4.0K",
          modified: "2026-01-15",
          description: "SSH daemon configuration.",
          children: [
            {
              name: "sshd_config",
              type: "file",
              kind: "config",
              permissions: "-rw-r--r--",
              owner: "root",
              group: "root",
              size: "3.3K",
              modified: "2026-02-15",
              description: "SSH server settings.",
            },
            {
              name: "ssh_host_ed25519_key",
              type: "file",
              kind: "key",
              permissions: "-rw-------",
              owner: "root",
              group: "root",
              size: "419",
              modified: "2026-01-15",
              description: "Host private key.",
            },
            {
              name: "ssh_host_ed25519_key.pub",
              type: "file",
              kind: "key",
              permissions: "-rw-r--r--",
              owner: "root",
              group: "root",
              size: "95",
              modified: "2026-01-15",
              description: "Host public key.",
            },
          ],
        },
        {
          name: "nginx",
          type: "folder",
          permissions: "drwxr-xr-x",
          owner: "root",
          group: "root",
          size: "4.0K",
          modified: "2026-03-01",
          description: "Nginx web server configuration.",
          children: [
            {
              name: "nginx.conf",
              type: "file",
              kind: "config",
              permissions: "-rw-r--r--",
              owner: "root",
              group: "root",
              size: "1.5K",
              modified: "2026-03-01",
              description: "Main nginx config.",
            },
            {
              name: "sites-enabled",
              type: "folder",
              permissions: "drwxr-xr-x",
              owner: "root",
              group: "root",
              size: "4.0K",
              modified: "2026-03-01",
              children: [],
            },
          ],
        },
        {
          name: "systemd",
          type: "folder",
          permissions: "drwxr-xr-x",
          owner: "root",
          group: "root",
          size: "4.0K",
          modified: "2026-02-20",
          description: "Systemd service unit files.",
          children: [
            {
              name: "system",
              type: "folder",
              permissions: "drwxr-xr-x",
              owner: "root",
              group: "root",
              size: "4.0K",
              modified: "2026-02-20",
              children: [],
            },
          ],
        },
      ],
    },
  ],
};

const VAR_LOG_TREE: TreeNode = {
  name: "/",
  type: "folder",
  permissions: "drwxr-xr-x",
  owner: "root",
  group: "root",
  size: "4.0K",
  modified: "2026-01-15",
  children: [
    {
      name: "var",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-03-12",
      children: [
        {
          name: "log",
          type: "folder",
          permissions: "drwxr-xr-x",
          owner: "root",
          group: "syslog",
          size: "4.0K",
          modified: "2026-03-12",
          description: "System log files. Check here to debug issues.",
          children: [
            {
              name: "syslog",
              type: "file",
              kind: "log",
              permissions: "-rw-r-----",
              owner: "syslog",
              group: "adm",
              size: "245K",
              modified: "2026-03-12",
              description: "Main system log.",
            },
            {
              name: "auth.log",
              type: "file",
              kind: "log",
              permissions: "-rw-r-----",
              owner: "syslog",
              group: "adm",
              size: "18K",
              modified: "2026-03-12",
              description: "Authentication and authorization log.",
            },
            {
              name: "kern.log",
              type: "file",
              kind: "log",
              permissions: "-rw-r-----",
              owner: "syslog",
              group: "adm",
              size: "67K",
              modified: "2026-03-12",
              description: "Kernel messages.",
            },
            {
              name: "dpkg.log",
              type: "file",
              kind: "log",
              permissions: "-rw-r--r--",
              owner: "root",
              group: "root",
              size: "124K",
              modified: "2026-03-11",
              description: "Package install/remove history.",
            },
            {
              name: "ufw.log",
              type: "file",
              kind: "log",
              permissions: "-rw-r-----",
              owner: "syslog",
              group: "adm",
              size: "8.2K",
              modified: "2026-03-12",
              description: "Firewall log entries.",
            },
            {
              name: "nginx",
              type: "folder",
              permissions: "drwxr-x---",
              owner: "www-data",
              group: "adm",
              size: "4.0K",
              modified: "2026-03-12",
              description: "Nginx access and error logs.",
              children: [
                {
                  name: "access.log",
                  type: "file",
                  kind: "log",
                  permissions: "-rw-r-----",
                  owner: "www-data",
                  group: "adm",
                  size: "512K",
                  modified: "2026-03-12",
                  description: "HTTP request log.",
                },
                {
                  name: "error.log",
                  type: "file",
                  kind: "log",
                  permissions: "-rw-r-----",
                  owner: "www-data",
                  group: "adm",
                  size: "3.4K",
                  modified: "2026-03-11",
                  description: "Nginx error log.",
                },
              ],
            },
          ],
        },
      ],
    },
  ],
};

const NAVIGATION_TREE: TreeNode = {
  name: "/",
  type: "folder",
  permissions: "drwxr-xr-x",
  owner: "root",
  group: "root",
  size: "4.0K",
  modified: "2026-01-15",
  children: [
    {
      name: "home",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-01-15",
      children: [
        {
          name: "ubuntu",
          type: "folder",
          isHome: true,
          permissions: "drwxr-x---",
          owner: "ubuntu",
          group: "ubuntu",
          size: "4.0K",
          modified: "2026-03-12",
          children: [],
        },
      ],
    },
    {
      name: "data",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-03-12",
      children: [
        {
          name: "projects",
          type: "folder",
          permissions: "drwxrwxr-x",
          owner: "ubuntu",
          group: "ubuntu",
          size: "4.0K",
          modified: "2026-03-12",
          description: "Your project workspace.",
          children: [
            {
              name: "my-app",
              type: "folder",
              permissions: "drwxrwxr-x",
              owner: "ubuntu",
              group: "ubuntu",
              size: "4.0K",
              modified: "2026-03-12",
              children: [
                {
                  name: "package.json",
                  type: "file",
                  kind: "json",
                  permissions: "-rw-rw-r--",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "1.1K",
                  modified: "2026-03-12",
                },
                {
                  name: "src",
                  type: "folder",
                  permissions: "drwxrwxr-x",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "4.0K",
                  modified: "2026-03-12",
                  children: [
                    {
                      name: "index.ts",
                      type: "file",
                      kind: "script",
                      permissions: "-rw-rw-r--",
                      owner: "ubuntu",
                      group: "ubuntu",
                      size: "340",
                      modified: "2026-03-12",
                    },
                    {
                      name: "utils.ts",
                      type: "file",
                      kind: "script",
                      permissions: "-rw-rw-r--",
                      owner: "ubuntu",
                      group: "ubuntu",
                      size: "890",
                      modified: "2026-03-11",
                    },
                  ],
                },
              ],
            },
          ],
        },
      ],
    },
    {
      name: "tmp",
      type: "folder",
      permissions: "drwxrwxrwt",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-03-12",
      description: "Temporary files. Cleared on reboot.",
      children: [],
    },
    {
      name: "usr",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-01-15",
      children: [
        {
          name: "local",
          type: "folder",
          permissions: "drwxr-xr-x",
          owner: "root",
          group: "root",
          size: "4.0K",
          modified: "2026-02-28",
          children: [
            {
              name: "bin",
              type: "folder",
              permissions: "drwxr-xr-x",
              owner: "root",
              group: "root",
              size: "4.0K",
              modified: "2026-02-28",
              description: "Locally installed programs.",
              children: [],
            },
          ],
        },
      ],
    },
  ],
};

const SEARCH_TREE: TreeNode = {
  name: "/",
  type: "folder",
  permissions: "drwxr-xr-x",
  owner: "root",
  group: "root",
  size: "4.0K",
  modified: "2026-01-15",
  children: [
    {
      name: "data",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-03-12",
      children: [
        {
          name: "projects",
          type: "folder",
          permissions: "drwxrwxr-x",
          owner: "ubuntu",
          group: "ubuntu",
          size: "4.0K",
          modified: "2026-03-12",
          children: [
            {
              name: "webapp",
              type: "folder",
              permissions: "drwxrwxr-x",
              owner: "ubuntu",
              group: "ubuntu",
              size: "4.0K",
              modified: "2026-03-12",
              children: [
                {
                  name: "README.md",
                  type: "file",
                  kind: "file",
                  permissions: "-rw-rw-r--",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "2.1K",
                  modified: "2026-03-10",
                },
                {
                  name: "package.json",
                  type: "file",
                  kind: "json",
                  permissions: "-rw-rw-r--",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "1.4K",
                  modified: "2026-03-12",
                },
                {
                  name: "tsconfig.json",
                  type: "file",
                  kind: "json",
                  permissions: "-rw-rw-r--",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "580",
                  modified: "2026-03-09",
                },
                {
                  name: "src",
                  type: "folder",
                  permissions: "drwxrwxr-x",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "4.0K",
                  modified: "2026-03-12",
                  children: [
                    {
                      name: "app.tsx",
                      type: "file",
                      kind: "script",
                      permissions: "-rw-rw-r--",
                      owner: "ubuntu",
                      group: "ubuntu",
                      size: "1.8K",
                      modified: "2026-03-12",
                      description: 'Contains "TODO: add auth"',
                    },
                    {
                      name: "config.ts",
                      type: "file",
                      kind: "script",
                      permissions: "-rw-rw-r--",
                      owner: "ubuntu",
                      group: "ubuntu",
                      size: "620",
                      modified: "2026-03-11",
                      description: 'Contains "TODO: env vars"',
                    },
                    {
                      name: "utils.ts",
                      type: "file",
                      kind: "script",
                      permissions: "-rw-rw-r--",
                      owner: "ubuntu",
                      group: "ubuntu",
                      size: "440",
                      modified: "2026-03-10",
                    },
                  ],
                },
                {
                  name: "tests",
                  type: "folder",
                  permissions: "drwxrwxr-x",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "4.0K",
                  modified: "2026-03-11",
                  children: [
                    {
                      name: "app.test.tsx",
                      type: "file",
                      kind: "script",
                      permissions: "-rw-rw-r--",
                      owner: "ubuntu",
                      group: "ubuntu",
                      size: "980",
                      modified: "2026-03-11",
                    },
                  ],
                },
              ],
            },
          ],
        },
      ],
    },
  ],
};

const PERMS_TREE: TreeNode = {
  name: "/",
  type: "folder",
  permissions: "drwxr-xr-x",
  owner: "root",
  group: "root",
  size: "4.0K",
  modified: "2026-01-15",
  children: [
    {
      name: "home",
      type: "folder",
      permissions: "drwxr-xr-x",
      owner: "root",
      group: "root",
      size: "4.0K",
      modified: "2026-01-15",
      children: [
        {
          name: "ubuntu",
          type: "folder",
          isHome: true,
          permissions: "drwxr-x---",
          owner: "ubuntu",
          group: "ubuntu",
          size: "4.0K",
          modified: "2026-03-12",
          description: "Owner: full access. Group: read+exec. Others: none.",
          children: [
            {
              name: "deploy.sh",
              type: "file",
              kind: "script",
              permissions: "-rwxr-xr-x",
              owner: "ubuntu",
              group: "ubuntu",
              size: "2.3K",
              modified: "2026-03-10",
              description: "Executable script. Everyone can run it.",
            },
            {
              name: "secrets.env",
              type: "file",
              kind: "lock",
              permissions: "-rw-------",
              owner: "ubuntu",
              group: "ubuntu",
              size: "180",
              modified: "2026-03-08",
              description: "Only owner can read/write. No one else.",
            },
            {
              name: "notes.txt",
              type: "file",
              kind: "file",
              permissions: "-rw-r--r--",
              owner: "ubuntu",
              group: "ubuntu",
              size: "540",
              modified: "2026-03-11",
              description: "Owner: read+write. Everyone else: read only.",
            },
            {
              name: "shared-doc.md",
              type: "file",
              kind: "file",
              permissions: "-rw-rw-r--",
              owner: "ubuntu",
              group: "devteam",
              size: "1.2K",
              modified: "2026-03-12",
              description: "Owner + group: read+write. Others: read.",
            },
            {
              name: ".ssh",
              type: "folder",
              permissions: "drwx------",
              owner: "ubuntu",
              group: "ubuntu",
              size: "4.0K",
              modified: "2026-02-20",
              description: "Locked down: only owner has any access.",
              children: [
                {
                  name: "id_ed25519",
                  type: "file",
                  kind: "key",
                  permissions: "-rw-------",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "411",
                  modified: "2026-02-20",
                  description: "Private key: owner read/write only (required by SSH).",
                },
                {
                  name: "id_ed25519.pub",
                  type: "file",
                  kind: "key",
                  permissions: "-rw-r--r--",
                  owner: "ubuntu",
                  group: "ubuntu",
                  size: "97",
                  modified: "2026-02-20",
                  description: "Public key: readable by all.",
                },
              ],
            },
          ],
        },
      ],
    },
  ],
};

function buildScenarios(): ScenarioDef[] {
  return [
    {
      id: "home",
      label: "Home Tour",
      description: "Explore your home directory and its dotfiles",
      tree: HOME_TREE,
      defaultExpanded: ["/", "/home", "/home/ubuntu"],
      defaultSelected: "/home/ubuntu",
      terminalLines: ["$ cd ~", "$ ls -la", "# Your home directory contains dotfiles and configs"],
    },
    {
      id: "etc",
      label: "/etc Config",
      description: "System configuration files in /etc",
      tree: ETC_TREE,
      defaultExpanded: ["/", "/etc"],
      defaultSelected: "/etc",
      terminalLines: [
        "$ ls /etc/",
        "# System-wide configuration lives here",
        "# Most files owned by root",
      ],
    },
    {
      id: "varlog",
      label: "/var/log",
      description: "System logs for debugging",
      tree: VAR_LOG_TREE,
      defaultExpanded: ["/", "/var", "/var/log"],
      defaultSelected: "/var/log",
      terminalLines: [
        "$ tail -f /var/log/syslog",
        "# Watch logs in real time",
        "# Press Ctrl+C to stop",
      ],
    },
    {
      id: "navigate",
      label: "cd & ls",
      description: "Navigate directories with cd and ls",
      tree: NAVIGATION_TREE,
      defaultExpanded: ["/", "/data", "/data/projects"],
      defaultSelected: "/data/projects",
      terminalLines: [
        "$ cd /data/projects/my-app",
        "$ ls -la",
        "$ cd ..   # go up one level",
        "$ cd -    # go to previous dir",
      ],
    },
    {
      id: "search",
      label: "find & rg",
      description: "Find files and search contents with find/rg",
      tree: SEARCH_TREE,
      defaultExpanded: [
        "/",
        "/data",
        "/data/projects",
        "/data/projects/webapp",
        "/data/projects/webapp/src",
      ],
      defaultSelected: "/data/projects/webapp/src/app.tsx",
      terminalLines: [
        '$ rg "TODO" /data/projects/webapp/',
        "src/app.tsx:  // TODO: add auth",
        "src/config.ts: // TODO: env vars",
        '$ fd ".tsx" /data/projects/webapp/',
      ],
    },
    {
      id: "permissions",
      label: "Permissions",
      description: "Understand rwx permission bits",
      tree: PERMS_TREE,
      defaultExpanded: ["/", "/home", "/home/ubuntu"],
      defaultSelected: "/home/ubuntu/deploy.sh",
      terminalLines: [
        "$ ls -la ~/",
        "# drwxr-x--- = dir, owner:rwx, group:r-x, other:---",
        "$ chmod 600 secrets.env",
        "$ chmod +x deploy.sh",
      ],
    },
  ];
}

function InteractiveFilesystemTree() {
  const scenarios = useMemo(() => buildScenarios(), []);
  const [activeScenarioId, setActiveScenarioId] = useState("home");
  const activeScenario = useMemo(
    () => scenarios.find((s) => s.id === activeScenarioId) ?? scenarios[0],
    [scenarios, activeScenarioId],
  );

  const [expanded, setExpanded] = useState<Set<string>>(
    () => new Set(scenarios[0].defaultExpanded),
  );
  const [selectedPath, setSelectedPath] = useState(scenarios[0].defaultSelected);
  const [terminalHistory, setTerminalHistory] = useState<string[]>(() => [
    ...scenarios[0].terminalLines,
  ]);
  const [showDetail, setShowDetail] = useState(true);

  const switchScenario = useCallback(
    (id: string) => {
      const sc = scenarios.find((s) => s.id === id);
      if (!sc) return;
      setActiveScenarioId(id);
      setExpanded(new Set(sc.defaultExpanded));
      setSelectedPath(sc.defaultSelected);
      setTerminalHistory([...sc.terminalLines]);
    },
    [scenarios],
  );

  const toggleExpand = useCallback((path: string) => {
    setExpanded((prev) => {
      const next = new Set(prev);
      if (next.has(path)) {
        next.delete(path);
      } else {
        next.add(path);
      }
      return next;
    });
  }, []);

  const handleSelect = useCallback(
    (path: string, node: TreeNode) => {
      setSelectedPath(path);
      if (node.type === "folder") {
        toggleExpand(path);
        setTerminalHistory((prev) => [...prev.slice(-5), `$ cd ${path}`, `$ ls`]);
      } else {
        const dir = path.substring(0, path.lastIndexOf("/")) || "/";
        setTerminalHistory((prev) => [...prev.slice(-5), `$ ls -la ${dir}/${node.name}`]);
      }
    },
    [toggleExpand],
  );

  const selectedNode = useMemo(
    () => findNode(activeScenario.tree, selectedPath),
    [activeScenario.tree, selectedPath],
  );

  // Build breadcrumb segments from the selected path
  const breadcrumbs = useMemo(() => {
    if (selectedPath === "/") return ["/"];
    return ["/", ...selectedPath.split("/").filter(Boolean)];
  }, [selectedPath]);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className="p-4 sm:p-5">
        <h3 className="font-semibold text-foreground">Filesystem Explorer</h3>
        <p className="mt-1 text-sm text-muted-foreground">Click directories to explore</p>

        <div className="mt-4 grid grid-cols-2 gap-2 sm:flex sm:flex-wrap">
          {scenarios.map((sc) => (
            <button
              key={sc.id}
              type="button"
              aria-pressed={sc.id === activeScenarioId}
              onClick={() => switchScenario(sc.id)}
              className={cn(
                "min-h-11 rounded-md border px-3 text-sm font-medium transition-colors",
                sc.id === activeScenarioId
                  ? "border-primary text-primary"
                  : "border-border text-muted-foreground hover:text-foreground",
              )}
            >
              {sc.label}
            </button>
          ))}
        </div>
        <p className="mt-4 text-sm text-foreground">{activeScenario.description}</p>
      </div>

      {/* Breadcrumb trail */}
      <div className="flex flex-wrap items-center gap-1 border-t border-border px-4 py-3 text-xs text-muted-foreground sm:px-5">
        <span className="mr-1">Path:</span>
        {breadcrumbs.map((segment, i) => (
          <span key={i} className="flex min-w-0 items-center gap-1">
            {i > 0 && <ChevronRight className="h-3 w-3 shrink-0" />}
            <span
              className={cn("font-mono", i === breadcrumbs.length - 1 && "text-primary")}
            >
              {segment}
            </span>
          </span>
        ))}
      </div>

      {/* Main content area: tree + detail panel */}
      <div className="flex flex-col border-t border-border max-md:divide-y max-md:divide-border md:flex-row md:divide-x md:divide-border">
        <div className="max-h-[30rem] min-w-0 flex-1 overflow-y-auto p-2 font-mono text-sm sm:p-3">
          <TreeNodeRow
            key={activeScenarioId}
            node={activeScenario.tree}
            path="/"
            expanded={expanded}
            selectedPath={selectedPath}
            onSelect={handleSelect}
          />
        </div>

        {showDetail && selectedNode && (
          <FileDetailPanel
            node={selectedNode}
            path={selectedPath}
            isPermissionsScenario={activeScenarioId === "permissions"}
          />
        )}
      </div>

      <div className="flex justify-between border-t border-border px-4 text-sm font-medium sm:px-5">
        <button
          type="button"
          onClick={() => setShowDetail((p) => !p)}
          className="min-h-11 text-muted-foreground transition-colors hover:text-foreground focus-visible:-outline-offset-2"
        >
          {showDetail ? "Hide details" : "Show details"}
        </button>
        <button
          type="button"
          onClick={() => setTerminalHistory([...activeScenario.terminalLines])}
          className="min-h-11 text-muted-foreground transition-colors hover:text-foreground focus-visible:-outline-offset-2"
        >
          Reset terminal
        </button>
      </div>

      {/* Terminal simulation: the last six lines */}
      <div className="min-h-36 border-t border-border bg-background px-4 py-3 font-mono text-xs leading-5 text-muted-foreground sm:px-5">
        {terminalHistory.slice(-6).map((line, i) => (
          <p
            key={i}
            className={cn("break-words", line.startsWith("$") && "text-foreground")}
          >
            {line}
          </p>
        ))}
      </div>
    </div>
  );
}

// =============================================================================
// FILE DETAIL PANEL - Shows metadata for the selected file/folder
// =============================================================================

function FileDetailPanel({
  node,
  path,
  isPermissionsScenario,
}: {
  node: TreeNode;
  path: string;
  isPermissionsScenario: boolean;
}) {
  return (
    <div className="shrink-0 p-4 text-sm sm:p-5 md:w-80">
      <p className="break-words font-semibold text-foreground">{node.name}</p>
      <p className="break-all font-mono text-xs text-muted-foreground">{path}</p>

      {node.description && <p className="mt-3 text-foreground">{node.description}</p>}

      <dl className="mt-4 divide-y divide-border border-y border-border">
        {node.permissions && <DetailRow label="Perms" value={node.permissions} />}
        {node.owner && <DetailRow label="Owner" value={`${node.owner}:${node.group ?? ""}`} />}
        {node.size && <DetailRow label="Size" value={node.size} />}
        {node.modified && <DetailRow label="Modified" value={node.modified} />}
      </dl>

      {/* Permissions breakdown (detailed in permissions scenario) */}
      {node.permissions && isPermissionsScenario && (
        <PermissionsBreakdown permissions={node.permissions} />
      )}
    </div>
  );
}

function DetailRow({ label, value }: { label: string; value: string }) {
  return (
    <div className="flex justify-between gap-3 py-1.5">
      <dt className="text-muted-foreground">{label}</dt>
      <dd className="font-mono text-xs leading-5 text-foreground">{value}</dd>
    </div>
  );
}

// =============================================================================
// PERMISSIONS BREAKDOWN - Visual rwx display
// =============================================================================

function PermissionsBreakdown({ permissions }: { permissions: string }) {
  // e.g. "-rwxr-xr--" or "drwxr-x---"
  const chars = permissions.split("");
  if (chars.length < 10) return null;

  const typeChar = chars[0];
  const owner = chars.slice(1, 4);
  const group = chars.slice(4, 7);
  const other = chars.slice(7, 10);

  return (
    <div className="mt-5">
      <p className="font-semibold text-foreground">Permission Breakdown</p>
      <p className="mt-1 text-xs text-muted-foreground">
        Type: <span className="font-mono text-foreground">{typeChar}</span>
        {" = "}
        {typeChar === "d" ? "directory" : typeChar === "l" ? "symlink" : "file"}
      </p>

      {/* Three columns: owner, group, other */}
      <div className="mt-3 grid grid-cols-3 gap-3">
        <PermColumn label="Owner" bits={owner} />
        <PermColumn label="Group" bits={group} />
        <PermColumn label="Other" bits={other} />
      </div>
    </div>
  );
}

function PermColumn({ label, bits }: { label: string; bits: string[] }) {
  return (
    <div className="text-xs">
      <p className="border-b border-border pb-1.5 font-semibold text-foreground">{label}</p>
      {["read", "write", "execute"].map((name, i) => (
        <p key={name} className="mt-1.5 flex gap-1.5 text-muted-foreground">
          <span
            className={cn("font-mono font-bold", bits[i] !== "-" && "text-primary")}
          >
            {bits[i]}
          </span>
          <span className={cn(bits[i] !== "-" && "text-foreground")}>{name}</span>
        </p>
      ))}
    </div>
  );
}

// =============================================================================
// TREE NODE ROW - Individual row in the file tree
// =============================================================================

function TreeNodeRow({
  node,
  path,
  expanded,
  selectedPath,
  onSelect,
}: {
  node: TreeNode;
  path: string;
  expanded: Set<string>;
  selectedPath: string;
  onSelect: (path: string, node: TreeNode) => void;
}) {
  const isExpanded = expanded.has(path);
  const isSelected = selectedPath === path;
  const isFolder = node.type === "folder";
  const hasChildren = isFolder && node.children && node.children.length > 0;
  const Icon = isFolder ? (node.isHome ? Home : Folder) : FILE_ICONS[node.kind ?? "file"];

  return (
    <div>
      <button
        type="button"
        aria-expanded={isFolder ? isExpanded : undefined}
        aria-current={isSelected || undefined}
        onClick={() => onSelect(path, node)}
        className={cn(
          "flex min-h-11 w-full items-center gap-2 rounded-md px-2 text-left transition-colors focus-visible:-outline-offset-2 sm:min-h-8",
          isSelected ? "bg-muted text-primary" : "text-foreground hover:bg-muted",
        )}
      >
        {/* Expand/collapse chevron for folders */}
        {isFolder ? (
          <ChevronRight
            className={cn(
              "h-3 w-3 shrink-0 text-muted-foreground transition-transform",
              isExpanded && "rotate-90",
            )}
          />
        ) : (
          <span className="w-3 shrink-0" />
        )}
        <Icon className={cn("h-4 w-4 shrink-0", !isSelected && "text-muted-foreground")} />
        <span className={cn("truncate", isFolder && "font-medium")}>
          {node.name}
          {isFolder && node.name !== "/" && "/"}
        </span>
        {node.isHome && (
          <span className="shrink-0 text-xs text-muted-foreground">~ home</span>
        )}
        {!isFolder && node.size && (
          <span className="ml-auto shrink-0 text-xs text-muted-foreground">{node.size}</span>
        )}
        {isFolder && node.permissions && (
          <span className="ml-auto hidden shrink-0 text-xs text-muted-foreground sm:inline">
            {node.permissions}
          </span>
        )}
      </button>

      {isExpanded && hasChildren && (
        <div className="ml-[13px] border-l border-border pl-1.5">
          {node.children!.map((child) => {
            const childPath = path === "/" ? `/${child.name}` : `${path}/${child.name}`;
            return (
              <TreeNodeRow
                key={childPath}
                node={child}
                path={childPath}
                expanded={expanded}
                selectedPath={selectedPath}
                onSelect={onSelect}
              />
            );
          })}
        </div>
      )}
    </div>
  );
}

const FILE_ICONS: Record<FileKind, typeof FileText> = {
  folder: Folder,
  file: FileText,
  config: Settings,
  script: FileCode,
  key: Key,
  log: ScrollText,
  json: FileJson,
  lock: FileLock,
  binary: Database,
};

// =============================================================================
// FIND NODE UTILITY
// =============================================================================

function findNode(root: TreeNode, targetPath: string): TreeNode | null {
  if (targetPath === "/") return root;
  const segments = targetPath.split("/").filter(Boolean);
  let current: TreeNode | undefined = root;
  for (const seg of segments) {
    current = current?.children?.find((c) => c.name === seg);
    if (!current) return null;
  }
  return current ?? null;
}

// =============================================================================
// VERIFICATION CARD - Success state indicator
// =============================================================================
function VerificationCard() {
  return (
    <div className="flex items-start gap-3">
      <CheckCircle2 aria-hidden="true" className="mt-0.5 h-5 w-5 shrink-0 text-green" />
      <div className="min-w-0">
        <h3 className="font-semibold text-foreground">All Commands Work?</h3>
        <p className="mt-0.5 text-muted-foreground">You&apos;re ready for the next lesson.</p>
      </div>
    </div>
  );
}
