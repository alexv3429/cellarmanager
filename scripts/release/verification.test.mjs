import { execFileSync } from "node:child_process"
import test from "node:test"

test("isolated verification resource safeguards (offline)", () => {
  execFileSync("python3", ["-B", "-m", "unittest", "test_resources"], {
    cwd: new URL("./verification/", import.meta.url),
    timeout: 15_000,
  })
})
