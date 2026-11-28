mock_provider "ncloud" {}

variables {
  vpc_cidr               = "10.42.0.0/16"
  zone                   = "KR-1"
  server_image_number    = "12345678"
  web_server_spec_code   = "c2-g3"
  ai_server_spec_code    = "c2-g3"
  db_image_product_code  = "SW.VPGSL.OS.LNX64.ROCKY.08.PGSQL.B050.G003"
  db_product_code        = "SVR.VPGSL.DBSVR.AMD.HICPU.C002.M004.NET.SSD.B050.G003"
  db_engine_version_code = "16.14"
  ssl_certificate_no     = "72761"
}

run "places_web_vm_privately_behind_web_acg" {
  command = plan

  # Supply distinct provider-assigned IDs so plan can verify the references.
  override_resource {
    target          = ncloud_subnet.pilot["app"]
    override_during = plan
    values          = { id = "102" }
  }

  override_resource {
    target          = ncloud_access_control_group.web
    override_during = plan
    values          = { id = "401" }
  }

  override_resource {
    target          = ncloud_network_interface.web
    override_during = plan
    values          = { id = "501" }
  }

  assert {
    condition = (
      ncloud_network_interface.web.subnet_no == ncloud_subnet.pilot["app"].id &&
      toset(ncloud_network_interface.web.access_control_groups) == toset([ncloud_access_control_group.web.id])
    )
    error_message = "The Web/WAS NIC must sit in the private app subnet with only the Web ACG."
  }

  assert {
    condition = (
      ncloud_server.web.subnet_no == ncloud_subnet.pilot["app"].id &&
      ncloud_server.web.zone == var.zone &&
      ncloud_server.web.login_key_name == ncloud_login_key.pilot.key_name &&
      [for nic in ncloud_server.web.network_interface : [nic.network_interface_no, nic.order]] == [["501", 0]]
    )
    error_message = "The Web/WAS VM must boot in the app subnet with the Web/WAS NIC as its primary interface."
  }
}

run "places_ai_vm_privately_behind_ai_acg" {
  command = plan

  # Supply distinct provider-assigned IDs so plan can verify the references.
  override_resource {
    target          = ncloud_subnet.pilot["app"]
    override_during = plan
    values          = { id = "102" }
  }

  override_resource {
    target          = ncloud_access_control_group.ai
    override_during = plan
    values          = { id = "402" }
  }

  override_resource {
    target          = ncloud_network_interface.ai
    override_during = plan
    values          = { id = "502" }
  }

  assert {
    condition = (
      ncloud_network_interface.ai.subnet_no == ncloud_subnet.pilot["app"].id &&
      toset(ncloud_network_interface.ai.access_control_groups) == toset([ncloud_access_control_group.ai.id])
    )
    error_message = "The AI NIC must sit in the private app subnet with only the AI ACG."
  }

  assert {
    condition = (
      ncloud_server.ai.subnet_no == ncloud_subnet.pilot["app"].id &&
      ncloud_server.ai.zone == var.zone &&
      ncloud_server.ai.server_spec_code == var.ai_server_spec_code &&
      ncloud_server.ai.login_key_name == ncloud_login_key.pilot.key_name &&
      [for nic in ncloud_server.ai.network_interface : [nic.network_interface_no, nic.order]] == [["502", 0]]
    )
    error_message = "The AI VM must boot in the app subnet with the AI NIC as its primary interface."
  }
}

run "boots_app_vms_with_shared_bootstrap" {
  command = plan

  override_resource {
    target          = ncloud_init_script.bootstrap
    override_during = plan
    values          = { id = "601" }
  }

  assert {
    condition = (
      ncloud_init_script.bootstrap.os_type == "LNX" &&
      startswith(ncloud_init_script.bootstrap.content, "#!/bin/bash\n") &&
      ncloud_server.web.init_script_no == ncloud_init_script.bootstrap.id &&
      ncloud_server.ai.init_script_no == ncloud_init_script.bootstrap.id
    )
    error_message = "Both app VMs must boot with the shared bash bootstrap script."
  }

  assert {
    condition = alltrue([
      for required in [
        "timedatectl set-timezone Asia/Seoul",
        "\"max-size\": \"10m\"",
        "\"max-file\": \"5\"",
        "docker-compose-plugin",
        "install -d -m 0755 /opt/mormi/models",
      ] : strcontains(ncloud_init_script.bootstrap.content, required)
    ])
    error_message = "The bootstrap script must set the timezone, rotate Docker logs, install Compose, and create the model directory."
  }

  assert {
    condition     = !strcontains(ncloud_init_script.bootstrap.content, "docker compose up") && !strcontains(ncloud_init_script.bootstrap.content, "docker run")
    error_message = "The bootstrap script must not start application containers."
  }
}

run "rejects_non_numeric_image_number" {
  command = plan

  variables {
    server_image_number = "ubuntu-22.04"
  }

  expect_failures = [var.server_image_number]
}
