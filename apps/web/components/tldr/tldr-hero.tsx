import { PageIntro } from "@/components/site/page-intro";
import type { CatalogTool } from "@/components/tldr/catalog";
import { tldrPageData } from "@/lib/tldr-content";

interface TldrHeroProps {
  tools: readonly CatalogTool[];
  id?: string;
}

/** The catalog's opening: what is on the page, with every number counted from the data. */
export function TldrHero({ tools, id }: TldrHeroProps) {
  const core = tools.filter((tool) => tool.category === "core").length;
  const languages = new Set(tools.map((tool) => tool.language).filter(Boolean)).size;
  const stars = tldrPageData.hero.stats.find((stat) => stat.label === "GitHub Stars")?.value;

  return (
    <div id={id}>
      <PageIntro title="Tool catalog" className="pb-6 sm:pb-8">
        {tools.length} open-source tools for running coding agents: {core} core ones that feed each
        other and {tools.length - core} that support them. They are written in {languages} languages
        {stars && <> and have {stars} GitHub stars between them</>}.
      </PageIntro>
    </div>
  );
}

export default TldrHero;
