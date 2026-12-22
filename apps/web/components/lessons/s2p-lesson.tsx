"use client";

import {
  Calculator,
  Check,
  CheckSquare,
  ChevronDown,
  Clipboard,
  FileCode,
  Filter,
  FolderOpen,
  Gauge,
  ListFilter,
  Play,
  Square,
  Terminal,
  Zap,
} from "lucide-react";
import { useCallback, useEffect, useMemo, useState } from "react";
import { cn } from "@/lib/utils";
import {
  BulletList,
  CodeBlock,
  CommandList,
  Divider,
  FeatureCard,
  FeatureGrid,
  GoalBanner,
  Highlight,
  Paragraph,
  Section,
  TipBox,
} from "./lesson-components";

export function S2pLesson() {
  return (
    <div className="space-y-8">
      <GoalBanner>
        Combine source code files into LLM-ready prompts with interactive file selection and token
        counting.
      </GoalBanner>

      {/* Section 1: What Is S2P */}
      <Section title="What Is S2P?" icon={<FileCode className="h-5 w-5" />} delay={0.1}>
        <Paragraph>
          <Highlight>S2P (Source to Prompt TUI)</Highlight> is a terminal-based tool for combining
          source code files into a single, LLM-ready prompt. It provides an interactive file browser
          where you can select exactly which files to include, see the combined output in real-time,
          and track your token count as you go.
        </Paragraph>
        <Paragraph>
          Crafting prompts with code context is tedious when done manually. S2P lets you
          interactively navigate your codebase, toggle files on/off, preview the combined output,
          and copy everything to your clipboard in one keystroke. It respects your .gitignore
          automatically.
        </Paragraph>

        <div className="mt-8">
          <FeatureGrid>
            <FeatureCard
              icon={<FolderOpen className="h-5 w-5" />}
              title="Interactive Selection"
              description="Browse and toggle files visually"
              gradient="from-green-500/20 to-emerald-500/20"
            />
            <FeatureCard
              icon={<Calculator className="h-5 w-5" />}
              title="Token Counting"
              description="tiktoken-accurate, real-time"
              gradient="from-blue-500/20 to-indigo-500/20"
            />
            <FeatureCard
              icon={<Clipboard className="h-5 w-5" />}
              title="Clipboard Copy"
              description="One keystroke to copy output"
              gradient="from-purple-500/20 to-violet-500/20"
            />
            <FeatureCard
              icon={<ListFilter className="h-5 w-5" />}
              title="Gitignore-Aware"
              description="Respects .gitignore automatically"
              gradient="from-amber-500/20 to-orange-500/20"
            />
          </FeatureGrid>
        </div>
      </Section>

      <Divider />

      {/* Section 2: Essential Commands */}
      <Section title="Essential Commands" icon={<Terminal className="h-5 w-5" />} delay={0.2}>
        <CommandList
          commands={[
            { command: "s2p", description: "Launch interactive TUI in current directory" },
            { command: "s2p /path/to/project", description: "Open specific directory" },
            { command: "s2p --help", description: "Show all options" },
          ]}
        />

        <TipBox variant="info">
          S2P is a terminal UI built with React and Ink. Use arrow keys to move (j/k also work),
          Space to toggle files, Ctrl+G to generate the prompt, and y to copy it. There are no
          CLI filter flags: <code>s2p</code> takes only a directory.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 3: TUI Navigation */}
      <Section title="TUI Navigation" icon={<Zap className="h-5 w-5" />} delay={0.3}>
        <Paragraph>
          Once you launch S2P, you get an interactive file browser. Here are the key controls:
        </Paragraph>
        <CodeBlock
          code={`# Keyboard Controls
j/k or ↑/↓    Move cursor
h/l or ←/→    Collapse/expand directory
Space/Enter   Toggle file / expand directory
/ or f        Filter by path
a / A         Select / deselect files matching the filter
Ctrl+G        Generate combined prompt
y / w         Copy / save (output view)
Esc (twice)   Quit`}
        />

        <Paragraph>
          The interface shows you the total token count in real-time as you select files. This helps
          you stay within Claude&apos;s or GPT&apos;s context window limits.
        </Paragraph>
      </Section>

      <Divider />

      {/* Interactive Source Combiner Demo */}
      <Section
        title="Try It: Source Bundling Laboratory"
        icon={<Gauge className="h-5 w-5" />}
        delay={0.35}
      >
        <Paragraph>
          Explore different project types below. Toggle source files, apply a file filter, and watch
          S2P scan, measure, and combine them into a single LLM-ready prompt.
        </Paragraph>
        <InteractiveSourceCombiner />
        <TipBox variant="tip">
          In the real S2P TUI, press <strong>Space</strong> to toggle files, <strong>/</strong>{" "}
          to filter by path, <strong>Ctrl+G</strong> to generate the prompt, and{" "}
          <strong>y</strong> to copy it to your clipboard. There are no CLI filter flags.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 4: Example Workflow */}
      <Section title="Example Workflow" icon={<Play className="h-5 w-5" />} delay={0.4}>
        <CodeBlock
          code={`# Navigate to your project
cd /data/projects/my-app

# Launch S2P
s2p

# In the TUI:
# 1. Navigate to src/ directory
# 2. Select relevant TypeScript files
# 3. Watch token count update
# 4. Press Ctrl+G to generate, then 'y' to copy

# Now paste into Claude/GPT with your question:
# "Here's my source code. Can you help me..."`}
        />

        <TipBox variant="tip">
          S2P emits a structured, XML-like prompt (&lt;preamble&gt;, &lt;goal&gt;,
          &lt;project_structure&gt;, &lt;files&gt;), with each &lt;file&gt; tagged by path, lang and
          tokens, making it easy for LLMs to understand the code structure.
        </TipBox>
      </Section>

      <Divider />

      {/* Section 5: Synergies */}
      <Section
        title="Synergies with Other Tools"
        icon={<FileCode className="h-5 w-5" />}
        delay={0.5}
      >
        <Paragraph>S2P works alongside other flywheel tools:</Paragraph>
        <BulletList
          items={[
            <span key="cass">
              <strong>CASS:</strong> The prompts you create with S2P can be searched later in your
              agent session history.
            </span>,
            <span key="cm">
              <strong>CM (CASS Memory):</strong> Use S2P outputs as reference material when
              extracting rules for your memory playbook.
            </span>,
            <span key="ntm">
              <strong>NTM:</strong> Launch S2P in a dedicated tmux pane while your agent works in
              another.
            </span>,
          ]}
        />
      </Section>
    </div>
  );
}

