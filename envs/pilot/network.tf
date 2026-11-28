locals {
  subnets = {
    lb         = { index = 0, type = "PUBLIC", usage = "LOADB" }
    nat        = { index = 1, type = "PUBLIC", usage = "NATGW" }
    app        = { index = 2, type = "PRIVATE", usage = "GEN" }
    db         = { index = 3, type = "PRIVATE", usage = "GEN" }
    management = { index = 4, type = "PUBLIC", usage = "GEN" }
  }
}

resource "ncloud_vpc" "mormi" {
  name            = "mormi-pilot-vpc"
  ipv4_cidr_block = var.vpc_cidr
}

resource "ncloud_subnet" "pilot" {
  for_each = local.subnets

  name           = "mormi-pilot-${each.key}-subnet"
  vpc_no         = ncloud_vpc.mormi.id
  subnet         = cidrsubnet(var.vpc_cidr, 8, each.value.index)
  zone           = var.zone
  network_acl_no = ncloud_vpc.mormi.default_network_acl_no
  subnet_type    = each.value.type
  usage_type     = each.value.usage
}
