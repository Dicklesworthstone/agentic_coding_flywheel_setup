import { createHash } from "node:crypto";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import type { NextConfig } from "next";

const configDir = dirname(fileURLToPath(import.meta.url));
const workspaceRoot = resolve(configDir, "../..");
const NEXT_DIST_SCOPE_ENV = "ACFS_NEXT_DIST_SCOPE";
const NEXT_TSCONFIG_PATH_ENV = "ACFS_NEXT_TSCONFIG_PATH";
const NEXT_BUILD_CPUS_ENV = "ACFS_NEXT_BUILD_CPUS";
const DEFAULT_BUILD_CPUS = 1;

export const toScopedDistDir = (scope: string): string | undefined => {
  if (!scope) return undefined;
  if (!/^[a-z0-9][a-z0-9_-]{0,63}$/.test(scope)) {
    throw new Error(`${NEXT_DIST_SCOPE_ENV} must match ^[a-z0-9][a-z0-9_-]{0,63}$ when set.`);
  }
  return `.next-${scope}`;
};

const scopedDistDir = toScopedDistDir(process.env[NEXT_DIST_SCOPE_ENV] ?? "");
const scopedTsconfigPath = process.env[NEXT_TSCONFIG_PATH_ENV]?.trim();

const parseBuildCpus = (value: string | undefined): number | undefined => {
  const trimmed = value?.trim();
  if (!trimmed) return undefined;

  if (!/^[1-9][0-9]*$/.test(trimmed)) {
    throw new Error(`${NEXT_BUILD_CPUS_ENV} must be a positive integer when set.`);
  }

  const parsed = Number(trimmed);
  if (!Number.isSafeInteger(parsed)) {
    throw new Error(`${NEXT_BUILD_CPUS_ENV} must be a positive integer when set.`);
  }

  return parsed;
};

const buildCpus = parseBuildCpus(process.env[NEXT_BUILD_CPUS_ENV]) ?? DEFAULT_BUILD_CPUS;

/** The loaders behind next/font, wherever Next keeps them among webpack's rules. */
const fontLoaders = (rules: unknown): { loader: string; ident?: string }[] =>
  (Array.isArray(rules) ? rules : [rules]).flatMap((rule) => {
    if (!rule || typeof rule !== "object") return [];
    if (rule.loader === "next-font-loader") return [rule];
    return [rule.oneOf, rule.rules, rule.use].flatMap(fontLoaders);
  });

/** The parts of webpack that the two plugins below use; Next ships it without types. */
interface Compiler {
  webpack: {
    Compilation: { PROCESS_ASSETS_STAGE_OPTIMIZE_SIZE: number };
    javascript: { JavascriptModulesPlugin: { getCompilationHooks(compilation: Compilation): ScriptHooks } };
    sources: { ConcatSource: new (...parts: unknown[]) => unknown };
  };
  hooks: { thisCompilation: { tap(name: string, run: (compilation: Compilation) => void): void } };
}
interface Compilation {
  entrypoints: Map<string, { getFiles(): string[] }>;
  hooks: { processAssets: { tap(options: { name: string; stage: number }, run: () => void): void } };
  updateAsset(file: string, update: (source: unknown) => unknown): void;
}
interface Chunk {
  name?: string | null;
}
interface Module {
  dependencies: { type: string }[];
}
interface RenderContext {
  chunk: Chunk;
  chunkGraph: { getModuleId(module: Module): string | number };
  moduleGraph: { getModule(dependency: Module["dependencies"][number]): Module };
}
interface ScriptHooks {
  renderStartup: { tap(name: string, render: (source: unknown, entry: Module, context: RenderContext) => unknown): void };
  chunkHash: { tap(name: string, add: (chunk: Chunk, hash: { update(text: string): void }) => void): void };
}

/**
 * A browser compiles a function when it's first called, on the thread that also
 * answers taps, and starting a page calls most of React and Next at once. With
 * this comment on the first line Chrome compiles a file while it downloads, on
 * another thread; other browsers ignore it. Only for what every page runs: a
 * page's own files also arrive ahead of time for links nobody may follow.
 */
