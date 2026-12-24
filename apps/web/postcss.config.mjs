import { resolve } from "node:path";

const config = {
  plugins: {
    "@tailwindcss/postcss": {},
    // In full: `next dev` looks for a relative path in its own output.
    [resolve("scripts/split-utilities.cjs")]: {
      sheets: {
        "components/lessons/lessons.css": ["components/lessons/"],
        "components/complete-guide/guides.css": [
          "app/complete-guide/",
          "app/core-flywheel/",
          "components/complete-guide/",
          "components/core-flywheel/",
        ],
      },
    },
  },
};

export default config;
