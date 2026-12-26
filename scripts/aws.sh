#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
outputs=$(terraform -chdir=infra output -json github_variables)
region=$(jq -er .AWS_REGION <<< "$outputs")
id=$(jq -er .INSTANCE_ID <<< "$outputs")
export AWS_DEFAULT_REGION=$region AWS_REGION=$region
case "${1:-}" in
  configure)
    repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
    expected=$(terraform -chdir=infra output -raw repository_name)
    [[ "$repo" == "$expected" ]] || { echo "Selected GitHub repo differs from the Terraform trust policy."; exit 1; }
    status=$(aws ssm describe-instance-information --filters "Key=InstanceIds,Values=$id" \
      --query 'InstanceInformationList[0].PingStatus' --output text)
    [[ "$status" == Online ]] || { echo "Wait for SSM to come online, then rerun make connect-ci."; exit 1; }
    while IFS=$'\t' read -r key value; do
      gh variable set "$key" --repo "$repo" --body "$value"
    done < <(jq -r 'to_entries[] | [.key, .value] | @tsv' <<< "$outputs")
    gh variable set DEPLOY_ENABLED --repo "$repo" --body true
    echo "Delivery enabled for main. Run the Relay delivery workflow to deploy."
    ;;
  session)
    aws ssm start-session --target "$id" ;;
  tunnel)
    ip=$(terraform -chdir=infra output -raw node_private_ip)
    echo 'Keep this terminal open. Visit http://127.0.0.1:9081'
    aws ssm start-session --target "$id" --document-name AWS-StartPortForwardingSessionToRemoteHost \
      --parameters "host=$ip,portNumber=80,localPortNumber=9081"
    ;;
  *)
    echo "Usage: bash scripts/aws.sh configure|session|tunnel" >&2
    exit 2 ;;
esac
