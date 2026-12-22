import { notFound } from "next/navigation";
import { getLessonBySlug, LESSONS } from "@/lib/lessons";
import { createSocialImage } from "@/lib/social-image";
import { lessonSocialData } from "@/lib/social-image-routes";

export const alt =
  "Agent Flywheel learning hub lesson card: the lesson title, what it covers, and how long it takes";
export const size = { width: 1200, height: 630 };
export const contentType = "image/jpeg";
// Share card design 3: see SOCIAL_CARD_DESIGN in lib/social-image.tsx.

/** Renders every lesson's card at build time, so a link preview never waits for one. */
export function generateStaticParams(): { slug: string }[] {
  return LESSONS.map(({ slug }) => ({ slug }));
}

export default async function Image({ params }: { params: Promise<{ slug: string }> }) {
  const { slug } = await params;
  const lesson = getLessonBySlug(slug);
  if (!lesson) notFound();
  return createSocialImage(lessonSocialData(lesson, LESSONS.length), "opengraph");
}