// =============================================================================
// PROJECT TYPE DATA
// =============================================================================

interface ProjectFile {
  name: string;
  path: string;
  tokens: number;
  language: string;
  content: string;
  /** Depth in the tree (0 = root) */
  depth: number;
  /** Whether it's a directory */
  isDir: boolean;
  /** Matches current glob filter? */
  excluded?: boolean;
}

interface ProjectType {
  id: string;
  label: string;
  contextLimit: number;
  globFilter: string;
  description: string;
  files: ProjectFile[];
}

const PROJECT_TYPES: ProjectType[] = [
  {
    id: "react",
    label: "React App",
    contextLimit: 32000,
    globFilter: "**/*.{tsx,ts}",
    description: "Next.js frontend with components and hooks",
    files: [
      { name: "src/", path: "src/", tokens: 0, language: "", content: "", depth: 0, isDir: true },
      {
        name: "app.tsx",
        path: "src/app.tsx",
        tokens: 1800,
        language: "tsx",
        depth: 1,
        isDir: false,
        content: `import { Routes, Route } from 'react-router-dom';\nimport { AuthProvider } from './context/auth';\nimport { Dashboard } from './pages/dashboard';\nimport { Login } from './pages/login';\n\nexport function App() {\n  return (\n    <AuthProvider>\n      <Routes>\n        <Route path="/login" element={<Login />} />\n        <Route path="/*" element={<Dashboard />} />\n      </Routes>\n    </AuthProvider>\n  );\n}`,
      },
      {
        name: "hooks/",
        path: "src/hooks/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "useAuth.ts",
        path: "src/hooks/useAuth.ts",
        tokens: 2400,
        language: "ts",
        depth: 2,
        isDir: false,
        content: `import { useContext, useCallback } from 'react';\nimport { AuthContext } from '../context/auth';\n\nexport function useAuth() {\n  const ctx = useContext(AuthContext);\n  const login = useCallback(async (email: string, pass: string) => {\n    const res = await fetch('/api/auth/login', {\n      method: 'POST',\n      body: JSON.stringify({ email, pass }),\n    });\n    const { token } = await res.json();\n    ctx.setToken(token);\n  }, [ctx]);\n  return { ...ctx, login };\n}`,
      },
      {
        name: "useQuery.ts",
        path: "src/hooks/useQuery.ts",
        tokens: 3100,
        language: "ts",
        depth: 2,
        isDir: false,
        content: `import { useState, useEffect } from 'react';\n\nexport function useQuery<T>(url: string) {\n  const [data, setData] = useState<T | null>(null);\n  const [loading, setLoading] = useState(true);\n  const [error, setError] = useState<Error | null>(null);\n  useEffect(() => {\n    fetch(url)\n      .then(r => r.json())\n      .then(setData)\n      .catch(setError)\n      .finally(() => setLoading(false));\n  }, [url]);\n  return { data, loading, error };\n}`,
      },
      {
        name: "components/",
        path: "src/components/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "Button.tsx",
        path: "src/components/Button.tsx",
        tokens: 1200,
        language: "tsx",
        depth: 2,
        isDir: false,
        content: `interface ButtonProps {\n  variant?: 'primary' | 'secondary';\n  children: React.ReactNode;\n  onClick?: () => void;\n}\n\nexport function Button({ variant = 'primary', children, onClick }: ButtonProps) {\n  return (\n    <button\n      className={\`btn btn-\${variant}\`}\n      onClick={onClick}\n    >\n      {children}\n    </button>\n  );\n}`,
      },
      {
        name: "DataTable.tsx",
        path: "src/components/DataTable.tsx",
        tokens: 4500,
        language: "tsx",
        depth: 2,
        isDir: false,
        content: `import { useQuery } from '../hooks/useQuery';\nimport { Spinner } from './Spinner';\n\ninterface Column<T> {\n  key: keyof T;\n  header: string;\n  render?: (val: T[keyof T]) => React.ReactNode;\n}\n\nexport function DataTable<T extends Record<string, unknown>>({\n  url, columns\n}: { url: string; columns: Column<T>[] }) {\n  const { data, loading } = useQuery<T[]>(url);\n  if (loading) return <Spinner />;\n  return (\n    <table>\n      <thead><tr>{columns.map(c => <th key={String(c.key)}>{c.header}</th>)}</tr></thead>\n      <tbody>{data?.map((row, i) => (\n        <tr key={i}>{columns.map(c => <td key={String(c.key)}>{c.render ? c.render(row[c.key]) : String(row[c.key])}</td>)}</tr>\n      ))}</tbody>\n    </table>\n  );\n}`,
      },
      {
        name: "package.json",
        path: "package.json",
        tokens: 650,
        language: "json",
        depth: 0,
        isDir: false,
        content: `{\n  "name": "react-dashboard",\n  "version": "1.0.0",\n  "dependencies": {\n    "react": "^19.0.0",\n    "react-router-dom": "^7.0.0"\n  }\n}`,
      },
      {
        name: "tsconfig.json",
        path: "tsconfig.json",
        tokens: 420,
        language: "json",
        depth: 0,
        isDir: false,
        content: `{\n  "compilerOptions": {\n    "target": "ES2022",\n    "jsx": "react-jsx",\n    "strict": true\n  }\n}`,
      },
    ],
  },
  {
    id: "go-service",
    label: "Go Service",
    contextLimit: 32000,
    globFilter: "**/*.go",
    description: "HTTP API service with middleware and handlers",
    files: [
      { name: "cmd/", path: "cmd/", tokens: 0, language: "", content: "", depth: 0, isDir: true },
      {
        name: "main.go",
        path: "cmd/main.go",
        tokens: 1600,
        language: "go",
        depth: 1,
        isDir: false,
        content: `package main\n\nimport (\n\t"log"\n\t"net/http"\n\t"myapp/internal/handler"\n\t"myapp/internal/middleware"\n)\n\nfunc main() {\n\tmux := http.NewServeMux()\n\tmux.HandleFunc("/api/users", handler.ListUsers)\n\tmux.HandleFunc("/api/health", handler.Health)\n\n\tstack := middleware.Chain(\n\t\tmiddleware.Logger,\n\t\tmiddleware.CORS,\n\t\tmiddleware.Auth,\n\t)\n\tlog.Fatal(http.ListenAndServe(":8080", stack(mux)))\n}`,
      },
      {
        name: "internal/",
        path: "internal/",
        tokens: 0,
        language: "",
        content: "",
        depth: 0,
        isDir: true,
      },
      {
        name: "handler/",
        path: "internal/handler/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "users.go",
        path: "internal/handler/users.go",
        tokens: 2800,
        language: "go",
        depth: 2,
        isDir: false,
        content: `package handler\n\nimport (\n\t"encoding/json"\n\t"net/http"\n\t"myapp/internal/store"\n)\n\nfunc ListUsers(w http.ResponseWriter, r *http.Request) {\n\tusers, err := store.DB.ListUsers(r.Context())\n\tif err != nil {\n\t\thttp.Error(w, err.Error(), 500)\n\t\treturn\n\t}\n\tw.Header().Set("Content-Type", "application/json")\n\tjson.NewEncoder(w).Encode(users)\n}`,
      },
      {
        name: "health.go",
        path: "internal/handler/health.go",
        tokens: 800,
        language: "go",
        depth: 2,
        isDir: false,
        content: `package handler\n\nimport "net/http"\n\nfunc Health(w http.ResponseWriter, _ *http.Request) {\n\tw.WriteHeader(http.StatusOK)\n\tw.Write([]byte("ok"))\n}`,
      },
      {
        name: "middleware/",
        path: "internal/middleware/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "auth.go",
        path: "internal/middleware/auth.go",
        tokens: 3200,
        language: "go",
        depth: 2,
        isDir: false,
        content: `package middleware\n\nimport (\n\t"context"\n\t"net/http"\n\t"strings"\n\t"myapp/internal/auth"\n)\n\nfunc Auth(next http.Handler) http.Handler {\n\treturn http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {\n\t\ttoken := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")\n\t\tclaims, err := auth.Verify(token)\n\t\tif err != nil {\n\t\t\thttp.Error(w, "unauthorized", 401)\n\t\t\treturn\n\t\t}\n\t\tctx := context.WithValue(r.Context(), "claims", claims)\n\t\tnext.ServeHTTP(w, r.WithContext(ctx))\n\t})\n}`,
      },
      {
        name: "go.mod",
        path: "go.mod",
        tokens: 350,
        language: "go",
        depth: 0,
        isDir: false,
        content: `module myapp\n\ngo 1.22\n\nrequire (\n\tgithub.com/lib/pq v1.10.9\n)`,
      },
      {
        name: "Makefile",
        path: "Makefile",
        tokens: 480,
        language: "makefile",
        depth: 0,
        isDir: false,
        content: `build:\n\tgo build -o bin/server ./cmd\n\ntest:\n\tgo test ./...\n\nlint:\n\tgolangci-lint run`,
      },
    ],
  },
  {
    id: "rust-cli",
    label: "Rust CLI",
    contextLimit: 32000,
    globFilter: "**/*.rs",
    description: "CLI tool with clap argument parsing",
    files: [
      { name: "src/", path: "src/", tokens: 0, language: "", content: "", depth: 0, isDir: true },
      {
        name: "main.rs",
        path: "src/main.rs",
        tokens: 1900,
        language: "rust",
        depth: 1,
        isDir: false,
        content: `use clap::Parser;\nmod commands;\nmod config;\n\n#[derive(Parser)]\n#[command(name = "mytool", about = "A fast CLI tool")]\nenum Cli {\n    Init { path: Option<String> },\n    Run { #[arg(short, long)] verbose: bool },\n    Check,\n}\n\nfn main() -> anyhow::Result<()> {\n    let cli = Cli::parse();\n    match cli {\n        Cli::Init { path } => commands::init(path),\n        Cli::Run { verbose } => commands::run(verbose),\n        Cli::Check => commands::check(),\n    }\n}`,
      },
      {
        name: "commands/",
        path: "src/commands/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "mod.rs",
        path: "src/commands/mod.rs",
        tokens: 600,
        language: "rust",
        depth: 2,
        isDir: false,
        content: `pub mod init;\npub mod run;\npub mod check;\n\npub use init::init;\npub use run::run;\npub use check::check;`,
      },
      {
        name: "init.rs",
        path: "src/commands/init.rs",
        tokens: 2200,
        language: "rust",
        depth: 2,
        isDir: false,
        content: `use std::fs;\nuse std::path::PathBuf;\nuse crate::config::Config;\n\npub fn init(path: Option<String>) -> anyhow::Result<()> {\n    let dir = path.map(PathBuf::from).unwrap_or_else(|| {\n        std::env::current_dir().expect("no cwd")\n    });\n    let config = Config::default();\n    let toml = toml::to_string_pretty(&config)?;\n    fs::write(dir.join("config.toml"), toml)?;\n    println!("Initialized in {}", dir.display());\n    Ok(())\n}`,
      },
      {
        name: "run.rs",
        path: "src/commands/run.rs",
        tokens: 3400,
        language: "rust",
        depth: 2,
        isDir: false,
        content: `use crate::config::Config;\nuse std::process::Command;\n\npub fn run(verbose: bool) -> anyhow::Result<()> {\n    let config = Config::load()?;\n    for task in &config.tasks {\n        if verbose {\n            eprintln!("Running: {}", task.name);\n        }\n        let status = Command::new(&task.command)\n            .args(&task.args)\n            .status()?;\n        if !status.success() {\n            anyhow::bail!("Task '{}' failed", task.name);\n        }\n    }\n    Ok(())\n}`,
      },
      {
        name: "config.rs",
        path: "src/config.rs",
        tokens: 1800,
        language: "rust",
        depth: 1,
        isDir: false,
        content: `use serde::{Deserialize, Serialize};\n\n#[derive(Debug, Serialize, Deserialize)]\npub struct Config {\n    pub name: String,\n    pub tasks: Vec<Task>,\n}\n\n#[derive(Debug, Serialize, Deserialize)]\npub struct Task {\n    pub name: String,\n    pub command: String,\n    pub args: Vec<String>,\n}\n\nimpl Config {\n    pub fn load() -> anyhow::Result<Self> {\n        let text = std::fs::read_to_string("config.toml")?;\n        Ok(toml::from_str(&text)?)\n    }\n}`,
      },
      {
        name: "Cargo.toml",
        path: "Cargo.toml",
        tokens: 520,
        language: "toml",
        depth: 0,
        isDir: false,
        content: `[package]\nname = "mytool"\nversion = "0.1.0"\nedition = "2021"\n\n[dependencies]\nclap = { version = "4", features = ["derive"] }\nanyhow = "1"\ntoml = "0.8"\nserde = { version = "1", features = ["derive"] }`,
      },
    ],
  },
  {
    id: "python-ml",
    label: "Python ML",
    contextLimit: 128000,
    globFilter: "**/*.py",
    description: "ML training pipeline with data loaders",
    files: [
      { name: "src/", path: "src/", tokens: 0, language: "", content: "", depth: 0, isDir: true },
      {
        name: "train.py",
        path: "src/train.py",
        tokens: 4200,
        language: "python",
        depth: 1,
        isDir: false,
        content: `import torch\nfrom torch.utils.data import DataLoader\nfrom model import TransformerModel\nfrom data import TextDataset\nfrom config import TrainConfig\n\ndef train(cfg: TrainConfig):\n    dataset = TextDataset(cfg.data_path, cfg.seq_len)\n    loader = DataLoader(dataset, batch_size=cfg.batch_size, shuffle=True)\n    model = TransformerModel(cfg).cuda()\n    optimizer = torch.optim.AdamW(model.parameters(), lr=cfg.lr)\n\n    for epoch in range(cfg.epochs):\n        for batch in loader:\n            loss = model(batch.cuda()).loss\n            loss.backward()\n            optimizer.step()\n            optimizer.zero_grad()\n        print(f"Epoch {epoch}: loss={loss.item():.4f}")`,
      },
      {
        name: "model.py",
        path: "src/model.py",
        tokens: 5800,
        language: "python",
        depth: 1,
        isDir: false,
        content: `import torch\nimport torch.nn as nn\nimport math\n\nclass TransformerModel(nn.Module):\n    def __init__(self, cfg):\n        super().__init__()\n        self.embed = nn.Embedding(cfg.vocab_size, cfg.d_model)\n        self.pos = nn.Embedding(cfg.seq_len, cfg.d_model)\n        layer = nn.TransformerEncoderLayer(\n            d_model=cfg.d_model,\n            nhead=cfg.n_heads,\n            dim_feedforward=cfg.d_ff,\n            dropout=cfg.dropout,\n            batch_first=True,\n        )\n        self.transformer = nn.TransformerEncoder(layer, cfg.n_layers)\n        self.head = nn.Linear(cfg.d_model, cfg.vocab_size)\n\n    def forward(self, x):\n        pos = torch.arange(x.size(1), device=x.device)\n        h = self.embed(x) + self.pos(pos)\n        h = self.transformer(h)\n        return self.head(h)`,
      },
      {
        name: "data.py",
        path: "src/data.py",
        tokens: 2900,
        language: "python",
        depth: 1,
        isDir: false,
        content: `import torch\nfrom torch.utils.data import Dataset\nfrom pathlib import Path\n\nclass TextDataset(Dataset):\n    def __init__(self, path: str, seq_len: int):\n        text = Path(path).read_text()\n        self.tokens = [ord(c) for c in text]  # simple char encoding\n        self.seq_len = seq_len\n\n    def __len__(self):\n        return len(self.tokens) - self.seq_len\n\n    def __getitem__(self, idx):\n        chunk = self.tokens[idx:idx + self.seq_len + 1]\n        return torch.tensor(chunk[:-1]), torch.tensor(chunk[1:])`,
      },
      {
        name: "config.py",
        path: "src/config.py",
        tokens: 1100,
        language: "python",
        depth: 1,
        isDir: false,
        content: `from dataclasses import dataclass\n\n@dataclass\nclass TrainConfig:\n    data_path: str = "data/corpus.txt"\n    seq_len: int = 512\n    batch_size: int = 32\n    d_model: int = 256\n    n_heads: int = 8\n    n_layers: int = 6\n    d_ff: int = 1024\n    dropout: float = 0.1\n    vocab_size: int = 256\n    lr: float = 3e-4\n    epochs: int = 10`,
      },
      {
        name: "evaluate.py",
        path: "src/evaluate.py",
        tokens: 2100,
        language: "python",
        depth: 1,
        isDir: false,
        content: `import torch\nfrom model import TransformerModel\nfrom config import TrainConfig\n\ndef evaluate(checkpoint: str):\n    cfg = TrainConfig()\n    model = TransformerModel(cfg)\n    model.load_state_dict(torch.load(checkpoint))\n    model.eval()\n    # Run evaluation metrics\n    print("Model loaded, running eval...")`, // ubs:ignore[js.security.eval] Display-only Python sample rendered as React text; model.eval() switches PyTorch inference mode and is not JavaScript eval.
      },
      {
        name: "requirements.txt",
        path: "requirements.txt",
        tokens: 180,
        language: "txt",
        depth: 0,
        isDir: false,
        content: `torch>=2.2\nnumpy>=1.26\ntqdm>=4.66`,
      },
      {
        name: "pyproject.toml",
        path: "pyproject.toml",
        tokens: 340,
        language: "toml",
        depth: 0,
        isDir: false,
        content: `[project]\nname = "ml-pipeline"\nversion = "0.1.0"\nrequires-python = ">=3.11"\n\n[tool.ruff]\nline-length = 100`,
      },
    ],
  },
  {
    id: "monorepo",
    label: "Monorepo",
    contextLimit: 200000,
    globFilter: "**/*.{ts,tsx}",
    description: "Turborepo monorepo with shared packages",
    files: [
      {
        name: "packages/",
        path: "packages/",
        tokens: 0,
        language: "",
        content: "",
        depth: 0,
        isDir: true,
      },
      {
        name: "ui/",
        path: "packages/ui/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "Button.tsx",
        path: "packages/ui/Button.tsx",
        tokens: 1400,
        language: "tsx",
        depth: 2,
        isDir: false,
        content: `import { forwardRef } from 'react';\nimport { cn } from '@repo/utils';\n\nexport const Button = forwardRef<\n  HTMLButtonElement,\n  React.ButtonHTMLAttributes<HTMLButtonElement> & { variant?: 'primary' | 'ghost' }\n>(({ variant = 'primary', className, ...props }, ref) => (\n  <button ref={ref} className={cn('btn', variant, className)} {...props} />\n));`,
      },
      {
        name: "index.ts",
        path: "packages/ui/index.ts",
        tokens: 300,
        language: "ts",
        depth: 2,
        isDir: false,
        content: `export { Button } from './Button';\nexport { Input } from './Input';\nexport { Modal } from './Modal';`,
      },
      {
        name: "utils/",
        path: "packages/utils/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "cn.ts",
        path: "packages/utils/cn.ts",
        tokens: 450,
        language: "ts",
        depth: 2,
        isDir: false,
        content: `import { clsx, type ClassValue } from 'clsx';\nimport { twMerge } from 'tailwind-merge';\n\nexport function cn(...inputs: ClassValue[]) {\n  return twMerge(clsx(inputs));\n}`,
      },
      { name: "apps/", path: "apps/", tokens: 0, language: "", content: "", depth: 0, isDir: true },
      {
        name: "web/",
        path: "apps/web/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "page.tsx",
        path: "apps/web/page.tsx",
        tokens: 2200,
        language: "tsx",
        depth: 2,
        isDir: false,
        content: `import { Button } from '@repo/ui';\nimport { useQuery } from './hooks/useQuery';\n\nexport default function Home() {\n  const { data } = useQuery('/api/dashboard');\n  return (\n    <main>\n      <h1>Dashboard</h1>\n      <Button onClick={() => console.log('clicked')}>Action</Button>\n      <pre>{JSON.stringify(data, null, 2)}</pre>\n    </main>\n  );\n}`,
      },
      {
        name: "api/",
        path: "apps/api/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "server.ts",
        path: "apps/api/server.ts",
        tokens: 3100,
        language: "ts",
        depth: 2,
        isDir: false,
        content: `import Fastify from 'fastify';\nimport { z } from 'zod';\n\nconst app = Fastify({ logger: true });\n\napp.get('/api/dashboard', async () => {\n  return { status: 'ok', uptime: process.uptime() };\n});\n\napp.listen({ port: 3001 });`,
      },
      {
        name: "turbo.json",
        path: "turbo.json",
        tokens: 380,
        language: "json",
        depth: 0,
        isDir: false,
        content: `{\n  "pipeline": {\n    "build": { "dependsOn": ["^build"] },\n    "dev": { "cache": false },\n    "lint": {}\n  }\n}`,
      },
    ],
  },
  {
    id: "api-server",
    label: "API Server",
    contextLimit: 32000,
    globFilter: "**/*.ts",
    description: "Express + Prisma REST API with auth",
    files: [
      { name: "src/", path: "src/", tokens: 0, language: "", content: "", depth: 0, isDir: true },
      {
        name: "server.ts",
        path: "src/server.ts",
        tokens: 2400,
        language: "typescript",
        depth: 1,
        isDir: false,
        content: `import express from 'express';\nimport { authRouter } from './routes/auth';\nimport { apiRouter } from './routes/api';\nimport { errorHandler } from './middleware/error';\n\nconst app = express();\napp.use(express.json());\napp.use('/auth', authRouter);\napp.use('/api', apiRouter);\napp.use(errorHandler);\napp.listen(3000);`,
      },
      {
        name: "routes/",
        path: "src/routes/",
        tokens: 0,
        language: "",
        content: "",
        depth: 1,
        isDir: true,
      },
      {
        name: "auth.ts",
        path: "src/routes/auth.ts",
        tokens: 4800,
        language: "typescript",
        depth: 2,
        isDir: false,
        content: `import { Router } from 'express';\nimport { hash, verify } from '../lib/crypto';\nimport { signToken, verifyToken } from '../lib/jwt';\nimport { db } from '../db';\n\nexport const authRouter = Router();\nauthRouter.post('/login', async (req, res) => {\n  const user = await db.users.findByEmail(req.body.email);\n  if (!user || !await verify(req.body.password, user.hash))\n    return res.status(401).json({ error: 'Invalid' });\n  const token = signToken({ sub: user.id, role: user.role });\n  res.json({ token });\n});`,
      },
      {
        name: "api.ts",
        path: "src/routes/api.ts",
        tokens: 3600,
        language: "typescript",
        depth: 2,
        isDir: false,
        content: `import { Router } from 'express';\nimport { requireAuth } from '../middleware/auth';\nimport { db } from '../db';\n\nexport const apiRouter = Router();\napiRouter.use(requireAuth);\n\napiRouter.get('/users', async (_, res) => {\n  const users = await db.users.list();\n  res.json(users);\n});\n\napiRouter.get('/users/:id', async (req, res) => {\n  const user = await db.users.findById(req.params.id);\n  res.json(user);\n});`,
      },
      { name: "db/", path: "src/db/", tokens: 0, language: "", content: "", depth: 1, isDir: true },
      {
        name: "index.ts",
        path: "src/db/index.ts",
        tokens: 3200,
        language: "typescript",
        depth: 2,
        isDir: false,
        content: `import { Pool } from 'pg';\n\nconst pool = new Pool({\n  connectionString: process.env.DATABASE_URL,\n  max: 20,\n  idleTimeoutMillis: 30000,\n});\n\nexport const db = {\n  query: (text: string, params?: unknown[]) =>\n    pool.query(text, params),\n  users: {\n    findByEmail: (email: string) =>\n      pool.query('SELECT * FROM users WHERE email = $1', [email])\n        .then(r => r.rows[0]),\n    list: () => pool.query('SELECT * FROM users').then(r => r.rows),\n  },\n};`,
      },
      {
        name: "schema.prisma",
        path: "prisma/schema.prisma",
        tokens: 1800,
        language: "prisma",
        depth: 0,
        isDir: false,
        content: `generator client {\n  provider = "prisma-client-js"\n}\n\ndatasource db {\n  provider = "postgresql"\n  url      = env("DATABASE_URL")\n}\n\nmodel User {\n  id        String   @id @default(uuid())\n  email     String   @unique\n  hash      String\n  role      String   @default("user")\n  createdAt DateTime @default(now())\n}`,
      },
      {
        name: "package.json",
        path: "package.json",
        tokens: 550,
        language: "json",
        depth: 0,
        isDir: false,
        content: `{\n  "name": "api-server",\n  "scripts": {\n    "dev": "tsx watch src/server.ts",\n    "build": "tsc"\n  },\n  "dependencies": {\n    "express": "^5.0.0",\n    "pg": "^8.12.0"\n  }\n}`,
      },
    ],
  },
];

