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
