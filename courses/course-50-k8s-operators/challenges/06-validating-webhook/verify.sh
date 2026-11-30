#!/usr/bin/env bash
# verify.sh for 06-validating-webhook
set -uo pipefail

SLUG="06-validating-webhook"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"
FLAG='KUBE{webhooks_enforce_policy_at_admission}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ]         || fail "work directory missing — run setup.sh first"
[ -f "$WORK/webhook.go" ] || fail "webhook.go missing — run setup.sh first"
command -v go >/dev/null 2>&1 || fail "go not found in PATH"

cat > "$WORK/webhook_hidden_test.go" << 'GOEOF'
package websitewebhook

import (
	"context"
	"testing"

	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

func TestHidden_RejectsFtp(t *testing.T) {
	v := &WebsiteValidator{}
	w := &Website{
		ObjectMeta: metav1.ObjectMeta{Name: "ftp-bad", Namespace: "dojo-operators"},
		Spec:       WebsiteSpec{Replicas: 1, URL: "ftp://files.example.com"},
	}
	_, err := v.ValidateCreate(context.Background(), w)
	if err == nil {
		t.Error("ftp:// URL should be rejected")
	}
}

func TestHidden_RejectsNoScheme(t *testing.T) {
	v := &WebsiteValidator{}
	w := &Website{
		ObjectMeta: metav1.ObjectMeta{Name: "no-scheme", Namespace: "dojo-operators"},
		Spec:       WebsiteSpec{Replicas: 1, URL: "example.com"},
	}
	_, err := v.ValidateCreate(context.Background(), w)
	if err == nil {
		t.Error("URL without scheme should be rejected")
	}
}

func TestHidden_AllowsHttpsUpdate(t *testing.T) {
	v := &WebsiteValidator{}
	old := &Website{
		ObjectMeta: metav1.ObjectMeta{Name: "upd", Namespace: "dojo-operators"},
		Spec:       WebsiteSpec{Replicas: 1, URL: "https://old.example.com"},
	}
	newObj := &Website{
		ObjectMeta: metav1.ObjectMeta{Name: "upd", Namespace: "dojo-operators"},
		Spec:       WebsiteSpec{Replicas: 2, URL: "https://new.example.com"},
	}
	_, err := v.ValidateUpdate(context.Background(), old, newObj)
	if err != nil {
		t.Errorf("valid https update rejected: %v", err)
	}
}

func TestHidden_RejectsHttpUpdate(t *testing.T) {
	v := &WebsiteValidator{}
	old := &Website{
		ObjectMeta: metav1.ObjectMeta{Name: "upd2", Namespace: "dojo-operators"},
		Spec:       WebsiteSpec{Replicas: 1, URL: "https://old.example.com"},
	}
	newObj := &Website{
		ObjectMeta: metav1.ObjectMeta{Name: "upd2", Namespace: "dojo-operators"},
		Spec:       WebsiteSpec{Replicas: 2, URL: "http://insecure.example.com"},
	}
	_, err := v.ValidateUpdate(context.Background(), old, newObj)
	if err == nil {
		t.Error("http URL in update should be rejected")
	}
}
GOEOF

cd "$WORK"
echo "Running go test ./... ..."
echo ""
if go test ./... 2>&1; then
  echo ""
  echo "All tests passed. Submit this flag in the platform:"
  echo ""
  echo "    $FLAG"
else
  fail "tests failed — implement ValidateCreate and ValidateUpdate to reject non-https URLs"
fi
