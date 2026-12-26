/**
 * The HTML of a lesson is the same for everybody: it asks "No server yet?" and
 * has no "Done" mark. Your progress is only read once the page's scripts run, and
 * taking the question away then moved the whole lesson up. So an inline script
 * looks before the first paint, as in the wizard (lib/wizardFirstScreen.ts).
 * /learn has one too, for the room it keeps for its first button and your next steps.
 */

import { useLayoutEffect } from "react";
import { COMPLETED_LESSONS_KEY } from "./lessonProgress";
import { LESSONS } from "./lessons";
import { COMPLETED_STEPS_KEY } from "./wizardProgress";
import { TOTAL_STEPS } from "./wizardStepList";

/** Set on <html> until React has read the same. The styles are in lesson.module.css. */
export const SERVER_READY_ATTRIBUTE = "data-server-ready";
export const LESSON_DONE_ATTRIBUTE = "data-lesson-done";
/** At least one lesson is done. Only the room that learn.module.css keeps until then depends on it. */
export const LESSONS_BEGUN_ATTRIBUTE = "data-lessons-begun";

const key = JSON.stringify;
const READ = `h=document.documentElement,l=localStorage,read=function(k){var v=JSON.parse(l.getItem(k));return Array.isArray(v)?v:[]}`;

export function lessonFirstScreenScript(lessonId: number): string {
  // With `steps` in the address the wizard couldn't save: getCompletedSteps then decides.
  return `(function(){try{
var ${READ};
if(read(${key(COMPLETED_LESSONS_KEY)}).indexOf(${lessonId})>=0)h.setAttribute(${key(LESSON_DONE_ATTRIBUTE)},"");
var done=read(${key(COMPLETED_STEPS_KEY)}),all=!new URLSearchParams(location.search).has("steps");
for(var i=1;i<=${TOTAL_STEPS};i++)if(done.indexOf(i)<0)all=false;
if(all)h.setAttribute(${key(SERVER_READY_ATTRIBUTE)},"")
}catch(e){}})()`;
}

/** What the first button on /learn says, before the number of the lesson, and with no lesson left. */
export const START_LABELS = { first: "Start with lesson", next: "Go on to lesson", guide: "Read the complete guide" };
export const ALL_DONE = "Now see how I run a whole project.";

/**
 * The button and the name of the lesson next to it, as styles on <html>, because
 * whether both fit on one line depends on the name. They stay there: taking them
 * off again would style the whole page anew.
 */
export const LEARN_FIRST_SCREEN_SCRIPT = `(function(){var done=[],names=${key(LESSONS.map(({ title }) => title))},any=false,next=0,i;
try{var ${READ};done=read(${key(COMPLETED_LESSONS_KEY)})}catch(e){}
for(i=0;i<names.length;i++)if(done.indexOf(i)>=0)any=true;
while(next<names.length&&done.indexOf(next)>=0)next++;
if(any)h.setAttribute(${key(LESSONS_BEGUN_ATTRIBUTE)},"");
h.style.setProperty("--start-button",JSON.stringify(next<names.length?(any?${key(START_LABELS.next)}:${key(START_LABELS.first)})+" "+(next+1):${key(START_LABELS.guide)}));
h.style.setProperty("--start-lesson",JSON.stringify(names[next]||${key(ALL_DONE)}))
})()`;

/** Takes the attributes away once the page itself shows what they stand for, or it's left. */
export function useLessonTakesOver(serverReady: boolean, lessonsLoaded: boolean) {
  useTakesOver(SERVER_READY_ATTRIBUTE, serverReady);
  useTakesOver(LESSON_DONE_ATTRIBUTE, lessonsLoaded);
}

export function useLearnTakesOver(lessonsLoaded: boolean) {
  useTakesOver(LESSONS_BEGUN_ATTRIBUTE, lessonsLoaded);
}

function useTakesOver(attribute: string, known: boolean) {
  useLayoutEffect(() => {
    const remove = () => document.documentElement.removeAttribute(attribute);
    if (known) remove();
    return remove;
  }, [attribute, known]);
}
