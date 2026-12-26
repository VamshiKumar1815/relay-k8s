# The release bucket contains disposable application bundles, never Terraform state or database data.
resource "aws_s3_bucket" "releases" {
  bucket_prefix = "${var.name}-"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "releases" {
  bucket                  = aws_s3_bucket.releases.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_lifecycle_configuration" "releases" {
  bucket = aws_s3_bucket.releases.id
  rule {
    id     = "expire-release-bundles"
    status = "Enabled"
    filter { prefix = "releases/" }
    expiration { days = 7 }
    abort_incomplete_multipart_upload { days_after_initiation = 1 }
  }
}

resource "aws_iam_role" "node" {
  name_prefix = "${var.name}-node-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow", Action = "sts:AssumeRole"
      Principal = { Service = "ec2.amazonaws.com" }
    }]
  })
}

resource "aws_iam_instance_profile" "node" {
  name_prefix = "${var.name}-"
  role        = aws_iam_role.node.name
}

resource "aws_iam_role_policy_attachment" "ssm" {
  role       = aws_iam_role.node.name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_role_policy" "read_release" {
  role = aws_iam_role.node.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "s3:GetObject"
      Resource = "${aws_s3_bucket.releases.arn}/releases/*"
    }]
  })
}

resource "aws_ssm_document" "deploy" {
  name            = "${var.name}-release"
  document_type   = "Command"
  document_format = "JSON"
  content = jsonencode({
    schemaVersion = "2.2"
    description   = "Verify and deploy a Relay release on one K3s node"
    parameters = {
      Release = { type = "String", allowedPattern = "^[a-f0-9]{40}-[0-9]+-[0-9]+$" }
      Digest  = { type = "String", allowedPattern = "^[a-f0-9]{64}$" }
    }
    mainSteps = [{
      action = "aws:runShellScript", name = "deploy"
      inputs = {
        timeoutSeconds = "1200"
        runCommand = [
          templatefile("${path.module}/release.sh.tftpl", {
            bucket = aws_s3_bucket.releases.id, region = var.region
          })
        ]
      }
    }]
  })
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = var.existing_oidc_arn == null ? 1 : 0
  url            = "https://token.actions.githubusercontent.com"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "actions" {
  name_prefix = "${var.name}-actions-"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect = "Allow", Action = "sts:AssumeRoleWithWebIdentity"
      Principal = {
        Federated = var.existing_oidc_arn != null ? var.existing_oidc_arn : aws_iam_openid_connect_provider.github[0].arn
      }
      Condition = {
        StringEquals = {
          "token.actions.githubusercontent.com:aud" = "sts.amazonaws.com"
          "token.actions.githubusercontent.com:sub" = "repo:${var.github_repository}:ref:refs/heads/main"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "actions" {
  role = aws_iam_role.actions.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow", Action = ["s3:PutObject", "s3:AbortMultipartUpload"]
        Resource = "${aws_s3_bucket.releases.arn}/releases/*"
      },
      {
        Effect   = "Allow", Action = "ssm:SendCommand"
        Resource = [aws_ssm_document.deploy.arn, aws_instance.node.arn]
      },
      {
        Effect = "Allow", Action = "ssm:GetCommandInvocation", Resource = "*"
      }
    ]
  })
}
