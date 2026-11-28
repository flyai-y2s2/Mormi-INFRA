resource "ncloud_nat_gateway" "pilot" {
  name      = "mormi-pilot-nat"
  vpc_no    = ncloud_vpc.mormi.id
  subnet_no = ncloud_subnet.pilot["nat"].id
  zone      = var.zone
}

resource "ncloud_route_table" "app" {
  name                  = "mormi-pilot-app-rt"
  vpc_no                = ncloud_vpc.mormi.id
  supported_subnet_type = "PRIVATE"
}

resource "ncloud_route" "app_internet" {
  route_table_no         = ncloud_route_table.app.id
  destination_cidr_block = "0.0.0.0/0"
  target_type            = "NATGW"
  target_no              = ncloud_nat_gateway.pilot.id
  target_name            = ncloud_nat_gateway.pilot.name
}

resource "ncloud_route_table_association" "app" {
  route_table_no = ncloud_route_table.app.id
  subnet_no      = ncloud_subnet.pilot["app"].id

  # Attach the table after its default route is ready.
  depends_on = [ncloud_route.app_internet]
}
