import { NotFoundLinks } from "@/components/not-found-links";

/**
 * Branded 404. Server-rendered, with a script only for its links. The
 * `main#main-content` landmark lets the layout's skip link land here like on
 * every other route.
 */
export default function NotFound() {
  return (
    <div className="relative flex min-h-screen flex-col bg-background text-foreground">
      <div className="pointer-events-none absolute inset-0 bg-gradient-hero" aria-hidden="true" />
      <div
        className="pointer-events-none absolute inset-0 bg-grid-pattern opacity-30"
        aria-hidden="true"
      />

      <main
        id="main-content"
        tabIndex={-1}
        className="relative z-10 mx-auto flex w-full max-w-2xl flex-1 flex-col items-center justify-center px-6 py-24 text-center"
      >
        <p
          aria-hidden="true"
          className="bg-[linear-gradient(100deg,#19dfe8,#4d7dff_30%,#a05cff_55%,#ff57bd_80%,#ffb04a)] bg-clip-text pr-[0.08em] font-mono text-[clamp(8rem,34vw,15rem)] font-extrabold leading-none tracking-[-0.08em] text-transparent"
        >
          404
        </p>
        <h1 className="mt-2 mb-4 font-mono text-3xl font-extrabold tracking-[-0.05em] text-white sm:text-5xl">
          Page not found
        </h1>
        <p className="mb-10 max-w-md text-balance text-lg leading-relaxed text-[#c6d0ec]">
          There&apos;s nothing at this address. The page may have moved, or the link has a typo.
        </p>

        <NotFoundLinks />
      </main>
    </div>
  );
}
