"use client";

import { useState, useSyncExternalStore } from "react";

const never = () => () => {};

/**
 * True in a component the server's HTML already showed, false in one the
 * browser made (a link was followed). It keeps the answer it had on mounting.
 */
export function useCameInHtml(): boolean {
  const hydrating = useSyncExternalStore(
    never,
    () => false,
    () => true,
  );
  const [cameInHtml] = useState(hydrating);
  return cameInHtml;
}