const compileAhead = {
  apply(compiler: Compiler) {
    const { Compilation, sources } = compiler.webpack;
    compiler.hooks.thisCompilation.tap("CompileAhead", (compilation) => {
      // After the minifier, which takes comments out.
      const stage = Compilation.PROCESS_ASSETS_STAGE_OPTIMIZE_SIZE + 1;
      compilation.hooks.processAssets.tap({ name: "CompileAhead", stage }, () => {
        const files = ["main-app", "app/layout"].flatMap((name) => {
          const entry = compilation.entrypoints.get(name);
          if (!entry) throw new Error(`next.config.ts: Next has renamed its "${name}" entry; see compileAhead`);
          return entry.getFiles().filter((file) => file.endsWith(".js"));
        });
        for (const file of new Set(files)) {
          compilation.updateAsset(file, (source) => new sources.ConcatSource("//# allFunctionsCalledOnLoad\n", source));
        }
      });
    });
  },
};

/** The addresses that a chunk such as "app/learn/[slug]/page" is for, as a regular expression. */
const addressesOf = (chunkName: string) => {
  const route = chunkName.replace(/^app|\/[^/]+$/g, "").replace(/\[[^/]+\]/g, "[^/]+");
  return chunkName.endsWith("/layout") ? `${route}(/.*)?` : route || "/";
};

/**
 * A page's script ends by running everything the page is made of. That's right
 * for the page that was opened, but Next also loads the scripts of every page
 * that a link in view leads to, and ran those too, while the visitor was
 * scrolling. Webpack marks the scripts it adds itself; those now leave a list of
 * what they would have run to components/pages-ahead.tsx.
 */
const runWhenQuiet = {
  apply(compiler: Compiler) {
    const { javascript, sources } = compiler.webpack;
    compiler.hooks.thisCompilation.tap("RunWhenQuiet", (compilation) => {
      const hooks = javascript.JavascriptModulesPlugin.getCompilationHooks(compilation);
      hooks.renderStartup.tap("RunWhenQuiet", (startup, entry, { chunk, chunkGraph, moduleGraph }) => {
        if (!chunk.name?.startsWith("app/")) return startup;
        const parts = entry.dependencies
          .filter(({ type }) => type === "import() eager")
          .map((part) => chunkGraph.getModuleId(moduleGraph.getModule(part)));
        // `startup` waits for the page's other scripts and then runs the entry. In
        // the second copy "running" the entry, which lists the parts, hands them over.
        return new sources.ConcatSource(
          'if (!document.currentScript?.hasAttribute("data-webpack")) {\n',
          startup,
          "} else ((run) => {\nconst __webpack_require__ = Object.assign(() => {\n",
          `(self.pagesAhead ??= []).push({ path: ${JSON.stringify(addressesOf(chunk.name))}, parts: ${JSON.stringify(parts)}.map((id) => () => run(id)) });\n`,
          "}, { O: run.O });\n",
          startup,
          "})(__webpack_require__);\n",
        );
      });
      hooks.chunkHash.tap("RunWhenQuiet", (chunk, hash) => {
        if (chunk.name?.startsWith("app/")) hash.update("RunWhenQuiet");
      });
    });
  },
};

