# Challenge 06 — Toil Automation Script

## Background

An SRE team runs blue-green deployments for their worker pool. After each deployment, they manually label all 50 worker pods with the current release version using `kubectl label pod ...`. This takes 20 minutes per release and happens 15 times/month — 5 engineer-hours of pure toil.

Your task: automate it.

## Setup

Run `setup.sh` to deploy 50 pods in namespace `dojo-sre-toil`. All pods have the label:
```
release-version=old-release
```

## Your Task

Write a bash script at:
```
~/.kube-dojo-work/sre-interview/06-toil-automation-script/rotate_labels.sh
```

The script must:
1. Find all pods in namespace `dojo-sre-toil` with label `app=worker`
2. Add/overwrite the label `release-version=new-version` on all of them
3. Print a count of pods updated

## Success Condition

After running your script, all 50 pods must have the label `release-version=new-version`.

`verify.sh` checks that all 50 pods carry the new label.

## Constraints

- Use only `kubectl` and POSIX shell commands
- The script must be idempotent (safe to run multiple times)
- Handle errors — if any pod fails to label, exit with non-zero status

## Hints

- `kubectl label pods -l app=worker release-version=new-version --overwrite -n dojo-sre-toil`
- One-liner works fine — wrap it in the script with error checking
