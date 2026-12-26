data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_vpc" "demo" {
  cidr_block           = "10.70.0.0/16"
  enable_dns_hostnames = true
  enable_dns_support   = true
  tags                 = { Name = var.name }
}

resource "aws_internet_gateway" "public" {
  vpc_id = aws_vpc.demo.id
}

resource "aws_subnet" "node" {
  vpc_id     = aws_vpc.demo.id
  cidr_block = "10.70.1.0/24"
  tags       = { Name = var.name }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.demo.id
  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.public.id
  }
}

resource "aws_route_table_association" "node" {
  subnet_id      = aws_subnet.node.id
  route_table_id = aws_route_table.public.id
}

resource "aws_security_group" "node" {
  name_prefix = "${var.name}-"
  description = "Relay single node. Management uses outbound Systems Manager."
  vpc_id      = aws_vpc.demo.id
}

resource "aws_vpc_security_group_egress_rule" "outbound" {
  security_group_id = aws_security_group.node.id
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"
}

resource "aws_vpc_security_group_ingress_rule" "web" {
  count             = var.viewer_cidr == null ? 0 : 1
  description       = "Optional read-only demonstration over HTTP"
  security_group_id = aws_security_group.node.id
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = var.viewer_cidr
}

resource "aws_instance" "node" {
  ami                         = data.aws_ssm_parameter.al2023.value
  instance_type               = var.instance_type
  associate_public_ip_address = true
  subnet_id                   = aws_subnet.node.id
  vpc_security_group_ids      = [aws_security_group.node.id]
  iam_instance_profile        = aws_iam_instance_profile.node.name
  user_data                   = templatefile("${path.module}/bootstrap.sh.tftpl", { version = var.k3s_version })
  user_data_replace_on_change = true

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  credit_specification {
    cpu_credits = "standard"
  }
  root_block_device {
    volume_size           = 30
    volume_type           = "gp3"
    encrypted             = true
    delete_on_termination = true
  }
  # A refresh of the public AMI parameter must not destroy the node's local database.
  lifecycle {
    ignore_changes = [ami]
  }
  depends_on = [
    aws_route_table_association.node, aws_vpc_security_group_egress_rule.outbound,
    aws_iam_role_policy_attachment.ssm, aws_iam_role_policy.read_release
  ]
  tags = { Name = var.name }
}
