import { describe, expect, it, vi } from "vitest"
import { getReleaseWorkspace, previewPublicationImpact } from "./drinkingWindowReleaseWorkflow"

it("accepts the pre-migration workspace response from the currently deployed schema", async () => {
  const rpc = vi.fn().mockResolvedValue({ data: { can_publish: true, versions: [
    { version_id: "draft", version_number: 2, status: "draft", row_count: 4, latest_preflight: null },
    { version_id: "active", version_number: 1, status: "active", row_count: 3, latest_preflight: null },
  ] }, error: null })
  const workspace = await getReleaseWorkspace({ rpc })
  expect(workspace.versions.map(({ status }) => status)).toEqual(["draft", "active"])
  expect(rpc).toHaveBeenCalledWith("get_drinking_window_release_workspace", {})
})

it("accepts previous versions while rejecting unknown lifecycle states", async () => {
  const version = { version_id: "older", version_number: 1, status: "superseded", row_count: 3, latest_preflight: null }
  const rpc = vi.fn().mockResolvedValue({ data: { can_publish: true, versions: [version] }, error: null })
  expect((await getReleaseWorkspace({ rpc })).versions[0]).toMatchObject({ versionId: "older", status: "superseded" })
  rpc.mockResolvedValue({ data: { can_publish: true, versions: [{ ...version, status: "unknown" }] }, error: null })
  await expect(getReleaseWorkspace({ rpc })).rejects.toThrow("Invalid version status")
})

describe("publication impact preview", () => {
  it("continues until the server finishes, and returns only aggregate results", async () => {
    const rpc = vi.fn()
      .mockResolvedValueOnce({ data: "job", error: null })
      .mockResolvedValueOnce({ data: { completed: false, wine_count: 40 }, error: null })
      .mockResolvedValueOnce({ data: { completed: true, content_sha256: "hash", wine_count: 82,
        matched_count: 12, changed_count: 5, unchanged_count: 3,
        private_preserved_count: 4, unresolved_count: 6 }, error: null })
    const onProgress = vi.fn()
    const result = await previewPublicationImpact("version", { rpc, onProgress })
    expect(rpc.mock.calls).toEqual([
      ["start_drinking_window_impact_preview", { p_version_id: "version" }],
      ["continue_drinking_window_impact_preview", { p_job_id: "job" }],
      ["continue_drinking_window_impact_preview", { p_job_id: "job" }],
    ])
    expect(result).toEqual({ contentSha256: "hash", wineCount: 82, matchedCount: 12,
      changedCount: 5, unchangedCount: 3, privatePreservedCount: 4, unresolvedCount: 6 })
    expect(onProgress.mock.calls).toEqual([[40], [82]])
  })

  it("does not hide a stale draft error from the server", async () => {
    const rpc = vi.fn().mockResolvedValueOnce({ data: "job", error: null })
      .mockResolvedValueOnce({ error: { message: "Draft changed during impact preview" } })
    await expect(previewPublicationImpact("version", { rpc })).rejects.toThrow("Draft changed")
  })

  it("rejects a malformed batch response", async () => {
    const rpc = vi.fn().mockResolvedValueOnce({ data: "job", error: null })
      .mockResolvedValueOnce({ data: {}, error: null })
    await expect(previewPublicationImpact("version", { rpc })).rejects.toThrow("Invalid publication preview")
  })
})
