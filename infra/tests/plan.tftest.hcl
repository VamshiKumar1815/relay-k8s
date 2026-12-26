mock_provider "aws" {
  mock_data "aws_ssm_parameter" {
    defaults = { value = "ami-0123456789abcdef0" }
  }
}
variables {
  github_repository = "example@101/relay@202"
}

run "secure_by_default" {
  command = plan
  assert {
    condition = (
      length(aws_vpc_security_group_ingress_rule.web) == 0 &&
      aws_instance.node.metadata_options[0].http_tokens == "required" &&
      aws_instance.node.root_block_device[0].encrypted &&
      aws_s3_bucket_public_access_block.releases.block_public_policy
    )
    error_message = "The node must be private by default with IMDSv2 and encrypted storage."
  }
}

run "explicit_reader" {
  command = plan
  variables {
    viewer_cidr       = "192.0.2.20/32"
    existing_oidc_arn = "arn:aws:iam::123456789012:oidc-provider/token.actions.githubusercontent.com"
  }
  assert {
    condition = (
      length(aws_iam_openid_connect_provider.github) == 0 &&
      aws_vpc_security_group_ingress_rule.web[0].from_port == 80 &&
      aws_vpc_security_group_ingress_rule.web[0].to_port == 80 &&
      aws_vpc_security_group_ingress_rule.web[0].cidr_ipv4 == "192.0.2.20/32" &&
      jsondecode(aws_iam_role.actions.assume_role_policy).Statement[0].Condition.StringEquals["token.actions.githubusercontent.com:sub"] == "repo:example@101/relay@202:ref:refs/heads/main"
    )
    error_message = "Reuse the OIDC provider, restrict the ref and open only HTTP to the given viewer."
  }
}

run "reject_wildcard" {
  command = plan
  variables { github_repository = "example/*" }
  expect_failures = [var.github_repository]
}
