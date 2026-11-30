#!/usr/bin/env bash
set -uo pipefail

PROFILE_PATH="/tmp/seccomp-profile.json"
TEST_IMAGE="ubuntu:24.04"
FLAG="KUBE{seccomp_returns_eperm}"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

echo "==> Verifying: 21-seccomp-profile-craft"

# Check 1: profile file exists
[ -f "$PROFILE_PATH" ] \
  || fail "Profile file not found at ${PROFILE_PATH}. Write your seccomp JSON there first."
echo "    [OK] Profile file exists at ${PROFILE_PATH}"

# Check 2: profile is valid JSON (basic check without jq — test it via docker)
docker run --rm \
  --security-opt "seccomp=${PROFILE_PATH}" \
  "$TEST_IMAGE" \
  echo "seccomp-load-test" > /dev/null 2>&1 \
  || fail "Docker rejected the seccomp profile as invalid JSON or unsupported format. Check the profile syntax."
echo "    [OK] Docker accepted the seccomp profile (valid format)"

# Check 3: unshare is blocked (returns non-zero exit code)
# We run unshare --user and check it fails
UNSHARE_EXIT=0
docker run --rm \
  --security-opt "seccomp=${PROFILE_PATH}" \
  "$TEST_IMAGE" \
  sh -c "unshare --user echo escaped 2>/dev/null; exit \$?" > /dev/null 2>&1 \
  || UNSHARE_EXIT=$?

# If unshare succeeded (exit 0), the profile didn't block it
if [ "$UNSHARE_EXIT" -eq 0 ]; then
  fail "unshare --user succeeded inside the container — the seccomp profile is not blocking 'unshare'. Add {\"names\":[\"unshare\"],\"action\":\"SCMP_ACT_ERRNO\"} to your syscalls list."
fi
echo "    [OK] unshare syscall is blocked (exit code: ${UNSHARE_EXIT})"

# Check 4: verify EPERM specifically — docker outputs the error message to stderr
UNSHARE_ERR=$(docker run --rm \
  --security-opt "seccomp=${PROFILE_PATH}" \
  "$TEST_IMAGE" \
  sh -c "unshare --user echo escaped 2>&1 || true")

echo "$UNSHARE_ERR" | grep -qi "permission\|not permitted\|eperm\|operation" \
  || fail "unshare failed but not with EPERM. Got: '${UNSHARE_ERR}'. Set errnoRet: 1 (EPERM) in the syscall rule."
echo "    [OK] unshare returns EPERM (Operation not permitted)"

# Check 5: normal operations still work
NORMAL_EXIT=0
docker run --rm \
  --security-opt "seccomp=${PROFILE_PATH}" \
  "$TEST_IMAGE" \
  sh -c "echo hello && ls /bin/sh && id" > /dev/null 2>&1 \
  || NORMAL_EXIT=$?

[ "$NORMAL_EXIT" -eq 0 ] \
  || fail "Normal container operations (echo, ls, id) failed with the seccomp profile. The profile is too restrictive — use defaultAction: SCMP_ACT_ALLOW and only block specific syscalls."
echo "    [OK] Normal syscalls (echo, ls, id, sh) still work"

echo ""
echo "    Flag: ${FLAG}"
