mock_provider "ncloud" {}

variables {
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

run "routes_private_app_egress_through_public_nat" {
  command = plan

  variables {
    vpc_cidr = "10.42.0.0/16"
    zone     = "KR-1"
  }

  # Supply distinct provider-assigned IDs so plan can verify the references.
  override_resource {
    target          = ncloud_subnet.pilot["nat"]
    override_during = plan
    values          = { id = "101" }
  }

  override_resource {
    target          = ncloud_subnet.pilot["app"]
    override_during = plan
    values          = { id = "102" }
  }

  override_resource {
    target          = ncloud_route_table.app
    override_during = plan
    values          = { id = "201" }
  }

  override_resource {
    target          = ncloud_nat_gateway.pilot
    override_during = plan
    values          = { id = "301" }
  }

  assert {
    condition = (
      ncloud_nat_gateway.pilot.subnet_no == ncloud_subnet.pilot["nat"].id &&
      ncloud_nat_gateway.pilot.zone == ncloud_subnet.pilot["nat"].zone
    )
    error_message = "The NAT Gateway must be placed in the public NAT subnet and its zone."
  }

  assert {
    condition = (
      ncloud_route_table.app.supported_subnet_type == "PRIVATE" &&
      ncloud_route_table_association.app.route_table_no == ncloud_route_table.app.id &&
      ncloud_route_table_association.app.subnet_no == ncloud_subnet.pilot["app"].id
    )
    error_message = "The private app subnet must be associated with its dedicated route table."
  }

  assert {
    condition = (
      ncloud_route.app_internet.route_table_no == ncloud_route_table.app.id &&
      ncloud_route.app_internet.destination_cidr_block == "0.0.0.0/0" &&
      ncloud_route.app_internet.target_type == "NATGW" &&
      ncloud_route.app_internet.target_no == ncloud_nat_gateway.pilot.id &&
      ncloud_route.app_internet.target_name == ncloud_nat_gateway.pilot.name
    )
    error_message = "The app route table must use the pilot NAT Gateway as its default IPv4 route."
  }
}
