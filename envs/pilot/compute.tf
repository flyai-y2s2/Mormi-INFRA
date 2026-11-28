resource "ncloud_login_key" "pilot" {
  key_name = "mormi-pilot-key"
}

locals {
  deploy_dir = "${path.module}/../../deploy"

  # Services the deploy agent watches on each VM, plus the Web VM's Nginx config.
  vm_roles = {
    web = {
      services   = "backend web"
      nginx_conf = replace(file("${local.deploy_dir}/web/nginx.conf"), "10.42.0.0/24", ncloud_subnet.pilot["lb"].subnet)
    }
    ai = {
      services   = "ai"
      nginx_conf = ""
    }
  }
}

resource "ncloud_init_script" "app" {
  for_each = local.vm_roles

  name    = "mormi-pilot-${each.key}-init"
  os_type = "LNX"
  content = templatefile("${path.module}/scripts/init.sh.tftpl", {
    role          = each.key
    bootstrap     = filebase64("${path.module}/scripts/bootstrap.sh")
    agent         = filebase64("${local.deploy_dir}/agent/mormi-deploy-agent.sh")
    agent_service = filebase64("${local.deploy_dir}/agent/mormi-deploy-agent.service")
    agent_timer   = filebase64("${local.deploy_dir}/agent/mormi-deploy-agent.timer")
    nginx_conf    = each.value.nginx_conf == "" ? "" : base64encode(each.value.nginx_conf)
    agent_env = base64encode(join("\n", [
      "NCP_ACCESS_KEY=${var.deploy_agent_access_key}",
      "NCP_SECRET_KEY=${var.deploy_agent_secret_key}",
      "DEPLOY_BUCKET=${ncloud_objectstorage_bucket.deploy.bucket_name}",
      "REGISTRY=${var.container_registry}",
      "SERVICES=\"${each.value.services}\"",
      "",
    ]))
  })
}

resource "ncloud_network_interface" "web" {
  name                  = "mormi-pilot-web-nic"
  subnet_no             = ncloud_subnet.pilot["app"].id
  access_control_groups = [ncloud_access_control_group.web.id]
}

resource "ncloud_server" "web" {
  name                = "mormi-pilot-web"
  subnet_no           = ncloud_subnet.pilot["app"].id
  zone                = var.zone
  server_image_number = var.server_image_number
  server_spec_code    = var.web_server_spec_code
  login_key_name      = ncloud_login_key.pilot.key_name
  init_script_no      = ncloud_init_script.app["web"].id

  network_interface {
    network_interface_no = ncloud_network_interface.web.id
    order                = 0
  }

  # The init script runs only at creation; changing it must not replace a running VM.
  lifecycle {
    ignore_changes = [init_script_no]
  }
}

resource "ncloud_network_interface" "ai" {
  name                  = "mormi-pilot-ai-nic"
  subnet_no             = ncloud_subnet.pilot["app"].id
  access_control_groups = [ncloud_access_control_group.ai.id]
}

resource "ncloud_server" "ai" {
  name                = "mormi-pilot-ai"
  subnet_no           = ncloud_subnet.pilot["app"].id
  zone                = var.zone
  server_image_number = var.server_image_number
  server_spec_code    = var.ai_server_spec_code
  login_key_name      = ncloud_login_key.pilot.key_name
  init_script_no      = ncloud_init_script.app["ai"].id

  network_interface {
    network_interface_no = ncloud_network_interface.ai.id
    order                = 0
  }

  # The init script runs only at creation; changing it must not replace a running VM.
  lifecycle {
    ignore_changes = [init_script_no]
  }
}
