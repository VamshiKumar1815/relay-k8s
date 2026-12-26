# Deploy to one AWS VPS

This is an optional, billable lab. The GitHub Pages demo runs independently. Provisioning creates an EC2 instance with a 30 GiB encrypted root disk and public IPv4 address, a VPC, a private S3 release bucket and IAM resources. EC2 runtime, storage, IPv4, requests and data transfer can incur charges. Review pricing for your account and region, set a budget alert and check the Terraform plan before applying it. A budget alert does not cap spending.

## Prerequisites

Use an AWS sandbox account with permission to manage the resources in [infra](../infra), an authenticated AWS CLI and Session Manager plugin, Terraform 1.13.5, GitHub CLI with repository administration access, Git, jq and Make. Protect `main` before enabling deployments. Any workflow allowed to deliver bundles from that branch can install code on the node.

## 1. Review the repository identity

Run these commands from the repository root. Terraform state is local. Keep it private, backed up and outside version control.

```bash
aws sts get-caller-identity
gh auth status
gh api 'repos/{owner}/{repo}' --jq '"\(.owner.login)@\(.owner.id)/\(.name)@\(.id)"'
aws iam list-open-id-connect-providers --query 'OpenIDConnectProviderList[].Arn'
cp infra/example.tfvars infra/terraform.tfvars
```

Set `github_repository` in `infra/terraform.tfvars` to the exact repository segment printed above for a new GitHub.com repository. Check the [GitHub OIDC subject format](https://docs.github.com/en/actions/reference/security/oidc#immutable-subject-claims) if an older repository uses `OWNER/REPO`. The role trusts only the selected repository's `refs/heads/main` subject and the AWS STS audience. An Actions environment changes that subject. This workflow uses the branch form.

If an OIDC provider ending in `oidc-provider/token.actions.githubusercontent.com` already exists, set `existing_oidc_arn` to its ARN. Otherwise Terraform creates one. Do not remove a shared OIDC provider during teardown.

The defaults select `ap-south-1` and `t3.medium`. A single server has finite capacity. If resource requests stay pending, inspect events before changing the instance type. Leave `viewer_cidr` unset for private access. The optional IPv4 CIDR enables plain HTTP on port 80 for sample data only. Use the tunnel for private work or configure a domain and TLS before exposing real data.

## 2. Provision

```bash
make tf-check
terraform -chdir=infra plan -out=relay.tfplan
terraform -chdir=infra apply relay.tfplan
terraform -chdir=infra output
```

Amazon Linux installs the pinned K3s server during cloud-init. The node uses outbound Systems Manager connectivity. The security group does not open SSH, the Kubernetes API, PostgreSQL, Grafana or Prometheus. Wait for the instance to appear as online in Systems Manager. Confirm that `make session` works and run the following commands inside that session.

```bash
sudo cloud-init status --wait
sudo test -f /var/lib/relay-ready && echo ready
sudo k3s kubectl get nodes
sudo k3s kubectl get pods -n kube-system
exit
```

If startup fails, inspect `sudo tail -n 100 /var/log/cloud-init-output.log` and `sudo journalctl -u k3s -n 80`.

## 3. Enable delivery

Run from the local clone after the node is ready.

```bash
make connect-ci
gh workflow run delivery.yml --ref main -f exercise_hpa=false
gh run list --workflow delivery.yml --limit 3
```

`make connect-ci` checks the active repository, reads Terraform outputs and sets `AWS_REGION`, `AWS_ROLE_ARN`, `INSTANCE_ID`, `SSM_DOCUMENT`, `RELEASE_BUCKET` and `DEPLOY_ENABLED`. Subsequent pushes to `main` can deploy. A pull request can run verification only.

The pipeline runs tests and builds two images. It tests the tagged bundle in a disposable k3d cluster before uploading it to S3. The AWS job assumes a short-lived role through OIDC and invokes a fixed Systems Manager document on the target instance. The document checks the archive digest, imports the images into K3s containerd, applies the manifests, waits for rollouts and checks the routed application. A successful release records the commit and rollout duration in PostgreSQL.

## 4. Verify the deployment

```bash
make tunnel
# Use a second terminal
curl -fsS 'http://127.0.0.1:9081/api/overview?live_only=true' | jq '.deployments[0]'
```

Open [the private dashboard](http://127.0.0.1:9081) and turn off **Include samples**. Compare the revision to the deployed commit. The browser uses a local Systems Manager tunnel to the node's private address. The port closes when the session ends.

Inspect the VPS through `make session`.

```bash
sudo k3s kubectl -n relay get deployment,sts,hpa,pvc
sudo k3s kubectl -n relay top pods
sudo k3s kubectl -n relay describe hpa api
sudo bash /opt/relay/scripts/scale.sh
sudo cat /opt/relay/evidence/hpa.csv
```

For Grafana, run `sudo k3s kubectl -n relay port-forward svc/grafana 3000:3000` in the VPS session. In another local terminal, forward the private port with Systems Manager.

```bash
vars=$(terraform -chdir=infra output -json github_variables)
aws ssm start-session --region "$(jq -r .AWS_REGION <<< "$vars")" \
  --target "$(jq -r .INSTANCE_ID <<< "$vars")" \
  --document-name AWS-StartPortForwardingSession \
  --parameters 'portNumber=3000,localPortNumber=3000'
```

Use the `admin` account. Retrieve its password privately inside a separate VPS session with `sudo k3s kubectl -n relay get secret credentials -o jsonpath='{.data.grafana}' | base64 -d`. Never paste the password into an issue or screenshot.

## 5. Recover and tear down

On failed workload or ingress checks the installer attempts to restore the previous API and web image pair if one exists. This depends on the images still being available on the node. It does not roll back database changes, monitoring manifests or infrastructure. For a known-good release, revert the offending commit through review and redeploy from `main`. Back up data before schema or node changes.

A node replacement, including a change to the bootstrap script or K3s version, can erase local PostgreSQL and Prometheus volumes. The S3 bucket holds temporary image bundles, expires them after seven days and is emptied on destruction. Keep application backups separately.

When the lab is finished, disable deployment first. Wait for any in-flight workflow and SSM command to finish. Inspect the destroy plan, confirm it targets only this lab and then approve the destruction interactively.

```bash
gh variable set DEPLOY_ENABLED --body false
terraform -chdir=infra plan -destroy
terraform -chdir=infra destroy
```

Confirm the instance, volume and release bucket were removed in the selected AWS region. The static demo remains available independently.

[OIDC on AWS](https://docs.github.com/en/actions/how-tos/secure-your-work/security-harden-deployments/oidc-in-aws) · [Session Manager forwarding](https://docs.aws.amazon.com/systems-manager/latest/userguide/session-manager-working-with-sessions-start.html) · [K3s image imports](https://docs.k3s.io/add-ons/import-images)
