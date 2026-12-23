/**
 * Flywheel.ts Unit Tests
 *
 * Comprehensive tests for the flywheel data structures and helper functions.
 * Validates data integrity, type correctness, and function behavior.
 */

import { describe, expect, test } from "bun:test";
import {
  agentPrompts,
  flywheelTools,
  getAllConnections,
  getPromptsByCategory,
  getScenarioById,
  getToolSynergy,
  getToolsBySynergy,
  synergyExplanations,
  workflowScenarios,
} from "./flywheel";
import { tldrFlywheelTools, tldrJobs } from "./tldr-content";

// ============================================================
// DATA STRUCTURE TESTS
// ============================================================

describe("flywheelTools array", () => {
  test("has 10+ tools", () => {
    expect(flywheelTools.length).toBeGreaterThanOrEqual(10);
  });

  test("each tool has required fields", () => {
    for (const tool of flywheelTools) {
      expect(tool.id).toBeDefined();
      expect(tool.name).toBeDefined();
      expect(tool.shortName).toBeDefined();
      expect(tool.href).toBeDefined();
      expect(tool.icon).toBeDefined();
      expect(tool.color).toBeDefined();
      expect(tool.tagline).toBeDefined();
      expect(tool.description).toBeDefined();
      expect(tool.deepDescription).toBeDefined();
      expect(tool.connectsTo).toBeDefined();
      expect(tool.connectionDescriptions).toBeDefined();
      expect(tool.features).toBeDefined();
      expect(tool.language).toBeDefined();
    }
  });

  test("each tool has unique id", () => {
    const ids = flywheelTools.map((t) => t.id);
    const uniqueIds = new Set(ids);
    expect(uniqueIds.size).toBe(ids.length);
  });

  test("each tool has valid href", () => {
    for (const tool of flywheelTools) {
      // Most tools link to GitHub, but some (like JFP) link to their own sites
      expect(tool.href).toMatch(/^https:\/\//);
    }
  });

  test("connectsTo references valid tool ids", () => {
    const toolIds = new Set(flywheelTools.map((t) => t.id));
    for (const tool of flywheelTools) {
      for (const connectedId of tool.connectsTo) {
        if (!toolIds.has(connectedId)) {
          console.error(`Tool "${tool.id}" connects to invalid ID: "${connectedId}"`);
        }
        expect(toolIds.has(connectedId)).toBe(true);
      }
    }
  });

  test("connectionDescriptions keys match connectsTo", () => {
    for (const tool of flywheelTools) {
      const connectsToSet = new Set(tool.connectsTo);
      for (const key of Object.keys(tool.connectionDescriptions)) {
        expect(connectsToSet.has(key)).toBe(true);
      }
    }
  });

  test("features array is non-empty", () => {
    for (const tool of flywheelTools) {
      expect(tool.features.length).toBeGreaterThan(0);
    }
  });

  test("RU tool exists and has correct data", () => {
    const ru = flywheelTools.find((t) => t.id === "ru");
    expect(ru).toBeDefined();
    expect(ru?.name).toBe("Repo Updater");
    expect(ru?.shortName).toBe("RU");
    expect(ru?.language).toBe("Bash");
    expect(ru?.connectsTo).toContain("ntm");
    expect(ru?.connectsTo).toContain("mail");
    expect(ru?.connectsTo).toContain("bv");
  });

  test("DCG tool exists and has correct data", () => {
    const dcg = flywheelTools.find((t) => t.id === "dcg");
    expect(dcg).toBeDefined();
    expect(dcg?.name).toBe("Destructive Command Guard");
    expect(dcg?.shortName).toBe("DCG");
    expect(dcg?.language).toBe("Rust");
  });
});

describe("workflowScenarios array", () => {
  test("has multiple scenarios", () => {
    expect(workflowScenarios.length).toBeGreaterThan(0);
  });

  test("each scenario has required fields", () => {
    for (const scenario of workflowScenarios) {
      expect(scenario.id).toBeDefined();
      expect(scenario.title).toBeDefined();
      expect(scenario.description).toBeDefined();
      expect(scenario.steps).toBeDefined();
      expect(scenario.outcome).toBeDefined();
      expect(scenario.timeframe).toBeDefined();
    }
  });

  test("each scenario has unique id", () => {
    const ids = workflowScenarios.map((s) => s.id);
    const uniqueIds = new Set(ids);
    expect(uniqueIds.size).toBe(ids.length);
  });

  test("scenario steps reference valid tools", () => {
    const toolIds = new Set(flywheelTools.map((t) => t.id));
    for (const scenario of workflowScenarios) {
      for (const step of scenario.steps) {
        expect(toolIds.has(step.tool)).toBe(true);
      }
    }
  });

  test("scenario steps have required fields", () => {
    for (const scenario of workflowScenarios) {
      for (const step of scenario.steps) {
        expect(step.tool).toBeDefined();
        expect(step.action).toBeDefined();
        expect(step.result).toBeDefined();
      }
    }
  });

  test("RU scenarios exist", () => {
    const ruScenarios = workflowScenarios.filter((s) => s.steps.some((step) => step.tool === "ru"));
    expect(ruScenarios.length).toBeGreaterThan(0);
  });
});

describe("agentPrompts array", () => {
  test("has multiple prompts", () => {
    expect(agentPrompts.length).toBeGreaterThan(0);
  });

  test("each prompt has required fields", () => {
    for (const prompt of agentPrompts) {
      expect(prompt.id).toBeDefined();
      expect(prompt.title).toBeDefined();
      expect(prompt.category).toBeDefined();
      expect(prompt.prompt).toBeDefined();
      expect(prompt.whenToUse).toBeDefined();
      expect(prompt.bestWith).toBeDefined();
    }
  });

  test("each prompt has unique id", () => {
    const ids = agentPrompts.map((p) => p.id);
    const uniqueIds = new Set(ids);
    expect(uniqueIds.size).toBe(ids.length);
  });

  test("prompts cover all categories", () => {
    const categories = new Set(agentPrompts.map((p) => p.category));
    expect(categories.has("exploration")).toBe(true);
    expect(categories.has("review")).toBe(true);
    expect(categories.has("improvement")).toBe(true);
    expect(categories.has("planning")).toBe(true);
    expect(categories.has("execution")).toBe(true);
  });

  test("bestWith references valid tools", () => {
    const toolIds = new Set(flywheelTools.map((t) => t.id));
    for (const prompt of agentPrompts) {
      for (const toolId of prompt.bestWith) {
        expect(toolIds.has(toolId)).toBe(true);
      }
    }
  });
});

describe("synergyExplanations array", () => {
  test("has multiple synergies", () => {
    expect(synergyExplanations.length).toBeGreaterThan(0);
  });

  test("each synergy has required fields", () => {
    for (const synergy of synergyExplanations) {
      expect(synergy.tools).toBeDefined();
      expect(synergy.title).toBeDefined();
      expect(synergy.description).toBeDefined();
      expect(synergy.example).toBeDefined();
    }
  });

  test("synergy tools array has at least 2 tools", () => {
    for (const synergy of synergyExplanations) {
      expect(synergy.tools.length).toBeGreaterThanOrEqual(2);
    }
  });

  test("synergy tools reference valid tool ids", () => {
    const toolIds = new Set(flywheelTools.map((t) => t.id));
    for (const synergy of synergyExplanations) {
      for (const toolId of synergy.tools) {
        expect(toolIds.has(toolId)).toBe(true);
      }
    }
  });

  test("RU synergies exist", () => {
    const ruSynergies = synergyExplanations.filter((s) => s.tools.includes("ru"));
    expect(ruSynergies.length).toBeGreaterThan(0);
  });

  test("DCG synergies exist", () => {
    const dcgSynergies = synergyExplanations.filter((s) => s.tools.includes("dcg"));
    expect(dcgSynergies.length).toBeGreaterThan(0);
  });
});

// ============================================================
// HELPER FUNCTION TESTS
// ============================================================

describe("getToolSynergy", () => {
  test("returns number for valid tool", () => {
    const synergy = getToolSynergy("ntm");
    expect(typeof synergy).toBe("number");
    expect(synergy).toBeGreaterThan(0);
  });

  test("returns 0 for non-existent tool", () => {
    const synergy = getToolSynergy("nonexistent");
    expect(synergy).toBe(0);
  });

  test("counts both outgoing and incoming connections", () => {
    // NTM has connections to other tools AND other tools connect to it
    const ntmSynergy = getToolSynergy("ntm");
    const ntmTool = flywheelTools.find((t) => t.id === "ntm");

    // Should be more than just outgoing connections
    expect(ntmSynergy).toBeGreaterThanOrEqual(ntmTool?.connectsTo.length ?? 0);
  });
});

describe("getToolsBySynergy", () => {
  test("returns all tools", () => {
    const sorted = getToolsBySynergy();
    expect(sorted.length).toBe(flywheelTools.length);
  });

  test("returns tools sorted by synergy (descending)", () => {
    const sorted = getToolsBySynergy();
    for (let i = 0; i < sorted.length - 1; i++) {
      const currentSynergy = getToolSynergy(sorted[i].id);
      const nextSynergy = getToolSynergy(sorted[i + 1].id);
      expect(currentSynergy).toBeGreaterThanOrEqual(nextSynergy);
    }
  });

  test("does not modify original array", () => {
    const originalOrder = flywheelTools.map((t) => t.id);
    getToolsBySynergy();
    const afterOrder = flywheelTools.map((t) => t.id);
    expect(afterOrder).toEqual(originalOrder);
  });
});

describe("getAllConnections", () => {
  test("returns array of connections", () => {
    const connections = getAllConnections();
    expect(Array.isArray(connections)).toBe(true);
    expect(connections.length).toBeGreaterThan(0);
  });

  test("each connection has from and to", () => {
    const connections = getAllConnections();
    for (const conn of connections) {
      expect(conn.from).toBeDefined();
      expect(conn.to).toBeDefined();
    }
  });

  test("connections are unique (no duplicates)", () => {
    const connections = getAllConnections();
    const keys = connections.map((c) => [c.from, c.to].sort().join("-"));
    const uniqueKeys = new Set(keys);
    expect(uniqueKeys.size).toBe(keys.length);
  });

  test("connections reference valid tools", () => {
    const toolIds = new Set(flywheelTools.map((t) => t.id));
    const connections = getAllConnections();
    for (const conn of connections) {
      expect(toolIds.has(conn.from)).toBe(true);
      expect(toolIds.has(conn.to)).toBe(true);
    }
  });
});

describe("getPromptsByCategory", () => {
  test("returns prompts for valid category", () => {
    const exploration = getPromptsByCategory("exploration");
    expect(exploration.length).toBeGreaterThan(0);
    for (const prompt of exploration) {
      expect(prompt.category).toBe("exploration");
    }
  });

  test("returns empty array for non-matching category", () => {
    // This shouldn't match any valid category
    const result = getPromptsByCategory("nonexistent" as never);
    expect(result.length).toBe(0);
  });

  test("returns all prompts for each category", () => {
    const categories: Array<"exploration" | "review" | "improvement" | "planning" | "execution"> = [
      "exploration",
      "review",
      "improvement",
      "planning",
      "execution",
    ];

    for (const category of categories) {
      const prompts = getPromptsByCategory(category);
      const expected = agentPrompts.filter((p) => p.category === category);
      expect(prompts.length).toBe(expected.length);
    }
  });
});

describe("getScenarioById", () => {
  test("returns scenario for valid id", () => {
    const scenario = getScenarioById("daily-parallel");
    expect(scenario).toBeDefined();
    expect(scenario?.id).toBe("daily-parallel");
  });

  test("returns undefined for non-existent id", () => {
    const scenario = getScenarioById("nonexistent");
    expect(scenario).toBeUndefined();
  });

  test("returns correct scenario data", () => {
    for (const expected of workflowScenarios) {
      const actual = getScenarioById(expected.id);
      expect(actual).toEqual(expected);
    }
  });
});

// ============================================================
// INTEGRATION TESTS
// ============================================================

describe("data integrity", () => {
  test("every connection says what it's for, in one line of the /flywheel panel", () => {
    for (const tool of flywheelTools) {
      expect(Object.keys(tool.connectionDescriptions).sort()).toEqual([...tool.connectsTo].sort());
      for (const text of Object.values(tool.connectionDescriptions)) {
        expect(text.length).toBeGreaterThan(0);
        expect(text.length).toBeLessThanOrEqual(60);
      }
    }
  });

  test("the /tldr catalog files every tool under one job, with a sentence of its own", () => {
    const filed = tldrJobs.flatMap(({ tools }) => tools);
    expect(filed.map(({ id }) => id).sort()).toEqual(tldrFlywheelTools.map(({ id }) => id).sort());
    for (const { id, sentence, whyItsUseful } of filed) {
      // A tool nobody has placed yet borrows its long "why" text.
      expect(`${id}: ${sentence}`).not.toBe(`${id}: ${whyItsUseful}`);
      expect(sentence).toEndWith(".");
      expect(sentence.split("`").length % 2).toBe(1);
    }
    expect(new Set(filed.map(({ sentence }) => sentence)).size).toBe(filed.length);
  });

  test("backticks in the page's copy come in pairs", () => {
    const copy = [
      ...synergyExplanations.map((s) => s.example),
      ...workflowScenarios.flatMap((s) => s.steps.map((step) => step.action)),
    ];
    for (const text of copy) {
      expect(text.split("`").length % 2).toBe(1);
    }
  });

  test("synergy explanations cover key tool combinations", () => {
    // Core loop should exist
    const coreLoop = synergyExplanations.find(
      (s) => s.tools.includes("ntm") && s.tools.includes("mail") && s.tools.includes("bv"),
    );
    expect(coreLoop).toBeDefined();

    // Safety net should exist
    const safetyNet = synergyExplanations.find(
      (s) => s.tools.includes("dcg") || s.tools.includes("slb"),
    );
    expect(safetyNet).toBeDefined();
  });

  test("workflow scenarios use diverse tools", () => {
    const toolsUsed = new Set<string>();
    for (const scenario of workflowScenarios) {
      for (const step of scenario.steps) {
        toolsUsed.add(step.tool);
      }
    }
    // At least 8 different tools should be used across scenarios
    expect(toolsUsed.size).toBeGreaterThanOrEqual(8);
  });
});
