import type { ProviderFastModePolicyContext } from "openclaw/plugin-sdk/provider-model-types";
import { describe, expect, it } from "vitest";
import { parseClaudeCliJsonlLifecycleEvent } from "./cli-output.js";
import * as policy from "./fast-mode-policy.js";

const { resolveFastModeSupport } = policy;

const claudeCliOpus: ProviderFastModePolicyContext = {
  provider: "anthropic",
  modelId: "claude-opus-5-5",
  runtimeId: "claude-cli",
  authMode: "oauth",
  modelParams: { claudeCodeFastMode: true },
  requestCapabilities: { endpointClass: "anthropic-public", allowsAnthropicServiceTier: true },
};

// Trimmed from a real Claude Code 2.1.340 result after `--fast-mode on` on a subscription whose
// organization has usage credits turned off: Anthropic answered 429 and Claude Code resent the
// turn at standard speed.
const refusedResult = JSON.stringify({
  type: "result",
  subtype: "success",
  is_error: false,
  result: "one\ntwo",
  session_id: "s",
  usage: { input_tokens: 2, output_tokens: 1497, service_tier: "standard", speed: "standard" },
  modelUsage: { "claude-opus-5-5": { inputTokens: 2, outputTokens: 1497 } },
  fast_mode_state: "off",
  fast_mode_disabled_reason: "extra_usage_disabled",
});

const parseContext = { backendId: "claude-cli", backend: {} } as Parameters<
  typeof parseClaudeCliJsonlLifecycleEvent
>[1];

describe("Claude CLI Fast refusal", () => {
  it("stops offering Fast after Claude Code ran a Fast turn at standard speed", () => {
    expect(resolveFastModeSupport(claudeCliOpus)).toBe(true);

    expect(parseClaudeCliJsonlLifecycleEvent(refusedResult, parseContext)).toBeNull();

    expect(resolveFastModeSupport(claudeCliOpus)).toBe(false);
    expect(resolveFastModeSupport({ ...claudeCliOpus, modelId: "claude-fable-5-2" })).toBe(true);
  });

  it("ignores results of turns that never asked for Fast", () => {
    parseClaudeCliJsonlLifecycleEvent(
      refusedResult
        .replace("extra_usage_disabled", "sdk_opt_in_required")
        .replace("claude-opus-5-5", "claude-opus-4-8"),
      parseContext,
    );
    expect(resolveFastModeSupport({ ...claudeCliOpus, modelId: "claude-opus-4-8" })).toBe(true);
  });

  it("offers Fast again once the refusal expires", () => {
    const opus48 = { ...claudeCliOpus, modelId: "claude-opus-4-8" };
    const hour = 60 * 60 * 1000;
    policy.recordClaudeCliFastModeRefused(
      "claude-opus-4-8",
      "extra_usage_disabled",
      Date.now() - hour + 60_000,
    );
    expect(resolveFastModeSupport(opus48)).toBe(false);
    policy.recordClaudeCliFastModeRefused(
      "claude-opus-4-8",
      "extra_usage_disabled",
      Date.now() - hour,
    );
    expect(resolveFastModeSupport(opus48)).toBe(true);
  });
});
