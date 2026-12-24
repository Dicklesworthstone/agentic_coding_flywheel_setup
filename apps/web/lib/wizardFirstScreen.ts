/**
 * What the server's HTML may show of a wizard step before the saved choices
 * are known, and how the step takes over (components/wizard/first-screen.tsx).
 */

import { createContext, type ReactNode, useContext, useLayoutEffect } from "react";
import { TEAM_PROFILE_SESSION_KEY } from "./teamProfileImport";
import { OS_KEY } from "./userOS";
import {
  CREATE_VPS_CHECKLIST_KEY,
  EXISTING_VPS,
  SSH_USERNAME_KEY,
  VPS_IP_KEY,
} from "./userPreferences";
import { COMPLETED_STEPS_KEY } from "./wizardProgress";

/** Set on <html> while the step in the HTML isn't the one this visitor will get. */
export const WIZARD_HOLD_ATTRIBUTE = "data-wizard-hold";

/**
 * An inline script that runs before the first paint. The HTML is the same for
 * everybody, but not everybody stays on the step: the layout and the pages send
 * a visitor back when an earlier step isn't done, some steps have another
 * version for an existing server, and a pending team review replaces them all.
 * In those cases this hides the step again and leaves only the loading text.
 */
export function wizardHoldScript(step: number, optional = false): string {
  const stepsBefore = optional ? 0 : step - 1;
  const needsOS = step === 2 || step === 3 || step === 6;
  const key = JSON.stringify;
  return `(function(){var hold=${step > 1};try{
var l=localStorage,q=new URLSearchParams(location.search);
var os=[q.get("os"),l.getItem(${key(OS_KEY)})].find(function(v){return v==="mac"||v==="windows"||v==="linux"});
var ip=l.getItem(${key(VPS_IP_KEY)});
var done=JSON.parse(l.getItem(${key(COMPLETED_STEPS_KEY)}))||[];
hold=sessionStorage.getItem(${key(TEAM_PROFILE_SESSION_KEY)})!==null;
for(var i=1;i<=${stepsBefore};i++)if(!(done.indexOf(i)>=0||i===1&&os||i<=5&&ip))hold=true;
${needsOS ? "if(!os)hold=true;" : ""}
${step === 2 ? 'if(os==="linux")hold=true;' : ""}
${step >= 6 && step !== 7 && step !== 8 ? "if(!ip)hold=true;" : ""}
${step >= 5 ? `if((l.getItem(${key(CREATE_VPS_CHECKLIST_KEY)})||"").indexOf(${key(key(EXISTING_VPS))})>=0)hold=true;` : ""}
${step === 10 ? `if((q.get("user")||l.getItem(${key(SSH_USERNAME_KEY)})||"ubuntu")!=="ubuntu")hold=true;` : ""}
}catch(e){}
if(hold)document.documentElement.setAttribute(${key(WIZARD_HOLD_ATTRIBUTE)},"")})()`;
}

declare global {
  interface Window {
    /** The button to press again, or null once that's been done. */
    acfsEarlyTap?: HTMLElement | null;
  }
}

/**
 * Goes with the script above. The HTML shows buttons that can't do anything
 * before the saved choices are read; they have `data-early-tap`. This remembers
 * the last one the visitor pressed until then.
 */
export const EARLY_TAP_SCRIPT = `addEventListener("click",function(e){var b=window.acfsEarlyTap!==null&&e.target.closest("[data-early-tap]");if(b)window.acfsEarlyTap=b},true);`;

/** Presses it, once, now that it works. */
export function repeatEarlyTap() {
  const tapped = window.acfsEarlyTap;
  window.acfsEarlyTap = null;
  if (tapped?.isConnected) tapped.click();
}

/** Whether the first script has hidden the step. */
export function isWizardHeld(): boolean {
  return typeof document !== "undefined" && document.documentElement.hasAttribute(WIZARD_HOLD_ATTRIBUTE);
}

interface FirstScreen {
  /** Puts content where the HTML has the step's heading; null takes it away. */
  show: ((content: ReactNode) => void) | null;
}

/** Set for a step inside the wizard that came with the HTML. */
export const WizardFirstScreenContext = createContext<FirstScreen | null>(null);

/**
 * For the part of a step that the HTML already shows. The step gives it to the
 * first screen, which keeps the elements on the page and only updates them; to
 * make them again would show the same text a second time. True when it did, and
 * the step then leaves that part out.
 */
export function useShownByFirstScreen(content: ReactNode): boolean {
  const show = useContext(WizardFirstScreenContext)?.show ?? null;
  useLayoutEffect(() => show?.(content), [show, content]);
  useLayoutEffect(() => () => show?.(null), [show]);
  return show !== null;
}
