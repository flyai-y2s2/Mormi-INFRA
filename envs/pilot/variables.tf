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

variable "db_image_product_code" {
  description = "Cloud DB for PostgreSQL image product code, for example the G3 Rocky image."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.db_image_product_code) != ""
    error_message = "Enter the image product code from ncloud_postgresql_image_products."
  }
}

variable "db_product_code" {
  description = "Cloud DB for PostgreSQL server product code that sets vCPU and memory."
  type        = string
  nullable    = false

  validation {
    condition     = trimspace(var.db_product_code) != ""
    error_message = "Enter the product code from ncloud_postgresql_products."
  }
}

variable "db_engine_version_code" {
  description = "PostgreSQL engine version code, for example 16.14."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^16\\.[0-9]+$", var.db_engine_version_code))
    error_message = "Enter a PostgreSQL 16 engine version code such as 16.14."
  }
}

variable "db_backup_retention_days" {
  description = "Days to keep daily Cloud DB backups."
  type        = number
  default     = 7
  nullable    = false

  validation {
    condition     = var.db_backup_retention_days >= 1 && var.db_backup_retention_days <= 30 && floor(var.db_backup_retention_days) == var.db_backup_retention_days
    error_message = "Enter a whole number of days between 1 and 30."
  }
}

variable "db_backup_time" {
  description = "Daily Cloud DB backup start time in HH:MM."
  type        = string
  default     = "03:00"
  nullable    = false

  validation {
    condition     = can(regex("^([01][0-9]|2[0-3]):[0-5][0-9]$", var.db_backup_time))
    error_message = "Enter the backup time as HH:MM, for example 03:00."
  }
}

variable "model_bucket_name" {
  description = "Globally unique Object Storage bucket name for Ladder model files and their manifest."
  type        = string
  default     = "mormi-pilot-models"
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.model_bucket_name))
    error_message = "Use 3-63 lowercase letters, numbers, and hyphens, starting and ending with a letter or number."
  }
}

variable "ssl_certificate_no" {
  description = "Certificate Manager certificate number for iamsam.kr, shown as Certificate No."
  type        = string
  nullable    = false

  validation {
    condition     = can(regex("^[0-9]+$", var.ssl_certificate_no))
    error_message = "Enter the numeric Certificate No from Certificate Manager."
  }
}

variable "web_health_check_path" {
  description = "Path the ALB checks on the Web/WAS VM through Nginx and Next.js."
  type        = string
  default     = "/api/be/health"
  nullable    = false

  validation {
    condition     = startswith(var.web_health_check_path, "/")
    error_message = "The health check path must start with /."
  }
}

variable "deploy_bucket_name" {
  description = "Globally unique Object Storage bucket name for deploy requests, status, and service env files."
  type        = string
  default     = "mormi-pilot-deploy"
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9][a-z0-9-]{1,61}[a-z0-9]$", var.deploy_bucket_name))
    error_message = "Use 3-63 lowercase letters, numbers, and hyphens, starting and ending with a letter or number."
  }
}

variable "container_registry" {
  description = "NCR endpoint the deploy agent pulls images from."
  type        = string
  default     = "mormi-registry.kr.ncr.ntruss.com"
  nullable    = false

  validation {
    condition     = can(regex("^[a-z0-9.-]+$", var.container_registry))
    error_message = "Enter the registry host name without a scheme or path."
  }
}

variable "deploy_agent_access_key" {
  description = "Access key of the Sub Account the VM deploy agent uses for NCR pull and the deploy bucket."
  type        = string
  sensitive   = true
  nullable    = false

  validation {
    condition     = can(regex("^[A-Za-z0-9_]+$", var.deploy_agent_access_key))
    error_message = "Enter the Sub Account access key."
  }
}

variable "deploy_agent_secret_key" {
  description = "Secret key paired with deploy_agent_access_key."
  type        = string
  sensitive   = true
  nullable    = false

  validation {
    condition     = can(regex("^[A-Za-z0-9_]+$", var.deploy_agent_secret_key))
    error_message = "Enter the Sub Account secret key."
  }
}
