variable "vpc_cidr" {
  description = "Private IPv4 /16 network allocated to the Mormi pilot VPC."
  type        = string
  nullable    = false

  validation {
    condition = try(
      can(cidrnetmask(var.vpc_cidr)) &&
      tonumber(split("/", var.vpc_cidr)[1]) == 16 &&
      cidrhost(var.vpc_cidr, 0) == split("/", var.vpc_cidr)[0] &&
      can(regex("^(10\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.|192\\.168\\.)", var.vpc_cidr)),
      false,
    )
    error_message = "Enter a private IPv4 /16 network CIDR with its host bits set to zero."
  }
}

variable "zone" {
  description = "NCP Korea availability zone for all pilot subnets."
  type        = string
  nullable    = false
}

variable "web_port" {
  description = "Nginx port on the Web/WAS VM that receives traffic from the ALB."
  type        = number
  default     = 80
  nullable    = false

  validation {
    condition     = var.web_port >= 1 && var.web_port <= 65535 && floor(var.web_port) == var.web_port
    error_message = "Enter a TCP port between 1 and 65535."
  }
}

variable "ai_port" {
  description = "FastAPI port on the AI VM that receives traffic from the Web/WAS VM."
  type        = number
  default     = 8000
  nullable    = false

  validation {
    condition     = var.ai_port >= 1 && var.ai_port <= 65535 && floor(var.ai_port) == var.ai_port
    error_message = "Enter a TCP port between 1 and 65535."
  }
}

variable "admin_cidrs" {
  description = "Public IPv4 CIDRs allowed to SSH into the bastion. Leave empty to block SSH."
  type        = list(string)
  default     = []
  nullable    = false

  validation {
    condition = alltrue([
      for cidr in var.admin_cidrs :
      can(cidrnetmask(cidr)) && cidrhost(cidr, 0) == split("/", cidr)[0]
    ])
    error_message = "Enter IPv4 CIDRs with host bits set to zero, for example 203.0.113.10/32."
  }
}

variable "server_image_number" {
  description = "NCP KVM server image number for the pilot VMs."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]+$", var.server_image_number))
    error_message = "Enter the numeric server image number from the NCP image list."
  }
}

variable "web_server_spec_code" {
  description = "NCP server spec code for the Web/WAS VM, for example s2-g3."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.web_server_spec_code) != ""
    error_message = "Enter the server spec code from the NCP spec list."
  }
}

variable "ai_server_spec_code" {
  description = "NCP server spec code for the AI VM, for example c2-g3."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.ai_server_spec_code) != ""
    error_message = "Enter the server spec code from the NCP spec list."
  }
}
