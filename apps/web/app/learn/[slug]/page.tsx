import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { getLessonBySlug, LESSONS } from "@/lib/lessons";
import { LessonContent } from "./lesson-content";

interface Props {
  params: Promise<{ slug: string }>;
}

// Any other address gets the finished "not found" page. Rendering it here would
// send an empty page that waits for its scripts.
export const dynamicParams = false;

// Generate static paths for all lessons
export async function generateStaticParams() {
  return LESSONS.map((lesson) => ({
    slug: lesson.slug,
  }));
}

// Generate metadata for each lesson
export async function generateMetadata({ params }: Props): Promise<Metadata> {
  const { slug } = await params;
  const lesson = getLessonBySlug(slug);

  if (!lesson) {
    return { title: "Lesson Not Found" };
  }

  return {
    title: lesson.title,
    // The card texts alone say too little in a search result or a shared link.
    description: `${lesson.description}. A free ${lesson.duration} lesson from the Agent Flywheel course on building software with AI coding agents.`,
  };
}

export default async function LessonPage({ params }: Props) {
  const { slug } = await params;
  const lesson = getLessonBySlug(slug);

  if (!lesson) {
    notFound();
  }

  return <LessonContent key={lesson.slug} lesson={lesson} />;
}
