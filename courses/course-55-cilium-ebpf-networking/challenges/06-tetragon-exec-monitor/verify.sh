#!/usr/bin/env bash
set -uo pipefail

POLICY_NAME="monitor-bash-exec"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Tetragon Exec Monitor"

# Check TracingPolicy exists
kubectl get tracingpolicy "$POLICY_NAME" > /dev/null 2>&1 \
  || fail "TracingPolicy '$POLICY_NAME' not found (cluster-scoped resource). Apply it first."

# Check kprobes[0].call is security_bprm_check
KPROBE_CALL=$(kubectl get tracingpolicy "$POLICY_NAME" \
  -o jsonpath='{.spec.kprobes[0].call}')
[ "$KPROBE_CALL" = "security_bprm_check" ] \
  || fail "kprobes[0].call must be 'security_bprm_check', got: '$KPROBE_CALL'. Use the LSM hook, not sys_execve."

# Check syscall is false
SYSCALL=$(kubectl get tracingpolicy "$POLICY_NAME" \
  -o jsonpath='{.spec.kprobes[0].syscall}')
[ "$SYSCALL" = "false" ] \
  || fail "kprobes[0].syscall must be 'false' for security_bprm_check (it's an LSM hook, not a syscall). Got: '$SYSCALL'"

# Check args[0] type is linux_binprm
ARG_TYPE=$(kubectl get tracingpolicy "$POLICY_NAME" \
  -o jsonpath='{.spec.kprobes[0].args[0].type}')
[ "$ARG_TYPE" = "linux_binprm" ] \
  || fail "kprobes[0].args[0].type must be 'linux_binprm' (the kernel struct for the binary being executed), got: '$ARG_TYPE'"

# Check selectors[0].matchArgs[0].operator is Equal
SELECTOR_OP=$(kubectl get tracingpolicy "$POLICY_NAME" \
  -o jsonpath='{.spec.kprobes[0].selectors[0].matchArgs[0].operator}')
[ "$SELECTOR_OP" = "Equal" ] \
  || fail "selectors[0].matchArgs[0].operator must be 'Equal', got: '$SELECTOR_OP'"

# Check the value is /bin/bash
SELECTOR_VAL=$(kubectl get tracingpolicy "$POLICY_NAME" \
  -o jsonpath='{.spec.kprobes[0].selectors[0].matchArgs[0].values[0]}')
[ "$SELECTOR_VAL" = "/bin/bash" ] \
  || fail "selectors[0].matchArgs[0].values[0] must be '/bin/bash', got: '$SELECTOR_VAL'"

# Check matchActions[0].action is Post (or Sigkill — both are valid)
ACTION=$(kubectl get tracingpolicy "$POLICY_NAME" \
  -o jsonpath='{.spec.kprobes[0].selectors[0].matchActions[0].action}')
case "$ACTION" in
  Post|Sigkill|Signal)
    ;;
  *)
    fail "selectors[0].matchActions[0].action must be 'Post' (or 'Sigkill' for enforcement), got: '$ACTION'"
    ;;
esac

echo ""
echo "==> TracingPolicy '$POLICY_NAME' validated."
echo "    - hook:    security_bprm_check (LSM hook, kernel-level)"
echo "    - arg[0]:  linux_binprm struct"
echo "    - filter:  binary path == /bin/bash"
echo "    - action:  $ACTION"
echo ""
echo "KUBE{tetragon_catches_bash_execve}"
