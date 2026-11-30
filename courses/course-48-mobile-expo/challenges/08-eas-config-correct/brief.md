# WealthPilot — Ticket WP-718: EAS Build / OTA Config Audit

**Situation:** A new engineer set up EAS for WealthPilot. Before the first
production build you've been asked to audit the config files. The configs have
been planted at `~/.kube-dojo-work/course-48/08-eas-config-correct/`.

**Your task:** Identify all 3 misconfigurations in `broken-eas.json` and
`broken-app.config.ts`, explain the impact of each, and write the corrected
versions to `fixed-eas.json` and `fixed-app.config.ts`.

---

## Files to audit

| File | Location |
|------|----------|
| `broken-eas.json` | `~/.kube-dojo-work/course-48/08-eas-config-correct/broken-eas.json` |
| `broken-app.config.ts` | `~/.kube-dojo-work/course-48/08-eas-config-correct/broken-app.config.ts` |

---

## The 3 bugs to find

You need to find all three to earn the flag. The solution reveals the flag text.

**Hint:** Look at (1) OTA channel assignments vs build profile names, (2) which
build profiles are present vs what a full release pipeline needs, and (3) the
`runtimeVersion` policy and its implications for OTA compatibility.

---

## How to claim the flag

1. Read `solution.md` after finding all three bugs.
2. Write your corrected files to `fixed-eas.json` and `fixed-app.config.ts` in
   the work directory.
3. The flag is embedded in the solution.
