mock_provider "ncloud" {}

variables {
  vpc_cidr                = "10.42.0.0/16"
  zone                    = "KR-1"
  server_image_number     = "12345678"
  web_server_spec_code    = "c2-g3"
  ai_server_spec_code     = "c2-g3"
  db_image_product_code   = "SW.VPGSL.OS.LNX64.ROCKY.08.PGSQL.B050.G003"
  db_product_code         = "SVR.VPGSL.DBSVR.AMD.HICPU.C002.M004.NET.SSD.B050.G003"
  db_engine_version_code  = "16.14"
  ssl_certificate_no      = "72761"
  deploy_agent_access_key = "testaccesskey"
  deploy_agent_secret_key = "testsecretkey"
}

run "limits_vm_ingress_to_designed_paths" {
  command = plan

  variables {
    admin_cidrs = ["203.0.113.10/32"]
  }

  # Supply distinct provider-assigned IDs so plan can verify the references.
  override_resource {
    target          = ncloud_access_control_group.web
    override_during = plan
    values          = { id = "401" }
  }

  override_resource {
    target          = ncloud_access_control_group.ai
    override_during = plan
    values          = { id = "402" }
  }

  override_resource {
    target          = ncloud_access_control_group.bastion
    override_during = plan
    values          = { id = "403" }
  }

  assert {
    condition = toset([
      for rule in ncloud_access_control_group_rule.web.inbound :
      "${rule.protocol} ${coalesce(rule.ip_block, rule.source_access_control_group_no)} ${rule.port_range}"
      ]) == toset([
      "TCP 10.42.0.0/24 80",
      "TCP 403 22",
    ])
    error_message = "Web/WAS must accept only port 80 from the LB subnet and SSH from the bastion ACG."
  }

  assert {
    condition = toset([
      for rule in ncloud_access_control_group_rule.ai.inbound :
      "${rule.protocol} ${coalesce(rule.ip_block, rule.source_access_control_group_no)} ${rule.port_range}"
      ]) == toset([
      "TCP 401 8000",
      "TCP 403 22",
    ])
    error_message = "AI must accept only port 8000 from the Web/WAS ACG and SSH from the bastion ACG."
  }

  assert {
    condition = toset([
      for rule in ncloud_access_control_group_rule.bastion.inbound :
      "${rule.protocol} ${rule.ip_block} ${rule.port_range}"
    ]) == toset(["TCP 203.0.113.10/32 22"])
    error_message = "The bastion must accept SSH only from the admin CIDRs."
  }
}

run "blocks_bastion_ssh_by_default" {
  command = plan

  assert {
    condition     = try(length(ncloud_access_control_group_rule.bastion.inbound), 0) == 0
    error_message = "The bastion must have no inbound rule when admin_cidrs is empty."
  }
}

run "rejects_admin_host_address_with_wrong_mask" {
  command = plan

  variables {
    admin_cidrs = ["203.0.113.10/24"]
  }

  expect_failures = [var.admin_cidrs]
}
