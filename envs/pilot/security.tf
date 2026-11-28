locals {
  # A rule resource replaces the whole rule set, so egress is declared explicitly.
  egress_all = [
    { protocol = "TCP", port_range = "1-65535" },
    { protocol = "UDP", port_range = "1-65535" },
    { protocol = "ICMP", port_range = null },
  ]
}

resource "ncloud_access_control_group" "web" {
  name        = "mormi-pilot-web-acg"
  description = "Web/WAS VM: Nginx, Next.js, Spring Boot"
  vpc_no      = ncloud_vpc.mormi.id
}

resource "ncloud_access_control_group" "ai" {
  name        = "mormi-pilot-ai-acg"
  description = "AI VM: FastAPI"
  vpc_no      = ncloud_vpc.mormi.id
}

resource "ncloud_access_control_group" "bastion" {
  name        = "mormi-pilot-bastion-acg"
  description = "Temporary SSH bastion"
  vpc_no      = ncloud_vpc.mormi.id
}

resource "ncloud_access_control_group_rule" "web" {
  access_control_group_no = ncloud_access_control_group.web.id

  inbound {
    protocol    = "TCP"
    ip_block    = ncloud_subnet.pilot["lb"].subnet
    port_range  = tostring(var.web_port)
    description = "ALB to Nginx"
  }

  inbound {
    protocol                       = "TCP"
    source_access_control_group_no = ncloud_access_control_group.bastion.id
    port_range                     = "22"
    description                    = "SSH from bastion"
  }

  dynamic "outbound" {
    for_each = local.egress_all
    content {
      protocol    = outbound.value.protocol
      ip_block    = "0.0.0.0/0"
      port_range  = outbound.value.port_range
      description = "Allow all egress"
    }
  }
}

resource "ncloud_access_control_group_rule" "ai" {
  access_control_group_no = ncloud_access_control_group.ai.id

  inbound {
    protocol                       = "TCP"
    source_access_control_group_no = ncloud_access_control_group.web.id
    port_range                     = tostring(var.ai_port)
    description                    = "Web/WAS to FastAPI"
  }

  inbound {
    protocol                       = "TCP"
    source_access_control_group_no = ncloud_access_control_group.bastion.id
    port_range                     = "22"
    description                    = "SSH from bastion"
  }

  dynamic "outbound" {
    for_each = local.egress_all
    content {
      protocol    = outbound.value.protocol
      ip_block    = "0.0.0.0/0"
      port_range  = outbound.value.port_range
      description = "Allow all egress"
    }
  }
}

resource "ncloud_access_control_group_rule" "bastion" {
  access_control_group_no = ncloud_access_control_group.bastion.id

  dynamic "inbound" {
    for_each = toset(var.admin_cidrs)
    content {
      protocol    = "TCP"
      ip_block    = inbound.value
      port_range  = "22"
      description = "SSH from admin"
    }
  }

  dynamic "outbound" {
    for_each = local.egress_all
    content {
      protocol    = outbound.value.protocol
      ip_block    = "0.0.0.0/0"
      port_range  = outbound.value.port_range
      description = "Allow all egress"
    }
  }
}
