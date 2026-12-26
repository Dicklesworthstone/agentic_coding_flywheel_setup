/**
 * ACFS shell code targets Ubuntu: Bash 5 at /bin/bash and GNU coreutils.
 * macOS ships Bash 3.2 at /bin/bash (no associative arrays, no `local -A`)
 * and BSD coreutils (no `stat -c`), so tests that run production shell code
 * fail on a Mac for reasons unrelated to the code under test. These helpers
 * pick the Ubuntu-equivalent tools when the Mac has them from Homebrew, and
 * change nothing on Linux.
 */
import { execFileSync } from "node:child_process";
import { existsSync } from "node:fs";

function bashMajorVersion(path: string): number {
  try {
    const out = execFileSync(path, ["--noprofile", "--norc", "-c", "echo ${BASH_VERSINFO[0]}"], {
      encoding: "utf8",
      timeout: 5000,
    });
    return Number.parseInt(out.trim(), 10) || 0;
  } catch {
    return 0;
  }
}

/** /bin/bash when it is Bash 4 or newer (Ubuntu), else Homebrew's Bash; /bin/bash if neither qualifies. */
export const productionBash: string =
  ["/bin/bash", "/opt/homebrew/bin/bash", "/usr/local/bin/bash"].find(
    (path) => existsSync(path) && bashMajorVersion(path) >= 4,
  ) ?? "/bin/bash";

/** Prefix PATH with Homebrew's GNU coreutils on macOS, when installed; unchanged elsewhere. */
export function withGnuCoreutils(path: string): string {
  if (process.platform !== "darwin") return path;
  const gnubin = [
    "/opt/homebrew/opt/coreutils/libexec/gnubin",
    "/usr/local/opt/coreutils/libexec/gnubin",
  ].find((dir) => existsSync(dir));
  return gnubin ? `${gnubin}:${path}` : path;
}

/**
 * A clean environment for productionBash. Since 5.1, Bash writes a here-string into a pipe before
 * anything reads it. macOS gives new pipes only 512 bytes once many are open, and then a longer one
 * hangs for good. BASH_COMPAT 5.0 brings back the temporary file.
 */
export const productionEnv = {
  PATH: withGnuCoreutils("/usr/bin:/bin"),
  LANG: "C.UTF-8",
  TZ: "UTC",
  ...(process.platform === "darwin" && { BASH_COMPAT: "5.0" }),
};
