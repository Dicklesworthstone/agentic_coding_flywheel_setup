import { Fragment, type ReactNode } from "react";
import home from "@/components/home/home.module.css";

/** Text with `code` in it. */
export function Rich({ children }: { children: string }): ReactNode {
  return children.split("`").map((part, i) =>
    i % 2 ? (
      <code key={i} className={home.code}>
        {part}
      </code>
    ) : (
      <Fragment key={i}>{part}</Fragment>
    ),
  );
}