// =============================================================================
// HELPER: Check if a file matches a glob pattern (simplified frontend check)
// =============================================================================
function matchesGlob(filePath: string, glob: string): boolean {
  // Extract extensions from pattern like **/*.{ts,tsx} or **/*.go
  const extMatch = glob.match(/\*\.(?:\{([^}]+)\}|(\w+))$/);
  if (!extMatch) return true; // no ext filter means match all
  const extensions = extMatch[1]
    ? extMatch[1].split(",").map((e) => `.${e.trim()}`)
    : [`.${extMatch[2]}`];
  return extensions.some((ext) => filePath.endsWith(ext));
}

// =============================================================================
// INTERACTIVE SOURCE COMBINER - Bundling Laboratory
// =============================================================================

function InteractiveSourceCombiner() {
  const [activeProjectIdx, setActiveProjectIdx] = useState(0);
  const [selected, setSelected] = useState<Record<string, boolean>>({});
  const [expandedDirs, setExpandedDirs] = useState<Record<string, boolean>>({});
  const [filterActive, setFilterActive] = useState(false);
  const [showTerminal, setShowTerminal] = useState(false);

  const project = PROJECT_TYPES[activeProjectIdx];
  const sourceFiles = project.files.filter((f) => !f.isDir);

  // Reset selections when switching projects, then auto-expand dirs
  useEffect(() => {
    const timer = setTimeout(() => {
      setSelected({});
      setFilterActive(false);
      setShowTerminal(false);
      // Auto-expand all dirs for the new project
      const dirs: Record<string, boolean> = {};
      for (const f of project.files) {
        if (f.isDir) dirs[f.path] = true;
      }
      setExpandedDirs(dirs);
    }, 0);
    return () => clearTimeout(timer);
  }, [activeProjectIdx, project.files]);

  const visibleFiles = useMemo(() => {
    return project.files.filter((f) => {
      if (f.isDir) return true;
      if (filterActive && !matchesGlob(f.path, project.globFilter)) return false;
      return true;
    });
  }, [project.files, filterActive, project.globFilter]);

  const filteredOutCount = useMemo(() => {
    if (!filterActive) return 0;
    return sourceFiles.filter((f) => !matchesGlob(f.path, project.globFilter)).length;
  }, [sourceFiles, filterActive, project.globFilter]);

  const toggleFile = useCallback((path: string) => {
    setSelected((prev) => ({ ...prev, [path]: !prev[path] }));
  }, []);

  const toggleDir = useCallback((path: string) => {
    setExpandedDirs((prev) => ({ ...prev, [path]: !prev[path] }));
  }, []);

  const selectAll = useCallback(() => {
    const next: Record<string, boolean> = {};
    for (const f of visibleFiles) {
      if (!f.isDir) next[f.path] = true;
    }
    setSelected(next);
  }, [visibleFiles]);

  const deselectAll = useCallback(() => {
    setSelected({});
  }, []);

  const selectedFiles = useMemo(
    () => sourceFiles.filter((f) => selected[f.path]),
    [sourceFiles, selected],
  );

  const totalTokens = useMemo(
    () => selectedFiles.reduce((sum, f) => sum + f.tokens, 0),
    [selectedFiles],
  );

  const usagePercent = useMemo(
    () => Math.min((totalTokens / project.contextLimit) * 100, 100),
    [totalTokens, project.contextLimit],
  );

  const usageTone =
    usagePercent > 80 ? "text-destructive" : usagePercent > 50 ? "text-amber" : "text-green";

  const combinedPreview = useMemo(() => {
    if (selectedFiles.length === 0) return "";
    // Mirrors the <files> section of s2p's output (real tags also carry lang, lines, bytes)
    const body = selectedFiles
      .map((f) => `<file path="${f.path}" tokens="${f.tokens}">\n${f.content}\n</file>`)
      .join("\n\n");
    return `<files>\n${body}\n</files>`;
  }, [selectedFiles]);

  const contextLabel = useMemo(() => {
    if (project.contextLimit >= 200000) return "200K";
    if (project.contextLimit >= 128000) return "128K";
    return "32K";
  }, [project.contextLimit]);

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      {/* ─── Project type ─── */}
      <p className="border-b border-border px-4 py-3 font-mono text-sm font-bold text-foreground">
        Select Project Type
      </p>
      <div className="grid grid-cols-2 gap-px border-b border-border bg-border sm:grid-cols-6">
        {PROJECT_TYPES.map((pt, idx) => (
          <button
            key={pt.id}
            type="button"
            aria-pressed={idx === activeProjectIdx}
            onClick={() => setActiveProjectIdx(idx)}
            className={cn(
              "min-h-11 px-4 py-2 text-left text-sm font-semibold leading-snug transition-colors focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:px-3",
              idx === activeProjectIdx
                ? "bg-muted text-primary"
                : "bg-card text-foreground hover:bg-muted",
            )}
          >
            {pt.label}
          </button>
        ))}
      </div>

      {/* ─── Token budget ─── */}
      <div className="px-4 py-3">
        <p className="text-sm text-muted-foreground">
          {project.description}. Context: {contextLabel}.
        </p>
        <div className="mt-3 flex items-baseline justify-between gap-3 text-sm">
          <span className="font-semibold text-foreground">Token Budget</span>
          <span className="font-mono text-muted-foreground">
            <span className={cn("font-bold", usageTone)}>{totalTokens.toLocaleString()}</span> /{" "}
            {project.contextLimit.toLocaleString()}
          </span>
        </div>
        {/* One segment per selected file */}
        <div
          aria-hidden="true"
          className={cn("mt-1.5 flex h-2 gap-px overflow-hidden rounded-full bg-border", usageTone)}
        >
          {selectedFiles.map((f) => (
            <span
              key={f.path}
              className="h-full bg-current"
              style={{ width: `${(f.tokens / project.contextLimit) * 100}%` }}
            />
          ))}
        </div>
        <p className="mt-1.5 flex justify-between gap-3 font-mono text-xs text-muted-foreground">
          <span>
            {selectedFiles.length} file{selectedFiles.length !== 1 ? "s" : ""} selected
          </span>
          <span>
            {usagePercent.toFixed(1)}% of {contextLabel} context
          </span>
        </p>
      </div>

      {/* ─── Filter and actions ─── */}
      <div className="flex flex-wrap items-center gap-2 border-t border-border px-4 py-3">
        <button
          type="button"
          aria-pressed={filterActive}
          onClick={() => setFilterActive((p) => !p)}
          className={cn(actionButton, "font-mono", filterActive && "border-primary text-primary")}
        >
          <Filter className="size-3.5" aria-hidden="true" />
          {project.globFilter}
        </button>
        {filterActive && filteredOutCount > 0 && (
          <span className="text-sm text-muted-foreground">
            {filteredOutCount} file{filteredOutCount !== 1 ? "s" : ""} filtered out
          </span>
        )}
        <span className="flex gap-2 sm:ml-auto">
          <button type="button" onClick={selectAll} className={actionButton}>
            Select All
          </button>
          <button type="button" onClick={deselectAll} className={actionButton}>
            Clear
          </button>
          <button
            type="button"
            aria-expanded={showTerminal}
            onClick={() => setShowTerminal((p) => !p)}
            className={cn(actionButton, "font-mono", showTerminal && "border-primary text-primary")}
          >
            <Terminal className="size-3.5" aria-hidden="true" />
            s2p
          </button>
        </span>
      </div>

      {/* ─── Mini Terminal ─── */}
      {showTerminal && (
        <div className="border-t border-border bg-background px-4 py-3 font-mono text-[0.8125rem] leading-relaxed text-muted-foreground [overflow-wrap:anywhere]">
          <p>
            ~/{project.id}-project <span className="text-green">$</span>{" "}
            <span className="text-foreground">s2p .</span>
          </p>
          <p>Scanning {sourceFiles.length} files...</p>
          {selectedFiles.length > 0 ? (
            <>
              <p>Selected: {selectedFiles.map((f) => f.name).join(", ")}</p>
              <p className="text-foreground">
                Total: {totalTokens.toLocaleString()} tokens ({usagePercent.toFixed(1)}% of{" "}
                {contextLabel})
              </p>
              <p>[Ctrl+G] generate → [y] copy</p>
              <p className="text-green">Copied {selectedFiles.length} files to clipboard</p>
            </>
          ) : (
            <p>Toggle files to see s2p output...</p>
          )}
        </div>
      )}

      {/* ─── File tree | combined prompt ─── */}
      <div className="grid gap-px border-t border-border bg-border sm:grid-cols-2">
        <div className="min-w-0 bg-card">
          <p className="flex items-baseline justify-between gap-3 px-4 pb-1 pt-3 text-sm">
            <span className="font-semibold text-foreground">Source Files</span>
            <span className="font-mono text-xs text-muted-foreground">
              {visibleFiles.filter((f) => !f.isDir).length} files
            </span>
          </p>
          <div className="max-h-[460px] overflow-y-auto pb-2 font-mono text-[0.8125rem]">
            {visibleFiles.map((file) => {
              const indent = { paddingLeft: `${file.depth * 16 + 16}px` };

              if (file.isDir) {
                const isExpanded = !!expandedDirs[file.path];
                return (
                  <button
                    key={file.path}
                    type="button"
                    aria-expanded={isExpanded}
                    onClick={() => toggleDir(file.path)}
                    className={treeRow}
                    style={indent}
                  >
                    <ChevronDown
                      aria-hidden="true"
                      className={cn(
                        "size-3.5 shrink-0 text-muted-foreground",
                        !isExpanded && "-rotate-90",
                      )}
                    />
                    <span className="text-muted-foreground">{file.name}</span>
                  </button>
                );
              }

              // Check if parent dir is expanded
              const parentDir = file.path.substring(0, file.path.lastIndexOf("/") + 1);
              const parentIsExpanded = !parentDir || expandedDirs[parentDir];
              if (!parentIsExpanded) return null;

              const isSelected = !!selected[file.path];
              const Box = isSelected ? CheckSquare : Square;

              return (
                <button
                  key={file.path}
                  type="button"
                  aria-pressed={isSelected}
                  onClick={() => toggleFile(file.path)}
                  className={treeRow}
                  style={indent}
                >
                  <Box
                    aria-hidden="true"
                    className={cn(
                      "size-3.5 shrink-0",
                      isSelected ? "text-primary" : "text-muted-foreground",
                    )}
                  />
                  <span
                    className={cn(
                      "min-w-0 truncate",
                      isSelected ? "text-foreground" : "text-secondary-foreground",
                    )}
                  >
                    {file.name}
                  </span>
                  <span className="ml-auto shrink-0 pl-2 text-xs text-muted-foreground">
                    {file.tokens.toLocaleString()} tokens
                  </span>
                </button>
              );
            })}
          </div>
        </div>

        <div className="flex min-w-0 flex-col bg-card">
          <p className="flex items-center justify-between gap-3 px-4 pb-1 pt-3 text-sm">
            <span className="font-semibold text-foreground">Combined Prompt</span>
            {selectedFiles.length > 0 && (
              <span className="flex items-center gap-1.5 text-green">
                <Check className="size-3.5" aria-hidden="true" />
                Ready
              </span>
            )}
          </p>

          {selectedFiles.length > 0 && (
            <dl className="space-y-1 border-b border-border px-4 pb-3 pt-1 font-mono text-xs">
              {selectedFiles.map((f) => (
                <div
                  key={f.path}
                  className="grid grid-cols-[minmax(0,1fr)_4rem_3.5rem] items-center gap-2"
                >
                  <dt className="truncate text-muted-foreground">{f.name}</dt>
                  {/* This file's share of the prompt */}
                  <dd aria-hidden="true" className="h-1 rounded-full bg-border">
                    <span
                      className="block h-full rounded-full bg-primary"
                      style={{ width: `${(f.tokens / totalTokens) * 100}%` }}
                    />
                  </dd>
                  <dd className="text-right text-muted-foreground">{f.tokens.toLocaleString()}</dd>
                </div>
              ))}
              <div className="flex justify-between pt-1 text-foreground">
                <dt>Total</dt>
                <dd>{totalTokens.toLocaleString()}</dd>
              </div>
            </dl>
          )}

          <div
            tabIndex={0}
            role="region"
            aria-label="Prompt preview (scrollable)"
            className="max-h-[340px] min-h-[8rem] flex-1 overflow-auto bg-background px-4 py-3 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
          >
            {selectedFiles.length === 0 ? (
              <p className="text-sm text-muted-foreground">
                Select files to preview the prompt here.
              </p>
            ) : (
              <pre className="whitespace-pre-wrap break-all font-mono text-xs leading-relaxed text-secondary-foreground">
                {combinedPreview}
              </pre>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}

const actionButton =
  "flex min-h-11 items-center gap-2 rounded-md border border-border px-3 text-sm text-foreground transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:min-h-9";

const treeRow =
  "flex min-h-11 w-full items-center gap-2 pr-4 text-left transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring sm:min-h-9";