const nextConfig: NextConfig = {
  // The isolated package scripts pair this scoped output with a private
  // tsconfig so Next never writes scope-specific includes into tsconfig.json.
  ...(scopedDistDir ? { distDir: scopedDistDir } : {}),
  ...(scopedTsconfigPath ? { typescript: { tsconfigPath: scopedTsconfigPath } } : {}),
  // `next dev` otherwise writes an untracked apps/web/AGENTS.md whenever an
  // agent runs it; the repo-root AGENTS.md is the one agents should follow.
  agentRules: false,
  // The share-card template (lib/social-image.tsx) reads its fonts and the wheel
  // art from disk. Most cards are prerendered, but the lesson and tool cards
  // render on request, and file tracing cannot follow a process.cwd() path
  // inside the bundled template, so ship them with every image route explicitly.
  outputFileTracingIncludes: {
    "/**/opengraph-image": ["./app/fonts/og/*.ttf", "./app/share-art/*.jpg"],
    "/**/twitter-image": ["./app/fonts/og/*.ttf", "./app/share-art/*.jpg"],
  },
  turbopack: {
    // Bun workspaces install deps at the workspace root; Turbopack needs this
    // to resolve `next` and other packages when multiple lockfiles exist.
    root: workspaceRoot,
  },
  webpack(config, { dev, isServer, config: { deploymentId } }) {
    // On Vercel the address of a font ends in the deployment's id. Pages preload
    // it under the current one, but the stylesheet comes out of webpack's cache,
    // which Vercel keeps between deployments and which doesn't look at the id:
    // it went on asking for an earlier one, so every font was downloaded twice.
    // As part of the loader's name the id makes webpack build the fonts afresh
    // for each deployment, and nothing else.
    const loaders = fontLoaders(config.module.rules);
    if (!loaders.length) throw new Error("next.config.ts: Next has moved its font loader; see fontLoaders");
    if (deploymentId) {
      loaders.forEach((loader, i) => {
        loader.ident = `next-font-${i}-${deploymentId}`;
      });
    }
    if (!dev && !isServer) {
      // The root layout loads these on demand, and the wizard and the Learning
      // Hub also bring them with their own scripts. Webpack copies modules this
      // small into both places unless they have a file of their own.
      config.optimization.splitChunks.cacheGroups.installation = {
        test: /[\\/](?:wizard-installation-provider|team-profile-import-panel|teamProfileImport)\.tsx?$/,
        name: "installation",
        enforce: true,
      };
      // The same goes for what the wizard's layout, its pages and its first
      // screen (loaded on demand, so its chunk has no name) know about the steps.
      // Not for other pages: a lesson needs one of these files, not all of them.
      config.optimization.splitChunks.cacheGroups.wizardSteps = {
        chunks: (chunk: { name?: string | null }) => !chunk.name || chunk.name.startsWith("app/wizard/"),
        test: /[\\/]lib[\\/](?:wizardSteps|wizardProgress|wizardStepList|wizardFirstScreen|installerCheckpoint)\.ts$/,
        name: "wizard-steps",
        enforce: true,
      };
      // Stylesheets. Next puts small ones together whichever pages they're for, so
      // most pages waited for most others' styles. (`experimental.cssChunking` turns
      // that off as well, but `next dev` and `next typegen` won't start with it.)
      const chunking = config.plugins.findIndex((plugin: object | false) => plugin && plugin.constructor.name === "CssChunkingPlugin");
      if (chunking < 0) throw new Error("next.config.ts: Next has renamed its CssChunkingPlugin");
      config.plugins.splice(chunking, 1);
      // A visitor who follows links keeps the stylesheets of the pages before, in
      // the order they came, and between equal rules the later one wins. So a
      // stylesheet is never copied into two files: what pages share comes first,
      // and each page's own after it.
      const styles = { type: /^css/, chunks: "all", enforce: true };
      config.optimization.splitChunks.cacheGroups.siteStyles = {
        ...styles,
        test: /[\\/]components[\\/]home[\\/](?:home|story)\.module\.css$/,
        name: "site-styles",
        priority: 2,
      };
      config.optimization.splitChunks.cacheGroups.sharedStyles = {
        ...styles,
        minChunks: 2,
        name: (module: { identifier(): string }) => `styles-${createHash("sha1").update(module.identifier()).digest("hex").slice(0, 8)}`,
        priority: 1,
      };
      config.plugins.push(compileAhead, runWhenQuiet);
    }
    return config;
  },
  experimental: {
    // Next defaults to os.cpus() - 1 workers. Under Bun 1.3.12, even moderate
    // static-generation worker fanout can SIGILL during teardown on this host.
    cpus: buildCpus,
  },
  async redirects() {
    return [
      {
        source: "/claude-code-web",
        destination: "/cloud-agents",
        permanent: true,
      },
      {
        source: "/core_flywheel",
        destination: "/core-flywheel",
        permanent: true,
      },
      {
        // The manifest-generated catalog duplicated /tldr; its useful parts
        // (search, CLI names, command examples) now live on /tldr.
        source: "/tools",
        destination: "/tldr",
        permanent: true,
      },
      {
        // Two glossaries rendered the same 101 terms with different
        // taxonomies; /glossary (search, category filters, #term anchors,
        // related lesson/wizard links) is the canonical one.
        source: "/learn/glossary",
        destination: "/glossary",
        permanent: true,
      },
    ];
  },
  async rewrites() {
    return [
      {
        // The slide deck is a self-contained static document with its own
        // styles and scripts (public/presentation/), so it stays outside the
        // root layout and globals.css. Its share cards are the two image
        // routes in app/presentation/, and lib/site-routes.ts puts it in the
        // sitemap.
        source: "/presentation",
        destination: "/presentation/index.html",
      },
    ];
  },
  images: {
    remotePatterns: [
      {
        protocol: "https",
        hostname: "raw.githubusercontent.com",
        pathname: "/Dicklesworthstone/agentic_coding_flywheel_setup/**",
      },
    ],
  },
};

export default nextConfig;
