"use client";

import { useMemo } from "react";
import home from "@/components/home/home.module.css";
import { Catalog, CatalogEntry, findSentence, useCatalogSearch, useEntryLinks } from "@/components/ui/catalog";
import { Prompt } from "@/components/ui/prompt";
import { spectrumRgb } from "@/lib/utils";
import { PROMPT_COUNT, PROMPT_GROUPS } from "./prompts";
import styles from "./workflow.module.css";

/** All the prompts, with search. */
export function Library() {
  const search = useCatalogSearch();
  useEntryLinks(search.clear);
  const wanted = search.query.trim().toLowerCase();

  const groups = useMemo(() => PROMPT_GROUPS.map((group, i) => {
    const colour = `rgb(${spectrumRgb(i / (PROMPT_GROUPS.length - 1))})`;
    const matches = group.prompts.map((prompt) => {
      const shown = [prompt.name, prompt.about, prompt.key].some((text) => text.toLowerCase().includes(wanted));
      return { prompt, shown, because: shown ? null : findSentence([prompt.text], wanted) };
    });
    const found = matches.filter(({ shown, because }) => shown || because !== null).length;
    return {
      id: group.id,
      title: group.title,
      count: group.prompts.length,
      found,
      hidden: found === 0,
      children: matches.map(({ prompt, shown, because }) => (
        <CatalogEntry
          key={prompt.key}
          id={prompt.key}
          colour={colour}
          className={styles.entry}
          title={prompt.name}
          lead={
            <>
              <p>{prompt.about}</p>
              <code className={home.code}>{prompt.key}</code>
            </>
          }
          because={because}
          hidden={!shown && because === null}
        >
          <div className={styles.inside}>
            <Prompt text={prompt.text} name={prompt.name} whole />
          </div>
        </CatalogEntry>
      )),
    };
  }), [wanted]);

  return (
    <Catalog
      label="Search the prompts"
      search={search}
      groupsLabel="Kinds of prompt"
      noun="prompts"
      found={groups.reduce((sum, group) => sum + group.found, 0)}
      total={PROMPT_COUNT}
      groups={groups}
      nothing={
        <>
          None of my prompts say that. Try <b>review</b>, <b>beads</b> or <b>commit</b>.
        </>
      }
    />
  );
}
