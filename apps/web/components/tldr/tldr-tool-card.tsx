"use client";

import { ArrowRight, Plus, Star } from "lucide-react";
import Link from "next/link";
import type { CSSProperties } from "react";
import { CopyButton } from "@/components/ui/copy-button";
import { Rich } from "@/components/ui/rich-text";
import styles from "./tldr.module.css";
import { showTool } from "./tldr-tool-grid";

const vars = (values: Record<`--${string}`, string | number>) => values as CSSProperties;

export interface CatalogTool {
  id: string;
  short: string;
  name: string;
  hex: string;
  sentence: string;
  what: string;
  why: string;
  features: string[];
  builtWith: string[];
  worksWith: { id: string; short: string; hex: string; text: string }[];
  cli: string | null;
  command: string | null;
  repo: string;
  stars: number;
  /** Its page on this site, if it has one. */
  page: string | null;
}

/** A light on the rim for each tool it works with, their colours running together between them. */
function Rim({ tool }: { tool: CatalogTool }) {
  const partners = tool.worksWith;
  const at = (i: number) => (i / partners.length) * 360;
  const stops = [...partners, partners[0]].map((partner, i) => `${partner.hex} ${at(i)}deg`).join(", ");
  return (
    <div aria-hidden="true" className={styles.rim} style={vars({ "--ring": `conic-gradient(${stops})` })}>
      <b>{tool.short}</b>
      {partners.map((partner, i) => (
        <span key={partner.id} style={vars({ "--at": `${at(i)}deg`, "--l": partner.hex })}>
          {partner.short}
        </span>
      ))}
    </div>
  );
}

/** One tool: its name and what it's for, opening to the rest. */
export function TldrToolCard({
  tool,
  hidden,
  because,
  open,
}: {
  tool: CatalogTool;
  hidden: boolean;
  /** The line a search matched, when it's one the closed entry doesn't show. */
  because: string | null;
  open: boolean;
}) {
  return (
    <details id={tool.id} className={styles.entry} style={vars({ "--c": tool.hex })} hidden={hidden} open={open}>
      <summary>
        <h3>{tool.short}</h3>
        <div>
          <p className={styles.sentence}>
            <Rich>{tool.sentence}</Rich>
          </p>
          <p className={styles.full}>
            {tool.name}
            {tool.cli && <code>{tool.cli}</code>}
          </p>
          {because && (
            <p className={styles.because}>
              <Rich>{because}</Rich>
            </p>
          )}
        </div>
        <Plus aria-hidden="true" />
      </summary>

      <div className={styles.inside}>
        <div className={styles.prose}>
          <p>
            <Rich>{tool.what}</Rich>
          </p>
          {tool.why !== tool.sentence && (
            <p>
              <Rich>{tool.why}</Rich>
            </p>
          )}
          {tool.command && (
            <div className={styles.command}>
              <code role="region" aria-label={`A command to try with ${tool.name}`} tabIndex={0}>
                {tool.command}
              </code>
              <CopyButton text={tool.command} label="Copy" name={`${tool.name} command`} />
            </div>
          )}
          <ul className={styles.features}>
            {tool.features.map((feature) => (
              <li key={feature}>
                <Rich>{feature}</Rich>
              </li>
            ))}
          </ul>
        </div>

        <div className={styles.side}>
          {tool.worksWith.length > 0 && (
            <>
              <Rim tool={tool} />
              <h4>Works with</h4>
              <ul className={styles.partners}>
                {tool.worksWith.map((partner) => (
                  <li key={partner.id} style={vars({ "--l": partner.hex })}>
                    <a
                      href={`#${partner.id}`}
                      onClick={(event) => {
                        event.preventDefault();
                        showTool(partner.id);
                      }}
                    >
                      {partner.short}
                    </a>
                    <span>{partner.text}</span>
                  </li>
                ))}
              </ul>
            </>
          )}
          <h4>Built with</h4>
          <p>{new Intl.ListFormat("en").format(tool.builtWith)}</p>
        </div>

        <div className={styles.actions}>
          {tool.page && (
            <Link href={tool.page} prefetch={false} className={styles.main}>
              Learn {tool.short}
              <ArrowRight className="size-4" aria-hidden="true" />
            </Link>
          )}
          <a href={tool.repo} target="_blank" rel="noopener noreferrer">
            <span>
              GitHub<span className="sr-only"> page for {tool.name}</span>
            </span>
            {tool.stars > 0 && (
              <>
                <Star className="size-4 fill-current" style={{ color: "#ffd166" }} aria-hidden="true" />
                <span>
                  {tool.stars.toLocaleString("en")}
                  <span className="sr-only"> stars</span>
                </span>
              </>
            )}
          </a>
        </div>
      </div>
    </details>
  );
}
