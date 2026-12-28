"use client";

import { ArrowRight, ArrowUpRight } from "lucide-react";
import Link from "next/link";
import { type CSSProperties, memo, type ReactNode, useEffect, useMemo, useRef } from "react";
import home from "@/components/home/home.module.css";
import { Catalog, useCatalogSearch } from "@/components/ui/catalog";
import { CopyButton } from "@/components/ui/copy-button";
import { Rich } from "@/components/ui/rich-text";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn } from "@/lib/utils";
import styles from "./commands.module.css";

export interface CommandEntry {
  id: string;
  name: string;
  /** What its key says, or null for one that's part of another command. */
  cap: string | null;
  fullName: string;
  description: string;
  example: string;
  aliases: string[];
  docs: string | null;
  /** Its place on the spectrum, as "r, g, b". */
  rgb: string;
}

export interface CommandGroup {
  id: string;
  title: string;
  note: string;
  commands: CommandEntry[];
}

const colour = (rgb: string) => ({ "--c": `rgb(${rgb})` }) as CSSProperties;

function matches(command: CommandEntry, query: string): boolean {
  return [command.name, command.fullName, command.description, command.example, ...command.aliases].some((text) =>
    text.toLowerCase().includes(query),
  );
}

/** Clears the search if it has to, then goes to a command further down the page. */
function goTo(id: string, clear: () => void) {
  clear();
  // The entry may only come back once the search has cleared.
  requestAnimationFrame(() =>
    requestAnimationFrame(() => {
      window.location.hash = "";
      window.location.hash = id;
    }),
  );
}

/**
 * Every command as a key on a keyboard. Someone's always typing on it, and a
 * search darkens the keys it rules out. The list below has the same commands in
 * reading order, so this copy is hidden from screen readers.
 */
const Keyboard = memo(function Keyboard({
  commands,
  lit,
  clear,
}: {
  commands: CommandEntry[];
  lit: Set<string> | null;
  clear: () => void;
}) {
  const boardRef = useRef<HTMLDivElement>(null);
  const isStill = useReducedMotion();
  const idle = lit === null;

  useEffect(() => {
    const board = boardRef.current;
    if (!board || !idle || isStill) return;
    const keys = [...board.querySelectorAll("a")];
    let timer: ReturnType<typeof setTimeout>;
    let down: HTMLAnchorElement | undefined;
    const press = () => {
      down = keys[Math.floor(Math.random() * keys.length)];
      down.dataset.down = "";
      timer = setTimeout(() => {
        delete down?.dataset.down;
        // Bursts of typing with the odd pause for thought.
        timer = setTimeout(press, Math.random() < 0.2 ? 900 : 60 + Math.random() * 180);
      }, 110);
    };
    const observer = new IntersectionObserver(([entry]) => {
      clearTimeout(timer);
      delete down?.dataset.down;
      if (entry.isIntersecting) timer = setTimeout(press, 700);
    });
    observer.observe(board);
    return () => {
      observer.disconnect();
      clearTimeout(timer);
      delete down?.dataset.down;
    };
  }, [idle, isStill]);

  return (
    <div aria-hidden="true" className={cn(styles.stage, "select-none")}>
      <div ref={boardRef} className={styles.board}>
        {commands.map((command) => (
          <a
            key={command.id}
            href={`#${command.id}`}
            tabIndex={-1}
            draggable={false}
            className={styles.key}
            style={{ ...colour(command.rgb), "--w": command.cap?.length } as CSSProperties}
            data-cap={command.cap}
            data-off={(lit && !lit.has(command.id)) || undefined}
            onClick={(event) => {
              event.preventDefault();
              goTo(command.id, clear);
            }}
          />
        ))}
        <i className={styles.key} style={colour(commands[commands.length - 1].rgb)} data-off={!idle || undefined} />
      </div>
    </div>
  );
});

const Entry = memo(function Entry({ command, hidden }: { command: CommandEntry; hidden: boolean }) {
  return (
    <li id={command.id} className={styles.entry} style={colour(command.rgb)} hidden={hidden}>
      <h3>
        <a href={`#${command.id}`}>{command.name}</a>
      </h3>
      <div className={styles.about}>
        {command.fullName.toLowerCase() !== command.name && <p className={styles.full}>{command.fullName}</p>}
        <p>
          <Rich>{command.description}</Rich>
        </p>
      </div>
      <div className={styles.example}>
        <code role="region" aria-label={`${command.name} example`} tabIndex={0}>
          {command.example}
        </code>
        <CopyButton text={command.example} label="Copy" name={`the ${command.name} example`} />
      </div>
      {command.docs &&
        (command.docs.startsWith("/") ? (
          <Link href={command.docs} prefetch={false} className={styles.docs}>
            <span>
              Docs<span className="sr-only"> for {command.name}</span>
            </span>
            <ArrowRight aria-hidden="true" />
          </Link>
        ) : (
          <a href={command.docs} target="_blank" rel="noopener noreferrer" className={styles.docs}>
            <span>
              Docs<span className="sr-only"> for {command.name}, in a new tab</span>
            </span>
            <ArrowUpRight aria-hidden="true" />
          </a>
        ))}
    </li>
  );
});

export function CommandReference({ groups, children }: { groups: CommandGroup[]; children: ReactNode }) {
  const search = useCatalogSearch();
  const query = search.query.trim().toLowerCase();
  const commands = useMemo(() => groups.flatMap((group) => group.commands), [groups]);
  const keys = useMemo(() => commands.filter((command) => command.cap), [commands]);
  const lit = useMemo(
    () => (query ? new Set(commands.filter((command) => matches(command, query)).map((command) => command.id)) : null),
    [commands, query],
  );
  const list = useMemo(() => {
    const shown = (command: CommandEntry) => !lit || lit.has(command.id);
    return groups.map((group) => ({
      id: group.id,
      title: group.title,
      note: group.note,
      count: group.commands.length,
      hidden: !group.commands.some(shown),
      children: (
        <ul>
          {group.commands.map((command) => (
            <Entry key={command.id} command={command} hidden={!shown(command)} />
          ))}
        </ul>
      ),
    }));
  }, [groups, lit]);

  return (
    <>
      <section className={styles.hero}>
        <div className={cn(home.gutter, styles.heroGrid)}>
          <div className={styles.copy}>{children}</div>
          <Keyboard commands={keys} lit={lit} clear={search.clear} />
        </div>
      </section>

      <Catalog
        label="Search commands"
        search={search}
        groupsLabel="Kinds of command"
        noun="commands"
        found={lit?.size ?? commands.length}
        total={commands.length}
        groups={list}
        nothing={
          <>
            I don&apos;t have a command for &ldquo;{search.query.trim()}&rdquo;. Try what you want to do instead, like
            &ldquo;search&rdquo;, &ldquo;memory&rdquo; or &ldquo;deploy&rdquo;.
          </>
        }
      />
    </>
  );
}
