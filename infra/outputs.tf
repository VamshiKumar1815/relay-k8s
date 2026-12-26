output "github_variables" {
  description = "GitHub Actions repository variables. These values are identifiers, not AWS keys."
  value = {
    AWS_REGION     = var.region
    AWS_ROLE_ARN   = aws_iam_role.actions.arn
    INSTANCE_ID    = aws_instance.node.id
    RELEASE_BUCKET = aws_s3_bucket.releases.id
    SSM_DOCUMENT   = aws_ssm_document.deploy.name
  }
}
output "node_private_ip" {
  value = aws_instance.node.private_ip
}
output "demo_url" {
  value = var.viewer_cidr == null ? "Private. Run make tunnel." : "http://${aws_instance.node.public_ip}"
}

output "repository_name" {
  value = replace(var.github_repository, "/@[0-9]+/", "")
}
