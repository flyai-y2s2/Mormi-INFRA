resource "ncloud_login_key" "pilot" {
  key_name = "mormi-pilot-key"
}

resource "ncloud_init_script" "bootstrap" {
  name    = "mormi-pilot-bootstrap"
  os_type = "LNX"
  content = file("${path.module}/scripts/bootstrap.sh")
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
  init_script_no      = ncloud_init_script.bootstrap.id

  network_interface {
    network_interface_no = ncloud_network_interface.web.id
    order                = 0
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
  init_script_no      = ncloud_init_script.bootstrap.id

  network_interface {
    network_interface_no = ncloud_network_interface.ai.id
    order                = 0
  }
}
