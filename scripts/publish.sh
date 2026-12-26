#!/usr/bin/env bash
# Called by the protected main-branch Actions job after OIDC login.
set -euo pipefail
: "${SSM_DOCUMENT:?}" "${INSTANCE_ID:?}" "${RELEASE_BUCKET:?}" "${RELEASE:?}"
[[ "$RELEASE" =~ ^[0-9a-f]{40}-[0-9]+-[0-9]+$ ]] || exit 2
sha=$(sha256sum bundle.tgz | cut -d' ' -f1)
aws s3 cp bundle.tgz "s3://$RELEASE_BUCKET/releases/$RELEASE.tgz" --only-show-errors
id=$(aws ssm send-command --document-name "$SSM_DOCUMENT" --instance-ids "$INSTANCE_ID" \
  --parameters "Release=$RELEASE,Digest=$sha" --query Command.CommandId --output text)
echo "SSM command $id"
for _ in {1..128}; do
  result=$(aws ssm get-command-invocation --command-id "$id" --instance-id "$INSTANCE_ID" --output json 2>ssm-error.log) || {
    if grep -q InvocationDoesNotExist ssm-error.log; then sleep 10; continue; fi
    cat ssm-error.log >&2
    exit 1
  }
  status=$(jq -r .Status <<< "$result")
  case "$status" in
    Pending|InProgress|Delayed|Cancelling) sleep 10 ;;
    *)
      jq -r '.StandardOutputContent,.StandardErrorContent,.Status' <<< "$result"
      [[ "$status" == Success ]] && exit 0
      exit 1 ;;
  esac
done
echo "Timed out waiting for command $id. Check SSM before retrying." >&2
exit 1
