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

run "boots_each_vm_with_its_role_init_script" {
  command = plan

  override_resource {
    target          = ncloud_init_script.app["web"]
    override_during = plan
    values          = { id = "601" }
  }

  override_resource {
    target          = ncloud_init_script.app["ai"]
    override_during = plan
    values          = { id = "602" }
  }

  assert {
    condition = (
      ncloud_server.web.init_script_no == ncloud_init_script.app["web"].id &&
      ncloud_server.ai.init_script_no == ncloud_init_script.app["ai"].id &&
      alltrue([for init in ncloud_init_script.app : init.os_type == "LNX"]) &&
      nonsensitive(alltrue([for init in ncloud_init_script.app : startswith(init.content, "#!/bin/bash\n")]))
    )
    error_message = "Each app VM must boot with its own bash init script."
  }

  assert {
    condition = nonsensitive(alltrue([
      for init in ncloud_init_script.app : alltrue([
        strcontains(init.content, filebase64("${path.module}/scripts/bootstrap.sh")),
        strcontains(init.content, filebase64("${path.module}/../../deploy/agent/mormi-deploy-agent.sh")),
        strcontains(init.content, "systemctl enable --now mormi-deploy-agent.timer"),
      ])
    ]))
    error_message = "Each init script must run the shared bootstrap and install the deploy agent timer."
  }

  assert {
    condition = nonsensitive(
      strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > /etc/mormi-deploy/agent.env", ncloud_init_script.app["web"].content)[0]), "SERVICES=\"backend web\"") &&
      strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > /etc/mormi-deploy/agent.env", ncloud_init_script.app["ai"].content)[0]), "SERVICES=\"ai\"") &&
      strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > /etc/mormi-deploy/agent.env", ncloud_init_script.app["web"].content)[0]), "REGISTRY=mormi-registry.kr.ncr.ntruss.com")
    )
    error_message = "The Web VM agent must watch backend and web, the AI VM agent must watch ai, and both must use NCR."
  }

  assert {
    condition = nonsensitive(
      strcontains(base64decode(regex("echo '([A-Za-z0-9+/=]+)' \\| base64 -d > /etc/mormi-nginx/default.conf", ncloud_init_script.app["web"].content)[0]), "set_real_ip_from 10.42.0.0/24;") &&
      !strcontains(ncloud_init_script.app["ai"].content, "/etc/mormi-nginx")
    )
    error_message = "Only the Web VM gets the Nginx config, trusting client IPs from the LB subnet."
  }

  assert {
    condition = alltrue([
      for required in [
        "timedatectl set-timezone Asia/Seoul",
        "\"max-size\": \"10m\"",
        "\"max-file\": \"5\"",
        "docker-compose-plugin",
        "install -d -m 0755 /opt/mormi/models",
      ] : strcontains(file("${path.module}/scripts/bootstrap.sh"), required)
    ])
    error_message = "The bootstrap script must set the timezone, rotate Docker logs, install Compose, and create the model directory."
  }

  assert {
    condition = (
      !strcontains(file("${path.module}/scripts/bootstrap.sh"), "docker compose up") &&
      !strcontains(file("${path.module}/scripts/bootstrap.sh"), "docker run")
    )
    error_message = "The bootstrap script must not start application containers; the deploy agent does."
  }
}

run "rejects_non_numeric_image_number" {
  command = plan

  variables {
    server_image_number = "ubuntu-22.04"
  }

  expect_failures = [var.server_image_number]
}
