variable "region" {
  type        = string
  description = "AWS region for the entire demo."
  default     = "ap-south-1"
}

variable "name" {
  type        = string
  default     = "relay-demo"
  description = "Short, account-unique prefix for this stack."
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{2,22}$", var.name))
    error_message = "Use 3 to 23 lowercase letters, digits or hyphens."
  }
}

variable "github_repository" {
  type        = string
  description = "Exact GitHub OIDC subject repository segment, either owner/repo or owner@ownerID/repo@repoID."
  validation {
    condition     = can(regex("^[a-zA-Z0-9-]+(@[0-9]+)?/[a-zA-Z0-9_.-]+(@[0-9]+)?$", var.github_repository))
    error_message = "Enter an exact repository identifier with no wildcards."
  }
}

variable "existing_oidc_arn" {
  type        = string
  description = "Existing GitHub Actions IAM OIDC provider ARN. Leave null to create it once per AWS account."
  default     = null
}

variable "instance_type" {
  type        = string
  default     = "t3.medium"
  description = "Single x86_64 VPS. Standard CPU credits avoid unlimited-mode surcharges."
  validation {
    condition     = contains(["t3.medium", "t3.large", "t3.xlarge"], var.instance_type)
    error_message = "Choose t3.medium, t3.large or t3.xlarge."
  }
}

variable "viewer_cidr" {
  type        = string
  default     = null
  description = "Optional IPv4 range for plain HTTP to the sample dashboard. Null keeps all inbound ports closed."
  validation {
    condition     = var.viewer_cidr == null || can(cidrnetmask(var.viewer_cidr))
    error_message = "Use a valid IPv4 CIDR such as 192.0.2.10/32 or null."
  }
}

variable "k3s_version" {
  type        = string
  default     = "v1.37.4+k3s1"
  description = "Pinned K3s release for the single server."
  validation {
    condition     = can(regex("^v1\\.[0-9]+\\.[0-9]+\\+k3s[0-9]+$", var.k3s_version))
    error_message = "Use a K3s release tag, e.g. v1.37.4+k3s1."
  }
}
