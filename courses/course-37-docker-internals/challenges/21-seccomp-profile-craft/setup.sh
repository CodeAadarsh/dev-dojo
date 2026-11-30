#!/usr/bin/env bash
set -euo pipefail

PROFILE_PATH="/tmp/seccomp-profile.json"

echo "==> Setting up challenge: 21-seccomp-profile-craft"

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: docker is not available. Install Docker Desktop and try again." >&2
  exit 1
fi

# Pull the ubuntu image we'll use for testing
echo "    Pulling ubuntu:24.04 for seccomp testing..."
docker pull ubuntu:24.04 --quiet

# Remove any existing profile (learner will write their own)
rm -f "$PROFILE_PATH"

echo ""
echo "==> Scenario ready."
echo ""
echo "    Your job: write a seccomp profile to ${PROFILE_PATH}"
echo ""
echo "    The profile must:"
echo "      1. Block: unshare syscall (should return EPERM)"
echo "      2. Allow: normal operations (echo, ls, sh, id all work)"
echo ""
echo "    Profile skeleton:"
cat <<'SKELETON'
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "architectures": ["SCMP_ARCH_X86_64", "SCMP_ARCH_AARCH64", "SCMP_ARCH_X86"],
  "syscalls": [
    {
      "names": ["unshare"],
      "action": "SCMP_ACT_ERRNO",
      "errnoRet": 1
    }
  ]
}
SKELETON
echo ""
echo "    Save this JSON to: ${PROFILE_PATH}"
echo ""
echo "    Test your profile:"
echo "      docker run --rm --security-opt seccomp=${PROFILE_PATH} ubuntu:24.04 \\"
echo "        unshare --user /bin/sh -c 'echo escaped'"
echo "      # Expected: Operation not permitted (exit code 1)"
echo ""
echo "    When done:"
echo "      bash courses/course-37-docker-internals/challenges/21-seccomp-profile-craft/verify.sh"
