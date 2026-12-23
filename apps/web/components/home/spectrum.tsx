import type { ReactNode } from "react";
import styles from "./home.module.css";

/** The words of a heading that are lit by the page's spectrum. */
export function Spectrum({ children }: { children: ReactNode }) {
  return (
    <span className={styles.spectrum}>
      <span data-spectrum="">
        {children}
        <i aria-hidden="true" />
      </span>
    </span>
  );
}
