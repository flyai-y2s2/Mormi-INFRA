locals {
  # Cloud DB for PostgreSQL listens on 5432 unless a 10000-20000 port is set.
  db_port = 5432

  # Each service owns its own database through its own user.
  db_services = {
    be = "mormi_be"
    ai = "mormi_ai"
  }
}

# Allowed specials exclude ` & + \ " ' / and space, which Cloud DB rejects.
resource "random_password" "db" {
  for_each = toset(["admin", "be", "ai"])

  length           = 20
  min_lower        = 1
  min_upper        = 1
  min_numeric      = 1
  min_special      = 1
  override_special = "!#$%*-_=?@^"
}

resource "ncloud_postgresql" "pilot" {
  service_name       = "mormi-pilot-db"
  server_name_prefix = "mormi-pilot-db"
  vpc_no             = ncloud_vpc.mormi.id
  subnet_no          = ncloud_subnet.pilot["db"].id

  image_product_code  = var.db_image_product_code
  product_code        = var.db_product_code
  engine_version_code = var.db_engine_version_code

  user_name     = "mormi_admin"
  user_password = random_password.db["admin"].result
  client_cidr   = ncloud_subnet.pilot["app"].subnet
  database_name = "mormi_admin"

  ha = false

  # Cloud DB for PostgreSQL does not offer storage encryption on Rocky 8.10 images.
  storage_encryption = false

  backup                       = true
  backup_file_retention_period = var.db_backup_retention_days
  automatic_backup             = false
  backup_time                  = var.db_backup_time
}

resource "ncloud_postgresql_users" "app" {
  id = ncloud_postgresql.pilot.id

  postgresql_user_list = [
    for role, name in local.db_services : {
      name             = name
      password         = random_password.db[role].result
      client_cidr      = ncloud_subnet.pilot["app"].subnet
      replication_role = "false"
    }
  ]
}

resource "ncloud_postgresql_databases" "app" {
  id = ncloud_postgresql.pilot.id

  postgresql_database_list = [
    for name in values(local.db_services) : {
      name  = name
      owner = name
    }
  ]

  # Each owner must exist before its database is created.
  depends_on = [ncloud_postgresql_users.app]
}

# Cloud DB creates this ACG; the rule resource replaces all of its rules.
resource "ncloud_access_control_group_rule" "db" {
  access_control_group_no = one(ncloud_postgresql.pilot.access_control_group_no_list)

  inbound {
    protocol                       = "TCP"
    source_access_control_group_no = ncloud_access_control_group.web.id
    port_range                     = tostring(local.db_port)
    description                    = "Web/WAS to PostgreSQL"
  }

  inbound {
    protocol                       = "TCP"
    source_access_control_group_no = ncloud_access_control_group.ai.id
    port_range                     = tostring(local.db_port)
    description                    = "AI to PostgreSQL"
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
