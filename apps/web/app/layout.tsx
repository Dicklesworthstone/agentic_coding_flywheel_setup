import type { Metadata, Viewport } from "next";
import localFont from "next/font/local";
import { Suspense } from "react";
import { AnalyticsProvider } from "@/components/analytics-provider";
import { MotionProvider } from "@/components/motion/motion-provider";
import { PagesAhead } from "@/components/pages-ahead";
import { QueryProvider } from "@/components/query-provider";
import { ThirdPartyScripts } from "@/components/third-party-scripts";
import { WizardInstallation } from "@/components/wizard-installation";
import { LEAVE_LOOPS_TO_COMPOSITOR } from "@/lib/endlessAnimations";
import "./globals.css";

// Until they've loaded, text is set in the stand-ins of fonts/stand-ins.css.
// Names without quotes: `next dev` can't read a list with double quotes in it.
const jetbrainsMono = localFont({
  src: "./fonts/JetBrainsMono.woff2",
  variable: "--font-jetbrains",
  weight: "100 800",
  style: "normal",
  display: "swap",
  adjustFontFallback: false,
  // Menlo is what Apple's systems choose for ✔ and ✘ anyway. Without its name here the browser
  // searches every font first, and the home page's first picture waits for that.
  fallback: ["Mono stand-in Menlo", "Mono stand-in Consolas", "Mono stand-in", "Mono signs", "Menlo"],
});

// This file holds only what the site uses: Latin text at normal width, with the OpenType features
// liga, kern, tnum, ss01 and ss03. font-stretch or another feature needs a new cut of the full font.
// Keep the glyph names in it: Chrome fits small letters to the pixels by them.
const instrumentSans = localFont({
  src: "./fonts/InstrumentSans.woff2",
  variable: "--font-instrument",
  weight: "400 700",
  style: "normal",
  display: "swap",
  adjustFontFallback: false,
  fallback: ["Sans stand-in Arial", "Sans stand-in Roboto", "Sans signs"],
});

const siteUrl = "https://agent-flywheel.com";

export const metadata: Metadata = {
  metadataBase: new URL(siteUrl),
  title: {
    default: "Agent Flywheel - AI Agents Coding For You",
    template: "%s | Agent Flywheel",
  },
  description:
    "Turn a blank cloud server into a full setup for AI coding agents in about 30 minutes: Claude Code, Codex, Antigravity and 35+ tools. Free and open source.",
  keywords: [
    "VPS setup",
    "AI coding",
    "Claude Code",
    "Codex CLI",
    "Antigravity CLI",
    "developer tools",
    "agentic coding",
    "Agent Flywheel",
    "AI agents",
    "coding automation",
    "Ubuntu VPS",
    "dev environment",
  ],
  authors: [{ name: "Jeffrey Emanuel", url: "https://jeffreyemanuel.com/" }],
  creator: "Jeffrey Emanuel",
  publisher: "Agent Flywheel",
  // "./" is the page's own address. Every page inherits these two, so with "/"
  // here they would all claim to be the home page.
  alternates: {
    canonical: "./",
  },
  openGraph: {
    type: "website",
    siteName: "Agent Flywheel",
    locale: "en_US",
    url: "./",
  },
  twitter: {
    card: "summary_large_image",
    creator: "@doodlestein",
  },
  // Icons are auto-generated from icon.tsx and apple-icon.tsx
  // favicon.ico is also available as a fallback
  robots: {
    index: true,
    follow: true,
    googleBot: {
      index: true,
      follow: true,
      "max-video-preview": -1,
      "max-image-preview": "large",
      "max-snippet": -1,
    },
  },
};

export const viewport: Viewport = {
  themeColor: "#0a0a12",
  colorScheme: "dark",
  viewportFit: "cover", // Enable safe area insets for notch/home bar
};

// framer-motion writes where an entrance starts into the HTML (style="opacity:0"),
// and only a script can bring the element in. When scripts are off, or one of
// ours can't be loaded before the page has started (MotionProvider marks that),
// everything shows as it is. A selector on `style` has to be checked on every
// frame of an animation, so this stays out of the stylesheet.
const SHOW_ENTRANCES = `[style*="opacity:0;"],[style$="opacity:0"]{opacity:1!important}`;
const SHOW_ENTRANCES_IF_SCRIPTS_FAIL = `addEventListener("error",function(e){var d=document,t=e.target,s;if(!d.documentElement.dataset.started&&t.tagName==="SCRIPT"&&/\\/_next\\//.test(t.src)){s=d.createElement("style");s.textContent=${JSON.stringify(SHOW_ENTRANCES)};d.head.appendChild(s)}},true)`;

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    // Suppressed because scripts mark this element before React starts: /learn
    // puts its start button's words here, and a lesson that it's done
    // (lib/lessonFirstScreen.ts). React would report that as a mistake.
    <html lang="en" suppressHydrationWarning>
      <head>
        <noscript>
          <style dangerouslySetInnerHTML={{ __html: SHOW_ENTRANCES }} />
        </noscript>
        <script dangerouslySetInnerHTML={{ __html: LEAVE_LOOPS_TO_COMPOSITOR + SHOW_ENTRANCES_IF_SCRIPTS_FAIL }} />
      </head>
      <body
        className={`${jetbrainsMono.variable} ${instrumentSans.variable} font-sans antialiased`}
      >
        {/* Bypass block (WCAG 2.4.1): every route's landmark carries
            id="main-content", so keyboard users skip the wizard sidebar,
            sticky headers and nav on the first Tab. */}
        <a href="#main-content" className="skip-link">
          Skip to main content
        </a>
        {/* Noise texture overlay */}
        <div className="pointer-events-none fixed inset-0 z-50 bg-noise" />
        {/* GTM, Clarity, Vercel Analytics and Speed Insights; each loads only
            when its NEXT_PUBLIC_* variable is set (GA4 is AnalyticsProvider's). */}
        <Suspense fallback={null}>
          <ThirdPartyScripts />
        </Suspense>
        <PagesAhead />
        <QueryProvider>
          <MotionProvider>
            <AnalyticsProvider>
              <WizardInstallation>{children}</WizardInstallation>
            </AnalyticsProvider>
          </MotionProvider>
        </QueryProvider>
      </body>
    </html>
  );
}
