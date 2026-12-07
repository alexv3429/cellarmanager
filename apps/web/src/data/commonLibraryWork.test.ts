import { describe, expect, it, vi } from "vitest"
import { getCommonLibraryWork } from "./commonLibraryWork"
describe("common library work list", () => {
  it("preserves counts and actionable canonical identities", async () => {
    const rpc = vi.fn().mockResolvedValue({ error: null, data: { total: 3, without_support: 2, has_more: true,
      items: [{ id: "f", kind: "product", subject_id: "p", subject_name: "Synthetic wine", family: "grape", has_support: false }] } })
    const page = await getCommonLibraryWork(50, rpc)
    expect(rpc).toHaveBeenCalledWith("get_common_library_work_queue", { p_offset: 50, p_limit: 50 })
    expect(page).toMatchObject({ total: 3, withoutSupport: 2, hasMore: true, items: [{ id: "f", kind: "product", subjectId: "p", hasSupport: false }] })
  })
  it("does not hide permission errors or accept unknown identities", async () => {
    await expect(getCommonLibraryWork(0, async () => ({ error: { message: "Not authorized" } }))).rejects.toThrow("Not authorized")
    await expect(getCommonLibraryWork(0, async () => ({ error: null, data: { total: 1, without_support: 1, has_more: false,
      items: [{ id: "x", kind: "unknown", subject_id: "p", subject_name: "Example", family: "grape", has_support: false }] } }))).rejects.toThrow()
  })
})
